import type { TournamentRound } from '@/api/schemas/teams'
import type { BracketGame, BracketResponse } from '@/api/schemas/tournament'

/**
 * The earliest round with a game that isn't final; the last round once
 * everything is. Mirrors the iOS `BracketModel.currentRound`.
 */
export function currentRound(bracket: BracketResponse): TournamentRound | undefined {
    return (
        bracket.rounds.find((round) => round.games.some((game) => game.status !== 'final'))
            ?.round ?? bracket.rounds.at(-1)?.round
    )
}

/** "Oak Harbor Tech vs Lone Pine State". */
export function matchup(game: BracketGame): string {
    return game.teams.map((team) => team.school.name).join(' vs ')
}
