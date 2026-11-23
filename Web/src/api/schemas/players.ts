import { z } from '../zod'
import { Id, IsoDate } from './common'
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

export const GameStatus = z.enum(['scheduled', 'inProgress', 'final'])
export type GameStatus = z.infer<typeof GameStatus>

/** One game's raw stats. Mirrors FantasyCore `StatLine`. */
export const StatLine = z.object({
    points: z.number().int(),
    rebounds: z.number().int(),
    assists: z.number().int(),
    steals: z.number().int(),
    blocks: z.number().int(),
    turnovers: z.number().int(),
})
export type StatLine = z.infer<typeof StatLine>

export const GameLogEntry = z.object({
    gameID: Id,
    round: z.enum([
        'firstFour',
        'roundOf64',
        'roundOf32',
        'sweet16',
        'elite8',
        'finalFour',
        'championship',
    ]),
    tipOff: IsoDate,
    status: GameStatus,
    opponent: SchoolResponse,
    /** Left out before the game has a box score. */
    stats: StatLine.optional(),
    /** Under the league's settings; left out without a box score or when the game doesn't count. */
    fantasyPoints: z.number().optional(),
})
export type GameLogEntry = z.infer<typeof GameLogEntry>

/** What a player has scored for one fantasy team (RULES.md §5.4). */
export const PlayerTeamPoints = z.object({
    teamID: Id,
    teamName: z.string(),
    starterPoints: z.number(),
    benchPoints: z.number(),
})
export type PlayerTeamPoints = z.infer<typeof PlayerTeamPoints>

/** `GET /leagues/{id}/players/{playerID}`. */
export const PlayerDetailResponse = z.object({
    player: PlayerSummary,
    /** Tournament games so far, in order. */
    gameLog: z.array(GameLogEntry),
    /** Most first, including teams that have since dropped him. */
    pointsByTeam: z.array(PlayerTeamPoints),
})
export type PlayerDetailResponse = z.infer<typeof PlayerDetailResponse>
