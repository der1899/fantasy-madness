import { expect, test } from '@playwright/test'

// The UI test server: Server/scripts/ui-test-server.sh (port 8081, its own
// database). Without it, these tests skip, like the iOS UI tests.
const testServer = 'http://localhost:8081'

test.beforeAll(async () => {
    const running = await fetch(`${testServer}/health`, { signal: AbortSignal.timeout(2000) })
        .then((response) => response.ok)
        .catch(() => false)
    test.skip(!running, `Start Server/scripts/ui-test-server.sh first (${testServer}).`)
})

test('the home page reaches the server through the proxy', async ({ page }) => {
    await page.goto('/')

    await expect(page.getByRole('heading', { name: 'Fantasy Madness' })).toBeVisible()
    await expect(page.getByRole('status')).toHaveText('Server: ok')
})
