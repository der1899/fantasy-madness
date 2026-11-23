import { Lock } from 'lucide-react'
import type { PlayerContribution, RosterPlayer } from '@/api/schemas/teams'
import { points } from '@/features/leagues/labels'
import { cn } from '@/lib/utils'

/** A rostered player: name, lock, position, school (eliminated in red), and points. */
export function PlayerRow({
    entry,
    contribution,
}: {
    entry: RosterPlayer
    contribution: PlayerContribution | undefined
}) {
    const { player } = entry
    const eliminated = player.school.isEliminated
    return (
        <div className="flex min-w-0 flex-1 items-center gap-3">
            <div className="min-w-0 flex-1">
                <p className="flex items-center gap-1 font-medium">
                    {player.name}
                    {entry.isLocked && (
                        <Lock
                            className="size-4 text-muted-foreground"
                            aria-label="Locked"
                            role="img"
                        />
                    )}
                </p>
                <p
                    className={cn(
                        'truncate text-sm',
                        eliminated ? 'text-destructive' : 'text-muted-foreground',
                    )}
                >
                    {player.position} · {player.school.name} · {player.school.seed} seed
                    {eliminated && ' · eliminated'}
                </p>
            </div>
            <div className="text-right">
                <p className="font-semibold tabular-nums">
                    {points(contribution?.starterPoints ?? 0)}
                </p>
                <p className="text-xs text-muted-foreground">
                    {points(player.projectedTournamentPoints)} projected
                </p>
            </div>
        </div>
    )
}
