# Fantasy Madness — System Architecture

> Rules live in `docs/RULES.md`. Decision history lives in `docs/QandA.md`.
> Online multiplayer app. Initial testing: one developer, CPU teams, simulated tournament.

## 1. Overview

```
fantasy-madness/
├── App/                 # iOS Xcode project (SwiftUI)
├── Server/              # Vapor server (Swift package)
├── Web/                 # Web client (React + TypeScript), served by the server
├── Packages/
│   └── FantasyCore/     # Shared: models, API types, scoring rules, draft/waiver/lock logic
└── docs/
```

- **One language (Swift 6) across app and server.** Rules are written and tested
  once in `FantasyCore`.
- **The server is authoritative** for scores, player locks, waivers, and the draft.
- **The app displays server state.** It uses `FantasyCore` only for instant previews
  (e.g., "this player is locked").
- **The web client does the same in a browser**, with the same REST API and
  live updates (§3.1). Its plan and slice notes are in `docs/Web_Client_Plan.md`.

## 2. FantasyCore (shared package)
- Foundation only; must build on Linux (no SwiftUI, SwiftData, UIKit, Combine).
- Contents:
  - Models: League, LeagueSettings, FantasyTeam, RosterEntry, Player, NCAATeam, Game,
    PlayerGameStats, LineupSnapshot, DraftPick, WaiverClaim
  - API request/response types (Codable), shared by app and server
  - Rules: scoring, seed multiplier, projected points, roster/position validation,
    snake draft order, auto-pick, player locks, waiver processing, standings and
    tiebreakers
- Every rule in `RULES.md` maps to a tested function.

## 3. Front end / client (App)
- Swift 6, SwiftUI, iOS 26+ deployment target
- `@Observable` models; async/await for networking; `AsyncStream` for websocket messages
- Swift Testing (`import Testing`) for unit tests, XCUIAutomation for UI tests
- No third-party dependencies

### Structure (`App/FantasyMadness/`)
- **`APIClient`:** typed REST calls (`Endpoint<Response>`) using FantasyCore's
  request and response types. Turns failures into `APIClientError` with a
  message ready to show (the server's `reason` plus `details`).
- **`Session` (`@Observable`):** sign-in state, the login token (Keychain), and
  the server address (UserDefaults; default `http://localhost:8080`). At launch
  it checks a saved token with `GET /me`. A 401 anywhere while signed in signs
  out with a notice; any other launch failure keeps the token and offers Retry.
- **`LeagueStore` (`@Observable`):** the user's leagues and the selected one
  (remembered between launches). Create, join by invite code, settings,
  CPU teams, new invite code, and start draft all go to the server and replace
  the league with its answer. Made fresh at each sign-in.
- **Navigation:** after sign-in, a tab bar scoped to the selected league: My
  Team, Players, Draft (league setup before the draft, the draft room during
  it, standings after), Bracket, and More (league settings, simulation,
  account, server address; waivers later). Every tab's toolbar has the league
  switcher, which also opens Create League and Join with Code. With no
  leagues, a welcome screen offers the same two.
- **`LiveConnection` (`@Observable`):** the one websocket per signed-in user
  (§4.4). Screens call `updates(for: channel)` and iterate it while on screen.
  It opens on the first listener, subscribes to every channel being followed,
  reconnects with backoff (1 s up to 30 s), closes when nobody listens, and
  pauses in the background. `LiveSequenceTracker` turns sequence numbers into
  "apply this" or "resync": every (re)subscribe and every gap tells screens to
  reload over REST. The socket sits behind `LiveTransport` so tests can fake
  the server.
- **Draft room (Draft tab while drafting):** who's on the clock with a
  countdown to the deadline (counted on the device; no per-second updates),
  the best available players (search, position filter, season averages,
  projected points) with Draft buttons on the user's turn, the board (up next
  from FantasyCore's `Draft.snakeOrder`, then every pick), and the user's
  picks. The commissioner can force an auto-pick. A refused pick reloads and
  shows the server's reason. `draftComplete` reloads the league, so the tab
  becomes Standings.
- **My Team:** starters by slot and the bench, with locks, eliminated schools,
  and points by player (including players since dropped). The owner edits the
  lineup in place: each slot is a menu of unlocked players who can play it;
  moving someone into a filled slot swaps the two if the other can play the
  old spot, otherwise benches him (`LineupDraft`). FantasyCore's roster rules
  check the edit before Save. Drop by swiping (unlocked players only).
- **Players:** every player under the league's settings, best projected first,
  paged 50 at a time. Free agents / all / on rosters, position, search, and
  hide eliminated. Free agents show Add (straight into an open spot, or pick
  someone to drop when the roster is full; bench first in the picker) or Claim
  for players in a drop wait (RULES.md §7). Rows open player detail: owner,
  details, and the tournament game log with fantasy points.
- **Waivers (More):** the user's pending claims (drag to reorder, swipe to
  cancel), the waiver order, and the last batch's results.
