import { act, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { FakeTransport, live } from '@/live/fakeTransport'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp, serverError } from '@/test/renderApp'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]
const league = makeLeague({ id: 'L1', status: 'active', teams })

function school(id: string, name: string, seed: number, isEliminated = false) {
    return { id, name, seed, region: 'East', isEliminated }
}

const oak = school('S1', 'Oak Harbor Tech', 16)
const pine = school('S2', 'Lone Pine State', 16, true)
const silver = school('S3', 'Silver Lake College', 1)

function game(id: string, round: string, status: string, a: object, b: object, extra = {}) {
    return {
        id,
        round,
        tipOff: '2026-03-19T18:00:00Z',
        status,
        teams: [{ school: a }, { school: b }],
        ...extra,
    }
}

/** The First Four finished; the Round of 64 game hasn't tipped off, unless `final`. */
function bracketBody(final = false) {
    return {
        rounds: [
            {
                round: 'firstFour',
                games: [
                    game('G1', 'firstFour', 'final', oak, pine, {
                        teams: [
                            { school: oak, score: 81 },
                            { school: pine, score: 62 },
                        ],
                        winnerID: 'S1',
                    }),
                ],
            },
            {
                round: 'roundOf64',
                games: [
                    final
                        ? game('G2', 'roundOf64', 'final', silver, oak, {
                              teams: [
                                  { school: silver, score: 90 },
                                  { school: oak, score: 70 },
                              ],
                              winnerID: 'S3',
                          })
                        : game('G2', 'roundOf64', 'scheduled', silver, oak),
                ],
            },
            ...(final
                ? [
                      {
                          round: 'roundOf32',
                          games: [game('G3', 'roundOf32', 'scheduled', silver, oak)],
                      },
                  ]
                : []),
        ],
    }
}

const gameDetail = {
    game: game('G1', 'firstFour', 'final', oak, pine, {
        teams: [
            { school: oak, score: 81 },
            { school: pine, score: 62 },
        ],
        winnerID: 'S1',
    }),
    teams: [
        {
            school: oak,
            players: [
                {
                    player: { id: 'P1', name: 'Kai Morgan' },
                    position: 'PG',
                    stats: {
                        points: 24,
                        rebounds: 4,
                        assists: 2,
                        steals: 0,
                        blocks: 0,
                        turnovers: 2,
                    },
                    fantasyPoints: 31.5,
                    fantasyTeamID: 'T1',
                    isStarter: true,
                },
                {
                    player: { id: 'P2', name: 'Ray Ellis' },
                    position: 'C',
                    fantasyTeamID: 'T1',
                    isStarter: false,
                },
            ],
        },
        {
            school: pine,
            players: [
                {
                    player: { id: 'P3', name: 'Theo Park' },
                    position: 'SG',
                    stats: {
                        points: 11,
                        rebounds: 7,
                        assists: 4,
                        steals: 3,
                        blocks: 0,
                        turnovers: 1,
                    },
                    fantasyPoints: 20,
                    fantasyTeamID: 'T2',
                    isStarter: true,
                },
            ],
        },
    ],
}

function bracketPage(
    path: string,
    options: { transport?: FakeTransport; noTournament?: boolean } = {},
) {
    let final = false
    const page = renderApp({
        token: 't',
        path,
        liveTransport: options.transport,
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /tournament/bracket': () =>
                options.noTournament
                    ? serverError(404, 'No tournament has been loaded yet.')
                    : json(bracketBody(final)),
            'GET /leagues/L1/games/G1': () => json(gameDetail),
        }),
    })
    return {
        ...page,
        finishRound() {
            final = true
        },
    }
}

/** Wide screens show every round; jsdom has no `matchMedia`, so tests add one. */
function setScreenWide(wide: boolean) {
    vi.stubGlobal(
        'matchMedia',
        (query: string) =>
            ({
                matches: wide,
                media: query,
                addEventListener: () => undefined,
                removeEventListener: () => undefined,
            }) as unknown as MediaQueryList,
    )
}

afterEach(() => {
    vi.unstubAllGlobals()
})

