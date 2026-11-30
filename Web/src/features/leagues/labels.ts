import type { Position } from '@/api/schemas/draft'
import type { StatLine } from '@/api/schemas/players'
import type { TournamentRound } from '@/api/schemas/teams'
import type {
    LeagueResponse,
    LeagueStatus,
    SeedMultiplier,
    TeamResponse,
} from '@/api/schemas/league'

/** Words for showing league values, matching the iOS app's `SettingsLabels.swift`. */

export const statusLabels: Record<LeagueStatus, string> = {
    setup: 'Setting Up',
    drafting: 'Drafting',
    active: 'In Progress',
    complete: 'Complete',
}

/** "×0.25 per seed line" or "Off". */
export function seedMultiplierLabel(multiplier: SeedMultiplier): string {
    return multiplier.isEnabled ? `×${multiplier.value} per seed line` : 'Off'
}

/** The Draft tab becomes Standings once the draft is over. */
export function draftTabLabel(status: LeagueStatus): string {
    return status === 'setup' || status === 'drafting' ? 'Draft' : 'Standings'
}

/** "10 teams · 13 players", as on iOS. */
export function settingsSummary(settings: LeagueResponse['settings']): string {
    return `${settings.teamCount} teams · ${settings.rosterSize} players`
}

export function myTeam(league: LeagueResponse, userID: string): TeamResponse | undefined {
    return league.teams.find((team) => team.ownerUserID === userID)
}

export function openSpots(league: LeagueResponse): number {
    return Math.max(league.settings.teamCount - league.teams.length, 0)
}

/** The 8-character code format. Mirrors FantasyCore `InviteCode.length`. */
export const inviteCodeLength = 8

/** A link that opens the join page for `code` on this site. */
export function inviteLink(code: string): string {
    return `${window.location.origin}/join/${code}`
}

/** Mirrors the iOS `TournamentRound.label`. */
export const roundLabels: Record<TournamentRound, string> = {
    firstFour: 'First Four',
    roundOf64: 'Round of 64',
    roundOf32: 'Round of 32',
    sweet16: 'Sweet 16',
    elite8: 'Elite 8',
    finalFour: 'Final Four',
    championship: 'Championship',
}

/** Points to one decimal place, like the iOS app: "104.5". */
export function points(value: number): string {
    return value.toFixed(1)
}

/** A box score line: "20 PTS, 7 REB, 5 AST, 2 STL, 1 BLK, 3 TO". */
export function statLine(stats: StatLine): string {
    return `${stats.points} PTS, ${stats.rebounds} REB, ${stats.assists} AST, ${stats.steals} STL, ${stats.blocks} BLK, ${stats.turnovers} TO`
}

/** Written-out positions, as on iOS ("Point guard"). */
export const positionNames: Record<Position, string> = {
    PG: 'Point guard',
    SG: 'Shooting guard',
    SF: 'Small forward',
    PF: 'Power forward',
    C: 'Center',
    G: 'Guard',
    F: 'Forward',
}
