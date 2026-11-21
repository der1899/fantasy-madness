# Fantasy Madness — Web client

React + TypeScript browser client for the Vapor server. The plan, decisions,
and implementation slices are in `../docs/Web_Client_Plan.md`.

## Setup

Requires Node 26 (`.nvmrc`). From `Web/`:

```sh
npm install
npm run e2e:install   # Playwright browsers, kept in node_modules (PLAYWRIGHT_BROWSERS_PATH=0)
```

## Commands

| Command                           | What it does                                                                                                  |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `npm run dev`                     | App at http://localhost:5173, forwarding API calls to the server on 8080 (`API_TARGET` overrides)             |
| `npm run build`                   | Type-check and build to `dist/`                                                                               |
| `npm run lint`                    | ESLint                                                                                                        |
| `npm run typecheck`               | TypeScript, no output                                                                                         |
| `npm run format` / `format:check` | Prettier                                                                                                      |
| `npm test`                        | Vitest unit and component tests                                                                               |
| `npm run e2e`                     | Playwright against the UI test server on 8081 (`Server/scripts/ui-test-server.sh`); skips if it isn't running |

Start the everyday server for `npm run dev` from `Server/` with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run App serve`.

Playwright output (traces, screenshots, report) goes to the repo's `tmp/playwright/`.

## Contract fixtures

`contract-fixtures/` holds real server responses, written by the server test
`ContractFixtureTests` with IDs, dates, tokens, and invite codes replaced by
stable placeholders. `npm test` checks each one against its Zod schema
(`src/api/contract.test.ts`). After changing a response on the server,
regenerate them from `Server/`:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --filter ContractFixtureTests
```
