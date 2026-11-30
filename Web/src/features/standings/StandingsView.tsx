import { useQuery } from '@tanstack/react-query'
import { Trophy } from 'lucide-react'
import { Link } from 'react-router'
import { standings as standingsEndpoint } from '@/api/endpoints'
import type { LeagueResponse } from '@/api/schemas/league'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Badge } from '@/components/ui/badge'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { myTeam, points } from '@/features/leagues/labels'
import { useSignedInUser } from '@/features/leagues/useSignedInUser'
import { cn } from '@/lib/utils'

const names = new Intl.ListFormat(undefined, { type: 'conjunction' })

/**
 * League standings (RULES.md §11), the Draft tab once the draft is over:
 * starter points decide the order and bench points break ties. A banner
 * names the champion, or co-champions after a tie, once the tournament is
 * over. Each team opens its page, with points by round. Updates as games
 * finish (`standingsChanged`). Mirrors the iOS `StandingsView`.
 */
export function StandingsView({ league }: { league: LeagueResponse }) {
    const client = useApiClient()
    const user = useSignedInUser()
    const standings = useQuery({
        queryKey: ['league', league.id, 'standings'],
        queryFn: ({ signal }) => client.send(standingsEndpoint(league.id), signal),
    })

    const heading = (
        <>
            <title>{`Standings · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">Standings</h1>
        </>
    )
    if (standings.isPending) return <LoadingScreen label="Loading the standings…" />
    if (standings.isError) {
        return (
            <section className="mx-auto max-w-2xl space-y-4">
                {heading}
                <ErrorMessage error={standings.error} />
            </section>
        )
    }

    const { rows, champions } = standings.data
    const myTeamID = myTeam(league, user.id)?.id
    const championNames = rows
        .filter((row) => champions.includes(row.team.id))
        .map((row) => row.team.name)

    return (
        <section className="mx-auto max-w-2xl space-y-4">
            {heading}
            {championNames.length > 0 && (
                <div
                    role="status"
                    className="flex items-center gap-3 rounded-lg border bg-card px-4 py-3"
                >
                    <Trophy className="size-8 shrink-0 text-yellow-500" aria-hidden />
                    <div>
                        <p className="text-xs font-semibold uppercase text-muted-foreground">
                            {championNames.length === 1 ? 'Champion' : 'Co-Champions (tie)'}
                        </p>
                        <p className="text-xl font-bold">{names.format(championNames)}</p>
                    </div>
                </div>
            )}
            <div className="overflow-x-auto rounded-lg border bg-card">
                <table className="w-full text-sm">
                    <thead className="text-left text-muted-foreground">
                        <tr className="border-b">
                            <th scope="col" className="px-3 py-2 font-medium">
                                Rank
                            </th>
                            <th scope="col" className="px-3 py-2 font-medium">
                                Team
                            </th>
                            <th scope="col" className="px-3 py-2 text-right font-medium">
                                Points
                            </th>
                            <th scope="col" className="px-3 py-2 text-right font-medium">
                                Bench
                            </th>
                            <th scope="col" className="px-3 py-2 text-right font-medium">
                                Alive
                            </th>
                            <th scope="col" className="px-3 py-2 text-right font-medium">
                                Left
                            </th>
                        </tr>
                    </thead>
                    <tbody className="divide-y">
                        {rows.map((row) => {
                            const isMine = row.team.id === myTeamID
                            return (
                                <tr key={row.team.id} className={cn(isMine && 'bg-highlight/10')}>
                                    <td className="px-3 py-2 text-base font-bold tabular-nums">
                                        {row.rank}
                                    </td>
                                    <td className="px-3 py-2">
                                        <span className="flex items-center gap-2">
                                            <Link
                                                to={isMine ? '../team' : `../team/${row.team.id}`}
                                                relative="path"
                                                className={cn(isMine && 'font-bold')}
                                            >
                                                {row.team.name}
                                            </Link>
                                            {isMine && <Badge variant="highlight">You</Badge>}
                                        </span>
                                    </td>
                                    <td className="px-3 py-2 text-right font-semibold tabular-nums">
                                        {points(row.starterPoints)}
                                    </td>
                                    <td className="px-3 py-2 text-right tabular-nums">
                                        {points(row.benchPoints)}
                                    </td>
                                    <td className="px-3 py-2 text-right tabular-nums">
                                        {row.playersAlive}
                                    </td>
                                    <td className="px-3 py-2 text-right tabular-nums">
                                        {points(row.projectedPointsRemaining)}
                                    </td>
                                </tr>
                            )
                        })}
                    </tbody>
                </table>
            </div>
            <p className="text-sm text-muted-foreground">
                Starter points decide the standings; bench points break ties. “Alive” is players
                whose school is still in the tournament, and “Left” is projected points still to
                come from current starters.
            </p>
        </section>
    )
}
