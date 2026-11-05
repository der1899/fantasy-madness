import Foundation

/// A college player on a team in the tournament field (RULES.md §3).
public struct Player: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var name: String
    public var ncaaTeamID: UUID
    public var position: Position
    public var seasonAverages: SeasonAverages

    public init(
        id: UUID = UUID(),
        name: String,
        ncaaTeamID: UUID,
        position: Position,
        seasonAverages: SeasonAverages = .zero
    ) {
        self.id = id
        self.name = name
        self.ncaaTeamID = ncaaTeamID
        self.position = position
        self.seasonAverages = seasonAverages
    }
}
