import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]

function player(id: string, name: string, extra: object = {}) {
    return {
        id,
        name,
        position: 'PG',
        school: {
            id: `S${id}`,
            name: `School ${id}`,
            seed: 3,
            region: 'East',
            isEliminated: false,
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
        ...extra,
    }
}

const freeAgents = {
    total: 4,
    players: [
        player('F1', 'Free Agent'),
        player('F2', 'Waiting Wes', { isClaimOnly: true }),
        player('F3', 'Owned Oscar', { fantasyTeamID: 'T2' }),
        player('F4', 'Gone Gary', {
            school: { id: 'SX', name: 'Out U', seed: 9, region: 'East', isEliminated: true },
        }),
    ],
}

function roster(openSpots: number) {
    return {
        team: teams[0],
        starterPositions: ['PG', 'SG', 'SF', 'PF', 'C'],
        players: [
            { player: player('R1', 'Starter Sam'), starterIndex: 0, isLocked: false },
            { player: player('R2', 'Locked Lou'), starterIndex: 1, isLocked: true },
            { player: player('R3', 'Bench Ben'), isLocked: false },
        ],
        openSpots,
        contributions: [],
    }
}

function playersPage(
    openSpots: number,
    handlers: Parameters<typeof fakeAPI>[0] = {},
    status: 'active' | 'setup' = 'active',
) {
    const league = makeLeague({ id: 'L1', status, teams })
    return renderApp({
        token: 't',
        path: '/leagues/L1/players?show=all',
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/players': () => json(freeAgents),
            'GET /leagues/L1/teams/T1': () => json(roster(openSpots)),
            ...handlers,
        }),
    })
}

describe('adding and claiming players', () => {
    it('adds a player into an open spot after confirming', async () => {
        const add = vi.fn(() => json(roster(0)))
        playersPage(1, { 'POST /leagues/L1/teams/T1/add': add })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Add Free Agent' }))
        const dialog = await screen.findByRole('alertdialog', { name: 'Add Free Agent?' })
        expect(dialog).toHaveTextContent(
            'He goes into an open starting spot he can play, or the bench.',
        )
        await user.click(await within(dialog).findByRole('button', { name: 'Add Free Agent' }))

        expect(add).toHaveBeenCalledWith({ playerID: 'F1' }, '/leagues/L1/teams/T1/add')
        await waitFor(() => expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument())
    })

    it('asks whom to drop when the roster is full, bench first, never a locked player', async () => {
        const add = vi.fn(() => json(roster(0)))
        playersPage(0, { 'POST /leagues/L1/teams/T1/add': add })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Add Free Agent' }))
        const dialog = await screen.findByRole('alertdialog')
        expect(dialog).toHaveTextContent('Your roster is full. Choose someone to drop.')
        const drops = await within(dialog).findAllByRole('button', { name: /^Drop / })
        expect(drops.map((button) => button.getAttribute('aria-label'))).toEqual([
            'Drop Bench Ben',
            'Drop Starter Sam',
        ])

        await user.click(drops[0] as HTMLElement)
        expect(add).toHaveBeenCalledWith(
            { playerID: 'F1', dropPlayerID: 'R3' },
            '/leagues/L1/teams/T1/add',
        )
    })

    it('claims a player in a drop wait and says when claims are processed', async () => {
        const claim = vi.fn(() =>
            json(
                {
                    id: 'C1',
                    teamID: 'T1',
                    addPlayer: { id: 'F2', name: 'Waiting Wes' },
                    dropPlayer: { id: 'R3', name: 'Bench Ben' },
                    submittedAt: '2026-03-20T12:00:00Z',
                    status: 'pending',
                },
                201,
            ),
        )
        playersPage(0, { 'POST /leagues/L1/waiver-claims': claim })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Claim Waiting Wes' }))
        const dialog = await screen.findByRole('alertdialog', { name: 'Claim Waiting Wes?' })
        expect(dialog).toHaveTextContent('can only be added by waiver claim')
        await user.click(await within(dialog).findByRole('button', { name: 'Drop Bench Ben' }))

        expect(claim).toHaveBeenCalledWith(
            { playerID: 'F2', dropPlayerID: 'R3' },
            '/leagues/L1/waiver-claims',
        )
        expect(await within(dialog).findByText(/^Claim submitted\./)).toBeVisible()
    })

    it('offers no pickup for owned or eliminated players', async () => {
        playersPage(1)
        await screen.findByText('Owned Oscar')
        expect(screen.queryByRole('button', { name: 'Add Owned Oscar' })).not.toBeInTheDocument()
        expect(screen.queryByRole('button', { name: 'Add Gone Gary' })).not.toBeInTheDocument()
    })

    it('offers no pickups before the draft is done', async () => {
        playersPage(1, {}, 'setup')
        await screen.findByText('Free Agent')
        expect(screen.queryByRole('button', { name: /^(Add|Claim) / })).not.toBeInTheDocument()
    })
})
