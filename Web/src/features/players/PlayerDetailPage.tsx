import { useQuery } from '@tanstack/react-query'
import { Link, useParams } from 'react-router'
import { playerDetail } from '@/api/endpoints'
import { useApiClient } from '@/app/apiContext'
import { Details } from '@/components/Details'
import { ErrorMessage } from '@/components/ErrorMessage'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { points, roundLabels } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'

const statusLabels = { scheduled: 'Upcoming', inProgress: 'Live', final: 'Final' } as const

/** A player's details, tournament game log with fantasy points, and points by fantasy team. */
export function PlayerDetailPage() {
    const league = useCurrentLeague()
    const client = useApiClient()
    const playerID = useParams().playerID ?? ''
    const detail = useQuery({
        queryKey: ['league', league.id, 'player', playerID],
        queryFn: ({ signal }) => client.send(playerDetail(league.id, playerID), signal),
    })

    if (detail.isPending) return <LoadingScreen label="Loading the player…" />
    if (detail.isError) return <ErrorMessage error={detail.error} />

    const { player, gameLog, pointsByTeam } = detail.data
    const owner = player.fantasyTeamID
        ? (league.teams.find((team) => team.id === player.fantasyTeamID)?.name ?? 'Another team')
        : player.isClaimOnly
          ? 'Waiver claim only'
          : 'Free agent'
    const averages = player.seasonAverages

    return (
        <section className="mx-auto max-w-2xl space-y-6">
            <title>{`${player.name} · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    Players
                </Link>
                <h1 className="text-2xl font-bold">{player.name}</h1>
                <p
                    className={
                        player.school.isEliminated ? 'text-destructive' : 'text-muted-foreground'
                    }
                >
                    {player.position} · {player.school.name} · {player.school.seed} seed (
                    {player.school.region}){player.school.isEliminated && ' · eliminated'}
                </p>
            </div>
            <Details
                rows={[
                    ['Owner', owner],
                    ['Projected tournament points', points(player.projectedTournamentPoints)],
                    ['Projected per game', points(player.projectedPointsPerGame)],
                    [
                        'Season averages',
                        `${averages.points} PTS · ${averages.rebounds} REB · ${averages.assists} AST · ${averages.steals} STL · ${averages.blocks} BLK · ${averages.turnovers} TO`,
                    ],
                ]}
            />
            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Tournament games</h2>
                {gameLog.length === 0 ? (
                    <p className="text-muted-foreground">No tournament games yet.</p>
                ) : (
                    <ul className="divide-y rounded-lg border">
                        {gameLog.map((game) => (
                            <li
                                key={game.gameID}
                                className="flex items-center justify-between gap-3 px-3 py-2"
                            >
                                <div>
                                    <p className="font-medium">
                                        {roundLabels[game.round]} vs {game.opponent.name}
                                    </p>
                                    <p className="text-sm text-muted-foreground">
                                        {statusLabels[game.status]}
                                        {game.stats &&
                                            ` · ${game.stats.points} PTS, ${game.stats.rebounds} REB, ${game.stats.assists} AST, ${game.stats.steals} STL, ${game.stats.blocks} BLK, ${game.stats.turnovers} TO`}
                                    </p>
                                </div>
                                <p className="font-semibold tabular-nums">
                                    {game.fantasyPoints === undefined
                                        ? '–'
                                        : points(game.fantasyPoints)}
                                </p>
                            </li>
                        ))}
                    </ul>
                )}
            </div>
            {pointsByTeam.length > 0 && (
                <div className="space-y-2">
                    <h2 className="text-lg font-semibold">Points by fantasy team</h2>
                    <ul className="divide-y rounded-lg border">
                        {pointsByTeam.map((entry) => (
                            <li key={entry.teamID} className="flex justify-between px-3 py-2">
                                <span>{entry.teamName}</span>
                                <span className="tabular-nums">
                                    {points(entry.starterPoints)}{' '}
                                    <span className="text-sm text-muted-foreground">
                                        · bench {points(entry.benchPoints)}
                                    </span>
                                </span>
                            </li>
                        ))}
                    </ul>
                </div>
            )}
        </section>
    )
}
