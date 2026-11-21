import { useSession, useSessionState } from '@/auth/sessionContext'
import { CenteredPage } from '@/components/CenteredPage'
import { Button } from '@/components/ui/button'

/** Placeholder until the leagues list (slice W3a). */
export function HomePage() {
    const session = useSession()
    const state = useSessionState()
    const username = state.status === 'signedIn' ? state.user.username : ''

    return (
        <CenteredPage>
            <title>Fantasy Madness</title>
            <div className="space-y-4 text-center">
                <h1 className="text-3xl font-bold">Fantasy Madness</h1>
                <p>
                    Signed in as <strong>{username}</strong>
                </p>
                <Button variant="outline" onClick={() => session.signOut()}>
                    Sign out
                </Button>
            </div>
        </CenteredPage>
    )
}
