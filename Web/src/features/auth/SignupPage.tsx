import { useMutation } from '@tanstack/react-query'
import { Link, Navigate, useSearchParams } from 'react-router'
import { signup } from '@/api/endpoints'
import { minimumPasswordLength, usernameLength } from '@/api/schemas/auth'
import { useApiClient } from '@/app/apiContext'
import { safeNextPath, signInPath } from '@/auth/next'
import { useSession, useSessionState } from '@/auth/sessionContext'
import { CredentialsForm, type Credentials } from './CredentialsForm'

export function SignupPage() {
    const client = useApiClient()
    const session = useSession()
    const state = useSessionState()
    const [params] = useSearchParams()
    const next = safeNextPath(params.get('next'))
    const createAccount = useMutation({
        mutationFn: (credentials: Credentials) => client.send(signup(credentials)),
        onSuccess: (auth) => session.signIn(auth),
    })

    if (state.status === 'signedIn') {
        return <Navigate to={next} replace />
    }

    return (
        <CredentialsForm
            title="Create an account"
            description="Pick a username and password to start playing."
            submitLabel="Create account"
            pendingLabel="Creating account…"
            passwordAutoComplete="new-password"
            usernameHint={`${usernameLength.min}–${usernameLength.max} letters, numbers, or underscores.`}
            passwordHint={`At least ${minimumPasswordLength} characters.`}
            error={createAccount.error}
            isPending={createAccount.isPending}
            onSubmit={(credentials) => createAccount.mutate(credentials)}
            footer={
                <>
                    Already have an account? <Link to={signInPath(next)}>Sign in</Link>
                </>
            }
        />
    )
}
