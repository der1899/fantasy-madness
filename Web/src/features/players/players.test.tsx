import { act, fireEvent, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]
const league = makeLeague({ id: 'L1', status: 'active', teams })

function player(index: number, extra: object = {}) {
    return {
        id: `P${index}`,
        name: `Player ${index}`,
        position: 'PG',
        school: {
            id: `S${index}`,
            name: `School ${index}`,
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
        projectedTournamentPoints: 200 - index,
        isClaimOnly: false,
        ...extra,
    }
}

/** 60 players, answering `offset` and `limit` like the server. */
function playerList(_: unknown, path: string) {
    const query = new URLSearchParams(path.split('?')[1])
    const offset = Number(query.get('offset') ?? 0)
    const limit = Number(query.get('limit') ?? 50)
    const all = Array.from({ length: 60 }, (_, index) =>
        player(index + 1, index === 0 ? { fantasyTeamID: 'T2' } : {}),
    )
    return json({ total: all.length, players: all.slice(offset, offset + limit) })
}

function playersPage(path = '/leagues/L1/players') {
    return renderApp({
        token: 't',
        path,
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/players': playerList,
            'GET /leagues/L1/players/P1': () =>
                json({
                    player: player(1, { fantasyTeamID: 'T2' }),
                    gameLog: [
                        {
                            gameID: 'G1',
                            round: 'roundOf64',
                            tipOff: '2026-03-19T18:00:00Z',
                            status: 'final',
                            opponent: {
                                id: 'S9',
                                name: 'Rival U',
                                seed: 14,
                                region: 'East',
                                isEliminated: true,
                            },
                            stats: {
                                points: 20,
                                rebounds: 7,
                                assists: 5,
                                steals: 2,
                                blocks: 1,
                                turnovers: 3,
                            },
                            fantasyPoints: 32,
                        },
                    ],
                    pointsByTeam: [
                        {
                            teamID: 'T2',
                            teamName: 'Friend’s Five',
                            starterPoints: 32,
                            benchPoints: 0,
                        },
                    ],
                }),
        }),
    })
}

function requestedPaths(fetch: ReturnType<typeof renderApp>['fetch']): string[] {
    return fetch.mock.calls
        .map(([url]) => String(url))
        .filter((url) => url.startsWith('/leagues/L1/players?'))
}

describe('players page', () => {
    it('lists free agents first, names owners, and loads 50 more at a time', async () => {
        const { fetch } = playersPage()
        const user = userEvent.setup()

        expect(await screen.findByText('Player 1')).toBeVisible()
        expect(screen.getByText(/Friend’s Five/)).toBeVisible()
        expect(screen.getByText('Showing 50 of 60')).toBeVisible()
        expect(requestedPaths(fetch)[0]).toContain('available=true')

        await user.click(screen.getByRole('button', { name: 'Load more' }))
        expect(await screen.findByText('Player 60')).toBeVisible()
        expect(screen.getByText('Showing 60 of 60')).toBeVisible()
        expect(screen.queryByRole('button', { name: 'Load more' })).not.toBeInTheDocument()
        expect(requestedPaths(fetch).at(-1)).toContain('offset=50')
    })

    it('keeps every filter when several change before the page updates', async () => {
        const { router } = playersPage()
        await screen.findByText('Player 1')

        // All in one go, with no screen update in between.
        act(() => {
            fireEvent.click(screen.getByRole('button', { name: 'All' }))
            fireEvent.click(screen.getByRole('button', { name: 'C, Center' }))
            fireEvent.click(screen.getByLabelText('Hide eliminated'))
        })

        await waitFor(() =>
            expect(Object.fromEntries(new URLSearchParams(router.state.location.search))).toEqual({
                show: 'all',
                position: 'C',
                hideEliminated: 'true',
            }),
        )
    })

    it('puts filters in the URL and sends them to the server', async () => {
        const { fetch, router } = playersPage()
        const user = userEvent.setup()
        await screen.findByText('Player 1')

        await user.click(screen.getByRole('button', { name: 'On rosters' }))
        await user.click(screen.getByRole('button', { name: 'C, Center' }))
        await user.click(screen.getByLabelText('Hide eliminated'))
        await user.type(screen.getByLabelText('Search players'), 'school 2')

        await waitFor(() => expect(router.state.location.search).toContain('search=school+2'))
        const search = new URLSearchParams(router.state.location.search)
        expect(Object.fromEntries(search)).toEqual({
            show: 'rostered',
            position: 'C',
            hideEliminated: 'true',
            search: 'school 2',
        })
        await waitFor(() => {
            const last = requestedPaths(fetch).at(-1) ?? ''
            expect(last).toContain('available=false')
            expect(last).toContain('position=C')
            expect(last).toContain('eliminated=false')
            expect(last).toContain('search=school+2')
        })
    })

    it('restores filters from the URL, as after a refresh or Back', async () => {
        const { fetch } = playersPage('/leagues/L1/players?show=all&position=C')
        await screen.findByText('Player 1')

        expect(screen.getByRole('button', { name: 'All' })).toHaveAttribute('aria-pressed', 'true')
        expect(screen.getByRole('button', { name: 'C, Center' })).toHaveAttribute(
            'aria-pressed',
            'true',
        )
        const first = requestedPaths(fetch)[0] ?? ''
        expect(first).toContain('position=C')
        expect(first).not.toContain('available=')
    })

    it('opens a player’s game log and points by team', async () => {
        const user = userEvent.setup()
        playersPage()

        await user.click(await screen.findByRole('link', { name: /^Point guard Player 1 / }))

        expect(await screen.findByRole('heading', { name: 'Player 1' })).toBeVisible()
        expect(screen.getByText('Round of 64 vs Rival U')).toBeVisible()
        expect(screen.getByText(/Final · 20 PTS, 7 REB/)).toBeVisible()
        expect(screen.getAllByText('32.0').length).toBeGreaterThan(0)
        expect(screen.getAllByText('Friend’s Five').length).toBeGreaterThan(0)
    })
})
