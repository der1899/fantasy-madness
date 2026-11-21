/**
 * Where to go after signing in, from `?next=`. Only paths inside this app are
 * allowed, so a crafted link can't send someone to another site.
 */
export function safeNextPath(next: string | null | undefined): string {
    if (!next || !next.startsWith('/') || next.startsWith('//') || next.startsWith('/\\')) {
        return '/'
    }
    return next
}

/** `/login?next=…` for the page the visitor was trying to open. */
export function signInPath(from: string, page: '/login' | '/signup' = '/login'): string {
    return from === '/' ? page : `${page}?next=${encodeURIComponent(from)}`
}
