import { Link } from 'react-router'
import type { BracketGame } from '@/api/schemas/tournament'
import { cn } from '@/lib/utils'
import { matchup } from './rounds'

const tipOffFormat = new Intl.DateTimeFormat(undefined, {
    weekday: 'short',
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
})

/**
 * One bracket game: tip-off time, Live, or Final; the region before the
 * Final Four; then each school's seed, name, and score, with the winner in
 * bold. Mirrors the iOS `BracketGameRow`.
 */
export function GameCard({ game }: { game: BracketGame }) {
    const region = game.teams[0]?.school.region
    const showsRegion = game.round !== 'finalFour' && game.round !== 'championship'
    return (
        <div className="space-y-1">
            <div className="flex justify-between gap-2 text-xs">
                {game.status === 'scheduled' ? (
                    <span className="text-muted-foreground">
                        {tipOffFormat.format(game.tipOff)}
                    </span>
                ) : game.status === 'inProgress' ? (
                    <span className="font-semibold text-destructive">Live</span>
                ) : (
                    <span className="font-semibold text-muted-foreground">Final</span>
                )}
                {showsRegion && region && <span className="text-muted-foreground">{region}</span>}
            </div>
            {game.teams.map((team) => {
                const isWinner = game.winnerID === team.school.id
                const isLoser = game.winnerID !== undefined && !isWinner
                return (
                    <div
                        key={team.school.id}
                        className={cn(
                            'flex items-center gap-2',
                            isWinner && 'font-bold',
                            isLoser && 'text-muted-foreground',
                        )}
                    >
                        <span className="w-5 text-right text-xs tabular-nums text-muted-foreground">
                            {team.school.seed}
                        </span>
                        <span className="min-w-0 flex-1 truncate">{team.school.name}</span>
                        {team.score !== undefined && (
                            <span className="tabular-nums">{team.score}</span>
                        )}
                    </div>
                )
            })}
        </div>
    )
}

/**
 * A game card that opens the game page. `bracketSearch` is the bracket's
 * `?round=`, so the game page's Bracket link returns to the same round.
 */
export function GameLink({
    game,
    roundLabel,
    bracketSearch,
    className,
}: {
    game: BracketGame
    roundLabel: string
    bracketSearch: string
    className?: string
}) {
    return (
        <Link
            to={`games/${game.id}`}
            state={{ bracketSearch }}
            className={cn(
                'block rounded-lg border bg-card px-3 py-2 text-card-foreground no-underline hover:bg-muted',
                className,
            )}
        >
            {/* Read first, ahead of the card's own text (which stays part of the name). */}
            <span className="sr-only">{`${matchup(game)}, ${roundLabel}: `}</span>
            <GameCard game={game} />
        </Link>
    )
}
