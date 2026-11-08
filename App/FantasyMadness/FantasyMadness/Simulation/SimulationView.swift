import FantasyCore
import SwiftUI

/// Testing tools for a server in simulation mode: see the loaded tournament
/// and load a new one. Advancing time and the other controls come in
/// slice 5e.
struct SimulationView: View {
    /// True when shown as a sheet rather than pushed.
    var showsDoneButton = false
    @Environment(Session.self) private var session
    @Environment(LeagueStore.self) private var leagues
    @Environment(\.dismiss) private var dismiss
    @State private var tournament: TournamentResponse?
    @State private var hasLoaded = false
    @State private var seedText = ""
    @State private var problem: String?
    @State private var confirmingForce = false
    @State private var isWorking = false

    var body: some View {
        Form {
            Section("Tournament") {
                if let tournament {
                    LabeledContent("Seed", value: tournament.seed.map(String.init) ?? "—")
                    LabeledContent("Round", value: tournament.isComplete ? "Complete" : tournament.currentRound?.label ?? "—")
                    LabeledContent("Schools", value: "\(tournament.teamCount)")
                    LabeledContent("Players", value: "\(tournament.playerCount)")
                    if let tipOff = tournament.firstTipOff {
                        LabeledContent("First tip-off", value: tipOff.formatted(date: .abbreviated, time: .shortened))
                    }
                } else if hasLoaded {
                    Text("No tournament is loaded.").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }

            Section {
                TextField("Seed (optional)", text: $seedText)
                    .keyboardType(.numberPad)
                Button(tournament == nil ? "Load Tournament" : "Load New Tournament") { Task { await start(force: false) } }
                    .disabled(isWorking || (!seedText.isEmpty && seed == nil))
                    .accessibilityIdentifier("loadTournament")
            } header: {
                Text("Mock Tournament")
            } footer: {
                Text("The same seed always plays out the same way. Leave it empty for a random one. The server must be running with SIMULATION_MODE=true.")
            }

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Simulation")
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .confirmationDialog("Restart the tournament?", isPresented: $confirmingForce, titleVisibility: .visible) {
            Button("Restart and Reset Leagues", role: .destructive) { Task { await start(force: true) } }
        } message: {
            Text(problem ?? "")
        }
        .task { await load() }
    }

    private var seed: UInt64? { UInt64(seedText) }

    private func load() async {
        do {
            tournament = try await session.api.send(.tournament)
        } catch {
            if error.code != APIErrorCode.noTournament {
                session.handle(error)
                problem = error.message
            }
            tournament = nil
        }
        hasLoaded = true
    }

    private func start(force: Bool) async {
        isWorking = true
        defer { isWorking = false }
        do {
            tournament = try await session.api.send(.startSimulation(StartSimulationRequest(seed: seed, force: force ? true : nil)))
            problem = nil
            // A forced restart puts drafting leagues back to setup.
            if force { await leagues.load() }
        } catch {
            session.handle(error)
            // The admin routes don't exist unless the server is in simulation mode.
            if case .server(404, let body) = error, body.code == nil {
                problem = "This server isn't in simulation mode. Start it with SIMULATION_MODE=true."
            } else {
                problem = error.message
            }
            if error.code == APIErrorCode.leaguesInProgress { confirmingForce = true }
        }
    }
}

#Preview {
    NavigationStack { SimulationView(showsDoneButton: true) }
        .environment(Session.preview())
        .environment(LeagueStore.preview())
}
