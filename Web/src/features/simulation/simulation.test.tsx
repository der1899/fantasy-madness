import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import { makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp, serverError } from '@/test/renderApp'
import { parseSeed, seedLabel } from './simulation'

const league = makeLeague({ id: 'L1', status: 'active' })

function status(extra: object = {}) {
    return {
        seed: 7,
        simulatedTime: '2027-03-16T22:00:00Z',
        speed: 0,
        eventsPlayed: 3,
        currentRound: 'firstFour',
        nextEventAt: '2027-03-16T22:40:00Z',
        isComplete: false,
        ...extra,
    }
}

const tournament = {
    seed: 7,
    currentRound: 'firstFour',
    isComplete: false,
    firstTipOff: '2027-03-16T22:40:00Z',
    teamCount: 68,
    playerCount: 884,
}

const noTournament = () =>
    json(
        {
            error: true,
            reason: 'No tournament has been loaded yet.',
            code: 'no_tournament',
            details: [],
        },
        404,
    )

function simulationPage(
    path = '/leagues/L1/more/simulation',
    handlers: Parameters<typeof fakeAPI>[0] = {},
) {
    const requests: { path: string; body: unknown }[] = []
    let played = 3
    const page = renderApp({
        token: 't',
        path,
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /admin/sim': () => json(status({ eventsPlayed: played })),
            'GET /tournament': () => json(tournament),
            'POST /admin/sim/advance': (body) => {
                requests.push({ path: 'advance', body })
                played += 1
                return json(status({ eventsPlayed: played }))
            },
            ...handlers,
        }),
    })
    return { ...page, requests }
}

describe('simulation panel', () => {
    it('is linked from More only on a server in simulation mode', async () => {
        simulationPage('/leagues/L1/more')
        expect(await screen.findByRole('link', { name: 'Simulation' })).toBeVisible()
    })

    it('is hidden from More outside simulation mode', async () => {
        simulationPage('/leagues/L1/more', {
            'GET /admin/sim': () => serverError(404, 'We couldn’t find what you were looking for.'),
        })
        expect(await screen.findByRole('link', { name: 'Waivers' })).toBeVisible()
        // Give the status check time to answer.
        await waitFor(() => expect(screen.queryByRole('link', { name: 'Simulation' })).toBeNull())
    })

    it('explains when the server isn’t in simulation mode', async () => {
        simulationPage(undefined, {
            'GET /admin/sim': () => serverError(404, 'We couldn’t find what you were looking for.'),
        })
        expect(
            await screen.findByText(/Simulation tools aren’t turned on for this server/),
        ).toBeVisible()
    })

    it('shows the tournament and moves time forward, reloading after each step', async () => {
        const { requests } = simulationPage()
        const user = userEvent.setup()

        expect(await screen.findByText('First Four')).toBeVisible()
        expect(screen.getByText('3')).toBeVisible()
        expect(screen.getByText('7')).toBeVisible()

        await user.click(screen.getByRole('button', { name: 'Next tip-off or final' }))
        expect(await screen.findByText('4')).toBeVisible()
        expect(requests).toEqual([{ path: 'advance', body: { mode: 'nextEvent' } }])

        await user.clear(screen.getByLabelText('Hours'))
        await user.type(screen.getByLabelText('Hours'), '12')
        await user.click(screen.getByRole('button', { name: 'Forward 12 hours' }))
        await waitFor(() =>
            expect(requests.at(-1)).toEqual({
                path: 'advance',
                body: { mode: 'hours', hours: 12 },
            }),
        )
    })

    it('asks before playing through the championship', async () => {
        const { requests } = simulationPage()
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Through the championship' }))
        const dialog = screen.getByRole('alertdialog')
        expect(within(dialog).getByText('Play the rest of the tournament?')).toBeVisible()
        expect(requests).toEqual([])

        await user.click(
            within(dialog).getByRole('button', { name: 'Play through the championship' }),
        )
        await waitFor(() =>
            expect(requests).toEqual([{ path: 'advance', body: { mode: 'endOfTournament' } }]),
        )
    })

    it('loads a tournament with a short random seed when none is typed', async () => {
        const starts: unknown[] = []
        simulationPage(undefined, {
            'GET /admin/sim': noTournament,
            'GET /tournament': noTournament,
            'POST /admin/sim/start': (body) => {
                starts.push(body)
                return json(tournament, 201)
            },
        })
        const user = userEvent.setup()

        expect(await screen.findByText('No tournament is loaded.')).toBeVisible()
        expect(
            screen.queryByRole('button', { name: 'Next tip-off or final' }),
        ).not.toBeInTheDocument()
        await user.click(screen.getByRole('button', { name: 'Load tournament' }))

        await waitFor(() => expect(starts).toHaveLength(1))
        const seed = (starts[0] as { seed: number }).seed
        expect(seed).toBeGreaterThanOrEqual(1)
        expect(seed).toBeLessThanOrEqual(999_999)
        expect(starts[0]).not.toHaveProperty('force')
    })

    it('asks before a restart that resets leagues, keeping the same seed', async () => {
        const starts: { seed: number; force?: boolean }[] = []
        simulationPage(undefined, {
            'POST /admin/sim/start': (body) => {
                const request = body as { seed: number; force?: boolean }
                starts.push(request)
                return request.force
                    ? json(tournament, 201)
                    : json(
                          {
                              error: true,
                              reason: 'A league has already started drafting. Loading a new tournament will send it back to setup.',
                              code: 'leagues_in_progress',
                              details: [],
                          },
                          409,
                      )
            },
        })
        const user = userEvent.setup()

        await user.type(await screen.findByLabelText('Seed (optional)'), '2026')
        await user.click(screen.getByRole('button', { name: 'Load new tournament' }))
        const dialog = await screen.findByRole('alertdialog')
        expect(within(dialog).getByText(/send it back to setup/)).toBeVisible()

        await user.click(within(dialog).getByRole('button', { name: 'Restart and reset leagues' }))
        await waitFor(() => expect(starts).toEqual([{ seed: 2026 }, { seed: 2026, force: true }]))
    })

    it('checks typed seeds and shows seeds too long to show exactly', async () => {
        expect(parseSeed('')).toBeUndefined()
        expect(parseSeed(' 42 ')).toBe(42)
        expect(parseSeed('4.2')).toBe('invalid')
        expect(parseSeed('99999999999999999999')).toBe('invalid')
        expect(seedLabel(7)).toBe('7')
        expect(seedLabel(1.8e19)).toBe('Random (too long to show)')

        simulationPage()
        const user = userEvent.setup()
        await user.type(await screen.findByLabelText('Seed (optional)'), 'abc')
        expect(screen.getByRole('button', { name: 'Load new tournament' })).toBeDisabled()
        expect(screen.getByText(/Enter a whole number/)).toBeVisible()
    })
})

