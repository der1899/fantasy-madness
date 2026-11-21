import { z } from '../zod'
import { Id } from './common'

/**
 * League settings and `/leagues` bodies. Mirrors FantasyCore
 * `Models/LeagueSettings.swift`, `Models/Stats.swift` (`StatValues`),
 * `Models/Position.swift` (`LineupMode`), and `API/LeagueAPI.swift`.
 */

/** Where a league is in its life. */
export const LeagueStatus = z.enum(['setup', 'drafting', 'active', 'complete'])
export type LeagueStatus = z.infer<typeof LeagueStatus>

/** Which starting positions a league uses (RULES.md §2). */
export const LineupMode = z.enum(['strict', 'simple'])
export type LineupMode = z.infer<typeof LineupMode>

/** Seconds per draft pick; 0 is off. Swift sends the raw `Int`. */
export const PickTimer = z.literal([0, 30, 45, 60, 90, 120])
export type PickTimer = z.infer<typeof PickTimer>

export const DropWaitPeriod = z.enum([
    'instant',
    'hours1',
    'hours2',
    'hours6',
    'hours12',
    'hours24',
    'untilNextBatch',
])
export type DropWaitPeriod = z.infer<typeof DropWaitPeriod>

/** Fantasy points per stat. Swift `Decimal`s arrive as JSON numbers. */
export const StatValues = z.object({
    point: z.number(),
    rebound: z.number(),
    assist: z.number(),
    steal: z.number(),
    block: z.number(),
    turnover: z.number(),
})
export type StatValues = z.infer<typeof StatValues>

export const SeedMultiplier = z.object({
    isEnabled: z.boolean(),
    value: z.number(),
})
export type SeedMultiplier = z.infer<typeof SeedMultiplier>

export const LeagueSettings = z.object({
    teamCount: z.number().int(),
    rosterSize: z.number().int(),
    lineupMode: LineupMode,
    statValues: StatValues,
    seedMultiplier: SeedMultiplier,
    countsFirstFour: z.boolean(),
    pickTimer: PickTimer,
    unlockDelayMinutes: z.number().int(),
    // Optional when decoding on the server (defaults to untilNextBatch), but
    // always sent in responses.
    dropWaitPeriod: DropWaitPeriod,
})
export type LeagueSettings = z.infer<typeof LeagueSettings>

export const TeamResponse = z.object({
    id: Id,
    name: z.string(),
    /** Left out for CPU teams. */
    ownerUserID: Id.optional(),
    isCPU: z.boolean(),
    /** Set when the draft starts (RULES.md §4). */
    draftPosition: z.number().int().optional(),
})
export type TeamResponse = z.infer<typeof TeamResponse>

/** A league as its members see it. */
export const LeagueResponse = z.object({
    id: Id,
    name: z.string(),
    status: LeagueStatus,
    commissionerUserID: Id,
    settings: LeagueSettings,
    teams: z.array(TeamResponse),
    /** Only sent to the commissioner. */
    inviteCode: z.string().optional(),
})
export type LeagueResponse = z.infer<typeof LeagueResponse>

export const CreateLeagueRequest = z.object({
    name: z.string(),
    /** The commissioner's own team name. */
    teamName: z.string(),
    /** The server uses its defaults for 10 teams when left out. */
    settings: LeagueSettings.optional(),
})
export type CreateLeagueRequest = z.infer<typeof CreateLeagueRequest>

export const JoinLeagueRequest = z.object({
    teamName: z.string(),
})
export type JoinLeagueRequest = z.infer<typeof JoinLeagueRequest>

export const UpdateSettingsRequest = z.object({
    settings: LeagueSettings,
})
export type UpdateSettingsRequest = z.infer<typeof UpdateSettingsRequest>
