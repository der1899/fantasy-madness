import { describe, expect, it } from 'vitest'
import {
    defaultSettings,
    rosterMaximum,
    seedMultiplierExplanation,
    unlockDelayLabel,
} from './settings'

describe('league settings rules (mirroring FantasyCore)', () => {
    it('defaults to 10-player rosters, or 6 for leagues over 16 teams', () => {
        expect(defaultSettings(10).rosterSize).toBe(10)
        expect(defaultSettings(17).rosterSize).toBe(6)
        expect(defaultSettings(10).statValues.turnover).toBe(-1)
    })

    it('caps rosters at 20 in the form, or 6 for leagues over 16 teams', () => {
        expect(rosterMaximum(16)).toBe(20)
        expect(rosterMaximum(17)).toBe(6)
    })

    it.each([
        [0, 'Right away'],
        [45, '45 min'],
        [60, '1 hr'],
        [90, '1 hr 30 min'],
    ])('labels an unlock delay of %i minutes as "%s"', (minutes, label) => {
        expect(unlockDelayLabel(minutes)).toBe(label)
    })

    it('explains the seed multiplier with a worked example', () => {
        expect(seedMultiplierExplanation({ isEnabled: true, value: 0.25 })).toBe(
            'Lower seeds score more. A 1 seed’s points count ×1, and each seed line lower adds 0.25, up to ×4.75 for a 16 seed. For example, 10 points from a 12 seed count as 10 × 3.75 = 37.5.',
        )
        expect(seedMultiplierExplanation({ isEnabled: false, value: 0.25 })).toBe(
            'Every player’s points count the same, whatever their seed.',
        )
    })
})
