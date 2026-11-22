import { useEffect, type ReactNode } from 'react'
import type { LiveConnection } from './LiveConnection'
import { LiveContext } from './liveContext'

/**
 * How long a hidden tab keeps its live connection. Switching tabs briefly
 * keeps it; a tab left in the background lets it go and resyncs on return.
 */
const hiddenGraceMs = 60 * 1000

export function LiveProvider({
    connection,
    children,
}: {
    connection: LiveConnection
    children: ReactNode
}) {
    useEffect(() => {
        let timer: ReturnType<typeof setTimeout> | undefined
        function onVisibilityChange() {
            clearTimeout(timer)
            if (document.visibilityState === 'hidden') {
                timer = setTimeout(() => connection.pause(), hiddenGraceMs)
            } else {
                connection.resume()
            }
        }
        document.addEventListener('visibilitychange', onVisibilityChange)
        return () => {
            clearTimeout(timer)
            document.removeEventListener('visibilitychange', onVisibilityChange)
        }
    }, [connection])

    return <LiveContext value={connection}>{children}</LiveContext>
}
