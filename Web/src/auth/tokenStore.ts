/**
 * Holds the login token: in memory, and in `localStorage` so a refresh stays
 * signed in (docs/Web_Client_Plan.md §3.3 and §9; an `HttpOnly` cookie comes
 * before production). If storage isn't available, such as when it's blocked,
 * the token lives in memory for this page only.
 */
export interface TokenStore {
    get(): string | undefined
    set(token: string): void
    clear(): void
}

export const tokenStorageKey = 'fantasyMadness.token'

export function createTokenStore(storage: Storage | undefined = safeLocalStorage()): TokenStore {
    let token = read(storage)

    return {
        get: () => token,
        set(next) {
            token = next
            try {
                storage?.setItem(tokenStorageKey, next)
            } catch {
                // Storage is full or blocked: keep the token in memory only.
            }
        },
        clear() {
            token = undefined
            try {
                storage?.removeItem(tokenStorageKey)
            } catch {
                // Nothing saved to remove.
            }
        },
    }
}

function read(storage: Storage | undefined): string | undefined {
    try {
        return storage?.getItem(tokenStorageKey) ?? undefined
    } catch {
        return undefined
    }
}

function safeLocalStorage(): Storage | undefined {
    try {
        return globalThis.localStorage
    } catch {
        return undefined
    }
}
