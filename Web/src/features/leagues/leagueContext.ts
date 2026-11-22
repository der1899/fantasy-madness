import { useOutletContext } from 'react-router'
import type { LeagueResponse } from '@/api/schemas/league'

/** What `LeagueLayout` gives its tabs. */
export interface LeagueContext {
    league: LeagueResponse
}

/** The league for a tab inside `/leagues/:leagueID`. */
export function useCurrentLeague(): LeagueResponse {
    return useOutletContext<LeagueContext>().league
}
