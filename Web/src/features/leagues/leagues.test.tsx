import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import type { LeagueResponse } from '@/api/schemas/league'
import { commish, fakeAPI, json, renderApp, serverError } from '@/test/renderApp'
import { rememberLeague } from './selectedLeague'

const friend = { id: '00000000-0000-0000-0000-000000000009', username: 'friend' }

function makeLeague(overrides: Partial<LeagueResponse> & { id: string }): LeagueResponse {
    return {
        name: 'Office Pool',
        status: 'setup',
        commissionerUserID: commish.id,
        settings: {
            teamCount: 4,
            rosterSize: 10,
            lineupMode: 'strict',
            statValues: { point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1 },
            seedMultiplier: { isEnabled: true, value: 0.25 },
            countsFirstFour: false,
            pickTimer: 60,
            unlockDelayMinutes: 0,
            dropWaitPeriod: 'untilNextBatch',
        },
        teams: [{ id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false }],
        inviteCode: 'ABCD2345',
        ...overrides,
    }
}

const officePool = makeLeague({ id: 'L1' })
const secondLeague = makeLeague({ id: 'L2', name: 'Second League' })

function preview(overrides: Partial<{ canJoin: boolean; status: LeagueResponse['status'] }> = {}) {
    return {
        leagueID: 'L1',
        name: 'Office Pool',
        status: 'setup',
        commissionerUsername: 'commish',
        settings: officePool.settings,
        teamCount: 1,
        canJoin: true,
        ...overrides,
    }
}

describe('home', () => {
    it('welcomes someone with no leagues', async () => {
        renderApp({
            token: 't',
            server: fakeAPI({ 'GET /me': () => json(commish), 'GET /leagues': () => json([]) }),
        })

        expect(await screen.findByRole('heading', { name: 'No leagues yet' })).toBeVisible()
        expect(screen.getByRole('link', { name: 'Create league' })).toHaveAttribute(
            'href',
            '/leagues/new',
        )
        expect(screen.getByRole('link', { name: 'Join with code' })).toHaveAttribute(
            'href',
            '/join',
        )
    })

    it('opens the league the user had open last, on My Team', async () => {
        rememberLeague(commish.id, 'L2')
        const { router } = renderApp({
            token: 't',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([officePool, secondLeague]),
                'GET /leagues/L2': () => json(secondLeague),
            }),
        })

        expect(
            await screen.findByRole('button', { name: 'League: Second League. Switch league' }),
        ).toBeVisible()
        expect(await screen.findByRole('heading', { name: 'My Team' })).toBeVisible()
        expect(router.state.location.pathname).toBe('/leagues/L2/team')
    })

    it('opens the first league when the remembered one is gone', async () => {
        rememberLeague(commish.id, 'GONE')
        const { router } = renderApp({
            token: 't',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([officePool]),
                'GET /leagues/L1': () => json(officePool),
            }),
        })

        await waitFor(() => expect(router.state.location.pathname).toBe('/leagues/L1/team'))
    })

    it('offers Try again when the leagues can’t load', async () => {
        renderApp({
            token: 't',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => serverError(500, 'Something went wrong. Please try again.'),
            }),
        })

        expect(
            await screen.findByRole('heading', { name: 'Couldn’t load your leagues' }),
        ).toBeVisible()
        expect(screen.getByRole('button', { name: 'Try again' })).toBeVisible()
    })
})

