import FantasyCore
import SwiftUI

/// The live draft room (RULES.md §4): who's on the clock, available players
/// to pick from, the draft board, and the user's picks so far.
struct DraftRoomView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case players = "Players"
        case board = "Board"
        case byTeam = "By Team"
        var id: Self { self }
    }

    @State var model: DraftRoomModel
    @Environment(LiveConnection.self) private var live
    @State private var pane = Pane.players
    @State private var confirming: PlayerSummary?
    @State private var confirmingAutoPick = false
    @State private var shownPlayer: PlayerSelection?
    /// The team shown in By Team; `nil` means the user's own.
    @State private var viewedTeamID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            OnTheClockCard(model: model, connection: live.status)
                .padding(.horizontal)
                .padding(.bottom, 8)
            Picker("Show", selection: $pane) {
                ForEach(Pane.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            if pane == .players {
                PositionFilterBar(selection: $model.query.position, positions: model.filterPositions)
                    .padding(.horizontal)
                    .padding(.top, 8)
                if let open = model.openPositions, !open.isEmpty {
                    Text("Your bench is full, so only players who can start at \(open.map(\.rawValue).formatted(.list(type: .or))) show.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 6)
                }
            }

            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.top, 8)
            }

            switch pane {
            case .players: playersList
            case .board: DraftBoardList(model: model) { shownPlayer = $0 }
            case .byTeam: byTeamList
            }
        }
        .themedBackground()
        .toolbar {
            if model.isCommissioner, model.draft?.currentPick != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Commissioner", systemImage: "crown") {
                        Button("Auto-Pick for \(model.draft?.currentPick.map { model.teamName($0.teamID) } ?? "Team on the Clock")",
                               systemImage: "wand.and.stars") { confirmingAutoPick = true }
                    }
                }
            }
        }
        .confirmationDialog("Draft \(confirming?.name ?? "")?", isPresented: isConfirmingPick, titleVisibility: .visible,
                            presenting: confirming) { player in
            Button("Draft \(player.name)") { Task { await model.pick(player) } }
        } message: { player in
            Text("\(player.position.rawValue) · \(player.school.name) (\(player.school.seed) seed) · \(player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1)))) projected points")
        }
        .confirmationDialog("Auto-pick for the team on the clock?", isPresented: $confirmingAutoPick, titleVisibility: .visible) {
            Button("Auto-Pick") { Task { await model.forceAutoPick() } }
        } message: {
            Text("They get the best available player at a needed position.")
        }
        .sheet(item: $shownPlayer) { selection in
            PlayerInfoSheet(leagueID: model.league.id, playerID: selection.id, name: selection.name)
        }
        .task { await model.run() }
        .task(id: model.query) {
            // Wait for typing to pause before searching.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.loadPlayers()
        }
    }

    private var isConfirmingPick: Binding<Bool> {
        Binding { confirming != nil } set: { if !$0 { confirming = nil } }
    }

    private var playersList: some View {
        List {
            ForEach(model.players, id: \.id) { player in
                DraftPlayerRow(player: player, canPick: model.isMyTurn && !model.isPicking) {
                    confirming = player
                } onSelect: {
                    shownPlayer = PlayerSelection(id: player.id, name: player.name)
                }
            }
            if model.players.isEmpty {
                if model.openPositions?.isEmpty == true {
                    ContentUnavailableView("Your Roster Is Full", systemImage: "checkmark.circle",
                                           description: Text("You've drafted every player you have room for."))
                } else {
                    ContentUnavailableView.search(text: model.query.search)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $model.query.search, prompt: "Player or school")
    }

    /// The team By Team shows: the chosen one, else the user's, else the first.
    private var shownTeamID: UUID? {
        viewedTeamID ?? model.myTeamID ?? model.draftTeams.first?.id
    }

    private var byTeamList: some View {
        let teamID = shownTeamID
        let picks = teamID.map(model.picks(for:)) ?? []
        return List {
            Picker("Team", selection: Binding { shownTeamID } set: { viewedTeamID = $0 }) {
                ForEach(model.draftTeams, id: \.id) { team in
                    Text(team.id == model.myTeamID ? "My Team" : team.name).tag(Optional(team.id))
                }
            }
            .pickerStyle(.menu)
            if picks.isEmpty {
                ContentUnavailableView("No Picks Yet", systemImage: "person.crop.square",
                                       description: Text(teamID == model.myTeamID
                                                         ? model.picksUntilMyTurn.map { $0 == 0 ? "You're on the clock." : "Your next pick is \($0) away." } ?? ""
                                                         : ""))
            }
            ForEach(picks, id: \.slot.overall) { pick in
                DraftPickRow(pick: pick, detail: "Round \(pick.slot.round), pick \(pick.slot.pickInRound) · #\(pick.slot.overall)") {
                    shownPlayer = $0
                }
            }
        }
        .listStyle(.plain)
    }
}

/// Who's on the clock, with a countdown to the auto-pick.
struct OnTheClockCard: View {
    let model: DraftRoomModel
    var connection: LiveConnection.Status = .connected
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let draft = model.draft, let current = draft.currentPick {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.isMyTurn ? "You're on the clock" : "On the clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(model.isMyTurn ? theme.highlight : .secondary)
                        .textCase(.uppercase)
                    Spacer()
                    Text("Round \(current.round) · Pick \(current.pickInRound) · #\(current.overall)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(model.teamName(current.teamID))
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    if let deadline = draft.pickDeadline {
                        Countdown(deadline: deadline)
                    } else {
                        Text("No timer").font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let away = model.picksUntilMyTurn, away > 0 {
                    Text("Your next pick is \(away) away.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if model.draft?.isComplete == true {
                Label("The draft is complete.", systemImage: "checkmark.seal.fill")
                    .font(.headline)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }

            if connection != .connected {
                Label("Reconnecting to live updates…", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(model.isMyTurn ? .regular.tint(theme.highlight.opacity(0.25)) : .regular, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// Seconds left before the auto-pick, counted down on the device. The server
/// sends only the deadline (docs/System_Architecture.md §4.4).
struct Countdown: View {
    let deadline: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(Int(deadline.timeIntervalSince(context.date).rounded(.up)), 0)
            Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
                .font(.title2.monospacedDigit().weight(.bold))
                .foregroundStyle(remaining <= 10 ? .red : .primary)
                .contentTransition(.numericText(countsDown: true))
                .accessibilityLabel("\(remaining) seconds left")
        }
    }
}

struct DraftPlayerRow: View {
    let player: PlayerSummary
    let canPick: Bool
    let onPick: () -> Void
    /// Opens the player's details; the whole row except the Draft button.
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelect) {
                details.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows player details")
            if canPick {
                Button("Draft", action: onPick)
                    .accessibilityLabel("Draft \(player.name)")
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("draft-\(player.name)")
            }
        }
    }

    private var details: some View {
        HStack(spacing: 12) {
            PositionBadge(position: player.position)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.name).font(.body.weight(.medium))
                Text("\(player.school.name) · \(player.school.seed) seed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(player.seasonAverages.points.formatted(.number.precision(.fractionLength(1)))) PPG · \(player.seasonAverages.rebounds.formatted(.number.precision(.fractionLength(1)))) RPG · \(player.seasonAverages.assists.formatted(.number.precision(.fractionLength(1)))) APG")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(player.projectedTournamentPoints.formatted(.number.precision(.fractionLength(1))))
                    .font(.headline.monospacedDigit())
                Text("projected").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// Every pick so far, then who's up next.
struct DraftBoardList: View {
    let model: DraftRoomModel
    /// Opens a drafted player's details.
    let onSelect: (PlayerSelection) -> Void

    var body: some View {
        List {
            if !model.upcoming.isEmpty {
                Section("Up Next") {
                    ForEach(model.upcoming, id: \.overall) { slot in
                        LabeledContent(model.teamName(slot.teamID), value: "#\(slot.overall)")
                            .fontWeight(slot.teamID == model.myTeamID ? .semibold : .regular)
                    }
                }
            }
            let picks = model.draft?.picks ?? []
            ForEach(Array(Set(picks.map(\.slot.round))).sorted(by: >), id: \.self) { round in
                Section("Round \(round)") {
                    ForEach(picks.filter { $0.slot.round == round }.reversed(), id: \.slot.overall) { pick in
                        DraftPickRow(pick: pick,
                                     detail: "#\(pick.slot.overall) · \(model.teamName(pick.slot.teamID))\(pick.isAutoPick ? " · auto-pick" : "")",
                                     onSelect: onSelect)
                    }
                }
            }
        }
    }
}

/// A pick on the board or in By Team: the player and his position, tappable
/// for his details. Skipped picks aren't tappable.
struct DraftPickRow: View {
    let pick: DraftPickResponse
    let detail: String
    let onSelect: (PlayerSelection) -> Void

    var body: some View {
        if let playerID = pick.playerID {
            Button {
                onSelect(PlayerSelection(id: playerID, name: pick.playerName))
            } label: {
                HStack {
                    content
                    Spacer()
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows player details")
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(pick.playerName ?? "Skipped (no player fit)")
                if let position = pick.position {
                    PositionBadge(position: position)
                }
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension LineupMode {
    /// Positions to filter the player list by.
    var filterPositions: [Position] {
        switch self {
        case .strict: [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center]
        case .simple: [.guard, .forward, .center]
        }
    }
}

#Preview("On the clock") {
    NavigationStack {
        DraftRoomView(model: .preview()).navigationTitle("Draft")
    }
    .environment(LiveConnection(session: .preview()))
}

#Preview("Waiting") {
    NavigationStack {
        DraftRoomView(model: .preview(onTheClock: false)).navigationTitle("Draft")
    }
    .environment(LiveConnection(session: .preview()))
}

/// Builds the draft room's model from the environment.
struct DraftRoomScreen: View {
    let league: LeagueResponse
    @Environment(Session.self) private var session
    @Environment(LiveConnection.self) private var live
    @Environment(LeagueStore.self) private var leagues

    var body: some View {
        DraftRoomView(model: DraftRoomModel(league: league, session: session, live: live, leagues: leagues))
            .id(league.id)
    }
}
