import { useCallback, useSyncExternalStore } from 'react'

/**
 * Whether the window matches a CSS media query, such as
 * `(min-width: 64rem)`, updating as the window resizes. False where the
 * browser can't tell (tests without `matchMedia`).
 */
export function useMediaQuery(query: string): boolean {
    const subscribe = useCallback(
        (onChange: () => void) => {
            if (typeof window.matchMedia !== 'function') return () => undefined
            const list = window.matchMedia(query)
            list.addEventListener('change', onChange)
            return () => {
                list.removeEventListener('change', onChange)
            }
        },
        [query],
    )
    return useSyncExternalStore(
        subscribe,
        () => typeof window.matchMedia === 'function' && window.matchMedia(query).matches,
    )
}
