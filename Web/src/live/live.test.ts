import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { parseLiveMessage, type LiveChannel, type LiveMessage } from '@/api/schemas/live'
import { FakeTransport, live } from './fakeTransport'
import { invalidationsFor } from './invalidation'
import { LiveConnection, type LiveUpdate } from './LiveConnection'
import { SequenceTracker } from './sequenceTracker'

const channel = 'league:L1' as const

function message(json: object): LiveMessage {
    const parsed = parseLiveMessage(JSON.stringify(json))
    if (!parsed) throw new Error('unparseable')
    return parsed
}

describe('SequenceTracker (the iOS cases)', () => {
    it('resyncs on subscribe, delivers the next number, resyncs on a gap, ignores old numbers', () => {
        const tracker = new SequenceTracker()
        expect(tracker.accept(message(live.event(channel, 1, 'standingsChanged')))).toBe('ignore')
        expect(tracker.accept(message(live.subscribed(channel, 5)))).toBe('resync')
        expect(tracker.accept(message(live.event(channel, 6, 'standingsChanged')))).toBe('deliver')
        expect(tracker.accept(message(live.event(channel, 6, 'standingsChanged')))).toBe('ignore')
        expect(tracker.accept(message(live.event(channel, 9, 'standingsChanged')))).toBe('resync')
        expect(tracker.accept(message(live.event(channel, 10, 'standingsChanged')))).toBe('deliver')
        expect(tracker.accept(message({ type: 'error', payload: { reason: 'Nope' } }))).toBe(
            'ignore',
        )
        tracker.reset()
        expect(tracker.accept(message(live.event(channel, 11, 'standingsChanged')))).toBe('ignore')
    })

    it('counts each channel on its own', () => {
        const tracker = new SequenceTracker()
        tracker.accept(message(live.subscribed('tournament', 3)))
        tracker.accept(message(live.subscribed(channel, 40)))
        expect(tracker.accept(message(live.event(channel, 41, 'draftComplete')))).toBe('deliver')
        expect(tracker.accept(message(live.event('tournament', 4, 'standingsChanged')))).toBe(
            'deliver',
        )
    })
})

describe('parseLiveMessage', () => {
    it('reads payloads into typed events', () => {
        expect(message(live.event(channel, 2, 'rosterChanged', { teamID: 'T1' }))).toEqual({
            channel,
            sequence: 2,
            event: { type: 'rosterChanged', payload: { teamID: 'T1' } },
        })
    })

    it('skips unknown event types and unreadable text', () => {
        expect(
            parseLiveMessage(JSON.stringify(live.event(channel, 2, 'somethingNew'))),
        ).toBeUndefined()
        expect(parseLiveMessage('not json')).toBeUndefined()
        expect(
            parseLiveMessage(JSON.stringify(live.event(channel, 2, 'rosterChanged', {}))),
        ).toBeUndefined()
    })
})

