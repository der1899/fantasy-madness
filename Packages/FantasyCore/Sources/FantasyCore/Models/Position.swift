/// A basketball position. Used both for a player's listed position and for a
/// starting lineup slot.
public enum Position: String, Codable, Sendable, CaseIterable {
    case pointGuard = "PG"
    case shootingGuard = "SG"
    case smallForward = "SF"
    case powerForward = "PF"
    case center = "C"
    /// Generic guard, used by simple lineups and data sources without PG/SG.
    case `guard` = "G"
    /// Generic forward, used by simple lineups and data sources without SF/PF.
    case forward = "F"

    private enum Family {
        case guards, forwards, center
    }

    private var family: Family {
        switch self {
        case .pointGuard, .shootingGuard, .guard: .guards
        case .smallForward, .powerForward, .forward: .forwards
        case .center: .center
        }
    }

    private var isGeneric: Bool {
        self == .guard || self == .forward
    }

    /// Whether a player listed at this position can fill a lineup `slot`.
    ///
    /// A G can fill PG or SG, and an F can fill SF or PF (RULES.md §2). The
    /// reverse also holds, so a PG can fill a simple-mode G slot. A PG cannot
    /// fill an SG slot.
    public func canFill(_ slot: Position) -> Bool {
        if self == slot { return true }
        return family == slot.family && (isGeneric || slot.isGeneric)
    }
}

/// Which set of starting positions a league uses (RULES.md §2).
public enum LineupMode: String, Codable, Sendable, CaseIterable {
    /// PG, SG, SF, PF, C.
    case strict
    /// G, G, F, F, C — for data sources that only list G/F/C.
    case simple

    /// The starting lineup slots, in display order.
    public var starterPositions: [Position] {
        switch self {
        case .strict: [.pointGuard, .shootingGuard, .smallForward, .powerForward, .center]
        case .simple: [.guard, .guard, .forward, .forward, .center]
        }
    }
}
