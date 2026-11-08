import Foundation
import Synchronization
@testable import FantasyMadness

/// A fake server for tests. Each `StubServer` gets its own host, so tests
/// running in parallel never see each other's responses.
final class StubServer: Sendable {
    struct Reply: Sendable {
        var status: Int
        var body: Data

        static func json(_ status: Int, _ text: String) -> Reply {
            Reply(status: status, body: Data(text.utf8))
        }
    }

    typealias Handler = @Sendable (URLRequest) -> Reply?

    let baseURL: URL
    private let requests = Mutex<[URLRequest]>([])
    private let handler: Mutex<Handler>

    init(_ handler: @escaping Handler = { _ in nil }) {
        baseURL = URL(string: "http://stub-\(UUID().uuidString.lowercased()).test")!
        self.handler = Mutex(handler)
        StubURLProtocol.register(self)
    }

    var received: [URLRequest] { requests.withLock { $0 } }

    func reply(with handler: @escaping Handler) {
        self.handler.withLock { $0 = handler }
    }

    /// A URL session that sends every request to stub servers.
    static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }()

    func client(token: String? = nil) -> APIClient {
        APIClient(baseURL: baseURL, token: token, urlSession: Self.urlSession)
    }

    /// `nil` from the handler means the server didn't answer.
    fileprivate func respond(to request: URLRequest) -> Reply? {
        requests.withLock { $0.append(request) }
        return handler.withLock { $0 }(request)
    }
}

final class StubURLProtocol: URLProtocol {
    private static let servers = Mutex<[String: StubServer]>([:])

    static func register(_ server: StubServer) {
        guard let host = server.baseURL.host() else { return }
        servers.withLock { $0[host] = server }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLProtocol moves the body to a stream; put it back for the handler.
        var request = request
        if request.httpBody == nil, let stream = request.httpBodyStream {
            request.httpBody = Data(reading: stream)
        }
        let server = request.url?.host().flatMap { host in Self.servers.withLock { $0[host] } }
        guard let url = request.url, let reply = server?.respond(to: request),
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private extension Data {
    init(reading stream: InputStream) {
        self.init()
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            append(buffer, count: count)
        }
    }
}

/// JSON the real server would send.
enum ServerJSON {
    /// Any FantasyCore response type, encoded the way the server does.
    static func encode(_ value: some Encodable) -> String {
        (try? JSONCoding.encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    static let userID = UUID()

    static func auth(token: String = "token-123", username: String = "eddie") -> String {
        #"{"token":"\#(token)","expiresAt":"2027-03-20T12:00:00Z","user":{"id":"\#(userID.uuidString)","username":"\#(username)"}}"#
    }

    static func user(username: String = "eddie") -> String {
        #"{"id":"\#(userID.uuidString)","username":"\#(username)"}"#
    }

    static func error(_ reason: String, code: String? = nil, details: [String] = []) -> String {
        let codeJSON = code.map { #""\#($0)""# } ?? "null"
        let detailsJSON = details.map { #""\#($0)""# }.joined(separator: ",")
        return #"{"error":true,"reason":"\#(reason)","code":\#(codeJSON),"details":[\#(detailsJSON)]}"#
    }
}
