/**
 * Runs once before the browser tests: loads a fresh mock tournament on the UI
 * test server, so leagues can start drafts (a draft needs a tournament that
 * hasn't tipped off). `force` also sends leagues earlier runs left drafting
 * back to setup. Done once here, not per test, so tests in different browsers
 * can't reset each other's leagues. Skips when the test server isn't running.
 */
const testServer = 'http://localhost:8081'

export default async function globalSetup() {
    const running = await fetch(`${testServer}/health`, { signal: AbortSignal.timeout(2000) })
        .then((response) => response.ok)
        .catch(() => false)
    if (!running) {
        return
    }
    // By default the tests use the app as the server serves it, which the
    // server picks up only if Web/dist existed when it started.
    if (process.env.E2E_PREVIEW !== '1') {
        const page = await fetch(`${testServer}/`, { headers: { Accept: 'text/html' } })
        if (!(page.headers.get('content-type') ?? '').includes('text/html')) {
            throw new Error(
                'The UI test server isn’t serving the web app. Build it (npm run build in Web/), then restart Server/scripts/ui-test-server.sh. Or set E2E_PREVIEW=1 to use Vite’s preview server instead.',
            )
        }
    }

    const username = `setup_${Date.now().toString(36)}`
    const signup = await fetch(`${testServer}/auth/signup`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ username, password: 'password123' }),
    })
    const { token } = (await signup.json()) as { token: string }
    const start = await fetch(`${testServer}/admin/sim/start`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        body: JSON.stringify({ seed: 2026, force: true }),
    })
    if (!start.ok) {
        throw new Error(`Couldn't load a tournament on the test server: ${await start.text()}`)
    }
}
