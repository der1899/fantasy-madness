import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { dropPlayer, setLineup } from '@/api/endpoints'
import type { PlayerContribution, RosterPlayer, TeamDetailResponse } from '@/api/schemas/teams'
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
import {
    bench,
    candidates,
    hasChanges,
    lineupDraft,
    lineupRequest,
    move,
    moveToBench,
    playerIn,
    type LineupDraft,
} from './lineupDraft'
import { PlayerRow } from './PlayerRow'
import { PositionBadge } from '@/components/PositionBadge'

const benchValue = '__bench'

/**
 * The owner's starters and bench while rosters can change (RULES.md §6–§7):
 * each slot is a menu of unlocked players who can play it, and unlocked
 * players can be dropped. Mirrors the iOS team page; the server checks the
 * lineup on Save and its reasons appear above.
 */
export function LineupEditor(props: {
    leagueID: string
    detail: TeamDetailResponse
    pointsFor: Map<string, PlayerContribution>
}) {
    const client = useApiClient()
    const queryClient = useQueryClient()
    const { detail } = props
    const [draft, setDraft] = useState<LineupDraft>(() =>
        lineupDraft(detail.starterPositions, detail.players),
    )
    const [dropping, setDropping] = useState<RosterPlayer | undefined>()
    // A new answer from the server (a save, a drop, a live update) starts
    // the draft over unless there are unsaved changes.
    const [base, setBase] = useState(detail)
    if (base !== detail) {
        setBase(detail)
        if (!hasChanges(draft)) setDraft(lineupDraft(detail.starterPositions, detail.players))
    }

    const teamKey = ['league', props.leagueID, 'team', detail.team.id]
    function stored(updated: TeamDetailResponse) {
        queryClient.setQueryData(teamKey, updated)
        void queryClient.invalidateQueries({ queryKey: ['league', props.leagueID, 'players'] })
        setDraft(lineupDraft(updated.starterPositions, updated.players))
    }
    const save = useMutation({
        mutationFn: () =>
            client.send(setLineup(props.leagueID, detail.team.id, lineupRequest(draft))),
        onSuccess: stored,
    })
    const drop = useMutation({
        mutationFn: (player: RosterPlayer) =>
            client.send(dropPlayer(props.leagueID, detail.team.id, player.player.id)),
        onSuccess: stored,
    })
    const error = save.error ?? drop.error
    const changed = hasChanges(draft)

    function choose(slot: number, value: string) {
        const current = playerIn(draft, slot)
        if (value === benchValue) {
            if (current) setDraft(moveToBench(draft, current.player.id))
        } else if (value !== current?.player.id) {
            setDraft(move(draft, value, slot))
        }
    }

    function dropButton(entry: RosterPlayer) {
        return (
            !entry.isLocked && (
                <Button
                    variant="ghost"
                    size="sm"
                    aria-label={`Drop ${entry.player.name}`}
                    onClick={() => setDropping(entry)}
                >
                    Drop
                </Button>
            )
        )
    }

    return (
        <div className="space-y-6">
            {error && <ErrorMessage error={error} />}
            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Starters</h2>
                <ul className="divide-y rounded-lg border bg-card">
                    {draft.starterPositions.map((position, slot) => {
                        const entry = playerIn(draft, slot)
                        const options = candidates(draft, slot)
                        return (
                            <li
                                key={slot}
                                className="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2"
                            >
                                {/* On phones the controls move to a line of their own. */}
                                <div className="flex min-w-0 basis-full items-center gap-3 sm:basis-auto sm:flex-1">
                                    <PositionBadge position={position} />
                                    {entry ? (
                                        <PlayerRow
                                            entry={entry}
                                            contribution={props.pointsFor.get(entry.player.id)}
                                        />
                                    ) : (
                                        <span className="flex-1 text-muted-foreground">Empty</span>
                                    )}
                                </div>
                                <div className="ml-auto flex items-center gap-1">
                                    {(options.length > 0 || (entry && !entry.isLocked)) && (
                                        <select
                                            aria-label={`Change ${position} starter`}
                                            value={entry?.player.id ?? ''}
                                            onChange={(event) => choose(slot, event.target.value)}
                                            className="h-8 max-w-36 rounded-md border bg-card px-1 text-sm"
                                        >
                                            <option value={entry?.player.id ?? ''}>
                                                {entry ? 'Change…' : 'Fill…'}
                                            </option>
                                            {options.map((option) => (
                                                <option
                                                    key={option.player.id}
                                                    value={option.player.id}
                                                >
                                                    {option.player.name} ({option.player.position})
                                                </option>
                                            ))}
                                            {entry && !entry.isLocked && (
                                                <option value={benchValue}>Move to bench</option>
                                            )}
                                        </select>
                                    )}
                                    {entry && dropButton(entry)}
                                </div>
                            </li>
                        )
                    })}
                </ul>
            </div>
            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Bench</h2>
                {bench(draft).length === 0 ? (
                    <p className="text-muted-foreground">Nobody on the bench.</p>
                ) : (
                    <ul className="divide-y rounded-lg border bg-card">
                        {bench(draft).map((entry) => (
                            <li key={entry.player.id} className="flex items-center gap-3 px-3 py-2">
                                <PositionBadge position={entry.player.position} />
                                <PlayerRow
                                    entry={entry}
                                    contribution={props.pointsFor.get(entry.player.id)}
                                />
                                {dropButton(entry)}
                            </li>
                        ))}
                    </ul>
                )}
                <p className="text-sm text-muted-foreground">
                    Bench players don’t score. Locked players are in a game this round and can’t
                    move until the round ends.
                </p>
            </div>
            {changed && (
                <div className="flex gap-2">
                    <Button disabled={save.isPending} onClick={() => save.mutate()}>
                        {save.isPending ? 'Saving…' : 'Save lineup'}
                    </Button>
                    <Button
                        variant="outline"
                        onClick={() => {
                            save.reset()
                            setDraft(lineupDraft(detail.starterPositions, detail.players))
                        }}
                    >
                        Discard changes
                    </Button>
                </div>
            )}

            <AlertDialog
                open={dropping !== undefined}
                onOpenChange={(open) => !open && setDropping(undefined)}
            >
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Drop {dropping?.player.name}?</AlertDialogTitle>
                        <AlertDialogDescription>
                            Dropped players can only be added by waiver claim until their wait is
                            over.
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction
                            onClick={() => {
                                if (dropping) {
                                    save.reset()
                                    drop.mutate(dropping)
                                }
                            }}
                        >
                            Drop {dropping?.player.name}
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </div>
    )
}
