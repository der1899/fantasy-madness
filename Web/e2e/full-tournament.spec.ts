import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

// Runs last, on its own (the `full-tournament` project in playwright.config.ts):
// it plays the shared tournament to the end.

test('a whole tournament can be played from the browser alone', async ({ page }) => {
    test.setTimeout(120_000)
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'finale')
    const headers = { Authorization: `Bearer ${token}` }

    // A drafted 2-team league, set up through the API.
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
    const created = await page.request.post('/leagues', {
        headers,
        data: { name: 'Finale League', teamName: 'Finale Crew', settings },
    })
    const league = (await created.json()) as { id: string; teams: { id: string }[] }
    const myTeamID = league.teams[0]?.id ?? ''
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)
    for (let index = 0; index < 12; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as { isComplete: boolean }
        if (room.isComplete) break
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
    }

    // Everything from here happens in the browser.
    await page.goto(`/leagues/${league.id}/more`)
    await page.getByRole('link', { name: 'Simulation' }).click()
    await expect(page.getByRole('heading', { name: 'Simulation' })).toBeVisible()
    const eventsPlayed = page.getByText('Events played').locator('..')

    // Finish the First Four, then the Round of 64.
    for (const round of ['Round of 64', 'Round of 32']) {
        const before = await eventsPlayed.textContent()
        await page.getByRole('button', { name: 'End of this round' }).click()
        // A whole round of games can take a while on the test server.
        await expect(eventsPlayed).not.toHaveText(before ?? '', { timeout: 60_000 })
        await expect(page.getByText(round, { exact: true })).toBeVisible()
    }

    // Correct one of our players' Round of 64 box scores.
    const team = (await (
        await page.request.get(`/leagues/${league.id}/teams/${myTeamID}`, { headers })
    ).json()) as { players: { player: { id: string; name: string } }[] }
    const player = team.players[0]?.player
    expect(player).toBeDefined()
    if (!player) return
    await page.getByRole('link', { name: 'Correct a box score' }).click()
    await page.getByLabel('Player or school').fill(player.name)
    await page
        .getByRole('list', { name: 'Players' })
        .getByRole('link', { name: new RegExp(player.name) })
        .first()
        .click()
    await page
        .getByRole('list', { name: 'Games' })
        .getByRole('link', { name: /Round of 64/ })
        .click()
    await page.getByLabel('Points').fill('77')
    await page.getByRole('button', { name: 'Save box score' }).click()
    await expect(page.getByRole('list', { name: 'Games' })).toBeVisible()
    const detail = (await (
        await page.request.get(`/leagues/${league.id}/players/${player.id}`, { headers })
    ).json()) as { gameLog: { round: string; stats?: { points: number } }[] }
    expect(detail.gameLog.find((game) => game.round === 'roundOf64')?.stats?.points).toBe(77)

    // Play the rest, after confirming.
    await page.getByRole('link', { name: 'Simulation' }).click()
    await page.getByRole('button', { name: 'Through the championship' }).click()
    await page
        .getByRole('alertdialog')
        .getByRole('button', { name: 'Play through the championship' })
        .click()
    await expect(page.getByText('Complete', { exact: true })).toBeVisible({ timeout: 60_000 })
    await expect(page.getByRole('button', { name: 'Next tip-off or final' })).toHaveCount(0)

    // The league is over: the standings name the champion.
    await page.getByRole('link', { name: 'Standings' }).click()
    await expect(page.getByRole('heading', { name: 'Standings' })).toBeVisible()
    await expect(page.getByText(/^(Champion|Co-Champions \(tie\))$/)).toBeVisible()
    expect(errors).toEqual([])
})
