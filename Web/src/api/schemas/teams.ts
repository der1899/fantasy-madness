import { z } from '../zod'
import { Id } from './common'
import { Position } from './draft'
import { TeamResponse } from './league'
import { PlayerSummary, SchoolResponse } from './players'

/** Team page bodies. Mirrors FantasyCore `API/RosterAPI.swift`, `API/StandingsAPI.swift`, and `Models/Tournament.swift`. */

export const TournamentRound = z.enum([
    'firstFour',
    'roundOf64',
    'roundOf32',
    'sweet16',
    'elite8',
    'finalFour',
    'championship',
])
export type TournamentRound = z.infer<typeof TournamentRound>

export const PlayerReference = z.object({ id: Id, name: z.string() })
export type PlayerReference = z.infer<typeof PlayerReference>

export const RosterPlayer = z.object({
    player: PlayerSummary,
    /** Index into `starterPositions`; left out on the bench. */
    starterIndex: z.number().int().optional(),
    /** Locked players can't be moved or dropped (RULES.md §6). */
    isLocked: z.boolean(),
})
export type RosterPlayer = z.infer<typeof RosterPlayer>

/** Points a player has earned for this team, including players since dropped. */
export const PlayerContribution = z.object({
    player: PlayerReference,
    starterPoints: z.number(),
    benchPoints: z.number(),
    isOnRoster: z.boolean(),
})
export type PlayerContribution = z.infer<typeof PlayerContribution>

/** `GET /leagues/{id}/teams/{teamID}`. */
export const TeamDetailResponse = z.object({
    team: TeamResponse,
    /** The league's starting slots in order (RULES.md §2). */
    starterPositions: z.array(Position),
    players: z.array(RosterPlayer),
    openSpots: z.number().int(),
    /** Most points first. */
    contributions: z.array(PlayerContribution),
})
export type TeamDetailResponse = z.infer<typeof TeamDetailResponse>

export const RoundLineupPlayer = z.object({
    player: PlayerReference,
    position: Position,
    school: SchoolResponse,
    /** Where he sat when his game tipped off. */
    isStarter: z.boolean(),
    /** Left out until his game has a box score. */
    points: z.number().optional(),
    isOnRoster: z.boolean(),
})
export type RoundLineupPlayer = z.infer<typeof RoundLineupPlayer>

export const TeamRoundResponse = z.object({
    round: TournamentRound,
    starterPoints: z.number(),
    benchPoints: z.number(),
    /** Starters first, in lineup order, then the bench. */
    players: z.array(RoundLineupPlayer),
})
export type TeamRoundResponse = z.infer<typeof TeamRoundResponse>

/** `GET …/teams/{teamID}/rounds`: each scoring round that has started, in order. */
export const TeamRoundsResponse = z.object({ rounds: z.array(TeamRoundResponse) })
export type TeamRoundsResponse = z.infer<typeof TeamRoundsResponse>
