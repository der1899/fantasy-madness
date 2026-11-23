import type { Position } from '@/api/schemas/draft'

/**
 * Whether a player listed at `position` can fill a lineup `slot`. Mirrors
 * FantasyCore `Position.canFill`: a G can fill PG or SG and an F can fill SF
 * or PF, and the reverse (RULES.md §2); a PG can't fill an SG slot.
 */
export function canFill(position: Position, slot: Position): boolean {
    if (position === slot) return true
    return family(position) === family(slot) && (isGeneric(position) || isGeneric(slot))
}

function family(position: Position): 'guards' | 'forwards' | 'center' {
    switch (position) {
        case 'PG':
        case 'SG':
        case 'G':
            return 'guards'
        case 'SF':
        case 'PF':
        case 'F':
            return 'forwards'
        case 'C':
            return 'center'
    }
}

function isGeneric(position: Position): boolean {
    return position === 'G' || position === 'F'
}
