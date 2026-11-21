import { test } from '@playwright/test'

// The UI test server: Server/scripts/ui-test-server.sh (port 8081, its own
// database). Without it, tests skip, like the iOS UI tests.
const testServer = 'http://localhost:8081'

/** Call at the top of a spec file: skips every test when 8081 isn't running. */
export function requireTestServer() {
    test.beforeAll(async () => {
        const running = await fetch(`${testServer}/health`, { signal: AbortSignal.timeout(2000) })
            .then((response) => response.ok)
            .catch(() => false)
        test.skip(!running, `Start Server/scripts/ui-test-server.sh first (${testServer}).`)
    })
}

/** A new username for each test, so tests never depend on each other. */
export function uniqueUsername(prefix = 'web'): string {
    const suffix = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`
    return `${prefix}_${suffix}`.slice(0, 30)
}

export const password = 'password123'
