import { useMutation, useQueryClient } from '@tanstack/react-query'
import type { LeagueResponse } from '@/api/schemas/league'
import { storeLeague } from './queries'

/**
 * A commissioner action whose answer is the updated league (settings, CPU
 * teams, a new invite code): the answer replaces the cached league, as the
 * iOS `LeagueStore` does.
 */
export function useLeagueAction<Input = void>(action: (input: Input) => Promise<LeagueResponse>) {
    const queryClient = useQueryClient()
    return useMutation({
        mutationFn: action,
        onSuccess: (league) => storeLeague(queryClient, league),
    })
}
