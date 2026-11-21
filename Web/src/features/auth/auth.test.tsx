import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import { authResponse, commish, json, renderApp, serverError } from '@/test/renderApp'

const signedOutNotice = "You've been signed out. Please sign in again."

describe('signing in', () => {
    it('sends signed-out visitors to sign in', async () => {
        renderApp({ server: () => json(commish) })

        expect(await screen.findByRole('heading', { name: 'Sign in' })).toBeInTheDocument()
    })

    it('signs in and returns to the page in ?next=', async () => {
        const { fetch, router } = renderApp({
            path: '/login?next=%2F',
            server: () => json(authResponse()),
        })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Username'), ' commish ')
        await user.type(screen.getByLabelText('Password'), 'password123')
        await user.click(screen.getByRole('button', { name: 'Sign in' }))

        expect(await screen.findByText('commish')).toBeInTheDocument()
        expect(router.state.location.pathname).toBe('/')
        expect(fetch).toHaveBeenCalledWith(
            '/auth/login',
            expect.objectContaining({
                method: 'POST',
                body: JSON.stringify({ username: 'commish', password: 'password123' }),
            }),
        )
    })

    it('shows the server’s reason for a wrong password', async () => {
        const { session } = renderApp({
            path: '/login',
            server: () => serverError(401, 'Invalid username or password.'),
        })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Username'), 'commish')
        await user.type(screen.getByLabelText('Password'), 'wrong-password')
        await user.click(screen.getByRole('button', { name: 'Sign in' }))

        expect(await screen.findByRole('alert')).toHaveTextContent('Invalid username or password.')
        // A wrong password isn't an expired login: nothing to sign out of.
        expect(session.getState()).toEqual({ status: 'signedOut' })
    })

    it('explains when a saved login stopped working, until the user tries again', async () => {
        renderApp({
            token: 'expired',
            server: (_, path) =>
                path === '/me'
                    ? serverError(401, signedOutNotice)
                    : serverError(401, 'Invalid username or password.'),
        })
        const user = userEvent.setup()

        expect(await screen.findByText(signedOutNotice)).toBeVisible()

        await user.type(screen.getByLabelText('Username'), 'commish')
        await user.type(screen.getByLabelText('Password'), 'x')
        await user.click(screen.getByRole('button', { name: 'Sign in' }))

        expect(await screen.findByRole('alert')).toHaveTextContent('Invalid username or password.')
        await waitFor(() => expect(screen.queryByText(signedOutNotice)).not.toBeInTheDocument())
    })
})

describe('creating an account', () => {
    it('shows the rules as hints linked to their fields', async () => {
        renderApp({ path: '/signup', server: () => json(commish) })

        expect(await screen.findByLabelText('Username')).toHaveAccessibleDescription(
            '3–30 letters, numbers, or underscores.',
        )
        expect(screen.getByLabelText('Password')).toHaveAccessibleDescription(
            'At least 8 characters.',
        )
    })

    it('shows the server’s reason when the account can’t be created', async () => {
        renderApp({ path: '/signup', server: () => serverError(409, 'That username is taken.') })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Username'), 'commish')
        await user.type(screen.getByLabelText('Password'), 'password123')
        await user.click(screen.getByRole('button', { name: 'Create account' }))

        expect(await screen.findByRole('alert')).toHaveTextContent('That username is taken.')
    })

    it('signs in with the new account', async () => {
        renderApp({ path: '/signup', server: () => json(authResponse(), 201) })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Username'), 'commish')
        await user.type(screen.getByLabelText('Password'), 'password123')
        await user.click(screen.getByRole('button', { name: 'Create account' }))

        expect(await screen.findByText('commish')).toBeInTheDocument()
    })

    it('keeps ?next= when switching between sign in and create account', async () => {
        renderApp({ path: '/login?next=%2Fjoin%2FABCD2345', server: () => json(commish) })

        expect(await screen.findByRole('link', { name: 'Create an account' })).toHaveAttribute(
            'href',
            '/signup?next=%2Fjoin%2FABCD2345',
        )
    })
})

describe('launch', () => {
    it('stays signed in with a saved token', async () => {
        renderApp({ token: 'saved', server: () => json(commish) })

        expect(await screen.findByText('commish')).toBeInTheDocument()
    })

    it('offers Retry when the server can’t be reached, keeping the login', async () => {
        let reachable = false
        renderApp({
            token: 'saved',
            server: () => {
                if (!reachable) {
                    throw new TypeError('Failed to fetch')
                }
                return json(commish)
            },
        })
        const user = userEvent.setup()

        expect(
            await screen.findByRole('heading', { name: 'Can’t connect right now' }),
        ).toBeVisible()
        expect(screen.getByRole('alert')).toHaveTextContent("Can't reach the server")

        reachable = true
        await user.click(screen.getByRole('button', { name: 'Retry' }))

        expect(await screen.findByText('commish')).toBeInTheDocument()
    })

    it('signs out from the home page', async () => {
        const { tokens } = renderApp({ token: 'saved', server: () => json(commish) })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Sign out' }))

        expect(await screen.findByRole('heading', { name: 'Sign in' })).toBeInTheDocument()
        expect(screen.queryByRole('status')).not.toBeInTheDocument()
        expect(tokens.get()).toBeUndefined()
    })

    it('shows a friendly page for unknown addresses', async () => {
        renderApp({ path: '/nowhere', server: () => json(commish) })

        expect(await screen.findByRole('heading', { name: 'Page not found' })).toBeInTheDocument()
    })
})
