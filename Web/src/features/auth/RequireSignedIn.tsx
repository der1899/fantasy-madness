import { Navigate, Outlet, useLocation } from 'react-router'
import { useApiClient } from '@/app/apiContext'
import { signInPath } from '@/auth/next'
import { useSession, useSessionState } from '@/auth/sessionContext'
import { CenteredPage } from '@/components/CenteredPage'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Button } from '@/components/ui/button'
import { LoadingScreen } from './LoadingScreen'

/**
 * Layout route for everything that needs a signed-in user. Signed-out
 * visitors go to sign in, then come back here (`?next=`).
 */
export function RequireSignedIn() {
    const client = useApiClient()
    const session = useSession()
    const state = useSessionState()
    const location = useLocation()

    switch (state.status) {
        case 'checking':
            return <LoadingScreen label="Checking your sign-in…" />
        case 'signedOut':
            return <Navigate to={signInPath(location.pathname + location.search)} replace />
        case 'launchFailed':
            return (
                <CenteredPage>
                    <title>Can’t connect · Fantasy Madness</title>
                    <div className="space-y-4">
                        <h1 className="text-xl font-semibold">Can’t connect right now</h1>
                        <ErrorMessage error={new Error(state.message)} />
                        <div className="flex gap-2">
                            <Button onClick={() => void session.restore(client)}>Retry</Button>
                            <Button variant="outline" onClick={() => session.signOut()}>
                                Sign out
                            </Button>
                        </div>
                    </div>
                </CenteredPage>
            )
        case 'signedIn':
            return <Outlet />
    }
}
