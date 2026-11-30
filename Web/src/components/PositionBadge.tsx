import type { Position } from '@/api/schemas/draft'
import { positionNames } from '@/features/leagues/labels'
import { cn } from '@/lib/utils'
import { positionColors } from '@/theme/positions'

/**
 * A player's or lineup spot's position as a colored capsule ("PG"). Screen
 * readers hear the full name ("Point guard"). Mirrors the iOS `PositionBadge`.
 */
export function PositionBadge({ position, className }: { position: Position; className?: string }) {
    return (
        <span
            className={cn(
                'inline-flex min-w-8 shrink-0 items-center justify-center rounded-full px-1.5 py-0.5 text-xs font-bold',
                positionColors[position],
                className,
            )}
        >
            <span aria-hidden="true">{position}</span>
            <span className="sr-only">{positionNames[position]}</span>
        </span>
    )
}
