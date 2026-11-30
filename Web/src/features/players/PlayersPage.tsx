import { useInfiniteQuery } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { players } from '@/api/endpoints'
import type { Position } from '@/api/schemas/draft'
import type { PlayerQuery } from '@/api/schemas/players'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { myTeam, points } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import { useSignedInUser } from '@/features/leagues/useSignedInUser'
import { Pickup } from './Pickup'
import { starterPositions } from '@/features/leagues/settings'

const pageSize = 50
type Show = 'available' | 'all' | 'rostered'
const showLabels: Record<Show, string> = {
    available: 'Free agents',
    all: 'All',
    rostered: 'On rosters',
}

/**
 * Every player under the league's settings, best projected first, 50 at a
 * time (docs/System_Architecture.md §3, Players). Filters live in the URL,
 * so a refresh, the Back button, and shared links keep them.
 */
export function PlayersPage() {
    const league = useCurrentLeague()
    const client = useApiClient()
    const user = useSignedInUser()
    // Rosters change only once the draft is done (RULES.md §6).
    const pickupTeamID = league.status === 'active' ? myTeam(league, user.id)?.id : undefined
    const [params, setParams] = useSearchParams()
    const show = (params.get('show') as Show | null) ?? 'available'
    const position = (params.get('position') as Position | null) ?? undefined
    const search = params.get('search') ?? ''
    const hideEliminated = params.get('hideEliminated') === 'true'
    const [typed, setTyped] = useState(search)

    // The filters asked for but not on screen yet. React Router's
    // `setParams(current => …)` hands every change the URL as of the last
    // screen update, so two changes before the next one would drop the first
    // (found by the browser tests, W11). Each change builds on this instead.
    const pending = useRef<URLSearchParams | undefined>(undefined)
    useEffect(() => {
        if (pending.current?.toString() === params.toString()) pending.current = undefined
    }, [params])

    function update(changes: Record<string, string | undefined>) {
        const next = new URLSearchParams(pending.current ?? params)
        for (const [key, value] of Object.entries(changes)) {
            if (value) next.set(key, value)
            else next.delete(key)
        }
        pending.current = next
        setParams(next, { replace: true })
    }

    // Wait for typing to pause before searching.
    useEffect(() => {
        const timer = setTimeout(() => {
            if (typed.trim() !== search) update({ search: typed.trim() || undefined })
        }, 300)
        return () => clearTimeout(timer)
        // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [typed])

    const query: PlayerQuery = {
        available: show === 'all' ? undefined : show === 'available',
        position,
        search: search || undefined,
        eliminated: hideEliminated ? false : undefined,
    }
    const list = useInfiniteQuery({
        queryKey: ['league', league.id, 'players', 'browse', query],
        queryFn: ({ pageParam, signal }) =>
            client.send(
                players(league.id, { ...query, limit: pageSize, offset: pageParam }),
                signal,
            ),
        initialPageParam: 0,
        getNextPageParam: (last, pages) => {
            const loaded = pages.reduce((sum, page) => sum + page.players.length, 0)
            return loaded < last.total ? loaded : undefined
        },
    })
    const shown = list.data?.pages.flatMap((page) => page.players) ?? []
    const total = list.data?.pages[0]?.total ?? 0
    const teamName = (id: string) =>
        league.teams.find((team) => team.id === id)?.name ?? 'Another team'
    const positions = [...new Set(starterPositions[league.settings.lineupMode])] as Position[]

    return (
        <section className="space-y-4">
            <title>{`Players · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">Players</h1>
            <div className="flex flex-wrap items-center gap-2">
                <div role="group" aria-label="Show" className="flex gap-1">
                    {(Object.keys(showLabels) as Show[]).map((key) => (
                        <Button
                            key={key}
                            size="sm"
                            variant={show === key ? 'secondary' : 'ghost'}
                            aria-pressed={show === key}
                            onClick={() => update({ show: key === 'available' ? undefined : key })}
                        >
                            {showLabels[key]}
                        </Button>
                    ))}
                </div>
                <select
                    aria-label="Position"
                    value={position ?? ''}
                    onChange={(event) => update({ position: event.target.value || undefined })}
                    className="h-8 rounded-md border bg-background px-2 text-sm"
                >
                    <option value="">All positions</option>
                    {positions.map((value) => (
                        <option key={value} value={value}>
                            {value}
                        </option>
                    ))}
                </select>
                <label className="flex items-center gap-2 text-sm">
                    <input
                        type="checkbox"
                        checked={hideEliminated}
                        onChange={(event) =>
                            update({ hideEliminated: event.target.checked ? 'true' : undefined })
                        }
                        className="size-4 accent-primary"
                    />
                    Hide eliminated
                </label>
                <Input
                    type="search"
                    aria-label="Search players"
                    placeholder="Player or school"
                    value={typed}
                    onChange={(event) => setTyped(event.target.value)}
                    className="h-8 max-w-60"
                />
            </div>

            {list.isError && <ErrorMessage error={list.error} />}
            {list.data && shown.length === 0 && (
                <p className="text-muted-foreground">No players match.</p>
            )}
            <ul className="divide-y rounded-lg border" aria-label="Players">
                {shown.map((player) => (
                    <li key={player.id} className="flex items-center gap-2 pr-3">
                        <Link
                            to={player.id}
                            className="flex min-w-0 flex-1 items-center gap-3 px-3 py-2 text-foreground no-underline hover:bg-muted"
                        >
                            <div className="min-w-0 flex-1">
                                <p className="font-medium">
                                    {player.name}{' '}
                                    <span className="text-sm text-muted-foreground">
                                        {player.position}
                                    </span>
                                </p>
                                <p
                                    className={
                                        player.school.isEliminated
                                            ? 'truncate text-sm text-destructive'
                                            : 'truncate text-sm text-muted-foreground'
                                    }
                                >
                                    {player.school.name} · {player.school.seed} seed
                                    {player.school.isEliminated && ' · eliminated'}
                                    {' · '}
                                    {player.fantasyTeamID
                                        ? teamName(player.fantasyTeamID)
                                        : player.isClaimOnly
                                          ? 'Waiver claim only'
                                          : 'Free agent'}
                                </p>
                            </div>
                            <div className="text-right">
                                <p className="font-semibold tabular-nums">
                                    {points(player.projectedTournamentPoints)}
                                </p>
                                <p className="text-xs text-muted-foreground">projected</p>
                            </div>
                        </Link>
                        {pickupTeamID && !player.fantasyTeamID && !player.school.isEliminated && (
                            <Pickup leagueID={league.id} myTeamID={pickupTeamID} player={player} />
                        )}
                    </li>
                ))}
            </ul>
            {list.data && (
                <div className="flex items-center gap-3">
                    <p className="text-sm text-muted-foreground">
                        Showing {shown.length} of {total}
                    </p>
                    {list.hasNextPage && (
                        <Button
                            variant="outline"
                            size="sm"
                            disabled={list.isFetchingNextPage}
                            onClick={() => void list.fetchNextPage()}
                        >
                            {list.isFetchingNextPage ? 'Loading…' : 'Load more'}
                        </Button>
                    )}
                </div>
            )}
        </section>
    )
}