describe('creating a league', () => {
    it('creates the league and opens its setup with the invite link', async () => {
        const created = makeLeague({ id: 'NEW', name: 'Family Bracket' })
        const createLeague = vi.fn(() => json(created, 201))
        const { router } = renderApp({
            token: 't',
            path: '/leagues/new',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([created]),
                'POST /leagues': createLeague,
                'GET /leagues/NEW': () => json(created),
            }),
        })
        const user = userEvent.setup()
        const button = await screen.findByRole('button', { name: 'Create league' })
        expect(button).toBeDisabled()

        await user.type(screen.getByLabelText('League name'), ' Family Bracket ')
        await user.type(screen.getByLabelText('Your team name'), 'Commish Crew')
        await user.click(button)

        expect(await screen.findByRole('heading', { name: 'League setup' })).toBeVisible()
        expect(router.state.location.pathname).toBe('/leagues/NEW/draft')
        expect(createLeague).toHaveBeenCalledWith(
            { name: 'Family Bracket', teamName: 'Commish Crew' },
            '/leagues',
        )
        expect(screen.getByText('ABCD2345')).toBeVisible()
        expect(screen.getByText('http://localhost:3000/join/ABCD2345')).toBeVisible()
    })

    it('shows the server’s reason when the league can’t be created', async () => {
        renderApp({
            token: 't',
            path: '/leagues/new',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'POST /leagues': () => serverError(400, 'League name must be 1–50 characters.'),
            }),
        })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('League name'), 'x'.repeat(60))
        await user.type(screen.getByLabelText('Your team name'), 'Crew')
        await user.click(screen.getByRole('button', { name: 'Create league' }))

        expect(await screen.findByRole('alert')).toHaveTextContent(
            'League name must be 1–50 characters.',
        )
    })
})

describe('joining a league', () => {
    it('looks up a typed code, in any case', async () => {
        const { router } = renderApp({
            token: 't',
            path: '/join',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([]),
                'GET /invites/ABCD2345': () => json(preview()),
            }),
        })
        const user = userEvent.setup()
        const lookUp = await screen.findByRole('button', { name: 'Look up' })

        await user.type(screen.getByLabelText('Invite code'), 'abcd234')
        expect(lookUp).toBeDisabled()
        await user.type(screen.getByLabelText('Invite code'), '5')
        await user.click(lookUp)

        expect(await screen.findByRole('heading', { name: 'Office Pool' })).toBeVisible()
        expect(router.state.location.pathname).toBe('/join/ABCD2345')
    })

    it('shows the league, then joins with a team name', async () => {
        const joined = makeLeague({
            id: 'L1',
            inviteCode: undefined,
            teams: [
                ...officePool.teams,
                { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false },
            ],
        })
        const join = vi.fn(() => json(joined))
        const { router } = renderApp({
            token: 't',
            path: '/join/ABCD2345',
            server: fakeAPI({
                'GET /me': () => json(friend),
                'GET /leagues': () => json([]),
                'GET /invites/ABCD2345': () => json(preview()),
                'POST /invites/ABCD2345/join': join,
                'GET /leagues/L1': () => json(joined),
            }),
        })
        const user = userEvent.setup()

        expect(await screen.findByText('commish')).toBeVisible()
        expect(screen.getByText('1 of 4')).toBeVisible()
        expect(screen.getByText('×0.25 per seed line')).toBeVisible()

        await user.type(screen.getByLabelText('Your team name'), 'Friend’s Five')
        await user.click(screen.getByRole('button', { name: 'Join league' }))

        await waitFor(() => expect(router.state.location.pathname).toBe('/leagues/L1/team'))
        expect(join).toHaveBeenCalledWith({ teamName: 'Friend’s Five' }, '/invites/ABCD2345/join')
    })

    it('shows the server’s message for a code that doesn’t work', async () => {
        renderApp({
            token: 't',
            path: '/join/NOPE2345',
            server: fakeAPI({
                'GET /me': () => json(friend),
                'GET /leagues': () => json([]),
                'GET /invites/NOPE2345': () =>
                    json(
                        {
                            error: true,
                            reason: 'That invite code isn’t valid. Ask the commissioner for a new one.',
                            code: 'invalid_invite',
                            details: [],
                        },
                        404,
                    ),
            }),
        })

        expect(await screen.findByRole('alert')).toHaveTextContent(
            'That invite code isn’t valid. Ask the commissioner for a new one.',
        )
        expect(screen.getByRole('link', { name: 'Enter a different code' })).toHaveAttribute(
            'href',
            '/join',
        )
    })

    it('says when the league is full or already drafting', async () => {
        renderApp({
            token: 't',
            path: '/join/ABCD2345',
            server: fakeAPI({
                'GET /me': () => json(friend),
                'GET /leagues': () => json([]),
                'GET /invites/ABCD2345': () =>
                    json(preview({ canJoin: false, status: 'drafting' })),
            }),
        })

        expect(await screen.findByText('This league has already started drafting.')).toBeVisible()
        expect(screen.queryByLabelText('Your team name')).not.toBeInTheDocument()
    })

    it('says when the user is already in the league', async () => {
        renderApp({
            token: 't',
            path: '/join/ABCD2345',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([officePool]),
                'GET /invites/ABCD2345': () => json(preview()),
            }),
        })

        expect(await screen.findByText('You’re already in this league.')).toBeVisible()
        expect(screen.getByRole('link', { name: 'Open league' })).toHaveAttribute(
            'href',
            '/leagues/L1',
        )
    })
})

