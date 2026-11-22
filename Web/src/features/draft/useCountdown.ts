import { useEffect, useState } from 'react'

/**
 * Whole seconds left until `deadline`, counted on the device: the server
 * sends only the deadline, never per-second updates (§4.4).
 */
export function useCountdown(deadline: Date | undefined): number | undefined {
    const [now, setNow] = useState(() => Date.now())
    useEffect(() => {
        if (!deadline) return
        const timer = setInterval(() => setNow(Date.now()), 1000)
        return () => clearInterval(timer)
    }, [deadline])
    if (!deadline) return undefined
    return Math.max(0, Math.ceil((deadline.getTime() - now) / 1000))
}

/** "1:05" for 65 seconds. */
export function formatCountdown(seconds: number): string {
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
}
