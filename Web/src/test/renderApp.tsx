import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render } from '@testing-library/react'
import { createMemoryRouter, RouterProvider } from 'react-router'
import { vi } from 'vitest'
import { APIClient } from '@/api/client'
import { ApiProvider } from '@/app/ApiProvider'
import { routes } from '@/app/routes'
import { Session } from '@/auth/session'
import { SessionProvider } from '@/auth/SessionProvider'
import { createTokenStore } from '@/auth/tokenStore'
import { LiveConnection } from '@/live/LiveConnection'
import { LiveProvider } from '@/live/LiveProvider'
import type { LiveTransport } from '@/live/transport'

/** Answers a request the way the server would, or throws to simulate a network failure. */
export type FakeServer = (
    method: string,
    path: string,
    body: unknown,
) => Response | Promise<Response>

export function json(body: unknown, status = 200): Response {
    return new Response(JSON.stringify(body), {
        status,
        headers: { 'Content-Type': 'application/json' },
    })
}

export function serverError(status: number, reason: string, details: string[] = []): Response {
    return json({ error: true, reason, details }, status)
}

/**
 * A fake server from `'METHOD /path'` handlers. Paths match without the query
 * string; anything unlisted is a 404 with the server's usual body.
 */
export function fakeAPI(
    handlers: Record<string, (body: unknown, path: string) => Response | Promise<Response>>,
): FakeServer {
    return (method, path, body) => {
        const handler = handlers[`${method} ${path.split('?')[0]}`]
        return handler
            ? handler(body, path)
            : serverError(404, "We couldn't find what you were looking for.")
    }
}

export const commish = { id: '00000000-0000-0000-0000-000000000001', username: 'commish' }

export function authResponse(user = commish) {
    return { token: 'new-token', expiresAt: '2026-03-17T18:00:00Z', user }
}

/**
 * Renders the whole app (real session, API client, and routes) at `path`,
 * talking to `server` instead of the network.
 */
/** A live transport whose sockets never open, for tests that don't use live updates. */
export const silentTransport: LiveTransport = {
    connect: () => ({ send: () => {}, close: () => {} }),
}

export function renderApp(options: {
    path?: string
    token?: string
    server: FakeServer
    liveTransport?: LiveTransport
}) {
    const storage = new Map<string, string>()
    const tokens = createTokenStore({
        getItem: (key) => storage.get(key) ?? null,
        setItem: (key, value) => void storage.set(key, value),
        removeItem: (key) => void storage.delete(key),
        clear: () => storage.clear(),
        key: () => null,
        length: 0,
    })
    if (options.token) {
        tokens.set(options.token)
    }
    const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const session = new Session(tokens, queryClient)
    const fetch = vi.fn<typeof globalThis.fetch>(async (input, init) => {
        const url = new URL(String(input), 'http://localhost')
        const body: unknown = init?.body ? JSON.parse(String(init.body)) : undefined
        return options.server(init?.method ?? 'GET', url.pathname + url.search, body)
    })
    const client = new APIClient({
        getToken: tokens.get,
        onUnauthorized: session.handleUnauthorized,
        fetch,
    })
    void session.restore(client)
    const live = new LiveConnection({
        transport: options.liveTransport ?? silentTransport,
        url: 'ws://localhost/ws',
        getToken: tokens.get,
    })
    const router = createMemoryRouter(routes, { initialEntries: [options.path ?? '/'] })

    render(
        <QueryClientProvider client={queryClient}>
            <ApiProvider client={client}>
                <SessionProvider session={session}>
                    <LiveProvider connection={live}>
                        <RouterProvider router={router} />
                    </LiveProvider>
                </SessionProvider>
            </ApiProvider>
        </QueryClientProvider>,
    )
    return { session, tokens, fetch, router, client, queryClient, live }
}
