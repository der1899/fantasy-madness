import { expect, test, type Page } from '@playwright/test'
import { password, requireTestServer, uniqueUsername, watchConsoleErrors } from './support.ts'

requireTestServer()

// A whole season from the browser alone, matching the iOS UI test
// (`testFullSeason`). It loads a new tournament, which resets every league
// that has started, and plays it to the end, so it runs after every other
// test, one browser at a time (the `full-season-*` projects in
// playwright.config.ts).

/** Loads a new tournament from the Simulation page, confirming the restart if asked. */
async function loadTournament(page: Page) {
    const answer = page.waitForResponse((response) => response.url().endsWith('/admin/sim/start'))
    await page.getByRole('button', { name: /^Load (new )?tournament$/ }).click()
    if ((await answer).status() === 409) {
        // Other tests' leagues have started: they go back to setup.
        const restarted = page.waitForResponse((response) =>
            response.url().endsWith('/admin/sim/start'),
        )
        await page
            .getByRole('alertdialog', { name: 'Restart the tournament?' })
            .getByRole('button', { name: 'Restart and reset leagues' })
            .click()
        expect((await restarted).status()).toBe(201)
    }
    await expect(detail(page, 'Events played')).toHaveText('0')
}

/** The value beside `label` on the Simulation page. */
function detail(page: Page, label: string) {
    return page.locator('dt', { hasText: label }).locator('+ dd')
}

test('a full season, from sign-up to a champion', async ({ page }) => {
    test.setTimeout(240_000)
    const errors = watchConsoleErrors(page)

    // Sign up.
    await page.goto('/signup')
    await page.getByLabel('Username').fill(uniqueUsername('season'))
    await page.getByLabel('Password').fill(password)
    await page.getByRole('button', { name: 'Create account' }).click()
    await expect(page.getByRole('heading', { name: 'No leagues yet' })).toBeVisible()

    // Create a league with the default settings, pick timer off.
    await page.getByRole('link', { name: 'Create league' }).click()
    await page.getByLabel('League name').fill('Season League')
    await page.getByLabel('Your team name').fill('Season Crew')
    await page.getByLabel('Pick timer').selectOption({ label: 'Off' })
    await page.getByRole('button', { name: 'Create league' }).click()
    await expect(page.getByRole('heading', { name: 'League setup' })).toBeVisible()

    // Load a fresh tournament: the draft must happen before it tips off.
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'Simulation' }).click()
    await loadTournament(page)

    // Fill the league with CPU teams and start the draft.
    await page.getByRole('link', { name: 'Draft' }).click()
    await page.getByRole('button', { name: 'Fill open spots with CPU teams' }).click()
    await expect(page.getByText('10 of 10')).toBeVisible()
    await page.getByRole('button', { name: 'Start draft' }).click()
    await page
        .getByRole('alertdialog', { name: 'Start the draft?' })
        .getByRole('button', { name: 'Start draft' })
        .click()

    // CPU teams pick on their own. Our first pick by hand, then auto-picks.
    const available = page.getByRole('region', { name: 'Available players' })
    await expect(page.getByText('You’re on the clock')).toBeVisible()
    await available
        .getByRole('button', { name: /^Draft / })
        .first()
        .click()
    const pickDialog = page.getByRole('alertdialog')
    await pickDialog.getByRole('button', { name: /^Draft / }).click()
    await expect(pickDialog).toBeHidden()
    const standings = page.getByRole('heading', { name: 'Standings' })
    for (let turn = 0; turn < 20 && !(await standings.isVisible()); turn++) {
        // Greyed out while the last auto-pick saves; that one may end the draft.
        const autoPick = page.getByRole('button', { name: /^Auto-pick for /, disabled: false })
        await expect(autoPick.or(standings)).toBeVisible()
        if (await standings.isVisible()) break
        await autoPick.click()
        await page
            .getByRole('alertdialog', { name: 'Auto-pick for the team on the clock?' })
            .getByRole('button', { name: 'Auto-pick' })
            .click()
        await expect(page.getByRole('alertdialog')).toBeHidden()
    }
    await expect(standings).toBeVisible()

    // Pick up a free agent, dropping someone from the full roster.
    await page.getByRole('link', { name: 'Players' }).click()
    const add = page.getByRole('button', { name: /^Add / }).first()
    const added = ((await add.getAttribute('aria-label')) ?? '').replace(/^Add /, '')
    await add.click()
    const dropDialog = page.getByRole('alertdialog')
    await expect(dropDialog).toContainText('Your roster is full. Choose someone to drop.')
    await dropDialog
        .getByRole('button', { name: /^Drop / })
        .first()
        .click()
    await expect(dropDialog).toBeHidden()
    await page.getByRole('link', { name: 'My Team' }).click()
    await expect(page.getByText(added, { exact: true })).toBeVisible()

    // Play the First Four.
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'Simulation' }).click()
    await page.getByRole('button', { name: 'End of this round' }).click()
    await expect(detail(page, 'Round')).toHaveText('Round of 64', { timeout: 60_000 })

    // The bracket shows the First Four finals; open one's box scores.
    await page.getByRole('link', { name: 'Bracket' }).click()
    const firstFour = page.getByRole('list', { name: 'First Four' })
    await expect(firstFour.getByText('Final').first()).toBeVisible()
    await firstFour.getByRole('link').first().click()
    await expect(page.getByText(/\d+ PTS/).first()).toBeVisible()

    // Correct a First Four player's box score; his game log shows it.
    // Names link to player pages.
    const firstPlayer = page.locator('main a[href*="/players/"]').first()
    const playerName = (await firstPlayer.textContent()) ?? ''
    const playerPage = (await firstPlayer.getAttribute('href')) ?? ''
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'Simulation' }).click()
    await page.getByRole('link', { name: 'Correct a box score' }).click()
    await page.getByLabel('Player or school').fill(playerName)
    await page
        .getByRole('list', { name: 'Players' })
        .getByRole('link', { name: new RegExp(playerName) })
        .first()
        .click()
    await page
        .getByRole('list', { name: 'Games' })
        .getByRole('link', { name: /^First Four/ })
        .click()
    await page.getByLabel('Points').fill('77')
    await page.getByRole('button', { name: 'Save box score' }).click()
    await expect(page.getByRole('list', { name: 'Games' })).toBeVisible()
    await page.goto(playerPage)
    await expect(page.getByText(/77 PTS/)).toBeVisible()

    // Play the rest, after confirming; the standings crown a champion.
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'Simulation' }).click()
    await page.getByRole('button', { name: 'Through the championship' }).click()
    await page
        .getByRole('alertdialog')
        .getByRole('button', { name: 'Play through the championship' })
        .click()
    await expect(detail(page, 'Round')).toHaveText('Complete', { timeout: 120_000 })
    await expect(page.getByRole('button', { name: 'Next tip-off or final' })).toHaveCount(0)
    await page.getByRole('link', { name: 'Standings' }).click()
    await expect(page.getByText(/^(Champion|Co-Champions \(tie\))$/)).toBeVisible()
    expect(errors).toEqual([])
})
