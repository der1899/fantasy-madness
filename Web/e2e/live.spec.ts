import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('starting the draft in one window updates another without a refresh', async ({
    page,
    context,
}) => {
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'commish')
    const headers = { Authorization: `Bearer ${token}` }
    const created = await page.request.post('/leagues', {
        headers,
        data: { name: 'Live League', teamName: 'Commish Crew' },
    })
    expect(created.status()).toBe(201)
    const { id } = (await created.json()) as { id: string }
    expect((await page.request.post(`/leagues/${id}/cpu-teams`, { headers })).status()).toBe(200)

    // A second window, signed in the same way, watching the same league.
    const other = await context.newPage()
    const otherErrors = watchConsoleErrors(other)
    await other.goto(`/leagues/${id}/draft`)
    await expect(other.getByRole('heading', { name: 'League setup' })).toBeVisible()

    await page.goto(`/leagues/${id}/draft`)
    await page.getByRole('button', { name: 'Start draft' }).click()
    await page
        .getByRole('alertdialog', { name: 'Start the draft?' })
        .getByRole('button', { name: 'Start draft' })
        .click()
    await expect(page.getByRole('heading', { name: 'Draft' })).toBeVisible()

    // The other window hears it over the live connection.
    await expect(other.getByRole('heading', { name: 'Draft' })).toBeVisible()
    await expect(other.getByRole('heading', { name: 'League setup' })).toBeHidden()

    expect(errors).toEqual([])
    expect(otherErrors).toEqual([])
})
