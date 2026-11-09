import FantasyCore
import Observation
import SwiftUI

/// Waivers for one league (RULES.md §7): the user's pending claims in the
/// order they'll be tried, the waiver order, and the last batch's results.
@Observable
final class WaiversModel {
    let league: LeagueResponse
    private(set) var waivers: WaiversResponse?
    private(set) var problem: String?

    private let session: Session
    private let live: LiveConnection
    private var isStatic = false

    init(league: LeagueResponse, session: Session, live: LiveConnection) {
        self.league = league
        self.session = session
        self.live = live
    }

    func run() async {
        guard !isStatic else { return }
        let updates = live.updates(for: .league(league.id))
        await reload()
        for await update in updates {
            switch update {
            case .resync, .event(.waiversProcessed), .event(.standingsChanged):
                await reload()
            case .event:
                break
            }
        }
    }

    func reload() async {
        do {
            waivers = try await session.send(.waivers(league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
    }

    /// Moves claims, then saves the new order (best first).
    func move(from source: IndexSet, to destination: Int) async {
        guard var claims = waivers?.myClaims else { return }
        claims.move(fromOffsets: source, toOffset: destination)
        waivers?.myClaims = claims
        do {
            waivers?.myClaims = try await session.send(.reorderClaims(claims.map(\.id), league: league.id))
            problem = nil
        } catch {
            problem = error.message
            await reload()
        }
    }

    func cancel(_ claim: WaiverClaimResponse) async {
        do {
            _ = try await session.send(.cancelClaim(claim.id, league: league.id))
            waivers?.myClaims.removeAll { $0.id == claim.id }
            problem = nil
        } catch {
            problem = error.message
            await reload()
        }
    }

    func teamName(_ id: UUID) -> String {
        league.teams.first { $0.id == id }?.name ?? "Unknown team"
    }
}

struct WaiversView: View {
    @State var model: WaiversModel
    @ScaledMetric(relativeTo: .headline) private var rankWidth = 24.0

    var body: some View {
        List {
            if let problem = model.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            if let waivers = model.waivers {
                myClaims(waivers)
                order(waivers)
                lastResults(waivers)
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .navigationTitle("Waivers")
        .toolbar {
            if model.waivers?.myClaims.isEmpty == false {
                EditButton()
            }
        }
        .refreshable { await model.reload() }
        .task { await model.run() }
    }

    private func myClaims(_ waivers: WaiversResponse) -> some View {
        Section {
            if waivers.myClaims.isEmpty {
                Text("No pending claims. Claim players from the Players tab.").foregroundStyle(.secondary)
            }
            ForEach(Array(waivers.myClaims.enumerated()), id: \.element.id) { index, claim in
                HStack(spacing: 12) {
                    Text("\(index + 1)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: rankWidth)
                    ClaimDescription(claim: claim)
                }
            }
            .onMove { source, destination in Task { await model.move(from: source, to: destination) } }
            .onDelete { offsets in
                for claim in offsets.map({ waivers.myClaims[$0] }) {
                    Task { await model.cancel(claim) }
                }
            }
        } header: {
            Text("My Claims")
        } footer: {
            Text("Tried in this order when the next round unlocks. Tap Edit to reorder; swipe to cancel.")
        }
    }

    private func order(_ waivers: WaiversResponse) -> some View {
        Section {
            ForEach(Array(waivers.order.enumerated()), id: \.element.id) { index, team in
                LabeledContent(team.name, value: "#\(index + 1)")
            }
        } header: {
            Text("Waiver Order")
        } footer: {
            Text(waivers.lastRunAt == nil
                 ? "Before the first batch: reverse draft order."
                 : "Lowest score picks first (RULES.md §7).")
        }
    }

    @ViewBuilder
    private func lastResults(_ waivers: WaiversResponse) -> some View {
        if let lastRun = waivers.lastRunAt {
            Section {
                if waivers.lastResults.isEmpty {
                    Text("No claims were made.").foregroundStyle(.secondary)
                }
                ForEach(waivers.lastResults, id: \.id) { claim in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(model.teamName(claim.teamID)).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(claim.status == .awarded ? "Awarded" : "Failed")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(claim.status == .awarded ? .green : .red)
                        }
                        ClaimDescription(claim: claim)
                        if let reason = claim.failureReason {
                            Text(reason).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Last Batch · \(lastRun.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }
}

struct ClaimDescription: View {
    let claim: WaiverClaimResponse

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(claim.addPlayer.name, systemImage: "plus.circle.fill")
                .accessibilityLabel("Add \(claim.addPlayer.name)")
                .foregroundStyle(.primary)
            if let drop = claim.dropPlayer {
                Label(drop.name, systemImage: "minus.circle.fill")
                    .accessibilityLabel("Drop \(drop.name)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .labelStyle(.titleAndIcon)
    }
}

/// Builds the waivers model from the environment.
struct WaiversScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live

    var body: some View {
        WaiversView(model: WaiversModel(league: league, session: session, live: live))
    }
}

#if DEBUG
extension WaiversModel {
    static func preview() -> WaiversModel {
        let session = Session.preview()
        let league = SampleData.draftingLeague
        let model = WaiversModel(league: league, session: session, live: LiveConnection(session: session))
        model.isStatic = true
        let claim = { (add: String, drop: String?, status: ClaimStatus, team: UUID) in
            WaiverClaimResponse(id: UUID(), teamID: team, addPlayer: PlayerReference(id: UUID(), name: add),
                                dropPlayer: drop.map { PlayerReference(id: UUID(), name: $0) }, rank: nil,
                                submittedAt: Date(), status: status,
                                failureReason: status == .failed ? "Another team already has that player." : nil, processedAt: nil)
        }
        model.waivers = WaiversResponse(
            order: league.teams, lastRunAt: Date(),
            myClaims: [claim("Andre Whitfield", "Devin Reed", .pending, league.teams[0].id), claim("Sam Okafor", nil, .pending, league.teams[0].id)],
            lastResults: [claim("Tyler Walker", nil, .awarded, league.teams[1].id), claim("Tyler Walker", "Miles Lewis", .failed, league.teams[0].id)]
        )
        return model
    }
}
#endif

#Preview {
    NavigationStack { WaiversView(model: .preview()) }
}
