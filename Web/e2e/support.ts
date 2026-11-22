import { expect, test, type Page } from '@playwright/test'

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

/**
 * Errors the page logs, such as a Content Security Policy violation. Leaves
 * out the browser's own note for each 4xx answer, which these tests expect.
 */
export function watchConsoleErrors(page: Page): string[] {
    const errors: string[] = []
    page.on('console', (message) => {
        if (message.type() === 'error' && !message.text().startsWith('Failed to load resource')) {
            errors.push(message.text())
        }
    })
    page.on('pageerror', (error) => errors.push(error.message))
    return errors
}

/**
 * Creates an account through the API and signs this page in with it, by
 * saving the token where the app looks for it. Returns the username.
 */
export async function signedInUser(page: Page, prefix = 'web'): Promise<string> {
    return (await signedInAccount(page, prefix)).username
}

/** Like `signedInUser`, also returning the token for API calls in the test. */
export async function signedInAccount(
    page: Page,
    prefix = 'web',
): Promise<{ username: string; token: string }> {
    const username = uniqueUsername(prefix)
    const response = await page.request.post('/auth/signup', { data: { username, password } })
    expect(response.status()).toBe(201)
    const { token } = (await response.json()) as { token: string }
    await page.goto('/login')
    await page.evaluate((saved) => localStorage.setItem('fantasyMadness.token', saved), token)
    return { username, token }
}
