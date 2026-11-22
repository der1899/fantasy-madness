import { z } from '../zod'
import { Id } from './common'
import { Position } from './draft'

/** Player bodies. Mirrors FantasyCore `API/TournamentAPI.swift` and `Models/Stats.swift`. */

export const SchoolResponse = z.object({
    id: Id,
    name: z.string(),
    seed: z.number().int(),
    region: z.string(),
    isEliminated: z.boolean(),
})
export type SchoolResponse = z.infer<typeof SchoolResponse>

export const SeasonAverages = z.object({
    points: z.number(),
    rebounds: z.number(),
    assists: z.number(),
    steals: z.number(),
    blocks: z.number(),
    turnovers: z.number(),
})
export type SeasonAverages = z.infer<typeof SeasonAverages>

export const PlayerSummary = z.object({
    id: Id,
    name: z.string(),
    position: Position,
    school: SchoolResponse,
    seasonAverages: SeasonAverages,
    projectedPointsPerGame: z.number(),
    projectedTournamentPoints: z.number(),
    /** The fantasy team in this league that has him, if any. */
    fantasyTeamID: Id.optional(),
    /** Unowned but in a drop wait: add him by waiver claim (RULES.md §7). */
    isClaimOnly: z.boolean(),
})
export type PlayerSummary = z.infer<typeof PlayerSummary>

/** `GET /leagues/{id}/players`, best projected tournament points first. */
export const PlayerListResponse = z.object({
    /** Players matching the filters, before `limit` and `offset`. */
    total: z.number().int(),
    players: z.array(PlayerSummary),
    /** With `fitsTeam`: positions that team can still fill once its bench is full. */
    openPositions: z.array(Position).optional(),
})
export type PlayerListResponse = z.infer<typeof PlayerListResponse>

/** Filters for `GET /leagues/{id}/players`. Mirrors the iOS `PlayerQuery`. */
export interface PlayerQuery {
    position?: Position
    school?: Id
    eliminated?: boolean
    search?: string
    available?: boolean
    fitsTeam?: Id
    limit?: number
    offset?: number
}
