import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ChevronRight } from 'lucide-react'
import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { correctStats, playerDetail, players as playersEndpoint } from '@/api/endpoints'
import type { GameLogEntry, PlayerSummary, StatLine } from '@/api/schemas/players'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { points, roundLabels } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'

const statFields = [
    ['points', 'Points', 100],
    ['rebounds', 'Rebounds', 50],
    ['assists', 'Assists', 40],
    ['steals', 'Steals', 20],
    ['blocks', 'Blocks', 20],
    ['turnovers', 'Turnovers', 20],
] as const satisfies readonly [keyof StatLine, string, number][]

/**
 * Simulation tool (`more/simulation/correct`): replace one player's box
 * score for one game (RULES.md §5.4). Pick a player, then a game he's
 * played, then edit. `?player=` and `?game=` keep the steps, so Back works.
 * Mirrors the iOS `StatCorrectionView`.
 */
export function StatCorrectionPage() {
    const league = useCurrentLeague()
    const [searchParams] = useSearchParams()
    const playerID = searchParams.get('player')
    const gameID = searchParams.get('game')

    return (
        <section className="mx-auto max-w-2xl space-y-4">
            <title>{`Correct a box score · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    Simulation
                </Link>
                <h1 className="text-2xl font-bold">Correct a box score</h1>
            </div>
            {playerID ? <PlayerGames playerID={playerID} gameID={gameID} /> : <PlayerSearch />}
        </section>
    )
}

/** Step 1: find a player by name or school. */
function PlayerSearch() {
    const league = useCurrentLeague()
    const client = useApiClient()
    const [text, setText] = useState('')
    const [search, setSearch] = useState('')
    // Waits for typing to pause, like the Players page.
    useEffect(() => {
        const timer = setTimeout(() => setSearch(text.trim()), 300)
        return () => clearTimeout(timer)
    }, [text])
    const list = useQuery({
        queryKey: ['league', league.id, 'players', 'correction', search],
        queryFn: ({ signal }) =>
            client.send(
                playersEndpoint(league.id, { search: search || undefined, limit: 50 }),
                signal,
            ),
    })

    return (
        <div className="space-y-3">
            <div className="space-y-1">
                <Label htmlFor="correction-search">Player or school</Label>
                <Input
                    id="correction-search"
                    type="search"
                    value={text}
                    onChange={(event) => setText(event.target.value)}
                />
            </div>
            {list.isPending ? (
                <LoadingScreen label="Loading players…" />
            ) : list.isError ? (
                <ErrorMessage error={list.error} />
            ) : list.data.players.length === 0 ? (
                <p className="text-muted-foreground">No players match.</p>
            ) : (
                <ul className="divide-y rounded-lg border bg-card" aria-label="Players">
                    {list.data.players.map((player) => (
                        <li key={player.id}>
                            <Link
                                to={{ search: `?player=${encodeURIComponent(player.id)}` }}
                                className="flex items-center justify-between gap-3 px-3 py-2 text-foreground no-underline hover:bg-muted"
                            >
                                <span>
                                    <span className="block font-medium">{player.name}</span>
                                    <span className="block text-sm text-muted-foreground">
                                        {player.position} · {player.school.name}
                                    </span>
                                </span>
                                <ChevronRight
                                    aria-hidden="true"
                                    className="size-4 text-muted-foreground"
                                />
                            </Link>
                        </li>
                    ))}
                </ul>
            )}
        </div>
    )
}

/** Step 2: the games he has a box score for; step 3, editing one. */
function PlayerGames({ playerID, gameID }: { playerID: string; gameID: string | null }) {
    const league = useCurrentLeague()
    const client = useApiClient()
    const detail = useQuery({
        queryKey: ['league', league.id, 'player', playerID],
        queryFn: ({ signal }) => client.send(playerDetail(league.id, playerID), signal),
    })

    if (detail.isPending) return <LoadingScreen label="Loading the player…" />
    if (detail.isError) return <ErrorMessage error={detail.error} />

    const { player, gameLog } = detail.data
    const played = gameLog.filter((entry) => entry.stats !== undefined)
    const editing = played.find((entry) => entry.gameID === gameID)

    if (editing) {
        return <StatEditor key={editing.gameID} player={player} entry={editing} />
    }
    return (
        <div className="space-y-3">
            <h2 className="text-lg font-semibold">{player.name}</h2>
            {played.length === 0 ? (
                <p className="text-muted-foreground">He hasn’t played a game yet.</p>
            ) : (
                <ul className="divide-y rounded-lg border bg-card" aria-label="Games">
                    {played.map((entry) => (
                        <li key={entry.gameID}>
                            <Link
                                to={{
                                    search: `?player=${encodeURIComponent(playerID)}&game=${encodeURIComponent(entry.gameID)}`,
                                }}
                                className="flex items-center justify-between gap-3 px-3 py-2 text-foreground no-underline hover:bg-muted"
                            >
                                <span>
                                    {roundLabels[entry.round]} vs {entry.opponent.name}
                                </span>
                                <span className="tabular-nums text-muted-foreground">
                                    {entry.fantasyPoints === undefined
                                        ? '–'
                                        : points(entry.fantasyPoints)}
                                </span>
                            </Link>
                        </li>
                    ))}
                </ul>
            )}
        </div>
    )
}

/** Step 3: edit the six counted stats and save the corrected box score. */
function StatEditor({ player, entry }: { player: PlayerSummary; entry: GameLogEntry }) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const [, setSearchParams] = useSearchParams()
    const original = entry.stats ?? {
        points: 0,
        rebounds: 0,
        assists: 0,
        steals: 0,
        blocks: 0,
        turnovers: 0,
    }
    const [stats, setStats] = useState<StatLine>(original)
    const changed = statFields.some(([key]) => stats[key] !== original[key])
    const save = useMutation({
        mutationFn: () =>
            client.send(correctStats({ playerID: player.id, gameID: entry.gameID, stats })),
        onSuccess: async () => {
            // Points change in every league: teams, standings, games, players.
            await queryClient.invalidateQueries()
            setSearchParams({ player: player.id }, { replace: true })
        },
    })

    return (
        <form
            className="space-y-4"
            onSubmit={(event) => {
                event.preventDefault()
                save.mutate()
            }}
        >
            <div>
                <h2 className="text-lg font-semibold">{player.name}</h2>
                <p className="text-muted-foreground">
                    {roundLabels[entry.round]} vs {entry.opponent.name}
                </p>
            </div>
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                {statFields.map(([key, label, max]) => (
                    <div key={key} className="space-y-1">
                        <Label htmlFor={`stat-${key}`}>{label}</Label>
                        <Input
                            id={`stat-${key}`}
                            type="number"
                            min={0}
                            max={max}
                            value={stats[key]}
                            onChange={(event) => {
                                const value = Math.min(
                                    max,
                                    Math.max(0, Math.floor(Number(event.target.value) || 0)),
                                )
                                setStats((current) => ({ ...current, [key]: value }))
                            }}
                        />
                    </div>
                ))}
            </div>
            <p className="text-sm text-muted-foreground">
                Fantasy points are worked out again from these stats in every league.
            </p>
            {save.isError && <ErrorMessage error={save.error} />}
            <div className="flex gap-2">
                <Button type="submit" disabled={!changed || save.isPending}>
                    Save box score
                </Button>
                <Button
                    type="button"
                    variant="outline"
                    onClick={() => setSearchParams({ player: player.id })}
                >
                    Cancel
                </Button>
            </div>
        </form>
    )
}
