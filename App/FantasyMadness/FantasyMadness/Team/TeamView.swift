import FantasyCore
import SwiftUI

/// A team's starters and bench, with points so far. The owner edits the
/// lineup and drops players here (RULES.md §2, §6, §7).
struct TeamView: View {
    @State var model: TeamModel
    /// From the standings: this team's points in each scoring round so far.
    var rounds: [RoundPoints] = []
    /// The title until the team loads; then it's "Team – 123.4 Points".
    var fallbackTitle = "My Team"
    @State private var confirmingDrop: PlayerSummary?

    var body: some View {
        List {
            if let team = model.team {
                if team.openSpots > 0 || model.problem != nil {
                    header(team)
                }
                if !rounds.isEmpty, model.draft == nil {
                    Section("Points by Round") {
                        ForEach(rounds, id: \.round) { round in
                            LabeledContent(round.round.label) {
                                Text("\(round.starterPoints.formatted(.number.precision(.fractionLength(1)))) · bench \(round.benchPoints.formatted(.number.precision(.fractionLength(1))))")
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                if let draft = model.draft {
                    editingSections(draft)
                } else {
                    rosterSections(team)
                }
                if !team.contributions.isEmpty, model.draft == nil {
                    contributions(team)
                }
            } else if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .themedBackground()
        .navigationDestination(for: PlayerSelection.self) { selection in
            PlayerDetailView(league: model.league, playerID: selection.id, name: selection.name)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            // A custom large title so long team names wrap instead of truncating.
            ToolbarItem(placement: .largeTitle) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
            editToolbar
        }
        .refreshable { await model.reload() }
        .confirmationDialog("Drop \(confirmingDrop?.name ?? "")?", isPresented: isConfirmingDrop, titleVisibility: .visible,
                            presenting: confirmingDrop) { player in
            Button("Drop \(player.name)", role: .destructive) { Task { await model.drop(player) } }
        } message: { _ in
            Text(model.league.settings.dropWaitPeriod == .instant
                 ? "Anyone can add him right away."
                 : "He can only be picked up by waiver claim for a while (\(model.league.settings.dropWaitPeriod.label.lowercased())).")
        }
        .task { await model.run() }
    }

    /// "Team – 123.4 Points" once the team loads.
    private var title: String {
        model.team.map { "\($0.team.name) – \(total($0).formatted(.number.precision(.fractionLength(1)))) Points" } ?? fallbackTitle
    }

    private var isConfirmingDrop: Binding<Bool> {
        Binding { confirmingDrop != nil } set: { if !$0 { confirmingDrop = nil } }
    }

    // MARK: - Sections

    private func header(_ team: TeamDetailResponse) -> some View {
        Section {
            if team.openSpots > 0 {
                LabeledContent("Open roster spots", value: "\(team.openSpots)")
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private func rosterSections(_ team: TeamDetailResponse) -> some View {
        Section("Starters") {
            ForEach(team.starterPositions.indices, id: \.self) { slot in
                let player = team.players.first { $0.starterIndex == slot }
                SlotRow(position: team.starterPositions[slot], player: player)
                    .swipeActions { dropAction(player) }
            }
        }
        Section {
            let bench = team.players.filter { $0.starterIndex == nil }
            if bench.isEmpty {
                Text("Nobody on the bench.").foregroundStyle(.secondary)
            }
            ForEach(bench, id: \.player.id) { player in
                SlotRow(position: nil, player: player)
                    .swipeActions { dropAction(player) }
            }
        } header: {
            Text("Bench")
        } footer: {
            Text("Bench players don't score. Locked players (🔒) are in a game this round and can't move until the round ends.")
        }
    }

    @ViewBuilder
    private func dropAction(_ player: RosterPlayer?) -> some View {
        if model.canEdit, let player, !player.isLocked {
            Button("Drop", role: .destructive) { confirmingDrop = player.player }
        }
    }

    @ViewBuilder
    private func editingSections(_ draft: LineupDraft) -> some View {
        Section {
            ForEach(draft.starterPositions.indices, id: \.self) { slot in
                let current = draft.player(in: slot)
                let candidates = draft.candidates(for: slot)
                Menu {
                    ForEach(candidates, id: \.player.id) { candidate in
                        Button("\(candidate.player.name) (\(candidate.player.position.rawValue))") {
                            model.draft?.move(candidate.player.id, to: slot)
                        }
                    }
                    if let current, !current.isLocked {
                        Divider()
                        Button("Move \(current.player.name) to Bench", systemImage: "arrow.down") {
                            model.draft?.moveToBench(current.player.id)
                        }
                    }
                } label: {
                    SlotRow(position: draft.starterPositions[slot], player: current, isEditing: true)
                }
                .disabled(current?.isLocked == true || (candidates.isEmpty && current == nil))
            }
        } header: {
            Text("Starters")
        } footer: {
            Text("Tap a spot to choose who plays there.")
        }
        Section("Bench") {
            ForEach(draft.bench, id: \.player.id) { player in
                let slots = draft.starterPositions.indices.filter { draft.candidates(for: $0).contains { $0.player.id == player.player.id } }
                Menu {
                    ForEach(slots, id: \.self) { slot in
                        Button("Start at \(draft.starterPositions[slot].rawValue)") { model.draft?.move(player.player.id, to: slot) }
                    }
                } label: {
                    SlotRow(position: nil, player: player, isEditing: true)
                }
                .disabled(player.isLocked || slots.isEmpty)
            }
        }
        let problems = model.draftProblems
        if !problems.isEmpty {
            Section {
                ForEach(problems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
    }

    private func contributions(_ team: TeamDetailResponse) -> some View {
        Section {
            ForEach(team.contributions, id: \.player.id) { contribution in
                LabeledContent {
                    Text(contribution.starterPoints.formatted(.number.precision(.fractionLength(1))))
                        .monospacedDigit()
                } label: {
                    Text(contribution.player.name)
                    if !contribution.isOnRoster {
                        Text("Dropped").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Points by Player")
        } footer: {
            Text("Points scored while starting for this team (RULES.md §5.4).")
        }
    }

    @ToolbarContentBuilder
    private var editToolbar: some ToolbarContent {
        if model.draft != nil {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { model.cancelEditing() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", role: .confirm) { Task { await model.saveLineup() } }
                    .disabled(model.draft?.hasChanges != true || !model.draftProblems.isEmpty || model.isSaving)
            }
        } else if model.canEdit {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit Lineup") { model.startEditing() }
                    .disabled(model.team == nil)
            }
        }
    }

    private func total(_ team: TeamDetailResponse) -> Decimal {
        team.contributions.reduce(0) { $0 + $1.starterPoints }
    }
}

/// A starter slot or bench row: the player, his school, and a lock if his
/// game has started. Starters show the slot's position badge, bench players
/// their own. Not editing, it opens the player's details.
struct SlotRow: View {
    let position: Position?
    let player: RosterPlayer?
    var isEditing = false

    var body: some View {
        if let player, !isEditing {
            NavigationLink(value: PlayerSelection(id: player.player.id, name: player.player.name)) { content }
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if let badge = position ?? player?.player.position {
                PositionBadge(position: badge)
            }
            if let player {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(player.player.name).foregroundStyle(.primary)
                        if player.isLocked {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(.orange)
                                .accessibilityLabel("Locked")
                        }
                    }
                    Text("\(player.player.position.rawValue) · \(player.player.school.name) · \(player.player.school.seed) seed\(player.player.school.isEliminated ? " · eliminated" : "")")
                        .font(.caption)
                        .foregroundStyle(player.player.school.isEliminated ? .red : .secondary)
                }
                // Menu labels center wrapped text otherwise.
                .multilineTextAlignment(.leading)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(player.player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.primary)
                    Text("projected").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Empty").foregroundStyle(.secondary)
                Spacer()
            }
            if isEditing, player?.isLocked != true {
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }
}

/// Builds the team model from the environment.
struct TeamScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        if let mine = leagues.myTeam(in: league), league.status != .setup {
            TeamView(model: TeamModel(league: league, teamID: mine.id, session: session, live: live, leagues: leagues))
                .id("\(league.id)-\(league.status)")
        } else {
            ContentUnavailableView("No Roster Yet", systemImage: "person.crop.square",
                                   description: Text("Your players show up here once the draft starts."))
                .navigationTitle("My Team")
        }
    }
}

#Preview("Roster") {
    NavigationStack { TeamView(model: .preview()) }
}

#Preview("Editing") {
    NavigationStack { TeamView(model: .preview(editing: true)) }
}
