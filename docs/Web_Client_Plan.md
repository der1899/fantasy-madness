# Fantasy Madness — Web Client Plan

> Status: **W0–W12 done (2026-11-29), including W12's iOS look and cleanup. Follow-ups are listed at the end of W11.** Decisions are recorded
> in §9. Work proceeds in the slices in §7, one review per slice.
> Rules live in `docs/RULES.md`. System design lives in `docs/System_Architecture.md`;
> update it (and this file) as these decisions are made.

A browser client for the same Vapor server the iOS app uses. The principles in
`System_Architecture.md` don't change: **the server is authoritative**, every
action goes through REST, and the websocket only pushes updates.

## 1. Recommended stack

| Concern | Recommendation | Why |
| --- | --- | --- |
| Language | **TypeScript** (strict mode) | Typed request and response shapes play the role FantasyCore's API types play on iOS. |
| UI library | **React 19** | Large ecosystem; good draft-room and bracket component options. Its model (state in, view out) is close to SwiftUI's. |
| Build tool | **Vite**, as a plain single-page app | Vapor is already the backend, so no Next.js or server-side rendering is needed. A static app is the simplest to host. |
| Server data | **TanStack Query** | "The server is authoritative, and a live event tells you to reload over REST" maps directly onto `queryClient.invalidateQueries(...)`. |
| Routing | **React Router** (or TanStack Router) | Links like `/leagues/:id/draft` and `/leagues/:id/teams/:teamID`. |
| Checking server responses | **Zod** schemas at the API boundary | FantasyCore's Swift types can't be shared, so responses are checked when they arrive. |
| Styling | Tailwind CSS plus a headless component kit (Radix or shadcn/ui) | Accessible menus, dialogs, and tabs for lineup slots, the drop picker, and the league switcher. |
| Tests | Vitest + React Testing Library; **Playwright** for end-to-end | Playwright takes the place of XCUIAutomation and runs against the port 8081 test server, like the iOS UI tests. |

**Alternatives considered:**
- **SvelteKit or Vue** would also work. React is the default unless there's a preference.
- **Swift compiled to WebAssembly**, which would let the web app reuse FantasyCore
  directly, isn't worth it yet: large downloads, immature tooling, and awkward
  interop with the browser.

### 1.1 TanStack Query — server data

Holds everything the server owns: leagues, the draft room, rosters, players,
standings, the bracket. It takes the place of the iOS `@Observable` stores'
"load, then replace with the server's answer" code. Screens never keep their
own copy of server data in React state.

- **Query keys mirror the REST paths**, so a live event or a mutation can
  name exactly what to reload:

  | Key | Endpoint |
  | --- | --- |
  | `['me']` | `GET /me` |
  | `['leagues']` | `GET /leagues` |
  | `['league', leagueID]` | `GET /leagues/{id}` |
  | `['league', leagueID, 'draft']` | `GET /leagues/{id}/draft` |
  | `['league', leagueID, 'team', teamID]` | `GET /leagues/{id}/teams/{teamID}` (and `…/rounds`) |
  | `['league', leagueID, 'players', filters]` | `GET /leagues/{id}/players?…` |
  | `['league', leagueID, 'player', playerID]` | `GET /leagues/{id}/players/{playerID}` |
  | `['league', leagueID, 'waivers']` | `GET /leagues/{id}/waivers` |
  | `['league', leagueID, 'standings']` | `GET /leagues/{id}/standings` |
  | `['league', leagueID, 'game', gameID]` | `GET /leagues/{id}/games/{gameID}` |
  | `['tournament']`, `['tournament', 'bracket']` | `GET /tournament`, `GET /tournament/bracket` |
  | `['sim']` | `GET /admin/sim` |

- **Reads** use `useQuery`. The Players list uses `useInfiniteQuery` with
  `limit=50` and `offset`, matching the iOS paging.
- **Actions** use `useMutation`. When the server answers with the new state
  (settings, start draft, draft picks, which return the whole draft room), the
  answer goes straight into the cache with `setQueryData`. Otherwise the
  mutation invalidates the affected keys. **No optimistic updates:** the server
  is authoritative, so the screen changes only after it agrees.
- **Refused actions** (a pick that's no longer legal, a player who was just
  taken) show the server's `reason` and `details`, then invalidate, like the
  iOS "a refused pick reloads and shows the server's reason".
- **Live updates** (§6) call `invalidateQueries` for each event. A resync
  (gap or resubscribe) invalidates everything under `['league', leagueID]`
  and `['tournament']`.
- **Freshness:** the websocket keeps data current, so `staleTime` is long
  (minutes). `refetchOnWindowFocus` stays on as a safety net, the web
  equivalent of iOS reloading when the app returns to the foreground.
- **Signing out on a 401:** a global `QueryCache`/`MutationCache` `onError`
  clears the token and the whole cache, then sends the user to sign in with a
  notice, matching `Session` on iOS.
- The React Query Devtools panel is included in development builds only.

### 1.2 Zod — the API's shapes, checked at runtime

The TypeScript stand-in for FantasyCore's `Codable` types. Every response is
parsed before it reaches the cache, so a mismatch with the server fails loudly
in one place instead of showing `undefined` deep in a screen.

- **One schema file per FantasyCore API file:** `src/api/schemas/draft.ts`
  mirrors `FantasyCore/API/DraftAPI.swift`, `auth.ts` mirrors `AuthAPI.swift`,
  and so on. Types come from the schemas, so nothing is written twice:

  ```ts
  export const Position = z.enum(['PG', 'SG', 'SF', 'PF', 'C', 'G', 'F'])
  export const LeagueStatus = z.enum(['setup', 'drafting', 'active', 'complete'])

  export const DraftSlot = z.object({
      round: z.number().int(),
      pickInRound: z.number().int(),
      overall: z.number().int(),
      teamID: z.string(),
  })

  export const DraftResponse = z.object({
      status: LeagueStatus,
      teams: z.array(TeamResponse),
      rounds: z.number().int(),
      picks: z.array(DraftPickResponse),
      currentPick: DraftSlot.optional(),
      pickDeadline: z.iso.datetime().pipe(z.coerce.date()).optional(),
      isComplete: z.boolean(),
  })
  export type DraftResponse = z.infer<typeof DraftResponse>
  ```

- **Swift encoding rules to copy exactly:**
  - Swift leaves out `nil` optionals, so they're `.optional()`, not `.nullable()`.
  - Dates are ISO 8601 text; convert them to `Date` in the schema.
  - UUIDs are uppercase strings. Treat them as opaque IDs and never change their case.
  - String enums (`Position`, `LeagueStatus`, `LineupMode`) use their raw values.
- **Live messages:** `LiveMessage` is a `z.discriminatedUnion('type', …)` over
  every `LiveEvent`, each with its own `payload` schema, so a `switch` on
  `message.type` is fully typed. `LiveChannel` is a string matched as
  `"tournament"` or `"league:<id>"`.
- **Errors:** `APIErrorResponse` (`error`, `reason`, `details`, `code`) is
  parsed from every non-2xx body and becomes an `APIClientError`, the same
  shape iOS shows. If a body doesn't parse (for example, a proxy error page),
  the user sees a generic message.
- **A response that fails to parse is a bug, not a user error:** log the Zod
  issues to the console and show the generic message, as iOS does for decoding
  failures.
- **Forms:** Zod checks only the shape of input (required fields, whole
  numbers). Game rules stay on the server (§5), whose `details` lines appear
  next to the form.

### 1.3 React Router — screens and URLs

URLs are something iOS doesn't have: links can be shared and bookmarked, and
the browser's Back button works. The route tree follows the iOS tabs:

```
/login, /signup
/join/:code                          invite link: preview, then join (GET/POST /invites/{code})
/                                    redirects to the last league, or the welcome screen
/leagues/new
/leagues/:leagueID                   league layout: header with league switcher + tab bar
    team                             My Team (default)
    team/:teamID                     another team's roster and points by round
    players                          ?position=&available=&search=&eliminated=
    players/:playerID                player detail
    draft                            setup / draft room / standings, by league status
    bracket                          ?round=
    bracket/games/:gameID            box scores
    more/settings | more/waivers | more/account | more/simulation
```

- **A signed-in layout route** checks `GET /me` once and sends signed-out
  visitors to `/login?next=<path>`. An invite link opened while signed out
  comes back to `/join/:code` after sign-in.
- **The league layout route** subscribes to `league:<id>` for as long as it's
  on screen, and the bracket routes subscribe to `tournament`, matching
  `LiveConnection.updates(for:)` on iOS.
- **Filters live in the URL's search parameters.** The Players filters and the
  bracket round are part of the query key, so Back, refresh, and shared links
  all show the same view.
- **The selected league** is saved in `localStorage`, so `/` opens it next
  time, like the iOS "remembered between launches".
- **Lazy-loaded routes:** the simulation panel and player detail load only
  when opened, which keeps the first download small.
- **Hosting note:** some web routes share a prefix with the API
  (`/leagues/:leagueID/team` vs `GET /leagues/{id}`). So the decision is made
  by what the browser asks for: a `GET` that accepts `text/html` (a page load
  or refresh) gets `index.html`, and everything else goes to the API. The
  development proxy does this in `vite.config.ts` (W0); the production server
  does the same in W11 (§3.2).
- TanStack Router is the alternative, with type-checked search parameters.
  React Router is the default because it's more widely used.

### 1.4 Tailwind CSS and Radix — look and behavior

**Tailwind** handles styling with utility classes, and its theme holds the
design tokens:
- Status colors used everywhere: Live, Final, Locked, Eliminated, on the clock.
- Seed and position badges, and the user's own team highlighted in standings
  and box scores.
- Dark mode that follows the system setting (`prefers-color-scheme`), as on iOS.
- Breakpoints for the layout:

  | Screen | Phone width | Desktop |
  | --- | --- | --- |
  | Draft room | one column, tabs for board and players | on-the-clock card on top; available players, board, and the user's picks side by side |
  | Bracket | one round at a time | all rounds as a bracket tree |
  | Players | list | table with season averages and projected points |

**Radix primitives** (through **shadcn/ui**, which copies the component source
into `src/components/ui/` instead of adding a runtime library) provide the
interactive pieces with keyboard support, focus handling, and screen reader
labels built in. They map to the iOS controls:

