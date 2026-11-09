import FantasyCore
import SwiftUI

/// Sign in, or create an account.
struct AuthView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Sign In"
        case signUp = "Create Account"
        var id: Self { self }
    }

    @Environment(Session.self) private var session
    @State private var mode = Mode.signIn
    @State private var username = ""
    @State private var password = ""
    @State private var problems: [String] = []
    @State private var isSubmitting = false
    @State private var showingServerSettings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }

                if let notice = session.notice {
                    Section {
                        Label(notice, systemImage: "info.circle")
                    }
                }

                Section {
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("username")
                    passwordField
                        .accessibilityIdentifier("password")
                } footer: {
                    if mode == .signUp {
                        Text("\(SignupRequest.usernameLengthRange.lowerBound)–\(SignupRequest.usernameLengthRange.upperBound) letters, numbers, or underscores. Passwords need at least \(SignupRequest.minimumPasswordLength) characters.")
                    }
                }

                if !problems.isEmpty {
                    Section {
                        ForEach(problems, id: \.self) { problem in
                            Label(problem, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                        }
                    }
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        Group {
                            if isSubmitting {
                                ProgressView()
                            } else {
                                Text(mode.rawValue)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(username.isEmpty || password.isEmpty || isSubmitting)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("submit")
                }
            }
            .themedBackground()
            .navigationTitle("Fantasy Madness")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Server", systemImage: "server.rack") { showingServerSettings = true }
                }
            }
            .sheet(isPresented: $showingServerSettings) {
                NavigationStack { ServerSettingsView() }
            }
            .onChange(of: mode) { problems = [] }
        }
    }

    /// UI tests get a plain field so iOS doesn't treat this as a login form:
    /// its "Use Strong Password?" and "Save Password?" sheets take over the
    /// keyboard and the next tap. Debug builds only (`LaunchOptions`).
    @ViewBuilder
    private var passwordField: some View {
        if LaunchOptions.isUITesting {
            TextField("Password", text: $password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } else {
            SecureField("Password", text: $password)
                .textContentType(mode == .signIn ? .password : .newPassword)
        }
    }

    private func submit() async {
        if mode == .signUp {
            problems = Session.signupProblems(username: username, password: password)
            guard problems.isEmpty else { return }
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            switch mode {
            case .signIn: try await session.signIn(username: username, password: password)
            case .signUp: try await session.signUp(username: username, password: password)
            }
        } catch {
            problems = [error.message]
        }
    }
}

#Preview {
    AuthView().environment(Session.preview(.signedOut))
}
