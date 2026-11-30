import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import type { LeagueResponse, LeagueSettings } from '@/api/schemas/league'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp, serverError } from '@/test/renderApp'

const twoTeams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false },
]

function settingsPage(league: LeagueResponse, user = commish, patch?: (body: unknown) => Response) {
    return renderApp({
        token: 't',
        path: `/leagues/${league.id}/more/settings`,
        server: fakeAPI({
            'GET /me': () => json(user),
            [`GET /leagues/${league.id}`]: () => json(league),
            [`PATCH /leagues/${league.id}/settings`]: (body) =>
                patch
                    ? patch(body)
                    : json({
                          ...league,
                          settings: (body as { settings: LeagueSettings }).settings,
                      }),
        }),
    })
}

describe('league settings', () => {
    it('lets the commissioner change settings and save', async () => {
        const league = makeLeague({ id: 'L1', teams: twoTeams })
        const patch = vi.fn((body: unknown) =>
            json({ ...league, settings: (body as { settings: LeagueSettings }).settings }),
        )
        settingsPage(league, commish, patch)
        const user = userEvent.setup()
        const save = await screen.findByRole('button', { name: 'Save' })
        expect(save).toBeDisabled()

        await user.click(screen.getByRole('button', { name: 'Increase teams' }))
        await user.selectOptions(screen.getByLabelText('Pick timer'), 'Off')
        await user.clear(screen.getByLabelText('Turnover'))
        await user.type(screen.getByLabelText('Turnover'), '-0.5')
        await user.click(save)

        expect(await screen.findByText('Settings saved.')).toBeVisible()
        const sent = (patch.mock.calls[0]?.[0] as { settings: LeagueSettings }).settings
        expect(sent).toMatchObject({ teamCount: 5, pickTimer: 0 })
        expect(sent.statValues.turnover).toBe(-0.5)
        expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
    })

    it('keeps the team count at or above the teams already in the league', async () => {
        settingsPage(
            makeLeague({
                id: 'L1',
                teams: twoTeams,
                settings: { ...makeLeague({ id: 'x' }).settings, teamCount: 3 },
            }),
        )
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Decrease teams' }))

        const teams = screen.getByRole('group', { name: 'Teams' })
        expect(within(teams).getByText('2')).toBeVisible()
        expect(within(teams).getByRole('button', { name: 'Decrease teams' })).toBeDisabled()
    })

    it('lowers the roster to 6 when the league grows past 16 teams (RULES.md §2)', async () => {
        const base = makeLeague({ id: 'x' }).settings
        settingsPage(makeLeague({ id: 'L1', settings: { ...base, teamCount: 16, rosterSize: 10 } }))
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Increase teams' }))

        expect(
            within(screen.getByRole('group', { name: 'Roster size' })).getByText('6'),
        ).toBeVisible()
    })

    it('won’t save a stat value that isn’t a number', async () => {
        settingsPage(makeLeague({ id: 'L1' }))
        const user = userEvent.setup()

        await user.clear(await screen.findByLabelText('Rebound'))
        await user.type(screen.getByLabelText('Rebound'), 'lots')

        expect(screen.getByText('Enter a number, like 1 or -0.5.')).toBeVisible()
        expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
    })

    it('shows the server’s reasons when settings can’t be saved', async () => {
        settingsPage(makeLeague({ id: 'L1' }), commish, () =>
            json(
                {
                    error: true,
                    reason: 'Some league settings need fixing.',
                    code: 'invalid_settings',
                    details: ['The unlock delay must be 0 to 360 minutes (you chose 400).'],
                },
                400,
            ),
        )
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Increase unlock delay' }))
        await user.click(screen.getByRole('button', { name: 'Save' }))

        const alert = await screen.findByRole('alert')
        expect(alert).toHaveTextContent('Some league settings need fixing.')
        expect(alert).toHaveTextContent(
            'The unlock delay must be 0 to 360 minutes (you chose 400).',
        )
    })

    it('discards changes back to the league’s settings', async () => {
        settingsPage(makeLeague({ id: 'L1' }))
        const user = userEvent.setup()

        await user.clear(await screen.findByLabelText('Point'))
        await user.type(screen.getByLabelText('Point'), '3')
        await user.click(screen.getByRole('button', { name: 'Discard changes' }))

        expect(screen.getByLabelText('Point')).toHaveValue('1')
        expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
    })

    it('shows members the settings read-only', async () => {
        settingsPage(makeLeague({ id: 'L1', inviteCode: undefined }), friend)

        expect(await screen.findByText('Only the commissioner can change settings.')).toBeVisible()
        expect(screen.getByText('10 (5 starters, 5 bench)')).toBeVisible()
        expect(screen.getByText('×0.25 per seed line')).toBeVisible()
        expect(screen.queryByRole('button', { name: 'Save' })).not.toBeInTheDocument()
    })

    it('locks settings for everyone once the draft starts', async () => {
        settingsPage(makeLeague({ id: 'L1', status: 'drafting' }))

        expect(await screen.findByText('Settings locked when the draft started.')).toBeVisible()
    })
})

