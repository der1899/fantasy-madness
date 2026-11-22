import FantasyCore
import Foundation
import Testing
import VaporTesting
@testable import App

@Suite("Simultaneous requests")
struct ConcurrencyTests {
    /// Two transactions that read and then write used to deadlock in SQLite
    /// ("database is locked"), failing one with a 500. Transactions now run
    /// one at a time (docs/System_Architecture.md §5).
    @Test("Many leagues created at once all succeed")
    func simultaneousLeagueCreates() async throws {
        try await withFileDatabaseApp { app in
            let users = try await withThrowingTaskGroup(of: AuthResponse.self) { group in
                for index in 0..<8 {
                    group.addTask { try await app.signup("user\(index)") }
                }
                return try await group.reduce(into: []) { $0.append($1) }
            }

            let statuses = try await withThrowingTaskGroup(of: HTTPStatus.self) { group in
                for (index, user) in users.enumerated() {
                    for round in 0..<3 {
                        group.addTask {
                            var status = HTTPStatus.internalServerError
                            try await app.testing().test(.POST, "leagues", beforeRequest: { req in
                                req.authorize(user)
                                try req.content.encode(CreateLeagueRequest(name: "League \(index)-\(round)", teamName: "Team"))
                            }) { res in
                                status = res.status
                            }
                            return status
                        }
                    }
                }
                return try await group.reduce(into: []) { $0.append($1) }
            }

            #expect(statuses.count == 24)
            #expect(statuses.allSatisfy { $0 == .created }, "Statuses: \(statuses)")
        }
    }

    /// A transaction can still deadlock against a write outside any
    /// transaction (here, signups), which the gate doesn't order; it's
    /// retried. Signups themselves aren't retried (decided 2026-11-21), so
    /// this checks only the transactions.
    @Test("League creates all succeed while signups happen at the same moment")
    func signupsDuringTransactions() async throws {
        try await withFileDatabaseApp { app in
            let commissioners = try await withThrowingTaskGroup(of: AuthResponse.self) { group in
                for index in 0..<6 {
                    group.addTask { try await app.signup("commish\(index)") }
                }
                return try await group.reduce(into: []) { $0.append($1) }
            }

            let creates = try await withThrowingTaskGroup(of: HTTPStatus?.self) { group in
                for (index, commissioner) in commissioners.enumerated() {
                    for round in 0..<4 {
                        group.addTask {
                            var status = HTTPStatus.internalServerError
                            try await app.testing().test(.POST, "leagues", beforeRequest: { req in
                                req.authorize(commissioner)
                                try req.content.encode(CreateLeagueRequest(name: "League \(index)-\(round)", teamName: "Team"))
                            }) { status = $0.status }
                            return status
                        }
                    }
                }
                for index in 0..<24 {
                    group.addTask {
                        try await app.testing().test(.POST, "auth/signup", beforeRequest: { req in
                            try req.content.encode(SignupRequest(username: "player\(index)", password: "password123"))
                        })
                        return nil
                    }
                }
                var statuses: [HTTPStatus] = []
                for try await status in group {
                    if let status { statuses.append(status) }
                }
                return statuses
            }

            let failed: [HTTPStatus] = creates.filter { (status: HTTPStatus) in status != HTTPStatus.created }
            #expect(creates.count == 24)
            #expect(failed.isEmpty, "Failed: \(failed)")
        }
    }

    @Test("The gate lets transactions in one at a time, in the order they arrived")
    func gateOrder() async throws {
        let gate = TransactionGate()
        let order = OrderLog()
        #expect(await gate.enter(maximumWait: .seconds(5)))

        let waiters = Task {
            await withTaskGroup(of: Void.self) { group in
                for index in 1...3 {
                    group.addTask {
                        if await gate.enter(maximumWait: .seconds(5)) {
                            await order.append(index)
                            await gate.leave()
                        }
                    }
                    // Let each one queue before the next starts.
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        await gate.leave()
        await waiters.value

        #expect(await order.values == [1, 2, 3])
    }

    @Test("A turn that never comes gives up after the wait, without blocking later turns")
    func gateGivesUp() async throws {
        let gate = TransactionGate()
        #expect(await gate.enter(maximumWait: .seconds(5)))

        // Held and never released in time: this caller gives up.
        #expect(await gate.enter(maximumWait: .milliseconds(50)) == false)

        await gate.leave()
        #expect(await gate.enter(maximumWait: .milliseconds(50)))
        await gate.leave()
    }

    @Test("The same database inside a transaction joins it without waiting")
    func sameDatabaseNested() async throws {
        try await withTestApp { app in
            _ = try await app.signup("commish")
            let count = try await app.db.serializedTransaction(gate: app.transactionGate) { db in
                try await db.serializedTransaction(gate: app.transactionGate, maximumWait: .zero) { inner in
                    try await User.query(on: inner).count()
                }
            }
            #expect(count == 1)
        }
    }

    @Test("Server code uses serializedTransaction, never Fluent's transaction directly")
    func noPlainTransactions() throws {
        let sources = URL(filePath: #filePath)
            .deletingLastPathComponent() // AppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Server
            .appending(path: "Sources/App", directoryHint: .isDirectory)
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            guard file.lastPathComponent != "SerializedTransaction.swift" else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.contains(".transaction {") || line.contains(".transaction(") {
                offenders.append("\(file.lastPathComponent):\(number + 1)")
            }
        }
        #expect(offenders.isEmpty, "Use serializedTransaction: \(offenders)")
    }
}

private actor OrderLog {
    private(set) var values: [Int] = []
    func append(_ value: Int) { values.append(value) }
}

/// Runs `test` against an app backed by a temporary SQLite file, like the
/// real server, instead of the in-memory database the other tests use.
private func withFileDatabaseApp(_ test: (Application) async throws -> Void) async throws {
    // The repo's git-ignored tmp/ folder (CLAUDE.md), not the system's.
    let directory = URL(filePath: #filePath)
        .deletingLastPathComponent() // AppTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // Server
        .deletingLastPathComponent() // repo root
        .appending(path: "tmp", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let path = directory.appending(path: "concurrency-\(UUID().uuidString).sqlite").path()
    defer {
        for suffix in ["", "-shm", "-wal", "-journal"] {
            try? FileManager.default.removeItem(atPath: path + suffix)
        }
    }
    try await withApp(configure: { try await configure($0, databasePath: path) }, test)
}
