import Fluent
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
            let result = try await transaction(closure)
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
}

/// Lets one transaction in at a time, in the order they arrived. One per
/// app, because each app has its own database (tests run many apps at once).
actor TransactionGate {
    static let maximumWait: Duration = .seconds(30)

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