| iOS | Web (Radix) |
| --- | --- |
| League switcher menu in the toolbar | `DropdownMenu` |
| Lineup slot menu (players who can play the slot) | `Select` |
| "Pick someone to drop" sheet | `Dialog` |
| "Through the Championship" and forced-restart confirmations | `AlertDialog` |
| "Signed out" and refused-action notices | `Toast` |
| Stat abbreviation hints | `Tooltip` |
| Classic bracket layout's round menu | `ToggleGroup` |

What doesn't carry over directly:
- **Swipe to drop or cancel** becomes a visible Drop or Cancel button (or a row
  menu), since swiping isn't a desktop gesture.
- **Drag to reorder waiver claims** isn't in Radix. Start with Move Up / Move
  Down buttons, which also work by keyboard; add a drag library (`dnd-kit`)
  later only if wanted.
- **Bottom tab bar:** plain links (`NavLink`) in a top bar on desktop and a
  bottom bar on phones, not Radix `Tabs`, because each tab is a URL.

Lists are 50 rows per page, so plain HTML tables are fast enough; no
virtualized list is needed to start.

### 1.5 Vitest — unit and component tests

Vitest uses the same Vite setup as the app, so tests run in seconds with
`npm test` from `Web/`. Component tests use React Testing Library in a `jsdom`
environment. What gets tested:

- **Contract fixtures (§4):** every JSON sample the server tests write is
  parsed with its Zod schema. This is the test that catches Swift and
  TypeScript drifting apart.
- **Live updates:**
  - The sequence tracker, a pure function, with the same cases as the iOS
    `LiveSequenceTracker` tests: in order, gap, resubscribe, duplicates.
  - `LiveConnection` with a fake transport (the web version of
    `LiveTransport`), with `vi.useFakeTimers()` to check the 1 s to 30 s
    backoff, pausing when hidden, and closing when nobody listens.
  - The mapping from each event to the query keys it invalidates (§6).
- **Ported rules (§5, option 2)**, using cases copied from the Swift tests,
  such as `Draft.snakeOrder`.
- **Components:** the API client is passed in through React context (as iOS
  injects its `APIClient`), so tests use a fake client. No network mocking
  library is needed. Examples:
  - Draft buttons appear only on the user's turn.
  - A refused pick shows the server's `reason` and `details`.
  - A lineup slot menu offers only unlocked players who can play that slot.
  - Settings are read-only for anyone but the commissioner, and after the draft starts.

### 1.6 Playwright — end-to-end tests in real browsers

