import { useQuery, useQueryClient, type QueryClient } from '@tanstack/react-query'
import { invitePreview, league, leagues } from '@/api/endpoints'
import type { LeagueResponse } from '@/api/schemas/league'
import { useApiClient } from '@/app/apiContext'

/** Cache keys (docs/Web_Client_Plan.md §1.1). */
export const leagueKeys = {
    all: ['leagues'] as const,
    league: (id: string) => ['league', id] as const,
    invite: (code: string) => ['invite', code] as const,
}

/** The leagues the user has a team in. */
export function useLeagues() {
    const client = useApiClient()
    return useQuery({
        queryKey: leagueKeys.all,
        queryFn: ({ signal }) => client.send(leagues, signal),
    })
}

/** One league. Starts from the leagues list when it's already loaded. */
export function useLeague(id: string) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    return useQuery({
        queryKey: leagueKeys.league(id),
        queryFn: ({ signal }) => client.send(league(id), signal),
        initialData: () =>
            queryClient.getQueryData<LeagueResponse[]>(leagueKeys.all)?.find((l) => l.id === id),
        initialDataUpdatedAt: () => queryClient.getQueryState(leagueKeys.all)?.dataUpdatedAt,
    })
}

export function useInvitePreview(code: string) {
    const client = useApiClient()
    return useQuery({
        queryKey: leagueKeys.invite(code),
        queryFn: ({ signal }) => client.send(invitePreview(code), signal),
        // A code can be replaced at any time; always ask again.
        staleTime: 0,
    })
}

/** After a create or join: the server's answer is the league, and the list changed. */
export function storeLeague(queryClient: QueryClient, saved: LeagueResponse): void {
    queryClient.setQueryData(leagueKeys.league(saved.id), saved)
    void queryClient.invalidateQueries({ queryKey: leagueKeys.all })
}
