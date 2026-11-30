import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('the bracket, a game’s box scores, and the standings', async ({ page }) => {
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'bracket')
    const headers = { Authorization: `Bearer ${token}` }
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
        data: { name: 'Bracket League', teamName: 'Bracket Crew', settings },
    })
    const league = (await created.json()) as { id: string }
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    await page.request.post(`/leagues/${league.id}/draft/start`, { headers })
    for (let index = 0; index < 12; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as { isComplete: boolean }
        if (room.isComplete) break
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
    }

    // Wide screens show every round side by side.
    await page.goto(`/leagues/${league.id}/bracket`)
    await expect(page.getByRole('heading', { name: 'Bracket', level: 1 })).toBeVisible()
    await expect(page.getByRole('heading', { name: 'First Four' })).toBeVisible()
    await expect(page.getByRole('heading', { name: 'Round of 64' })).toBeVisible()

    // A game opens with both schools' box scores under this league's scoring.
    const game = page.getByRole('list', { name: 'Round of 64' }).getByRole('link').first()
    // Each game's name starts with its matchup: "A vs B, Round of 64: …".
    const label = (await game.locator('.sr-only').textContent()) ?? ''
    const matchup = label.replace(/, Round of 64: $/, '')
    await game.click()
    await expect(page.getByRole('heading', { name: matchup, level: 1 })).toBeVisible()
    await expect(page.getByText('Bold players are on your roster now.')).toBeVisible()
    await page.getByRole('link', { name: 'Bracket' }).last().click()
    await expect(page.getByRole('heading', { name: 'Round of 64' })).toBeVisible()

    // Phones show one round at a time, with arrows.
    await page.setViewportSize({ width: 390, height: 844 })
    const next = page.getByRole('button', { name: 'Next round' })
    const previous = page.getByRole('button', { name: 'Previous round' })
    await expect(previous.or(next).first()).toBeVisible()
    await page.goto(`/leagues/${league.id}/bracket?round=firstFour`)
    await expect(page.getByRole('heading', { name: 'First Four' })).toBeVisible()
    await expect(previous).toBeDisabled()
    await next.click()
    await expect(page.getByRole('heading', { name: 'Round of 64' })).toBeVisible()
    await page.setViewportSize({ width: 1280, height: 720 })

    // Once drafted, the Draft tab is the standings, with our team marked.
    await page.goto(`/leagues/${league.id}/draft`)
    await expect(page.getByRole('heading', { name: 'Standings' })).toBeVisible()
    const myRow = page.getByRole('row').filter({ hasText: 'You' })
    await expect(myRow.getByRole('link', { name: 'Bracket Crew' })).toBeVisible()
    await myRow.getByRole('link', { name: 'Bracket Crew' }).click()
    await expect(page.getByRole('heading', { name: 'My Team' })).toBeVisible()
    expect(errors).toEqual([])
})
