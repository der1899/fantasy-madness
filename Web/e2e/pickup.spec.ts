import { expect, test } from '@playwright/test'
import { requireTestServer, signedInAccount, watchConsoleErrors } from './support.ts'

requireTestServer()

test('adding with a drop, and claiming a player in a drop wait', async ({ page }) => {
    test.slow()
    const errors = watchConsoleErrors(page)
    const { token } = await signedInAccount(page, 'pickup')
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
        data: { name: 'Pickup League', teamName: 'Pickup Crew', settings },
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

    // Add with a drop: the roster is full.
    await page.goto(`/leagues/${league.id}/players`)
    const addButton = page.getByRole('button', { name: /^Add / }).first()
    const added = ((await addButton.getAttribute('aria-label')) ?? '').replace(/^Add /, '')
    await addButton.click()
    const dialog = page.getByRole('alertdialog')
    await expect(dialog).toContainText('Your roster is full. Choose someone to drop.')
    const dropButton = dialog.getByRole('button', { name: /^Drop / }).first()
    const droppedForAdd = ((await dropButton.getAttribute('aria-label')) ?? '').replace(
        /^Drop /,
        '',
    )
    await dropButton.click()
    await expect(dialog).toBeHidden()
    await page.goto(`/leagues/${league.id}/team`)
    await expect(page.getByText(added, { exact: true })).toBeVisible()
    await expect(page.getByText(droppedForAdd, { exact: true })).toBeHidden()

    // Claim: a player just dropped can only be added by waiver claim.
    const team = (await (
        await page.request.get(`/leagues/${league.id}/teams/${myTeamID}`, { headers })
    ).json()) as {
        players: { player: { id: string; name: string }; isLocked: boolean }[]
    }
    const waiting = team.players.find((entry) => !entry.isLocked)?.player
    expect(waiting).toBeDefined()
    await page.request.post(`/leagues/${league.id}/teams/${myTeamID}/drop`, {
        headers,
        data: { playerID: waiting?.id },
    })
    await page.goto(
        `/leagues/${league.id}/players?search=${encodeURIComponent(waiting?.name ?? '')}`,
    )
    await page.getByRole('button', { name: `Claim ${waiting?.name}` }).click()
    await page
        .getByRole('alertdialog')
        .getByRole('button', { name: `Claim ${waiting?.name}` })
        .click()
    await expect(page.getByRole('alertdialog')).toContainText('Claim submitted.')

    const claims = (await (
        await page.request.get(`/leagues/${league.id}/waiver-claims`, { headers })
    ).json()) as {
        addPlayer: { name: string }
        status: string
    }[]
    expect(claims.map((claim) => [claim.addPlayer.name, claim.status])).toContainEqual([
        waiting?.name,
        'pending',
    ])
    expect(errors).toEqual([])
})
