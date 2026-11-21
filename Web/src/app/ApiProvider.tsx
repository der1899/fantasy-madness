import type { ReactNode } from 'react'
import type { APIClient } from '@/api/client'
import { ApiContext } from './apiContext'

/** Makes the API client available to every screen through `useApiClient()`. */
export function ApiProvider({ client, children }: { client: APIClient; children: ReactNode }) {
    return <ApiContext value={client}>{children}</ApiContext>
}
