import type { RosterPlayer } from '@/api/schemas/teams'
import type { Position } from '@/api/schemas/draft'
import { canFill } from './positions'

/** A lineup being edited. Mirrors the iOS `LineupDraft`; the server checks every rule on save. */
export interface LineupDraft {
    starterPositions: Position[]
    players: RosterPlayer[]
    /** Player ID → starter slot; missing means the bench. */
    slots: Record<string, number>
}

export function lineupDraft(starterPositions: Position[], players: RosterPlayer[]): LineupDraft {
    const slots: Record<string, number> = {}
    for (const entry of players) {
        if (entry.starterIndex !== undefined) slots[entry.player.id] = entry.starterIndex
    }
    return { starterPositions, players, slots }
}

export function hasChanges(draft: LineupDraft): boolean {
    return draft.players.some((entry) => draft.slots[entry.player.id] !== entry.starterIndex)
}

export function playerIn(draft: LineupDraft, slot: number): RosterPlayer | undefined {
    return draft.players.find((entry) => draft.slots[entry.player.id] === slot)
}

export function bench(draft: LineupDraft): RosterPlayer[] {
    return draft.players.filter((entry) => draft.slots[entry.player.id] === undefined)
}

/** Unlocked players who can play `slot`, other than whoever's there. None if that player is locked. */
export function candidates(draft: LineupDraft, slot: number): RosterPlayer[] {
    const position = draft.starterPositions[slot]
    if (position === undefined || playerIn(draft, slot)?.isLocked) return []
    return draft.players.filter(
        (entry) =>
            !entry.isLocked &&
            draft.slots[entry.player.id] !== slot &&
            canFill(entry.player.position, position),
    )
}

/**
 * Moves a player into `slot`. Whoever was there swaps into the mover's old
 * slot if he can play it, otherwise goes to the bench, as on iOS.
 */
export function move(draft: LineupDraft, playerID: string, slot: number): LineupDraft {
    if (!candidates(draft, slot).some((entry) => entry.player.id === playerID)) return draft
    let slots = { ...draft.slots }
    const leaving = slots[playerID]
    const current = playerIn(draft, slot)
    if (current) {
        const leavingPosition = leaving === undefined ? undefined : draft.starterPositions[leaving]
        if (
            leaving !== undefined &&
            leavingPosition &&
            canFill(current.player.position, leavingPosition)
        ) {
            slots[current.player.id] = leaving
        } else {
            slots = withoutPlayer(slots, current.player.id)
        }
    }
    slots[playerID] = slot
    return { ...draft, slots }
}

export function moveToBench(draft: LineupDraft, playerID: string): LineupDraft {
    if (draft.players.find((entry) => entry.player.id === playerID)?.isLocked) return draft
    return { ...draft, slots: withoutPlayer(draft.slots, playerID) }
}

/** The `PUT …/lineup` body: every player, each with a slot or the bench. */
export function lineupRequest(draft: LineupDraft) {
    return {
        entries: draft.players.map((entry) => ({
            playerID: entry.player.id,
            starterIndex: draft.slots[entry.player.id],
        })),
    }
}

/** `slots` without `playerID`, who's on the bench. */
function withoutPlayer(slots: Record<string, number>, playerID: string): Record<string, number> {
    return Object.fromEntries(Object.entries(slots).filter(([id]) => id !== playerID))
}