describe('bracket', () => {
    it('opens on the current round and steps between rounds', async () => {
        bracketPage('/leagues/L1/bracket')
        const user = userEvent.setup()

        expect(await screen.findByRole('heading', { name: 'Round of 64' })).toBeVisible()
        expect(screen.getByText('Round 2 of 2')).toBeVisible()
        expect(screen.getByRole('button', { name: 'Next round' })).toBeDisabled()
        const upcoming = screen.getByRole('link', {
            name: /Silver Lake College vs Oak Harbor Tech/,
        })
        expect(within(upcoming).queryByText('Final')).not.toBeInTheDocument()

        await user.click(screen.getByRole('button', { name: 'Previous round' }))
        expect(screen.getByRole('heading', { name: 'First Four' })).toBeVisible()
        expect(screen.getByText('First Four winners join the Round of 64.')).toBeVisible()
        const played = screen.getByRole('link', { name: /Oak Harbor Tech vs Lone Pine State/ })
        expect(within(played).getByText('Final')).toBeVisible()
        expect(within(played).getByText('81')).toBeVisible()
        // The winner in bold, the loser muted.
        expect(within(played).getByText('Oak Harbor Tech').parentElement).toHaveClass('font-bold')
        expect(within(played).getByText('Lone Pine State').parentElement).toHaveClass(
            'text-muted-foreground',
        )
    })

    it('follows the tournament live, unless the user picked another round', async () => {
        const transport = new FakeTransport()
        const page = bracketPage('/leagues/L1/bracket', { transport })
        expect(await screen.findByRole('heading', { name: 'Round of 64' })).toBeVisible()
        await waitFor(() => expect(transport.sockets).toHaveLength(1))
        act(() => {
            transport.latest.open()
            transport.latest.receive(live.subscribed('tournament', 1))
        })

        page.finishRound()
        act(() => {
            transport.latest.receive(live.event('tournament', 2, 'gameFinal', {}))
        })
        expect(await screen.findByRole('heading', { name: 'Round of 32' })).toBeVisible()
        expect(screen.getByText('Round 3 of 3')).toBeVisible()
    })

    it('keeps a picked round from the address', async () => {
        bracketPage('/leagues/L1/bracket?round=firstFour')

        expect(await screen.findByRole('heading', { name: 'First Four' })).toBeVisible()
        expect(screen.getByText('Round 1 of 2')).toBeVisible()
    })

    it('shows every round side by side on wide screens', async () => {
        setScreenWide(true)
        bracketPage('/leagues/L1/bracket')

        expect(await screen.findByRole('heading', { name: 'First Four' })).toBeVisible()
        expect(screen.getByRole('heading', { name: 'Round of 64' })).toBeVisible()
        expect(screen.queryByRole('button', { name: 'Next round' })).not.toBeInTheDocument()
        expect(screen.getAllByRole('link', { name: /vs/ })).toHaveLength(2)
    })

    it('explains when no tournament is loaded', async () => {
        bracketPage('/leagues/L1/bracket', { noTournament: true })

        expect(await screen.findByText('No tournament has been loaded yet.')).toBeVisible()
    })
})

describe('game detail', () => {
    it('shows both box scores with the user’s players in bold, tagged Starter or Bench', async () => {
        bracketPage('/leagues/L1/bracket?round=firstFour')
        const user = userEvent.setup()
        await user.click(
            await screen.findByRole('link', { name: /Oak Harbor Tech vs Lone Pine State/ }),
        )

        expect(
            await screen.findByRole('heading', { name: 'Oak Harbor Tech vs Lone Pine State' }),
        ).toBeVisible()
        expect(screen.getByRole('heading', { name: '16 Oak Harbor Tech' })).toBeVisible()
        const mine = screen.getByRole('link', { name: 'Kai Morgan' })
        expect(mine).toHaveClass('font-bold')
        expect(mine).toHaveAttribute('href', '/leagues/L1/players/P1')
        expect(screen.getByText('Starter')).toBeVisible()
        expect(screen.getByText('Bench')).toBeVisible()
        expect(screen.getByText('24 PTS, 4 REB, 2 AST, 0 STL, 0 BLK, 2 TO')).toBeVisible()
        expect(screen.getByText('31.5')).toBeVisible()
        expect(screen.getByText('No stats yet')).toBeVisible()
        // Another team's player: not bold, with that team's name.
        expect(screen.getByRole('link', { name: 'Theo Park' })).not.toHaveClass('font-bold')
        expect(screen.getByText(/· Friend’s Five/)).toBeVisible()
        expect(
            screen.getByText('Bold players were on your team when the game tipped off.'),
        ).toBeVisible()

        // Back to the round the user was on (the tab bar has a Bracket link too).
        expect(
            screen
                .getAllByRole('link', { name: 'Bracket' })
                .map((link) => link.getAttribute('href')),
        ).toContain('/leagues/L1/bracket?round=firstFour')
    })
})