describe('inside a league', () => {
    it('explains a league the user can’t see and forgets it', async () => {
        rememberLeague(commish.id, 'L9')
        renderApp({
            token: 't',
            path: '/leagues/L9/team',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues/L9': () => serverError(404, 'League not found.'),
            }),
        })

        expect(
            await screen.findByRole('heading', { name: 'We couldn’t find that league' }),
        ).toBeVisible()
        expect(screen.getByRole('alert')).toHaveTextContent('League not found.')
        await waitFor(() => expect(localStorage.length).toBe(0))
    })

    it('switches leagues from the menu', async () => {
        const { router } = renderApp({
            token: 't',
            path: '/leagues/L1/draft',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([officePool, secondLeague]),
                'GET /leagues/L1': () => json(officePool),
                'GET /leagues/L2': () => json(secondLeague),
            }),
        })
        const user = userEvent.setup()

        await user.click(
            await screen.findByRole('button', { name: 'League: Office Pool. Switch league' }),
        )
        await user.click(await screen.findByRole('menuitemradio', { name: 'Second League' }))

        await waitFor(() => expect(router.state.location.pathname).toBe('/leagues/L2/team'))
        expect(localStorage.getItem(`fantasyMadness.selectedLeague.${commish.id}`)).toBe('L2')
    })

    it('names the Draft tab Standings once the draft is over', async () => {
        const active = makeLeague({ id: 'L1', status: 'active' })
        renderApp({
            token: 't',
            path: '/leagues/L1/team',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues/L1': () => json(active),
            }),
        })

        const tabs = within(await screen.findByRole('navigation', { name: 'League' }))
        expect(tabs.getAllByRole('link').map((link) => link.textContent)).toEqual([
            'My Team',
            'Players',
            'Standings',
            'Bracket',
            'More',
        ])
    })

    it('shows members the teams and that they’re waiting for the commissioner, without the code', async () => {
        const memberView = makeLeague({
            id: 'L1',
            inviteCode: undefined,
            teams: [
                ...officePool.teams,
                { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false },
                { id: 'T3', name: 'CPU 1', isCPU: true },
            ],
        })
        renderApp({
            token: 't',
            path: '/leagues/L1/draft',
            server: fakeAPI({
                'GET /me': () => json(friend),
                'GET /leagues/L1': () => json(memberView),
            }),
        })

        expect(
            await screen.findByText('Waiting for the commissioner to start the draft.'),
        ).toBeVisible()
        expect(screen.getByText('3 of 4')).toBeVisible()
        expect(screen.getByText('1 open spot.', { exact: false })).toBeVisible()
        const friendRow = screen.getByText('Friend’s Five').closest('li')
        expect(friendRow && within(friendRow).getByText('You')).toBeVisible()
        expect(screen.queryByRole('button', { name: /Copy invite link/ })).not.toBeInTheDocument()
    })

    it('lets the commissioner copy the invite link', async () => {
        renderApp({
            token: 't',
            path: '/leagues/L1/draft',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues/L1': () => json(officePool),
            }),
        })
        // user-event provides the clipboard for the test.
        const user = userEvent.setup()

        await user.click(
            await screen.findByRole('button', { name: 'Copy invite link for Office Pool' }),
        )

        expect(await screen.findByText(/^Copied\./)).toBeVisible()
        expect(await navigator.clipboard.readText()).toBe('http://localhost:3000/join/ABCD2345')
    })
})
