import type { TournamentRound } from '@/api/schemas/teams'
import type { BracketGame, BracketResponse } from '@/api/schemas/tournament'

/** The rounds drawn as a tree, after the First Four. */
export const treeRounds = [
    'roundOf64',
    'roundOf32',
    'sweet16',
    'elite8',
    'finalFour',
    'championship',
] as const satisfies readonly TournamentRound[]
export type TreeRound = (typeof treeRounds)[number]

/** Spots in each round; each spot is fed by two spots in the round before. */
export const slotCounts: Record<TreeRound, number> = {
    roundOf64: 32,
    roundOf32: 16,
    sweet16: 8,
    elite8: 4,
    finalFour: 2,
    championship: 1,
}

/**
 * Seeds in a region's bracket order, top to bottom. Neighbors meet in the
 * Round of 32 (1/16 plays 8/9), and so on. Mirrors FantasyCore
 * `MockTournament.roundOf64Pairings`, the standard NCAA bracket.
 */
const seedOrder = [1, 16, 8, 9, 5, 12, 4, 13, 6, 11, 3, 14, 7, 10, 2, 15]

export interface TreeColumn {
    round: TreeRound
    /** One entry per spot, top to bottom; `undefined` until that game is known. */
    slots: (BracketGame | undefined)[]
}

/**
 * Places each game in its spot in the tree, so lines can join every pair of
 * spots to the one they feed, even before later games exist. A game's spot
 * comes from its region and seeds. Regions go top to bottom in the order the
 * bracket lists them, with the two that meet in each Final Four game next to
 * each other.
 */
export function treeLayout(bracket: BracketResponse): TreeColumn[] {
    const regions = regionOrder(bracket)
    return treeRounds.map((round) => {
        const slots: (BracketGame | undefined)[] = Array.from({ length: slotCounts[round] })
        const games = bracket.rounds.find((entry) => entry.round === round)?.games ?? []
        const unplaced: BracketGame[] = []
        for (const game of games) {
            const slot = slotOf(game, round, regions)
            if (slot !== undefined && slot < slots.length && slots[slot] === undefined) {
                slots[slot] = game
            } else {
                unplaced.push(game)
            }
        }
        // Data that doesn't match the usual bracket still shows, in the first free spots.
        for (const game of unplaced) {
            const free = slots.indexOf(undefined)
            if (free !== -1) slots[free] = game
        }
        return { round, slots }
    })
}

function slotOf(game: BracketGame, round: TreeRound, regions: string[]): number | undefined {
    const school = game.teams[0]?.school
    if (!school) return undefined
    const region = regions.indexOf(school.region)
    const position = seedOrder.indexOf(school.seed)
    if (region === -1) return undefined
    if (round === 'finalFour') return Math.floor(region / 2)
    if (round === 'championship') return 0
    if (position === -1) return undefined
    const perRegion = slotCounts[round] / 4
    return region * perRegion + Math.floor((position * perRegion) / seedOrder.length)
}

function regionOrder(bracket: BracketResponse): string[] {
    const listed: string[] = []
    for (const round of bracket.rounds) {
        for (const game of round.games) {
            for (const team of game.teams) {
                if (round.round !== 'finalFour' && round.round !== 'championship') {
                    if (!listed.includes(team.school.region)) listed.push(team.school.region)
                }
            }
        }
    }
    // Once known, the Final Four decides which regions sit next to each other.
    const finalFour = bracket.rounds.find((round) => round.round === 'finalFour')?.games ?? []
    const paired = finalFour.flatMap((game) =>
        game.teams
            .map((team) => team.school.region)
            .sort((a, b) => listed.indexOf(a) - listed.indexOf(b)),
    )
    return [...new Set([...paired, ...listed])]
}
