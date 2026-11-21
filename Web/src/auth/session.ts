import type { QueryClient } from '@tanstack/react-query'
import type { APIClient } from '@/api/client'
import { me } from '@/api/endpoints'
import { APIClientError } from '@/api/errors'
import type { AuthResponse, UserResponse } from '@/api/schemas/auth'
import type { TokenStore } from './tokenStore'

/**
 * Sign-in state, matching the iOS `Session` (docs/System_Architecture.md §3):
 * at launch a saved token is checked with `GET /me`. A 401 anywhere while
 * signed in signs out with a notice; any other launch failure keeps the token
 * and offers Retry.
 */
export type SessionState =
    /** Checking a saved token with the server. */
    | { status: 'checking' }
    | { status: 'signedIn'; user: UserResponse }
    /** `notice` explains why, when the server signed the user out. */
    | { status: 'signedOut'; notice?: string }
    /** The saved token couldn't be checked; it's kept for Retry. */
    | { status: 'launchFailed'; message: string }

export class Session {
    private state: SessionState
    private readonly listeners = new Set<() => void>()
    private readonly tokens: TokenStore
    private readonly queryClient: QueryClient

    constructor(tokens: TokenStore, queryClient: QueryClient) {
        this.tokens = tokens
        this.queryClient = queryClient
        this.state = tokens.get() ? { status: 'checking' } : { status: 'signedOut' }
    }

    // For useSyncExternalStore: stable references.
    readonly getState = (): SessionState => this.state
    readonly subscribe = (listener: () => void): (() => void) => {
        this.listeners.add(listener)
        return () => this.listeners.delete(listener)
    }

    /** Checks the saved token, if any. Call once at launch, and for Retry. */
    async restore(client: APIClient): Promise<void> {
        if (!this.tokens.get()) {
            this.setState({ status: 'signedOut' })
            return
        }
        this.setState({ status: 'checking' })
        try {
            const user = await client.send(me)
            this.setState({ status: 'signedIn', user })
        } catch (error) {
            // A 401 already signed out through `handleUnauthorized`.
            if (error instanceof APIClientError && error.kind === 'unauthorized') {
                return
            }
            const message =
                error instanceof APIClientError
                    ? error.message
                    : 'Something went wrong. Please try again.'
            this.setState({ status: 'launchFailed', message })
        }
    }

    signIn(auth: AuthResponse): void {
        this.queryClient.clear()
        this.tokens.set(auth.token)
        this.setState({ status: 'signedIn', user: auth.user })
    }

    signOut(notice?: string): void {
        this.tokens.clear()
        this.queryClient.clear()
        this.setState({ status: 'signedOut', notice })
    }

    /** The API client's `onUnauthorized`: the token stopped working. */
    readonly handleUnauthorized = (error: APIClientError): void => {
        this.signOut(error.message)
    }

    private setState(state: SessionState): void {
        this.state = state
        for (const listener of this.listeners) {
            listener()
        }
    }
}
