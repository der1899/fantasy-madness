import { describe, expect, it } from 'vitest'
import type { BracketGame, BracketResponse } from '@/api/schemas/tournament'
import { treeLayout } from './layout'

function school(region: string, seed: number) {
    return { id: `${region}-${seed}`, name: `${region} ${seed}`, seed, region, isEliminated: false }
}

function game(round: BracketGame['round'], ...teams: [string, number][]): BracketGame {
    return {
        id: `${round}-${teams.map(([region, seed]) => `${region}${seed}`).join('-')}`,
        round,
        tipOff: new Date('2026-03-19T18:00:00Z'),
        status: 'scheduled',
        teams: teams.map(([region, seed]) => ({ school: school(region, seed) })),
    }
}

function slotIDs(bracket: BracketResponse, round: string) {
    return treeLayout(bracket)
        .find((column) => column.round === round)
        ?.slots.map((entry) => entry?.id)
}

describe('bracket tree layout', () => {
    it('places Round of 64 games by region and seed, leaving unknown games empty', () => {
        const bracket: BracketResponse = {
            rounds: [
                {
                    round: 'roundOf64',
                    games: [
                        // Listed out of order; the 1 vs 16 game isn't known yet.
                        game('roundOf64', ['East', 8], ['East', 9]),
                        game('roundOf64', ['East', 2], ['East', 15]),
                        game('roundOf64', ['West', 1], ['West', 16]),
                    ],
                },
            ],
        }

        const slots = slotIDs(bracket, 'roundOf64')
        expect(slots).toHaveLength(32)
        expect(slots?.[0]).toBeUndefined()
        expect(slots?.[1]).toBe('roundOf64-East8-East9')
        expect(slots?.[7]).toBe('roundOf64-East2-East15')
        expect(slots?.[8]).toBe('roundOf64-West1-West16')
    })

    it('puts each later game between the two games that fed it', () => {
        const bracket: BracketResponse = {
            rounds: [
                { round: 'roundOf64', games: [game('roundOf64', ['East', 1], ['East', 16])] },
                {
                    round: 'roundOf32',
                    games: [
                        game('roundOf32', ['East', 2], ['East', 7]),
                        game('roundOf32', ['East', 1], ['East', 9]),
                    ],
                },
                { round: 'sweet16', games: [game('sweet16', ['East', 3], ['East', 2])] },
                { round: 'elite8', games: [game('elite8', ['East', 1], ['East', 2])] },
            ],
        }

        expect(slotIDs(bracket, 'roundOf32')?.slice(0, 4)).toEqual([
            'roundOf32-East1-East9',
            undefined,
            undefined,
            'roundOf32-East2-East7',
        ])
        expect(slotIDs(bracket, 'sweet16')?.slice(0, 2)).toEqual([undefined, 'sweet16-East3-East2'])
        expect(slotIDs(bracket, 'elite8')?.[0]).toBe('elite8-East1-East2')
    })

    it('keeps the regions that meet in the Final Four next to each other', () => {
        const regions = ['East', 'West', 'South', 'Midwest']
        const bracket: BracketResponse = {
            rounds: [
                {
                    round: 'elite8',
                    games: regions.map((region) => game('elite8', [region, 1], [region, 2])),
                },
                {
                    round: 'finalFour',
                    games: [
                        game('finalFour', ['East', 1], ['South', 1]),
                        game('finalFour', ['West', 1], ['Midwest', 2]),
                    ],
                },
            ],
        }

        expect(slotIDs(bracket, 'elite8')).toEqual([
            'elite8-East1-East2',
            'elite8-South1-South2',
            'elite8-West1-West2',
            'elite8-Midwest1-Midwest2',
        ])
        expect(slotIDs(bracket, 'finalFour')).toEqual([
            'finalFour-East1-South1',
            'finalFour-West1-Midwest2',
        ])
    })

    it('still shows a game that doesn’t fit the usual bracket, in the first free spot', () => {
        const bracket: BracketResponse = {
            rounds: [
                { round: 'roundOf64', games: [game('roundOf64', ['East', 17], ['East', 18])] },
            ],
        }

        expect(slotIDs(bracket, 'roundOf64')?.[0]).toBe('roundOf64-East17-East18')
    })
})
