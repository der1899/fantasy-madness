import { act, screen, waitFor, within } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'
import { FakeTransport, live } from '@/live/fakeTransport'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]
const league = makeLeague({ id: 'L1', status: 'active', teams })

function player(id: string, name: string, position: string, eliminated = false) {
    return {
        id,
        name,
        position,
        school: {
            id: `S-${id}`,
            name: `${name} U`,
            seed: 7,
            region: 'East',
            isEliminated: eliminated,
        },
        seasonAverages: {
            points: 18,
            rebounds: 8,
            assists: 6,
            steals: 1,
            blocks: 0.5,
            turnovers: 2,
        },
        projectedPointsPerGame: 20,
        projectedTournamentPoints: 150,
        isClaimOnly: false,
    }
}

function detail(locked = false) {
    return {
        team: teams[0],
        starterPositions: ['PG', 'SG', 'SF', 'PF', 'C'],
        players: [
            { player: player('P1', 'Kai Morgan', 'PG'), starterIndex: 0, isLocked: locked },
            { player: player('P2', 'Nick Turner', 'SG', true), starterIndex: 1, isLocked: false },
            { player: player('P3', 'Ben Hall', 'C'), isLocked: false },
        ],
        openSpots: 0,
        contributions: [
            {
                player: { id: 'P1', name: 'Kai Morgan' },
                starterPoints: 104.5,
                benchPoints: 0,
                isOnRoster: true,
            },
            {
                player: { id: 'P9', name: 'Old Timer' },
                starterPoints: 33,
                benchPoints: 0,
                isOnRoster: false,
            },
        ],
    }
}
const rounds = {
    rounds: [{ round: 'firstFour', starterPoints: 137.5, benchPoints: 12, players: [] }],
}

function teamPage(path: string, user = commish, transport?: FakeTransport) {
    let locked = false
    const page = renderApp({
        token: 't',
        path,
        liveTransport: transport,
        server: fakeAPI({
            'GET /me': () => json(user),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/teams/T1': () => json(detail(locked)),
            'GET /leagues/L1/teams/T1/rounds': () => json(rounds),
        }),
    })
    return { ...page, lock: () => (locked = true) }
}

describe('team page', () => {
    it('shows starters by slot, the bench, points, dropped players, and points by round', async () => {
        teamPage('/leagues/L1/team')

        expect(await screen.findByRole('heading', { name: 'My Team' })).toBeVisible()
        expect(await screen.findByText('Commish Crew · 137.5 points')).toBeVisible()
        const starters = within(
            screen.getByRole('heading', { name: 'Starters' }).parentElement as HTMLElement,
        )
        const rows = starters.getAllByRole('listitem')
        expect(rows[0]).toHaveTextContent('PG')
        expect(rows[0]).toHaveTextContent('Kai Morgan')
        expect(rows[0]).toHaveTextContent('104.5')
        expect(rows[1]).toHaveTextContent('SG · Nick Turner U · 7 seed · eliminated')
        // The badge reads the slot's full name to screen readers.
        expect(rows[2]).toHaveTextContent('Small forwardEmpty')
        const bench = within(
            screen.getByRole('heading', { name: 'Bench' }).parentElement as HTMLElement,
        )
        expect(bench.getByText('Ben Hall')).toBeVisible()
        expect(screen.getByText('Old Timer')).toBeVisible()
        expect(screen.getByText('First Four')).toBeVisible()
        expect(screen.getByText('· bench 12.0')).toBeVisible()
    })

    it('shows another team under its own name', async () => {
        teamPage('/leagues/L1/team/T1', friend)
        expect(await screen.findByRole('heading', { name: 'Commish Crew' })).toBeVisible()
    })

    it('shows a lock when a live tip-off reloads the team', async () => {
        const transport = new FakeTransport()
        const page = teamPage('/leagues/L1/team', commish, transport)
        expect(await screen.findByText('Kai Morgan')).toBeVisible()
        expect(screen.queryByRole('img', { name: 'Locked' })).not.toBeInTheDocument()
        await waitFor(() => expect(transport.sockets).toHaveLength(1))
        act(() => {
            transport.latest.open()
            transport.latest.receive(live.subscribed('tournament', 1))
        })
        expect(transport.latest.sent).toContainEqual({ action: 'subscribe', channel: 'tournament' })

        page.lock()
        act(() =>
            transport.latest.receive(
                live.event('tournament', 2, 'gameStarted', {
                    gameID: 'G1',
                    round: 'roundOf64',
                    schoolIDs: ['S-P1'],
                }),
            ),
        )

        expect(await screen.findByRole('img', { name: 'Locked' })).toBeVisible()
    })
})
