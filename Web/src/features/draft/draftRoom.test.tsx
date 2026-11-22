import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp, type FakeServer } from '@/test/renderApp'
import { formatCountdown } from './useCountdown'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
    { id: 'C1', name: 'CPU 1', isCPU: true, draftPosition: 3 },
    { id: 'C2', name: 'CPU 2', isCPU: true, draftPosition: 4 },
]
const league = makeLeague({ id: 'L1', status: 'drafting', teams })

function room(overrides: object = {}) {
    return {
        status: 'drafting',
        teams,
        rounds: 10,
        picks: [],
        currentPick: { round: 1, pickInRound: 1, overall: 1, teamID: 'T1' },
        pickDeadline: new Date(Date.now() + 65_000).toISOString(),
        isComplete: false,
        ...overrides,
    }
}

function player(id: string, name: string, points: number) {
    return {
        id,
        name,
        position: 'PG',
        school: {
            id: `S-${id}`,
            name: 'Riverbend Tech',
            seed: 7,
            region: 'Midwest',
            isEliminated: false,
        },
        seasonAverages: {
            points: 18.2,
            rebounds: 8.5,
            assists: 6,
            steals: 0.8,
            blocks: 0.4,
            turnovers: 0.6,
        },
        projectedPointsPerGame: 20,
        projectedTournamentPoints: points,
        isClaimOnly: false,
    }
}
const available = {
    total: 2,
    players: [player('P1', 'Kai Morgan', 160), player('P2', 'Nick Turner', 150)],
}

function draftRoom(
    user: typeof commish,
    handlers: Record<string, Parameters<typeof fakeAPI>[0][string]> = {},
) {
    const server: FakeServer = fakeAPI({
        'GET /me': () => json(user),
        'GET /leagues': () => json([league]),
        'GET /leagues/L1': () => json(league),
        'GET /leagues/L1/draft': () => json(room()),
        'GET /leagues/L1/players': () => json(available),
        ...handlers,
    })
    return renderApp({ token: 't', path: '/leagues/L1/draft', server })
}

