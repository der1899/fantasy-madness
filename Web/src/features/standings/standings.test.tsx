import { act, screen, waitFor, within } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import type { LeagueResponse } from '@/api/schemas/league'
import { FakeTransport, live } from '@/live/fakeTransport'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

const mine = { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false }
const theirs = { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false }
const teams = [mine, theirs]

function row(team: typeof mine, rank: number, starterPoints: number, extra = {}) {
    return {
        rank,
        team,
        starterPoints,
        benchPoints: 40,
        pointsByRound: [{ round: 'roundOf64', starterPoints, benchPoints: 40 }],
        playersAlive: 6,
        projectedPointsRemaining: 210.25,
        ...extra,
    }
}

function standingsPage(
    status: LeagueResponse['status'],
    standings: () => object,
    transport?: FakeTransport,
) {
    const league = makeLeague({ id: 'L1', status, teams })
    return renderApp({
        token: 't',
        path: '/leagues/L1/draft',
        liveTransport: transport,
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/standings': () => json(standings()),
        }),
    })
}

describe('standings', () => {
    it('ranks teams by starter points and marks the user’s team', async () => {
        standingsPage('active', () => ({
            status: 'active',
            rows: [row(theirs, 1, 320.5), row(mine, 2, 300, { playersAlive: 4 })],
            champions: [],
        }))

        expect(await screen.findByRole('heading', { name: 'Standings' })).toBeVisible()
        const [, first, second] = screen.getAllByRole('row')
        if (!first || !second) throw new Error('Expected two teams')
        expect(within(first).getByRole('link', { name: 'Friend’s Five' })).toHaveAttribute(
            'href',
            '/leagues/L1/team/T2',
        )
        expect(within(first).getByText('320.5')).toBeVisible()
        expect(within(first).getByText('210.3')).toBeVisible()
        expect(within(second).getByRole('link', { name: 'Commish Crew' })).toHaveAttribute(
            'href',
            '/leagues/L1/team',
        )
        expect(within(second).getByText('You')).toBeVisible()
        expect(within(second).getByText('4')).toBeVisible()
        expect(screen.queryByText('Champion')).not.toBeInTheDocument()
    })

    it('names the champion once the tournament is over', async () => {
        standingsPage('complete', () => ({
            status: 'complete',
            rows: [row(mine, 1, 320), row(theirs, 2, 300)],
            champions: ['T1'],
        }))

        const title = await screen.findByText('Champion')
        expect(title.nextElementSibling).toHaveTextContent('Commish Crew')
    })

    it('names co-champions after a tie', async () => {
        standingsPage('complete', () => ({
            status: 'complete',
            rows: [row(mine, 1, 320), row(theirs, 1, 320)],
            champions: ['T1', 'T2'],
        }))

        const title = await screen.findByText('Co-Champions (tie)')
        expect(title.nextElementSibling).toHaveTextContent('Commish Crew and Friend’s Five')
    })

    it('updates live when standings change', async () => {
        const transport = new FakeTransport()
        let points = 300
        standingsPage(
            'active',
            () => ({ status: 'active', rows: [row(mine, 1, points)], champions: [] }),
            transport,
        )
        expect(await screen.findByText('300.0')).toBeVisible()
        await waitFor(() => expect(transport.sockets).toHaveLength(1))
        act(() => {
            transport.latest.open()
            transport.latest.receive(live.subscribed('league:L1', 1))
        })

        points = 345.5
        act(() => {
            transport.latest.receive(live.event('league:L1', 2, 'standingsChanged'))
        })
        expect(await screen.findByText('345.5')).toBeVisible()
    })
})
