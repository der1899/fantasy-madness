import { defineConfig, devices } from '@playwright/test'

// End-to-end tests run against the UI test server (Server/scripts/ui-test-server.sh,
// port 8081, its own database), never the everyday server on 8080. Tests skip
// when 8081 isn't listening. Output goes to the repo's git-ignored tmp/ folder.
const port = 5174

export default defineConfig({
    testDir: './e2e',
    outputDir: '../tmp/playwright/results',
    reporter: [['list'], ['html', { outputFolder: '../tmp/playwright/report', open: 'never' }]],
    use: {
        baseURL: `http://localhost:${port}`,
        trace: 'retain-on-failure',
        screenshot: 'only-on-failure',
    },
    projects: [
        { name: 'chromium', use: { ...devices['Desktop Chrome'] } },
        { name: 'firefox', use: { ...devices['Desktop Firefox'] } },
        { name: 'webkit', use: { ...devices['Desktop Safari'] } },
    ],
    webServer: {
        command: `npm run build && npm run preview -- --port ${port} --strictPort`,
        url: `http://localhost:${port}`,
        env: { API_TARGET: 'http://localhost:8081' },
        reuseExistingServer: false,
    },
})
