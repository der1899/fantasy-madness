import type { DraftSlot } from '@/api/schemas/draft'
import type { TeamResponse } from '@/api/schemas/league'

/**
 * Every pick in the draft, in order: teams by draft position, reversing every
 * other round (RULES.md §4). Mirrors FantasyCore `Draft.snakeOrder`, for the
 * draft room's "up next" list. Teams without a draft position are left out.
 */
export function snakeOrder(teams: TeamResponse[], rounds: number): DraftSlot[] {
    const sorted = teams
        .filter((team) => team.draftPosition !== undefined)
        .sort((a, b) => (a.draftPosition ?? 0) - (b.draftPosition ?? 0))
    if (rounds <= 0 || sorted.length === 0) {
        return []
    }
    const order: DraftSlot[] = []
    for (let round = 1; round <= rounds; round++) {
        const roundTeams = round % 2 === 0 ? [...sorted].reverse() : sorted
        roundTeams.forEach((team, index) => {
            order.push({
                round,
                pickInRound: index + 1,
                overall: order.length + 1,
                teamID: team.id,
            })
        })
    }
    return order
}
