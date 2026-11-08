import FantasyCore
import SwiftUI

/// Join a league with an invite code from its commissioner: look the code
/// up first, then pick a team name.
struct JoinLeagueView: View {
    @Environment(LeagueStore.self) private var leagues
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var preview: InvitePreviewResponse?
    @State private var teamName = ""
    @State private var problem: String?
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                TextField("Invite code", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .accessibilityIdentifier("inviteCode")
                    .onChange(of: code) { preview = nil; problem = nil }
                Button("Look Up") { Task { await lookUp() } }
                    .disabled(InviteCode.normalized(code).count != InviteCode.length || isWorking)
            } footer: {
                Text("Ask the commissioner for the league's \(InviteCode.length)-character code.")
            }

            if let preview {
                Section(preview.name) {
                    LabeledContent("Commissioner", value: preview.commissionerUsername)
                    LabeledContent("Teams", value: "\(preview.teamCount) of \(preview.settings.teamCount)")
                    LabeledContent("Roster size", value: "\(preview.settings.rosterSize)")
                    LabeledContent("Seed multiplier", value: preview.settings.seedMultiplier.label)
                    LabeledContent("Status", value: preview.status.label)
                }
                if preview.canJoin {
                    Section {
                        TextField("Your team name", text: $teamName)
                            .accessibilityIdentifier("teamName")
                    }
                } else {
                    Section {
                        Label(preview.status == .setup ? "This league is full." : "This league has already started drafting.",
                              systemImage: "lock")
                    }
                }
            }

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Join League")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Join", role: .confirm) { Task { await join() } }
                    .disabled(preview?.canJoin != true || teamName.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                    .accessibilityIdentifier("joinLeague")
            }
        }
    }

    private func lookUp() async {
        isWorking = true
        defer { isWorking = false }
        do {
            preview = try await leagues.previewInvite(code: code)
        } catch {
            problem = error.message
        }
    }

    private func join() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await leagues.join(code: code, teamName: teamName.trimmingCharacters(in: .whitespacesAndNewlines))
            dismiss()
        } catch {
            problem = error.message
        }
    }
}

#Preview {
    NavigationStack { JoinLeagueView() }
        .environment(LeagueStore.preview([]))
}
