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