describe('draft room', () => {
    it('lets the user on the clock draft a player after confirming', async () => {
        const pick = vi.fn(() =>
            json(
                room({
                    picks: [
                        {
                            slot: { round: 1, pickInRound: 1, overall: 1, teamID: 'T1' },
                            playerID: 'P1',
                            playerName: 'Kai Morgan',
                            position: 'PG',
                            isAutoPick: false,
                        },
                    ],
                    currentPick: { round: 1, pickInRound: 2, overall: 2, teamID: 'T2' },
                }),
            ),
        )
        const { fetch } = draftRoom(commish, { 'POST /leagues/L1/draft/picks': pick })
        const user = userEvent.setup()

        expect(await screen.findByText('You’re on the clock')).toBeVisible()
        await user.click(await screen.findByRole('button', { name: 'Draft Kai Morgan' }))
        const dialog = await screen.findByRole('alertdialog', { name: 'Draft Kai Morgan?' })
        expect(dialog).toHaveTextContent('PG · Riverbend Tech (7 seed) · 160.0 projected points')
        await user.click(within(dialog).getByRole('button', { name: 'Draft Kai Morgan' }))

        expect(pick).toHaveBeenCalledWith({ playerID: 'P1' }, '/leagues/L1/draft/picks')
        const card = await screen.findByRole('group', { name: 'On the clock' })
        await waitFor(() => expect(card).toHaveTextContent('Friend’s Five'))
        expect(card).toHaveTextContent('Your next pick is 6 picks away.')
        expect(screen.queryByRole('button', { name: 'Draft Nick Turner' })).not.toBeInTheDocument()
        expect(
            fetch.mock.calls.filter(([url]) => String(url).startsWith('/leagues/L1/players'))
                .length,
        ).toBeGreaterThanOrEqual(2)
    })

    it('shows other members who’s picking and how far away their turn is, without Draft buttons', async () => {
        draftRoom(friend)

        const card = await screen.findByRole('group', { name: 'On the clock' })
        expect(card).toHaveTextContent('On the clock')
        expect(card).toHaveTextContent('Commish Crew')
        expect(card).toHaveTextContent('Round 1 · Pick 1 · #1')
        expect(card).toHaveTextContent('Your next pick is 1 pick away.')
        expect(await screen.findByText('Kai Morgan')).toBeVisible()
        expect(screen.queryByRole('button', { name: /^Draft / })).not.toBeInTheDocument()
    })

    it('shows the server’s reason for a refused pick and reloads the draft', async () => {
        const getDraft = vi.fn(() => json(room()))
        draftRoom(commish, {
            'GET /leagues/L1/draft': getDraft,
            'POST /leagues/L1/draft/picks': () =>
                json(
                    {
                        error: true,
                        reason: 'That player has already been drafted.',
                        code: 'draft_rejected',
                        details: [],
                    },
                    409,
                ),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Draft Kai Morgan' }))
        await user.click(
            within(await screen.findByRole('alertdialog')).getByRole('button', {
                name: 'Draft Kai Morgan',
            }),
        )

        expect(await screen.findByRole('alert')).toHaveTextContent(
            'That player has already been drafted.',
        )
        await waitFor(() => expect(getDraft).toHaveBeenCalledTimes(2))
    })

    it('counts down to the deadline, or says there’s no timer', async () => {
        draftRoom(commish)
        expect(await screen.findByLabelText(/^6[45] seconds left$/)).toBeVisible()
    })

    it('says when there’s no pick timer', async () => {
        draftRoom(commish, {
            'GET /leagues/L1/draft': () => json(room({ pickDeadline: undefined })),
        })
        expect(await screen.findByText('No timer')).toBeVisible()
    })

    it('lets the commissioner auto-pick for the team on the clock', async () => {
        const autoPick = vi.fn(() =>
            json(room({ currentPick: { round: 1, pickInRound: 4, overall: 4, teamID: 'C2' } })),
        )
        draftRoom(commish, {
            'GET /leagues/L1/draft': () =>
                json(room({ currentPick: { round: 1, pickInRound: 3, overall: 3, teamID: 'C1' } })),
            'POST /leagues/L1/draft/force-autopick': autoPick,
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Auto-pick for CPU 1' }))
        const dialog = await screen.findByRole('alertdialog', {
            name: 'Auto-pick for the team on the clock?',
        })
        await user.click(within(dialog).getByRole('button', { name: 'Auto-pick' }))

        expect(autoPick).toHaveBeenCalledTimes(1)
        expect(await screen.findByRole('button', { name: 'Auto-pick for CPU 2' })).toBeVisible()
    })

    it('doesn’t offer auto-pick to members', async () => {
        draftRoom(friend)
        await screen.findByRole('group', { name: 'On the clock' })
        expect(screen.queryByRole('button', { name: /^Auto-pick/ })).not.toBeInTheDocument()
    })

    it('searches the player list once typing pauses', async () => {
        const list = vi.fn((_: unknown, path: string) =>
            json(
                path.includes('search=kai')
                    ? { total: 1, players: [available.players[0]] }
                    : available,
            ),
        )
        const { fetch } = draftRoom(commish, { 'GET /leagues/L1/players': list })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Search players'), 'kai')

        await waitFor(() => expect(screen.queryByText('Nick Turner')).not.toBeInTheDocument())
        const searches = fetch.mock.calls
            .map(([url]) => String(url))
            .filter((url) => url.includes('search='))
        expect(searches).toEqual([expect.stringContaining('search=kai')])
        expect(searches[0]).toContain('available=true')
        expect(searches[0]).toContain('fitsTeam=T1')
    })

    it('says when the draft is complete', async () => {
        draftRoom(commish, {
            'GET /leagues/L1/draft': () =>
                json(room({ currentPick: undefined, pickDeadline: undefined, isComplete: true })),
        })
        expect(await screen.findByText('The draft is complete.')).toBeVisible()
    })
})

describe('formatCountdown', () => {
    it.each([
        [65, '1:05'],
        [9, '0:09'],
        [0, '0:00'],
    ])('shows %i seconds as %s', (seconds, text) => {
        expect(formatCountdown(seconds)).toBe(text)
    })
})
