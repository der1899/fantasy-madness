import { expect, test, type Page } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

// Every test that moves the shared simulation forward lives in this file, so
// they run one after another, never at the same time, in one browser only.

interface BracketGame {
    id: string
    round: string
    tipOff: string
    status: 'scheduled' | 'inProgress' | 'final'
    teams: { school: { id: string; name: string } }[]
}

interface Bracket {
    rounds: { games: BracketGame[] }[]
}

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

/**
 * Resolves once `page`'s live connection has joined `channel`. Start it
 * before the page loads; updates sent before then would be missed.
 */
function subscribed(page: Page, channel: string): Promise<unknown> {
    return page.waitForEvent('websocket').then((socket) =>
        socket.waitForEvent('framereceived', {
            predicate: (frame) => {
                const text = String(frame.payload)
                return text.includes('"subscribed"') && text.includes(`"channel":"${channel}"`)
            },
        }),
    )
}

/**
 * Creates a 2-team league with a CPU team and drafts it. On each of our
 * turns we take a player from the next of `schoolIDs`; anything left is
 * auto-picked. Returns the league, our team, and the names we chose.
 */
async function draftedLeague(
    page: Page,
    headers: Record<string, string>,
    name: string,
    schoolIDs: string[],
    countsFirstFour: boolean,
) {
    const created = await page.request.post('/leagues', {
        headers,
        data: { name, teamName: `${name} Crew`, settings: { ...settings, countsFirstFour } },
    })
    const league = (await created.json()) as { id: string; teams: { id: string }[] }
    const myTeamID = league.teams[0]?.id ?? ''
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)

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
    return { leagueID: league.id, myTeamID, picked: chosen.filter(Boolean) }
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
    const bracket = (await (
        await page.request.get('/tournament/bracket', { headers })
    ).json()) as Bracket
    const scheduled = bracket.rounds
        .flatMap((round) => round.games)
        .filter((game) => game.status === 'scheduled' && game.teams.length > 0)
    const earliest = scheduled.map((game) => game.tipOff).sort()[0]
    const schoolIDs = scheduled
        .filter((game) => game.tipOff === earliest)
        .flatMap((game) => game.teams.map((team) => team.school.id))
    expect(schoolIDs.length).toBeGreaterThan(0)

    // A 2-team league where First Four games count, so they lock players (RULES.md §6).
    const { leagueID, picked } = await draftedLeague(page, headers, 'Lock League', schoolIDs, true)
    expect(picked.length).toBeGreaterThan(0)

    const live = subscribed(page, 'tournament')
    await page.goto(`/leagues/${leagueID}/team`)
    await expect(page.getByRole('heading', { name: 'My Team' })).toBeVisible()
    await expect(page.getByText(picked[0] ?? '')).toBeVisible()
    await expect(page.getByRole('img', { name: 'Locked' })).toHaveCount(0)
    await live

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

test('playing a game updates the bracket and standings live', async ({ page, browserName }) => {
    test.skip(
        browserName !== 'chromium',
        'Moves the shared simulation forward; one browser is enough.',
    )
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'standings')
    const headers = { Authorization: `Bearer ${token}` }
    const bracketNow = async () =>
        (await (await page.request.get('/tournament/bracket', { headers })).json()) as Bracket

    // The game that will finish first: one already going, or the next to tip off.
    const games = (await bracketNow()).rounds.flatMap((round) => round.games)
    const game =
        games.find((entry) => entry.status === 'inProgress') ??
        games
            .filter((entry) => entry.status === 'scheduled' && entry.teams.length === 2)
            .sort((a, b) => a.tipOff.localeCompare(b.tipOff))[0]
    expect(game?.round).toBe('firstFour')
    if (!game) return
    const matchup = game.teams.map((team) => team.school.name).join(' vs ')

    // A player from each school, so one of ours is knocked out when it ends.
    // First Four games don't count here, so the draft is allowed even after
    // the lock test tipped one off.
    const { leagueID, myTeamID, picked } = await draftedLeague(
        page,
        headers,
        'Standings League',
        game.teams.map((team) => team.school.id),
        false,
    )
    expect(picked).toHaveLength(2)
    const alive = async () => {
        const standings = (await (
            await page.request.get(`/leagues/${leagueID}/standings`, { headers })
        ).json()) as { rows: { team: { id: string }; playersAlive: number }[] }
        return standings.rows.find((row) => row.team.id === myTeamID)?.playersAlive
    }
    const aliveBefore = await alive()

    // The standings on this page, the bracket on a second one.
    const standingsLive = subscribed(page, `league:${leagueID}`)
    await page.goto(`/leagues/${leagueID}/draft`)
    await expect(page.getByRole('heading', { name: 'Standings' })).toBeVisible()
    const myRow = page.getByRole('row').filter({ hasText: 'You' })
    await expect(myRow.getByRole('cell').nth(4)).toHaveText(String(aliveBefore))
    const bracketPage = await page.context().newPage()
    const bracketLive = subscribed(bracketPage, 'tournament')
    await bracketPage.goto(`/leagues/${leagueID}/bracket`)
    const card = bracketPage.getByRole('link', {
        name: new RegExp(`^${matchup.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}, First Four:`),
    })
    await expect(card).toBeVisible()
    await expect(card).not.toContainText('Final')
    await Promise.all([standingsLive, bracketLive])

    // Play on until that game is final.
    for (let step = 0; step < 20; step++) {
        const status = (await bracketNow()).rounds
            .flatMap((round) => round.games)
            .find((entry) => entry.id === game.id)?.status
        if (status === 'final') break
        const advance = await page.request.post('/admin/sim/advance', {
            headers,
            data: { mode: 'nextEvent' },
        })
        expect(advance.status()).toBe(200)
    }

    // Both pages caught up without a refresh.
    await expect(card).toContainText('Final')
    const aliveAfter = await alive()
    expect(aliveAfter).toBeLessThan(aliveBefore ?? 0)
    await expect(myRow.getByRole('cell').nth(4)).toHaveText(String(aliveAfter))
    expect(errors).toEqual([])
})

