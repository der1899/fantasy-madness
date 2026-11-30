import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { addPlayer, submitClaim, team } from '@/api/endpoints'
import type { PlayerSummary } from '@/api/schemas/players'
import type { RosterPlayer } from '@/api/schemas/teams'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import {
    AlertDialog,
    AlertDialogCancel,
    AlertDialogContent,
    AlertDialogDescription,
    AlertDialogFooter,
    AlertDialogHeader,
    AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { Button } from '@/components/ui/button'

/**
 * Add (an instant pickup) or Claim (a player in a drop wait, RULES.md §7)
 * for one free agent. With an open spot, Add just confirms; with a full
 * roster, the user picks someone to drop, bench first. Mirrors the iOS
 * Players screen.
 */
export function Pickup({
    leagueID,
    myTeamID,
    player,
}: {
    leagueID: string
    myTeamID: string
    player: PlayerSummary
}) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const [open, setOpen] = useState(false)
    const [claimed, setClaimed] = useState(false)
    const isClaim = player.isClaimOnly
    const verb = isClaim ? 'Claim' : 'Add'
    const teamKey = ['league', leagueID, 'team', myTeamID]
    const roster = useQuery({
        queryKey: teamKey,
        queryFn: ({ signal }) => client.send(team(leagueID, myTeamID), signal),
        enabled: open,
    })

    const pickup = useMutation({
        mutationFn: async (dropPlayerID: string | undefined) => {
            const request = { playerID: player.id, dropPlayerID }
            if (isClaim) {
                await client.send(submitClaim(leagueID, request))
                return
            }
            queryClient.setQueryData(
                teamKey,
                await client.send(addPlayer(leagueID, myTeamID, request)),
            )
        },
        onSuccess: () => {
            if (isClaim) {
                setClaimed(true)
                void queryClient.invalidateQueries({ queryKey: ['league', leagueID, 'waivers'] })
            } else {
                setOpen(false)
            }
            void queryClient.invalidateQueries({ queryKey: ['league', leagueID, 'players'] })
        },
    })

    const detail = roster.data
    const hasOpenSpot = (detail?.openSpots ?? 0) > 0
    // Bench first, like iOS; locked players can't be dropped (RULES.md §6).
    const droppable = (detail?.players ?? [])
        .filter((entry) => !entry.isLocked)
        .sort((a, b) => Number(a.starterIndex !== undefined) - Number(b.starterIndex !== undefined))

    function dropLabel(entry: RosterPlayer) {
        return `${entry.player.position} · ${entry.starterIndex === undefined ? 'Bench' : 'Starter'}`
    }

    return (
        <>
            <Button
                size="sm"
                variant={isClaim ? 'outline' : 'default'}
                aria-label={`${verb} ${player.name}`}
                onClick={() => {
                    pickup.reset()
                    setClaimed(false)
                    setOpen(true)
                }}
            >
                {verb}
            </Button>
            <AlertDialog open={open} onOpenChange={setOpen}>
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>
                            {verb} {player.name}?
                        </AlertDialogTitle>
                        <AlertDialogDescription>
                            {claimed
                                ? 'Claim submitted. Claims are processed when the round unlocks, in waiver order.'
                                : isClaim
                                  ? 'He was dropped recently, so he can only be added by waiver claim. Claims are processed when the round unlocks.'
                                  : hasOpenSpot
                                    ? 'He goes into an open starting spot he can play, or the bench.'
                                    : 'Your roster is full. Choose someone to drop.'}
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    {pickup.error && <ErrorMessage error={pickup.error} />}
                    {roster.isPending && (
                        <p className="text-sm text-muted-foreground">Loading your roster…</p>
                    )}
                    {roster.isError && <ErrorMessage error={roster.error} />}
                    {detail &&
                        !claimed &&
                        !hasOpenSpot &&
                        (droppable.length === 0 ? (
                            <p className="text-sm text-muted-foreground">
                                Everyone on your roster is locked right now.
                            </p>
                        ) : (
                            <ul className="max-h-64 divide-y overflow-y-auto rounded-lg border bg-card">
                                {droppable.map((entry) => (
                                    <li
                                        key={entry.player.id}
                                        className="flex items-center justify-between gap-2 px-3 py-2"
                                    >
                                        <div>
                                            <p className="font-medium">{entry.player.name}</p>
                                            <p className="text-sm text-muted-foreground">
                                                {dropLabel(entry)}
                                            </p>
                                        </div>
                                        <Button
                                            size="sm"
                                            variant="outline"
                                            disabled={pickup.isPending}
                                            aria-label={`Drop ${entry.player.name}`}
                                            onClick={() => pickup.mutate(entry.player.id)}
                                        >
                                            Drop
                                        </Button>
                                    </li>
                                ))}
                            </ul>
                        ))}
                    <AlertDialogFooter>
                        <AlertDialogCancel>{claimed ? 'Done' : 'Cancel'}</AlertDialogCancel>
                        {detail && hasOpenSpot && !claimed && (
                            <Button
                                disabled={pickup.isPending}
                                onClick={() => pickup.mutate(undefined)}
                            >
                                {verb} {player.name}
                            </Button>
                        )}
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </>
    )
}
