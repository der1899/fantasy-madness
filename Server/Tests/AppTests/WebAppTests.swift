import FantasyCore
import Foundation
import Testing
import VaporTesting
@testable import App

/// Serving the built web app from the API's address (docs/System_Architecture.md §4.6).
@Suite("Web app hosting")
struct WebAppTests {
    private static let page: HTTPHeaders = ["Accept": "text/html,application/xhtml+xml,*/*;q=0.8"]
    private static let json: HTTPHeaders = ["Accept": "application/json"]

    @Test("Page loads get index.html, including routes that share a prefix with the API")
    func pageLoads() async throws {
        try await withWebApp { app, _ in
            for path in ["/", "/login", "/leagues/new", "/leagues/\(UUID())", "/leagues/\(UUID())/team", "/nowhere"] {
                try await app.testing().test(.GET, path, headers: Self.page) { res in
                    #expect(res.status == .ok, "\(path)")
                    #expect(res.body.string.contains("web app"), "\(path)")
                    #expect(res.headers.contentType?.subType == "html", "\(path)")
                    #expect(res.headers.first(name: .cacheControl) == "no-cache")
                    #expect(res.headers.first(name: "Content-Security-Policy") == "frame-ancestors 'none'")
                }
            }
        }
    }

    @Test("Built files are served as they are, and assets are cached for good")
    func files() async throws {
        try await withWebApp { app, _ in
            try await app.testing().test(.GET, "/assets/index-abc123.js") { res in
                #expect(res.status == .ok)
                #expect(res.body.string == "console.log('app')")
                #expect(res.headers.first(name: .cacheControl) == "public, max-age=31536000, immutable")
            }
            // A page load of a real file still gets the file.
            try await app.testing().test(.GET, "/favicon.svg", headers: Self.page) { res in
                #expect(res.status == .ok)
                #expect(res.body.string == "<svg/>")
            }
        }
    }

    @Test("API requests, and API 404s, stay JSON")
    func apiStaysJSON() async throws {
        try await withWebApp { app, _ in
            let user = try await app.signup("viewer")
            try await app.testing().test(.GET, "/leagues", beforeRequest: { req in
                req.headers = Self.json
                req.authorize(user)
            }) { res in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .json)
            }
            // Signed out: the API's own answer, not the page.
            try await app.testing().test(.GET, "/leagues", headers: Self.json) { res in
                #expect(res.status == .unauthorized)
                #expect(res.body.string.contains("\"error\":true"))
            }
            try await app.testing().test(.GET, "/nowhere", headers: Self.json) { res in
                #expect(res.status == .notFound)
                #expect(res.body.string.contains("\"error\":true"))
            }
            // Only GET page loads fall back; other methods reach the API.
            try await app.testing().test(.POST, "/leagues", headers: Self.page) { res in
                #expect(res.status == .unauthorized)
                #expect(res.headers.contentType == .json)
            }
        }
    }

    @Test("Files outside the web app can't be reached")
    func traversal() async throws {
        try await withWebApp { app, directory in
            try "secret".write(to: directory.deletingLastPathComponent().appending(path: "secret.txt"), atomically: true, encoding: .utf8)
            for path in ["/../secret.txt", "/assets/../../secret.txt", "/%2e%2e/secret.txt"] {
                try await app.testing().test(.GET, path) { res in
                    #expect(!res.body.string.contains("secret"), "\(path)")
                }
            }
        }
    }

    @Test("Without a built web app, only the API is served")
    func apiOnly() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "/", headers: Self.page) { res in
                #expect(res.status == .notFound)
                #expect(res.headers.contentType == .json)
            }
        }
    }
}

/// An app serving a tiny web app from a folder in the repo's tmp/ (CLAUDE.md).
private func withWebApp(_ test: (Application, URL) async throws -> Void) async throws {
    let base = URL(filePath: #filePath)
        .deletingLastPathComponent() // AppTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // Server
        .deletingLastPathComponent() // repo root
        .appending(path: "tmp/web-app-\(UUID().uuidString)", directoryHint: .isDirectory)
    let root = base.appending(path: "dist", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root.appending(path: "assets"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    try "<!doctype html><title>web app</title>".write(to: root.appending(path: "index.html"), atomically: true, encoding: .utf8)
    try "console.log('app')".write(to: root.appending(path: "assets/index-abc123.js"), atomically: true, encoding: .utf8)
    try "<svg/>".write(to: root.appending(path: "favicon.svg"), atomically: true, encoding: .utf8)
    try await withApp(configure: { try await configure($0, webRoot: root.path()) }) { app in
        try await test(app, root)
    }
}
