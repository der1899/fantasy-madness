import FantasyCore
import SwiftUI

/// Simulation tool: replace one player's box score for one game
/// (RULES.md §5.4). Pick a player, then a game he's played, then edit.
struct StatCorrectionView: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @State private var search = ""
    @State private var players: [PlayerSummary] = []
    @State private var problem: String?

    var body: some View {
        List {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            ForEach(players, id: \.id) { player in
                NavigationLink {
                    StatCorrectionGamesView(league: league, player: player)
                } label: {
                    VStack(alignment: .leading) {
                        Text(player.name)
                        Text("\(player.position.rawValue) · \(player.school.name)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Correct a Box Score")
        .searchable(text: $search, prompt: "Player or school")
        .task(id: search) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do throws(APIClientError) {
                players = try await session.send(.players(league: league.id, PlayerQuery(search: search, limit: 50))).players
                problem = nil
            } catch {
                problem = error.message
            }
        }
    }
}

/// The games a player has a box score for.
struct StatCorrectionGamesView: View {
    let league: LeagueResponse
    let player: PlayerSummary
    @Environment(Session.self) private var session
    @State private var detail: PlayerDetailResponse?
    @State private var problem: String?

    var body: some View {
        List {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            let games = detail?.gameLog.filter { $0.stats != nil } ?? []
            if detail != nil, games.isEmpty {
                Text("He hasn't played a game yet.").foregroundStyle(.secondary)
            }
            ForEach(games, id: \.gameID) { entry in
                NavigationLink {
                    StatCorrectionEditor(league: league, player: player, entry: entry) {
                        Task { await load() }
                    }
                } label: {
                    LabeledContent("\(entry.round.label) vs \(entry.opponent.name)",
                                   value: entry.fantasyPoints.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—")
                }
            }
        }
        .navigationTitle(player.name)
        .task { await load() }
    }

    private func load() async {
        do {
            detail = try await session.send(.player(player.id, league: league.id))
            problem = nil
        } catch {
            problem = error.message
        }
    }
}

/// Edit the six counted stats and save the corrected box score.
struct StatCorrectionEditor: View {
    let league: LeagueResponse
    let player: PlayerSummary
    let entry: GameLogEntry
    let onSaved: () -> Void
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var stats = StatLine()
    @State private var problem: String?
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                Stepper("Points: \(stats.points)", value: $stats.points, in: 0...100)
                Stepper("Rebounds: \(stats.rebounds)", value: $stats.rebounds, in: 0...50)
                Stepper("Assists: \(stats.assists)", value: $stats.assists, in: 0...40)
                Stepper("Steals: \(stats.steals)", value: $stats.steals, in: 0...20)
                Stepper("Blocks: \(stats.blocks)", value: $stats.blocks, in: 0...20)
                Stepper("Turnovers: \(stats.turnovers)", value: $stats.turnovers, in: 0...20)
            } header: {
                Text("\(entry.round.label) vs \(entry.opponent.name)")
            } footer: {
                Text("Fantasy points are recomputed from these stats for every league.")
            }
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Box Score")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", role: .confirm) { Task { await save() } }
                    .disabled(stats == entry.stats || isSaving)
            }
        }
        .onAppear { stats = entry.stats ?? StatLine() }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await session.send(.correctStats(StatCorrectionRequest(playerID: player.id, gameID: entry.gameID, stats: stats)))
            onSaved()
            dismiss()
        } catch {
            problem = error.message
        }
    }
}

#Preview("Editor") {
    NavigationStack {
        StatCorrectionEditor(
            league: SampleData.league, player: SampleData.players[0],
            entry: GameLogEntry(gameID: UUID(), round: .roundOf64, tipOff: Date(), status: .final,
                                opponent: SchoolResponse(id: UUID(), name: "Harbor City Tech", seed: 16, region: "East", isEliminated: true),
                                stats: StatLine(points: 18, rebounds: 6, assists: 4, steals: 1, blocks: 0, turnovers: 3), fantasyPoints: 26)
        ) {}
    }
    .environment(Session.preview())
}
