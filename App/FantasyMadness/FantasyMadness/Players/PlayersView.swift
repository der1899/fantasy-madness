import FantasyCore
import SwiftUI

/// Every player in the tournament under this league's settings: search,
/// filter, open details, and pick up free agents (RULES.md §7).
struct PlayersView: View {
    @State var model: PlayersModel
    /// The player whose add needs someone dropped, or who's being claimed.
    @State private var choosingDrop: DropChoice?
    @State private var confirmingAdd: PlayerSummary?

    struct DropChoice: Identifiable {
        let player: PlayerSummary
        let isClaim: Bool
        var id: UUID { player.id }
    }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $model.ownership) {
                    ForEach(PlayersModel.Ownership.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if let notice = model.notice {
                Section {
                    Label(notice, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            }
            if let problem = model.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }

            Section {
                ForEach(model.players, id: \.id) { player in
                    PlayerListRow(player: player, owner: model.teamName(player.fantasyTeamID),
                                  pickup: model.pickup(for: player), isWorking: model.isWorking) {
                        switch model.pickup(for: player) {
                        case .add: confirmingAdd = player
                        case .addWithDrop: choosingDrop = DropChoice(player: player, isClaim: false)
                        case .claim: choosingDrop = DropChoice(player: player, isClaim: true)
                        case .unavailable: break
                        }
                    }
                }
                if model.players.isEmpty {
                    ContentUnavailableView.search(text: model.query.search)
                }
                if model.hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { await model.loadMore() }
                }
            } footer: {
                if model.total > 0 {
                    Text("\(model.total) players, best projected first.")
                }
            }
        }
        .searchable(text: $model.query.search, prompt: "Player or school")
        .navigationDestination(for: PlayerSelection.self) { selection in
            PlayerDetailView(league: model.league, playerID: selection.id, name: selection.name)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Position", selection: $model.query.position) {
                        Text("All Positions").tag(Position?.none)
                        ForEach(model.league.settings.lineupMode.filterPositions, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    Toggle("Hide Eliminated", isOn: hideEliminated)
                } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease")
                }
            }
        }
        .refreshable { await model.reload() }
        .confirmationDialog("Add \(confirmingAdd?.name ?? "")?", isPresented: isConfirmingAdd, titleVisibility: .visible,
                            presenting: confirmingAdd) { player in
            Button("Add \(player.name)") { Task { await model.add(player) } }
        } message: { _ in
            Text("He goes into an open starting spot he can play, or the bench.")
        }
        .sheet(item: $choosingDrop) { choice in
            DropPickerSheet(adding: choice.player, isClaim: choice.isClaim, droppable: model.droppable,
                            dropIsOptional: choice.isClaim && (model.myTeam?.openSpots ?? 0) > 0) { drop in
                Task {
                    if choice.isClaim {
                        await model.claim(choice.player, dropping: drop)
                    } else {
                        await model.add(choice.player, dropping: drop)
                    }
                }
            }
        }
        .task { await model.run() }
        .task(id: model.filters) {
            // Wait for typing to pause before searching.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            model.clearNotice()
            await model.loadPlayers()
        }
    }

    private var isConfirmingAdd: Binding<Bool> {
        Binding { confirmingAdd != nil } set: { if !$0 { confirmingAdd = nil } }
    }

    private var hideEliminated: Binding<Bool> {
        Binding { model.query.eliminated == false } set: { model.query.eliminated = $0 ? false : nil }
    }
}

struct PlayerListRow: View {
    let player: PlayerSummary
    let owner: String?
    let pickup: PlayersModel.Pickup
    let isWorking: Bool
    let onPickup: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: PlayerSelection(id: player.id, name: player.name)) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.name).font(.body.weight(.medium))
                        Text("\(player.position.rawValue) · \(player.school.name) · \(player.school.seed) seed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let owner {
                            Label(owner, systemImage: "person.fill").font(.caption2).foregroundStyle(.secondary)
                        } else if player.school.isEliminated {
                            Text("Eliminated").font(.caption2).foregroundStyle(.red)
                        } else if player.isClaimOnly {
                            Label("Waiver claim only", systemImage: "clock").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
                            .font(.headline.monospacedDigit())
                        Text("projected").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            switch pickup {
            case .add, .addWithDrop:
                Button("Add", action: onPickup).buttonStyle(.glassProminent).disabled(isWorking)
                    .accessibilityLabel("Add \(player.name)")
                    .accessibilityIdentifier("add-\(player.name)")
            case .claim:
                Button("Claim", action: onPickup).buttonStyle(.glass).disabled(isWorking)
                    .accessibilityLabel("Claim \(player.name)")
            case .unavailable:
                EmptyView()
            }
        }
    }
}

/// Choose who to drop to make room for a pickup, or for a claim (where
/// dropping is optional if there's an open spot).
struct DropPickerSheet: View {
    let adding: PlayerSummary
    let isClaim: Bool
    let droppable: [RosterPlayer]
    let dropIsOptional: Bool
    let onChoose: (PlayerSummary?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if dropIsOptional {
                    Section {
                        Button("Don't Drop Anyone") { choose(nil) }
                    } footer: {
                        Text("You have an open spot for him.")
                    }
                }
                Section {
                    if droppable.isEmpty {
                        Text("Everyone on your roster is locked right now.").foregroundStyle(.secondary)
                    }
                    ForEach(droppable, id: \.player.id) { player in
                        Button {
                            choose(player.player)
                        } label: {
                            LabeledContent {
                                Text(player.player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
                                    .monospacedDigit()
                            } label: {
                                Text(player.player.name)
                                Text("\(player.player.position.rawValue) · \(player.starterIndex == nil ? "Bench" : "Starter")")
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text(dropIsOptional ? "Or Drop" : "Drop")
                } footer: {
                    Text(isClaim
                         ? "The drop only happens if the claim is awarded."
                         : "Your roster is full, so someone has to go. Locked players can't be dropped.")
                }
            }
            .navigationTitle(isClaim ? "Claim \(adding.name)" : "Add \(adding.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choose(_ player: PlayerSummary?) {
        onChoose(player)
        dismiss()
    }
}

/// Builds the players model from the environment.
struct PlayersScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        PlayersView(model: PlayersModel(league: league, session: session, live: live, leagues: leagues))
            .id("\(league.id)-\(league.status)")
    }
}

#Preview("Players") {
    NavigationStack { PlayersView(model: .preview()).navigationTitle("Players") }
}

#Preview("Drop picker") {
    DropPickerSheet(adding: SampleData.players[0], isClaim: true, droppable: SampleData.team(id: UUID()).players,
                    dropIsOptional: true) { _ in }
}
