import type { LeagueResponse } from '@/api/schemas/league'
import { defaultSettings } from '@/features/leagues/settings'
import { commish } from './renderApp'

export const friend = { id: '00000000-0000-0000-0000-000000000009', username: 'friend' }

/** A league in setup with the commissioner's team, as the server sends it. */
export function makeLeague(overrides: Partial<LeagueResponse> & { id: string }): LeagueResponse {
    return {
        name: 'Office Pool',
        status: 'setup',
        commissionerUserID: commish.id,
        settings: defaultSettings(4),
        teams: [{ id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false }],
        inviteCode: 'ABCD2345',
        ...overrides,
    }
}
