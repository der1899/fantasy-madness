import { describe, expect, it } from 'vitest'
import type { TeamResponse } from '@/api/schemas/league'
import { snakeOrder } from './snakeOrder'

function makeTeams(count: number): TeamResponse[] {
    // Given out of order, to check they're sorted by draft position.
    return Array.from({ length: count }, (_, index) => ({
        id: `T${index + 1}`,
        name: `Team ${index + 1}`,
        isCPU: true,
        draftPosition: index + 1,
    })).reverse()
}

describe('snakeOrder (the Swift DraftTests cases)', () => {
    it('reverses every other round', () => {
        const order = snakeOrder(makeTeams(3), 3)
        expect(order.map((slot) => slot.teamID)).toEqual([
            'T1',
            'T2',
            'T3',
            'T3',
            'T2',
            'T1',
            'T1',
            'T2',
            'T3',
        ])
        expect(order.map((slot) => slot.overall)).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9])
        expect(order[4]).toMatchObject({ round: 2, pickInRound: 2 })
    })

    it('is empty without rounds or drafted teams', () => {
        expect(snakeOrder(makeTeams(3), 0)).toEqual([])
        expect(snakeOrder([{ id: 'T1', name: 'Team', isCPU: false }], 3)).toEqual([])
    })
})
