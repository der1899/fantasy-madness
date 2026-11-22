/**
 * The league the user last opened, so `/` returns to it, like the iOS app's
 * remembered league. Kept per user, so two people sharing a browser don't
 * swap leagues.
 */
function key(userID: string): string {
    return `fantasyMadness.selectedLeague.${userID}`
}

export function rememberedLeague(userID: string): string | undefined {
    try {
        return localStorage.getItem(key(userID)) ?? undefined
    } catch {
        return undefined
    }
}

export function rememberLeague(userID: string, leagueID: string): void {
    try {
        localStorage.setItem(key(userID), leagueID)
    } catch {
        // Storage is blocked: `/` opens the first league instead.
    }
}

export function forgetLeague(userID: string): void {
    try {
        localStorage.removeItem(key(userID))
    } catch {
        // Nothing saved to remove.
    }
}
