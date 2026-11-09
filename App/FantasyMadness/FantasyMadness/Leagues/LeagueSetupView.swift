import FantasyCore
import SwiftUI

/// Before the draft: who's in, the invite code, and (for the commissioner)
/// CPU teams and starting the draft (RULES.md §1, §4, §10).
struct LeagueSetupView: View {
    let league: LeagueResponse
    @Environment(LeagueStore.self) private var leagues
    @State private var problem: String?
    @State private var needsTournament = false
    @State private var showingSimulation = false
    @State private var confirmingStart = false
    @State private var isWorking = false

    var body: some View {
        List {
            Section {
                LabeledContent("Status", value: league.status.label)
                LabeledContent("Teams", value: "\(league.teams.count) of \(league.settings.teamCount)")
            }

            Section("Teams") {
                ForEach(league.teams, id: \.id) { team in
                    TeamRow(team: team, isMine: team.id == leagues.myTeam(in: league)?.id,
                            isCommissioner: team.ownerUserID == league.commissionerUserID)
                }
            }

            if isCommissioner {
                if let code = league.inviteCode {
                    Section {
                        LabeledContent("Invite code") {
                            Text(code).font(.body.monospaced()).textSelection(.enabled)
                        }
                        ShareLink(item: "Join my Fantasy Madness league \"\(league.name)\" with invite code \(code).") {
                            Label("Share Invite", systemImage: "square.and.arrow.up")
                        }
                        Button("New Code", systemImage: "arrow.clockwise") { perform { try await leagues.newInviteCode(league.id) } }
                    } header: {
                        Text("Invite")
                    } footer: {
                        Text("A new code stops the old one from working.")
                    }
                }

                Section {
                    Button("Fill Open Spots with CPU Teams", systemImage: "cpu") {
                        perform { try await leagues.fillWithCPUTeams(league.id) }
                    }
                    .disabled(openSpots == 0)
                    Button("Start Draft", systemImage: "play.fill") { confirmingStart = true }
                        .disabled(openSpots > 0)
                        .accessibilityIdentifier("startDraft")
                } footer: {
                    Text(openSpots > 0
                         ? "\(openSpots) open \(openSpots == 1 ? "spot" : "spots"). Every spot needs a team before the draft can start."
                         : "Draft order is random. Settings lock once the draft starts.")
                }
            } else {
                Section {
                    Label("Waiting for the commissioner to start the draft.", systemImage: "hourglass")
                }
            }

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    if needsTournament {
                        Button("Load a Tournament") { showingSimulation = true }
                    }
                }
            }
        }
        .themedBackground()
        .disabled(isWorking)
        .refreshable { perform { try await leagues.refresh(league.id) } }
        .confirmationDialog("Start the draft?", isPresented: $confirmingStart, titleVisibility: .visible) {
            Button("Start Draft") { perform { try await leagues.startDraft(league.id) } }
        } message: {
            Text("League settings lock and the draft order is set at random.")
        }
        .sheet(isPresented: $showingSimulation) {
            NavigationStack { SimulationView(showsDoneButton: true) }
        }
    }

    private var isCommissioner: Bool { leagues.isCommissioner(of: league) }
    private var openSpots: Int { max(league.settings.teamCount - league.teams.count, 0) }

    /// Runs a server action, showing any problem below.
    private func perform(_ action: @escaping () async throws -> Void) {
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                try await action()
                problem = nil
                needsTournament = false
            } catch {
                // LeagueStore only throws APIClientError.
                let apiError = error as? APIClientError
                problem = apiError?.message ?? error.localizedDescription
                needsTournament = apiError?.code == APIErrorCode.noTournament
            }
        }
    }
}

struct TeamRow: View {
    let team: TeamResponse
    var isMine = false
    var isCommissioner = false
    @ScaledMetric private var iconWidth = 24.0

    var body: some View {
        HStack {
            Image(systemName: team.isCPU ? "cpu" : "person.fill")
                .foregroundStyle(.secondary)
                .frame(minWidth: iconWidth)
                .accessibilityHidden(true)
            Text(team.name)
            Spacer()
            if isMine { Text("You").foregroundStyle(.secondary) }
            if isCommissioner {
                Image(systemName: "crown.fill").foregroundStyle(.yellow)
                    .accessibilityLabel("Commissioner")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Commissioner") {
    NavigationStack {
        LeagueSetupView(league: SampleData.league).navigationTitle("Draft")
    }
    .environment(LeagueStore.preview())
}

#Preview("Member") {
    var league = SampleData.league
    league.commissionerUserID = UUID()
    league.inviteCode = nil
    return NavigationStack {
        LeagueSetupView(league: league).navigationTitle("Draft")
    }
    .environment(LeagueStore.preview([league]))
}
