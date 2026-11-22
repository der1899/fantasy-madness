import Foundation
import Testing
@testable import FantasyCore

@Suite("Live update messages")
struct LiveAPITests {
    let leagueID = UUID()
    let teamID = UUID()

    func roundTrip(_ message: LiveMessage) throws -> LiveMessage {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LiveMessage.self, from: encoder.encode(message))
    }

    @Test("Channels encode as readable strings")
    func channels() throws {
        let data = try JSONEncoder().encode([LiveChannel.league(leagueID), .tournament])
        #expect(String(decoding: data, as: UTF8.self) == "[\"league:\(leagueID.uuidString)\",\"tournament\"]")
        #expect(try JSONDecoder().decode([LiveChannel].self, from: data) == [.league(leagueID), .tournament])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(LiveChannel.self, from: Data("\"league:nope\"".utf8)) }
    }

    @Test("Every event survives a round trip", arguments: [
        LiveEvent.draftComplete,
        .standingsChanged,
        .leagueReset,
        .error(reason: "Nope"),
        .lineupsUnlocked(.sweet16),
        .waiversProcessed(awarded: 3, failed: 2),
        .statCorrected(playerID: UUID(), gameID: UUID()),
        .gameStarted(gameID: UUID(), round: .roundOf64, schoolIDs: [UUID(), UUID()]),
        .subscribed(.tournament),
        .unsubscribed(.tournament),
    ])
    func roundTrips(event: LiveEvent) throws {
        let message = LiveMessage(channel: .tournament, sequence: 4, event: event)
        #expect(try roundTrip(message) == message)
    }

    @Test("Draft events carry the pick and the deadline")
    func draftEvents() throws {
        let slot = DraftSlot(round: 1, pickInRound: 2, overall: 2, teamID: teamID)
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let pick = DraftPickResponse(slot: slot, playerID: UUID(), playerName: "Jalen Carter", position: .pointGuard, isAutoPick: false, pickedAt: deadline)
        for event in [LiveEvent.pickMade(pick), .onTheClock(slot, deadline: deadline), .draftStarted(firstPick: slot, deadline: nil), .rosterChanged(teamID: teamID)] {
            let message = LiveMessage(channel: .league(leagueID), sequence: 1, event: event)
            #expect(try roundTrip(message) == message)
        }
    }

    @Test("Messages use type and payload keys, and replies leave out channel and sequence")
    func shape() throws {
        let data = try JSONEncoder().encode(LiveMessage(channel: nil, sequence: nil, event: .error(reason: "Bad")))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["type"] as? String == "error")
        #expect((json["payload"] as? [String: Any])?["reason"] as? String == "Bad")
        #expect(json["channel"] == nil)
        #expect(json["sequence"] == nil)
    }

    @Test("Requests from the app decode")
    func requests() throws {
        let json = Data(#"{"action":"subscribe","channel":"tournament"}"#.utf8)
        #expect(try JSONDecoder().decode(LiveRequest.self, from: json) == LiveRequest(action: .subscribe, channel: .tournament))
    }

    @Test("Authenticate carries the token and no channel")
    func authenticate() throws {
        let request = LiveRequest.authenticate(token: "abc")
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(json["action"] as? String == "authenticate")
        #expect(json["token"] as? String == "abc")
        #expect(json["channel"] == nil)

        let decoded = try JSONDecoder().decode(LiveRequest.self, from: Data(#"{"action":"authenticate","token":"abc"}"#.utf8))
        #expect(decoded == request)
    }

    @Test("Subscribe requests don't send a token")
    func subscribeHasNoToken() throws {
        let data = try JSONEncoder().encode(LiveRequest(action: .subscribe, channel: .tournament))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["token"] == nil)
        #expect(json["channel"] as? String == "tournament")
    }
}
