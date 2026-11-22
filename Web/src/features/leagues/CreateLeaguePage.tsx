import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useId, useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router'
import { createLeague } from '@/api/endpoints'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { SimplePage } from '@/components/SimplePage'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { storeLeague } from './queries'

/**
 * A new league with the user as commissioner (RULES.md §1). It starts with
 * the server's settings for 10 teams; the settings form comes in slice W3b.
 */
export function CreateLeaguePage() {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const navigate = useNavigate()
    const id = useId()
    const [name, setName] = useState('')
    const [teamName, setTeamName] = useState('')
    const create = useMutation({
        mutationFn: () =>
            client.send(createLeague({ name: name.trim(), teamName: teamName.trim() })),
        onSuccess: (league) => {
            storeLeague(queryClient, league)
            // The Draft tab holds the invite link while the league fills up.
            void navigate(`/leagues/${league.id}/draft`)
        },
    })
    const canCreate = name.trim() !== '' && teamName.trim() !== '' && !create.isPending

    function submit(event: FormEvent<HTMLFormElement>) {
        event.preventDefault()
        if (canCreate) {
            create.mutate()
        }
    }

    return (
        <SimplePage title="New league">
            <h1 className="text-2xl font-bold">New league</h1>
            <form onSubmit={submit} className="space-y-4" noValidate>
                {create.error && <ErrorMessage error={create.error} />}
                <div className="space-y-2">
                    <Label htmlFor={`${id}-name`}>League name</Label>
                    <Input
                        id={`${id}-name`}
                        value={name}
                        onChange={(event) => setName(event.target.value)}
                    />
                </div>
                <div className="space-y-2">
                    <Label htmlFor={`${id}-team`}>Your team name</Label>
                    <Input
                        id={`${id}-team`}
                        value={teamName}
                        onChange={(event) => setTeamName(event.target.value)}
                    />
                </div>
                <p className="text-sm text-muted-foreground">
                    New leagues start with the standard settings for 10 teams. You can change them
                    until the draft starts.
                </p>
                <div className="flex gap-2">
                    <Button type="submit" disabled={!canCreate}>
                        {create.isPending ? 'Creating…' : 'Create league'}
                    </Button>
                    <Button type="button" variant="outline" onClick={() => void navigate(-1)}>
                        Cancel
                    </Button>
                </div>
            </form>
        </SimplePage>
    )
}
