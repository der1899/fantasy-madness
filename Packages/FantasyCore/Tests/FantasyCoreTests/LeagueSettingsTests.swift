import Foundation
import Testing
@testable import FantasyCore

@Suite("League settings (RULES.md §1, §2, §5.2)")
struct LeagueSettingsTests {
    @Test("Leagues of up to 16 teams default to 10 players")
    func smallLeagueDefaults() {
        let settings = LeagueSettings.defaults(teamCount: 16)
        #expect(settings.rosterSize == 10)
        #expect(settings.starterCount == 5)
        #expect(settings.benchSize == 5)
        #expect(settings.lineupMode == .strict)
        #expect(settings.statValues == .standard)
        #expect(settings.seedMultiplier == .standard)
        #expect(!settings.countsFirstFour)
        #expect(settings.pickTimer == .seconds60)
        #expect(settings.unlockDelayMinutes == 0)
        #expect(settings.validationErrors().isEmpty)
    }

    @Test("Leagues over 16 teams default to 6 players: 5 starters, 1 bench")
    func largeLeagueDefaults() {
        let settings = LeagueSettings.defaults(teamCount: 17)
        #expect(settings.rosterSize == 6)
        #expect(settings.benchSize == 1)
        #expect(settings.validationErrors().isEmpty)
    }

    @Test("Team count must be 2–64", arguments: [0, 1, 65, 100])
    func teamCountOutOfRange(count: Int) {
        let settings = LeagueSettings(teamCount: count, rosterSize: 6)
        #expect(settings.validationErrors().contains(.teamCountOutOfRange(count)))
    }

    @Test("Team count limits are valid", arguments: [2, 64])
    func teamCountLimits(count: Int) {
        #expect(LeagueSettings.defaults(teamCount: count).validationErrors().isEmpty)
    }

    @Test("Leagues over 16 teams can't have more than 6 players")
    func largeLeagueRosterCap() {
        let settings = LeagueSettings(teamCount: 20, rosterSize: 7)
        #expect(settings.validationErrors() == [.rosterTooLarge(rosterSize: 7, maximum: 6)])
    }

    @Test("A 16-team league can have more than 6 players")
    func sixteenTeamsNotCapped() {
        let settings = LeagueSettings(teamCount: 16, rosterSize: 12)
        #expect(settings.validationErrors().isEmpty)
    }

    @Test("Roster can't be smaller than the starting lineup")
    func rosterSmallerThanLineup() {
        let settings = LeagueSettings(teamCount: 20, rosterSize: 4)
        #expect(settings.validationErrors() == [.rosterSmallerThanLineup(rosterSize: 4, starterCount: 5)])
    }

    @Test("Seed multiplier allows 0.25 to 2 in steps of 0.25")
    func allowedMultiplierValues() {
        let expected = ["0.25", "0.5", "0.75", "1", "1.25", "1.5", "1.75", "2"].compactMap { Decimal(string: $0) }
        #expect(SeedMultiplier.allowedValues == expected)
    }

    @Test("Seed multiplier values outside the allowed set are rejected", arguments: ["0", "0.1", "2.25", "-1"])
    func invalidMultiplier(value: String) throws {
        let decimal = try #require(Decimal(string: value))
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.seedMultiplier = SeedMultiplier(isEnabled: true, value: decimal)
        #expect(settings.validationErrors() == [.invalidSeedMultiplier(decimal)])
    }

    @Test("The multiplier value isn't checked while the multiplier is disabled")
    func disabledMultiplierIgnoresValue() {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.seedMultiplier = SeedMultiplier(isEnabled: false, value: 0)
        #expect(settings.validationErrors().isEmpty)
    }

    @Test("Pick timer has no duration when off")
    func pickTimerDuration() {
        #expect(PickTimer.off.duration == nil)
        #expect(PickTimer.seconds90.duration == .seconds(90))
    }

    @Test("The default seed multiplier is enabled at 0.25")
    func defaultSeedMultiplier() {
        #expect(SeedMultiplier.standard == SeedMultiplier(isEnabled: true, value: Decimal(string: "0.25")!))
    }

    @Test("Drop wait period defaults to until the next batch")
    func dropWaitDefault() {
        #expect(LeagueSettings.defaults(teamCount: 8).dropWaitPeriod == .untilNextBatch)
    }

    @Test("Settings saved before the drop wait period existed still load, with the default")
    func decodesOlderSettings() throws {
        var current = LeagueSettings.defaults(teamCount: 8)
        current.dropWaitPeriod = .hours6
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        #expect(json["dropWaitPeriod"] as? String == "hours6")
        json["dropWaitPeriod"] = nil
        let older = try JSONSerialization.data(withJSONObject: json)

        let decoded = try JSONDecoder().decode(LeagueSettings.self, from: older)
        #expect(decoded.dropWaitPeriod == .untilNextBatch)
        #expect(decoded.teamCount == 8)
    }

    @Test("Unlock delay can be 0 to 360 minutes", arguments: [0, 1, 360])
    func validUnlockDelay(minutes: Int) {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.unlockDelayMinutes = minutes
        #expect(settings.validationErrors().isEmpty)
    }

    @Test("Unlock delays outside 0–360 minutes are rejected", arguments: [-1, 361])
    func invalidUnlockDelay(minutes: Int) {
        var settings = LeagueSettings.defaults(teamCount: 8)
        settings.unlockDelayMinutes = minutes
        #expect(settings.validationErrors() == [.unlockDelayOutOfRange(minutes)])
    }
}
