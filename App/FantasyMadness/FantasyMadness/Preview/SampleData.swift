#if DEBUG
import FantasyCore
import Foundation

/// Fixed sample values for `#Preview`s and tests. Plain values, so usable
/// from any isolation.
nonisolated enum SampleData {
    static let user = UserResponse(id: UUID(), username: "eddie")

    /// A league in setup: the preview user is commissioner, with one friend
    /// and two CPU teams.
    static let league = LeagueResponse(
        id: UUID(),
        name: "Bracket Busters",
        status: .setup,
        commissionerUserID: user.id,
        settings: .defaults(teamCount: 6),
        teams: [
            TeamResponse(id: UUID(), name: "Eddie's Dunkers", ownerUserID: user.id, draftPosition: nil),
            TeamResponse(id: UUID(), name: "Cinderella Story", ownerUserID: UUID(), draftPosition: nil),
            TeamResponse(id: UUID(), name: "CPU 1", ownerUserID: nil, draftPosition: nil),
            TeamResponse(id: UUID(), name: "CPU 2", ownerUserID: nil, draftPosition: nil),
        ],
        inviteCode: "HOOPS234"
    )

    static let invite = InvitePreviewResponse(
        leagueID: league.id,
        name: league.name,
        status: .setup,
        commissionerUsername: "eddie",
        settings: league.settings,
        teamCount: 4,
        canJoin: true
    )

    /// The sample league mid-draft; the preview user picks third.
    static let draftingLeague: LeagueResponse = {
        var drafting = SampleData.league
        drafting.status = .drafting
        let positions = [3, 1, 2, 4]
        for index in drafting.teams.indices { drafting.teams[index].draftPosition = positions[index] }
        return drafting
    }()

    /// Two picks made, with the preview user on the clock.
    static let draft: DraftResponse = {
        let teams = draftingLeague.teams.sorted { ($0.draftPosition ?? 0) < ($1.draftPosition ?? 0) }
        let picks = [
            DraftPickResponse(slot: DraftSlot(round: 1, pickInRound: 1, overall: 1, teamID: teams[0].id),
                              playerID: UUID(), playerName: "Marcus Hill", position: .pointGuard, isAutoPick: false, pickedAt: Date()),
            DraftPickResponse(slot: DraftSlot(round: 1, pickInRound: 2, overall: 2, teamID: teams[1].id),
                              playerID: UUID(), playerName: "Devin Brooks", position: .center, isAutoPick: true, pickedAt: Date()),
        ]
        return DraftResponse(
            status: .drafting, teams: teams, rounds: draftingLeague.settings.rosterSize, picks: picks,
            currentPick: DraftSlot(round: 1, pickInRound: 3, overall: 3, teamID: teams[2].id),
            pickDeadline: Date().addingTimeInterval(42), isComplete: false
        )
    }()

    static let players: [PlayerSummary] = [
        player("Jalen Carter", .pointGuard, school: "Duke", seed: 1, points: 18.4, projected: 96.2),
        player("Tyrese Moody", .center, school: "Gonzaga", seed: 3, points: 15.1, projected: 88.7),
        player("Andre Whitfield", .smallForward, school: "Oral Roberts", seed: 15, points: 21.9, projected: 74.5),
        player("Chris Delgado", .shootingGuard, school: "Houston", seed: 2, points: 13.2, projected: 70.1),
        player("Sam Okafor", .powerForward, school: "Saint Peter's", seed: 15, points: 16.8, projected: 61.3),
    ]

    static func player(_ name: String, _ position: Position, school: String, seed: Int, points: Decimal, projected: Decimal) -> PlayerSummary {
        PlayerSummary(
            id: UUID(), name: name, position: position,
            school: SchoolResponse(id: UUID(), name: school, seed: seed, region: "East", isEliminated: false),
            seasonAverages: SeasonAverages(points: points, rebounds: 5.2, assists: 3.1, steals: 1.1, blocks: 0.6, turnovers: 2.0),
            projectedPointsPerGame: projected / 4, projectedTournamentPoints: projected
        )
    }

    /// A full roster: five starters (one locked) and five on the bench.
    static func team(id: UUID) -> TeamDetailResponse {
        let positions: [Position] = [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center]
        let names = ["Jalen Carter", "Chris Delgado", "Andre Whitfield", "Sam Okafor", "Tyrese Moody",
                     "Miles Lewis", "Owen Henderson", "Cameron Jordan", "Lamar Mitchell", "Devin Reed"]
        let benchPositions: [Position] = [.pointGuard, .powerForward, .center, .smallForward, .shootingGuard]
        var players: [RosterPlayer] = []
        for (index, name) in names.enumerated() {
            let position = index < 5 ? positions[index] : benchPositions[index - 5]
            let summary = player(name, position, school: ["Oak Harbor Tech", "Silver Lake College", "Sunset Bay State"][index % 3],
                                 seed: index + 1, points: Decimal(20 - index), projected: Decimal(120 - index * 7))
            players.append(RosterPlayer(player: summary, starterIndex: index < 5 ? index : nil, isLocked: index == 1))
        }
        let contributions = players.prefix(5).enumerated().map { index, player in
            PlayerContribution(player: PlayerReference(id: player.player.id, name: player.player.name),
                               starterPoints: Decimal(30 - index * 4), benchPoints: 0, isOnRoster: true)
        }
        return TeamDetailResponse(
            team: TeamResponse(id: id, name: "Eddie's Dunkers", ownerUserID: user.id, draftPosition: 3),
            starterPositions: positions, players: players, openSpots: 0, contributions: contributions
        )
    }

    /// Two rounds for a sample team: its current starters and bench, with points.
    static func rounds(for team: TeamDetailResponse?) -> [TeamRoundResponse] {
        guard let team else { return [] }
        return [TournamentRound.roundOf64, .roundOf32].enumerated().map { index, round in
            let players = team.players.enumerated().map { offset, player in
                RoundLineupPlayer(player: PlayerReference(id: player.player.id, name: player.player.name), position: player.player.position,
                                  school: player.player.school, isStarter: player.starterIndex != nil,
                                  points: index == 1 && offset == 0 ? nil : Decimal(24 - offset * 2 - index * 3), isOnRoster: true)
            }
            let starters = players.filter(\.isStarter).reduce(Decimal(0)) { $0 + ($1.points ?? 0) }
            let bench = players.filter { !$0.isStarter }.reduce(Decimal(0)) { $0 + ($1.points ?? 0) }
            return TeamRoundResponse(round: round, starterPoints: starters, benchPoints: bench, players: players)
        }
    }

    static let tournament = TournamentResponse(
        seed: 7, currentRound: .firstFour, isComplete: false,
        firstTipOff: Date(timeIntervalSince1970: 1_805_752_800), teamCount: 68, playerCount: 816
    )
}
#endif
