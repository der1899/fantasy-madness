import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useId, useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { joinLeague } from '@/api/endpoints'
import { normalizedInviteCode } from '@/api/schemas/invite'
import { useApiClient } from '@/app/apiContext'
import { Details } from '@/components/Details'
import { ErrorMessage } from '@/components/ErrorMessage'
import { SimplePage } from '@/components/SimplePage'
import { Alert, AlertTitle } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { seedMultiplierLabel, statusLabels } from './labels'
import { storeLeague, useInvitePreview, useLeagues } from './queries'

/**
 * `/join/:code`, the invite link: the league's details, then a team name.
 * Signed-out visitors sign in first and come back here (`?next=`).
 */
export function JoinInvitePage() {
    const code = normalizedInviteCode(useParams().code ?? '')
    const client = useApiClient()
    const queryClient = useQueryClient()
    const navigate = useNavigate()
    const id = useId()
    const [teamName, setTeamName] = useState('')
    const preview = useInvitePreview(code)
    const leagues = useLeagues()
    const join = useMutation({
        mutationFn: () => client.send(joinLeague(code, { teamName: teamName.trim() })),
        onSuccess: (league) => {
            storeLeague(queryClient, league)
            void navigate(`/leagues/${league.id}`)
        },
    })

    if (preview.isPending) {
        return <LoadingScreen label="Looking up the invite…" />
    }
    if (preview.isError) {
        return (
            <SimplePage title="Join a league">
                <h1 className="text-2xl font-bold">Join a league</h1>
                <ErrorMessage error={preview.error} />
                <Link to="/join">Enter a different code</Link>
            </SimplePage>
        )
    }

    const league = preview.data
    const isMember = leagues.data?.some((mine) => mine.id === league.leagueID) ?? false
    const canSubmit = teamName.trim() !== '' && !join.isPending

    function submit(event: FormEvent<HTMLFormElement>) {
        event.preventDefault()
        if (canSubmit) {
            join.mutate()
        }
    }

    return (
        <SimplePage title={`Join ${league.name}`}>
            <h1 className="text-2xl font-bold">{league.name}</h1>
            <Details
                rows={[
                    ['Commissioner', league.commissionerUsername],
                    ['Teams', `${league.teamCount} of ${league.settings.teamCount}`],
                    ['Roster size', `${league.settings.rosterSize}`],
                    ['Seed multiplier', seedMultiplierLabel(league.settings.seedMultiplier)],
                    ['Status', statusLabels[league.status]],
                ]}
            />
            {isMember ? (
                <div className="space-y-4">
                    <Alert role="status">
                        <AlertTitle>You’re already in this league.</AlertTitle>
                    </Alert>
                    <Button asChild>
                        <Link to={`/leagues/${league.leagueID}`} className="no-underline">
                            Open league
                        </Link>
                    </Button>
                </div>
            ) : league.canJoin ? (
                <form onSubmit={submit} className="space-y-4" noValidate>
                    {join.error && <ErrorMessage error={join.error} />}
                    <div className="space-y-2">
                        <Label htmlFor={`${id}-team`}>Your team name</Label>
                        <Input
                            id={`${id}-team`}
                            value={teamName}
                            onChange={(event) => setTeamName(event.target.value)}
                        />
                    </div>
                    <Button type="submit" disabled={!canSubmit}>
                        {join.isPending ? 'Joining…' : 'Join league'}
                    </Button>
                </form>
            ) : (
                <Alert role="status">
                    <AlertTitle>
                        {league.status === 'setup'
                            ? 'This league is full.'
                            : 'This league has already started drafting.'}
                    </AlertTitle>
                </Alert>
            )}
        </SimplePage>
    )
}
