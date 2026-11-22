import { expect, test, type Page } from '@playwright/test'
import {
    password,
    requireTestServer,
    signedInUser,
    uniqueUsername,
    watchConsoleErrors,
} from './support.ts'

requireTestServer()

async function createLeague(page: Page, name: string, teamName: string) {
    await page.goto('/leagues/new')
    await page.getByLabel('League name').fill(name)
    await page.getByLabel('Your team name').fill(teamName)
    await page.getByRole('button', { name: 'Create league' }).click()
    await expect(page.getByRole('heading', { name: 'League setup' })).toBeVisible()
}

test('a commissioner creates a league and a friend joins through the invite link', async ({
    page,
    browser,
}) => {
    // Two people and three accounts' worth of work; up to 24 s when all three
    // browsers run at once, so it gets triple the usual 30 s.
    test.slow()
    const errors = watchConsoleErrors(page)
    await signedInUser(page, 'commish')
    await page.goto('/')
    await expect(page.getByRole('heading', { name: 'No leagues yet' })).toBeVisible()
    await page.getByRole('link', { name: 'Create league' }).click()
    await page.getByLabel('League name').fill('Office Pool')
    await page.getByLabel('Your team name').fill('Commish Crew')
    await page.getByRole('button', { name: 'Create league' }).click()
    await expect(page.getByRole('heading', { name: 'League setup' })).toBeVisible()
    const link = await page.getByText(/\/join\/[A-Z0-9]{8}$/).textContent()
    expect(link).toBeTruthy()

    // The friend, in a separate browser session, opens the link signed out.
    const friendContext = await browser.newContext()
    const friendPage = await friendContext.newPage()
    const friendErrors = watchConsoleErrors(friendPage)
    await friendPage.goto(link ?? '')
    await expect(friendPage).toHaveURL(/\/login\?next=%2Fjoin%2F/)
    await friendPage.getByRole('link', { name: 'Create an account' }).click()
    // The sign-in page has a Username field too; wait for the switch.
    await expect(friendPage.getByRole('heading', { name: 'Create an account' })).toBeVisible()
    await friendPage.getByLabel('Username').fill(uniqueUsername('friend'))
    await friendPage.getByLabel('Password').fill(password)
    await friendPage.getByRole('button', { name: 'Create account' }).click()

    // Back on the invite after signing up.
    await expect(friendPage.getByRole('heading', { name: 'Office Pool' })).toBeVisible()
    await expect(friendPage.getByText('1 of 10')).toBeVisible()
    await friendPage.getByLabel('Your team name').fill('Friend’s Five')
    await friendPage.getByRole('button', { name: 'Join league' }).click()
    await expect(friendPage.getByRole('heading', { name: 'My Team' })).toBeVisible()

    await friendPage.getByRole('button', { name: 'League: Office Pool. Switch league' }).click()
    await expect(friendPage.getByRole('menuitemradio', { name: 'Office Pool' })).toBeChecked()
    await friendPage.keyboard.press('Escape')
    await friendPage.getByRole('link', { name: 'Draft' }).click()
    await expect(
        friendPage.getByText('Waiting for the commissioner to start the draft.'),
    ).toBeVisible()

    // The commissioner sees the new team.
    await page.reload()
    await expect(page.getByText('2 of 10')).toBeVisible()
    await expect(page.getByText('Friend’s Five')).toBeVisible()

    expect(errors).toEqual([])
    expect(friendErrors).toEqual([])
    await friendContext.close()
})

test('a code that doesn’t work shows the server’s message', async ({ page }) => {
    await signedInUser(page)
    await page.goto('/join')

    await page.getByLabel('Invite code').fill('nope2345')
    await page.getByRole('button', { name: 'Look up' }).click()

    await expect(page).toHaveURL('/join/NOPE2345')
    await expect(page.getByRole('alert')).toHaveText(
        "That invite code isn't valid. Ask the commissioner for a new one.",
    )
})

test('the home page returns to the league opened last', async ({ page }) => {
    await signedInUser(page)
    await createLeague(page, 'First League', 'Team A')
    await createLeague(page, 'Second League', 'Team B')

    await page.getByRole('button', { name: 'League: Second League. Switch league' }).click()
    await page.getByRole('menuitemradio', { name: 'First League' }).click()
    await expect(page.getByRole('heading', { name: 'My Team' })).toBeVisible()

    await page.goto('/')
    await expect(
        page.getByRole('button', { name: 'League: First League. Switch league' }),
    ).toBeVisible()
    await expect(page).toHaveURL(/\/leagues\/[^/]+\/team$/)
})
