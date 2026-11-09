import FantasyCore
import SwiftUI

/// The selected league's settings. The commissioner can edit them until the
/// draft starts (RULES.md §1); everyone else sees them read-only.
struct LeagueSettingsView: View {
    let league: LeagueResponse
    @Environment(LeagueStore.self) private var leagues
    @State private var draft: LeagueSettings?
    @State private var problem: String?
    @State private var isSaving = false

    var body: some View {
        Form {
            if canEdit {
                LeagueSettingsForm(settings: binding, minimumTeams: league.teams.count)
            } else {
                Section {
                    Label(league.status == .setup ? "Only the commissioner can change settings." : "Settings locked when the draft started.",
                          systemImage: "lock")
                }
                LeagueSettingsSummary(settings: league.settings)
            }

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .themedBackground()
        .navigationTitle("League Settings")
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { Task { await save() } }
                        .disabled(!hasChanges || binding.wrappedValue.validationErrors().isEmpty == false || isSaving)
                }
            }
        }
    }

    private var canEdit: Bool {
        league.status == .setup && leagues.isCommissioner(of: league)
    }

    private var hasChanges: Bool {
        draft.map { $0 != league.settings } ?? false
    }

    /// Edits a copy, starting from the league's current settings.
    private var binding: Binding<LeagueSettings> {
        Binding { draft ?? league.settings } set: { draft = $0 }
    }

    private func save() async {
        guard let draft else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await leagues.updateSettings(draft, for: league.id)
            self.draft = nil
            problem = nil
        } catch {
            problem = error.message
        }
    }
}

#Preview("Commissioner") {
    NavigationStack { LeagueSettingsView(league: SampleData.league) }
        .environment(LeagueStore.preview())
}

#Preview("Locked") {
    var league = SampleData.league
    league.status = .active
    return NavigationStack { LeagueSettingsView(league: league) }
        .environment(LeagueStore.preview([league]))
}