test('a round unlock awards waiver claims in the order the owner set', async ({
    page,
    browserName,
}) => {
    test.skip(
        browserName !== 'chromium',
        'Moves the shared simulation forward; one browser is enough.',
    )
    test.setTimeout(120_000)
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'claims')
    const headers = { Authorization: `Bearer ${token}` }

    // Two people rather than a CPU team, which would make claims of its own.
    const created = await page.request.post('/leagues', {
        headers,
        data: {
            name: 'Claims League',
            teamName: 'Claims Crew',
            // Two bench spots, so either claim can fill the open spot.
            settings: { ...settings, rosterSize: 7, countsFirstFour: false },
        },
    })
    const league = (await created.json()) as {
        id: string
        inviteCode: string
        teams: { id: string }[]
    }
    const myTeamID = league.teams[0]?.id ?? ''
    const friend = await page.request.post('/auth/signup', {
        data: { username: `friend_${Date.now().toString(36)}`, password: 'password123' },
    })
    const friendToken = ((await friend.json()) as { token: string }).token
    await page.request.post(`/invites/${league.inviteCode}/join`, {
        headers: { Authorization: `Bearer ${friendToken}` },
        data: { teamName: 'Friend Five' },
    })
    expect(
        (await page.request.post(`/leagues/${league.id}/draft/start`, { headers })).status(),
    ).toBe(200)
    for (let index = 0; index < 20; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as { isComplete: boolean }
        if (room.isComplete) break
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
    }

    // Drop both bench players, then add a free agent to the bench: one bench
    // spot left, which either player can fill.
    const roster = (await (
        await page.request.get(`/leagues/${league.id}/teams/${myTeamID}`, { headers })
    ).json()) as {
        players: {
            player: { id: string; name: string }
            isLocked: boolean
            starterIndex?: number
        }[]
    }
    const [first, second] = roster.players
        .filter((entry) => !entry.isLocked && entry.starterIndex === undefined)
        .map((entry) => entry.player)
    expect(first && second).toBeTruthy()
    if (!first || !second) return
    for (const player of [first, second]) {
        await page.request.post(`/leagues/${league.id}/teams/${myTeamID}/drop`, {
            headers,
            data: { playerID: player.id },
        })
    }
    const free = (await (
        await page.request.get(
            `/leagues/${league.id}/players?available=true&fitsTeam=${myTeamID}&limit=10`,
            { headers },
        )
    ).json()) as { players: { id: string; isClaimOnly: boolean }[] }
    // Not one of the two just dropped, who can only be claimed for now.
    const freeAgent = free.players.find((player) => !player.isClaimOnly)
    const added = await page.request.post(`/leagues/${league.id}/teams/${myTeamID}/add`, {
        headers,
        data: { playerID: freeAgent?.id },
    })
    expect(added.status(), await added.text()).toBe(200)

    // Claim both back, then put the second one first in the page.
    for (const player of [first, second]) {
        const claim = await page.request.post(`/leagues/${league.id}/waiver-claims`, {
            headers,
            data: { playerID: player.id },
        })
        expect(claim.status()).toBe(201)
    }
    await page.goto(`/leagues/${league.id}/more/waivers`)
    await page.getByRole('button', { name: `Move ${second.name} up` }).click()
    await expect(
        page.getByRole('list', { name: 'My claims' }).getByRole('listitem').first(),
    ).toContainText(`Add ${second.name}`)

    // Play until this league's round unlocks and the batch runs.
    for (let step = 0; step < 4; step++) {
        const waivers = (await (
            await page.request.get(`/leagues/${league.id}/waivers`, { headers })
        ).json()) as { lastRunAt?: string }
        if (waivers.lastRunAt) break
        const advance = await page.request.post('/admin/sim/advance', {
            headers,
            data: { mode: 'endOfRound' },
        })
        expect(advance.status()).toBe(200)
    }

    // The claim moved up was tried first and won the last spot; the other
    // was refused. The page shows it without a refresh.
    const results = page.getByRole('list', { name: 'Last batch' })
    await expect(results.getByRole('listitem').filter({ hasText: second.name })).toContainText(
        'Awarded',
        { timeout: 30_000 },
    )
    await expect(results.getByRole('listitem').filter({ hasText: first.name })).toContainText(
        'Not awarded',
    )
    expect(errors).toEqual([])
})
