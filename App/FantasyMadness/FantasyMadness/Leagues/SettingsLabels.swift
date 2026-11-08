import FantasyCore
import Foundation

// Words for showing FantasyCore values in the app.

extension LeagueStatus {
    var label: String {
        switch self {
        case .setup: "Setting Up"
        case .drafting: "Drafting"
        case .active: "In Progress"
        case .complete: "Complete"
        }
    }
}

extension LineupMode {
    var label: String {
        switch self {
        case .strict: "Strict (PG, SG, SF, PF, C)"
        case .simple: "Simple (G, G, F, F, C)"
        }
    }
}

extension PickTimer {
    var label: String {
        self == .off ? "Off" : "\(rawValue) seconds"
    }
}

extension DropWaitPeriod {
    var label: String {
        switch self {
        case .instant: "None"
        case .hours1: "1 hour"
        case .hours2: "2 hours"
        case .hours6: "6 hours"
        case .hours12: "12 hours"
        case .hours24: "24 hours"
        case .untilNextBatch: "Until the next claims batch"
        }
    }
}

extension TournamentRound {
    var label: String {
        switch self {
        case .firstFour: "First Four"
        case .roundOf64: "Round of 64"
        case .roundOf32: "Round of 32"
        case .sweet16: "Sweet 16"
        case .elite8: "Elite 8"
        case .finalFour: "Final Four"
        case .championship: "Championship"
        }
    }
}

extension SeedMultiplier {
    /// "×0.25 per seed line" or "Off".
    var label: String {
        isEnabled ? "×\(value.formatted()) per seed line" : "Off"
    }
}

extension LeagueSettings {
    /// "10 teams · 10 players".
    var summary: String {
        "\(teamCount) teams · \(rosterSize) players"
    }

    /// "Off", "Right away", or "1 hr 30 min".
    var unlockDelayLabel: String {
        guard unlockDelayMinutes > 0 else { return "Right away" }
        return Duration.seconds(unlockDelayMinutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
