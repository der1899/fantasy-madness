import { describe, expect, it } from 'vitest'
import type { RosterPlayer } from '@/api/schemas/teams'
import type { Position } from '@/api/schemas/draft'
import {
    bench,
    candidates,
    hasChanges,
    lineupDraft,
    lineupRequest,
    move,
    moveToBench,
    playerIn,
} from './lineupDraft'
import { canFill } from './positions'

function rp(id: string, position: Position, starterIndex?: number, isLocked = false): RosterPlayer {
    return {
        player: {
            id,
            name: id,
            position,
            school: { id: `S${id}`, name: 'U', seed: 1, region: 'East', isEliminated: false },
            seasonAverages: {
                points: 0,
                rebounds: 0,
                assists: 0,
                steals: 0,
                blocks: 0,
                turnovers: 0,
            },
            projectedPointsPerGame: 0,
            projectedTournamentPoints: 0,
            isClaimOnly: false,
        },
        starterIndex,
        isLocked,
    }
}

const strict: Position[] = ['PG', 'SG', 'SF', 'PF', 'C']

describe('canFill (mirrors Position.canFill)', () => {
    it.each([
        ['PG', 'PG', true],
        ['G', 'PG', true],
        ['PG', 'G', true],
        ['PG', 'SG', false],
        ['F', 'PF', true],
        ['C', 'F', false],
    ] as const)('%s can fill %s: %s', (position, slot, expected) => {
        expect(canFill(position, slot)).toBe(expected)
    })
})

describe('lineup draft (mirrors the iOS LineupDraft)', () => {
    const players = [
        rp('pg', 'PG', 0),
        rp('g', 'G', 1),
        rp('sf', 'SF', 2),
        rp('pf', 'PF', 3),
        rp('c', 'C', 4),
        rp('g2', 'G'),
        rp('c2', 'C'),
    ]

    it('offers unlocked players who can play the slot', () => {
        const draft = lineupDraft(strict, players)
        expect(candidates(draft, 0).map((entry) => entry.player.id)).toEqual(['g', 'g2'])
        expect(candidates(draft, 4).map((entry) => entry.player.id)).toEqual(['c2'])
    })

    it('swaps two players when each can play the other’s slot', () => {
        const draft = move(lineupDraft(strict, players), 'g', 0)
        expect(playerIn(draft, 0)?.player.id).toBe('g')
        expect(playerIn(draft, 1)).toBeUndefined()
        expect(bench(draft).map((entry) => entry.player.id)).toContain('pg')
    })

    it('benches the player moved out when he can’t play the other slot', () => {
        const draft = move(lineupDraft(strict, players), 'c2', 4)
        expect(playerIn(draft, 4)?.player.id).toBe('c2')
        expect(bench(draft).map((entry) => entry.player.id)).toContain('c')
        expect(hasChanges(draft)).toBe(true)
    })

    it('moves a starter from the bench into a slot, swapping with a G', () => {
        const draft = move(lineupDraft(strict, players), 'g2', 1)
        expect(playerIn(draft, 1)?.player.id).toBe('g2')
        expect(bench(draft).map((entry) => entry.player.id)).toContain('g')
    })

    it('won’t move locked players or into a locked player’s slot', () => {
        const locked = [rp('pg', 'PG', 0, true), rp('g2', 'G'), rp('c', 'C', 4)]
        const draft = lineupDraft(strict, locked)
        expect(candidates(draft, 0)).toEqual([])
        expect(moveToBench(draft, 'pg')).toBe(draft)
    })

    it('sends every player with a slot or the bench', () => {
        const draft = moveToBench(lineupDraft(strict, players), 'c')
        const request = lineupRequest(draft)
        expect(request.entries).toHaveLength(7)
        expect(
            request.entries.find((entry) => entry.playerID === 'c')?.starterIndex,
        ).toBeUndefined()
        expect(request.entries.find((entry) => entry.playerID === 'pg')?.starterIndex).toBe(0)
    })
})
