import { QueryClientProvider } from '@tanstack/react-query'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { APIClient } from '@/api/client'
import { ApiProvider } from '@/app/ApiProvider'
import { createQueryClient } from '@/app/queryClient'
import { createTokenStore } from '@/auth/tokenStore'
import './index.css'
import App from './App.tsx'

const root = document.getElementById('root')
if (!root) {
    throw new Error('index.html is missing the #root element')
}

const tokens = createTokenStore()
const queryClient = createQueryClient()
const apiClient = new APIClient({
    getToken: tokens.get,
    // W2 adds the "signed out" notice and the redirect to sign in.
    onUnauthorized: () => {
        tokens.clear()
        queryClient.clear()
    },
})

createRoot(root).render(
    <StrictMode>
        <QueryClientProvider client={queryClient}>
            <ApiProvider client={apiClient}>
                <App />
            </ApiProvider>
        </QueryClientProvider>
    </StrictMode>,
)
