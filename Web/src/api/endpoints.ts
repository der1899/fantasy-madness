import { z } from './zod'
import { AuthResponse, UserResponse, type LoginRequest, type SignupRequest } from './schemas/auth'
import type { Id } from './schemas/common'
import { InvitePreviewResponse, normalizedInviteCode } from './schemas/invite'
import { DraftResponse, type MakePickRequest } from './schemas/draft'
import { PlayerDetailResponse, PlayerListResponse, type PlayerQuery } from './schemas/players'
import {
    SimulationStatusResponse,
    type AdvanceSimulationRequest,
    type StartSimulationRequest,
    type StatCorrectionRequest,
} from './schemas/simulation'
import { StandingsResponse } from './schemas/standings'
import { TeamDetailResponse, TeamRoundsResponse } from './schemas/teams'
import { BracketResponse, GameDetailResponse, TournamentResponse } from './schemas/tournament'
import { WaiverClaimResponse, WaiversResponse, type AddPlayerRequest } from './schemas/waivers'
import {
    LeagueResponse,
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

/** The draft room: order, picks so far, and who's on the clock. */
export function draft(leagueID: Id): Endpoint<DraftResponse> {
    return { method: 'GET', path: `/leagues/${segment(leagueID)}/draft`, response: DraftResponse }
}

/** Commissioner only, once every spot is filled and a tournament is loaded. */
export function startDraft(leagueID: Id): Endpoint<DraftResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/draft/start`,
        response: DraftResponse,
    }
}

/** The owner of the team on the clock only (RULES.md §4). */
export function makePick(playerID: Id, leagueID: Id): Endpoint<DraftResponse> {
    const body: MakePickRequest = { playerID }
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/draft/picks`,
        body,
        response: DraftResponse,
    }
}

/** Commissioner only: auto-picks for the team on the clock (RULES.md §4). */
export function forceAutoPick(leagueID: Id): Endpoint<DraftResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/draft/force-autopick`,
        response: DraftResponse,
    }
}

// Players

/** Best projected tournament points first. */
export function players(leagueID: Id, query: PlayerQuery = {}): Endpoint<PlayerListResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/players`,
        query: { ...query },
        response: PlayerListResponse,
    }
}

// Teams

/** A team's roster, locks, and points by player. Members only. */
export function team(leagueID: Id, teamID: Id): Endpoint<TeamDetailResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/teams/${segment(teamID)}`,
        response: TeamDetailResponse,
    }
}

/** Each scoring round that has started: the lineup at tip-off and points. */
export function teamRounds(leagueID: Id, teamID: Id): Endpoint<TeamRoundsResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/teams/${segment(teamID)}/rounds`,
        response: TeamRoundsResponse,
    }
}

/** The owner only: every player with a starter slot or the bench. Unlocked players only (RULES.md §6). */
export function setLineup(
    leagueID: Id,
    teamID: Id,
    request: { entries: { playerID: Id; starterIndex?: number }[] },
): Endpoint<TeamDetailResponse> {
    return {
        method: 'PUT',
        path: `/leagues/${segment(leagueID)}/teams/${segment(teamID)}/lineup`,
        body: request,
        response: TeamDetailResponse,
    }
}

/** The owner only: drops an unlocked player (RULES.md §7). */
export function dropPlayer(leagueID: Id, teamID: Id, playerID: Id): Endpoint<TeamDetailResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/teams/${segment(teamID)}/drop`,
        body: { playerID },
        response: TeamDetailResponse,
    }
}

/** A player's details, tournament game log, and points by fantasy team. Members only. */
export function playerDetail(leagueID: Id, playerID: Id): Endpoint<PlayerDetailResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/players/${segment(playerID)}`,
        response: PlayerDetailResponse,
    }
}

