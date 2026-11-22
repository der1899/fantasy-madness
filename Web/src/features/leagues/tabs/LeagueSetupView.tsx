import { useState } from 'react'
import type { LeagueResponse } from '@/api/schemas/league'
import { Details } from '@/components/Details'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { inviteLink, myTeam, openSpots, statusLabels } from '../labels'
import { useSignedInUser } from '../useSignedInUser'

/**
 * Before the draft: who's in and, for the commissioner, the invite link
 * (RULES.md §1). Slice W3b adds a new code, CPU teams, and starting the draft.
 */
export function LeagueSetupView({ league }: { league: LeagueResponse }) {
    const user = useSignedInUser()
    const mine = myTeam(league, user.id)
    const isCommissioner = league.commissionerUserID === user.id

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
                <ul className="divide-y rounded-lg border">
                    {league.teams.map((team) => (
                        <li key={team.id} className="flex items-center gap-2 px-3 py-2">
                            <span className="flex-1">{team.name}</span>
                            {team.id === mine?.id && <Badge variant="secondary">You</Badge>}
                            {team.ownerUserID === league.commissionerUserID && (
                                <Badge variant="outline">Commissioner</Badge>
                            )}
                            {team.isCPU && <Badge variant="outline">CPU</Badge>}
                        </li>
                    ))}
                </ul>
                {openSpots(league) > 0 && (
                    <p className="text-sm text-muted-foreground">
                        {openSpots(league) === 1
                            ? '1 open spot.'
                            : `${openSpots(league)} open spots.`}{' '}
                        Every spot needs a team before the draft can start.
                    </p>
                )}
            </div>
            {isCommissioner && league.inviteCode ? (
                <InviteCard leagueName={league.name} code={league.inviteCode} />
            ) : (
                !isCommissioner && (
                    <p className="text-muted-foreground">
                        Waiting for the commissioner to start the draft.
                    </p>
                )
            )}
        </section>
    )
}

function InviteCard({ leagueName, code }: { leagueName: string; code: string }) {
    const [copied, setCopied] = useState<'copied' | 'failed' | undefined>()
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
            <div className="space-y-3 rounded-lg border p-3">
                <p>
                    Invite code <span className="font-mono text-lg tracking-wider">{code}</span>
                </p>
                <p className="text-sm break-all text-muted-foreground">{link}</p>
                <Button
                    variant="outline"
                    onClick={() => void copy()}
                    aria-label={`Copy invite link for ${leagueName}`}
                >
                    Copy invite link
                </Button>
                <p role="status" className="text-sm text-muted-foreground">
                    {copied === 'copied' && 'Copied. Send it to the people you want in the league.'}
                    {copied === 'failed' && 'Couldn’t copy. Select the link above and copy it.'}
                </p>
            </div>
        </div>
    )
}
