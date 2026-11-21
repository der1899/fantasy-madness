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
import './index.css'

const root = document.getElementById('root')
if (!root) {
    throw new Error('index.html is missing the #root element')
}

const tokens = createTokenStore()
const queryClient = createQueryClient()
const session = new Session(tokens, queryClient)
const apiClient = new APIClient({
    getToken: tokens.get,
    onUnauthorized: session.handleUnauthorized,
})
void session.restore(apiClient)
const router = createBrowserRouter(routes)

createRoot(root).render(
    <StrictMode>
        <QueryClientProvider client={queryClient}>
            <ApiProvider client={apiClient}>
                <SessionProvider session={session}>
                    <RouterProvider router={router} />
                </SessionProvider>
            </ApiProvider>
        </QueryClientProvider>
    </StrictMode>,
)
