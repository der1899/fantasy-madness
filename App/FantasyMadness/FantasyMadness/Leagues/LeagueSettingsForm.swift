import FantasyCore
import SwiftUI

/// Form sections for editing league settings (RULES.md §1, §2, §4–§7, §9).
/// Problems are checked live with FantasyCore, using the same messages as
/// the server.
struct LeagueSettingsForm: View {
    @Binding var settings: LeagueSettings
    /// Teams already in the league; the team count can't go below this.
    var minimumTeams = 1

    /// RULES.md sets no maximum for leagues of 16 teams or fewer; this only
    /// keeps the stepper a sensible length.
    static let rosterStepperMaximum = 20

    var body: some View {
        Section("Teams and Rosters") {
            Stepper(value: $settings.teamCount, in: max(LeagueSettings.teamCountRange.lowerBound, minimumTeams)...LeagueSettings.teamCountRange.upperBound) {
                LabeledContent("Teams", value: "\(settings.teamCount)")
            }
            Stepper(value: $settings.rosterSize, in: settings.starterCount...rosterMaximum) {
                LabeledContent("Roster size", value: "\(settings.rosterSize)")
            }
            Picker("Lineup", selection: $settings.lineupMode) {
                ForEach(LineupMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        }
        .onChange(of: settings.teamCount) {
            // RULES.md §2: big leagues have a smaller roster cap.
            settings.rosterSize = min(settings.rosterSize, rosterMaximum)
        }

        Section {
            statField("Point", value: $settings.statValues.point)
            statField("Rebound", value: $settings.statValues.rebound)
            statField("Assist", value: $settings.statValues.assist)
            statField("Steal", value: $settings.statValues.steal)
            statField("Block", value: $settings.statValues.block)
            statField("Turnover", value: $settings.statValues.turnover)
        } header: {
            Text("Points per Stat")
        } footer: {
            Text("Negative values take points away, like the default −1 per turnover.")
        }

        Section {
            Toggle("Seed multiplier", isOn: $settings.seedMultiplier.isEnabled)
            if settings.seedMultiplier.isEnabled {
                Picker("Per seed line", selection: $settings.seedMultiplier.value) {
                    ForEach(SeedMultiplier.allowedValues, id: \.self) { Text("×\($0.formatted())").tag($0) }
                }
            }
            Toggle("First Four games count", isOn: $settings.countsFirstFour)
        } header: {
            Text("Scoring")
        } footer: {
            seedMultiplierExplanation
        }

        Section("Draft") {
            Picker("Pick timer", selection: $settings.pickTimer) {
                ForEach(PickTimer.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        }

        Section {
            Stepper(value: $settings.unlockDelayMinutes, in: LeagueSettings.unlockDelayRange, step: 15) {
                LabeledContent("Unlock delay", value: settings.unlockDelayLabel)
            }
            Picker("Dropped players wait", selection: $settings.dropWaitPeriod) {
                ForEach(DropWaitPeriod.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } header: {
            Text("Rounds and Waivers")
        } footer: {
            Text("Players unlock this long after a round's last game ends. Dropped players can only be added by waiver claim until their wait is over.")
        }

        let problems = settings.validationErrors()
        if !problems.isEmpty {
            Section {
                ForEach(problems, id: \.self) { problem in
                    Label(problem.message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
    }

    /// Explains the seed multiplier with a worked example (RULES.md §5.2).
    @ViewBuilder
    private var seedMultiplierExplanation: some View {
        let multiplier = settings.seedMultiplier
        if multiplier.isEnabled {
            let exampleSeed = 12
            let examplePoints: Decimal = 10
            let factor = multiplier.factor(forSeed: exampleSeed)
            Text("""
                Lower seeds score more. A 1 seed's points count ×1, and each seed line lower adds \
                \(multiplier.value.formatted()), up to ×\(multiplier.factor(forSeed: 16).formatted()) for a 16 seed. \
                For example, \(examplePoints.formatted()) points from a \(exampleSeed) seed count as \
                \(examplePoints.formatted()) × \(factor.formatted()) = \((examplePoints * factor).formatted()).
                """)
        } else {
            Text("Every player's points count the same, whatever their seed.")
        }
    }

    private var rosterMaximum: Int {
        settings.teamCount > LeagueSettings.largeLeagueThreshold ? LeagueSettings.largeLeagueMaxRosterSize : Self.rosterStepperMaximum
    }

    private func statField(_ label: String, value: Binding<Decimal>) -> some View {
        LabeledContent(label) {
            TextField(label, value: value, format: .number)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// League settings as read-only rows.
struct LeagueSettingsSummary: View {
    let settings: LeagueSettings

    var body: some View {
        Section("Teams and Rosters") {
            LabeledContent("Teams", value: "\(settings.teamCount)")
            LabeledContent("Roster size", value: "\(settings.rosterSize) (\(settings.starterCount) starters, \(settings.benchSize) bench)")
            LabeledContent("Lineup", value: settings.lineupMode.label)
        }
        Section("Points per Stat") {
            let values = settings.statValues
            ForEach([("Point", values.point), ("Rebound", values.rebound), ("Assist", values.assist),
                     ("Steal", values.steal), ("Block", values.block), ("Turnover", values.turnover)], id: \.0) { name, value in
                LabeledContent(name, value: value.formatted())
            }
        }
        Section("Scoring") {
            LabeledContent("Seed multiplier", value: settings.seedMultiplier.label)
            LabeledContent("First Four games count", value: settings.countsFirstFour ? "Yes" : "No")
        }
        Section("Draft") {
            LabeledContent("Pick timer", value: settings.pickTimer.label)
        }
        Section("Rounds and Waivers") {
            LabeledContent("Unlock delay", value: settings.unlockDelayLabel)
            LabeledContent("Dropped players wait", value: settings.dropWaitPeriod.label)
        }
    }
}

#Preview("Editing") {
    @Previewable @State var settings = LeagueSettings.defaults(teamCount: 10)
    Form { LeagueSettingsForm(settings: $settings) }
}

#Preview("Summary") {
    Form { LeagueSettingsSummary(settings: .defaults(teamCount: 10)) }
}
