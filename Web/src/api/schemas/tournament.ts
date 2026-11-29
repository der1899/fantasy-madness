import { z } from '../zod'
import { Id, IsoDate } from './common'
import { Position } from './draft'
import { GameStatus, SchoolResponse, StatLine } from './players'
import { PlayerReference, TournamentRound } from './teams'

/** Bracket and game bodies. Mirrors FantasyCore `API/TournamentAPI.swift`. */

/** `GET /tournament`. */
export const TournamentResponse = z.object({
    /**
     * Set for simulated tournaments. A 64-bit number from the server: one
     * above `Number.MAX_SAFE_INTEGER` arrives rounded, so it isn't an exact
     * integer here.
     */
    seed: z.number().optional(),
    /** The earliest round with a game that isn't final; left out once it's over. */
    currentRound: TournamentRound.optional(),
    isComplete: z.boolean(),
    firstTipOff: IsoDate.optional(),
    teamCount: z.number().int(),
    playerCount: z.number().int(),
})
export type TournamentResponse = z.infer<typeof TournamentResponse>

export const BracketTeam = z.object({
    school: SchoolResponse,
    /** Real basketball points; left out before tip-off. */
    score: z.number().int().optional(),
})
export type BracketTeam = z.infer<typeof BracketTeam>

export const BracketGame = z.object({
    id: Id,
    round: TournamentRound,
    tipOff: IsoDate,
    status: GameStatus,
    teams: z.array(BracketTeam),
    winnerID: Id.optional(),
})
export type BracketGame = z.infer<typeof BracketGame>

/** `GET /tournament/bracket`: games so far, by round in tournament order. */
export const BracketResponse = z.object({
    rounds: z.array(z.object({ round: TournamentRound, games: z.array(BracketGame) })),
})
export type BracketResponse = z.infer<typeof BracketResponse>

/** One player's line in a game's box score, under one league's scoring. */
export const GamePlayerLine = z.object({
    player: PlayerReference,
    position: Position,
    /** Left out until he has a box score for this game. */
    stats: StatLine.optional(),
    /** Left out without stats or when the round doesn't count (RULES.md §9). */
    fantasyPoints: z.number().optional(),
    /**
     * The fantasy team he counts for: once the game has started, the team
     * whose lineup had him at tip-off (RULES.md §5.4); before, the team that
     * has him now.
     */
    fantasyTeamID: Id.optional(),
    /** Whether he started for `fantasyTeamID`, at the same moment. */
    isStarter: z.boolean().optional(),
})
export type GamePlayerLine = z.infer<typeof GamePlayerLine>

/** `GET /leagues/{id}/games/{gameID}`. Members only. */
export const GameDetailResponse = z.object({
    game: BracketGame,
    /** In the same order as `game.teams`; best fantasy points first. */
    teams: z.array(z.object({ school: SchoolResponse, players: z.array(GamePlayerLine) })),
})
export type GameDetailResponse = z.infer<typeof GameDetailResponse>
