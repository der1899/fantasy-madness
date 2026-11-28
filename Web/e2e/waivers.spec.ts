import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('the owner reorders and cancels waiver claims', async ({ page }) => {
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'waivers')
    const headers = { Authorization: `Bearer ${token}` }
    const settings = {
        teamCount: 2,
        rosterSize: 7,
        lineupMode: 'strict',
        statValues: { point: 1, rebound: 1, assist: 1, steal: 1, block: 1, turnover: -1 },
        seedMultiplier: { isEnabled: true, value: 0.25 },
        countsFirstFour: false,
        pickTimer: 0,
        unlockDelayMinutes: 0,
        dropWaitPeriod: 'untilNextBatch',
    }
    const created = await page.request.post('/leagues', {
        headers,
        data: { name: 'Waiver League', teamName: 'Waiver Crew', settings },
    })
    const league = (await created.json()) as { id: string; teams: { id: string }[] }
    const myTeamID = league.teams[0]?.id ?? ''
    await page.request.post(`/leagues/${league.id}/cpu-teams`, { headers })
    await page.request.post(`/leagues/${league.id}/draft/start`, { headers })
    for (let index = 0; index < 16; index++) {
        const room = (await (
            await page.request.get(`/leagues/${league.id}/draft`, { headers })
        ).json()) as {
            isComplete: boolean
        }
        if (room.isComplete) break
        await page.request.post(`/leagues/${league.id}/draft/force-autopick`, { headers })
    }

    // Drop two players; each is then claim-only, so claim both back.
    const team = (await (
        await page.request.get(`/leagues/${league.id}/teams/${myTeamID}`, { headers })
    ).json()) as {
        players: { player: { id: string; name: string }; isLocked: boolean }[]
    }
    const [first, second] = team.players
        .filter((entry) => !entry.isLocked)
        .map((entry) => entry.player)
    for (const player of [first, second]) {
        await page.request.post(`/leagues/${league.id}/teams/${myTeamID}/drop`, {
            headers,
            data: { playerID: player?.id },
        })
    }
    for (const player of [first, second]) {
        const claim = await page.request.post(`/leagues/${league.id}/waiver-claims`, {
            headers,
            data: { playerID: player?.id },
        })
        expect(claim.status()).toBe(201)
    }

    await page.goto(`/leagues/${league.id}/more`)
    await page.getByRole('link', { name: 'Waivers' }).click()
    const claims = page.getByRole('list', { name: 'My claims' }).getByRole('listitem')
    await expect(claims).toHaveCount(2)
    await expect(claims.first()).toContainText(`Add ${first?.name}`)

    // Move the second claim up; the server keeps the new order.
    await page.getByRole('button', { name: `Move ${second?.name} up` }).click()
    await expect(claims.first()).toContainText(`Add ${second?.name}`)
    const order = (await (
        await page.request.get(`/leagues/${league.id}/waiver-claims`, { headers })
    ).json()) as {
        addPlayer: { name: string }
    }[]
    expect(order.map((claim) => claim.addPlayer.name)).toEqual([second?.name, first?.name])

    // Cancel one.
    await page.getByRole('button', { name: `Cancel claim for ${first?.name}` }).click()
    await page.getByRole('alertdialog').getByRole('button', { name: 'Cancel claim' }).click()
    await expect(claims).toHaveCount(1)
    await page.reload()
    await expect(page.getByRole('list', { name: 'My claims' }).getByRole('listitem')).toHaveCount(1)
    expect(errors).toEqual([])
})
