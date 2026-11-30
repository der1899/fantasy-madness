import { useQuery } from '@tanstack/react-query'
import { Link, useLocation, useParams } from 'react-router'
import { game as gameEndpoint } from '@/api/endpoints'
import type { GamePlayerLine } from '@/api/schemas/tournament'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Badge } from '@/components/ui/badge'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { myTeam, points, roundLabels, statLine } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import { useSignedInUser } from '@/features/leagues/useSignedInUser'
import { cn } from '@/lib/utils'
import { useLiveChannel } from '@/live/liveContext'
import { GameCard } from './GameCard'
import { matchup } from './rounds'
import { PositionBadge } from '@/components/PositionBadge'

/**
 * One bracket game under the league's scoring (`bracket/games/:gameID`):
 * both box scores, with the user's players in bold and tagged Starter or
 * Bench. Follows the tournament channel for live stats and the final.
 * Mirrors the iOS `GameDetailView`.
 */
export function GameDetailPage() {
    const league = useCurrentLeague()
    const user = useSignedInUser()
    const client = useApiClient()
    const gameID = useParams().gameID ?? ''
    // The bracket's `?round=`, so Back returns to the round the user was on.
    const bracketSearch = (useLocation().state as { bracketSearch?: string } | null)?.bracketSearch
    useLiveChannel('tournament')

    const detail = useQuery({
        queryKey: ['league', league.id, 'game', gameID],
        queryFn: ({ signal }) => client.send(gameEndpoint(league.id, gameID), signal),
    })

    const back = (
        <Link
            to={{ pathname: `/leagues/${league.id}/bracket`, search: bracketSearch }}
            className="text-sm"
        >
            Bracket
        </Link>
    )
    if (detail.isPending) return <LoadingScreen label="Loading the game…" />
    if (detail.isError) {
        return (
            <section className="mx-auto max-w-2xl space-y-4">
                {back}
                <ErrorMessage error={detail.error} />
            </section>
        )
    }

    const { game, teams } = detail.data
    const myTeamID = myTeam(league, user.id)?.id
    const title = matchup(game)

    return (
        <section className="mx-auto max-w-2xl space-y-6">
            <title>{`${title} · ${league.name}`}</title>
            <div className="space-y-1">
                {back}
                <h1 className="text-2xl font-bold">{title}</h1>
                <p className="text-muted-foreground">{roundLabels[game.round]}</p>
            </div>
            <div className="rounded-lg border bg-card px-3 py-2">
                <GameCard game={game} />
            </div>
            {teams.map((team) => (
                <div key={team.school.id} className="space-y-2">
                    <h2 className="text-lg font-semibold">
                        {team.school.seed} {team.school.name}
                    </h2>
                    <ul className="divide-y rounded-lg border bg-card">
                        {team.players.map((line) => (
                            <li key={line.player.id}>
                                <PlayerLine
                                    line={line}
                                    isMine={
                                        myTeamID !== undefined && line.fantasyTeamID === myTeamID
                                    }
                                    owner={
                                        league.teams.find(
                                            (entry) => entry.id === line.fantasyTeamID,
                                        )?.name
                                    }
                                    href={`/leagues/${league.id}/players/${line.player.id}`}
                                />
                            </li>
                        ))}
                    </ul>
                </div>
            ))}
            <p className="text-sm text-muted-foreground">
                {game.status === 'scheduled'
                    ? 'Bold players are on your roster now.'
                    : 'Bold players were on your team when the game tipped off.'}
            </p>
        </section>
    )
}

/** A player's fantasy points, the stats behind them, and the fantasy team he counts for. */
function PlayerLine({
    line,
    isMine,
    owner,
    href,
}: {
    line: GamePlayerLine
    isMine: boolean
    owner: string | undefined
    href: string
}) {
    const caption = [line.stats ? statLine(line.stats) : 'No stats yet']
    if (!isMine && owner) caption.push(owner)
    return (
        <div className="flex items-center gap-3 px-3 py-2">
            <PositionBadge position={line.position} />
            <div className="min-w-0 flex-1">
                <p className="flex items-center gap-2">
                    <Link to={href} className={cn(isMine && 'font-bold')}>
                        {line.player.name}
                    </Link>
                    {isMine && line.isStarter !== undefined && (
                        <Badge variant={line.isStarter ? 'highlight' : 'secondary'}>
                            {line.isStarter ? 'Starter' : 'Bench'}
                        </Badge>
                    )}
                </p>
                <p className="truncate text-sm text-muted-foreground">{caption.join(' · ')}</p>
            </div>
            {line.fantasyPoints !== undefined && (
                <span className={cn('tabular-nums', isMine && 'font-bold')}>
                    {points(line.fantasyPoints)}
                </span>
            )}
        </div>
    )
}
