import type {
    DropWaitPeriod,
    LeagueSettings,
    LineupMode,
    PickTimer,
    SeedMultiplier,
} from '@/api/schemas/league'

/**
 * League settings rules and words the form needs. Ranges and defaults mirror
 * FantasyCore `LeagueSettings.swift`; labels mirror the iOS app's
 * `SettingsLabels.swift` and `LeagueSettingsForm.swift`. The server checks
 * every setting (RULES.md §1–§7); these only bound the form's controls.
 */

export const teamCountRange = { min: 2, max: 64 } as const
export const unlockDelayRange = { min: 0, max: 360, step: 15 } as const
export const largeLeagueThreshold = 16
export const largeLeagueMaxRosterSize = 6
export const defaultRosterSize = 10
/** RULES.md sets no maximum for 16 teams or fewer; this only keeps the control sensible, as on iOS. */
export const rosterStepperMaximum = 20

/** ×0.25 to ×2, in steps of 0.25. Mirrors `SeedMultiplier.allowedValues`. */
export const seedMultiplierValues = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

export const starterPositions: Record<LineupMode, string[]> = {
    strict: ['PG', 'SG', 'SF', 'PF', 'C'],
    simple: ['G', 'G', 'F', 'F', 'C'],
}

/** Mirrors `LeagueSettings.defaults(teamCount:)`. */
export function defaultSettings(teamCount = 10): LeagueSettings {
    return {
        teamCount,
        rosterSize: teamCount > largeLeagueThreshold ? largeLeagueMaxRosterSize : defaultRosterSize,
        lineupMode: 'strict',
        statValues: { point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1 },
        seedMultiplier: { isEnabled: true, value: 0.25 },
        countsFirstFour: false,
        pickTimer: 60,
        unlockDelayMinutes: 0,
        dropWaitPeriod: 'untilNextBatch',
    }
}

export function starterCount(settings: LeagueSettings): number {
    return starterPositions[settings.lineupMode].length
}

export function benchSize(settings: LeagueSettings): number {
    return Math.max(settings.rosterSize - starterCount(settings), 0)
}

/** The largest roster the form offers (RULES.md §2: big leagues have a smaller cap). */
export function rosterMaximum(teamCount: number): number {
    return teamCount > largeLeagueThreshold ? largeLeagueMaxRosterSize : rosterStepperMaximum
}

export const lineupModeLabels: Record<LineupMode, string> = {
    strict: 'Strict (PG, SG, SF, PF, C)',
    simple: 'Simple (G, G, F, F, C)',
}

export const pickTimerOptions: PickTimer[] = [0, 30, 45, 60, 90, 120]

export function pickTimerLabel(timer: PickTimer): string {
    return timer === 0 ? 'Off' : `${timer} seconds`
}

export const dropWaitLabels: Record<DropWaitPeriod, string> = {
    instant: 'None',
    hours1: '1 hour',
    hours2: '2 hours',
    hours6: '6 hours',
    hours12: '12 hours',
    hours24: '24 hours',
    untilNextBatch: 'Until the next claims batch',
}

/** "Right away", "45 min", or "1 hr 30 min". */
export function unlockDelayLabel(minutes: number): string {
    if (minutes <= 0) {
        return 'Right away'
    }
    const hours = Math.floor(minutes / 60)
    const rest = minutes % 60
    return [hours > 0 ? `${hours} hr` : '', rest > 0 ? `${rest} min` : ''].filter(Boolean).join(' ')
}

/** Mirrors `SeedMultiplier.factor(forSeed:)` (RULES.md §5.2). */
export function seedFactor(multiplier: SeedMultiplier, seed: number): number {
    return multiplier.isEnabled ? 1 + (seed - 1) * multiplier.value : 1
}

/** The worked example under the scoring settings, as on iOS. */
export function seedMultiplierExplanation(multiplier: SeedMultiplier): string {
    if (!multiplier.isEnabled) {
        return 'Every player’s points count the same, whatever their seed.'
    }
    const factor = seedFactor(multiplier, 12)
    return (
        `Lower seeds score more. A 1 seed’s points count ×1, and each seed line lower adds ` +
        `${multiplier.value}, up to ×${seedFactor(multiplier, 16)} for a 16 seed. ` +
        `For example, 10 points from a 12 seed count as 10 × ${factor} = ${10 * factor}.`
    )
}
