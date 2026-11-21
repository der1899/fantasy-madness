import { QueryClient } from '@tanstack/react-query'
import { describe, expect, it } from 'vitest'
import { APIClient } from '@/api/client'
import { commish, json, serverError } from '@/test/renderApp'
import { Session } from './session'
import { createTokenStore } from './tokenStore'

function setUp(token: string | undefined, answer: () => Response | Promise<Response>) {
    const tokens = createTokenStore(undefined)
    if (token) {
        tokens.set(token)
    }
    const queryClient = new QueryClient()
    const session = new Session(tokens, queryClient)
    const client = new APIClient({
        getToken: tokens.get,
        onUnauthorized: session.handleUnauthorized,
        fetch: async () => answer(),
    })
    return { tokens, session, client, queryClient }
}

describe('Session', () => {
    it('starts signed out without a saved token', async () => {
        const { session, client } = setUp(undefined, () => json(commish))

        await session.restore(client)

        expect(session.getState()).toEqual({ status: 'signedOut' })
    })

    it('checks a saved token with GET /me and signs in', async () => {
        const { session, client } = setUp('saved', () => json(commish))
        expect(session.getState()).toEqual({ status: 'checking' })

        await session.restore(client)

        expect(session.getState()).toEqual({ status: 'signedIn', user: commish })
    })

    it('signs out with the server’s notice when the saved token no longer works', async () => {
        const { session, client, tokens } = setUp('expired', () =>
            serverError(401, 'You’ve been signed out. Please sign in again.'),
        )

        await session.restore(client)

        expect(session.getState()).toEqual({
            status: 'signedOut',
            notice: 'You’ve been signed out. Please sign in again.',
        })
        expect(tokens.get()).toBeUndefined()
    })

    it('keeps the token and offers Retry when the server can’t be reached', async () => {
        const { session, client, tokens } = setUp('saved', () => {
            throw new TypeError('Failed to fetch')
        })

        await session.restore(client)

        expect(session.getState()).toMatchObject({ status: 'launchFailed' })
        expect(tokens.get()).toBe('saved')
    })

    it('saves the token on sign-in and clears it and the cache on sign-out', () => {
        const { session, tokens, queryClient } = setUp(undefined, () => json(commish))
        session.signIn({ token: 'fresh', expiresAt: new Date(), user: commish })
        queryClient.setQueryData(['leagues'], [])

        expect(tokens.get()).toBe('fresh')
        expect(session.getState()).toEqual({ status: 'signedIn', user: commish })

        session.signOut()

        expect(tokens.get()).toBeUndefined()
        expect(queryClient.getQueryData(['leagues'])).toBeUndefined()
        expect(session.getState()).toEqual({ status: 'signedOut', notice: undefined })
    })

    it('tells listeners when the state changes', () => {
        const { session } = setUp(undefined, () => json(commish))
        let calls = 0
        const unsubscribe = session.subscribe(() => calls++)

        session.signOut()
        unsubscribe()
        session.signOut()

        expect(calls).toBe(1)
    })
})
