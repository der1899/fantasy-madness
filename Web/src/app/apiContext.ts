import { createContext, useContext } from 'react'
import type { APIClient } from '@/api/client'

export const ApiContext = createContext<APIClient | undefined>(undefined)

/** The API client for the signed-in session. Tests provide a fake one (§1.5). */
export function useApiClient(): APIClient {
    const client = useContext(ApiContext)
    if (!client) {
        throw new Error('useApiClient must be used inside <ApiProvider>.')
    }
    return client
}
