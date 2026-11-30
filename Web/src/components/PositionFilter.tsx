import type { Position } from '@/api/schemas/draft'
import { positionNames } from '@/features/leagues/labels'
import { cn } from '@/lib/utils'
import { positionColors } from '@/theme/positions'

/**
 * A row of position chips that filters a player list; All clears the filter.
 * The selected chip fills with its badge color. Mirrors the iOS
 * `PositionFilterBar`.
 */
export function PositionFilter({
    positions,
    selection,
    onChange,
}: {
    positions: Position[]
    selection: Position | undefined
    onChange: (position: Position | undefined) => void
}) {
    const chip = (position: Position | undefined) => {
        const isSelected = selection === position
        return (
            <button
                key={position ?? 'all'}
                type="button"
                aria-pressed={isSelected}
                // Starts with the visible text, so voice control can use it ("PG, Point guard").
                aria-label={position ? `${position}, ${positionNames[position]}` : 'All positions'}
                onClick={() => onChange(position)}
                className={cn(
                    'min-w-10 flex-1 rounded-full border px-2 py-1 text-sm font-semibold transition-colors focus-visible:ring-3 focus-visible:ring-ring/50 focus-visible:outline-none sm:flex-none',
                    isSelected
                        ? position
                            ? cn('border-transparent', positionColors[position])
                            : 'border-transparent bg-primary text-primary-foreground'
                        : 'bg-card text-foreground hover:bg-muted',
                )}
            >
                {position ?? 'All'}
            </button>
        )
    }
    return (
        <div role="group" aria-label="Position" className="flex gap-1.5">
            {chip(undefined)}
            {positions.map(chip)}
        </div>
    )
}
