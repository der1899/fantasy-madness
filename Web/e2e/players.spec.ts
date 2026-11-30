import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('player filters survive a refresh and the Back button, and paging loads past 50', async ({
    page,
}) => {
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'players')
    const created = await page.request.post('/leagues', {
        headers: { Authorization: `Bearer ${token}` },
        data: { name: 'Scouting League', teamName: 'Scouts' },
    })
    const { id } = (await created.json()) as { id: string }

    await page.goto(`/leagues/${id}/players`)
    await expect(page.getByText(/^Showing 50 of \d+$/)).toBeVisible()

    await page.getByRole('button', { name: 'All', exact: true }).click()
    await page.getByRole('button', { name: 'C, Center' }).click()
    await page.getByLabel('Hide eliminated').click()
    await expect(page.getByLabel('Hide eliminated')).toBeChecked()
    await expect(page).toHaveURL(/show=all/)
    await expect(page).toHaveURL(/position=C/)

    // A refresh keeps the filters.
    await page.reload()
    await expect(page.getByRole('button', { name: 'All', exact: true })).toHaveAttribute(
        'aria-pressed',
        'true',
    )
    await expect(page.getByRole('button', { name: 'C, Center' })).toHaveAttribute(
        'aria-pressed',
        'true',
    )
    await expect(page.getByLabel('Hide eliminated')).toBeChecked()

    // So does opening a player and going Back.
    const first = page.getByRole('list', { name: 'Players' }).getByRole('link').first()
    const name = ((await first.locator('p').first().textContent()) ?? '')
        .replace(/\s+C$/, '')
        .trim()
    await first.click()
    await expect(page.getByRole('heading', { name })).toBeVisible()
    await expect(page.getByRole('heading', { name: 'Tournament games' })).toBeVisible()
    await page.goBack()
    await expect(page.getByRole('button', { name: 'C, Center' })).toHaveAttribute(
        'aria-pressed',
        'true',
    )

    // Paging past the first 50.
    await page.getByRole('button', { name: 'All positions' }).click()
    await expect(page.getByText(/^Showing 50 of \d+$/)).toBeVisible()
    await page.getByRole('button', { name: 'Load more' }).click()
    await expect(page.getByText(/^Showing 100 of \d+$/)).toBeVisible()
    expect(errors).toEqual([])
})
