import { act, screen, waitFor } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'
import { FakeTransport, live } from './fakeTransport'

describe('live updates in a league', () => {
    it('reloads the league when the draft starts elsewhere, and shows Reconnecting after a drop', async () => {
        const transport = new FakeTransport()
        let league = makeLeague({ id: 'L1' })
        const { fetch } = renderApp({
            token: 't',
            path: '/leagues/L1/draft',
            liveTransport: transport,
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([league]),
                'GET /leagues/L1': () => json(league),
                'GET /leagues/L1/draft': () =>
                    json({
                        status: 'drafting',
                        teams: league.teams,
                        rounds: 10,
                        picks: [],
                        isComplete: false,
                    }),
                'GET /leagues/L1/players': () => json({ total: 0, players: [] }),
            }),
        })
        expect(await screen.findByRole('heading', { name: 'League setup' })).toBeVisible()
        await waitFor(() => expect(transport.sockets).toHaveLength(1))

        act(() => {
            transport.latest.open()
            transport.latest.receive(live.subscribed('league:L1', 1))
        })
        expect(transport.latest.sent).toContainEqual({ action: 'subscribe', channel: 'league:L1' })

        // Another window starts the draft.
        league = { ...league, status: 'drafting' }
        act(() => transport.latest.receive(live.event('league:L1', 2, 'draftStarted', {})))
        expect(await screen.findByRole('heading', { name: 'Draft' })).toBeVisible()
        expect(
            fetch.mock.calls.filter(([url]) => url === '/leagues/L1').length,
        ).toBeGreaterThanOrEqual(2)

        act(() => transport.latest.drop())
        expect(await screen.findByText('Reconnecting…')).toBeVisible()
    })
})
