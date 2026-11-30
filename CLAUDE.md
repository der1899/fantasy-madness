# Fantasy Madness — Claude Instructions

An online multiplayer iOS app for running a fantasy college basketball league
with special rules around the NCAA March Madness tournament. Initial testing is
done by a single developer using CPU teams and a simulated tournament.

## File access boundary
- Only view and edit files inside `/Users/eddieroll/Desktop/Personal-Coding/fantasy-madness`.
  Do not read, search, or modify anything outside this directory.

## Source of truth
- **Game rules live in `docs/RULES.md`.** Read it before touching scoring,
  drafting, roster, or tournament logic. If a rule is ambiguous or missing,
  ask — do not invent rules. When a rule changes, update `docs/RULES.md` in the
  same change as the code.
- **System design lives in `docs/System_Architecture.md`.** Follow it for
  structure, API shape, and data storage; update it when the design changes.

## Repository layout
- `Packages/FantasyCore/` — shared Swift package: models, API request/response
  types, scoring rules, draft/waiver/lock logic. Every rule in `docs/RULES.md`
  maps to a tested function here.
  - Foundation only — must build on Linux. No SwiftUI, SwiftData, UIKit, or Combine.
- `Server/` — Vapor server. Authoritative for scores, locks, waivers, and the draft.
- `App/FantasyMadness/` — iOS app (SwiftUI). Displays server state and uses
  FantasyCore for instant previews only; never the source of truth.
  - `FantasyMadness.xcodeproj` (targets: `FantasyMadness`, `FantasyMadnessUnitTests`,
    `FantasyMadnessUITests`). Source folders are synchronized: new files in a
    target's folder join that target automatically.
  - The app target defaults to `@MainActor` isolation; mark networking and
    other background types `nonisolated`.
  - `Config/Debug-Info.plist` allows plain http to the local server in Debug only.
- `Web/` — web client (React + TypeScript; `docs/Web_Client_Plan.md`). The
  server serves its build (`npm run build` → `Web/dist`) from the API's address.
  Checks: `npm run lint`, `npx tsc -b`, `npx vitest run`; browser tests need the
  UI test server, started after a build (it serves `Web/dist`), then
  `npm run e2e -- --project=full-season-webkit` runs them all.
- `docs/` — rules, architecture, decision history (`QandA.md`).

## Tech stack
- Swift 6 everywhere, strict concurrency
- App: SwiftUI, iOS 26+, `@Observable` models, `@State private var` for local view state,
  SwiftData as a read cache only, Keychain for auth tokens
- Server: Vapor, Fluent + SQLite for now (PostgreSQL later)
- Swift Testing (`import Testing`) for unit tests, XCUIAutomation for UI tests
- Use async/await, actors, and `AsyncStream`; do not use Combine
- No third-party dependencies without asking first. Approved: Vapor, Fluent,
  FluentSQLiteDriver, FluentPostgresDriver (later), Vapor JWT, (later) Vapor Queues

## Conventions
- PascalCase types, camelCase members, 4-space indentation
- No force unwraps (`!`) outside of tests and previews
- Every view gets a `#Preview` using sample data
- Comment non-obvious rule logic with a reference to the section in `docs/RULES.md`
- Every message a user can see (server `reason`/`details`, app text) is plain
  language for non-developers: what happened and what to do. Server checks
  throw `APIError`, never `Abort`; technical detail goes only to the log
  (docs/System_Architecture.md §4.3.1)
- Server database transactions use `db.serializedTransaction(gate:)`, never
  Fluent's `transaction`; services get the app's gate when they're created
  (docs/System_Architecture.md §5, design choice 4)

## Workflow
- **Never commit or push code without the user reviewing it first.** Finish the
  work, summarize the changes, and ask for review. Commit and push only after approval.
- Keep changes scoped to what was asked; no drive-by refactors
- For features touching more than ~2 files, propose a short plan first
- Build order: FantasyCore → mock tournament simulation → Vapor REST →
  websockets → iOS screens
- After edits: check diagnostics (`XcodeRefreshCodeIssuesInFile`), then
  `BuildProject`. Run tests whenever FantasyCore changes.
- Run FantasyCore tests from `Packages/FantasyCore` with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (the default command line tools don't include Swift Testing).
- Run server tests the same way from `Server/`. Run the server locally with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run App serve`.
- The Xcode tools in this assistant see only the folder workspace, not the app
  project, so build and test the app from `App/FantasyMadness` with
  `xcodebuild test -project FantasyMadness.xcodeproj -scheme FantasyMadness
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath ../.derived`
  (`App/.derived/` is git-ignored; never build into folders outside the repo).
- Temporary files (screenshots, `.xcresult` bundles, logs, scratch output) go
  in `tmp/` at the repo root, which is git-ignored; never in `/tmp` or other
  folders outside the repo.
- UI tests need their own server: start `Server/scripts/ui-test-server.sh`
  (port 8081, `Server/ui-tests.sqlite`; `--fresh` resets it), then run
  `xcodebuild test ... -only-testing:FantasyMadnessUITests`. Without it the UI
  tests skip. Lists create rows only on screen: scroll to anything that may be
  below the fold. Trust real screenshots over XCTest's failure UI hierarchy
  snapshot, which can be stale.
- **Never touch the user's own server or database during checks.** The user may
  be running `App serve` on port 8080 with `fantasy-madness.sqlite`. Throwaway
  check servers use their own `DATABASE_PATH` and port 8081, and before sending
  any request, confirm with `lsof -nP -iTCP:<port> -sTCP:LISTEN` that the
  listener is the process you just started. If the port is taken, stop and ask.
- Live updates: when new server code changes something the app shows, publish
  a `LiveEvent` through `app.events` after the database transaction commits
  (docs/System_Architecture.md §4.4). `// WEBSOCKETS: (kept on purpose)`
  marks the polling safety nets to re-evaluate later.
- New scoring/tournament logic requires unit tests, including edge cases
  (upsets, play-in games, ties, eliminated players)
