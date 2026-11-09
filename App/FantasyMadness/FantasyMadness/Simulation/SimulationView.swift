import FantasyCore
import SwiftUI

/// Testing tools for a server in simulation mode: load a mock tournament,
/// move tournament time forward, set the clock's speed, and correct stats.
struct SimulationView: View {
    /// True when shown as a sheet rather than pushed.
    var showsDoneButton = false
    @Environment(Session.self) private var session
    @Environment(LeagueStore.self) private var leagues
    @Environment(\.dismiss) private var dismiss
    @State private var model: SimulationModel?

    var body: some View {
        Group {
            if let model {
                SimulationForm(model: model)
            } else {
                Color.clear.onAppear { model = SimulationModel(session: session, leagues: leagues) }
            }
        }
        .themedBackground()
        .navigationTitle("Simulation")
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct SimulationForm: View {
    let model: SimulationModel
    @Environment(LeagueStore.self) private var leagues
    @State private var seedText = ""
    @State private var hours = 6
    @State private var confirmingEnd = false

    var body: some View {
        Form {
            statusSection
            if model.status != nil, model.tournament?.isComplete == false {
                controlsSection
            }
            if model.status != nil, let league = leagues.selected, league.status == .active || league.status == .complete {
                Section {
                    NavigationLink("Correct a Box Score") { StatCorrectionView(league: league) }
                } footer: {
                    Text("Uses \(league.name)'s player list. Every league's scores update.")
                }
            }
            loadSection
            if let problem = model.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .disabled(model.isWorking)
        .overlay { if model.isWorking { ProgressView().controlSize(.large) } }
        .confirmationDialog("Restart the tournament?", isPresented: forceBinding, titleVisibility: .visible) {
            Button("Restart and Reset Leagues", role: .destructive) { Task { await model.start(seed: UInt64(seedText), force: true) } }
            Button("Cancel", role: .cancel) { model.cancelForce() }
        } message: {
            Text(model.problem ?? "")
        }
        .confirmationDialog("Play the rest of the tournament?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("Play Through the Championship") { Task { await model.advance(.endOfTournament) } }
        } message: {
            Text("Every game, unlock, and claims batch happens in order. This can take a moment.")
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .task(id: model.status?.speed) {
            // While the clock runs on its own, keep the status current.
            guard let speed = model.status?.speed, speed > 0 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await model.load()
            }
        }
    }

    private var forceBinding: Binding<Bool> {
        Binding { model.needsForceConfirmation } set: { if !$0 { model.cancelForce() } }
    }

    private var statusSection: some View {
        Section("Tournament") {
            if let tournament = model.tournament {
                LabeledContent("Round", value: tournament.isComplete ? "Complete" : tournament.currentRound?.label ?? "—")
                if let status = model.status {
                    LabeledContent("Tournament time", value: status.simulatedTime.formatted(date: .abbreviated, time: .shortened))
                    if let next = status.nextEventAt {
                        LabeledContent("Next tip-off or final", value: next.formatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent("Events played", value: "\(status.eventsPlayed)")
                }
                LabeledContent("Seed", value: tournament.seed.map(String.init) ?? "—")
            } else if model.hasLoaded {
                Text("No tournament is loaded.").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
    }

    private var controlsSection: some View {
        Section {
            Button("Next Tip-off or Final", systemImage: "forward.frame") { Task { await model.advance(.nextEvent) } }
                .accessibilityIdentifier("advanceNextEvent")
            Button("End of This Round", systemImage: "forward.end") { Task { await model.advance(.endOfRound) } }
                .accessibilityIdentifier("advanceEndOfRound")
            HStack {
                Button("Forward \(hours) \(hours == 1 ? "Hour" : "Hours")", systemImage: "clock.arrow.circlepath") {
                    Task { await model.advance(.hours, hours: Double(hours)) }
                }
                Spacer()
                Stepper("Hours", value: $hours, in: 1...48)
                    .labelsHidden()
            }
            Button("Through the Championship", systemImage: "trophy") { confirmingEnd = true }
            Picker("Clock speed", selection: speedBinding) {
                ForEach(SimulationModel.Speed.choices) { Text($0.label).tag($0.value) }
            }
        } header: {
            Text("Move Time Forward")
        } footer: {
            Text("Everything in between happens in order: games, lineup locks, unlocks, and claims batches. \"End of This Round\" also waits out each league's unlock delay.")
        }
    }

    private var speedBinding: Binding<Double> {
        Binding { model.status?.speed ?? 0 } set: { speed in Task { await model.setSpeed(speed) } }
    }

    private var loadSection: some View {
        Section {
            TextField("Seed (optional)", text: $seedText)
                .keyboardType(.numberPad)
            Button(model.tournament == nil ? "Load Tournament" : "Load New Tournament") {
                Task { await model.start(seed: UInt64(seedText), force: false) }
            }
            .disabled(!seedText.isEmpty && UInt64(seedText) == nil)
            .accessibilityIdentifier("loadTournament")
        } header: {
            Text("Mock Tournament")
        } footer: {
            Text("The same seed always plays out the same way. Leave it empty for a random one. The server must be running with SIMULATION_MODE=true.")
        }
    }
}

#Preview {
    NavigationStack { SimulationView(showsDoneButton: true) }
        .environment(Session.preview())
        .environment(LeagueStore.preview())
}