describe('correcting a box score', () => {
    it('picks a player, then a game, then saves new stats', async () => {
        const corrections: unknown[] = []
        const school = {
            id: 'S1',
            name: 'Oak Harbor Tech',
            seed: 1,
            region: 'East',
            isEliminated: false,
        }
        const player = {
            id: 'P1',
            name: 'Kai Morgan',
            position: 'PG',
            school,
            seasonAverages: {
                points: 18,
                rebounds: 8,
                assists: 6,
                steals: 1,
                blocks: 0,
                turnovers: 2,
            },
            projectedPointsPerGame: 20,
            projectedTournamentPoints: 120,
            isClaimOnly: false,
        }
        const stats = { points: 18, rebounds: 6, assists: 4, steals: 1, blocks: 0, turnovers: 3 }
        simulationPage('/leagues/L1/more/simulation/correct', {
            'GET /leagues/L1/players': () => json({ total: 1, players: [player] }),
            'GET /leagues/L1/players/P1': () =>
                json({
                    player,
                    gameLog: [
                        {
                            gameID: 'G1',
                            round: 'roundOf64',
                            tipOff: '2027-03-19T18:00:00Z',
                            status: 'final',
                            opponent: { ...school, id: 'S2', name: 'Harbor City Tech', seed: 16 },
                            stats,
                            fantasyPoints: 26,
                        },
                    ],
                    pointsByTeam: [],
                }),
            'POST /admin/sim/stat-correction': (body) => {
                corrections.push(body)
                return new Response(null, { status: 204 })
            },
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('link', { name: /Kai Morgan/ }))
        await user.click(
            await screen.findByRole('link', { name: /Round of 64 vs Harbor City Tech/ }),
        )
        const save = screen.getByRole('button', { name: 'Save box score' })
        expect(save).toBeDisabled()

        await user.clear(screen.getByLabelText('Points'))
        await user.type(screen.getByLabelText('Points'), '25')
        await user.click(save)

        await waitFor(() =>
            expect(corrections).toEqual([
                { playerID: 'P1', gameID: 'G1', stats: { ...stats, points: 25 } },
            ]),
        )
        // Back to his games.
        expect(await screen.findByRole('list', { name: 'Games' })).toBeVisible()
    })
})
