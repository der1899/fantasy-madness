import type { UserResponse } from '@/api/schemas/auth'
import { useSessionState } from '@/auth/sessionContext'

/** The signed-in user. Only for pages inside `RequireSignedIn`. */
export function useSignedInUser(): UserResponse {
    const state = useSessionState()
    if (state.status !== 'signedIn') {
        throw new Error('useSignedInUser must be used inside <RequireSignedIn>.')
    }
    return state.user
}
