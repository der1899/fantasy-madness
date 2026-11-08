import Foundation
import Testing
@testable import FantasyCore

@Suite("Mock tournament")
struct MockTournamentTests {
    func played(seed: UInt64) -> MockTournament {
        var tournament = MockTournament(seed: seed)
        while tournament.advanceToNextEvent() != nil {}
        return tournament
    }

    @Test("The field has 68 teams with 13 players each, seeded 1–16 in 4 regions")
    func field() {
        let tournament = MockTournament(seed: 1)
        #expect(tournament.ncaaTeams.count == 68)
        #expect(tournament.players.count == 68 * 13)
        #expect(Set(tournament.ncaaTeams.map(\.region)) == Set(MockTournament.regions))
        for region in MockTournament.regions {
            let seeds = tournament.ncaaTeams.filter { $0.region == region }.map(\.seed)
            #expect(Set(seeds) == Set(1...16))
            #expect(seeds.count == 17)
        }
    }

    @Test("Schools have made-up names, unique in the tournament and the same for the same seed")
    func schoolNames() {
        let names = MockTournament(seed: 7).ncaaTeams.map(\.name)
        #expect(Set(names).count == 68)
        // Not the old "East 1" style.
        #expect(names.allSatisfy { name in !name.contains(where: \.isNumber) && !MockTournament.regions.contains { name.hasPrefix("\($0) ") } })
        #expect(MockTournament(seed: 7).ncaaTeams.map(\.name) == names)
    }

    @Test("Players have made-up human names, unique in the tournament and the same for the same seed")
    func playerNames() {
        let names = MockTournament(seed: 7).players.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.split(separator: " ").count == 2 && !$0.contains(where: \.isNumber) })
        #expect(MockTournament(seed: 7).players.map(\.name) == names)
        #expect(MockTournament(seed: 8).players.map(\.name) != names)
    }

    @Test("Before any games, only the First Four and the known Round of 64 games exist")
    func initialGames() {
        let tournament = MockTournament(seed: 1)
        #expect(tournament.games.count(where: { $0.round == .firstFour }) == 4)
        #expect(tournament.games.count(where: { $0.round == .roundOf64 }) == 28)
        #expect(tournament.firstTipOff == tournament.games.first(where: { $0.round == .firstFour })?.tipOff)
    }

    @Test("A full tournament plays 67 games with the right count per round")
    func fullTournament() {
        let tournament = played(seed: 7)
        let expected: [TournamentRound: Int] = [
            .firstFour: 4, .roundOf64: 32, .roundOf32: 16, .sweet16: 8, .elite8: 4, .finalFour: 2, .championship: 1,
        ]
        for (round, count) in expected {
            #expect(tournament.games.count(where: { $0.round == round }) == count, "\(round)")
        }
        #expect(tournament.games.allSatisfy { $0.status == .final && $0.winnerID != nil && $0.endedAt != nil })
        #expect(tournament.isComplete)
        #expect(tournament.nextEventDate == nil)
    }

    @Test("Exactly one team is left: the champion")
    func oneChampion() throws {
        let tournament = played(seed: 7)
        let alive = tournament.ncaaTeams.filter { !$0.isEliminated }
        let final = try #require(tournament.games.first { $0.round == .championship })
        #expect(alive.map(\.id) == [final.winnerID])
    }

    @Test("The winner always outscores the loser", arguments: [UInt64(7), 42, 2027])
    func winnersOutscoreLosers(seed: UInt64) throws {
        let tournament = played(seed: seed)
        let schoolOf = Dictionary(uniqueKeysWithValues: tournament.players.map { ($0.id, $0.ncaaTeamID) })
        for game in tournament.games {
            let winner = try #require(game.winnerID)
            let loser = winner == game.firstTeamID ? game.secondTeamID : game.firstTeamID
            func points(_ school: UUID) -> Int {
                tournament.stats
                    .filter { $0.gameID == game.id && schoolOf[$0.playerID] == school }
                    .reduce(0) { $0 + $1.stats.points }
            }
            #expect(points(winner) > points(loser))
        }
    }

    @Test("Every player in every game gets a box score")
    func boxScores() {
        let tournament = played(seed: 7)
        // 67 games × 2 teams × 13 players.
        #expect(tournament.stats.count == 67 * 2 * 13)
    }

    @Test("Rounds don't overlap, and even the longest unlock delay ends before the next round")
    func scheduleOrder() {
        let tournament = played(seed: 7)
        let longestDelay = TimeInterval((LeagueSettings.unlockDelayRange.upperBound) * 60)

        for round in TournamentRound.allCases.dropLast() {
            guard let next = round.next else { continue }
            let lastEnd = tournament.games.filter { $0.round == round }.compactMap(\.endedAt).max()
            let nextStart = tournament.games.filter { $0.round == next }.map(\.tipOff).min()
            if let lastEnd, let nextStart {
                #expect(lastEnd.addingTimeInterval(longestDelay) < nextStart, "\(round)")
            }
        }
    }

    @Test("Upsets happen")
    func upsets() {
        let tournament = played(seed: 7)
        let seeds = Dictionary(uniqueKeysWithValues: tournament.ncaaTeams.map { ($0.id, $0.seed) })
        let upsets = tournament.games.filter { game in
            guard let winner = game.winnerID else { return false }
            let loser = winner == game.firstTeamID ? game.secondTeamID : game.firstTeamID
            return (seeds[winner] ?? 0) > (seeds[loser] ?? 0)
        }
        #expect(!upsets.isEmpty)
    }

    @Test("The same seed produces the same tournament; a different seed doesn't")
    func repeatable() {
        let a = played(seed: 42)
        let b = played(seed: 42)
        let c = played(seed: 43)
        #expect(a.games == b.games)
        #expect(a.stats == b.stats)
        #expect(a.players == b.players)
        #expect(a.games.map(\.winnerID) != c.games.map(\.winnerID))
    }

    @Test("advance(through:) plays every event up to a date")
    func advanceThrough() throws {
        var tournament = MockTournament(seed: 1)
        let firstGame = try #require(tournament.games.min { $0.tipOff < $1.tipOff })
        let events = tournament.advance(through: firstGame.tipOff.addingTimeInterval(MockTournament.gameLength))
        #expect(events.first == .tipOff(events.first?.game ?? firstGame))
        #expect(events.contains { if case .final(let g) = $0 { g.id == firstGame.id } else { false } })
    }

    @Test("A stat correction replaces the box score")
    func statCorrection() throws {
        var tournament = MockTournament(seed: 1)
        while tournament.stats.isEmpty { _ = tournament.advanceToNextEvent() }
        var line = try #require(tournament.stats.first)
        line.stats.points += 10

        let replaced = tournament.correctStats(line)
        #expect(replaced)
        #expect(tournament.stats.first == line)
        let replacedMissing = tournament.correctStats(PlayerGameStats(playerID: UUID(), gameID: UUID(), stats: .zero))
        #expect(!replacedMissing)
    }
}
