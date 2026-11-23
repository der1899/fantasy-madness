import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('the owner changes a lineup, sees why an illegal one is refused, and drops a player', async ({
    page,
}) => {
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'lineup')
    const headers = { Authorization: `Bearer ${token}` }
    const settings = {
        teamCount: 2,
        rosterSize: 7,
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
        data: { name: 'Lineup League', teamName: 'Lineup Crew', settings },
    })
    const league = (await created.json()) as { id: string }
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)
    for (let index = 0; index < 14; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as {
            isComplete: boolean
        }
        if (room.isComplete) break
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
    }

    await page.goto(`/leagues/${league.id}/team`)
    await expect(page.getByRole('heading', { name: 'Starters' })).toBeVisible()

    // An illegal lineup: an empty starting spot with players on the bench
    // isn't allowed, and the server says why.
    await page.getByLabel('Change C starter').selectOption({ label: 'Move to bench' })
    await page.getByRole('button', { name: 'Save lineup' }).click()
    await expect(page.getByRole('alert')).toBeVisible()
    await page.getByRole('button', { name: 'Discard changes' }).click()
    await expect(page.getByRole('button', { name: 'Save lineup' })).toBeHidden()

    // Drop a bench player.
    const benchList = page.getByRole('heading', { name: 'Bench' }).locator('..')
    const dropButton = benchList.getByRole('button', { name: /^Drop / }).first()
    const name = ((await dropButton.getAttribute('aria-label')) ?? '').replace(/^Drop /, '')
    await dropButton.click()
    await page
        .getByRole('alertdialog')
        .getByRole('button', { name: `Drop ${name}` })
        .click()
    await expect(page.getByText(name, { exact: true })).toBeHidden()
    await page.reload()
    await expect(page.getByRole('heading', { name: 'Starters' })).toBeVisible()
    await expect(page.getByText(name, { exact: true })).toBeHidden()
    expect(errors).toEqual([])
})
