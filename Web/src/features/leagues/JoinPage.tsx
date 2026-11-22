import { useId, useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router'
import { normalizedInviteCode } from '@/api/schemas/invite'
import { SimplePage } from '@/components/SimplePage'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { inviteCodeLength } from './labels'

/** `/join`: type an invite code, then see the league on `/join/:code`. */
export function JoinPage() {
    const navigate = useNavigate()
    const id = useId()
    const [code, setCode] = useState('')
    const normalized = normalizedInviteCode(code)
    const isComplete = normalized.length === inviteCodeLength

    function submit(event: FormEvent<HTMLFormElement>) {
        event.preventDefault()
        if (isComplete) {
            void navigate(`/join/${encodeURIComponent(normalized)}`)
        }
    }

    return (
        <SimplePage title="Join a league">
            <h1 className="text-2xl font-bold">Join a league</h1>
            <form onSubmit={submit} className="space-y-4" noValidate>
                <div className="space-y-2">
                    <Label htmlFor={`${id}-code`}>Invite code</Label>
                    <Input
                        id={`${id}-code`}
                        value={code}
                        onChange={(event) => setCode(event.target.value)}
                        autoCapitalize="characters"
                        autoComplete="off"
                        spellCheck={false}
                        className="font-mono uppercase"
                        aria-describedby={`${id}-hint`}
                    />
                    <p id={`${id}-hint`} className="text-sm text-muted-foreground">
                        Ask the commissioner for the league’s {inviteCodeLength}-character code.
                    </p>
                </div>
                <Button type="submit" disabled={!isComplete}>
                    Look up
                </Button>
            </form>
        </SimplePage>
    )
}
