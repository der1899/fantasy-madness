import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { fillWithCPUTeams, newInviteCode, startDraft } from '@/api/endpoints'
import { APIClientError } from '@/api/errors'
import { APIErrorCode } from '@/api/schemas/error'
import type { LeagueResponse } from '@/api/schemas/league'
import { useApiClient } from '@/app/apiContext'
import { Details } from '@/components/Details'
import { ErrorMessage } from '@/components/ErrorMessage'
import {
    AlertDialog,
    AlertDialogAction,
    AlertDialogCancel,
    AlertDialogContent,
    AlertDialogDescription,
    AlertDialogFooter,
    AlertDialogHeader,
    AlertDialogTitle,
    AlertDialogTrigger,
} from '@/components/ui/alert-dialog'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { inviteLink, myTeam, openSpots, statusLabels } from '../labels'
import { leagueKeys } from '../queries'
import { useLeagueAction } from '../useLeagueAction'
import { useSignedInUser } from '../useSignedInUser'

/**
 * Before the draft: who's in, the invite code, and, for the commissioner,
 * CPU teams and starting the draft (RULES.md §1, §4, §10). Mirrors the iOS
 * `LeagueSetupView`.
 */
export function LeagueSetupView({ league }: { league: LeagueResponse }) {
    const user = useSignedInUser()
    const mine = myTeam(league, user.id)
    const isCommissioner = league.commissionerUserID === user.id
    const spots = openSpots(league)

    return (
        <section className="space-y-6">
            <title>{`Draft · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">League setup</h1>
            <Details
                rows={[
                    ['Status', statusLabels[league.status]],
                    ['Teams', `${league.teams.length} of ${league.settings.teamCount}`],
                ]}
            />
            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Teams</h2>
                <ul className="divide-y rounded-lg border bg-card">
                    {league.teams.map((team) => (
                        <li key={team.id} className="flex items-center gap-2 px-3 py-2">
                            <span className="flex-1">{team.name}</span>
                            {team.id === mine?.id && <Badge variant="highlight">You</Badge>}
                            {team.ownerUserID === league.commissionerUserID && (
                                <Badge variant="outline">Commissioner</Badge>
                            )}
                            {team.isCPU && <Badge variant="outline">CPU</Badge>}
                        </li>
                    ))}
                </ul>
            </div>
            {isCommissioner ? (
                <>
                    {league.inviteCode && (
                        <InviteCard
                            leagueID={league.id}
                            leagueName={league.name}
                            code={league.inviteCode}
                        />
                    )}
                    <CommissionerActions league={league} openSpots={spots} />
                </>
            ) : (
                <p className="text-muted-foreground">
                    Waiting for the commissioner to start the draft.
                </p>
            )}
        </section>
    )
}

function CommissionerActions({ league, openSpots }: { league: LeagueResponse; openSpots: number }) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const fill = useLeagueAction(() => client.send(fillWithCPUTeams(league.id)))
    const start = useMutation({
        mutationFn: () => client.send(startDraft(league.id)),
        // The league's status changed; the Draft tab follows it.
        onSuccess: () =>
            Promise.all([
                queryClient.invalidateQueries({ queryKey: leagueKeys.league(league.id) }),
                queryClient.invalidateQueries({ queryKey: leagueKeys.all }),
            ]),
    })
    const error = fill.error ?? start.error
    const needsTournament =
        start.error instanceof APIClientError && start.error.code === APIErrorCode.noTournament

    return (
        <div className="space-y-3">
            <h2 className="text-lg font-semibold">Draft</h2>
            {error && <ErrorMessage error={error} />}
            {needsTournament && (
                <p className="text-sm text-muted-foreground">
                    For now, load one from the iOS app’s More › Simulation. The web app’s Simulation
                    page comes later.
                </p>
            )}
            <div className="flex flex-wrap gap-2">
                <Button
                    variant="outline"
                    disabled={openSpots === 0 || fill.isPending}
                    onClick={() => {
                        start.reset()
                        fill.mutate()
                    }}
                >
                    {fill.isPending ? 'Adding CPU teams…' : 'Fill open spots with CPU teams'}
                </Button>
                <AlertDialog>
                    <AlertDialogTrigger asChild>
                        <Button disabled={openSpots > 0 || start.isPending}>
                            {start.isPending ? 'Starting…' : 'Start draft'}
                        </Button>
                    </AlertDialogTrigger>
                    <AlertDialogContent>
                        <AlertDialogHeader>
                            <AlertDialogTitle>Start the draft?</AlertDialogTitle>
                            <AlertDialogDescription>
                                League settings lock and the draft order is set at random.
                            </AlertDialogDescription>
                        </AlertDialogHeader>
                        <AlertDialogFooter>
                            <AlertDialogCancel>Cancel</AlertDialogCancel>
                            <AlertDialogAction
                                onClick={() => {
                                    fill.reset()
                                    start.mutate()
                                }}
                            >
                                Start draft
                            </AlertDialogAction>
                        </AlertDialogFooter>
                    </AlertDialogContent>
                </AlertDialog>
            </div>
            <p className="text-sm text-muted-foreground">
                {openSpots > 0
                    ? `${openSpots} open ${openSpots === 1 ? 'spot' : 'spots'}. Every spot needs a team before the draft can start.`
                    : 'Draft order is random. Settings lock once the draft starts.'}
            </p>
        </div>
    )
}

function InviteCard({
    leagueID,
    leagueName,
    code,
}: {
    leagueID: string
    leagueName: string
    code: string
}) {
    const client = useApiClient()
    const [copied, setCopied] = useState<'copied' | 'failed' | undefined>()
    const replace = useLeagueAction(() => client.send(newInviteCode(leagueID)))
    const link = inviteLink(code)

    async function copy() {
        try {
            await navigator.clipboard.writeText(link)
            setCopied('copied')
        } catch {
            setCopied('failed')
        }
    }

    return (
        <div className="space-y-2">
            <h2 className="text-lg font-semibold">Invite</h2>
            <div className="space-y-3 rounded-lg border bg-card p-3">
                {replace.error && <ErrorMessage error={replace.error} />}
                <p>
                    Invite code <span className="font-mono text-lg tracking-wider">{code}</span>
                </p>
                <p className="text-sm break-all text-muted-foreground">{link}</p>
                <div className="flex flex-wrap gap-2">
                    <Button
                        variant="outline"
                        onClick={() => void copy()}
                        aria-label={`Copy invite link for ${leagueName}`}
                    >
                        Copy invite link
                    </Button>
                    <Button
                        variant="outline"
                        disabled={replace.isPending}
                        onClick={() => {
                            setCopied(undefined)
                            replace.mutate()
                        }}
                    >
                        {replace.isPending ? 'Making a new code…' : 'New code'}
                    </Button>
                </div>
                <p className="text-sm text-muted-foreground">
                    A new code stops the old one from working.
                </p>
                <p role="status" className="text-sm text-muted-foreground">
                    {copied === 'copied' && 'Copied. Send it to the people you want in the league.'}
                    {copied === 'failed' && 'Couldn’t copy. Select the link above and copy it.'}
                </p>
            </div>
        </div>
    )
}
