import Foundation
import Testing
@testable import FantasyCore

@Suite("Round lineups (RULES.md §5.4, §6, §9)")
struct RoundLineupTests {
    let mine = UUID()
    let theirs = UUID()
    // 1 seeds score ×1, so points equal raw points.
    let school = NCAATeam(name: "Top", seed: 1, region: "East")
    let opponent = NCAATeam(name: "Other", seed: 16, region: "East")
    let start = Date(timeIntervalSince1970: 0)

    func player(_ name: String) -> Player {
        Player(name: name, ncaaTeamID: school.id, position: .center)
    }

    func game(_ round: TournamentRound, hours: Double) -> Game {
        Game(round: round, firstTeamID: school.id, secondTeamID: opponent.id, tipOff: start.addingTimeInterval(hours * 3600))
    }

    @Test("Each round lists where players sat at tip-off and what they scored")
    func rounds() throws {
        let starter = player("Starter"), sixth = player("Sixth"), live = player("Live")
        let first = game(.roundOf64, hours: 0), second = game(.roundOf32, hours: 48)
        let data = ScoringData(
            ncaaTeams: [school, opponent], players: [starter, sixth, live], games: [second, first],
            stats: [
                PlayerGameStats(playerID: starter.id, gameID: first.id, stats: StatLine(points: 20)),
                PlayerGameStats(playerID: sixth.id, gameID: first.id, stats: StatLine(points: 8)),
                PlayerGameStats(playerID: starter.id, gameID: second.id, stats: StatLine(points: 12)),
            ],
            snapshots: [
                LineupSnapshot(fantasyTeamID: mine, playerID: starter.id, gameID: first.id, isStarter: true),
                LineupSnapshot(fantasyTeamID: mine, playerID: sixth.id, gameID: first.id, isStarter: false),
                // Benched for the next round; another starter's game has no box score yet.
                LineupSnapshot(fantasyTeamID: mine, playerID: starter.id, gameID: second.id, isStarter: false),
                LineupSnapshot(fantasyTeamID: mine, playerID: live.id, gameID: second.id, isStarter: true),
                // Another team's lineup isn't included.
                LineupSnapshot(fantasyTeamID: theirs, playerID: sixth.id, gameID: second.id, isStarter: true),
            ]
        )
        let settings = LeagueSettings.defaults(teamCount: 2)
        let rounds = settings.roundLineups(for: mine, data)

        #expect(rounds.map(\.round) == [.roundOf64, .roundOf32])
        #expect(rounds[0].score == TeamScore(starterPoints: 20, benchPoints: 8))
        #expect(Set(rounds[0].entries) == [
            RoundLineupEntry(playerID: starter.id, gameID: first.id, isStarter: true, points: 20),
            RoundLineupEntry(playerID: sixth.id, gameID: first.id, isStarter: false, points: 8),
        ])
        #expect(rounds[1].score == TeamScore(starterPoints: 0, benchPoints: 12))
        let livePoints = try #require(rounds[1].entries.first { $0.playerID == live.id })
        #expect(livePoints.isStarter && livePoints.points == nil)

        // Round totals match the standings' scoring.
        for round in rounds {
            let roundGames = Set(data.games.values.filter { $0.round == round.round }.map(\.id))
            var roundData = data
            roundData.snapshots = data.snapshots.filter { roundGames.contains($0.gameID) }
            #expect(settings.teamScores(roundData)[mine] == round.score)
        }
    }

    @Test("The First Four shows only when First Four games count")
    func firstFour() {
        let starter = player("Starter")
        let playIn = game(.firstFour, hours: 0)
        let data = ScoringData(
            ncaaTeams: [school, opponent], players: [starter], games: [playIn],
            stats: [PlayerGameStats(playerID: starter.id, gameID: playIn.id, stats: StatLine(points: 10))],
            snapshots: [LineupSnapshot(fantasyTeamID: mine, playerID: starter.id, gameID: playIn.id, isStarter: true)]
        )
        var settings = LeagueSettings.defaults(teamCount: 2)
        settings.countsFirstFour = false
        #expect(settings.roundLineups(for: mine, data).isEmpty)
        settings.countsFirstFour = true
        #expect(settings.roundLineups(for: mine, data).map(\.score) == [TeamScore(starterPoints: 10)])
    }

    @Test("A team with no games yet has no rounds")
    func none() {
        let data = ScoringData(ncaaTeams: [school], players: [], games: [], stats: [], snapshots: [])
        #expect(LeagueSettings.defaults(teamCount: 2).roundLineups(for: mine, data).isEmpty)
    }
}
