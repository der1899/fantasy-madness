import { QueryClient } from '@tanstack/react-query'
import { APIClientError } from '@/api/errors'

/**
 * The cache for server data (docs/Web_Client_Plan.md §1.1). Live updates keep
 * it current from W4 on, so data stays fresh for a while; refetching when the
 * window regains focus is the safety net, like iOS reloading on return to
 * the foreground.
 */
export function createQueryClient(): QueryClient {
    return new QueryClient({
        defaultOptions: {
            queries: {
                staleTime: 5 * 60 * 1000,
                refetchOnWindowFocus: true,
                retry: shouldRetry,
            },
            mutations: {
                // Actions are never repeated automatically: the server is
                // authoritative, and a retried pick or drop could apply twice.
                retry: false,
            },
        },
    })
}

/**
 * Retries a failed read only when the server couldn't be reached. An answer
 * from the server (an error, or one the app couldn't read) won't change by
 * asking again.
 */
export function shouldRetry(failureCount: number, error: unknown): boolean {
    return error instanceof APIClientError && error.kind === 'unreachable' && failureCount < 2
}
