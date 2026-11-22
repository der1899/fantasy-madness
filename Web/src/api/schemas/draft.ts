import { z } from '../zod'
import { Id, IsoDate } from './common'
import { LeagueStatus, TeamResponse } from './league'

/** Draft bodies. Mirrors FantasyCore `API/DraftAPI.swift`, `Rules/Draft.swift` (`DraftSlot`), and `Models/Position.swift`. */

export const Position = z.enum(['PG', 'SG', 'SF', 'PF', 'C', 'G', 'F'])
export type Position = z.infer<typeof Position>

/** One pick's place in the draft. All numbers are 1-based. */
export const DraftSlot = z.object({
    round: z.number().int(),
    pickInRound: z.number().int(),
    overall: z.number().int(),
    teamID: Id,
})
export type DraftSlot = z.infer<typeof DraftSlot>

export const DraftPickResponse = z.object({
    slot: DraftSlot,
    playerID: Id.optional(),
    playerName: z.string().optional(),
    position: Position.optional(),
    isAutoPick: z.boolean(),
    pickedAt: IsoDate.optional(),
})
export type DraftPickResponse = z.infer<typeof DraftPickResponse>

/** The draft room: order, picks so far, and who's on the clock. */
export const DraftResponse = z.object({
    status: LeagueStatus,
    teams: z.array(TeamResponse),
    rounds: z.number().int(),
    picks: z.array(DraftPickResponse),
    /** Left out once the draft is complete. */
    currentPick: DraftSlot.optional(),
    /** Left out when the pick timer is off. */
    pickDeadline: IsoDate.optional(),
    isComplete: z.boolean(),
})
export type DraftResponse = z.infer<typeof DraftResponse>

export const MakePickRequest = z.object({ playerID: Id })
export type MakePickRequest = z.infer<typeof MakePickRequest>
