import Foundation
import Testing
@testable import FantasyCore

@Suite("Standings and tiebreakers (RULES.md §11)")
struct StandingsTests {
    let leagueID = UUID()

    func makeTeams(_ count: Int) -> [FantasyTeam] {
        (1...count).map { FantasyTeam(leagueID: leagueID, name: "Team \($0)", ownerUserID: nil, draftPosition: $0) }
    }

    @Test("Teams are ranked by starter points")
    func rankedByStarterPoints() {
        let teams = makeTeams(3)
        let scores: [UUID: TeamScore] = [
            teams[0].id: TeamScore(starterPoints: 100),
            teams[1].id: TeamScore(starterPoints: 300),
            teams[2].id: TeamScore(starterPoints: 200),
        ]
        let standings = Standings.rank(teams: teams, scores: scores)
        #expect(standings.map(\.teamID) == [teams[1].id, teams[2].id, teams[0].id])
        #expect(standings.map(\.rank) == [1, 2, 3])
    }

    @Test("Bench points break a tie in starter points")
    func benchTiebreaker() {
        let teams = makeTeams(2)
        let scores: [UUID: TeamScore] = [
            teams[0].id: TeamScore(starterPoints: 200, benchPoints: 10),
            teams[1].id: TeamScore(starterPoints: 200, benchPoints: 50),
        ]
        let standings = Standings.rank(teams: teams, scores: scores)
        #expect(standings.map(\.teamID) == [teams[1].id, teams[0].id])
        #expect(standings.map(\.rank) == [1, 2])
        #expect(Standings.champions(standings) == [teams[1].id])
    }

    @Test("Bench points don't matter unless starter points are tied")
    func benchOnlyBreaksTies() {
        let teams = makeTeams(2)
        let scores: [UUID: TeamScore] = [
            teams[0].id: TeamScore(starterPoints: 201, benchPoints: 0),
            teams[1].id: TeamScore(starterPoints: 200, benchPoints: 999),
        ]
        #expect(Standings.champions(Standings.rank(teams: teams, scores: scores)) == [teams[0].id])
    }

    @Test("Fully tied teams share a rank, and the league can end in a tie")
    func fullTie() {
        let teams = makeTeams(3)
        let scores: [UUID: TeamScore] = [
            teams[0].id: TeamScore(starterPoints: 200, benchPoints: 50),
            teams[1].id: TeamScore(starterPoints: 200, benchPoints: 50),
            teams[2].id: TeamScore(starterPoints: 100, benchPoints: 0),
        ]
        let standings = Standings.rank(teams: teams, scores: scores)
        #expect(standings.map(\.rank) == [1, 1, 3])
        #expect(Standings.champions(standings) == [teams[0].id, teams[1].id])
    }

    @Test("Teams with no score are ranked with zero points, in draft order")
    func unscoredTeams() {
        let teams = makeTeams(3)
        let scores: [UUID: TeamScore] = [teams[2].id: TeamScore(starterPoints: 10)]
        let standings = Standings.rank(teams: teams, scores: scores)
        #expect(standings.map(\.teamID) == [teams[2].id, teams[0].id, teams[1].id])
        #expect(standings.map(\.rank) == [1, 2, 2])
    }
}
