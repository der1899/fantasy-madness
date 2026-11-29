import { defineConfig, devices } from '@playwright/test'

// End-to-end tests run against the UI test server (Server/scripts/ui-test-server.sh,
// port 8081, its own database), never the everyday server on 8080. Tests skip
// when 8081 isn't listening. Output goes to the repo's git-ignored tmp/ folder.
const port = 5174
/** The test that ends the tournament; see the `full-tournament` project. */
const finale = /full-tournament\.spec\.ts/

export default defineConfig({
    testDir: './e2e',
    globalSetup: './e2e/global-setup.ts',
    // Limits, from measured runs (2026-11-21: typical test 4 s, slowest 24 s;
    // by W6a the whole run takes up to 2 minutes). A stuck click or a page
    // that never shows what a check expects fails in 10 s, naming the step;
    // under load a page can take over 5 s. The whole run stops at 4 minutes.
    // Raise the run limit as tests grow.
    globalTimeout: 4 * 60 * 1000,
    expect: { timeout: 10 * 1000 },
    outputDir: '../tmp/playwright/results',
    reporter: [['list'], ['html', { outputFolder: '../tmp/playwright/report', open: 'never' }]],
    use: {
        baseURL: `http://localhost:${port}`,
        actionTimeout: 10 * 1000,
        trace: 'retain-on-failure',
        screenshot: 'only-on-failure',
    },
    projects: [
        { name: 'chromium', use: { ...devices['Desktop Chrome'] }, testIgnore: finale },
        { name: 'firefox', use: { ...devices['Desktop Firefox'] }, testIgnore: finale },
        { name: 'webkit', use: { ...devices['Desktop Safari'] }, testIgnore: finale },
        // Plays the shared tournament through the championship, which ends it
        // for every other test, so it runs only after the Chromium and Firefox
        // tests have finished (and is skipped if any failed). WebKit is left
        // out while its tests are on hold (docs/Web_Client_Plan.md W6a); a
        // run that includes WebKit can overlap with it.
        {
            name: 'full-tournament',
            use: { ...devices['Desktop Chrome'] },
            testMatch: finale,
            dependencies: ['chromium', 'firefox'],
        },
    ],
    webServer: {
        command: `npm run build && npm run preview -- --port ${port} --strictPort`,
        url: `http://localhost:${port}`,
        env: { API_TARGET: 'http://localhost:8081' },
        reuseExistingServer: false,
    },
})
