import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]
const league = makeLeague({ id: 'L1', status: 'active', teams })

function player(id: string, name: string, position: string) {
    return {
        id,
        name,
        position,
        school: { id: `S-${id}`, name: `${name} U`, seed: 7, region: 'East', isEliminated: false },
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

const detail = {
    team: teams[0],
    starterPositions: ['PG', 'SG', 'SF', 'PF', 'C'],
    players: [
        { player: player('P1', 'Kai Morgan', 'PG'), starterIndex: 0, isLocked: false },
        { player: player('P2', 'Locked Larry', 'SG'), starterIndex: 1, isLocked: true },
        { player: player('P3', 'Gabe Guard', 'G'), isLocked: false },
        { player: player('P4', 'Cal Center', 'C'), starterIndex: 4, isLocked: false },
    ],
    openSpots: 1,
    contributions: [],
}

function editor(
    handlers: Parameters<typeof fakeAPI>[0] = {},
    user = commish,
    path = '/leagues/L1/team',
) {
    return renderApp({
        token: 't',
        path,
        server: fakeAPI({
            'GET /me': () => json(user),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/teams/T1': () => json(detail),
            'GET /leagues/L1/teams/T1/rounds': () => json({ rounds: [] }),
            ...handlers,
        }),
    })
}

describe('lineup editor', () => {
    it('moves a bench player into a slot and saves the whole lineup', async () => {
        const save = vi.fn((body: unknown) => {
            void body
            return json(detail)
        })
        editor({ 'PUT /leagues/L1/teams/T1/lineup': save })
        const user = userEvent.setup()

        await user.selectOptions(
            await screen.findByLabelText('Change PG starter'),
            'Gabe Guard (G)',
        )
        const bench = within(
            screen.getByRole('heading', { name: 'Bench' }).parentElement as HTMLElement,
        )
        expect(bench.getByText('Kai Morgan')).toBeVisible()
        await user.click(screen.getByRole('button', { name: 'Save lineup' }))

        await waitFor(() => expect(save).toHaveBeenCalledTimes(1))
        expect(save.mock.calls[0]?.[0]).toEqual({
            entries: [
                { playerID: 'P1' },
                { playerID: 'P2', starterIndex: 1 },
                { playerID: 'P3', starterIndex: 0 },
                { playerID: 'P4', starterIndex: 4 },
            ],
        })
    })

    it('shows the server’s reasons when a lineup isn’t allowed, and discards changes', async () => {
        editor({
            'PUT /leagues/L1/teams/T1/lineup': () =>
                json(
                    {
                        error: true,
                        reason: 'That lineup isn’t allowed.',
                        code: 'roster_rejected',
                        details: ['Your bench can have at most 5 players.'],
                    },
                    400,
                ),
        })
        const user = userEvent.setup()

        await user.selectOptions(await screen.findByLabelText('Change C starter'), 'Move to bench')
        await user.click(screen.getByRole('button', { name: 'Save lineup' }))
        const alert = await screen.findByRole('alert')
        expect(alert).toHaveTextContent('That lineup isn’t allowed.')
        expect(alert).toHaveTextContent('Your bench can have at most 5 players.')

        await user.click(screen.getByRole('button', { name: 'Discard changes' }))
        expect(screen.queryByRole('button', { name: 'Save lineup' })).not.toBeInTheDocument()
    })

    it('drops a player after confirming', async () => {
        const drop = vi.fn(() =>
            json({
                ...detail,
                players: detail.players.filter((entry) => entry.player.id !== 'P3'),
            }),
        )
        editor({ 'POST /leagues/L1/teams/T1/drop': drop })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Drop Gabe Guard' }))
        const dialog = await screen.findByRole('alertdialog', { name: 'Drop Gabe Guard?' })
        expect(dialog).toHaveTextContent('can only be added by waiver claim')
        await user.click(within(dialog).getByRole('button', { name: 'Drop Gabe Guard' }))

        expect(drop).toHaveBeenCalledWith({ playerID: 'P3' }, '/leagues/L1/teams/T1/drop')
        await waitFor(() => expect(screen.queryByText('Gabe Guard')).not.toBeInTheDocument())
    })

    it('gives locked players no menu or Drop button', async () => {
        editor()
        await screen.findByText('Locked Larry')
        expect(screen.queryByLabelText('Change SG starter')).not.toBeInTheDocument()
        expect(screen.queryByRole('button', { name: 'Drop Locked Larry' })).not.toBeInTheDocument()
    })

    it('shows other teams without editing', async () => {
        editor({}, friend, '/leagues/L1/team/T1')
        await screen.findByText('Kai Morgan')
        expect(screen.queryByLabelText(/^Change /)).not.toBeInTheDocument()
        expect(screen.queryByRole('button', { name: /^Drop / })).not.toBeInTheDocument()
    })
})
