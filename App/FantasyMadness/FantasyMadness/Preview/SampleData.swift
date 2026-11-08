#if DEBUG
import FantasyCore
import Foundation

/// Fixed sample values for `#Preview`s.
enum SampleData {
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

    static let tournament = TournamentResponse(
        seed: 7, currentRound: .firstFour, isComplete: false,
        firstTipOff: Date(timeIntervalSince1970: 1_805_752_800), teamCount: 68, playerCount: 816
    )
}
#endif
