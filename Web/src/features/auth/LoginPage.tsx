import { useMutation } from '@tanstack/react-query'
import { Link, Navigate, useSearchParams } from 'react-router'
import { login } from '@/api/endpoints'
import { useApiClient } from '@/app/apiContext'
import { safeNextPath, signInPath } from '@/auth/next'
import { useSession, useSessionState } from '@/auth/sessionContext'
import { CredentialsForm, type Credentials } from './CredentialsForm'
import { LoadingScreen } from './LoadingScreen'

export function LoginPage() {
    const client = useApiClient()
    const session = useSession()
    const state = useSessionState()
    const [params] = useSearchParams()
    const next = safeNextPath(params.get('next'))
    const signIn = useMutation({
        mutationFn: (credentials: Credentials) => client.send(login(credentials)),
        onSuccess: (auth) => session.signIn(auth),
    })

    if (state.status === 'signedIn') {
        return <Navigate to={next} replace />
    }
    if (state.status === 'checking') {
        return <LoadingScreen />
    }

    return (
        <CredentialsForm
            title="Sign in"
            description="Welcome back to Fantasy Madness."
            submitLabel="Sign in"
            pendingLabel="Signing in…"
            passwordAutoComplete="current-password"
            // Once they try again, the server's answer replaces the notice.
            notice={state.status === 'signedOut' && signIn.isIdle ? state.notice : undefined}
            error={signIn.error}
            isPending={signIn.isPending}
            onSubmit={(credentials) => signIn.mutate(credentials)}
            footer={
                <>
                    New here? <Link to={signInPath(next, '/signup')}>Create an account</Link>
                </>
            }
        />
    )
}
