import FantasyCore
import SwiftUI

/// A team's starters and bench, with points so far. The owner moves players
/// by tapping their position badges and drops players here (RULES.md §2, §6, §7).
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
                if !rounds.isEmpty {
                    Section("Points by Round") {
                        ForEach(rounds, id: \.round) { round in
                            LabeledContent(round.round.label) {
                                Text("\(round.starterPoints.formatted(.number.precision(.fractionLength(1)))) · bench \(round.benchPoints.formatted(.number.precision(.fractionLength(1))))")
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                rosterSections(team)
                if !team.contributions.isEmpty {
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
        Section {
            ForEach(team.starterPositions.indices, id: \.self) { slot in
                let player = team.players.first { $0.starterIndex == slot }
                SlotRow(position: team.starterPositions[slot], player: player,
                        moves: player.map { model.moves(for: $0.player.id) } ?? model.moves(intoEmpty: slot),
                        noMovesMessage: player.map { model.noMovesMessage(for: $0.player.id) } ?? model.noMovesMessage(intoEmpty: slot),
                        onMove: move)
                    .swipeActions { dropAction(player) }
            }
        } header: {
            Text("Starters")
        } footer: {
            if model.canEdit {
                Text("Tap a position badge to move a player.")
            }
        }
        Section {
            let bench = team.players.filter { $0.starterIndex == nil }
            if bench.isEmpty {
                Text("Nobody on the bench.").foregroundStyle(.secondary)
            }
            ForEach(bench, id: \.player.id) { player in
                SlotRow(position: nil, player: player, moves: model.moves(for: player.player.id),
                        noMovesMessage: model.noMovesMessage(for: player.player.id), onMove: move)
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

    private func move(_ move: LineupMove) {
        Task { await model.apply(move) }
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

    private func total(_ team: TeamDetailResponse) -> Decimal {
        team.contributions.reduce(0) { $0 + $1.starterPoints }
    }
}

/// A starter slot or bench row: the player, his school, and a lock if his
/// game has started. Starters show the slot's position badge, bench players
/// their own. With moves, the badge opens them, or says why there are none;
/// the rest of the row opens the player's details.
struct SlotRow: View {
    let position: Position?
    let player: RosterPlayer?
    var moves: [LineupMove] = []
    /// Shown in the badge's menu when there are no moves, e.g. "No bench player can play SG."
    var noMovesMessage: String?
    var onMove: (LineupMove) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 12) {
            badge
            if let player {
                NavigationLink(value: PlayerSelection(id: player.player.id, name: player.player.name)) {
                    details(player)
                }
            } else {
                Text("Empty").foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let badge = position ?? player?.player.position {
            if moves.isEmpty, noMovesMessage == nil {
                PositionBadge(position: badge)
            } else {
                Menu {
                    if let noMovesMessage {
                        Text(noMovesMessage)
                    }
                    ForEach(moves) { move in
                        Button(move.title) { onMove(move) }
                    }
                } label: {
                    PositionBadge(position: badge)
                }
                // Its own tap target, separate from the row's link.
                .buttonStyle(.borderless)
                .accessibilityLabel(player.map { "Move \($0.player.name)" } ?? "Fill the \(badge.name) spot")
                .accessibilityIdentifier("lineup-\(player?.player.name ?? "empty-\(badge.rawValue)")")
            }
        }
    }

    private func details(_ player: RosterPlayer) -> some View {
        HStack(spacing: 12) {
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
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(player.player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.primary)
                Text("projected").font(.caption2).foregroundStyle(.secondary)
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
