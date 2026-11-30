import Foundation
import Vapor

/// Serves the built web app (`Web/dist`) from the same address as the API,
/// so the browser needs no cross-origin setup (docs/System_Architecture.md
/// §4.6, docs/Web_Client_Plan.md §3.2).
///
/// - Built files (`/assets/…`, `/favicon.svg`) are served as they are.
/// - A `GET` that asks for a page (`Accept: text/html`) and isn't a file gets
///   `index.html`, so refreshing any web route works, including routes that
///   share a prefix with the API (`/leagues/:id/team` vs `GET /leagues/:id`).
///   The API never answers with HTML, and apps ask for JSON.
/// - Everything else goes on to the API, so API answers and API 404s stay JSON.
enum WebApp {
    /// The folder to serve, or `nil` to serve the API only.
    ///
    /// `WEB_ROOT` picks it; otherwise `../Web/dist` from the working
    /// directory (`Server/`), when it has been built. Tests serve a web app
    /// only when they pass a folder.
    static func root(for app: Application, configured: String?) -> String? {
        let candidate: String
        if let configured {
            candidate = configured
        } else if app.environment == .testing {
            return nil
        } else if let fromEnvironment = Environment.get("WEB_ROOT"), !fromEnvironment.isEmpty {
            candidate = fromEnvironment
        } else {
            candidate = URL(filePath: app.directory.workingDirectory)
                .appending(path: "../Web/dist", directoryHint: .isDirectory)
                .standardizedFileURL.path()
        }
        let index = URL(filePath: candidate, directoryHint: .isDirectory).appending(path: "index.html")
        guard FileManager.default.fileExists(atPath: index.path()) else {
            if configured != nil || Environment.get("WEB_ROOT") != nil {
                app.logger.warning("No web app at \(candidate) (index.html is missing); serving the API only. Run `npm run build` in Web/.")
            }
            return nil
        }
        return candidate
    }

    /// Adds the web app's middleware, after the error middleware so failures
    /// still get the usual JSON body.
    static func use(root: String, on app: Application) {
        app.middleware.use(WebHeadersMiddleware())
        app.middleware.use(FileMiddleware(publicDirectory: root, defaultFile: nil, directoryAction: .none))
        app.middleware.use(PageFallbackMiddleware(indexPath: URL(filePath: root, directoryHint: .isDirectory)
            .appending(path: "index.html").path()))
        app.logger.info("Serving the web app from \(root).")
    }
}

/// Sends `index.html` for page loads that aren't files.
struct PageFallbackMiddleware: AsyncMiddleware {
    let indexPath: String

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard Self.isPageLoad(request) else {
            return try await next.respond(to: request)
        }
        return try await request.fileio.asyncStreamFile(at: indexPath, mediaType: .html)
    }

    /// A browser loading a page: a `GET` that accepts HTML, and not the
    /// live-update connection.
    static func isPageLoad(_ request: Request) -> Bool {
        request.method == .GET
            && request.headers[.accept].contains { $0.contains("text/html") }
            && request.headers[.upgrade].isEmpty
    }
}

/// Caching and safety headers for the web app's own responses. API
/// responses (JSON) are left alone.
struct WebHeadersMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let response = try await next.respond(to: request)
        if response.headers.contentType == .html {
            // Always check for a new build; the page names the current files.
            response.headers.replaceOrAdd(name: .cacheControl, value: "no-cache")
            // Can't be set from the page's own meta tag (Web/vite.config.ts):
            // no other site may show the app in a frame.
            response.headers.replaceOrAdd(name: "Content-Security-Policy", value: "frame-ancestors 'none'")
            response.headers.replaceOrAdd(name: "X-Content-Type-Options", value: "nosniff")
            response.headers.replaceOrAdd(name: "Referrer-Policy", value: "same-origin")
        } else if request.url.path.hasPrefix("/assets/"), response.status == .ok || response.status == .notModified {
            // Built file names change with their contents, so they never go stale.
            response.headers.replaceOrAdd(name: .cacheControl, value: "public, max-age=31536000, immutable")
            response.headers.replaceOrAdd(name: "X-Content-Type-Options", value: "nosniff")
        }
        return response
    }
}
