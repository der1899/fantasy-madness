import AxeBuilder from '@axe-core/playwright'
import { expect, test, type Page } from '@playwright/test'
import { requireTestServer, signedInAccount } from './support.ts'

requireTestServer()

// Automated accessibility checks (docs/Web_Client_Plan.md §8): axe scans
// each main screen for WCAG 2.1 A and AA problems it can detect, such as
// missing labels, low contrast, and broken ARIA. Every screen is scanned in
// each theme (W12a), and in dark mode. Axe can't measure text drawn over the
// Hardwood floor image; those colors were checked by hand against every
// board tone (src/index.css).
const looks = [
    { theme: 'hardwood', colorScheme: 'light' },
    { theme: 'hardwood', colorScheme: 'dark' },
    { theme: 'classic', colorScheme: 'light' },
] as const

/** Scans the page as it is now and expects no problems, listing any it finds. */
async function expectAccessible(page: Page, screen: string) {
    const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'])
        .analyze()
    const problems = results.violations.map(
        (violation) =>
            `${violation.id} (${violation.impact}): ${violation.help}\n` +
            violation.nodes.map((node) => `    ${node.target.join(' ')}`).join('\n'),
    )
    expect(problems, `${screen} has accessibility problems`).toEqual([])
}

const settings = {
    teamCount: 2,
    rosterSize: 5,
    lineupMode: 'strict',
    statValues: { point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1 },
    seedMultiplier: { isEnabled: true, value: 0.25 },
    countsFirstFour: false,
    pickTimer: 0,
    unlockDelayMinutes: 0,
    dropWaitPeriod: 'untilNextBatch',
}

for (const look of looks) {
    test.describe(`${look.theme}, ${look.colorScheme}`, () => {
        test.use({ colorScheme: look.colorScheme })
        test.beforeEach(async ({ page }) => {
            await page.addInitScript((theme) => {
                localStorage.setItem('fantasyMadness.theme', theme)
            }, look.theme)
        })

        test('signed-out screens', async ({ page }) => {
            await page.goto('/login')
            await expect(page.getByRole('button', { name: 'Sign in' })).toBeVisible()
            await expectAccessible(page, 'Sign in')
            await page.goto('/signup')
            await expect(page.getByRole('button', { name: 'Create account' })).toBeVisible()
            await expectAccessible(page, 'Create account')
        })

        test('league screens before, during, and after the draft', async ({ page }) => {
            // Scanning 21 screens one after another can take Firefox minutes when
            // every browser runs at once.
            test.setTimeout(240_000)
            const { token } = await signedInAccount(page, 'axe')
            const headers = { Authorization: `Bearer ${token}` }

            await page.goto('/')
            await expect(page.getByRole('heading', { name: 'No leagues yet' })).toBeVisible()
            await expectAccessible(page, 'Home')
            await page.goto('/leagues/new')
            await expect(page.getByLabel('League name')).toBeVisible()
            await expectAccessible(page, 'Create league')
            await page.goto('/join')
            await expect(page.getByRole('heading', { name: /join/i })).toBeVisible()
            await expectAccessible(page, 'Join')

            const created = await page.request.post('/leagues', {
                headers,
                data: { name: 'Axe League', teamName: 'Axe Crew', settings },
            })
            const league = (await created.json()) as { id: string; teams: { id: string }[] }
            const base = `/leagues/${league.id}`

            // Setup.
            await page.goto(`${base}/draft`)
            await expect(page.getByRole('heading', { name: 'League setup' })).toBeVisible()
            await expectAccessible(page, 'League setup')
            await page.goto(`${base}/more/settings`)
            await expect(page.getByRole('button', { name: 'Save' })).toBeVisible()
            await expectAccessible(page, 'League settings')

            // The draft room.
            await page.request.post(`${base}/cpu-teams`, { headers })
            expect((await page.request.post(`${base}/draft/start`, { headers })).status()).toBe(200)
            await page.goto(`${base}/draft`)
            await expect(page.getByRole('group', { name: 'On the clock' })).toBeVisible()
            await expect(page.getByRole('region', { name: 'Available players' })).toBeVisible()
            await expectAccessible(page, 'Draft room')

            // After the draft.
            for (let index = 0; index < 12; index++) {
                const room = (await (
                    await page.request.get(`${base}/draft`, { headers })
                ).json()) as {
                    isComplete: boolean
                }
                if (room.isComplete) break
                await page.request.post(`${base}/draft/force-autopick`, { headers })
            }
            const screens: [path: string, ready: (page: Page) => Promise<void>, name: string][] = [
                [
                    `${base}/team`,
                    (p) => expect(p.getByRole('heading', { name: 'My Team' })).toBeVisible(),
                    'My Team',
                ],
                [
                    `${base}/players`,
                    (p) => expect(p.getByRole('button', { name: /^Add / }).first()).toBeVisible(),
                    'Players',
                ],
                [`${base}/draft`, (p) => expect(p.getByRole('table')).toBeVisible(), 'Standings'],
                [
                    `${base}/bracket`,
                    (p) => expect(p.getByRole('list', { name: 'Round of 64' })).toBeVisible(),
                    'Bracket',
                ],
                [
                    `${base}/more`,
                    (p) => expect(p.getByRole('link', { name: 'Simulation' })).toBeVisible(),
                    'More',
                ],
                [
                    `${base}/more/waivers`,
                    (p) => expect(p.getByRole('heading', { name: 'Waivers' })).toBeVisible(),
                    'Waivers',
                ],
                [
                    `${base}/more/simulation`,
                    (p) =>
                        expect(
                            p.getByRole('heading', { name: 'Tournament', exact: true }),
                        ).toBeVisible(),
                    'Simulation',
                ],
                [
                    `${base}/more/simulation/correct`,
                    (p) => expect(p.getByRole('list', { name: 'Players' })).toBeVisible(),
                    'Correct a box score',
                ],
            ]
            for (const [path, ready, name] of screens) {
                await page.goto(path)
                await ready(page)
                await expectAccessible(page, name)
            }

            // Detail pages, opened from their lists.
            await page.goto(`${base}/players`)
            await page.locator('main a[href*="/players/"]').first().click()
            await expect(page.getByRole('heading', { name: 'Tournament games' })).toBeVisible()
            await expectAccessible(page, 'Player detail')
            await page.goto(`${base}/bracket`)
            await page.getByRole('list', { name: 'Round of 64' }).getByRole('link').first().click()
            await expect(page.getByText(/^Bold players/)).toBeVisible()
            await expectAccessible(page, 'Game')

            // Phone width: the bracket one round at a time, and the tab bar.
            await page.setViewportSize({ width: 390, height: 844 })
            await page.goto(`${base}/bracket`)
            await expect(page.getByRole('button', { name: 'Next round' })).toBeVisible()
            await expectAccessible(page, 'Bracket on a phone')
            await page.goto(`${base}/draft`)
            await expect(page.getByRole('table')).toBeVisible()
            await expectAccessible(page, 'Standings on a phone')
        })
    })
}
