import FantasyCore
import SwiftUI

/// A new league, with the user as commissioner (RULES.md §1).
struct CreateLeagueView: View {
    @Environment(LeagueStore.self) private var leagues
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var teamName = ""
    @State private var settings = LeagueSettings.defaults(teamCount: 10)
    @State private var problem: String?
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                TextField("League name", text: $name)
                    .accessibilityIdentifier("leagueName")
                TextField("Your team name", text: $teamName)
                    .accessibilityIdentifier("teamName")
            } footer: {
                Text("Settings lock when the draft starts. Until then you can change them in More › League Settings.")
            }

            LeagueSettingsForm(settings: $settings)

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("New League")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", role: .confirm) { Task { await create() } }
                    .disabled(!canCreate || isSaving)
                    .accessibilityIdentifier("createLeague")
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private var canCreate: Bool {
        !trimmed(name).isEmpty && !trimmed(teamName).isEmpty && settings.validationErrors().isEmpty
    }

    private func create() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await leagues.create(CreateLeagueRequest(name: trimmed(name), teamName: trimmed(teamName), settings: settings))
            dismiss()
        } catch {
            problem = error.message
        }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#Preview {
    NavigationStack { CreateLeagueView() }
        .environment(LeagueStore.preview([]))
}
