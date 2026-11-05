import Foundation
import Testing
@testable import FantasyCore

@Suite("API types")
struct APITests {
    @Test("Every settings error has a readable message that mentions what to fix")
    func settingsMessages() {
        let errors: [LeagueSettingsError] = [
            .teamCountOutOfRange(70),
            .rosterSmallerThanLineup(rosterSize: 3, starterCount: 5),
            .rosterTooLarge(rosterSize: 10, maximum: 6),
            .invalidSeedMultiplier(3),
            .unlockDelayOutOfRange(400),
        ]
        let messages = errors.map(\.message)
        #expect(messages.allSatisfy { !$0.isEmpty && $0.hasSuffix(".") })
        #expect(Set(messages).count == messages.count)
        #expect(messages[0] == "Leagues need 2 to 64 teams (you chose 70).")
        #expect(messages[2].contains("at most 6 players"))
    }

    @Test("Invite codes are 8 characters from an alphabet without look-alikes")
    func inviteCodes() {
        var generator = SeededGenerator(seed: 1)
        let codes = (0..<200).map { _ in InviteCode.generate(using: &generator) }
        #expect(codes.allSatisfy { $0.count == 8 })
        #expect(codes.allSatisfy { $0.allSatisfy(InviteCode.alphabet.contains) })
        #expect(!InviteCode.alphabet.contains { "0O1IL".contains($0) })
        #expect(Set(codes).count == codes.count)
    }

    @Test("Rounds encode by name and decode back")
    func roundsByName() throws {
        let data = try JSONEncoder().encode(TournamentRound.allCases)
        #expect(String(decoding: data, as: UTF8.self)
            == #"["firstFour","roundOf64","roundOf32","sweet16","elite8","finalFour","championship"]"#)
        #expect(try JSONDecoder().decode([TournamentRound].self, from: data) == TournamentRound.allCases)
    }

    @Test("Rounds still compare in tournament order, and next walks forward")
    func roundOrder() {
        #expect(TournamentRound.allCases.sorted() == TournamentRound.allCases)
        #expect(TournamentRound.firstFour < .championship)
        #expect(TournamentRound.firstFour.next == .roundOf64)
        #expect(TournamentRound.elite8.next == .finalFour)
        #expect(TournamentRound.championship.next == nil)
        #expect(TournamentRound.allCases.map(\.order) == Array(0...6))
    }

    @Test("Invite codes are normalized to uppercase without spaces")
    func normalizeInvite() {
        #expect(InviteCode.normalized("  abcd2345 \n") == "ABCD2345")
    }
}