describe('LiveConnection', () => {
    let transport: FakeTransport
    let token: string | undefined
    let onLoginRejected: ReturnType<typeof vi.fn<() => void>>

    function connection() {
        return new LiveConnection({
            transport,
            url: 'ws://localhost/ws',
            getToken: () => token,
            onLoginRejected,
        })
    }

    function record(liveConnection: LiveConnection, on: LiveChannel = channel) {
        const updates: LiveUpdate[] = []
        const stop = liveConnection.listen(on, (update) => updates.push(update))
        return { updates, stop }
    }

    beforeEach(() => {
        vi.useFakeTimers()
        transport = new FakeTransport()
        token = 'token-123'
        onLoginRejected = vi.fn<() => void>()
    })

    afterEach(() => {
        vi.useRealTimers()
    })

    it('logs in with the first message, subscribes, and delivers updates in order', () => {
        const liveConnection = connection()
        const { updates } = record(liveConnection)
        expect(transport.sockets).toHaveLength(1)

        transport.latest.open()
        expect(transport.latest.sent).toEqual([
            { action: 'authenticate', token: 'token-123' },
            { action: 'subscribe', channel },
        ])

        transport.latest.receive(live.subscribed(channel, 7))
        transport.latest.receive(live.event(channel, 8, 'draftComplete'))
        transport.latest.receive(live.event(channel, 10, 'standingsChanged'))

        expect(updates).toEqual([
            { kind: 'resync' },
            { kind: 'event', event: { type: 'draftComplete', payload: {} } },
            { kind: 'resync' },
        ])
        expect(liveConnection.getState()).toEqual({ status: 'connected', isReconnecting: false })
    })

    it('subscribes a second channel on the open connection, unsubscribes when it’s left, and closes when nobody listens', () => {
        const liveConnection = connection()
        const league = record(liveConnection)
        transport.latest.open()
        transport.latest.receive(live.subscribed(channel, 1))

        const tournament = record(liveConnection, 'tournament')
        expect(transport.latest.sent.at(-1)).toEqual({ action: 'subscribe', channel: 'tournament' })

        tournament.stop()
        expect(transport.latest.sent.at(-1)).toEqual({
            action: 'unsubscribe',
            channel: 'tournament',
        })

        league.stop()
        expect(transport.latest.closed).toBe(true)
        expect(liveConnection.getState().status).toBe('idle')
        expect(transport.sockets).toHaveLength(1)
    })

    it('subscribes a channel added after the socket opens but before the server answers', () => {
        const liveConnection = connection()
        record(liveConnection)
        transport.latest.open()

        // A second screen starts listening before any message arrives.
        record(liveConnection, 'tournament')

        expect(transport.latest.sent).toEqual([
            { action: 'authenticate', token: 'token-123' },
            { action: 'subscribe', channel },
            { action: 'subscribe', channel: 'tournament' },
        ])
    })

    it('reconnects after a drop, resubscribes, and resyncs, showing Reconnecting meanwhile', () => {
        const liveConnection = connection()
        const { updates } = record(liveConnection)
        transport.latest.open()
        transport.latest.receive(live.subscribed(channel, 1))

        transport.latest.drop()
        expect(liveConnection.getState()).toEqual({
            status: 'waitingToReconnect',
            isReconnecting: true,
        })

        vi.advanceTimersByTime(1000)
        expect(transport.sockets).toHaveLength(2)
        transport.latest.open()
        expect(transport.latest.sent).toEqual([
            { action: 'authenticate', token: 'token-123' },
            { action: 'subscribe', channel },
        ])
        expect(liveConnection.getState().isReconnecting).toBe(true)

        transport.latest.receive(live.subscribed(channel, 4))
        expect(updates).toEqual([{ kind: 'resync' }, { kind: 'resync' }])
        expect(liveConnection.getState()).toEqual({ status: 'connected', isReconnecting: false })
    })

    it('backs off 1, 2, 4, 8, 15, then 30 seconds between tries', () => {
        const liveConnection = connection()
        record(liveConnection)
        const waits: number[] = []
        for (let index = 0; index < 8; index++) {
            transport.latest.drop()
            const before = transport.sockets.length
            let waited = 0
            while (transport.sockets.length === before) {
                vi.advanceTimersByTime(500)
                waited += 500
            }
            waits.push(waited)
        }
        expect(waits).toEqual([1000, 2000, 4000, 8000, 15000, 30000, 30000, 30000])
    })

    it('starts over at 1 second once a connection gets a message', () => {
        const liveConnection = connection()
        record(liveConnection)
        transport.latest.drop()
        vi.advanceTimersByTime(1000)
        transport.latest.drop()
        vi.advanceTimersByTime(2000)
        transport.latest.open()
        transport.latest.receive(live.subscribed(channel, 1))

        transport.latest.drop()
        vi.advanceTimersByTime(999)
        const before = transport.sockets.length
        vi.advanceTimersByTime(1)
        expect(transport.sockets.length).toBe(before + 1)
    })

    it('pauses without reconnecting, and resumes with a fresh connection', () => {
        const liveConnection = connection()
        record(liveConnection)
        transport.latest.open()

        liveConnection.pause()
        expect(transport.latest.closed).toBe(true)
        vi.advanceTimersByTime(60_000)
        expect(transport.sockets).toHaveLength(1)

        liveConnection.resume()
        expect(transport.sockets).toHaveLength(2)
    })

    it('doesn’t connect without a login token', () => {
        token = undefined
        record(connection())
        expect(transport.sockets).toHaveLength(0)
    })

    it('reports a refused login so the app can check it', () => {
        record(connection())
        transport.latest.open()
        transport.latest.drop(1008)
        expect(onLoginRejected).toHaveBeenCalledTimes(1)
    })

    it('ignores messages it can’t read', () => {
        const liveConnection = connection()
        const { updates } = record(liveConnection)
        transport.latest.open()
        transport.latest.receive(live.subscribed(channel, 1))
        transport.latest.receiveText('garbage')
        transport.latest.receive(live.event(channel, 2, 'somethingNew'))
        expect(updates).toEqual([{ kind: 'resync' }])
    })
})

describe('invalidationsFor', () => {
    const event = (type: string, payload: object = {}): LiveUpdate => {
        const parsed = message(live.event(channel, 2, type, payload))
        return { kind: 'event', event: parsed.event }
    }

    it('reloads the whole league and the list on a resync', () => {
        expect(invalidationsFor(channel, { kind: 'resync' })).toEqual([
            { queryKey: ['league', 'L1'] },
            { queryKey: ['leagues'] },
        ])
    })

    it('reloads the league when the draft starts, ends, or the league resets', () => {
        for (const type of ['draftStarted', 'draftComplete', 'leagueReset']) {
            expect(invalidationsFor(channel, event(type))).toEqual([
                { queryKey: ['league', 'L1'] },
                { queryKey: ['leagues'] },
            ])
        }
    })

    it('reloads one team, the players list, and standings when a roster changes', () => {
        expect(invalidationsFor(channel, event('rosterChanged', { teamID: 'T9' }))).toEqual([
            { queryKey: ['league', 'L1', 'team', 'T9'] },
            { queryKey: ['league', 'L1', 'players'] },
            { queryKey: ['league', 'L1', 'standings'] },
        ])
    })

    it('reloads standings and the league itself when standings change', () => {
        expect(invalidationsFor(channel, event('standingsChanged'))).toEqual([
            { queryKey: ['league', 'L1', 'standings'] },
            { queryKey: ['league', 'L1'], exact: true },
        ])
    })

    it('reloads waivers and players after a waiver batch', () => {
        expect(
            invalidationsFor(channel, event('waiversProcessed', { awarded: 2, failed: 1 })),
        ).toEqual([
            { queryKey: ['league', 'L1', 'waivers'] },
            { queryKey: ['league', 'L1', 'players'] },
        ])
    })

    it('reloads the tournament and every league’s teams when a game starts', () => {
        const update: LiveUpdate = {
            kind: 'event',
            event: message(
                live.event('tournament', 3, 'gameStarted', {
                    gameID: 'G1',
                    round: 'roundOf64',
                    schoolIDs: ['S1'],
                }),
            ).event,
        }
        const filters = invalidationsFor('tournament', update)
        expect(filters[0]).toEqual({ queryKey: ['tournament'] })
        const predicate = filters[1]?.predicate
        expect(predicate?.({ queryKey: ['league', 'L7', 'team', 'T1'] } as never)).toBe(true)
        expect(predicate?.({ queryKey: ['league', 'L7', 'waivers'] } as never)).toBe(false)
    })
})
