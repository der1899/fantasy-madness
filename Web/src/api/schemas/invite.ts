import { z } from '../zod'
import { Id } from './common'
import { LeagueSettings, LeagueStatus } from './league'

/** What someone with an invite code sees before joining (`GET /invites/{code}`). Mirrors FantasyCore `InvitePreviewResponse`. */
export const InvitePreviewResponse = z.object({
    leagueID: Id,
    name: z.string(),
    status: LeagueStatus,
    commissionerUsername: z.string(),
    settings: LeagueSettings,
    teamCount: z.number().int(),
    /** True while the league is in setup and has open spots. */
    canJoin: z.boolean(),
})
export type InvitePreviewResponse = z.infer<typeof InvitePreviewResponse>

/** Uppercased and trimmed, so codes typed in lowercase still work. Mirrors FantasyCore `InviteCode.normalized`. */
export function normalizedInviteCode(code: string): string {
    return code.trim().toUpperCase()
}
