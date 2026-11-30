import { useQuery } from '@tanstack/react-query'
import { useParams } from 'react-router'
import { team as teamEndpoint, teamRounds } from '@/api/endpoints'
import type { TeamRoundResponse } from '@/api/schemas/teams'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { myTeam, points, roundLabels } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import { useSignedInUser } from '@/features/leagues/useSignedInUser'
import { useLiveChannel } from '@/live/liveContext'
import { LineupEditor } from './LineupEditor'
import { PlayerRow } from './PlayerRow'
import { PositionBadge } from '@/components/PositionBadge'

/**
 * My Team (`team`) or another team (`team/:teamID`): starters by slot and the
 * bench, with locks, eliminated schools, and points for this team, including
 * players since dropped, then points by round (RULES.md §5–§6). Mirrors the
 * iOS `TeamView`. The owner edits the lineup and drops players while the
 * league is in progress (`LineupEditor`).
 */
export function TeamPage() {
    const league = useCurrentLeague()
    const user = useSignedInUser()
    const client = useApiClient()
    const teamID = useParams().teamID ?? myTeam(league, user.id)?.id
    // Tip-offs lock players and finals change points (§6).
    useLiveChannel('tournament')

    const detail = useQuery({
        queryKey: ['league', league.id, 'team', teamID],
        queryFn: ({ signal }) => client.send(teamEndpoint(league.id, teamID ?? ''), signal),
        enabled: teamID !== undefined,
    })
    const rounds = useQuery({
        queryKey: ['league', league.id, 'team', teamID, 'rounds'],
        queryFn: ({ signal }) => client.send(teamRounds(league.id, teamID ?? ''), signal),
        enabled: teamID !== undefined && league.status !== 'setup',
    })

    if (teamID === undefined) {
        return <p className="text-muted-foreground">You don’t have a team in this league.</p>
    }
    if (detail.isPending) {
        return <LoadingScreen label="Loading the team…" />
    }
    if (detail.isError) {
        return <ErrorMessage error={detail.error} />
    }

    const data = detail.data
    const isMine = data.team.ownerUserID === user.id
    const title = isMine ? 'My Team' : data.team.name
    const total = rounds.data?.rounds.reduce((sum, round) => sum + round.starterPoints, 0) ?? 0
    const pointsFor = new Map(data.contributions.map((entry) => [entry.player.id, entry]))
    const dropped = data.contributions.filter((entry) => !entry.isOnRoster)
    const bench = data.players.filter((entry) => entry.starterIndex === undefined)

    return (
        <section className="mx-auto max-w-2xl space-y-6">
            <title>{`${title} · ${league.name}`}</title>
            <div>
                <h1 className="text-2xl font-bold">{title}</h1>
                <p className="text-muted-foreground">
                    {isMine ? data.team.name : 'Team'} · {points(total)} points
                </p>
            </div>

            {isMine && league.status === 'active' && data.players.length > 0 ? (
                <LineupEditor leagueID={league.id} detail={data} pointsFor={pointsFor} />
            ) : data.players.length === 0 ? (
                <p className="text-muted-foreground">
                    No roster yet. Players show up here once the draft starts.
                </p>
            ) : (
                <>
                    <div className="space-y-2">
                        <h2 className="text-lg font-semibold">Starters</h2>
                        <ul className="divide-y rounded-lg border bg-card">
                            {data.starterPositions.map((position, index) => {
                                const entry = data.players.find((p) => p.starterIndex === index)
                                return (
                                    <li key={index} className="flex items-center gap-3 px-3 py-2">
                                        <PositionBadge position={position} />
                                        {entry ? (
                                            <PlayerRow
                                                entry={entry}
                                                contribution={pointsFor.get(entry.player.id)}
                                            />
                                        ) : (
                                            <span className="text-muted-foreground">Empty</span>
                                        )}
                                    </li>
                                )
                            })}
                        </ul>
                    </div>
                    <div className="space-y-2">
                        <h2 className="text-lg font-semibold">Bench</h2>
                        {bench.length === 0 ? (
                            <p className="text-muted-foreground">Nobody on the bench.</p>
                        ) : (
                            <ul className="divide-y rounded-lg border bg-card">
                                {bench.map((entry) => (
                                    <li
                                        key={entry.player.id}
                                        className="flex items-center gap-3 px-3 py-2"
                                    >
                                        <PositionBadge position={entry.player.position} />
                                        <PlayerRow
                                            entry={entry}
                                            contribution={pointsFor.get(entry.player.id)}
                                        />
                                    </li>
                                ))}
                            </ul>
                        )}
                        <p className="text-sm text-muted-foreground">
                            Bench players don’t score. Locked players are in a game this round and
                            can’t move until the round ends.
                        </p>
                    </div>
                </>
            )}

            {dropped.length > 0 && (
                <div className="space-y-2">
                    <h2 className="text-lg font-semibold">Dropped players</h2>
                    <ul className="divide-y rounded-lg border bg-card">
                        {dropped.map((entry) => (
                            <li key={entry.player.id} className="flex justify-between px-3 py-2">
                                <span>{entry.player.name}</span>
                                <span className="tabular-nums">{points(entry.starterPoints)}</span>
                            </li>
                        ))}
                    </ul>
                </div>
            )}

            {rounds.data && rounds.data.rounds.length > 0 && (
                <RoundPoints rounds={rounds.data.rounds} />
            )}
        </section>
    )
}

function RoundPoints({ rounds }: { rounds: TeamRoundResponse[] }) {
    return (
        <div className="space-y-2">
            <h2 className="text-lg font-semibold">Points by round</h2>
            <ul className="divide-y rounded-lg border bg-card">
                {rounds.map((round) => (
                    <li key={round.round} className="flex justify-between px-3 py-2">
                        <span>{roundLabels[round.round]}</span>
                        <span className="tabular-nums">
                            {points(round.starterPoints)}{' '}
                            <span className="text-sm text-muted-foreground">
                                · bench {points(round.benchPoints)}
                            </span>
                        </span>
                    </li>
                ))}
            </ul>
            <p className="text-sm text-muted-foreground">
                Only starters score; bench points break ties.
            </p>
        </div>
    )
}