Playwright drives Chromium, Firefox, and **WebKit (Safari's engine)** against a
real server, filling the role of `FantasyMadnessUITests`.

- **Servers:** the Vapor test server from `Server/scripts/ui-test-server.sh`
  (port 8081, `Server/ui-tests.sqlite`), never the everyday server on 8080.
  Playwright's `webServer` setting starts `vite preview` on its own port with
  its proxy pointed at 8081. As with the iOS UI tests, the suite skips when
  8081 isn't running, and the `lsof` check in `CLAUDE.md` applies before
  sending requests.
- **Each test signs up its own user** with a unique username, so tests don't
  depend on each other.
- **Flows that mirror the iOS tests:**
  - Accounts: sign-up checks, wrong password, sign out.
  - A full season: create a league, load a tournament from the simulation
    panel, fill with CPU teams, draft, add with a drop, play the First Four,
    check the bracket, play to a champion.
- **New on the web: two players at once.** Playwright can open two separate
  browser sessions in one test, so two people draft in the same league and
  each sees the other's pick arrive over the websocket. This tests live
  updates end to end, which the iOS UI tests can't easily do.
- **Find elements by role and label** (`getByRole('button', { name: 'Add Landon Hill' })`),
  which also checks the accessible names from §8. `@axe-core/playwright` runs
  an accessibility scan on each main screen.
- **Output:** traces, screenshots, and videos of failures go to `tmp/playwright/`
  at the repo root (`outputDir` in `playwright.config.ts`), following the
  `CLAUDE.md` rule for temporary files.

## 2. Repository layout

A `Web/` folder next to `App/` and `Server/`:

```
Web/
├── src/app/        # routes, query client, providers (API client, live connection)
├── src/api/        # fetch client, endpoints, Zod schemas (mirrors FantasyCore/API/*.swift)
├── src/live/       # websocket connection, sequence tracking (mirrors LiveConnection)
├── src/features/   # auth, leagues, draft, team, players, waivers, bracket, standings, simulation
├── src/components/
└── e2e/            # Playwright tests against the :8081 test server
```

Add `Web/node_modules` and `Web/dist` to `.gitignore`.

## 3. Backend changes (decide these first)

### 3.1 Websocket login (required)
The server reads `Authorization: Bearer` on `GET /ws`
(`Server/Sources/App/Live/EventHub.swift`), but browsers can't set headers on a
WebSocket. `System_Architecture.md` §4.5 also rules out tokens in URLs. Options:
- **Recommended: log in with the first message.** The browser sends
  `{"action": "authenticate", "token": "…"}` right after connecting. The server
  refuses everything else until it arrives and closes the connection if it
  doesn't arrive within a few seconds. This adds an action to `LiveRequest` in
  `FantasyCore/API/LiveAPI.swift`; iOS keeps using the header.
  `LiveController` is currently registered inside the authenticated route
  group (`Server/Sources/App/routes.swift`), so the guard rejects a connection
  without the header before any message arrives. It has to move out of that
  group and check the login itself (slice W4).
- A short-lived, one-time ticket from a new `POST /ws/ticket` endpoint, passed
  as `?ticket=`.
- Cookie login (see §3.3).

### 3.2 Cross-origin access
The server has no CORS setup today. Options:
- **Recommended: serve the web app from the same address as the API, so CORS
  never comes up.** In development, Vite forwards `/auth`, `/me`, `/leagues`,
  `/invites`, `/tournament`, `/admin`, and `/ws` to `localhost:8080`. In
  production, a reverse proxy (or Vapor's `FileMiddleware`) serves the built
  app and the API from one domain.
- Otherwise, add Vapor's `CORSMiddleware` with a strict list of allowed origins.

### 3.3 Where the web app keeps the login token
There's no Keychain in a browser.
- **Short term:** keep it in memory plus `localStorage`, with a strict Content
  Security Policy. Simple, but any successful script injection could read it.
- **Before production:** an `HttpOnly; Secure; SameSite` cookie set by the
  server, which needs CSRF protection on write requests. This joins the
  "revisit before production" list in `System_Architecture.md` §4.5.

### 3.4 Simulation routes
`/admin/sim/*` is open to any logged-in user in simulation mode. Fine locally,
but it matters more once there's a public web address.

### Already fine
- REST and websocket dates are ISO 8601 (Vapor's default JSON coder and
  `EventHub`'s encoder).
- Every error body is an `APIErrorResponse` (`reason`, `details`, optional
  `code`), ready to show as-is.

## 4. Keeping the TypeScript types in sync with the Swift types

This is the main ongoing cost of a second language.
- Hand-write Zod schemas that mirror `FantasyCore/API/*.swift` and derive the
  TypeScript types from them.
- Add a **contract test**: a server test writes sample JSON for each endpoint
  and live event into a fixtures folder, and a web test parses every fixture
  with the schemas. If a Swift type changes and the schemas don't match, the
  tests fail.
- Watch for Swift-specific encodings: UUIDs (uppercase strings), `LiveChannel`
  (`"league:<id>"` or `"tournament"`), `LiveEvent` (`type` plus `payload`), and
  optional fields that are left out rather than sent as `null`.
- Later option: an OpenAPI spec with generated types (`swift-openapi-generator`
  is already listed as deferred in `System_Architecture.md` §7).

## 5. Game rules on the client

iOS uses FantasyCore for instant previews: settings validation, lineup and
roster checks, snake draft order, and locks. Options on the web:
1. **Rely on the server's answers.** Submit the change and show its `reason`
   and `details`. Simplest, and can't drift from the rules.
2. **Port only small, stable pieces to TypeScript**, such as snake draft order
   and simple lock display, with tests that use the same cases as the Swift tests.
3. **Add a validate-only (dry-run) option to the server** for settings and
   lineups, so previews come from the server's rules at the cost of one request each.

Plan: start with option 1, add option 3 where the experience feels slow, and
don't port scoring or waiver logic.

## 6. Live updates

A `LiveConnection` with the same behavior as the iOS one
(`System_Architecture.md` §3, §4.4):
- One socket per signed-in user, opened when the first screen starts listening.
- Subscribe to `league:<id>` and `tournament`.
- Reconnect with backoff (1 s up to 30 s).
- Pause when the browser tab is hidden (`visibilitychange`).
- A sequence tracker that triggers a full reload on every gap or resubscribe.

Each event invalidates cached data:

| Event | Data to reload |
| --- | --- |
| `rosterChanged(teamID)` | that team and the players list |
| `waiversProcessed` | waivers and the players list |
| `lineupsUnlocked(round)` | My Team and the players list |
| `standingsChanged` | standings (and the league, in case it's now complete) |
| `draftStarted` / `pickMade` / `onTheClock` | draft room |
| `draftComplete` / `leagueReset` | league |
| `gameStarted` / `gameFinal` / `teamEliminated` / `statCorrected` | bracket and open box scores |

## 7. Implementation slices

Small slices like the iOS ones (5a–5f). Each slice is one review: finish it,
summarize, and commit only after approval.

**Desktop layout is a real design change, not a copy of the phone screens.**
The draft room can show the board, available players, and the user's picks side
by side. The bracket can show all rounds at once instead of swiping between them.

**Until W10 exists,** move the simulation forward from the iOS app's
More › Simulation screen or with `curl` against `/admin/sim`.

### 7.0 Every slice
- **Schemas and fixtures:** Zod schemas for each new endpoint and live event,
  plus contract fixtures for them (§4, set up in W1).
- **Tests:** Vitest for logic, component tests for the main states (loading,
  empty, error, success), and the slice's Playwright flow where one is listed.
- **Accessibility (§8):** buttons name what they act on, keyboard navigation
  works, and focus is visible.
- **Layout:** checked at phone width and desktop width.
- **Checks pass:** `npm run lint`, `npm run typecheck`, and `npm test` from
  `Web/`; server tests too if the server changed.
- **Docs:** update this plan's slice status. If the server or FantasyCore
  changed, update `docs/System_Architecture.md` as well.

### Slice overview

| Slice | Scope | Server or FantasyCore work |
| --- | --- | --- |
| W0 | Project setup — **done** | none |
| W1 | API layer and contract fixtures — **done** | a fixture-writing server test |
| W2 | Accounts — **done** | plain-language error messages |
| W3a | Leagues: list, create, switch, join — **done** | none |
| W3b | League settings, CPU teams, start draft — **done** | none |
| W4 | Live connection — **done** | first-message websocket login |
| W5 | Draft room — **done** (W5a, W5b) | none |
| W6a | My Team (view) — **done** | none |
| W6b | My Team (lineup editing, drops) — **done** | none |
| W7a | Players list and player detail — **done** | none |
| W7b | Add, add with a drop, claims — **done** | none |
| W8 | Waivers — **done** | none |
| W9 | Bracket and Standings — **done** | none |
| W10 | Simulation panel — **done** | short random seeds |
| W11 | Full-season end-to-end, production hosting — **done** | serve the built app (`FileMiddleware`); clock before announcing |
| W12a | Hardwood theme, position badges, Appearance — **done** | none |
| W12b | More page like iOS; page layout cleanup — **done** | none |
| W12c | Cleanup: bundle size, waiver-order browser test, leftovers — **done** | none |

### W0 — Project setup
- **Files:**
  - `Web/` from the Vite React + TypeScript template, with `"strict": true`.
  - `Web/.nvmrc` pinning the current Node LTS.
  - ESLint (typescript-eslint, react-hooks) and Prettier with 4-space indentation.
  - Tailwind and shadcn/ui setup.
  - `vite.config.ts` with a development proxy for `/health`, `/auth`, `/me`,
    `/leagues`, `/invites`, `/tournament`, `/admin`, and `/ws` (`ws: true`).
    The target comes from `API_TARGET`, defaulting to `http://localhost:8080`.
  - `vitest.config.ts`.
  - `playwright.config.ts`, with `outputDir: '../tmp/playwright'` and a
    `webServer` that runs `vite preview` on port 5174 with
    `API_TARGET=http://localhost:8081`.
  - `.gitignore` entries for `Web/node_modules/`, `Web/dist/`, and Playwright's report folder.
- **Endpoints:** `GET /health`.
- **Tests:**
  - One Vitest test.
  - One Playwright smoke test that loads the page. It skips when 8081 isn't
    listening, following the `CLAUDE.md` `lsof` rule.
- **Done when:**
  - `npm run dev` shows a placeholder page reading "Server: ok", fetched
    through the proxy.
  - All the `npm` scripts above pass.
- **As built (2026-11-11):**
  - **TypeScript 6.0, not 7.** The Vite template ships TypeScript 7 (the
    native compiler), but typescript-eslint supports only up to 6.0. 6.0 has
    the same language; move to 7 once typescript-eslint supports it.
  - **Node 26** (the current LTS) in `.nvmrc` and `engines`.
  - **shadcn/ui** uses the Radix base with the "Nova" preset (Lucide icons,
    Geist font). It installs `radix-ui`, `class-variance-authority`,
    `lucide-react`, `tw-animate-css`, `@fontsource-variable/geist`, and `cn`
    (shadcn's own replacement for `clsx` + `tailwind-merge`, published from
    `shadcn-ui/cn`).
  - **Dark mode** follows `prefers-color-scheme` instead of shadcn's `.dark` class.
  - **The proxy serves pages for shared prefixes:** see the hosting note in §1.3.
  - **Playwright browsers** are installed inside `node_modules`
    (`PLAYWRIGHT_BROWSERS_PATH=0`, `npm run e2e:install`), so nothing is written
    outside the repo. Output goes to `tmp/playwright/`.
  - **Scripts:** `dev`, `build`, `preview`, `typecheck`, `lint`, `format`,
    `format:check`, `test`, `test:watch`, `e2e`, `e2e:install` (`Web/README.md`).
  - **Known audit warning:** a moderate `minimatch` issue inside the ESLint
    tooling (development only, never shipped). The suggested fix downgrades
    ESLint, so it's left until upstream updates.

### W1 — API layer
- **Files:**
  - `src/api/client.ts`: `fetch` wrapper that adds the bearer token, parses
    responses with Zod, and turns failures into `APIClientError`.
  - `src/api/errors.ts`.
  - `src/api/schemas/{error,auth,league,invite}.ts`.
  - `src/auth/tokenStore.ts`: token in memory plus `localStorage` (§9).
  - `src/app/queryClient.ts`.
  - `src/app/ApiProvider.tsx`: provides the API client through context.
- **Server:** a new `ContractFixtureTests.swift` next to the other server
  tests. It calls the real routes through `TestSupport` and writes each
  response body to `Web/contract-fixtures/<name>.json`, which is committed to
  git. A server change that alters a response therefore shows up as a fixture
  diff, and the web tests then fail on it.
- **Tests:**
  - Every fixture parses with its schema.
  - A 4xx response with `APIErrorResponse` becomes `APIClientError` with its
    `reason` and `details`.
  - A non-JSON 502 response becomes the generic message.
  - A 401 calls the "unauthorized" handler.
- **Done when:** the fixture tests pass on both sides, and changing a field in
  a fixture by hand makes the web test fail.
- **As built (2026-11-21):**
  - **Stable fixtures.** `ContractFixtureTests` replaces UUIDs with numbered
    placeholders (`00000000-0000-0000-0000-000000000001`, shared across files),
    dates with one fixed time, and tokens and invite codes with fixed strings,
    and it sorts keys. Repeated runs write identical files, so a diff only
    appears when a response's shape changes.
  - **14 fixtures:** signup, login, `/me`, league create, settings update, CPU
    teams, show, list, replace invite code, invite preview, join, and three
    errors (401, `invalid_settings`, `invalid_invite`). The settings update
    uses non-default values (fractional stat values, seed multiplier off,
    timer off) to exercise every field.
  - **New fields are caught too.** Zod drops keys a schema doesn't list, so
    the web test also compares the fixture's keys with what parsing kept;
    a field the server adds fails the test. Checked by hand: a renamed field,
    an added field, and a changed type each fail.
  - **The contract test also fails** when a fixture has no schema, or a schema
    has no fixture.
  - **Regenerate fixtures** after a server change by running the server tests
    (`swift test --filter ContractFixtureTests` from `Server/`). Prettier skips
    `contract-fixtures/`.
  - **Matches the iOS `APIClient`:** the same error kinds (`server`,
    `unauthorized`, `unreachable`, `invalidResponse`) and the same messages.
    The "unauthorized" handler runs only for a 401 on a request that carried
    a token, so a wrong password (also 401) doesn't sign anyone out.
  - **Retries:** queries retry only when the server is unreachable (twice);
    mutations never retry, so a pick or drop can't apply twice.
  - **Context in its own file:** the context and `useApiClient()` live in
    `src/app/apiContext.ts`, separate from `ApiProvider.tsx`, because React
    fast refresh needs component files to export only components.
  - **Wired up but not used yet:** `main.tsx` creates the token store, query
    client, and API client. For now, the unauthorized handler only clears the
    token and cache; W2 adds the notice and redirect.

### W2 — Accounts
- **Routes:** `/login` and `/signup`, plus a signed-in layout route that sends
  signed-out visitors to `/login?next=…`.
- **Files:**
  - `src/features/auth/` with `LoginPage`, `SignupPage`, and `useSession`.
  - A Toast notice for "signed out".
  - A strict Content Security Policy `<meta>` tag in `index.html`
    (`default-src 'self'`).
- **Endpoints:** `POST /auth/signup`, `POST /auth/login`, `GET /me`.
- **Behavior, matching the iOS `Session`:**
  - At launch, `GET /me` checks the saved token.
  - A 401 anywhere signs the user out with a notice.
  - Any other failure at launch keeps the token and offers Retry.
- **Server check (decided: reword):** a request without a valid token got
  the 401 reason "UserToken not authenticated." Every user-visible server
  message is now plain language; see "As built".
- **Tests:**
  - Component tests: form errors show the server's `details`; Retry appears
    on network failure.
  - Playwright accounts flow: sign-up checks, wrong password, sign out.
- **Done when:**
  - The user stays signed in after a refresh.
  - A wrong password shows the server's reason.
  - Signing in against a fresh database (so the old token is no longer valid)
    signs out with the notice.
- **As built (2026-11-21):**
  - **Plain-language server errors** (decided: every user-visible message is
    for non-developers). `APIErrorMiddleware` now sends only `APIError`
    reasons as written. Errors from Vapor itself get a plain message by
    status: any 401 is "You've been signed out. Please sign in again." The
    original text, like "UserToken not authenticated.", goes only to the log.
    The server's own `Abort` throws became `APIError` (the startup
    `JWT_SECRET` check stays, since no user sees it). Reworded: the simulation
    restart message (no more `"force": true`), "Choose a number of hours
    greater than zero.", and the live-update error. "Invalid username or
    password." was already plain and is unchanged; the iOS UI test checks it.
    New server tests cover framework errors, a token for a deleted account,
    and the server's own messages. `System_Architecture.md` §4.3.1 and
    `CLAUDE.md` record the rule.
  - **Session** (`src/auth/session.ts`) lives outside React, like the iOS
    `Session`, so the API client's unauthorized handler can sign out from
    anywhere. Screens read it with `useSessionState()`. States: checking,
    signed in, signed out (with an optional notice), and launch failed
    (Retry or Sign out).
  - **The signed-out notice is inline on the sign-in page**, not a Toast:
    that's where the user lands, and it avoids adding a toast library. It
    disappears once they try to sign in again.
  - **`?next=` accepts only paths inside the app** (`src/auth/next.ts`), so a
    crafted link can't redirect to another site. Switching between sign in
    and create account keeps it.
  - **Content Security Policy** is added to built pages only (a Vite plugin),
    since the dev server injects scripts for hot reload; Playwright runs
    against a build, so the tests check it. Inline styles are allowed because
    UI components set them; scripts and `eval` aren't.
  - **Zod's `eval` probe is off.** Zod 4 tries `new Function` when a schema
    is created, and Firefox reported it as a policy violation. `src/api/zod.ts`
    sets `jitless` and re-exports `z`; ESLint blocks importing `zod` directly
    so the setting always runs first.
  - **Pages:** sign in, create account (rules shown as hints linked to the
    fields), a placeholder home page with Sign out (until W3a), and a
    not-found page. Each sets the page title.
  - **Tests:** 60 Vitest tests (session, `?next=`, and the pages through the
    real router and API client with a fake server). Playwright, in Chromium,
    Firefox, and WebKit: sign-up checks, taken username, wrong password,
    refresh and sign out, a stale saved login, and an unknown address, with
    no console errors allowed (which is how the `eval` probe was found).
  - **Packages:** React Router 8.5 (approved). New shadcn components: input,
    label, card, alert (component source only, no new packages).

### W3a — Leagues: list, create, switch, join
- **Routes:** `/` (last league or the welcome screen), `/leagues/new`,
  `/join/:code`, and the `/leagues/:leagueID` layout with the league switcher
  and the tab bar. Tabs are placeholders until their slices.
- **Endpoints:** `GET /leagues`, `POST /leagues`, `GET /leagues/{id}`,
  `GET /invites/{code}`, `POST /invites/{code}/join`.
- **Behavior:**
  - The last selected league is remembered in `localStorage`.
  - An invite link opened while signed out returns to `/join/:code` after
    sign-in.
  - An invalid code shows the server's `invalid_invite` message.
- **Done when:** a user creates a league, and a second browser profile joins it
  through the invite link and sees it in the switcher.
- **As built (2026-11-21):**
  - **Create league asks for the league and team names only.** The server's
    10-team defaults apply until W3b adds the settings form to this page.
    After creating, the commissioner lands on the Draft tab, where the
    invite link is.
  - **Joining:** `/join` takes a typed code (any case) and opens
    `/join/:code`, which is also the invite link. It shows the league's
    details, then asks for a team name, as on iOS. It also says when the
    league is full, has started drafting, or already includes the user, and
    shows the server's message for a code that doesn't work. A signed-out
    visitor signs in or creates an account and comes back to the invite.
  - **Invite link card (pulled in from W3b):** the commissioner sees the
    code, the link, and a Copy invite link button on the Draft tab during
    setup, because the "done when" needs a link to share. W3b still adds a
    new code, CPU teams, and starting the draft.
  - **Draft tab during setup** shows status, the teams (with You,
    Commissioner, and CPU badges), open spots, and, for members, "Waiting
    for the commissioner to start the draft," following iOS's
    `LeagueSetupView`. It's titled Standings once the draft is over.
  - **Each league opens on My Team**, as on iOS; the switcher goes there
    too. Other tabs are "coming soon" placeholders.
  - **The remembered league is kept per user** in `localStorage`, so two
    people sharing a browser don't swap leagues. A league that returns 404
    is forgotten.
  - **Layout:** the league switcher and an account menu (Signed in as…,
    Sign out) in the header. The tab bar sits under the header on wide
    screens and along the bottom on phones. Pages outside a league share a
    simple header with the app name and the account menu.
  - **Tests:** 76 Vitest tests, using a new `fakeAPI` test helper with
    handlers keyed by `'METHOD /path'`. Playwright, in all three browsers,
    covers a commissioner creating a league while a friend in a second
    browser session opens the invite link signed out, creates an account,
    joins, and sees the league in the switcher. It also covers a code that
    doesn't work, returning to the last league, and a league address the
    user can't see.
  - **Browser tests found a server bug:** two simultaneous writes could
    deadlock SQLite ("database is locked", a 500 for the user). Fixed in its
    own commit before W3a: transactions run one at a time
    (`System_Architecture.md` §5, design choice 4). The earlier WebKit stalls
    haven't recurred since; three full runs in a row passed with no server
    errors.
  - **Playwright limits, from measured runs** (whole run 34–55 s, typical
    test 4 s, slowest 24 s): 10 s per click, fill, or check, so a stuck step
    fails fast and names it; 30 s per test (the two-person invite test is
    marked slow, getting 90 s); and 2 minutes for the whole run, to raise as
    tests grow.
  - **Bundle size:** the build now warns that the app's script is over
    500 kB. Splitting it so pages load only what they need (lazy routes,
    §1.3) is planned; do it when the bigger tabs arrive.
  - **New shadcn components:** dropdown-menu and badge (component source
    only, no new packages).

### W3b — League settings, CPU teams, start draft
- **Routes:** `more/settings`, and the "setup" state of the Draft tab.
- **Endpoints:** `PATCH /leagues/{id}/settings`, `POST /leagues/{id}/cpu-teams`,
  `POST /leagues/{id}/invite-code`, `POST /leagues/{id}/draft/start`.
- **Behavior:**
  - One form for creating and editing, sharing its fields with
    `/leagues/new`. Server `details` appear next to the form (`invalid_settings`).
  - Read-only for anyone but the commissioner, and once the draft starts.
  - The roster stepper stops at 20 for leagues of 16 teams or fewer. This is a
    UI limit only, as on iOS.
  - Only the commissioner sees and replaces the invite code.
  - Starting a draft with no tournament points to More › Simulation; until
    W10, it shows the message only.
- **Done when:** the commissioner edits settings, fills with CPU teams, and
  starts the draft, and the league's status becomes drafting.
- **As built (2026-11-21):**
  - **One settings form** (`LeagueSettingsFields`) on Create league and More
    › League settings, following the iOS sections and labels (teams and
    rosters, points per stat, scoring with the seed-multiplier worked
    example, draft, rounds and waivers). Members see a read-only summary,
    and so does everyone once the draft starts.
  - **Controls stay in range** instead of the web checking every rule.
    Teams go from 2 to 64 and never below the teams already in. Rosters go
    from the starter count to 20, or 6 above 16 teams. The unlock delay goes
    0–360 in 15-minute steps, and the seed multiplier has its fixed choices.
    A stat value that isn't a number blocks saving. The server checks
    everything and its `details` appear above the form. The ranges, defaults,
    and labels are ported in `src/features/leagues/settings.ts`.
  - **Setup actions for the commissioner:** fill open spots with CPU teams,
    a new invite code, and Start draft with a confirmation ("League settings
    lock and the draft order is set at random"). Starting with no tournament
    shows the server's message and, until W10, points to the iOS app's
    Simulation screen.
  - **The start-draft response** is checked only for `status`; the full
    `DraftResponse` schema and its contract fixture come with the draft room
    (W5).
  - **More tab:** a menu with League settings for now.
  - **Switching leagues resets each tab's page**, so unsaved settings edits
    don't carry over to another league.
  - **Server fix found by these tests:** a transaction could still deadlock
    against a write outside any transaction (a signup during a draft start).
    Decided: retry the transaction, up to 5 tries; writes outside
    transactions stay as they are (`System_Architecture.md` §5, design
    choice 4). This is its own commit before W3b.
  - **Tests:**
    - 97 Vitest tests, with a shared `makeLeague` helper.
    - Playwright: the commissioner creates a 4-team league with custom
      settings, changes a setting, fills with CPU teams, and starts the
      draft, in all three browsers.
    - A one-time setup step (`e2e/global-setup.ts`) loads a fresh
      tournament on the test server before the run.
    - Fixed a race in the W3a invite test: it typed into the sign-in page's
      Username field while the page was switching to sign-up.
  - **New shadcn component:** alert-dialog (component source only, no new
    packages).

### W4 — Live connection
- **FantasyCore:**
  - `LiveRequest` gets an `authenticate` action carrying a `token`. `channel`
    is used only by subscribe and unsubscribe.
  - FantasyCore tests for encoding and decoding it.
- **Server:**
  - Move `LiveController` out of the authenticated group in `routes.swift`.
  - On connect, a valid `Authorization` header logs in immediately, so iOS is
    unchanged.
  - Otherwise, the first message must be `authenticate` within 5 seconds, or
    the connection closes with `policyViolation`.
  - Subscribe before login gets an `error`.
  - Add these cases to `LiveTests`.
  - Update `docs/System_Architecture.md` §4.4–4.5.
- **Web files:**
  - `src/live/LiveConnection.ts`.
  - `src/live/transport.ts`: an interface, so tests can use a fake.
  - `src/live/sequenceTracker.ts`.
  - `src/live/invalidation.ts`: the event-to-query-key table from §6.
  - `src/live/useLiveChannel.ts`: hook used by the league and bracket layouts.
  - A small "Reconnecting…" indicator.
- **Tests:**
  - Sequence tracker cases copied from the iOS tests.
  - Backoff and pausing when the tab is hidden, with fake timers.
  - The invalidation mapping.
  - Server login cases.
- **Done when:**
  - With two windows open, starting the draft in one updates the other
    without a refresh.
  - Stopping and restarting the server shows "Reconnecting…", then reloads
    everything.
  - The iOS app and its UI tests still pass.

- **As built (2026-11-21):**
  - **FantasyCore:** `LiveRequest` gains `.authenticate(token:)`. `channel`
    is optional, and `LiveRequest(action:channel:)` still builds subscribe
    and unsubscribe, so the iOS app is unchanged. The iOS app builds; its
    74 unit tests and both UI tests (accounts, full season, against the
    8081 test server) pass.
  - **Server:** `/ws` moved out of the login-required routes but still reads
    the header.
    - A valid header logs in at once.
    - A header token that doesn't verify is refused at connect (401), as
      before.
    - Without a header, the first message must be `authenticate` within 5
      seconds, or the connection closes (1008).
    - A bad token gets "You've been signed out. Please sign in again." and
      the connection closes.
    - Subscribing first gets "Sign in before following live updates."
    - 5 new `LiveTests`; `System_Architecture.md` §4.4–4.5 updated.
  - **Web, mirroring the iOS `LiveConnection`:**
    - One socket, opened when the first screen listens and closed when none
      do.
    - Backoff of 1, 2, 4, 8, 15, then 30 seconds, starting over after a
      message arrives.
    - Every (re)subscribe or gap tells listeners to resync.
    - `LeagueLayout` follows its league's channel. The bracket and team
      pages will follow `tournament` when they arrive (W6, W9).
  - **Each update reloads only what it changes** (`src/live/invalidation.ts`,
    the §6 table). A resync reloads the whole league.
  - **Live messages are checked with Zod** (`src/api/schemas/live.ts`).
    Unknown event types are skipped, so a newer server can add events.
    Payloads not used yet (picks, bracket games, schools) are accepted
    as-is until their slices.
  - **A hidden tab keeps its connection for 60 seconds,** then pauses and
    resyncs on return. iOS pauses as soon as it goes to the background, but
    browser tabs are switched constantly.
  - **A refused live login** (close 1008) rechecks the saved login over
    REST, which signs out with the usual notice if the token stopped working.
  - **"Reconnecting…"** shows in the league header only after a drop, not on
    the first connect.
  - **Tests:**
    - Web: 117 Vitest tests, using a `FakeTransport`. They cover the iOS
      tracker cases, logging in by first message, subscribe and unsubscribe,
      the backoff steps and cap, pause and resume, a refused login, unreadable
      messages, the invalidation table, and a page test: `draftStarted`
      reloads the league, and a drop shows Reconnecting.
    - Playwright, in three browsers: two windows on one league; starting the
      draft in one switches the other to the draft tab with no refresh.
  - **Server restart, checked once by script** (`Done when`): stopping the
    server shows "Reconnecting…" once it closes connections (about 10 s
    after the stop; Vapor waits that long for open connections before
    shutting down). After the restart, the notice clears within about 1 s
    and the league reloads.
  - **Known:** WebKit tabs closing at the end of a test make the Vite
    preview proxy log `ws proxy error: ECONNRESET`. It's harmless, only in
    the local proxy, and production serves the app from Vapor (W11).
### W5 — Draft room
- **Route:** the Draft tab while drafting.
- **Endpoints:**
  - `GET /leagues/{id}/draft`, `POST …/draft/picks`, `POST …/draft/force-autopick`.
  - `GET /leagues/{id}/players?available=true&fitsTeam=…` with search and
    position filters.
- **Events:** `draftStarted`, `pickMade`, `onTheClock`, `draftComplete`.
- **Behavior:**
  - The on-the-clock card counts down on the device; there are no per-second updates.
  - Draft buttons appear only on the user's turn.
  - A refused pick reloads and shows the server's reason.
  - The commissioner can force an auto-pick.
  - "Up next" comes from a TypeScript port of `Draft.snakeOrder` (§5, option
    2), tested with cases copied from the Swift tests.
  - When the draft completes, the tab moves to Standings (a placeholder until W9).
- **Layout:** desktop shows the on-the-clock card on top, then available
  players, the board, and the user's picks side by side. Phone width uses
  sub-tabs.
- **Tests:**
  - Snake order cases.
  - Component tests for the user's turn and for another team's turn.
  - **Playwright two-user draft:** two humans plus CPU teams, where each user
    sees the other's pick arrive live.
- **Done when:** a full draft against CPU teams completes in the browser.

- **Split while building (2026-11-21), to stop at a clean point:**
  - **W5a, data layer: done.**
    - Zod schemas: `src/api/schemas/draft.ts` (`Position`, `DraftSlot`,
      `DraftPickResponse`, `DraftResponse`, `MakePickRequest`) and
      `src/api/schemas/players.ts` (`SchoolResponse`, `SeasonAverages`,
      `PlayerSummary`, `PlayerListResponse`, `PlayerQuery`).
    - Endpoints in `src/api/endpoints.ts`: `draft`, `startDraft` (now the
      full `DraftResponse`), `makePick`, `forceAutoPick`, and `players`.
    - The live `pickMade` payload is now a checked `DraftPickResponse`.
    - Contract fixtures: `draft-show`, `draft-pick`, `players-available`,
      `players-fits-team`, and `error-not-your-turn`. The server test starts
      a draft between two people (no CPU picks) and sets the draft order in
      the database, so the files are the same every run.
    - `snakeOrder` ported to `src/features/draft/snakeOrder.ts`, tested with
      the Swift `DraftTests` cases.
    - 124 Vitest tests pass.
  - **W5b, the draft room screen: done (2026-11-22).**
    As built:
    - `src/features/draft/DraftRoom.tsx` replaces the placeholder while
      drafting. It has the on-the-clock card (countdown counted on the
      device, or "No timer"; "Your next pick is N picks away"), available
      players (search after typing pauses, position filter, the bench-full
      note, Draft with a "Draft {name}?" confirmation), the board (up next
      from `snakeOrder`, then picks by round), and By team. Desktop shows
      all three side by side; phone width uses sub-tabs.
    - The commissioner has "Auto-pick for {team}" with the iOS confirmation.
    - A refused pick shows the server's reason and reloads.
    - **Two fixes the browser tests found:**
      - Drafted players leave the available list as soon as your pick
        succeeds, not after the reload.
      - Draft buttons hide while the list reloads. In a snake draft you can
        be on the clock again right away, and the old list still had players
        who no longer fit your roster, which the server refused ("Your
        roster has no open spot that player can fill").
    - **Tests:** 136 Vitest tests, including 12 for the draft room. In
      Playwright, two people and two CPU teams draft to the end in three
      browsers, each seeing the other's picks live; the test reads the
      picked name from the dialog, since the list can change under the
      pointer. The full suite passed (39 tests) with no server errors.
  - **Was (kept for reference):** W5b plan before building.
    - **Route:** `DraftTab` (`src/features/leagues/tabs/DraftTab.tsx`)
      shows a placeholder while drafting; replace it with a `DraftRoom`
      under `src/features/draft/`.
    - **Data:**
      - Query `['league', id, 'draft']` with `draft(id)`, and available
        players with `players(id, { available: true, fitsTeam: myTeamID,
        search, position, limit: 50 })` under `['league', id, 'players',
        filters]`.
      - Live updates already reload both (`src/live/invalidation.ts`:
        `pickMade` and `onTheClock` reload the draft and players).
    - **Screen, mirroring the iOS `DraftRoomView`
      (`App/FantasyMadness/FantasyMadness/Draft/`):**
      - On-the-clock card with a countdown to `pickDeadline`, counted on the
        device.
      - Available players with search and a position filter, season
        averages, and projected points.
      - A Draft button on the user's turn (`makePick`). A refused pick shows
        the server's reason and reloads.
      - The board: up next from `snakeOrder`, then every pick.
      - The user's picks.
      - The commissioner's Force auto-pick (`forceAutoPick`).
      - Desktop shows players, board, and picks side by side; phone width
        uses sub-tabs.
    - **Tests:** component tests for the user's turn vs another team's, a
      refused pick, the countdown, and the commissioner's auto-pick. A
      Playwright two-user draft against CPU teams, where each user sees the
      other's pick arrive live. A full draft against CPU teams completes in
      the browser.
    - **Before starting,** read the iOS `DraftRoomView.swift` and
      `DraftRoomModel.swift` for wording and behavior.

### W6a — My Team (view)
- **Routes:** `team`, and `team/:teamID` for other teams.
- **Endpoints:** `GET /leagues/{id}/teams/{teamID}` and `…/rounds`.
- **Events:** `rosterChanged`, `lineupsUnlocked`, `standingsChanged`, `gameStarted`.
- **Behavior:** starters by slot and the bench, with locks, eliminated schools,
  and points by player, including players since dropped.
- **Done when:** after the simulation tips off a game, that game's players show
  as locked without a refresh.
- **As built (2026-11-22): done.**
  - **Built (uncommitted):**
    - `src/api/schemas/teams.ts` (`TournamentRound`, `PlayerReference`,
      `RosterPlayer`, `PlayerContribution`, `TeamDetailResponse`,
      `RoundLineupPlayer`, `TeamRoundResponse`, `TeamRoundsResponse`) and
      endpoints `team` and `teamRounds`.
    - Contract fixtures `team-show` and `team-rounds`, from a new `team()`
      test in `ContractFixtureTests`: a fixed draft order, auto-picks to
      the end, then the First Four played. Identical across runs.
    - `src/features/team/TeamPage.tsx` for `team` and `team/:teamID`:
      starters by slot ("Empty" for an open slot), the bench, a lock icon
      (`role="img"`, named "Locked"), eliminated schools, points for this
      team, dropped players, and points by round. It follows the
      `tournament` live channel. `roundLabels` and `points()` are in
      `src/features/leagues/labels.ts`.
    - 141 Vitest tests pass, including 3 for the team page (one checks that
      a live `gameStarted` shows a lock). Lint and type-check pass.
    - `playwright.config.ts`: the whole-run limit is now 4 minutes (a run
      takes up to 2).
  - **Deferred to the end of the web client (decided 2026-11-22),** for
    analysis then, alongside the planned move to PostgreSQL:
    1. **`e2e/team.spec.ts`, a lock after a tip-off (Chromium only, since
       it moves the shared simulation):** it passes alone and failed once
       in two full runs. Several First Four games share a tip-off time, so
       the test now rosters a player from every school playing at the
       earliest time; check whether the failing run still picked the wrong
       game (look at its screenshot), or whether the lock arrives later
       than 10 s under load.
       - **Fixed for good in W11 (2026-11-29):** it still failed now and
         then under full load. The real cause was on the server: the
         simulation announced a tip-off before moving its clock to it, and
         locks are judged against the clock, so a page that reloaded at once
         still saw players unlocked. The clock now moves first
         (docs/System_Architecture.md §4.1).
       - **Found and fixed in W9 (2026-11-28):** a real bug in the live
         connection, not the test. A screen that started listening after
         the connection opened, but before the server's first reply, was
         never subscribed, so it missed every update. The test is now in
         `e2e/simulation.spec.ts` and passed 12 runs in a row.
    2. **WebKit-wide stall:** in both full runs on 2026-11-22, nearly every
       WebKit test failed with clicks waiting forever for "visible, enabled
       and stable", including untouched pages like sign-up. It's the same
       symptom as the W3a stall, now widespread. Chromium and Firefox pass,
       and the server logs had no errors. Investigate:
       - Run WebKit alone (`npm run e2e -- --project=webkit --workers=1`).
       - Check machine load.
       - Reinstall the browsers (`npm run e2e:install`).
       - Check for a Playwright or WebKit update.
       - **Checked in W11 (2026-11-29): gone.** WebKit passed every test in
         seven full runs. It came back only when the machine was heavily
         loaded (load average over 70), in either test mode, so it follows
         machine load rather than the app (see W11).
  - **Next:** W6b builds on this; W6a is reviewed and committed together with
    it (as separate commits).

### W6b — My Team (lineup editing, drops)
- **Endpoints:** `PUT …/lineup`, `POST …/drop`.
- **Behavior:**
  - Each slot is a `Select` of unlocked players who can play it.
  - Moving a player into a filled slot swaps the two if the other player can
    play the old spot; otherwise it benches him, as `LineupDraft` does on iOS.
  - Which positions can play which slot (`Position.swift`) is ported to
    TypeScript and tested. Everything else in the roster rules is checked by
    the server on Save (§5).
  - Drop has a confirmation and is available only for unlocked players.
- **Done when:**
  - The user edits and saves a lineup.
  - An illegal lineup shows the server's details.
  - A drop updates Players and My Team.
- **As built (2026-11-22): done.**
  - `src/features/team/positions.ts` ports `Position.canFill`, and
    `lineupDraft.ts` ports the iOS `LineupDraft`:
    - Candidates for a slot are unlocked players who can play it.
    - Moving a player swaps with the occupant when he can play the old
      slot; otherwise the occupant goes to the bench.
    - Locked players stay put.
    - Both are tested with their own cases.
  - `LineupEditor.tsx` is on My Team for the owner while the league is in
    progress:
    - Each starter slot has a "Change…" or "Fill…" menu of candidates, plus
      "Move to bench".
    - Save lineup and Discard changes appear once something changes.
    - The server checks the roster rules on save, and its reasons appear
      above.
    - Unlocked players have Drop, with a confirmation explaining the waiver
      wait.
    - A save, a drop, or a live update replaces the draft unless there are
      unsaved changes.
  - `PlayerRow.tsx` was split out of `TeamPage.tsx`, and the endpoints
    `setLineup` and `dropPlayer` were added.
  - **Tests:**
    - 158 Vitest tests pass, including 12 for the lineup rules and 5 for the
      editor.
    - `e2e/lineup.spec.ts` builds a finished draft through the API. It saves
      an illegal lineup and sees the server's reason, discards the change,
      and drops a bench player, who stays gone after a reload.
    - Chromium and Firefox: the full suite passed (29 passed, 1 skipped, no
      server errors). WebKit wasn't run, per the deferral under W6a.

### W7a — Players list and player detail
- **Routes:** `players` (filters in the URL), `players/:playerID`.
- **Endpoints:** `GET /leagues/{id}/players` (`useInfiniteQuery`, 50 per
  page), `GET /leagues/{id}/players/{playerID}`.
- **Behavior:**
  - Filters: free agents, all, or on rosters; position; search; hide eliminated.
  - Sorted best projected first.
  - Player detail shows owner, details, and the tournament game log with
    fantasy points.
- **Done when:** filters survive a refresh and the Back button, and paging
  loads past the first 50.
- **As built (2026-11-22): done.**
  - **Schemas:** `StatLine`, `GameStatus`, `GameLogEntry`, `PlayerTeamPoints`,
    and `PlayerDetailResponse` in `src/api/schemas/players.ts`, plus the
    endpoint `playerDetail`.
  - **Fixture:** a `player-detail` contract fixture from the `team()` test,
    for a player who played in the First Four.
  - **`PlayersPage`:**
    - Filters: Free agents, All, or On rosters; position; Hide eliminated;
      and search, which waits for typing to pause.
    - All filters live in the URL (`show`, `position`, `hideEliminated`,
      `search`), and updates build on the latest URL.
    - 50 players at a time with Load more (`useInfiniteQuery`), and
      "Showing N of total".
    - Each row says who has the player: a team name, "Free agent", or
      "Waiver claim only".
  - **`PlayerDetailPage`:** owner, projections, season averages, the
    tournament game log with stat lines and fantasy points, and points by
    fantasy team.
  - **Tests:**
    - 163 Vitest tests, 4 of them for the players pages.
    - `e2e/players.spec.ts`: filters survive a refresh and Back, and Load
      more reaches 100.
    - Chromium and Firefox: 30 passed, 1 skipped. The only failure was the
      deferred W6a lock test. WebKit wasn't run.

### W7b — Add, add with a drop, claims
- **Endpoints:** `POST …/teams/{teamID}/add`, `POST /leagues/{id}/waiver-claims`,
  and `GET …/players?fitsTeam=…`, which returns `openPositions` once the bench
  is full.
- **Behavior:**
  - Add goes straight into an open spot.
  - With a full roster, a `Dialog` picker asks whom to drop, bench players first.
  - Players in a drop wait show Claim instead of Add (RULES.md §7).
- **Done when:** both kinds of add work, and a claim appears in Waivers (W8),
  or in the API until then.
- **As built (2026-11-22): done.**
  - **Schemas and endpoints:** `src/api/schemas/waivers.ts`
    (`ClaimStatus`, `WaiverClaimResponse`, `AddPlayerRequest`) and the
    endpoints `addPlayer` and `submitClaim`.
  - **Fixture:** a `waiver-claim` contract fixture from the `team()` test.
    The commissioner drops a player, and the friend claims him while
    dropping one of their own.
  - **`Pickup.tsx`:** Add or Claim on each Players row, for free agents
    from schools still in the tournament, once the draft is done.
    - **With an open spot,** Add confirms: "He goes into an open starting
      spot he can play, or the bench."
    - **With a full roster,** a picker lists droppable players, bench first;
      locked players are left out, and if everyone is locked it says so.
    - **Claims** explain the drop wait and show "Claim submitted" with when
      claims are processed.
    - Each pickup reloads the player lists and the team.
  - **Tests:**
    - 169 Vitest tests, 5 of them for pickups.
    - `e2e/pickup.spec.ts`: an add with a drop from a full roster, then a
      claim for a player in a drop wait, checked through the API.
    - Chromium and Firefox: 32 passed, 1 skipped. The only failure was the
      deferred W6a lock test.

### W8 — Waivers
- **Route:** `more/waivers`.
- **Endpoints:** `GET /leagues/{id}/waivers`, `GET/POST …/waiver-claims`,
  `DELETE …/waiver-claims/{claimID}`, `PUT …/waiver-claims/order`.
- **Events:** `waiversProcessed`.
- **Behavior:**
  - Pending claims with Move Up / Move Down, and Cancel with a confirmation.
  - The waiver order and the last batch's results.
- **Done when:** after reordering and a round unlock, the results match the
  claim order.
- **As built (2026-11-28): done.**
  - **Schemas and endpoints:** `WaiversResponse` in
    `src/api/schemas/waivers.ts`, and the endpoints `waivers`,
    `cancelClaim` (204), and `reorderClaims`.
  - **Fixture:** a `waivers-show` contract fixture from the `team()` test,
    taken after the friend's claim.
  - **`more/waivers`** (`WaiversPage.tsx`), linked from the More tab:
    - **My claims,** numbered in the order they'll be tried, with Up and
      Down buttons that save the new order, and Cancel with a confirmation.
      With no claims: "No pending claims. Claim players from the Players
      tab."
    - **The waiver order,** with "(you)" on your team.
    - **The last batch:** its time, and each claim Awarded or Not awarded
      with the server's reason.
    - It reloads after each batch through the live `waiversProcessed`
      update, which is already mapped.
  - **Tests:**
    - 174 Vitest tests, 4 of them for the Waivers page.
    - `e2e/waivers.spec.ts`: drop two players, claim both, reorder in the
      page (the API confirms the new order), and cancel one, which stays
      cancelled after a reload.
    - Chromium and Firefox: 34 passed, 1 skipped. The only failure was the
      deferred W6a lock test.
  - **Deferred with the other simulation-moving browser tests:** checking
    that a round unlock awards claims in the set order. It moves the shared
    simulation; the page tests cover how results display. **Done in W12c**
    (`e2e/simulation.spec.ts`).

### W9 — Bracket and Standings
- **Routes:**
  - `bracket` (`?round=`) and `bracket/games/:gameID`.
  - The Draft tab's "drafted" state (Standings), with team detail.
- **Endpoints:** `GET /tournament`, `GET /tournament/bracket`,
  `GET /leagues/{id}/games/{gameID}`, `GET /leagues/{id}/standings`.
- **Events:** the tournament channel and `standingsChanged`.
- **Bracket:**
  - Seeds, scores, Live and Final, with winners in bold.
  - Follows the current round unless the user picks another.
  - Desktop shows the full bracket tree; phone width shows one round at a time.
  - Box scores are under the league's scoring, with the user's players in bold
    and tagged Starter or Bench.
- **Standings:**
  - Rank, starter points, bench points (the tiebreaker), players alive, and
    projected points left.
  - The user's team is marked.
  - A champion or co-champions banner appears at the end.
  - Team detail shows points by round.
- **Done when:** playing a round updates the bracket and standings live.
- **As built (2026-11-28): done.**
  - **Schemas and endpoints:** `src/api/schemas/tournament.ts`
    (`TournamentResponse`, `BracketGame`, `BracketResponse`,
    `GamePlayerLine`, `GameDetailResponse`) and `standings.ts`
    (`StandingRow`, `StandingsResponse`), plus the endpoints `tournament`,
    `bracket`, `game`, and `standings`. `tournament` isn't on a page yet;
    the Simulation panel (W10) can use it.
  - **Fixtures:** `tournament-show`, `tournament-bracket`, `game-detail`
    (a finished First Four game), and `standings-show`, from the `team()`
    test. They came out the same in two runs.
  - **`bracket`** (`features/bracket/BracketPage.tsx`):
    - Each game shows its tip-off time, Live, or Final; the region before
      the Final Four; and each school's seed, name, and score. The winner
      is in bold and the loser greyed out.
    - **Phone width:** one round at a time, with Previous and Next round
      buttons and "Round N of M". Without `?round=`, it follows the current
      round (the first with a game that isn't final). Picking another round
      sets `?round=`; going back to the current round follows it again.
    - **Wide screens (64rem and up):** the First Four in its own column,
      then the Round of 64 through the championship as a tree with
      connecting lines (`BracketTree.tsx`, drawn with plain styling, no
      library; decided 2026-11-29). Each game has a fixed spot, worked out
      from its region and seeds (`layout.ts`, standard NCAA seed order;
      the regions that meet in the Final Four sit next to each other).
      Spots whose game isn't known yet show "To be decided", so the lines
      always make a full tree. The bracket scrolls sideways inside the
      page.
    - Cached under `['tournament', 'bracket']`, so the existing tournament
      live updates reload it.
  - **`bracket/games/:gameID`** (`GameDetailPage.tsx`): both schools' box
    scores under the league's scoring, best first. The user's players are
    in bold, tagged Starter or Bench. Other players show the fantasy team
    they count for, and players without stats say "No stats yet". Names
    link to player detail. A note explains what bold means, before and
    after tip-off. The Bracket link goes back to the round the user was on.
  - **Standings** (`features/standings/StandingsView.tsx`), the Draft tab
    once the draft is over:
    - A table of rank, team, points, bench, alive, and left. The user's
      row is shaded and tagged "You". Each team links to its team page,
      which already shows points by round.
    - A Champion banner, or Co-Champions (tie), once the tournament ends.
    - Standings now also reload when a roster changes or lineups unlock,
      since players alive and projected points depend on them.
  - **Fixed: missed live updates.** `LiveConnection` subscribed a new
    channel only once the server had sent something. A screen that started
    listening in the moment after the connection opened was never
    subscribed: the bracket, My Team, and game pages could miss every
    update until a reload. It now subscribes as soon as the connection is
    open. A unit test covers it.
  - The unused `PlaceholderTab` was removed; every tab is built.
  - **Tests:**
    - 193 Vitest tests, 14 of them new: the bracket, the tree layout, the
      game page, standings, and the live connection fix.
    - `e2e/bracket.spec.ts`: wide and phone bracket layouts, a game's box
      scores and Back, and the standings linking to My Team.
    - `e2e/simulation.spec.ts` (was `team.spec.ts`) holds every test that
      moves the shared simulation, so they run one after another, Chromium
      only. Its new test plays a First Four game while the standings and
      bracket are open in two tabs. Both update without a refresh: the game
      shows Final and the team's players alive drops.
    - Chromium and Firefox: the full suite passed (38 passed, 2 skipped,
      no failures). WebKit wasn't run.

### W10 — Simulation panel
- **Route:** `more/simulation`, shown only when `GET /admin/sim` succeeds
  (simulation mode).
- **Endpoints:** `GET /admin/sim`, and `POST /admin/sim/start`, `/advance`,
  `/speed`, `/stat-correction`.
- **Behavior:**
  - Tournament status (time, next event, events played).
  - Next Tip-off or Final, End of This Round, forward by hours, and Through
    the Championship (with a confirmation).
  - Clock speed.
  - Loading a tournament; a forced restart asks first.
  - Correcting a box score: pick a player, then a game, then edit.
  - Leagues reload after each step.
- **Done when:** a whole tournament can be played from the browser alone.
- **As built (2026-11-29): done.**
  - **Schemas and endpoints:** `src/api/schemas/simulation.ts`
    (`SimulationStatusResponse` and the request types) and the endpoints
    `simulationStatus`, `startSimulation` (201), `advanceSimulation`,
    `setSimulationSpeed`, and `correctStats` (204). The error code
    `leaguesInProgress` was added.
  - **Fixtures:** `sim-start`, `sim-status`, `sim-speed`, `sim-advance`,
    `error-no-tournament`, and `error-leagues-in-progress`, from a new
    `simulation()` contract test.
  - **Seeds:** the server's own random seeds are 64-bit numbers, and the
    larger ones arrive rounded in a browser. Seed schemas no longer require
    an exact integer (a random seed would otherwise have made
    `GET /tournament` fail), and such a seed shows as "Random (too long to
    show)". When the seed box is left empty, the web page picks its own
    random seed from 1 to 999,999, so it can be shown and reused. Typed
    seeds must be whole numbers a browser holds exactly. The server's own
    random seeds now also run from 1 to 999,999 (decided 2026-11-29), so
    seeds started from the iOS app show too; the "too long" label is only
    for older tournaments.
  - **More › Simulation** (`features/simulation/SimulationPage.tsx`),
    linked only when `GET /admin/sim` answers or says no tournament is
    loaded. Outside simulation mode, the page says the tools aren't turned
    on.
    - **Tournament:** round (or Complete), tournament time, next tip-off
      or final, events played, and seed.
    - **Move time forward:** Next tip-off or final, End of this round,
      Forward N hours (1–48), and Through the championship (asks first),
      plus a clock speed menu. While the clock runs on its own, the status
      reloads every 2 seconds.
    - **Mock tournament:** an optional seed and Load tournament. If a
      league has started, the server's reason appears in a "Restart the
      tournament?" dialog, and "Restart and reset leagues" retries with
      `force` and the same seed.
    - After every step, all cached data reloads, so leagues, teams,
      standings, and the bracket catch up.
  - **Correct a box score** (`more/simulation/correct`,
    `StatCorrectionPage.tsx`), shown once the league's draft is done: find
    a player by name or school, pick a game he played, then edit his six
    stats and save. `?player=` and `?game=` keep the steps, so Back works.
  - **Lazy loading:** both pages download only when opened (6.4 kB and
    4.8 kB). The main bundle is still 675 kB, a W11 item.
  - **Tests:**
    - 208 Vitest tests, 9 of them for the simulation pages.
    - `e2e/full-tournament.spec.ts`: from the browser, finish the First
      Four and the Round of 64, correct a box score (checked through the
      API), play through the championship after confirming, and see the
      champion in the standings. It ends the shared tournament, so it's in
      its own `full-tournament` Playwright project, which runs only after
      the Chromium and Firefox projects finish. Run everything with
      `npm run e2e -- --project=full-tournament`. WebKit isn't one of its
      dependencies while WebKit is on hold, so a run that includes WebKit
      can overlap with it.
    - Five full runs (Chromium, Firefox, then the full tournament): four
      passed all 39 tests. One had a sign-in test time out while the
      computer was very busy (load average around 20); it passed in every
      other run. The "ws proxy error: write EPIPE" lines in the output
      come from the test web server when a page closes with its live
      connection open; they don't fail anything.

### W11 — Full season and production hosting
- **Tests:**
  - The **Playwright full-season flow**, matching the iOS UI test: create,
    load a tournament, CPU teams, draft, add with a drop, First Four, bracket,
    champion.
  - Runs in Chromium, Firefox, and WebKit.
  - `@axe-core/playwright` scans of every main screen.
- **Server (decision 2):**
  - Vapor serves `Web/dist` with `FileMiddleware`.
  - A `GET` that accepts `text/html` and isn't a file returns `index.html`,
    so refreshes on deep links work, including routes that share a prefix
    with the API (§1.3 hosting note).
  - Server tests for the fallback, including that API requests (and API 404s)
    stay JSON.
- **Docs:** a "Web client" section in `docs/System_Architecture.md`, and this
  plan's status set to done.
- **Done when:**
  - `npm run build` followed by `swift run App serve` serves the whole app and
    API from one address.
  - The full-season flow passes in all three browsers.
- **As built (2026-11-29): done.**
  - **Hosting** (`Server/Sources/App/Web/WebApp.swift`,
    docs/System_Architecture.md §4.6): the server serves `Web/dist` (or
    `WEB_ROOT`) when it has been built. Page loads that aren't files get
    `index.html`, even under API prefixes; API answers and API 404s stay
    JSON. Pages get `no-cache` and `frame-ancestors 'none'`; `/assets/` files
    are cached for a year. Five `WebAppTests` cover it. Checked by hand:
    the UI test server (run from `Server/`) serves the app, its files, and
    the API from port 8081.
  - **Browser tests now use the app as the server serves it** (port 8081),
    as it ships; `npm run e2e` builds first, and the setup stops with a plain
    message if the UI test server isn't serving the app (it looks for
    `Web/dist` when it starts). `E2E_PREVIEW=1` brings back Vite's preview
    server.
  - **The WebKit stall follows the machine's load.** It came back in two
    complete runs on 2026-11-29, once through Vite's preview server and once
    served by the server itself: nearly every WebKit test failed with
    "`<html>` intercepts pointer events" (the click lands on the page, not the
    button), and some Chromium tests timed out. The load average was over 70
    then (the iOS Simulator, already open, was busy), against about 20 during
    the runs that passed. Earlier complete runs, in both modes, passed. So
    it's the test machine being overloaded, not the app; run the suite on a
    quiet machine.
  - **Full season** (`e2e/full-season.spec.ts`, replacing W10's
    full-tournament test): from the browser alone, sign up, create a 10-team
    league, load a new tournament (restarting other leagues if asked), fill
    with CPU teams, start the draft, pick once by hand, auto-pick the rest,
    add a free agent with a drop, play the First Four, open a First Four box
    score, correct a player's box score and see it in his game log, play
    through the championship, and see the champion. It runs in Chromium,
    Firefox, and WebKit, one after another, in the `full-season-*`
    projects, after every other test (it resets leagues). Run everything:
    `npm run e2e -- --project=full-season-webkit`. The run limit is now 10
    minutes.
  - **Accessibility** (`e2e/accessibility.spec.ts`, `@axe-core/playwright`
    4.14.1, test-only): WCAG 2.1 A and AA scans of 21 screens in each browser:
    sign in, sign up, home, create, join, setup, settings, draft room, My Team,
    Players, player detail, Standings, Bracket (wide and phone), a game, More,
    Waivers, Simulation, box score correction. One problem found and fixed:
    bracket game links had a hidden name ("A vs B, Round of 64") that
    replaced the card's visible text, so screen readers didn't hear the
    scores and voice control couldn't use what's on screen. The matchup is
    now read first, followed by the card's own text.
  - **Server fix:** the simulation now moves its clock to each step before
    announcing it (the lock bug under W6a).
  - **Players filters fix:** React Router's `setParams(current => …)` hands
    each change the URL as of the last screen update, so two filter changes
    before the next update lost the first (picking All, then a position,
    kept only the position). Each change now builds on the one before it; a
    Vitest test makes three changes at once.
  - **Tests:** 209 Vitest, 129 server tests. **Final check on a quiet
    machine (load average 3–20, 2026-11-29): after the filter fix, three
    complete runs of every project passed all 65 (4 skipped)**, about two
    minutes each. Before it, two of three passed; the third found the
    filter bug. Browser: WebKit is now a
    dependency of the full season too, so one command runs every test. The
    complete run on a moderately busy machine passed all 65 (4 skipped: the
    simulation tests run in Chromium only); two later runs on a heavily
    loaded machine failed widely in WebKit (see above). Before that, three runs of everything but WebKit passed
    all 45, and three WebKit runs passed all 20. The accessibility test's
    time limit is 4 minutes: Firefox ran out of 90 seconds scanning 21
    screens with every browser running.
  - **Docs:** docs/System_Architecture.md §1, §3.1 (web client), §4.1, §4.5,
    §4.6 (hosting), §7, §8; `CLAUDE.md` lists `Web/` and how to check it.
- **Follow-ups (not blocking):**
  - **WebKit draft freeze (rare):** twice in WebKit, partway through the
    two-person draft test, the watching player's page stopped showing new
    picks (one screen at pick #19, the other stuck at #14) while its
    connection stayed open. It didn't happen in the 17 runs after, with or
    without logging, and its cause is unknown. Worth a manual try: two
    Safari windows drafting in one league.
  - ~~The W8 unlock-results browser test~~ and ~~bundle size~~: done in
    W12c.
  - **Before production:** cookie login instead of `localStorage` (§3.3) and
    locking down the simulation routes (§3.4).

### W12 — Match the iOS look, and cleanup
The web client works like the iOS app; W12 makes it look like it, then
tidies up. Source of truth for the look: `App/FantasyMadness/FantasyMadness/Theme/`
(`AppTheme.swift`, `HardwoodFloor.swift`, `PositionBadge.swift`,
`AppearanceView.swift`) and `Views/Shell/MoreView.swift`.

#### W12a — Hardwood theme, position badges, Appearance
- **Two themes, as on iOS,** chosen in More › Appearance and saved on this
  device (`localStorage`); Hardwood is the default.
  - **Hardwood:** a maple floor behind every page (long boards, staggered
    joints, slightly different tones; a darker stain in dark mode), drawn
    with CSS only, so no image download. Basketball orange (`#C2531A`, dark
    `#F08A3E`) is the accent for buttons, links, focus rings, and selected
    tabs. Virginia Tech maroon (`#861F41`, dark `#D7668A`) marks the user's
    own things: "You" in standings, the user's team, their turn to pick, the
    Starter tag. Cards and lists sit on the floor with a solid background so
    text stays readable.
  - **Classic:** today's neutral look, unchanged.
  - Both follow the system's light and dark setting, as now.
- **Position badges** everywhere a position shows (rosters, players, draft
  room, box scores, lineup slots), in the iOS colors, the same in both
  themes: PG and G orange, SG amber (black text), SF and F maroon, PF green,
  C navy. Screen readers hear the full name ("Point guard").
- **Position filter chips** like the iOS `PositionFilterBar` (All, then each
  position, the selected chip filled with its badge color) on Players and in
  the draft room, replacing the position menus.
- **The system font** (San Francisco on Apple devices, the platform font
  elsewhere) instead of the bundled Geist, as on iOS. Removes a download.
- **Done when:** every screen looks right in Hardwood and Classic, light and
  dark, at phone and desktop widths (checked with screenshots); the axe scans
  pass in both themes, including color contrast; all tests pass.
- **As built (2026-11-29):**
  - **Themes** (`src/theme/theme.ts`, `src/index.css`): `<html
    data-theme>`, set before the app first draws from `localStorage`
    (`fantasyMadness.theme`), and kept in step across tabs. Hardwood is the
    default; Classic keeps the old colors. New color tokens: `link`,
    `highlight` (and its text color). Lists, tables, inputs, and menus have
    solid card backgrounds; the header and tab bar are solid too.
  - **The floor** (`src/theme/hardwood-light.svg`, `hardwood-dark.svg`):
    generated from the iOS `HardwoodFloor` numbers (26-pt boards 220 long,
    joints offset `(column × 83) % 220`, the same four tones and seams), as
    a 208 × 440 tile of eight boards. At 3.4 kB each, Vite puts them inside
    the stylesheet, so there's no extra download.
  - **Colors on the floor**, checked against all four board tones (4.5:1 or
    better): muted text `#5C4A36`, links `#8F3A0B` (a darker orange, since
    the button orange `#C2531A` reaches only 3.1 on wood), maroon
    `#861F41`. Dark mode: muted `#CDB89E`, orange `#F08A3E` with black text
    on buttons, and maroon `#E58AA6` (lighter than the iOS `#D7668A`, which
    reaches only 3.7 on dark wood). Axe can't measure text over an image, so
    these were computed by hand.
  - **Maroon marks the user's own things:** the "You" tag and row shading
    in standings, "You" in league setup, the on-the-clock card and its
    "You're on the clock" when it's your turn, and the Starter tag in box
    scores.
  - **Position badges** (`components/PositionBadge.tsx`, colors in
    `theme/positions.ts`) on My Team (slots and bench), the lineup editor,
    Players, the draft room (available players, board, by team), and box
    scores. Screen readers hear the full name. Dark mode keeps the light
    orange for PG and G: the iOS dark orange reaches only 4.3 with white text.
  - **Position chips** (`components/PositionFilter.tsx`) replace the
    position menus on Players (on their own row, above the other filters)
    and in the draft room. Each is named by its visible text and the full
    name ("C, Center") so voice control works; axe caught the first version,
    named only "Center".
  - **Appearance** (`more/appearance`): Hardwood or Classic, and a preview
    of the badges; More shows the current theme.
  - **The system font** replaces Geist (`@fontsource-variable/geist`
    removed), so the font files are gone from the build.
  - **Phone layout:** on My Team, the lineup menu and Drop move to their own
    line at phone width, which had squeezed names and points together.
  - **Tests:** 212 Vitest (3 new for Appearance). The accessibility scans
    now run in three looks (Hardwood light, Hardwood dark, Classic), so a
    complete browser run is 77 tests; two complete runs passed every one (4
    skipped). Screenshots of the main screens in each look were checked by
    hand.

#### W12b — More page like iOS; page layout cleanup
- **More** in the iOS sections: the league (Waivers once the draft is done,
  League settings with a one-line summary, "Your team"), Testing
  (Simulation, on simulation servers), Account (username, Sign out with a
  confirmation), and App (Appearance with the current theme). The account
  menu in the header stays.
- **One page layout:** a shared page header (title, back link, optional
  subtitle) and section headings used by every screen, instead of each page
  repeating its own markup; consistent widths and spacing.
- **Done when:** More matches the iOS sections; pages share the header;
  tests pass.
- **As built (2026-11-29):**
  - **More** (`tabs/MoreTab.tsx`) in the iOS sections: the league's name
    (Waivers once the draft is done, League settings with "10 teams · 13
    players", Your team), Testing (Simulation, on simulation servers only),
    Account (Username, Sign out asking "Sign out of Fantasy Madness?"), and
    App (Appearance with the current theme). The header's account menu
    stays.
  - **Shared pieces:** `components/Page.tsx` (the browser tab title, back
    link, heading, an optional line under it, and a narrow or wide column)
    and `components/ListSection.tsx` (a titled card of rows: `LinkRow`,
    `ValueRow`, `ButtonRow`). Every league screen uses `Page` now: My Team,
    Players (wide), player detail (with its position badge), the draft room
    (wide), league setup, Standings, Bracket (wide on desktop), the game
    page, League settings, Waivers, Appearance, Simulation, and box score
    correction. Headings keep their text and level, so the tests that find
    pages by heading didn't change.
  - **Tests:** 215 Vitest (3 new for More: the sections, what's left out
    before the draft and off simulation servers, and the sign-out
    confirmation). Two complete browser runs passed all 77 (4 skipped).

#### W12c — Cleanup
- **Bundle size:** the main download is 675 kB. Load each tab's screens only
  when opened, and split the shared libraries into their own cached file.
  Goal: under 300 kB for the first screen.
- **The W8 waiver-order browser test:** after reordering claims and a round
  unlock, the results match the order. It moves the simulation, so it joins
  `e2e/simulation.spec.ts`.
- **Leftovers:** unused shadcn theme tokens (sidebar, chart), unused
  components, comments that point at slices still "to come", and the
  `MoreTab` comment about Account "in a later slice".
- **Done when:** the first screen downloads under 300 kB; the waiver-order
  test passes; lint, unit, and complete browser runs pass.
- **As built (2026-11-29):**
  - **Downloads:** every screen now loads when first opened
    (`src/app/routes.tsx`, 15 screens), with the usual "Loading…" while the
    first one arrives (no more browser warning). The libraries sit in their
    own files (`vite.config.ts`): `react` (219 kB), `data` (TanStack Query
    and Zod, 123 kB), and `router` (96 kB). They change far less often than
    the app, so after an app update a returning visitor's browser re-uses
    them and downloads only the app's code.
  - **The 300 kB goal wasn't reachable,** and I'd drop it: React, React
    Router, and Zod alone are about 440 kB, and every screen needs them. The
    first screen (My Team) is now 609 kB (192 kB compressed, which is what
    actually travels), down from 675 kB (207 kB). Going further means
    replacing one of those libraries, which isn't worth it for this app.
  - **The W8 waiver-order test** (`e2e/simulation.spec.ts`, Chromium only):
    two people (not a CPU team, which makes claims of its own) in a league
    with two bench spots. The owner drops both bench players, adds a free
    agent (one bench spot left), claims both back, and moves the second
    claim up in the page. After the round unlocks, the Waivers page shows
    the claim moved up Awarded and the other Not awarded, without a
    refresh. Checked both ways: without the move, the test fails.
  - **Leftovers removed:** the unused shadcn sidebar and chart colors (39
    lines of `index.css`), and a comment promising schemas for live payloads
    the app never needs to read.
  - **Tests:** 215 Vitest. Two complete browser runs passed all 78 (6
    skipped: the three simulation tests run in Chromium only). A run now
    takes about 5 minutes with every browser at once; running tests one at
    a time showed on-demand loading isn't the cause (the same times either
    way), it's the extra accessibility scans running side by side.

## 8. Accessibility

A requirement from the start, as on iOS: buttons that name their player
("Add Landon Hill"), full keyboard navigation (especially the draft room),
visible focus, and automated checks with axe in Playwright.

## 9. Decisions (agreed 2026-11-11)

| Decision | Choice |
| --- | --- |
| Websocket login (§3.1) | First-message `authenticate` action (W4) |
| Hosting / CORS (§3.2) | Same address for app and API: Vite proxy in development, Vapor `FileMiddleware` in production (W11) |
| Token storage (§3.3) | `localStorage` + strict CSP now (W1–W2); `HttpOnly` cookie before production |
| npm dependencies (`CLAUDE.md` asks before adding any) | Approved: React, Vite, TanStack Query, Zod, React Router, Tailwind/Radix (via shadcn/ui), Vitest + React Testing Library, Playwright + `@axe-core/playwright`, ESLint (typescript-eslint, react-hooks, react-refresh), Prettier. Optional later: `dnd-kit` (§1.4) |
