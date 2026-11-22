import { useQueryClient } from '@tanstack/react-query'
import { createContext, useContext, useEffect, useSyncExternalStore } from 'react'
import type { LiveChannel } from '@/api/schemas/live'
import { invalidationsFor } from './invalidation'
import type { LiveConnection, LiveState } from './LiveConnection'

export const LiveContext = createContext<LiveConnection | undefined>(undefined)

function useLiveConnection(): LiveConnection {
    const connection = useContext(LiveContext)
    if (!connection) {
        throw new Error('useLiveConnection must be used inside <LiveProvider>.')
    }
    return connection
}

/**
 * Follows `channel` while the calling screen is on screen, reloading the
 * cached data each update makes stale.
 */
export function useLiveChannel(channel: LiveChannel): void {
    const connection = useLiveConnection()
    const queryClient = useQueryClient()
    useEffect(
        () =>
            connection.listen(channel, (update) => {
                for (const filters of invalidationsFor(channel, update)) {
                    void queryClient.invalidateQueries(filters)
                }
            }),
        [connection, queryClient, channel],
    )
}

export function useLiveState(): LiveState {
    const connection = useLiveConnection()
    return useSyncExternalStore(connection.subscribeState, connection.getState)
}
