import { z } from '../zod'
import { Id, IsoDate } from './common'
import { DraftPickResponse, DraftSlot } from './draft'

/**
 * Live update messages from `GET /ws` (docs/System_Architecture.md §4.4).
 * Mirrors FantasyCore `API/LiveAPI.swift`: `{"channel", "sequence", "type",
 * "payload"}`. Payloads the web app never reads (the finished game, the
 * eliminated school) are accepted as-is: those updates only reload data.
 */

/** `"league:<id>"` or `"tournament"`. */
export type LiveChannel = 'tournament' | `league:${string}`

export function leagueChannel(leagueID: Id): LiveChannel {
    return `league:${leagueID}`
}

/** The league ID in a league channel, or `undefined` for the tournament. */
export function leagueIDOf(channel: LiveChannel): Id | undefined {
    return channel.startsWith('league:') ? channel.slice('league:'.length) : undefined
}

const TournamentRound = z.string()

const empty = z.object({})

/** Each event type and its payload. */
const events = {
    subscribed: z.object({ channel: z.string() }),
    unsubscribed: z.object({ channel: z.string() }),
    error: z.object({ reason: z.string() }),
    draftStarted: z.object({ firstPick: DraftSlot.optional(), deadline: IsoDate.optional() }),
    pickMade: DraftPickResponse,
    onTheClock: z.object({ pick: DraftSlot, deadline: IsoDate.optional() }),
    draftComplete: empty,
    rosterChanged: z.object({ teamID: Id }),
    waiversProcessed: z.object({ awarded: z.number().int(), failed: z.number().int() }),
    lineupsUnlocked: z.object({ round: TournamentRound }),
    standingsChanged: empty,
    leagueReset: empty,
    gameStarted: z.object({ gameID: Id, round: TournamentRound, schoolIDs: z.array(Id) }),
    gameFinal: z.unknown(),
    teamEliminated: z.unknown(),
    statCorrected: z.object({ playerID: Id, gameID: Id }),
}

export type LiveEventType = keyof typeof events
export type LiveEvent = {
    [Type in LiveEventType]: { type: Type; payload: z.infer<(typeof events)[Type]> }
}[LiveEventType]

export interface LiveMessage {
    /** Missing for replies to the app's own requests (`error`). */
    channel?: LiveChannel
    /** Counts up by one per channel; a gap means updates were missed. */
    sequence?: number
    event: LiveEvent
}

const Envelope = z.object({
    channel: z.string().optional(),
    sequence: z.number().int().optional(),
    type: z.string(),
    payload: z.unknown(),
})

/**
 * Parses one message, or returns `undefined` for one the app can't read or
 * doesn't know yet (a newer server can add event types).
 */
export function parseLiveMessage(text: string): LiveMessage | undefined {
    let json: unknown
    try {
        json = JSON.parse(text)
    } catch {
        return undefined
    }
    const envelope = Envelope.safeParse(json)
    if (!envelope.success || !(envelope.data.type in events)) {
        return undefined
    }
    const type = envelope.data.type as LiveEventType
    const payload = events[type].safeParse(envelope.data.payload)
    if (!payload.success) {
        return undefined
    }
    const channel = envelope.data.channel
    return {
        channel:
            channel === 'tournament' || channel?.startsWith('league:')
                ? (channel as LiveChannel)
                : undefined,
        sequence: envelope.data.sequence,
        event: { type, payload: payload.data } as LiveEvent,
    }
}

/** What the app sends. Mirrors FantasyCore `LiveRequest`. */
export type LiveRequest =
    | { action: 'subscribe' | 'unsubscribe'; channel: LiveChannel }
    | { action: 'authenticate'; token: string }
