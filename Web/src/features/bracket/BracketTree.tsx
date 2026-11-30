import type { BracketResponse } from '@/api/schemas/tournament'
import { roundLabels } from '@/features/leagues/labels'
import { cn } from '@/lib/utils'
import { GameLink } from './GameCard'
import { slotCounts, treeLayout, treeRounds } from './layout'

/** Height of one Round of 64 spot; later spots are 2, 4, … times taller. */
const rowHeight = '6rem'
const rows = slotCounts.roundOf64

/**
 * The bracket for wide screens: the First Four, then every round from the
 * Round of 64 to the championship as a tree. Each game sits halfway between
 * the two games that fed it, with lines joining them. Spots whose game isn't
 * known yet show "To be decided".
 *
 * Each round is two layers on the same grid of rows: lines and empty spots
 * underneath (hidden from screen readers), and the list of games on top.
 */
export function BracketTree({
    bracket,
    bracketSearch,
}: {
    bracket: BracketResponse
    bracketSearch: string
}) {
    const firstFour = bracket.rounds.find((round) => round.round === 'firstFour')
    const columns = treeLayout(bracket)
    const grid = { gridTemplateRows: `repeat(${rows}, ${rowHeight})` }

    return (
        <div className="flex gap-12 overflow-x-auto pb-2">
            {firstFour && firstFour.games.length > 0 && (
                <div className="flex w-64 shrink-0 flex-col gap-2">
                    <h2 className="text-lg font-semibold">{roundLabels.firstFour}</h2>
                    <ul className="space-y-2" aria-label={roundLabels.firstFour}>
                        {firstFour.games.map((game) => (
                            <li key={game.id}>
                                <GameLink
                                    game={game}
                                    roundLabel={roundLabels.firstFour}
                                    bracketSearch={bracketSearch}
                                />
                            </li>
                        ))}
                    </ul>
                    <p className="text-sm text-muted-foreground">
                        First Four winners join the Round of 64.
                    </p>
                </div>
            )}
            <div className="flex gap-8">
                {columns.map(({ round, slots }, column) => {
                    const span = rows / slots.length
                    const label = roundLabels[round]
                    const hasNext = column < treeRounds.length - 1
                    const hasPrevious = column > 0
                    const place = (index: number) => ({
                        gridRow: `${index * span + 1} / span ${span}`,
                    })
                    return (
                        <div key={round} className="flex w-64 shrink-0 flex-col gap-2">
                            <h2 className="text-lg font-semibold">{label}</h2>
                            <div className="relative">
                                <div
                                    aria-hidden
                                    className="absolute inset-0 grid grid-cols-1"
                                    style={grid}
                                >
                                    {slots.map((game, index) => (
                                        <div key={index} className="relative" style={place(index)}>
                                            {game === undefined && (
                                                <div className="absolute inset-x-0 top-1/2 flex h-16 -translate-y-1/2 items-center justify-center rounded-lg border bg-card border-dashed text-sm text-muted-foreground">
                                                    To be decided
                                                </div>
                                            )}
                                            {hasPrevious && (
                                                <span className="absolute top-1/2 right-full w-4 border-t" />
                                            )}
                                            {hasNext && (
                                                <>
                                                    <span className="absolute top-1/2 left-full w-4 border-t" />
                                                    {/* Down from the top game of a pair, up from the bottom one, meeting where the next game sits. */}
                                                    <span
                                                        className={cn(
                                                            'absolute left-[calc(100%+1rem)] h-1/2 border-l',
                                                            index % 2 === 0 ? 'top-1/2' : 'top-0',
                                                        )}
                                                    />
                                                </>
                                            )}
                                        </div>
                                    ))}
                                </div>
                                <ul
                                    className="relative grid grid-cols-1"
                                    style={grid}
                                    aria-label={label}
                                >
                                    {slots.map(
                                        (game, index) =>
                                            game && (
                                                <li
                                                    key={game.id}
                                                    className="flex min-w-0 items-center"
                                                    style={place(index)}
                                                >
                                                    <GameLink
                                                        game={game}
                                                        roundLabel={label}
                                                        bracketSearch={bracketSearch}
                                                        className="w-full"
                                                    />
                                                </li>
                                            ),
                                    )}
                                </ul>
                            </div>
                        </div>
                    )
                })}
            </div>
        </div>
    )
}
