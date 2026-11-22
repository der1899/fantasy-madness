import { expect, test, type Page } from '@playwright/test'
import {
    password,
    requireTestServer,
    signedInAccount,
    uniqueUsername,
    watchConsoleErrors,
} from './support.ts'

requireTestServer()

/** Drafts the best available player after confirming; returns his name once it's on the board. */
async function pickTop(page: Page): Promise<string> {
    // The list can change under the pointer (other teams pick), so take the
    // name from the dialog, which names the player actually clicked.
    await page
        .getByRole('region', { name: 'Available players' })
        .getByRole('button', { name: /^Draft / })
        .first()
        .click()
    const dialog = page.getByRole('alertdialog')
    await expect(dialog).toBeVisible()
    const title = (await dialog.getByRole('heading').textContent()) ?? ''
    const name = title.replace(/^Draft /, '').replace(/\?$/, '')
    await dialog.getByRole('button', { name: `Draft ${name}` }).click()
    // The server's answer is on screen before the next turn starts (the last
    // pick ends the draft, and the tab becomes Standings).
    await expect(
        page
            .getByRole('region', { name: 'Board' })
            .getByText(name)
            .or(page.getByRole('heading', { name: 'Standings' })),
    ).toBeVisible()
    return name
}

/** Whose turn it is, once one page says so; `undefined` once the draft is over. */
async function nextPicker(pages: Page[]): Promise<Page | undefined> {
    let found: Page | 'done' | undefined
    await expect
        .poll(
            async () => {
                for (const candidate of pages) {
                    if (await candidate.getByRole('heading', { name: 'Standings' }).isVisible()) {
                        found = 'done'
                        return true
                    }
                    const onTheClock = candidate.getByText('You’re on the clock')
                    const canPick = candidate
                        .getByRole('region', { name: 'Available players' })
                        .getByRole('button', { name: /^Draft / })
                        .first()
                    if ((await onTheClock.isVisible()) && (await canPick.isVisible())) {
                        found = candidate
                        return true
                    }
                }
                return false
            },
            { timeout: 15_000 },
        )
        .toBe(true)
    return found === 'done' ? undefined : found
}

test('two people draft against CPU teams, each seeing the other’s picks live, to the end', async ({
    page,
    browser,
}) => {
    test.setTimeout(150_000)
    const errors = watchConsoleErrors(page)
    const commish = await signedInAccount(page, 'commish')
    const settings = {
        teamCount: 4,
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
        headers: { Authorization: `Bearer ${commish.token}` },
        data: { name: 'Draft Night', teamName: 'Commish Crew', settings },
    })
    expect(created.status()).toBe(201)
    const league = (await created.json()) as { id: string; inviteCode: string }

    // The friend joins in a separate browser session.
    const friendContext = await browser.newContext()
    const friendPage = await friendContext.newPage()
    const friendErrors = watchConsoleErrors(friendPage)
    const friendSignup = await friendPage.request.post('/auth/signup', {
        data: { username: uniqueUsername('friend'), password },
    })
    const friendToken = ((await friendSignup.json()) as { token: string }).token
    await friendPage.request.post(`/invites/${league.inviteCode}/join`, {
        headers: { Authorization: `Bearer ${friendToken}` },
        data: { teamName: 'Friend’s Five' },
    })
    await friendPage.goto('/login')
    await friendPage.evaluate(
        (saved) => localStorage.setItem('fantasyMadness.token', saved),
        friendToken,
    )

    const headers = { Authorization: `Bearer ${commish.token}` }
    expect((await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })).status()).toBe(
        200,
    )
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)

    await page.goto(`/leagues/${league.id}/draft`)
    await friendPage.goto(`/leagues/${league.id}/draft`)
    await expect(page.getByRole('group', { name: 'On the clock' })).toBeVisible()
    await expect(friendPage.getByRole('group', { name: 'On the clock' })).toBeVisible()

    // 5 rounds × 2 people. Whoever is on the clock picks; the other sees it live.
    let picks = 0
    for (
        let picker = await nextPicker([page, friendPage]);
        picker;
        picker = await nextPicker([page, friendPage])
    ) {
        const watcher = picker === page ? friendPage : page
        const name = await pickTop(picker)
        picks += 1
        if (picks < 10) {
            await expect(
                watcher.getByRole('region', { name: 'Board' }).getByText(name),
            ).toBeVisible()
        }
        expect(picks).toBeLessThanOrEqual(10)
    }
    expect(picks).toBe(10)

    // The draft is over: both screens move on to Standings.
    await expect(page.getByRole('heading', { name: 'Standings' })).toBeVisible({ timeout: 15_000 })
    await expect(friendPage.getByRole('heading', { name: 'Standings' })).toBeVisible({
        timeout: 15_000,
    })
    expect(errors).toEqual([])
    expect(friendErrors).toEqual([])
    await friendContext.close()
})
