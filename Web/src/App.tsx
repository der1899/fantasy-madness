import { useEffect, useState } from 'react'

type ServerStatus = 'checking' | 'ok' | 'unreachable'

const statusLabels: Record<ServerStatus, string> = {
    checking: 'checking…',
    ok: 'ok',
    unreachable: 'unreachable',
}

/**
 * Placeholder home page for slice W0 (docs/Web_Client_Plan.md §7). Checks that
 * the Vapor server answers `GET /health` through the development proxy.
 */
export default function App() {
    const [status, setStatus] = useState<ServerStatus>('checking')

    useEffect(() => {
        const controller = new AbortController()
        fetch('/health', { signal: controller.signal })
            .then(async (response) => {
                const body = await response.text()
                setStatus(response.ok && body.trim() === 'ok' ? 'ok' : 'unreachable')
            })
            .catch(() => {
                if (!controller.signal.aborted) {
                    setStatus('unreachable')
                }
            })
        return () => controller.abort()
    }, [])

    return (
        <main className="grid min-h-screen place-items-center p-6">
            <div className="space-y-2 text-center">
                <h1 className="text-3xl font-bold">Fantasy Madness</h1>
                <p role="status" className="text-muted-foreground">
                    Server: {statusLabels[status]}
                </p>
            </div>
        </main>
    )
}