- **Live updates:** My Team reloads on its own `rosterChanged`, unlocks, and
  standings; Players on any roster change, waiver batch, or unlock; Waivers
  on each batch.
- **Standings (Draft tab once drafted):** rank, starter points, bench points
  (the tiebreaker), players alive, and projected points left, with the user's
  team marked and a champion banner (or co-champions for a tie) at the end.
  Tapping a team shows its points by round and its roster. Reloads on
  `standingsChanged`, roster changes, and unlocks; when the league's status
  changes (complete), the league reloads too.
- **Bracket tab:** games by round, with seeds, scores, Live and Final, and
  winners in bold. Swipe sideways (or use the arrows) to change rounds; the
  Classic layout in More › Appearance keeps the round menu instead. Either way
  it follows the current round unless the user picks another. Tapping a game
  opens its box scores under the league's scoring, with the user's players in
  bold and tagged Starter or Bench: from the tip-off lineups once the game has
  started, from the current roster before. Reloads on tournament channel
  updates.
- **Simulation (testing, More › Simulation):** tournament status (time,
  next event, events played), Next Tip-off or Final, End of This Round (also
  waits out unlock delays), forward by hours, Through the Championship
  (confirmed), clock speed, loading a tournament (a forced restart asks first),
  and correcting a box score (pick a player, then a game, then edit). Leagues
  reload after each step.
- **UI testing:** XCUIAutomation flows (`FantasyMadnessUITests`) run against a
  real server: `Server/scripts/ui-test-server.sh` starts one on port 8081 with
  its own database (`Server/ui-tests.sqlite`), apart from the everyday server
  on 8080. Without it running, the UI tests skip. Each test signs up its own
  user. Two flows: accounts (sign-up checks, wrong password, sign out) and a
  full season (create, load a tournament, fill with CPU teams, draft, add with
  a drop, play the First Four, bracket, play to a champion).
  Debug builds launched with `-uiTestingInMemoryLogin` keep the sign-in in
  memory (never the Keychain), keep the league selection in their own
  UserDefaults suite, and show a plain password field: iOS's "Use Strong
  Password?" and "Save Password?" sheets otherwise take over the keyboard and
  the next tap. `-serverURL <address>` sets the server for that launch only.
  So tests never disturb the saved login, server address, or league.
- **Accessibility:** buttons in lists name their player ("Add Landon Hill"),
  rows that belong together read as one line (teams, standings, bracket games,
  the on-the-clock card), decorative icons are hidden, and badge and rank
  widths scale with Dynamic Type.
- **League settings:** one form for creating and editing, checked live with
  FantasyCore's `validationErrors()` (the server's messages). The commissioner
  edits until the draft starts; everyone else sees them read-only. The roster
  stepper stops at 20 for leagues of 16 teams or fewer: RULES.md §2 sets no
  maximum there, so this is only a UI limit.
- **Simulation shortcut:** starting a draft with no tournament offers a
  shortcut to More › Simulation.
