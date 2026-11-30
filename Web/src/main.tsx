import { QueryClientProvider } from '@tanstack/react-query'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { createBrowserRouter, RouterProvider } from 'react-router'
import { APIClient } from '@/api/client'
import { ApiProvider } from '@/app/ApiProvider'
import { createQueryClient } from '@/app/queryClient'
import { routes } from '@/app/routes'
import { Session } from '@/auth/session'
import { SessionProvider } from '@/auth/SessionProvider'
import { createTokenStore } from '@/auth/tokenStore'
import { LiveConnection } from '@/live/LiveConnection'
import { LiveProvider } from '@/live/LiveProvider'
import { browserTransport, liveSocketURL } from '@/live/transport'
import { applyStoredTheme } from '@/theme/theme'
import './index.css'

const root = document.getElementById('root')
if (!root) {
    throw new Error('index.html is missing the #root element')
}

applyStoredTheme()

const tokens = createTokenStore()
const queryClient = createQueryClient()
const session = new Session(tokens, queryClient)
const apiClient = new APIClient({
    getToken: tokens.get,
    onUnauthorized: session.handleUnauthorized,
})
void session.restore(apiClient)
const live = new LiveConnection({
    transport: browserTransport,
    url: liveSocketURL(),
    getToken: tokens.get,
    // The server refused the live login: check the token over REST, which
    // signs out with a notice if it no longer works.
    onLoginRejected: () => void session.restore(apiClient),
})
const router = createBrowserRouter(routes)

createRoot(root).render(
    <StrictMode>
        <QueryClientProvider client={queryClient}>
            <ApiProvider client={apiClient}>
                <SessionProvider session={session}>
                    <LiveProvider connection={live}>
                        <RouterProvider router={router} />
                    </LiveProvider>
                </SessionProvider>
            </ApiProvider>
        </QueryClientProvider>
    </StrictMode>,
)
