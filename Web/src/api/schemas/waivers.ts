import { z } from '../zod'
import { Id, IsoDate } from './common'
import { PlayerReference } from './teams'

/** Waiver claim bodies. Mirrors FantasyCore `API/RosterAPI.swift`. */

export const ClaimStatus = z.enum(['pending', 'awarded', 'failed'])
export type ClaimStatus = z.infer<typeof ClaimStatus>

export const WaiverClaimResponse = z.object({
    id: Id,
    teamID: Id,
    addPlayer: PlayerReference,
    dropPlayer: PlayerReference.optional(),
    /** Your order among your pending claims. */
    rank: z.number().int().optional(),
    submittedAt: IsoDate,
    status: ClaimStatus,
    failureReason: z.string().optional(),
    processedAt: IsoDate.optional(),
})
export type WaiverClaimResponse = z.infer<typeof WaiverClaimResponse>

/** An instant pickup or a waiver claim: add a player, optionally dropping one. */
export interface AddPlayerRequest {
    playerID: string
    dropPlayerID?: string
}
