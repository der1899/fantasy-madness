import Foundation

/// Live updates over the websocket at `GET /ws` (docs/System_Architecture.md
/// §4.4). Shared by the server and the app.
///
/// Every action is still a REST call; the websocket only pushes updates from
/// the server. Updates carry enough for the common case, and the app fetches
/// anything bigger over REST. On connect or reconnect, the app loads current
/// state over REST, then subscribes.

/// What a connection can subscribe to.
public enum LiveChannel: Hashable, Sendable {
    /// Draft, roster, waiver, and standings updates for one league. Members only.
    case league(UUID)
    /// Game updates, the same for every league.
    case tournament
}

extension LiveChannel: Codable, CustomStringConvertible {
    /// `"league:<id>"` or `"tournament"`.
    public var description: String {
        switch self {
        case .league(let id): "league:\(id.uuidString)"
        case .tournament: "tournament"
        }
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        if text == "tournament" {
            self = .tournament
        } else if text.hasPrefix("league:"), let id = UUID(uuidString: String(text.dropFirst("league:".count))) {
            self = .league(id)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown channel \(text)"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Sent by the app.
///
/// `{"action": "subscribe" | "unsubscribe", "channel": ...}`, or
/// `{"action": "authenticate", "token": ...}` as the first message from a
/// client that can't send an `Authorization` header when connecting, like a
/// web browser (docs/System_Architecture.md §4.5).
public struct LiveRequest: Codable, Sendable, Hashable {
    public enum Action: String, Codable, Sendable {
        case subscribe
        case unsubscribe
        case authenticate
    }

    public var action: Action
    /// Set for subscribe and unsubscribe.
    public var channel: LiveChannel?
    /// The login token, for authenticate.
    public var token: String?

    /// Subscribe or unsubscribe.
    public init(action: Action, channel: LiveChannel) {
        self.init(action: action, channel: channel, token: nil)
    }

    public static func authenticate(token: String) -> LiveRequest {
        LiveRequest(action: .authenticate, channel: nil, token: token)
    }

    private init(action: Action, channel: LiveChannel?, token: String?) {
        self.action = action
        self.channel = channel
        self.token = token
    }
}

/// One update from the server.
public struct LiveMessage: Codable, Sendable, Hashable {
    /// `nil` for replies to the app's own requests (`subscribed`, `error`).
    public var channel: LiveChannel?
    /// Counts up by one per channel. A gap means updates were missed; fetch
    /// current state over REST.
    public var sequence: Int?
    public var event: LiveEvent

    public init(channel: LiveChannel?, sequence: Int?, event: LiveEvent) {
        self.channel = channel
        self.sequence = sequence
        self.event = event
    }

    private enum CodingKeys: String, CodingKey {
        case channel, sequence, type, payload
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        channel = try container.decodeIfPresent(LiveChannel.self, forKey: .channel)
        sequence = try container.decodeIfPresent(Int.self, forKey: .sequence)
        event = try LiveEvent.decode(type: container.decode(String.self, forKey: .type), from: container, key: .payload)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(channel, forKey: .channel)
        try container.encodeIfPresent(sequence, forKey: .sequence)
        try container.encode(event.type, forKey: .type)
        try event.encodePayload(to: &container, key: .payload)
    }
}

/// What happened. Encoded as `"type"` plus a `"payload"` object.
public enum LiveEvent: Sendable, Hashable {
    // Replies to the app's own requests.
    case subscribed(LiveChannel)
    case unsubscribed(LiveChannel)
    case error(reason: String)

    // League: draft (RULES.md §4).
    case draftStarted(firstPick: DraftSlot?, deadline: Date?)
    case pickMade(DraftPickResponse)
    /// Count down to `deadline` in the app; there are no per-second updates.
    case onTheClock(DraftSlot, deadline: Date?)
    case draftComplete

    // League: rosters, waivers, standings (RULES.md §6, §7, §11).
    /// Fetch `GET /leagues/:leagueID/teams/:teamID` for details.
    case rosterChanged(teamID: UUID)
    case waiversProcessed(awarded: Int, failed: Int)
    case lineupsUnlocked(TournamentRound)
    /// Fetch `GET /leagues/:leagueID/standings`.
    case standingsChanged
    /// A forced simulation restart put the league back to setup.
    case leagueReset

    // Tournament.
    /// Players on these schools are now locked (RULES.md §6).
    case gameStarted(gameID: UUID, round: TournamentRound, schoolIDs: [UUID])
    case gameFinal(BracketGame)
    case teamEliminated(SchoolResponse)
    case statCorrected(playerID: UUID, gameID: UUID)

    public var type: String {
        switch self {
        case .subscribed: "subscribed"
        case .unsubscribed: "unsubscribed"
        case .error: "error"
        case .draftStarted: "draftStarted"
        case .pickMade: "pickMade"
        case .onTheClock: "onTheClock"
        case .draftComplete: "draftComplete"
        case .rosterChanged: "rosterChanged"
        case .waiversProcessed: "waiversProcessed"
        case .lineupsUnlocked: "lineupsUnlocked"
        case .standingsChanged: "standingsChanged"
        case .leagueReset: "leagueReset"
        case .gameStarted: "gameStarted"
        case .gameFinal: "gameFinal"
        case .teamEliminated: "teamEliminated"
        case .statCorrected: "statCorrected"
        }
    }

    // MARK: Payloads

    private struct ChannelPayload: Codable { var channel: LiveChannel }
    private struct ErrorPayload: Codable { var reason: String }
    private struct DraftStartedPayload: Codable { var firstPick: DraftSlot?; var deadline: Date? }
    private struct OnTheClockPayload: Codable { var pick: DraftSlot; var deadline: Date? }
    private struct TeamPayload: Codable { var teamID: UUID }
    private struct WaiversPayload: Codable { var awarded: Int; var failed: Int }
    private struct RoundPayload: Codable { var round: TournamentRound }
    private struct GameStartedPayload: Codable { var gameID: UUID; var round: TournamentRound; var schoolIDs: [UUID] }
    private struct StatPayload: Codable { var playerID: UUID; var gameID: UUID }
    private struct Empty: Codable {}

    fileprivate func encodePayload<Key: CodingKey>(to container: inout KeyedEncodingContainer<Key>, key: Key) throws {
        switch self {
        case .subscribed(let channel), .unsubscribed(let channel):
            try container.encode(ChannelPayload(channel: channel), forKey: key)
        case .error(let reason):
            try container.encode(ErrorPayload(reason: reason), forKey: key)
        case .draftStarted(let firstPick, let deadline):
            try container.encode(DraftStartedPayload(firstPick: firstPick, deadline: deadline), forKey: key)
        case .pickMade(let pick):
            try container.encode(pick, forKey: key)
        case .onTheClock(let pick, let deadline):
            try container.encode(OnTheClockPayload(pick: pick, deadline: deadline), forKey: key)
        case .draftComplete, .standingsChanged, .leagueReset:
            try container.encode(Empty(), forKey: key)
        case .rosterChanged(let teamID):
            try container.encode(TeamPayload(teamID: teamID), forKey: key)
        case .waiversProcessed(let awarded, let failed):
            try container.encode(WaiversPayload(awarded: awarded, failed: failed), forKey: key)
        case .lineupsUnlocked(let round):
            try container.encode(RoundPayload(round: round), forKey: key)
        case .gameStarted(let gameID, let round, let schoolIDs):
            try container.encode(GameStartedPayload(gameID: gameID, round: round, schoolIDs: schoolIDs), forKey: key)
        case .gameFinal(let game):
            try container.encode(game, forKey: key)
        case .teamEliminated(let school):
            try container.encode(school, forKey: key)
        case .statCorrected(let playerID, let gameID):
            try container.encode(StatPayload(playerID: playerID, gameID: gameID), forKey: key)
        }
    }

    fileprivate static func decode<Key: CodingKey>(type: String, from container: KeyedDecodingContainer<Key>, key: Key) throws -> LiveEvent {
        func payload<T: Decodable>(_: T.Type) throws -> T { try container.decode(T.self, forKey: key) }
        switch type {
        case "subscribed": return .subscribed(try payload(ChannelPayload.self).channel)
        case "unsubscribed": return .unsubscribed(try payload(ChannelPayload.self).channel)
        case "error": return .error(reason: try payload(ErrorPayload.self).reason)
        case "draftStarted":
            let p = try payload(DraftStartedPayload.self)
            return .draftStarted(firstPick: p.firstPick, deadline: p.deadline)
        case "pickMade": return .pickMade(try payload(DraftPickResponse.self))
        case "onTheClock":
            let p = try payload(OnTheClockPayload.self)
            return .onTheClock(p.pick, deadline: p.deadline)
        case "draftComplete": return .draftComplete
        case "rosterChanged": return .rosterChanged(teamID: try payload(TeamPayload.self).teamID)
        case "waiversProcessed":
            let p = try payload(WaiversPayload.self)
            return .waiversProcessed(awarded: p.awarded, failed: p.failed)
        case "lineupsUnlocked": return .lineupsUnlocked(try payload(RoundPayload.self).round)
        case "standingsChanged": return .standingsChanged
        case "leagueReset": return .leagueReset
        case "gameStarted":
            let p = try payload(GameStartedPayload.self)
            return .gameStarted(gameID: p.gameID, round: p.round, schoolIDs: p.schoolIDs)
        case "gameFinal": return .gameFinal(try payload(BracketGame.self))
        case "teamEliminated": return .teamEliminated(try payload(SchoolResponse.self))
        case "statCorrected":
            let p = try payload(StatPayload.self)
            return .statCorrected(playerID: p.playerID, gameID: p.gameID)
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: container.codingPath, debugDescription: "Unknown live event type \(type)"))
        }
    }
}
