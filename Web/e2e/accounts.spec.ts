import { expect, test, type Page } from '@playwright/test'
import {
    password,
    requireTestServer,
    signedInUser,
    uniqueUsername,
    watchConsoleErrors,
} from './support.ts'

requireTestServer()

/** Signed in with no leagues yet: the welcome screen, and the account menu names the user. */
async function expectSignedInAs(page: Page, username: string) {
    await expect(page.getByRole('heading', { name: 'No leagues yet' })).toBeVisible()
    await page.getByRole('button', { name: 'Account' }).click()
    await expect(page.getByText(`Signed in as ${username}`)).toBeVisible()
    await page.keyboard.press('Escape')
}

async function fillCredentials(page: Page, username: string, secret: string) {
    await page.getByLabel('Username').fill(username)
    await page.getByLabel('Password').fill(secret)
}

async function createAccount(page: Page, username: string) {
    const response = await page.request.post('/auth/signup', { data: { username, password } })
    expect(response.status()).toBe(201)
}

test('sign-up checks come from the server, then the new account is signed in', async ({ page }) => {
    const errors = watchConsoleErrors(page)
    const username = uniqueUsername()
    await page.goto('/signup')

    await fillCredentials(page, username, 'short')
    await page.getByRole('button', { name: 'Create account' }).click()
    await expect(page.getByRole('alert')).toHaveText('Passwords must be at least 8 characters.')

    await fillCredentials(page, 'no spaces allowed', password)
    await page.getByRole('button', { name: 'Create account' }).click()
    await expect(page.getByRole('alert')).toHaveText(
        'Usernames are 3–30 letters, numbers, or underscores.',
    )

    await fillCredentials(page, username, password)
    await page.getByRole('button', { name: 'Create account' }).click()
    await expectSignedInAs(page, username)
    await expect(page).toHaveURL('/')
    expect(errors).toEqual([])
})

test('a taken username is explained', async ({ page }) => {
    const username = uniqueUsername()
    await createAccount(page, username)
    await page.goto('/signup')

    await fillCredentials(page, username, password)
    await page.getByRole('button', { name: 'Create account' }).click()

    await expect(page.getByRole('alert')).toHaveText('That username is taken.')
})

test('a wrong password is explained, then the right one signs in', async ({ page }) => {
    const username = uniqueUsername()
    await createAccount(page, username)
    await page.goto('/')
    await expect(page).toHaveURL('/login')

    await fillCredentials(page, username, 'not-my-password')
    await page.getByRole('button', { name: 'Sign in' }).click()
    await expect(page.getByRole('alert')).toHaveText('Invalid username or password.')

    await page.getByLabel('Password').fill(password)
    await page.getByRole('button', { name: 'Sign in' }).click()
    await expectSignedInAs(page, username)
})

test('stays signed in after a refresh, and signing out sticks', async ({ page }) => {
    const errors = watchConsoleErrors(page)
    const username = uniqueUsername()
    await createAccount(page, username)
    await page.goto('/login')
    await fillCredentials(page, username, password)
    await page.getByRole('button', { name: 'Sign in' }).click()
    await expectSignedInAs(page, username)

    await page.reload()
    await expectSignedInAs(page, username)

    await page.getByRole('button', { name: 'Account' }).click()
    await page.getByRole('menuitem', { name: 'Sign out' }).click()
    await expect(page.getByRole('heading', { name: 'Sign in' })).toBeVisible()
    await page.reload()
    await expect(page.getByRole('heading', { name: 'Sign in' })).toBeVisible()
    expect(errors).toEqual([])
})

test('a saved login the server no longer accepts signs out with a plain notice', async ({
    page,
}) => {
    await page.goto('/login')
    await page.evaluate(() => localStorage.setItem('fantasyMadness.token', 'not-a-real-token'))

    await page.goto('/')

    await expect(page).toHaveURL('/login')
    await expect(page.getByText("You've been signed out. Please sign in again.")).toBeVisible()
    expect(await page.evaluate(() => localStorage.getItem('fantasyMadness.token'))).toBeNull()
})

test('a refresh on an unknown address shows the app’s own page', async ({ page }) => {
    await page.goto('/no-such-page')

    await expect(page.getByRole('heading', { name: 'Page not found' })).toBeVisible()
})

test('a league address the user can’t see gets a plain message', async ({ page }) => {
    await signedInUser(page)
    // Shares the /leagues prefix with the API, so this also checks the proxy
    // serves the page rather than the API's answer.
    await page.goto('/leagues/not-a-league/team')

    await expect(page.getByRole('heading', { name: 'We couldn’t find that league' })).toBeVisible()
    await expect(page.getByRole('alert')).toHaveText('League not found.')
})
