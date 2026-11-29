import { z } from '../zod'

/** Error codes the server can send in `APIErrorResponse.code`. Mirrors FantasyCore `APIErrorCode`. */
export const APIErrorCode = {
    invalidSettings: 'invalid_settings',
    invalidInvite: 'invalid_invite',
    noTournament: 'no_tournament',
    tournamentStarted: 'tournament_started',
    leaguesInProgress: 'leagues_in_progress',
} as const

/**
 * The body of every error response. `reason` and `details` are written for
 * users and safe to show as-is. Mirrors FantasyCore `ErrorAPI.swift`.
 */
export const APIErrorResponse = z.object({
    error: z.boolean(),
    reason: z.string(),
    code: z.string().optional(),
    details: z.array(z.string()),
})
export type APIErrorResponse = z.infer<typeof APIErrorResponse>
