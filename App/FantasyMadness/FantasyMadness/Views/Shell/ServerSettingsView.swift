import SwiftUI

/// Which server the app talks to. The simulator reaches a server on this
/// Mac at `http://localhost:8080`.
struct ServerSettingsView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var problem: String?
    @State private var connection: ConnectionCheck?

    enum ConnectionCheck: Equatable {
        case checking, reachable, unreachable
    }

    var body: some View {
        Form {
            Section {
                TextField("Server address", text: $address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("serverAddress")
            } footer: {
                Text("Run the server on this Mac with `swift run App serve`. The default is \(Session.defaultServerURL.absoluteString).")
            }

            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }

            Section {
                Button("Check Connection") { Task { await check() } }
                    .disabled(connection == .checking)
                switch connection {
                case .checking: ProgressView()
                case .reachable: Label("The server is answering.", systemImage: "checkmark.circle").foregroundStyle(.green)
                case .unreachable: Label("No answer from that address.", systemImage: "xmark.circle").foregroundStyle(.red)
                case nil: EmptyView()
                }
                Button("Use Default Address") { address = Session.defaultServerURL.absoluteString }
            }
        }
        .navigationTitle("Server")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", role: .confirm) {
                    problem = session.setServerURL(address)
                    if problem == nil { dismiss() }
                }
            }
        }
        .onAppear { address = session.serverURL.absoluteString }
    }

    /// Checks the typed address without saving it.
    private func check() async {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)), url.host() != nil else {
            connection = .unreachable
            return
        }
        connection = .checking
        connection = await APIClient(baseURL: url, token: nil).checkConnection() ? .reachable : .unreachable
    }
}

#Preview {
    NavigationStack { ServerSettingsView() }
        .environment(Session.preview(.signedOut))
}
