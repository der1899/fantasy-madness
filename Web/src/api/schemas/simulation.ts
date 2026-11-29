import { z } from '../zod'
import type { Id } from './common'
import { IsoDate } from './common'
import type { StatLine } from './players'
import { TournamentRound } from './teams'

/** Simulation controls (`/admin/sim`). Mirrors FantasyCore `API/TournamentAPI.swift`. */

/** `GET /admin/sim` and the answer to every simulation control. */
export const SimulationStatusResponse = z.object({
    /** See `TournamentResponse.seed`: very large seeds can't be shown exactly. */
    seed: z.number().optional(),
    /** The simulated clock's current time. */
    simulatedTime: IsoDate,
    /** 0 is paused; 60 means one real minute is one tournament hour. */
    speed: z.number(),
    eventsPlayed: z.number().int(),
    currentRound: TournamentRound.optional(),
    /** The next tip-off or final; left out once the tournament is over. */
    nextEventAt: IsoDate.optional(),
    isComplete: z.boolean(),
})
export type SimulationStatusResponse = z.infer<typeof SimulationStatusResponse>

export type AdvanceMode = 'nextEvent' | 'endOfRound' | 'hours' | 'endOfTournament'

export interface AdvanceSimulationRequest {
    mode: AdvanceMode
    /** With `hours`. */
    hours?: number
}

export interface StartSimulationRequest {
    /** The same seed always plays out the same way. */
    seed?: number
    /** Needed while a league is drafting or later; those leagues go back to setup. */
    force?: boolean
}

/** Replaces one player's box score for one game (RULES.md §5.4). */
export interface StatCorrectionRequest {
    playerID: Id
    gameID: Id
    stats: StatLine
}