- **Local server:** Debug builds allow plain http to local addresses
  (`NSAllowsLocalNetworking`, `Config/Debug-Info.plist`); Release builds keep
  full App Transport Security. Simulator only for now.

### Pages
- Login / Sign up
- Leagues list (create or join a league)
- Create league settings
- **Draft room** — on-the-clock team, pick timer, available players with season
  averages and projected points
- Team page — set lineup, drop players
- Free agents / waivers — add players not on a fantasy team; pending waiver claims
- **Player detail** — season averages, tournament game log, seed, eliminated status
- March Madness bracket
- League standings
- Profile settings

### Local storage

| Data | Where |
| --- | --- |
| Auth token | Keychain (never the password; never UserDefaults) |
| App preferences | `@AppStorage` (sync to server later if needed) |
| Player pool, last-known leagues, rosters, standings | Fetched over REST on launch for now; a SwiftData read cache is deferred (docs/Future_Ideas.md) |
| Anything the user changes (lineups, claims) | Not cached as truth — send to server, update from response |

### 3.1 Web client (`Web/`)
Every screen the iOS app has, in a browser (`docs/Web_Client_Plan.md` has the
plan, decisions, and what each slice built).
- **Stack:** Vite, React 19, TypeScript 6, TanStack Query (server data and its
  cache), Zod (checks every response), React Router, Tailwind with shadcn/ui
  (Radix) components. Tests: Vitest with React Testing Library, and Playwright
  with axe accessibility scans.
- **Types:** the Zod schemas in `Web/src/api/schemas/` mirror the FantasyCore API
  types by hand. `ContractFixtureTests` on the server writes real responses to
  `Web/contract-fixtures/`, and the web tests fail if a schema and a response
  disagree, including a field the schema doesn't know.
- **The server stays the judge.** The web client ports only the position rules
  for lineup choices (`Position.canFill`); everything else is checked on save.
- **Live updates:** one websocket per signed-in tab, logging in with its first
  message (§4.5), subscribing to the league and tournament channels each screen
  needs. Each event marks the matching cached data stale, and it reloads over
  REST. Every (re)subscribe reloads everything that channel covers. A tab hidden
  for a minute lets its connection go and catches up when shown.
- **Login token:** kept in memory and `localStorage`, with a strict Content
  Security Policy so only the site's own scripts run. Moving to an `HttpOnly`
  cookie is on the before-production list (§4.5).
- **Hosting:** the server serves the built app from the same address as the API
  (§4.6), so no cross-origin setup is needed. In development, Vite serves the app
  and forwards API calls (`Web/vite.config.ts`).

## 4. Backend / server
- **Vapor** (Swift), Fluent ORM, **SQLite for now**, PostgreSQL later
  - SQLite needs no install (the driver includes it). Only `configure.swift`
    changes to switch; avoid SQLite-only features.
  - Tests use an in-memory SQLite database.
- Configuration through environment variables or a `.env` file
  (`Server/.env.example`): `JWT_SECRET` (required in production), `DATABASE_PATH`.
- Authentication: username and password to start. Passwords stored as bcrypt hashes;
  JWT tokens for sessions. (Long term: Sign in with Apple / OAuth.)
- Scheduled jobs (stats polling, waiver batches, draft timers): simple in-process
  scheduler for v1; Vapor Queues later if needed.

### 4.1 Pluggable data and time
- **`StatsProvider`** — where game stats come from. The protocol is defined in the
  server step, shaped around how the server polls for data.
  - Mock: wraps `FantasyCore`'s `MockTournament`, which generates a 68-team field,
    13 players per team with season averages, a full bracket, and box scores
    (seed-weighted so upsets happen). Same seed → same tournament. Can inject stat
    corrections.
  - Live: real external source (TBD — see §9).
