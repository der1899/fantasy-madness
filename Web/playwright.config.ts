import { defineConfig, devices } from '@playwright/test'

// End-to-end tests run against the UI test server (Server/scripts/ui-test-server.sh,
// port 8081, its own database), never the everyday server on 8080. Tests skip
// when 8081 isn't listening. Output goes to the repo's git-ignored tmp/ folder.
const port = 5174
// Tests use the built app as the UI test server serves it, from the API's
// address, as it ships (docs/System_Architecture.md §4.6). `npm run e2e`
// builds first. `E2E_PREVIEW=1` uses Vite's preview server instead, which
// serves the build and forwards API calls. On a heavily loaded machine,
// WebKit tests can stall in either mode (docs/Web_Client_Plan.md W11).
const preview = process.env.E2E_PREVIEW === '1'
const baseURL = preview ? `http://localhost:${port}` : 'http://localhost:8081'
/** The test that plays the tournament to the end; see the `full-season-*` projects. */
const finale = /full-season\.spec\.ts/

export default defineConfig({
    testDir: './e2e',
    globalSetup: './e2e/global-setup.ts',
    // Limits, from measured runs (2026-11-21: typical test 4 s, slowest 24 s;
    // by W6a the whole run takes up to 2 minutes). A stuck click or a page
    // that never shows what a check expects fails in 10 s, naming the step;
    // under load a page can take over 5 s. The whole run stops at 10 minutes
    // (W11: Chromium and Firefox take about 2, then the full season about a
    // minute in each browser). Raise the run limit as tests grow.
    globalTimeout: 10 * 60 * 1000,
    expect: { timeout: 10 * 1000 },
    outputDir: '../tmp/playwright/results',
    reporter: [['list'], ['html', { outputFolder: '../tmp/playwright/report', open: 'never' }]],
    use: {
        baseURL,
        actionTimeout: 10 * 1000,
        trace: 'retain-on-failure',
        screenshot: 'only-on-failure',
    },
    projects: [
        { name: 'chromium', use: { ...devices['Desktop Chrome'] }, testIgnore: finale },
        { name: 'firefox', use: { ...devices['Desktop Firefox'] }, testIgnore: finale },
        { name: 'webkit', use: { ...devices['Desktop Safari'] }, testIgnore: finale },
        // The full season loads a new tournament, which resets every
        // started league, and plays it to the end, so it runs only after
        // every other test has finished (and is skipped if any failed), then
        // in one browser at a time.
        // Run everything: `npm run e2e -- --project=full-season-webkit`.
        {
            name: 'full-season-chromium',
            use: { ...devices['Desktop Chrome'] },
            testMatch: finale,
            dependencies: ['chromium', 'firefox', 'webkit'],
        },
        {
            name: 'full-season-firefox',
            use: { ...devices['Desktop Firefox'] },
            testMatch: finale,
            dependencies: ['full-season-chromium'],
        },
        {
            name: 'full-season-webkit',
            use: { ...devices['Desktop Safari'] },
            testMatch: finale,
            dependencies: ['full-season-firefox'],
        },
    ],
    webServer: !preview
        ? undefined
        : {
              command: `npm run build && npm run preview -- --port ${port} --strictPort`,
              url: `http://localhost:${port}`,
              env: { API_TARGET: 'http://localhost:8081' },
              reuseExistingServer: false,
          },
})
