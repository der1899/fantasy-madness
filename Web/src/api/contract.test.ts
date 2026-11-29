import { describe, expect, it } from 'vitest'
import { z } from './zod'
import { AuthResponse, UserResponse } from './schemas/auth'
import { APIErrorResponse } from './schemas/error'
import { DraftResponse } from './schemas/draft'
import { InvitePreviewResponse } from './schemas/invite'
import { LeagueResponse } from './schemas/league'
import { PlayerDetailResponse, PlayerListResponse } from './schemas/players'
import { SimulationStatusResponse } from './schemas/simulation'
import { StandingsResponse } from './schemas/standings'
import { TeamDetailResponse, TeamRoundsResponse } from './schemas/teams'
import { BracketResponse, GameDetailResponse, TournamentResponse } from './schemas/tournament'
import { WaiverClaimResponse, WaiversResponse } from './schemas/waivers'

/**
 * Contract tests (docs/Web_Client_Plan.md §4). The server's
 * `ContractFixtureTests` writes real response bodies to `contract-fixtures/`;
 * each one must parse with its schema, with no fields the schema doesn't know.
 */
const schemas: Record<string, z.ZodType> = {
    'auth-signup': AuthResponse,
    'auth-login': AuthResponse,
    me: UserResponse,
    'league-create': LeagueResponse,
    'league-update-settings': LeagueResponse,
    'league-cpu-teams': LeagueResponse,
    'league-show': LeagueResponse,
    'league-replace-invite-code': LeagueResponse,
    'leagues-list': z.array(LeagueResponse),
    'invite-preview': InvitePreviewResponse,
    'invite-join': LeagueResponse,
    'error-unauthorized': APIErrorResponse,
    'error-invalid-settings': APIErrorResponse,
    'error-invalid-invite': APIErrorResponse,
    'error-not-your-turn': APIErrorResponse,
    'draft-show': DraftResponse,
    'draft-pick': DraftResponse,
    'players-available': PlayerListResponse,
    'players-fits-team': PlayerListResponse,
    'team-show': TeamDetailResponse,
    'team-rounds': TeamRoundsResponse,
    'player-detail': PlayerDetailResponse,
    'waiver-claim': WaiverClaimResponse,
    'waivers-show': WaiversResponse,
    'tournament-show': TournamentResponse,
    'tournament-bracket': BracketResponse,
    'game-detail': GameDetailResponse,
    'standings-show': StandingsResponse,
    'error-no-tournament': APIErrorResponse,
    'error-leagues-in-progress': APIErrorResponse,
    'sim-start': TournamentResponse,
    'sim-status': SimulationStatusResponse,
    'sim-speed': SimulationStatusResponse,
    'sim-advance': SimulationStatusResponse,
}

const fixtures = Object.fromEntries(
    Object.entries(
        import.meta.glob<unknown>('../../contract-fixtures/*.json', {
            eager: true,
            import: 'default',
        }),
    ).map(([path, body]) => [path.replace(/^.*\//, '').replace(/\.json$/, ''), body]),
)

describe('contract fixtures', () => {
    it('has a schema for every fixture and a fixture for every schema', () => {
        expect(Object.keys(fixtures).sort()).toEqual(Object.keys(schemas).sort())
    })

    it.each(Object.entries(schemas))('%s parses with its schema', (name, schema) => {
        const result = schema.safeParse(fixtures[name])

        expect(result.success, result.error && z.prettifyError(result.error)).toBe(true)
        // Zod drops keys a schema doesn't list, so any key that's missing
        // after parsing is a field the server added.
        expect(keyPaths(result.data)).toEqual(keyPaths(fixtures[name]))
    })
})

/** Every object key in `value`, as dotted paths (array elements use `[]`). */
function keyPaths(value: unknown, prefix = ''): string[] {
    if (Array.isArray(value)) {
        return [...new Set(value.flatMap((element) => keyPaths(element, `${prefix}[]`)))].sort()
    }
    if (value !== null && typeof value === 'object' && !(value instanceof Date)) {
        return Object.entries(value)
            .flatMap(([key, child]) => [`${prefix}${key}`, ...keyPaths(child, `${prefix}${key}.`)])
            .sort()
    }
    return []
}