describe('league setup actions', () => {
    function setupPage(league: LeagueResponse, handlers: Parameters<typeof fakeAPI>[0] = {}) {
        let current = league
        return {
            ...renderApp({
                token: 't',
                path: `/leagues/${league.id}/draft`,
                server: fakeAPI({
                    'GET /me': () => json(commish),
                    'GET /leagues': () => json([current]),
                    [`GET /leagues/${league.id}`]: () => json(current),
                    ...handlers,
                }),
            }),
            setLeague: (next: LeagueResponse) => (current = next),
        }
    }

    it('fills open spots with CPU teams, then allows starting the draft', async () => {
        const full = makeLeague({
            id: 'L1',
            teams: [
                ...twoTeams,
                { id: 'C1', name: 'CPU 1', isCPU: true },
                { id: 'C2', name: 'CPU 2', isCPU: true },
            ],
        })
        setupPage(makeLeague({ id: 'L1', teams: twoTeams }), {
            'POST /leagues/L1/cpu-teams': () => json(full),
        })
        const user = userEvent.setup()
        const start = await screen.findByRole('button', { name: 'Start draft' })
        expect(start).toBeDisabled()
        expect(screen.getByText(/^2 open spots\./)).toBeVisible()

        await user.click(screen.getByRole('button', { name: 'Fill open spots with CPU teams' }))

        expect(await screen.findByText('CPU 2')).toBeVisible()
        expect(screen.getByRole('button', { name: 'Start draft' })).toBeEnabled()
        expect(
            screen.getByRole('button', { name: 'Fill open spots with CPU teams' }),
        ).toBeDisabled()
    })

    it('starts the draft after confirming, and the tab follows the league', async () => {
        const full = makeLeague({
            id: 'L1',
            teams: [
                ...twoTeams,
                { id: 'C1', name: 'CPU 1', isCPU: true },
                { id: 'C2', name: 'CPU 2', isCPU: true },
            ],
        })
        const start = vi.fn(() => {
            page.setLeague({ ...full, status: 'drafting' })
            return json({ status: 'drafting', teams: [], rounds: 10, picks: [], isComplete: false })
        })
        const page = setupPage(full, {
            'POST /leagues/L1/draft/start': start,
            'GET /leagues/L1/draft': () =>
                json({
                    status: 'drafting',
                    teams: full.teams,
                    rounds: 10,
                    picks: [],
                    isComplete: false,
                }),
            'GET /leagues/L1/players': () => json({ total: 0, players: [] }),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Start draft' }))
        const dialog = await screen.findByRole('alertdialog', { name: 'Start the draft?' })
        expect(dialog).toHaveTextContent(
            'League settings lock and the draft order is set at random.',
        )
        await user.click(within(dialog).getByRole('button', { name: 'Start draft' }))

        expect(await screen.findByRole('heading', { name: 'Draft' })).toBeVisible()
        expect(start).toHaveBeenCalledTimes(1)
    })

    it('explains when no tournament is loaded yet', async () => {
        const full = makeLeague({
            id: 'L1',
            teams: [
                ...twoTeams,
                { id: 'C1', name: 'CPU 1', isCPU: true },
                { id: 'C2', name: 'CPU 2', isCPU: true },
            ],
        })
        setupPage(full, {
            'POST /leagues/L1/draft/start': () =>
                json(
                    {
                        error: true,
                        reason: 'No tournament has been loaded yet.',
                        code: 'no_tournament',
                        details: [],
                    },
                    404,
                ),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Start draft' }))
        await user.click(
            within(await screen.findByRole('alertdialog')).getByRole('button', {
                name: 'Start draft',
            }),
        )

        expect(await screen.findByRole('alert')).toHaveTextContent(
            'No tournament has been loaded yet.',
        )
        expect(screen.getByText(/iOS app’s More › Simulation/)).toBeVisible()
    })

    it('replaces the invite code', async () => {
        setupPage(makeLeague({ id: 'L1' }), {
            'POST /leagues/L1/invite-code': () =>
                json(makeLeague({ id: 'L1', inviteCode: 'WXYZ6789' })),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'New code' }))

        expect(await screen.findByText('WXYZ6789')).toBeVisible()
        expect(screen.queryByText('ABCD2345')).not.toBeInTheDocument()
    })

    it('shows the server’s message when CPU teams can’t be added', async () => {
        setupPage(makeLeague({ id: 'L1' }), {
            'POST /leagues/L1/cpu-teams': () =>
                serverError(409, 'This league’s draft has already started.'),
        })
        const user = userEvent.setup()

        await user.click(
            await screen.findByRole('button', { name: 'Fill open spots with CPU teams' }),
        )

        await waitFor(() =>
            expect(screen.getByRole('alert')).toHaveTextContent(
                'This league’s draft has already started.',
            ),
        )
    })
})

describe('More', () => {
    it('links to league settings', async () => {
        const { router } = renderApp({
            token: 't',
            path: '/leagues/L1/more',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues/L1': () => json(makeLeague({ id: 'L1' })),
            }),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('link', { name: /^League settings/ }))

        expect(await screen.findByRole('heading', { name: 'League settings' })).toBeVisible()
        expect(router.state.location.pathname).toBe('/leagues/L1/more/settings')
    })
})
