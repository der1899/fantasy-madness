import { z } from './zod'
import { AuthResponse, UserResponse, type LoginRequest, type SignupRequest } from './schemas/auth'
import type { Id } from './schemas/common'
import { InvitePreviewResponse, normalizedInviteCode } from './schemas/invite'
import {
    LeagueResponse,
    LeagueStatus,
    type CreateLeagueRequest,
    type JoinLeagueRequest,
    type LeagueSettings,
    type UpdateSettingsRequest,
} from './schemas/league'

export type HTTPMethod = 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE'

/**
 * One REST call: method, path, optional query and JSON body, and the schema
 * the response is checked against (docs/System_Architecture.md §4.3).
 * Mirrors the iOS `Endpoint<Response>`.
 */
export interface Endpoint<Result> {
    method: HTTPMethod
    /** Absolute path on the API server, such as `/leagues`. */
    path: string
    query?: Record<string, string | number | boolean | undefined>
    body?: unknown
    response: z.ZodType<Result, unknown>
}

/** For calls that answer `204 No Content`. */
export const NoContent = z.undefined()

const segment = encodeURIComponent

// Auth

export function signup(request: SignupRequest): Endpoint<AuthResponse> {
    return { method: 'POST', path: '/auth/signup', body: request, response: AuthResponse }
}

export function login(request: LoginRequest): Endpoint<AuthResponse> {
    return { method: 'POST', path: '/auth/login', body: request, response: AuthResponse }
}

export const me: Endpoint<UserResponse> = { method: 'GET', path: '/me', response: UserResponse }

// Leagues

/** Leagues the user has a team in. */
export const leagues: Endpoint<LeagueResponse[]> = {
    method: 'GET',
    path: '/leagues',
    response: z.array(LeagueResponse),
}

export function league(id: Id): Endpoint<LeagueResponse> {
    return { method: 'GET', path: `/leagues/${segment(id)}`, response: LeagueResponse }
}

export function createLeague(request: CreateLeagueRequest): Endpoint<LeagueResponse> {
    return { method: 'POST', path: '/leagues', body: request, response: LeagueResponse }
}

/** Commissioner only, during setup. */
export function updateSettings(settings: LeagueSettings, leagueID: Id): Endpoint<LeagueResponse> {
    const body: UpdateSettingsRequest = { settings }
    return {
        method: 'PATCH',
        path: `/leagues/${segment(leagueID)}/settings`,
        body,
        response: LeagueResponse,
    }
}

/** Commissioner only: fills every open spot with a CPU team. */
export function fillWithCPUTeams(leagueID: Id): Endpoint<LeagueResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/cpu-teams`,
        response: LeagueResponse,
    }
}

/** Commissioner only: the old code stops working. */
export function newInviteCode(leagueID: Id): Endpoint<LeagueResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/invite-code`,
        response: LeagueResponse,
    }
}

// Invites

export function invitePreview(code: string): Endpoint<InvitePreviewResponse> {
    return {
        method: 'GET',
        path: `/invites/${segment(normalizedInviteCode(code))}`,
        response: InvitePreviewResponse,
    }
}

export function joinLeague(code: string, request: JoinLeagueRequest): Endpoint<LeagueResponse> {
    return {
        method: 'POST',
        path: `/invites/${segment(normalizedInviteCode(code))}/join`,
        body: request,
        response: LeagueResponse,
    }
}

// Draft

/**
 * What the web app relies on from the draft room `POST …/draft/start` returns.
 * The full `DraftResponse` schema (and its contract fixture) comes with the
 * draft room in slice W5.
 */
export const DraftStarted = z.object({ status: LeagueStatus })

/** Commissioner only, once every spot is filled and a tournament is loaded. */
export function startDraft(leagueID: Id): Endpoint<z.infer<typeof DraftStarted>> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/draft/start`,
        response: DraftStarted,
    }
}
