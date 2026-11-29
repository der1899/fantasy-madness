import type { InvalidateQueryFilters } from '@tanstack/react-query'
import { leagueIDOf, type LiveChannel } from '@/api/schemas/live'
import type { LiveUpdate } from './LiveConnection'

/** Matches cached data under `['league', <any league>, part]`, in every league. */
function inEveryLeague(...parts: string[]): InvalidateQueryFilters {
    return {
        predicate: (query) =>
            query.queryKey[0] === 'league' && parts.includes(String(query.queryKey[2])),
    }
}

/**
 * The cached data each live update makes stale (docs/Web_Client_Plan.md §6).
 * Keys follow §1.1: `['leagues']`, `['league', id]`, and
 * `['league', id, part, …]`; a key also matches everything under it.
 */
export function invalidationsFor(
    channel: LiveChannel,
    update: LiveUpdate,
): InvalidateQueryFilters[] {
    const leagueID = leagueIDOf(channel)

    if (leagueID === undefined) {
        // The tournament channel. Games change locks, eliminations, scores,
        // and box scores in every league.
        if (update.kind === 'resync') {
            return [
                { queryKey: ['tournament'] },
                inEveryLeague('team', 'players', 'standings', 'game'),
            ]
        }
        switch (update.event.type) {
            case 'gameStarted':
                return [{ queryKey: ['tournament'] }, inEveryLeague('team', 'players', 'game')]
            case 'gameFinal':
            case 'teamEliminated':
            case 'statCorrected':
                return [{ queryKey: ['tournament'] }, inEveryLeague('team', 'players', 'game')]
            default:
                return []
        }
    }

    const league = ['league', leagueID]
    if (update.kind === 'resync') {
        return [{ queryKey: league }, { queryKey: ['leagues'] }]
    }
    const event = update.event
    switch (event.type) {
        case 'draftStarted':
        case 'draftComplete':
        case 'leagueReset':
            // The league's status changed, and with it most tabs.
            return [{ queryKey: league }, { queryKey: ['leagues'] }]
        case 'pickMade':
        case 'onTheClock':
            return [{ queryKey: [...league, 'draft'] }, { queryKey: [...league, 'players'] }]
        case 'rosterChanged':
            // Standings count players alive and starters' projected points.
            return [
                { queryKey: [...league, 'team', event.payload.teamID] },
                { queryKey: [...league, 'players'] },
                { queryKey: [...league, 'standings'] },
            ]
        case 'waiversProcessed':
            return [{ queryKey: [...league, 'waivers'] }, { queryKey: [...league, 'players'] }]
        case 'lineupsUnlocked':
            return [
                { queryKey: [...league, 'team'] },
                { queryKey: [...league, 'players'] },
                { queryKey: [...league, 'standings'] },
            ]
        case 'standingsChanged':
            // Also how a league hears it's complete.
            return [{ queryKey: [...league, 'standings'] }, { queryKey: league, exact: true }]
        default:
            return []
    }
}
