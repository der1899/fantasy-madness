import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { cancelClaim, reorderClaims, waivers } from '@/api/endpoints'
import type { WaiverClaimResponse } from '@/api/schemas/waivers'
import { useApiClient } from '@/app/apiContext'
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
} from '@/components/ui/alert-dialog'
import { Button } from '@/components/ui/button'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { myTeam } from '../labels'
import { useCurrentLeague } from '../leagueContext'
import { useSignedInUser } from '../useSignedInUser'

/**
 * More › Waivers (RULES.md §7): the user's pending claims in the order
 * they'll be tried (Move up / Move down, Cancel), the waiver order, and the
 * last batch's results. Mirrors the iOS Waivers screen. Reloads after each
 * batch (`waiversProcessed`, §6).
 */
export function WaiversPage() {
    const league = useCurrentLeague()
    const user = useSignedInUser()
    const client = useApiClient()
    const queryClient = useQueryClient()
    const mine = myTeam(league, user.id)
    const key = ['league', league.id, 'waivers']
    const [cancelling, setCancelling] = useState<WaiverClaimResponse | undefined>()
    const data = useQuery({
        queryKey: key,
        queryFn: ({ signal }) => client.send(waivers(league.id), signal),
    })

    const reorder = useMutation({
        mutationFn: (claimIDs: string[]) => client.send(reorderClaims(league.id, claimIDs)),
        onSuccess: (claims) =>
            queryClient.setQueryData(
                key,
                (current: typeof data.data) => current && { ...current, myClaims: claims },
            ),
        onError: () => void queryClient.invalidateQueries({ queryKey: key }),
    })
    const cancel = useMutation({
        mutationFn: (claim: WaiverClaimResponse) => client.send(cancelClaim(league.id, claim.id)),
        onSuccess: () => void queryClient.invalidateQueries({ queryKey: key }),
    })

    if (data.isPending) return <LoadingScreen label="Loading waivers…" />
    if (data.isError) return <ErrorMessage error={data.error} />

    const { myClaims, order, lastResults, lastRunAt } = data.data
    function moved(index: number, by: number): string[] {
        const ids = myClaims.map((claim) => claim.id)
        const [claim] = ids.splice(index, 1)
        if (claim) ids.splice(index + by, 0, claim)
        return ids
    }
    const teamName = (id: string) => order.find((team) => team.id === id)?.name ?? 'Another team'
    const error = reorder.error ?? cancel.error

    return (
        <section className="mx-auto max-w-2xl space-y-6">
            <title>{`Waivers · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    More
                </Link>
                <h1 className="text-2xl font-bold">Waivers</h1>
            </div>
            {error && <ErrorMessage error={error} />}

            <div className="space-y-2">
                <h2 className="text-lg font-semibold">My claims</h2>
                {myClaims.length === 0 ? (
                    <p className="text-muted-foreground">
                        No pending claims. Claim players from the Players tab.
                    </p>
                ) : (
                    <>
                        <ol className="divide-y rounded-lg border bg-card" aria-label="My claims">
                            {myClaims.map((claim, index) => (
                                <li key={claim.id} className="flex items-center gap-3 px-3 py-2">
                                    <span className="w-5 text-sm text-muted-foreground tabular-nums">
                                        {index + 1}
                                    </span>
                                    <div className="min-w-0 flex-1">
                                        <p className="font-medium">Add {claim.addPlayer.name}</p>
                                        <p className="text-sm text-muted-foreground">
                                            {claim.dropPlayer
                                                ? `Drop ${claim.dropPlayer.name}`
                                                : 'No drop'}
                                        </p>
                                    </div>
                                    <Button
                                        size="sm"
                                        variant="ghost"
                                        disabled={index === 0 || reorder.isPending}
                                        aria-label={`Move ${claim.addPlayer.name} up`}
                                        onClick={() => reorder.mutate(moved(index, -1))}
                                    >
                                        Up
                                    </Button>
                                    <Button
                                        size="sm"
                                        variant="ghost"
                                        disabled={
                                            index === myClaims.length - 1 || reorder.isPending
                                        }
                                        aria-label={`Move ${claim.addPlayer.name} down`}
                                        onClick={() => reorder.mutate(moved(index, 1))}
                                    >
                                        Down
                                    </Button>
                                    <Button
                                        size="sm"
                                        variant="outline"
                                        aria-label={`Cancel claim for ${claim.addPlayer.name}`}
                                        onClick={() => setCancelling(claim)}
                                    >
                                        Cancel
                                    </Button>
                                </li>
                            ))}
                        </ol>
                        <p className="text-sm text-muted-foreground">
                            Tried in this order when the next round unlocks.
                        </p>
                    </>
                )}
            </div>

            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Waiver order</h2>
                <ol className="divide-y rounded-lg border bg-card" aria-label="Waiver order">
                    {order.map((team, index) => (
                        <li key={team.id} className="flex gap-3 px-3 py-2">
                            <span className="w-5 text-sm text-muted-foreground tabular-nums">
                                {index + 1}
                            </span>
                            <span>
                                {team.name}
                                {team.id === mine?.id && ' (you)'}
                            </span>
                        </li>
                    ))}
                </ol>
            </div>

            {lastRunAt && (
                <div className="space-y-2">
                    <h2 className="text-lg font-semibold">
                        Last batch · {lastRunAt.toLocaleString()}
                    </h2>
                    {lastResults.length === 0 ? (
                        <p className="text-muted-foreground">No claims were made.</p>
                    ) : (
                        <ul className="divide-y rounded-lg border bg-card" aria-label="Last batch">
                            {lastResults.map((claim) => (
                                <li key={claim.id} className="px-3 py-2">
                                    <p className="font-medium">
                                        {teamName(claim.teamID)}: {claim.addPlayer.name}{' '}
                                        <span
                                            className={
                                                claim.status === 'awarded'
                                                    ? ''
                                                    : 'text-muted-foreground'
                                            }
                                        >
                                            ·{' '}
                                            {claim.status === 'awarded' ? 'Awarded' : 'Not awarded'}
                                        </span>
                                    </p>
                                    {claim.failureReason && (
                                        <p className="text-sm text-muted-foreground">
                                            {claim.failureReason}
                                        </p>
                                    )}
                                </li>
                            ))}
                        </ul>
                    )}
                </div>
            )}

            <AlertDialog
                open={cancelling !== undefined}
                onOpenChange={(open) => !open && setCancelling(undefined)}
            >
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>
                            Cancel your claim for {cancelling?.addPlayer.name}?
                        </AlertDialogTitle>
                        <AlertDialogDescription>
                            You can claim him again before the round unlocks.
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Keep claim</AlertDialogCancel>
                        <AlertDialogAction onClick={() => cancelling && cancel.mutate(cancelling)}>
                            Cancel claim
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </section>
    )
}
