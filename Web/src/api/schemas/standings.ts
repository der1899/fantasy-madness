import { z } from '../zod'
import { Id } from './common'
import { LeagueStatus, TeamResponse } from './league'
import { TournamentRound } from './teams'

/** Standings bodies. Mirrors FantasyCore `API/StandingsAPI.swift`. */

export const RoundPoints = z.object({
    round: TournamentRound,
    starterPoints: z.number(),
    benchPoints: z.number(),
})
export type RoundPoints = z.infer<typeof RoundPoints>

/** One team's line in the standings (RULES.md §11). */
export const StandingRow = z.object({
    /** 1-based; tied teams share a rank (1, 1, 3). */
    rank: z.number().int(),
    team: TeamResponse,
    /** Decides the standings. */
    starterPoints: z.number(),
    /** The tiebreaker. */
    benchPoints: z.number(),
    /** Scoring rounds that have started, in order. */
    pointsByRound: z.array(RoundPoints),
    /** Rostered players whose school is still in the tournament. */
    playersAlive: z.number().int(),
    /** Projected points still to come from the current starters (RULES.md §5.3). */
    projectedPointsRemaining: z.number(),
})
export type StandingRow = z.infer<typeof StandingRow>

/** `GET /leagues/{id}/standings`. */
export const StandingsResponse = z.object({
    status: LeagueStatus,
    /** Best first. */
    rows: z.array(StandingRow),
    /** Set once the tournament is over; more than one means a tie (RULES.md §11). */
    champions: z.array(Id),
})
export type StandingsResponse = z.infer<typeof StandingsResponse>