- **`TournamentClock`** (in `FantasyCore`) — what time it is.
  - `WallClock`: real time.
  - `SimulatedClock`: runs at a chosen speed (e.g. 60 = one real minute per
    tournament hour), pauses at speed 0, or jumps ahead with `advance(to:)`.
  - Moving time forward, the simulation sets the clock to each tip-off, final,
    or unlock before saving and announcing it. Locks and claim waits are judged
    against the clock, and apps reload the moment they hear about a step, so a
    step announced early would still show players unlocked (fixed 2026-11-29).
  - Random seeds, when none is given, run from 1 to 999,999, short enough to
    read, retype, and hold exactly in a browser.
- **`SimulatedLeague`** (in `FantasyCore`) — runs a whole CPU league through a
  mock tournament in memory, checking every roster change against the rules. Used
  by the end-to-end tests and as the model for the server's game loop.

### 4.2 API principle
**Every action goes through REST. Websockets only push updates from server to app.**
One place to validate actions. On reconnect, the app fetches the current state over
REST, then resumes listening.

### 4.3 REST endpoints

| Area | Endpoints |
| --- | --- |
| Auth | `POST /auth/signup`, `POST /auth/login`, `GET /me` (`POST /auth/refresh` deferred) |
| Leagues (members only) | `GET /leagues`, `POST /leagues`, `GET /leagues/{id}`, `PATCH /leagues/{id}/settings`, `POST /leagues/{id}/cpu-teams`, `POST /leagues/{id}/invite-code` |
| Invites | `GET /invites/{code}` (preview), `POST /invites/{code}/join` |
| Draft (members only) | `GET /leagues/{id}/draft`, `POST /leagues/{id}/draft/start` (commissioner), `POST /leagues/{id}/draft/picks` (owner on the clock), `POST /leagues/{id}/draft/force-autopick` (commissioner) |
| Rosters (members view; owner changes) | `GET /leagues/{id}/teams/{teamID}`, `GET …/rounds` (each round's lineup at tip-off and points), `PUT …/lineup`, `POST …/drop`, `POST …/add` (instant pickup) |
| Waivers | `GET /leagues/{id}/waivers` (order, your claims, last results), `GET/POST /leagues/{id}/waiver-claims`, `DELETE …/waiver-claims/{claimID}`, `PUT …/waiver-claims/order` |
| Players (members only) | `GET /leagues/{id}/players?position=&school=&eliminated=&search=&limit=&offset=` `available=true|false` `fitsTeam={teamID}` (only players with a place on that roster; the response adds `openPositions` once its bench is full), `GET /leagues/{id}/players/{playerID}` (game log, plus points for each fantasy team he's played for) |
| Tournament, standings | `GET /tournament`, `GET /tournament/bracket`, `GET /leagues/{id}/games/{gameID}` (both box scores under the league's scoring, with each player's fantasy team and spot), `GET /leagues/{id}/standings` (rank, starter and bench points, points by round, players alive, projected points remaining from starters, champions once complete) |
| Admin / simulation (`SIMULATION_MODE=true` only) | `POST /admin/sim/start {seed, force}`, `GET /admin/sim`, `POST /admin/sim/advance {mode: nextEvent \| endOfRound \| hours \| endOfTournament}`, `POST /admin/sim/speed {speed}`, `POST /admin/sim/stat-correction` |

### 4.3.1 Errors
Every error body is an `APIErrorResponse`: `reason` (one friendly sentence),
`details` (one friendly line per problem, such as each invalid setting), and an
optional `code` the app can branch on (`invalid_settings`, `invalid_invite`).
Technical details go only to the server log, with the user, URL, and status.
Unexpected errors show a generic message to users.

Every message a user can see is plain language for someone who isn't a
developer. Only `APIError` reasons are written for users, so the server's own
checks throw `APIError` (not Vapor's `Abort`), and `APIErrorMiddleware` sends
those reasons as-is. Errors from Vapor and its packages (no login token, a
body that doesn't decode, an unknown route) get a plain message chosen by
status instead, such as "You've been signed out. Please sign in again." for
any 401; their original text goes only to the log.

Non-members get a 404 for a league, the same as a league that doesn't exist.
They join through an 8-character invite code instead, which only the
commissioner can see or replace.

Player projections are calculated per request from stored season averages and
the schedule, using the league's settings; nothing per league is stored
(`docs/Future_Ideas.md` has the cache idea if that ever gets slow).

Starting a simulation replaces the tournament. It's refused while any league is
drafting or later, unless the request sends `"force": true`, which resets those
leagues to setup.

The draft is saved as one row per pick. Each action rebuilds FantasyCore's
`Draft` from those rows, so the tested rules decide whose turn it is and what's
legal. One `DraftService` actor handles every draft change (fine for a single
server instance; more would need database row locks). A background check runs
every second for expired pick timers; viewing the draft also catches up. CPU
teams pick immediately. The app loads `GET /draft` once, then follows live
updates (§4.4).

**Websockets checklist.** Done in step 4. The only `WEBSOCKETS:` markers left
are "(kept on purpose)" polling safety nets to re-evaluate later
(docs/Future_Ideas.md).

Rosters are checked with FantasyCore on every change: roster rules, locks,
eliminations, and drop waits. One `RosterService` actor handles roster changes;
the database also allows each player on one team per league. Locks and drop
waits use **tournament time** (`app.tournamentClock`); draft timers use real
time. The claims batch (`RosterService.runBatch`) runs when rounds unlock, wired
up by the game loop in slice 3f.

**The game loop** (`SimulationService`, simulation mode only) plays the mock
tournament forward to the simulated clock, in time order:
- saves each tip-off and final (status, box scores, eliminations), and creates
  later-round games as winners advance;
- records lineup snapshots at each tip-off for every drafting or active league;
- when a round unlocks (last game plus the league's unlock delay), runs, per
  league: CPU drops and claims, the claims batch, CPU lineups. Each league
  records processed rounds so nothing runs twice;
- marks leagues complete after the championship.

A new simulation starts paused an hour before the first tip-off. The admin
routes jump forward or set a speed; a once-a-second tick follows the clock when
it's running. After a restart, the tournament is rebuilt from its seed and event
count, with the clock paused at the saved time. Scores (and so waiver order)
come from snapshots plus raw box scores.

**Standings** come from the same snapshot-and-box-score totals as waiver order
(`LeagueStandings`), so the two never disagree. The team page also lists each
player's points for that team, including players since dropped.

**End-to-end test.** `EndToEndTests` runs a whole league using only API calls:
signup, invite, a 6-team draft with people picking, moves and claims, all 7
rounds, and final standings, checking the roster rules after every round.

### 4.4 Websocket events
`GET /ws`, one connection per app. Every action is still a REST call; the
websocket only pushes updates. Types live in FantasyCore `LiveAPI.swift`.
- **Login:** the usual `Authorization: Bearer` header on connect (the iOS
  app), or, for clients that can't set websocket headers (web browsers),
  `{"action": "authenticate", "token": ...}` as the first message within 5
  seconds (§4.5). Subscribing before logging in gets `error`.
- **Subscribe:** send `{"action": "subscribe" | "unsubscribe", "channel": ...}`.
  Channels are `"league:<id>"` (members only) or `"tournament"`. The reply is
  `subscribed` with the channel's current sequence; bad requests get `error`.
- **Messages:** `{"channel", "sequence", "type", "payload"}`. Updates are
  small; the app fetches details over REST.
- **Sequence numbers:** count up by one per channel. A gap means missed
  updates: refetch over REST. On connect or reconnect, load state over REST,
  then subscribe. Nothing is stored or replayed.
- **League channel:**
  - draft: `draftStarted`, `pickMade` (each pick, CPU picks included),
    `onTheClock` (with the deadline; the app counts down, no per-second
    ticks), `draftComplete`
  - `rosterChanged(teamID)` after a lineup change, drop, add, or claims batch,
    and for CPU drops and lineups at unlock time
  - unlock processing (RULES.md §10): CPU `rosterChanged`, `waiversProcessed`
    (awarded and failed counts), batch `rosterChanged`, CPU lineup
    `rosterChanged`, then `lineupsUnlocked(round)`
  - `standingsChanged` after each final (every drafting or active league)
    and after a stat correction (leagues that had the player in a lineup for
    that game). After the championship it's also how leagues hear they're
    complete; there's no separate event.
  - `leagueReset` when a forced simulation restart puts the league back to
    setup
- **Tournament channel:** `gameStarted(gameID, round, schoolIDs)` at tip-off
  (those schools' players lock), then at the final `gameFinal(BracketGame)` and
  `teamEliminated(school)`; `statCorrected(playerID, gameID)`
- **Not pushed:** waiver claims (submit, cancel, reorder). They're private to
  the team and change nothing until the batch runs.
- **Bursts:** jumping simulation time ahead sends every update along the way,
  in order (docs/Future_Ideas.md: watch burst size).
- **Connections:** each connection's requests are handled one at a time, in
  the order sent.
- **Hub:** the `EventHub` actor in server memory, so one server instance for
  now (multiple servers: docs/Future_Ideas.md). Services publish after their
  database transaction commits.
- **Polling safety nets** (the draft state catch-up on load, draft actions
  returning the whole draft room) are kept on purpose for now; re-evaluate
  later (docs/Future_Ideas.md).

### 4.5 Authentication notes
Decisions to revisit before production (see also `docs/Future_Ideas.md`):
- Username and password with bcrypt hashes; a 7-day JWT, no refresh token yet.
- Without `JWT_SECRET`, non-production servers use a built-in development secret
  (with a warning); production refuses to start.
- Admin and simulation routes are open to any logged-in user in simulation mode.
- **Websockets** log in with the same token, two ways. The `Authorization`
  header when connecting to `GET /ws` logs in at once; a header token that
  doesn't verify is refused at connect (401). Without a header, the first
  message must be `{"action": "authenticate", "token": ...}` within 5
  seconds, or the connection closes (`policyViolation`); a token that
  doesn't verify gets the signed-out `error` and the connection closes. So
  `/ws` sits outside the routes that require a login and checks it itself.
  Tokens are never accepted in the URL, which can end up in logs. A
  connection stays logged in until it closes, even if the token expires
  meanwhile.
- **The web client's token** is in the browser's `localStorage`, protected by a
  strict Content Security Policy. Before production, move it to an `HttpOnly;
  Secure; SameSite` cookie with CSRF protection on write requests.

### 4.6 Web app hosting
The server serves the built web client (`Web/dist`, from `npm run build`) from
the same address as the API (`Server/Sources/App/Web/WebApp.swift`).
- **Where:** `WEB_ROOT`, or `../Web/dist` from the working directory when it has
  been built. Without one, only the API is served, as before. Tests serve a web
  app only when they pass one.
- **Files** (`/assets/…`, `/favicon.svg`) are served as they are. Built file
  names change with their contents, so `/assets/` files are cached for a year.
- **Pages:** a `GET` that accepts `text/html` and isn't a file gets
  `index.html`, so refreshing any web address works, including ones that share
  a prefix with the API (`/leagues/:id/team` vs `GET /leagues/:id`). The API
  never answers with HTML, and apps ask for JSON, so API answers and API 404s
  stay JSON.
- **Headers on pages:** `Cache-Control: no-cache` (always check for a new
  build), `Content-Security-Policy: frame-ancestors 'none'` (the page's own CSP
  meta tag can't set it), `X-Content-Type-Options: nosniff`, and
  `Referrer-Policy: same-origin`.
- `WebAppTests` cover pages, files, JSON staying JSON, files outside the folder,
  and serving the API only.

## 5. Database (SQLite now, PostgreSQL later)

### Design choices
1. **Store raw stats; compute points on read.** Stat corrections can arrive any time
   before the tournament ends (`RULES.md` §5.4), and recomputing ~67 games is cheap.
2. **Lineup snapshot at each tip-off.** When a player's game starts, record whether they
   were a starter or on the bench. Starter points and bench tiebreaker points both come
   from snapshots.
3. **Constraints enforce rules.** Unique (league, player) on roster entries guarantees a
   player is on only one team, even with simultaneous claims or picks.
4. **One transaction at a time (SQLite).** Fluent starts transactions with a
   plain `BEGIN`, so two that read and then write can deadlock, and SQLite
   fails one at once with "database is locked" (seen when two people created
   leagues at the same moment). Server code calls
   `db.serializedTransaction(gate:)` instead of Fluent's `transaction`. Each
   app has one `TransactionGate` (`app.transactionGate`, made in `configure`
   and given to the services) that lets transactions in one at a time, in
   order. A transaction inside another on the same database joins it. As a
   safety net a turn that hasn't come in 30 s runs anyway and logs a warning.
   The gate doesn't order writes made outside a transaction (a signup), and
   one of those can still deadlock a transaction, so a transaction that fails
   with "database is locked" is rolled back and rerun, up to 5 tries, keeping
   its turn (safe: closures only touch the database, and live updates go out
   after the commit). Writes outside a transaction aren't retried, so a
   signup can still fail now and then (decided 2026-11-21: retry only, rather
   than moving those writes into transactions). This relies on one server
   process, like the rest of the design. `ConcurrencyTests` covers
   simultaneous transactions, and transactions alongside signups, against a
   SQLite file, and checks that no server code calls `transaction` directly.
   With PostgreSQL the gate and the retry can go.

### Tables
- `users` — id (UUID), username, password hash, preferences
- `leagues` — id (UUID), name, commissioner, status (setup / drafting / active / complete)
- `league_settings` — roster size, lineup positions and mode, stat values, seed
  multiplier on/off and value, First Four scoring, pick timer, unlock delay
- `fantasy_teams` — id (UUID), league, owner user (null for CPU), is CPU, draft position
- `roster_entries` — team, player, slot (starter position or bench)
- `draft_picks` — league, round, pick number, team, player, auto-picked
- `waiver_claims` — team, add player, drop player, status, processed at
- `transactions` — history of adds, drops, picks
- `ncaa_teams` — id, name, seed, region, eliminated
- `players` — id, NCAA team, name, position (G/F/C or strict), season averages
- `games` — id, round, teams, tip-off time, status, winner
- `player_game_stats` — player, game, raw stats (updated on corrections)
- `lineup_snapshots` — fantasy team, player, game, starter or bench

## 6. Why async/await instead of Combine
- Swift 6's data-race checking is built on async/await and actors.
- Combine is Apple-only; it won't run on the Linux server or in `FantasyCore`.
- Apple's newer APIs are async-first (`URLSession.data(for:)`,
  `URLSessionWebSocketTask.receive()`, `@Observable`, `AsyncStream`).
- Code reads top to bottom, and cancelling a `Task` stops the work.

## 7. Dependencies
- Server: `vapor/vapor`, `vapor/fluent`, `vapor/fluent-postgres-driver`, `vapor/jwt`;
  later, optionally `vapor/queues`.
- App: none.
- Web (npm): React, Vite, TanStack Query, Zod, React Router, Tailwind and
  shadcn/ui (Radix), and for development ESLint, Prettier, Vitest, React
  Testing Library, Playwright, and `@axe-core/playwright` (approved in
  `docs/Web_Client_Plan.md` §9).
- Considered and deferred: `swift-openapi-generator` (the shared package covers API types).

## 8. Build order
1. `FantasyCore` — models and scoring rules, with tests
2. Mock tournament simulation (`MockStatsProvider`, `SimulatedClock`)
3. Vapor server — REST
4. Websockets
5. iOS screens — done (slices 5a–5f)
6. Web client — done (slices W0–W11, `docs/Web_Client_Plan.md`)

## 9. Open questions
- External stats data source: paid NCAA basketball API vs. unofficial endpoints.
  Decide after simulation works end to end.
- Hosting for the server and database (not needed until real multiplayer testing).
