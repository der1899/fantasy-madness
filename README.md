# Fantasy Madness

A fantasy college basketball league built around March Madness: draft NCAA
tournament players, set lineups each round, and score with a seed multiplier
that rewards picking Cinderellas. Online multiplayer, with CPU teams and a
simulated tournament for testing.

- Rules: [`docs/RULES.md`](docs/RULES.md)
- Design: [`docs/System_Architecture.md`](docs/System_Architecture.md)
- Later: [`docs/Future_Ideas.md`](docs/Future_Ideas.md)

## Layout

| Folder | What |
| --- | --- |
| `Packages/FantasyCore/` | Shared Swift package: rules, scoring, draft and waiver logic, API types, the mock tournament |
| `Server/` | Vapor server: REST API, live updates over websockets, SQLite |
| `App/FantasyMadness/` | The iOS app (SwiftUI, iOS 26) |

## Running it

Needs Xcode 26 or later. Commands use the full Xcode toolchain:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

**Server** (from `Server/`), with the simulated tournament enabled:

```sh
SIMULATION_MODE=true swift run App serve
```

It listens on `http://localhost:8080` and keeps its data in
`Server/fantasy-madness.sqlite`.

**App:** open `App/FantasyMadness/FantasyMadness.xcodeproj` and run the
FantasyMadness scheme on an iPhone simulator. Sign up, create a league, fill it
with CPU teams, then load a tournament from More › Simulation and draft.

## Tests

```sh
# FantasyCore (from Packages/FantasyCore) and the server (from Server)
swift test

# App unit tests (from App/FantasyMadness)
xcodebuild test -project FantasyMadness.xcodeproj -scheme FantasyMadness \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath ../.derived -only-testing:FantasyMadnessUnitTests

# App UI tests: start their own server first (port 8081, separate database)
Server/scripts/ui-test-server.sh --fresh
xcodebuild test ... -only-testing:FantasyMadnessUITests
```
