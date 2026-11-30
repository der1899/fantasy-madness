import { useSyncExternalStore } from 'react'

/**
 * The app's look, picked in More › Appearance and saved on this device.
 * Mirrors the iOS `AppTheme`: Hardwood is the basketball court look, Classic
 * the plain look. The page reads it from `<html data-theme>`; the colors live
 * in `src/index.css`.
 */
export type Theme = 'hardwood' | 'classic'

export const themes: { value: Theme; label: string }[] = [
    { value: 'hardwood', label: 'Hardwood' },
    { value: 'classic', label: 'Classic' },
]

const storageKey = 'fantasyMadness.theme'
const listeners = new Set<() => void>()

function stored(): Theme {
    try {
        return localStorage.getItem(storageKey) === 'classic' ? 'classic' : 'hardwood'
    } catch {
        return 'hardwood'
    }
}

let current: Theme = stored()

/** Puts the saved theme on the page. Call once before the app first draws. */
export function applyStoredTheme(): void {
    current = stored()
    document.documentElement.dataset.theme = current
}

export function setTheme(theme: Theme): void {
    try {
        localStorage.setItem(storageKey, theme)
    } catch {
        // Private browsing can refuse; the choice still holds until reload.
    }
    current = theme
    document.documentElement.dataset.theme = theme
    for (const listener of listeners) listener()
}

function subscribe(listener: () => void): () => void {
    listeners.add(listener)
    // Another tab changed it.
    const onStorage = (event: StorageEvent) => {
        if (event.key === storageKey) applyStoredTheme()
        listener()
    }
    window.addEventListener('storage', onStorage)
    return () => {
        listeners.delete(listener)
        window.removeEventListener('storage', onStorage)
    }
}

/** The current theme, updating when it changes here or in another tab. */
export function useTheme(): Theme {
    return useSyncExternalStore(subscribe, () => current)
}
