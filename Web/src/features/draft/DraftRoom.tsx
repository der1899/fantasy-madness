import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { draft, forceAutoPick, makePick, players } from '@/api/endpoints'
import type { DraftResponse, DraftSlot, Position } from '@/api/schemas/draft'
import type { LeagueResponse } from '@/api/schemas/league'
import type { PlayerListResponse, PlayerSummary } from '@/api/schemas/players'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import {
    AlertDialog,
    AlertDialogAction,
    AlertDialogCancel,
    AlertDialogContent,
    AlertDialogDescription,
    AlertDialogFooter,
    AlertDialogHeader,
    AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { cn } from '@/lib/utils'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { myTeam } from '@/features/leagues/labels'
import { starterPositions } from '@/features/leagues/settings'
import { useSignedInUser } from '@/features/leagues/useSignedInUser'
import { snakeOrder } from './snakeOrder'
import { formatCountdown, useCountdown } from './useCountdown'

type Pane = 'players' | 'board' | 'team'
const paneLabels: Record<Pane, string> = { players: 'Players', board: 'Board', team: 'By team' }

/**
 * The live draft room (RULES.md §4), mirroring the iOS `DraftRoomView`:
 * who's on the clock, available players to pick from, the board, and each
 * team's picks. Live updates reload the draft and players (§6).
 */
export function DraftRoom({ league }: { league: LeagueResponse }) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const user = useSignedInUser()
    const mine = myTeam(league, user.id)
    const isCommissioner = league.commissionerUserID === user.id
    const [pane, setPane] = useState<Pane>('players')
    const [confirming, setConfirming] = useState<PlayerSummary | undefined>()
    const [confirmingAutoPick, setConfirmingAutoPick] = useState(false)

    const draftKey = ['league', league.id, 'draft']
    const room = useQuery({
        queryKey: draftKey,
        queryFn: ({ signal }) => client.send(draft(league.id), signal),
    })

    // The server's answer is the whole draft room; a refused pick reloads it.
    function afterAction() {
        return {
            onSuccess: (updated: DraftResponse) => {
                queryClient.setQueryData(draftKey, updated)
                // Drop drafted players from the lists at once, so nobody can
                // click a player who's just been taken while the lists reload.
                const drafted = new Set(updated.picks.map((pick) => pick.playerID))
                queryClient.setQueriesData<PlayerListResponse>(
                    { queryKey: ['league', league.id, 'players'] },
                    (list) =>
                        list && {
                            ...list,
                            players: list.players.filter((player) => !drafted.has(player.id)),
                        },
                )
                void queryClient.invalidateQueries({ queryKey: ['league', league.id, 'players'] })
                if (updated.isComplete) {
                    void queryClient.invalidateQueries({
                        queryKey: ['league', league.id],
                        exact: true,
                    })
                }
            },
            onError: () => {
                void queryClient.invalidateQueries({ queryKey: draftKey })
                void queryClient.invalidateQueries({ queryKey: ['league', league.id, 'players'] })
            },
        }
    }
    const pick = useMutation({
        mutationFn: (player: PlayerSummary) => client.send(makePick(player.id, league.id)),
        ...afterAction(),
    })
    const autoPick = useMutation({
        mutationFn: () => client.send(forceAutoPick(league.id)),
        ...afterAction(),
    })

    if (room.isPending) {
        return <LoadingScreen label="Loading the draft…" />
    }
    if (room.isError) {
        return <ErrorMessage error={room.error} />
    }

    const current = room.data.currentPick
    const isMyTurn = current !== undefined && current.teamID === mine?.id
    const teamName = (id: string) =>
        room.data.teams.find((team) => team.id === id)?.name ?? 'Unknown team'
    const error = pick.error ?? autoPick.error

    return (
        <section className="space-y-4">
            <title>{`Draft · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">Draft</h1>
            <OnTheClockCard
                draftRoom={room.data}
                isMyTurn={isMyTurn}
                myTeamID={mine?.id}
                teamName={teamName}
            />
            {error && <ErrorMessage error={error} />}
            {isCommissioner && current && (
                <Button
                    variant="outline"
                    disabled={autoPick.isPending}
                    onClick={() => setConfirmingAutoPick(true)}
                >
                    Auto-pick for {teamName(current.teamID)}
                </Button>
            )}

            <div role="tablist" aria-label="Draft room" className="flex gap-1 md:hidden">
                {(Object.keys(paneLabels) as Pane[]).map((key) => (
                    <Button
                        key={key}
                        role="tab"
                        aria-selected={pane === key}
                        variant={pane === key ? 'secondary' : 'ghost'}
                        onClick={() => setPane(key)}
                    >
                        {paneLabels[key]}
                    </Button>
                ))}
            </div>
            <div className="grid gap-6 md:grid-cols-[2fr_1fr_1fr]">
                <div className={cn(pane !== 'players' && 'hidden md:block')}>
                    <AvailablePlayers
                        league={league}
                        myTeamID={mine?.id}
                        canPick={isMyTurn && !pick.isPending}
                        onPick={setConfirming}
                    />
                </div>
                <div className={cn(pane !== 'board' && 'hidden md:block')}>
                    <DraftBoard draftRoom={room.data} teamName={teamName} />
                </div>
                <div className={cn(pane !== 'team' && 'hidden md:block')}>
                    <TeamPicks draftRoom={room.data} myTeamID={mine?.id} />
                </div>
            </div>

            <AlertDialog
                open={confirming !== undefined}
                onOpenChange={(open) => !open && setConfirming(undefined)}
            >
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Draft {confirming?.name}?</AlertDialogTitle>
                        <AlertDialogDescription>
                            {confirming && playerDetail(confirming)}
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction
                            onClick={() => {
                                if (confirming) {
                                    autoPick.reset()
                                    pick.mutate(confirming)
                                }
                            }}
                        >
                            Draft {confirming?.name}
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
            <AlertDialog open={confirmingAutoPick} onOpenChange={setConfirmingAutoPick}>
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Auto-pick for the team on the clock?</AlertDialogTitle>
                        <AlertDialogDescription>
                            They get the best available player at a needed position.
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction
                            onClick={() => {
                                pick.reset()
                                autoPick.mutate()
                            }}
                        >
                            Auto-pick
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </section>
    )
}

function playerDetail(player: PlayerSummary): string {
    return `${player.position} · ${player.school.name} (${player.school.seed} seed) · ${player.projectedTournamentPoints.toFixed(1)} projected points`
}

/** Who's on the clock, with a countdown to the auto-pick. */
function OnTheClockCard(props: {
    draftRoom: DraftResponse
    isMyTurn: boolean
    myTeamID: string | undefined
    teamName: (id: string) => string
}) {
    const { draftRoom, isMyTurn, myTeamID } = props
    const remaining = useCountdown(draftRoom.pickDeadline)
    const current = draftRoom.currentPick
    if (!current) {
        return (
            <div role="status" className="rounded-lg border p-4 font-medium">
                The draft is complete.
            </div>
        )
    }
    const order = snakeOrder(draftRoom.teams, draftRoom.rounds)
    const myNext = order.find((slot) => slot.overall > current.overall && slot.teamID === myTeamID)
    const away = myNext ? myNext.overall - current.overall : undefined

    return (
        <div
            className={cn(
                'flex items-center justify-between gap-4 rounded-lg border p-4',
                isMyTurn && 'border-primary',
            )}
            aria-label="On the clock"
            role="group"
        >
            <div className="space-y-1">
                <p className="text-sm text-muted-foreground">
                    {isMyTurn ? 'You’re on the clock' : 'On the clock'}
                </p>
                <p className="text-lg font-semibold">{props.teamName(current.teamID)}</p>
                <p className="text-sm text-muted-foreground">
                    Round {current.round} · Pick {current.pickInRound} · #{current.overall}
                </p>
                {!isMyTurn && away !== undefined && (
                    <p className="text-sm">
                        Your next pick is {away} {away === 1 ? 'pick' : 'picks'} away.
                    </p>
                )}
            </div>
            {remaining === undefined ? (
                <span className="text-sm text-muted-foreground">No timer</span>
            ) : (
                <span
                    className="font-mono text-2xl tabular-nums"
                    aria-label={`${remaining} seconds left`}
                >
                    {formatCountdown(remaining)}
                </span>
            )}
        </div>
    )
}

/** Players the user's team can still draft, best projected first. */
function AvailablePlayers(props: {
    league: LeagueResponse
    myTeamID: string | undefined
    canPick: boolean
    onPick: (player: PlayerSummary) => void
}) {
    const client = useApiClient()
    const [typed, setTyped] = useState('')
    const [search, setSearch] = useState('')
    const [position, setPosition] = useState<Position | ''>('')
    // Wait for typing to pause before searching.
    useEffect(() => {
        const timer = setTimeout(() => setSearch(typed.trim()), 300)
        return () => clearTimeout(timer)
    }, [typed])
    const filters = {
        available: true,
        fitsTeam: props.myTeamID,
        search: search || undefined,
        position: position || undefined,
        limit: 50,
    }
    const list = useQuery({
        queryKey: ['league', props.league.id, 'players', filters],
        queryFn: ({ signal }) => client.send(players(props.league.id, filters), signal),
        placeholderData: (previous) => previous,
    })
    const positions = [...new Set(starterPositions[props.league.settings.lineupMode])] as Position[]
    const open = list.data?.openPositions

    return (
        <section className="space-y-3" aria-label="Available players">
            <h2 className="text-lg font-semibold">Available players</h2>
            <div className="flex gap-2">
                <Input
                    type="search"
                    aria-label="Search players"
                    placeholder="Player or school"
                    value={typed}
                    onChange={(event) => setTyped(event.target.value)}
                />
                <select
                    aria-label="Position"
                    value={position}
                    onChange={(event) => setPosition(event.target.value as Position | '')}
                    className="h-9 rounded-md border bg-background px-2"
                >
                    <option value="">All</option>
                    {positions.map((value) => (
                        <option key={value} value={value}>
                            {value}
                        </option>
                    ))}
                </select>
            </div>
            {open && open.length > 0 && (
                <p className="text-sm text-muted-foreground">
                    Your bench is full, so only players who can start at {open.join(' or ')} show.
                </p>
            )}
            {list.isError && <ErrorMessage error={list.error} />}
            {list.data && list.data.players.length === 0 && (
                <p className="text-muted-foreground">
                    {search || position
                        ? 'No players match.'
                        : 'Your roster is full. You’ve drafted every player you have room for.'}
                </p>
            )}
            <ul className="divide-y rounded-lg border">
                {list.data?.players.map((player) => (
                    <li key={player.id} className="flex items-center gap-3 px-3 py-2">
                        <div className="min-w-0 flex-1">
                            <p className="font-medium">
                                {player.name}{' '}
                                <span className="text-sm text-muted-foreground">
                                    {player.position}
                                </span>
                            </p>
                            <p className="truncate text-sm text-muted-foreground">
                                {player.school.name} · {player.school.seed} seed
                            </p>
                            <p className="text-sm text-muted-foreground">
                                {player.seasonAverages.points.toFixed(1)} PPG ·{' '}
                                {player.seasonAverages.rebounds.toFixed(1)} RPG ·{' '}
                                {player.seasonAverages.assists.toFixed(1)} APG
                            </p>
                        </div>
                        <div className="text-right">
                            <p className="font-semibold tabular-nums">
                                {player.projectedTournamentPoints.toFixed(1)}
                            </p>
                            <p className="text-xs text-muted-foreground">projected</p>
                        </div>
                        {/* Not while the list reloads: after a pick, players who no
                            longer fit the roster are still in the old list. */}
                        {props.canPick && !list.isFetching && (
                            <Button
                                size="sm"
                                aria-label={`Draft ${player.name}`}
                                onClick={() => props.onPick(player)}
                            >
                                Draft
                            </Button>
                        )}
                    </li>
                ))}
            </ul>
            {list.data && list.data.total > list.data.players.length && (
                <p className="text-sm text-muted-foreground">
                    Showing the top {list.data.players.length} of {list.data.total}. Search to find
                    others.
                </p>
            )}
        </section>
    )
}

/** Who's up next, then every pick by round. */
function DraftBoard({
    draftRoom,
    teamName,
}: {
    draftRoom: DraftResponse
    teamName: (id: string) => string
}) {
    const current = draftRoom.currentPick
    const upNext: DraftSlot[] = current
        ? snakeOrder(draftRoom.teams, draftRoom.rounds)
              .filter((slot) => slot.overall >= current.overall)
              .slice(0, 5)
        : []
    const rounds = [...new Set(draftRoom.picks.map((pick) => pick.slot.round))].sort(
        (a, b) => b - a,
    )

    return (
        <section className="space-y-4" aria-label="Board">
            <h2 className="text-lg font-semibold">Board</h2>
            {upNext.length > 0 && (
                <div className="space-y-1">
                    <h3 className="text-sm font-medium text-muted-foreground">Up next</h3>
                    <ol className="divide-y rounded-lg border">
                        {upNext.map((slot) => (
                            <li
                                key={slot.overall}
                                className="flex justify-between px-3 py-2 text-sm"
                            >
                                <span>{teamName(slot.teamID)}</span>
                                <span className="text-muted-foreground">#{slot.overall}</span>
                            </li>
                        ))}
                    </ol>
                </div>
            )}
            {rounds.map((round) => (
                <div key={round} className="space-y-1">
                    <h3 className="text-sm font-medium text-muted-foreground">Round {round}</h3>
                    <ol className="divide-y rounded-lg border">
                        {draftRoom.picks
                            .filter((pick) => pick.slot.round === round)
                            .sort((a, b) => b.slot.overall - a.slot.overall)
                            .map((pick) => (
                                <li key={pick.slot.overall} className="px-3 py-2 text-sm">
                                    <p className="font-medium">
                                        {pick.playerName ?? 'Skipped (no player fit)'}{' '}
                                        {pick.position && (
                                            <span className="text-muted-foreground">
                                                {pick.position}
                                            </span>
                                        )}
                                    </p>
                                    <p className="text-muted-foreground">
                                        #{pick.slot.overall} · {teamName(pick.slot.teamID)}
                                        {pick.isAutoPick && ' · auto-pick'}
                                    </p>
                                </li>
                            ))}
                    </ol>
                </div>
            ))}
        </section>
    )
}

/** One team's picks; the user's own team first. */
function TeamPicks({
    draftRoom,
    myTeamID,
}: {
    draftRoom: DraftResponse
    myTeamID: string | undefined
}) {
    const [chosen, setChosen] = useState<string | undefined>()
    const teamID = chosen ?? myTeamID ?? draftRoom.teams[0]?.id
    const picks = draftRoom.picks.filter((pick) => pick.slot.teamID === teamID)

    return (
        <section className="space-y-3" aria-label="By team">
            <h2 className="text-lg font-semibold">By team</h2>
            <select
                aria-label="Team"
                value={teamID}
                onChange={(event) => setChosen(event.target.value)}
                className="h-9 w-full rounded-md border bg-background px-2"
            >
                {draftRoom.teams.map((team) => (
                    <option key={team.id} value={team.id}>
                        {team.id === myTeamID ? 'My team' : team.name}
                    </option>
                ))}
            </select>
            {picks.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                    {teamID === myTeamID ? 'You haven’t drafted anyone yet.' : 'No picks yet.'}
                </p>
            ) : (
                <ol className="divide-y rounded-lg border">
                    {picks.map((pick) => (
                        <li
                            key={pick.slot.overall}
                            className="flex justify-between px-3 py-2 text-sm"
                        >
                            <span>{pick.playerName ?? 'Skipped (no player fit)'}</span>
                            <span className="text-muted-foreground">{pick.position}</span>
                        </li>
                    ))}
                </ol>
            )}
        </section>
    )
}
