import FantasyCore
import Foundation
import Observation

/// Who's signed in, their login token, and which server the app talks to.
///
/// The token lives in the Keychain; the server address in UserDefaults.
/// Every REST call goes through `api`, and failures go through `handle(_:)`
/// so an expired token signs the user out wherever it's noticed.
@Observable
final class Session {
    enum State: Equatable {
        /// Checking a saved token with the server at launch.
        case restoring
        /// A saved token couldn't be checked, e.g. the server isn't running.
        /// The token is kept so Retry can sign straight back in.
        case restoreFailed(message: String)
        case signedOut
        case signedIn(UserResponse)
    }

    static let defaultServerURL: URL = {
        guard let url = URL(string: "http://localhost:8080") else { preconditionFailure("Invalid default server URL") }
        return url
    }()
    private static let serverURLKey = "serverURL"

    private(set) var state: State
    /// Shown on the sign-in screen, e.g. after the token expires.
    var notice: String?
    private(set) var serverURL: URL

    private var token: String?
    private let tokens: any TokenStore
    private let defaults: UserDefaults
    private let urlSession: URLSession

    init(tokens: any TokenStore = KeychainTokenStore(), defaults: UserDefaults = .standard, urlSession: URLSession = .shared) {
        self.tokens = tokens
        self.defaults = defaults
        self.urlSession = urlSession
        self.serverURL = defaults.string(forKey: Self.serverURLKey).flatMap(URL.init(string:)) ?? Self.defaultServerURL
        let saved = tokens.load()
        self.token = saved
        self.state = saved == nil ? .signedOut : .restoring
    }

    var api: APIClient {
        APIClient(baseURL: serverURL, token: token, urlSession: urlSession)
    }

    /// `api.send`, signing out if the login has expired (`handle(_:)`).
    func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIClientError) -> Response {
        do {
            return try await api.send(endpoint)
        } catch {
            handle(error)
            throw error
        }
    }

    var user: UserResponse? {
        if case .signedIn(let user) = state { return user }
        return nil
    }

    // MARK: - Signing in and out

    /// At launch: checks a saved token with `GET /me`.
    func restore() async {
        guard token != nil else {
            state = .signedOut
            return
        }
        state = .restoring
        do {
            state = .signedIn(try await api.send(.me))
        } catch .unauthorized {
            signOut(notice: "Your sign-in expired. Please sign in again.")
        } catch {
            state = .restoreFailed(message: error.message)
        }
    }

    func signIn(username: String, password: String) async throws(APIClientError) {
        let auth = try await api.send(.login(LoginRequest(username: username, password: password)))
        signedIn(auth)
    }

    func signUp(username: String, password: String) async throws(APIClientError) {
        let auth = try await api.send(.signup(SignupRequest(username: username, password: password)))
        signedIn(auth)
    }

    func signOut(notice: String? = nil) {
        tokens.delete()
        token = nil
        self.notice = notice
        state = .signedOut
    }

    /// Call with any API failure. A 401 while signed in means the token
    /// expired (docs/System_Architecture.md §4.5), so this signs out.
    func handle(_ error: APIClientError) {
        if case .unauthorized = error, token != nil {
            signOut(notice: "Your sign-in expired. Please sign in again.")
        }
    }

    private func signedIn(_ auth: AuthResponse) {
        tokens.save(auth.token)
        token = auth.token
        notice = nil
        state = .signedIn(auth.user)
    }

    // MARK: - Server address

    /// Checks and saves a new server address, e.g. `http://localhost:8080`.
    /// Returns a problem to show, or `nil` if it was saved.
    func setServerURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil else {
            return "Enter a full address starting with http:// or https://, like \(Self.defaultServerURL.absoluteString)."
        }
        serverURL = url
        defaults.set(url.absoluteString, forKey: Self.serverURLKey)
        return nil
    }

    // MARK: - Form checks

    /// Problems with a new account's details, checked before calling the
    /// server, which applies the same rules.
    static func signupProblems(username: String, password: String) -> [String] {
        var problems: [String] = []
        let range = SignupRequest.usernameLengthRange
        let allowed = username.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }
        if !range.contains(username.count) || !allowed {
            problems.append("Usernames are \(range.lowerBound)–\(range.upperBound) letters, numbers, or underscores.")
        }
        if password.count < SignupRequest.minimumPasswordLength {
            problems.append("Passwords need at least \(SignupRequest.minimumPasswordLength) characters.")
        }
        return problems
    }
}

#if DEBUG
extension Session {
    /// A session for previews, never touching the network or Keychain.
    static func preview(_ state: State = .signedIn(SampleData.user)) -> Session {
        let session = Session(tokens: InMemoryTokenStore(token: state == .signedOut ? nil : "preview-token"),
                              defaults: UserDefaults(suiteName: "preview") ?? .standard)
        session.state = state
        return session
    }
}
#endif
