import { useId, useState, type FormEvent, type ReactNode } from 'react'
import { CenteredPage } from '@/components/CenteredPage'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Alert, AlertTitle } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import {
    Card,
    CardContent,
    CardDescription,
    CardFooter,
    CardHeader,
    CardTitle,
} from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'

export interface Credentials {
    username: string
    password: string
}

interface CredentialsFormProps {
    title: string
    description: string
    submitLabel: string
    pendingLabel: string
    /** `current-password` for sign in, `new-password` for sign up. */
    passwordAutoComplete: 'current-password' | 'new-password'
    usernameHint?: string
    passwordHint?: string
    /** Why the user is here, such as having been signed out. */
    notice?: string
    error?: Error | null
    isPending: boolean
    onSubmit: (credentials: Credentials) => void
    footer: ReactNode
}

/** The sign-in and sign-up form: username, password, and the server's answer. */
export function CredentialsForm(props: CredentialsFormProps) {
    const [username, setUsername] = useState('')
    const [password, setPassword] = useState('')
    const id = useId()
    const usernameHintID = `${id}-username-hint`
    const passwordHintID = `${id}-password-hint`

    function submit(event: FormEvent<HTMLFormElement>) {
        event.preventDefault()
        props.onSubmit({ username: username.trim(), password })
    }

    return (
        <CenteredPage>
            <title>{`${props.title} · Fantasy Madness`}</title>
            <Card>
                <CardHeader>
                    <CardTitle>
                        <h1 className="text-xl">{props.title}</h1>
                    </CardTitle>
                    <CardDescription>{props.description}</CardDescription>
                </CardHeader>
                <form onSubmit={submit} noValidate>
                    <CardContent className="space-y-4">
                        {props.notice && (
                            <Alert role="status">
                                <AlertTitle>{props.notice}</AlertTitle>
                            </Alert>
                        )}
                        {props.error && <ErrorMessage error={props.error} />}
                        <div className="space-y-2">
                            <Label htmlFor={`${id}-username`}>Username</Label>
                            <Input
                                id={`${id}-username`}
                                name="username"
                                autoComplete="username"
                                autoCapitalize="none"
                                spellCheck={false}
                                required
                                value={username}
                                onChange={(event) => setUsername(event.target.value)}
                                aria-describedby={props.usernameHint ? usernameHintID : undefined}
                            />
                            {props.usernameHint && (
                                <p id={usernameHintID} className="text-sm text-muted-foreground">
                                    {props.usernameHint}
                                </p>
                            )}
                        </div>
                        <div className="space-y-2">
                            <Label htmlFor={`${id}-password`}>Password</Label>
                            <Input
                                id={`${id}-password`}
                                name="password"
                                type="password"
                                autoComplete={props.passwordAutoComplete}
                                required
                                value={password}
                                onChange={(event) => setPassword(event.target.value)}
                                aria-describedby={props.passwordHint ? passwordHintID : undefined}
                            />
                            {props.passwordHint && (
                                <p id={passwordHintID} className="text-sm text-muted-foreground">
                                    {props.passwordHint}
                                </p>
                            )}
                        </div>
                    </CardContent>
                    <CardFooter className="mt-6 flex flex-col items-stretch gap-4">
                        <Button type="submit" disabled={props.isPending}>
                            {props.isPending ? props.pendingLabel : props.submitLabel}
                        </Button>
                        <p className="text-center text-sm text-muted-foreground">{props.footer}</p>
                    </CardFooter>
                </form>
            </Card>
        </CenteredPage>
    )
}