/** The owner only: adds a free agent now, optionally dropping someone (RULES.md §7). */
export function addPlayer(
    leagueID: Id,
    teamID: Id,
    request: AddPlayerRequest,
): Endpoint<TeamDetailResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/teams/${segment(teamID)}/add`,
        body: request,
        response: TeamDetailResponse,
    }
}

/** A waiver claim for a player in a drop wait, processed in the next batch (RULES.md §7). */
export function submitClaim(
    leagueID: Id,
    request: AddPlayerRequest,
): Endpoint<WaiverClaimResponse> {
    return {
        method: 'POST',
        path: `/leagues/${segment(leagueID)}/waiver-claims`,
        body: request,
        response: WaiverClaimResponse,
    }
}

// Waivers

/** The waiver order, the user's pending claims, and the last batch's results. */
export function waivers(leagueID: Id): Endpoint<WaiversResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/waivers`,
        response: WaiversResponse,
    }
}

/** Cancels one of the user's pending claims. */
export function cancelClaim(leagueID: Id, claimID: Id): Endpoint<undefined> {
    return {
        method: 'DELETE',
        path: `/leagues/${segment(leagueID)}/waiver-claims/${segment(claimID)}`,
        response: NoContent,
    }
}

/** Sets the order the user's pending claims are tried in. */
export function reorderClaims(leagueID: Id, claimIDs: Id[]): Endpoint<WaiverClaimResponse[]> {
    return {
        method: 'PUT',
        path: `/leagues/${segment(leagueID)}/waiver-claims/order`,
        body: { claimIDs },
        response: z.array(WaiverClaimResponse),
    }
}

// Tournament and standings

/** The loaded tournament: current round, first tip-off, and whether it's over. */
export const tournament: Endpoint<TournamentResponse> = {
    method: 'GET',
    path: '/tournament',
    response: TournamentResponse,
}

/** Every game so far, by round. The same for every league. */
export const bracket: Endpoint<BracketResponse> = {
    method: 'GET',
    path: '/tournament/bracket',
    response: BracketResponse,
}

/** One game's box scores under the league's scoring. Members only. */
export function game(leagueID: Id, gameID: Id): Endpoint<GameDetailResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/games/${segment(gameID)}`,
        response: GameDetailResponse,
    }
}

/** Teams best first, and the champions once it's over (RULES.md §11). Members only. */
export function standings(leagueID: Id): Endpoint<StandingsResponse> {
    return {
        method: 'GET',
        path: `/leagues/${segment(leagueID)}/standings`,
        response: StandingsResponse,
    }
}

// Simulation (servers in simulation mode only; docs/System_Architecture.md §4.1)

/** The simulated clock, speed, and progress. Not found outside simulation mode. */
export const simulationStatus: Endpoint<SimulationStatusResponse> = {
    method: 'GET',
    path: '/admin/sim',
    response: SimulationStatusResponse,
}

/** Loads a mock tournament. Without `force`, refused while a league is drafting or later. */
export function startSimulation(request: StartSimulationRequest): Endpoint<TournamentResponse> {
    return { method: 'POST', path: '/admin/sim/start', body: request, response: TournamentResponse }
}

/** Moves tournament time forward; everything in between happens in order. */
export function advanceSimulation(
    request: AdvanceSimulationRequest,
): Endpoint<SimulationStatusResponse> {
    return {
        method: 'POST',
        path: '/admin/sim/advance',
        body: request,
        response: SimulationStatusResponse,
    }
}

/** 0 pauses the clock; 60 runs one tournament hour per real minute. */
export function setSimulationSpeed(speed: number): Endpoint<SimulationStatusResponse> {
    return {
        method: 'POST',
        path: '/admin/sim/speed',
        body: { speed },
        response: SimulationStatusResponse,
    }
}

/** Replaces a box score; every league's points update (RULES.md §5.4). */
export function correctStats(request: StatCorrectionRequest): Endpoint<undefined> {
    return {
        method: 'POST',
        path: '/admin/sim/stat-correction',
        body: request,
        response: NoContent,
    }
}
