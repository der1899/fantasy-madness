import Fluent
import FluentSQLiteDriver
import Foundation
import Vapor

extension Database {
    /// Runs `closure` in a transaction, one transaction at a time for this
    /// app's database (`gate` is `app.transactionGate`; services get it when
    /// they're created). Use this instead of Fluent's `transaction`
    /// (docs/System_Architecture.md §5; `ConcurrencyTests` checks).
    ///
    /// SQLite allows one writer at a time, and Fluent starts transactions with
    /// a plain `BEGIN`, which takes no lock until the first write. Two
    /// transactions that read and then write would each hold a read lock
    /// while waiting for the other, so SQLite fails one at once with
    /// "database is locked". Running them one at a time avoids that. It
    /// assumes one server process, as the rest of the design does; with
    /// PostgreSQL the gate can go.
    ///
    /// The gate doesn't order writes made outside any transaction (a
    /// signup, for one), and one of those can still deadlock a transaction.
    /// So a transaction that fails with "database is locked" is rolled back
    /// and run again, up to `maximumAttempts` times, keeping its turn.
    /// Rerunning is safe: closures only touch the database and local values,
    /// and live updates go out after the commit. A write outside a
    /// transaction isn't retried and can still fail now and then (decided
    /// 2026-11-21; docs/System_Architecture.md §5).
    ///
    /// `maximumWait` bounds the wait for a turn, as a safety net: a turn
    /// that never comes (a bug) shouldn't freeze requests forever. Then this
    /// transaction runs anyway, as before the gate existed, and the server
    /// logs a warning. Ordinary queues are far shorter, even under load.
    func serializedTransaction<T: Sendable>(
        gate: TransactionGate,
        maximumWait: Duration = TransactionGate.maximumWait,
        _ closure: @escaping @Sendable (any Database) async throws -> T
    ) async throws -> T {
        // Already inside one on this database: Fluent runs the closure in the
        // outer transaction, and waiting for the gate again would never end.
        if inTransaction {
            return try await transaction(closure)
        }
        let holdsGate = await gate.enter(maximumWait: maximumWait)
        if !holdsGate {
            logger.warning(
                "A transaction waited \(maximumWait) for its turn and is running without it. Is a transaction stuck, or starting another on a different database handle?"
            )
        }
        do {
            let result = try await transactionRetryingWhenLocked(closure)
            if holdsGate {
                await gate.leave()
            }
            return result
        } catch {
            if holdsGate {
                await gate.leave()
            }
            throw error
        }
    }

    private func transactionRetryingWhenLocked<T: Sendable>(
        _ closure: @escaping @Sendable (any Database) async throws -> T
    ) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await transaction(closure)
            } catch let error as SQLiteError where error.isLocked && attempt < TransactionGate.maximumAttempts {
                // A short, growing, slightly random pause lets the other
                // write finish before trying again.
                let pause = Duration.milliseconds(20 * attempt + Int.random(in: 0...20))
                logger.notice("Database locked; retrying the transaction in \(pause) (attempt \(attempt + 1)).")
                try await Task.sleep(for: pause)
                attempt += 1
            }
        }
    }
}

extension SQLiteError {
    /// SQLite's "database is locked" (`SQLITE_BUSY` and its variants).
    var isLocked: Bool {
        switch reason {
        case .busy, .busyInRecovery, .busyInSnapshot, .busyTimeout: true
        default: false
        }
    }
}

/// Lets one transaction in at a time, in the order they arrived. One per
/// app, because each app has its own database (tests run many apps at once).
actor TransactionGate {
    static let maximumWait: Duration = .seconds(30)
    /// Tries per transaction when SQLite reports "database is locked".
    static let maximumAttempts = 5

    private var isBusy = false
    private var waiting: [(id: UUID, turn: CheckedContinuation<Bool, Never>)] = []

    /// True once the caller holds the gate and must `leave()`; false if it
    /// waited `maximumWait` without getting a turn.
    func enter(maximumWait: Duration) async -> Bool {
        guard isBusy else {
            isBusy = true
            return true
        }
        let id = UUID()
        Task {
            try? await Task.sleep(for: maximumWait)
            self.giveUp(id)
        }
        return await withCheckedContinuation { waiting.append((id, $0)) }
    }

    func leave() {
        if waiting.isEmpty {
            isBusy = false
        } else {
            // The next transaction takes over without the gate opening.
            waiting.removeFirst().turn.resume(returning: true)
        }
    }

    private func giveUp(_ id: UUID) {
        if let index = waiting.firstIndex(where: { $0.id == id }) {
            waiting.remove(at: index).turn.resume(returning: false)
        }
    }
}

extension Application {
    private struct TransactionGateKey: StorageKey {
        typealias Value = TransactionGate
    }

    /// This app's gate for `serializedTransaction`.
    var transactionGate: TransactionGate {
        if let existing = storage[TransactionGateKey.self] { return existing }
        let gate = TransactionGate()
        storage[TransactionGateKey.self] = gate
        return gate
    }
}
