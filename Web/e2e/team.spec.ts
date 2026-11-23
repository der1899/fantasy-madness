import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

interface BracketGame {
    tipOff: string
    status: 'scheduled' | 'inProgress' | 'final'
    teams: { school: { id: string } }[]
}

test('a player locks on My Team when the simulation tips off his game, without a refresh', async ({
    page,
    browserName,
}) => {
    // Advancing the simulation changes the shared test server for every test,
    // so this runs in one browser only.
    test.skip(
        browserName !== 'chromium',
        'Moves the shared simulation forward; one browser is enough.',
    )
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'locks')
    const headers = { Authorization: `Bearer ${token}` }

    // Every school in the next games to tip off. Several games can share a
    // tip-off time, and the simulation starts one of them.
    const bracket = (await (await page.request.get('/tournament/bracket', { headers })).json()) as {
        rounds: { games: BracketGame[] }[]
    }
    const scheduled = bracket.rounds
        .flatMap((round) => round.games)
        .filter((game) => game.status === 'scheduled' && game.teams.length > 0)
    const earliest = scheduled.map((game) => game.tipOff).sort()[0]
    const schoolIDs = scheduled
        .filter((game) => game.tipOff === earliest)
        .flatMap((game) => game.teams.map((team) => team.school.id))
    expect(schoolIDs.length).toBeGreaterThan(0)

    // A 2-team league where First Four games count, so they lock players (RULES.md §6).
    const settings = {
        teamCount: 2,
        rosterSize: 5,
        lineupMode: 'strict',
        statValues: { point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1 },
        seedMultiplier: { isEnabled: true, value: 0.25 },
        countsFirstFour: true,
        pickTimer: 0,
        unlockDelayMinutes: 0,
        dropWaitPeriod: 'untilNextBatch',
    }
    const created = await page.request.post('/leagues', {
        headers,
        data: { name: 'Lock League', teamName: 'Lock Crew', settings },
    })
    const league = (await created.json()) as { id: string; teams: { id: string }[] }
    const myTeamID = league.teams[0]?.id ?? ''
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)

    // On each of our turns, take a player from one of those schools; CPU
    // teams pick on their own, and anything left is auto-picked.
    const chosen: string[] = []
    for (let index = 0; index < 12; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as {
            isComplete: boolean
            currentPick?: { teamID: string }
        }
        if (room.isComplete) break
        const schoolID = schoolIDs[chosen.length]
        if (room.currentPick?.teamID === myTeamID && schoolID) {
            const list = (await (
                await page.request.get(
                    `/leagues/${league.id}/players?available=true&fitsTeam=${myTeamID}&school=${schoolID}&limit=1`,
                    { headers },
                )
            ).json()) as { players: { id: string; name: string }[] }
            const player = list.players[0]
            if (player) {
                const pick = await page.request.post(`/leagues/${league.id}/draft/picks`, {
                    headers,
                    data: { playerID: player.id },
                })
                expect(pick.status()).toBe(200)
                chosen.push(player.name)
                continue
            }
        }
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
        if (room.currentPick?.teamID === myTeamID) chosen.push('')
    }
    const picked = chosen.filter(Boolean)
    expect(picked.length).toBeGreaterThan(0)

    await page.goto(`/leagues/${league.id}/team`)
    await expect(page.getByRole('heading', { name: 'My Team' })).toBeVisible()
    await expect(page.getByText(picked[0] ?? '')).toBeVisible()
    await expect(page.getByRole('img', { name: 'Locked' })).toHaveCount(0)

    // Tip off the next game.
    const advance = await page.request.post('/admin/sim/advance', {
        headers,
        data: { mode: 'nextEvent' },
    })
    expect(advance.status()).toBe(200)

    // One of our players' games has started: he's locked, with no refresh.
    await expect(page.getByRole('img', { name: 'Locked' }).first()).toBeVisible()
    expect(errors).toEqual([])
})
