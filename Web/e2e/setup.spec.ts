import { expect, test } from '@playwright/test'
import { requireTestServer, signedInUser, watchConsoleErrors } from './support.ts'

requireTestServer()

test('the commissioner sets up a league, fills it with CPU teams, and starts the draft', async ({
    page,
}) => {
    test.slow()
    const errors = watchConsoleErrors(page)
    await signedInUser(page, 'commish')

    // Create a 4-team league with the pick timer off.
    await page.goto('/leagues/new')
    await page.getByLabel('League name').fill('Setup League')
    await page.getByLabel('Your team name').fill('Commish Crew')
    for (let teams = 10; teams > 4; teams--) {
        await page.getByRole('button', { name: 'Decrease teams' }).click()
    }
    await expect(page.getByRole('group', { name: 'Teams' })).toContainText('4')
    await page.getByLabel('Pick timer').selectOption({ label: 'Off' })
    await page.getByRole('button', { name: 'Create league' }).click()
    await expect(page.getByRole('heading', { name: 'League setup' })).toBeVisible()
    await expect(page.getByText('1 of 4')).toBeVisible()

    // Change a setting.
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'League settings' }).click()
    await page.getByRole('button', { name: 'Increase unlock delay' }).click()
    await page.getByRole('button', { name: 'Save' }).click()
    await expect(page.getByText('Settings saved.')).toBeVisible()
    await page.reload()
    await expect(page.getByRole('group', { name: 'Unlock delay' })).toContainText('15 min')
    await expect(page.getByLabel('Pick timer')).toHaveValue('0')

    // Fill with CPU teams and start the draft.
    await page.getByRole('link', { name: 'Draft' }).click()
    await page.getByRole('button', { name: 'Fill open spots with CPU teams' }).click()
    await expect(page.getByText('4 of 4')).toBeVisible()
    await page.getByRole('button', { name: 'Start draft' }).click()
    await page
        .getByRole('alertdialog', { name: 'Start the draft?' })
        .getByRole('button', { name: 'Start draft' })
        .click()

    await expect(page.getByRole('heading', { name: 'Draft' })).toBeVisible()
    await page.getByRole('link', { name: 'More' }).click()
    await page.getByRole('link', { name: 'League settings' }).click()
    await expect(page.getByText('Settings locked when the draft started.')).toBeVisible()
    expect(errors).toEqual([])
})
