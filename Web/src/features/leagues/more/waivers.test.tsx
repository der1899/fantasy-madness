import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it, vi } from 'vitest'
import { friend, makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

const teams = [
    { id: 'T1', name: 'Commish Crew', ownerUserID: commish.id, isCPU: false, draftPosition: 1 },
    { id: 'T2', name: 'Friend’s Five', ownerUserID: friend.id, isCPU: false, draftPosition: 2 },
]
const league = makeLeague({ id: 'L1', status: 'active', teams })

function claim(id: string, add: string, drop?: string, extra: object = {}) {
    return {
        id,
        teamID: 'T1',
        addPlayer: { id: `P-${id}`, name: add },
        dropPlayer: drop ? { id: `D-${id}`, name: drop } : undefined,
        submittedAt: '2026-03-20T12:00:00Z',
        status: 'pending',
        ...extra,
    }
}

function waiversPage(body: object, handlers: Parameters<typeof fakeAPI>[0] = {}) {
    return renderApp({
        token: 't',
        path: '/leagues/L1/more/waivers',
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            'GET /leagues/L1/waivers': () => json(body),
            ...handlers,
        }),
    })
}

const base = { order: [teams[1], teams[0]], myClaims: [], lastResults: [] }

describe('waivers page', () => {
    it('explains how to claim when there are no claims, and shows the waiver order', async () => {
        waiversPage(base)
        expect(
            await screen.findByText('No pending claims. Claim players from the Players tab.'),
        ).toBeVisible()
        const order = within(screen.getByRole('list', { name: 'Waiver order' })).getAllByRole(
            'listitem',
        )
        expect(order.map((item) => item.textContent)).toEqual([
            '1Friend’s Five',
            '2Commish Crew (you)',
        ])
    })

    it('reorders claims and sends the new order', async () => {
        const reorder = vi.fn((body: unknown) => {
            const ids = (body as { claimIDs: string[] }).claimIDs
            const all = [claim('C1', 'Alpha'), claim('C2', 'Bravo', 'Old Guy')]
            return json(ids.map((id) => all.find((entry) => entry.id === id)))
        })
        waiversPage(
            { ...base, myClaims: [claim('C1', 'Alpha'), claim('C2', 'Bravo', 'Old Guy')] },
            { 'PUT /leagues/L1/waiver-claims/order': reorder },
        )
        const user = userEvent.setup()

        expect(await screen.findByText('Drop Old Guy')).toBeVisible()
        expect(screen.getByRole('button', { name: 'Move Alpha up' })).toBeDisabled()
        await user.click(screen.getByRole('button', { name: 'Move Alpha down' }))

        expect(reorder).toHaveBeenCalledWith(
            { claimIDs: ['C2', 'C1'] },
            '/leagues/L1/waiver-claims/order',
        )
        await waitFor(() => {
            const rows = within(screen.getByRole('list', { name: 'My claims' })).getAllByRole(
                'listitem',
            )
            expect(rows[0]).toHaveTextContent('Add Bravo')
        })
    })

    it('cancels a claim after confirming', async () => {
        let claims = [claim('C1', 'Alpha')]
        const cancel = vi.fn(() => {
            claims = []
            return new Response(null, { status: 204 })
        })
        renderApp({
            token: 't',
            path: '/leagues/L1/more/waivers',
            server: fakeAPI({
                'GET /me': () => json(commish),
                'GET /leagues': () => json([league]),
                'GET /leagues/L1': () => json(league),
                'GET /leagues/L1/waivers': () => json({ ...base, myClaims: claims }),
                'DELETE /leagues/L1/waiver-claims/C1': cancel,
            }),
        })
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Cancel claim for Alpha' }))
        const dialog = await screen.findByRole('alertdialog', {
            name: 'Cancel your claim for Alpha?',
        })
        await user.click(within(dialog).getByRole('button', { name: 'Cancel claim' }))

        expect(cancel).toHaveBeenCalledTimes(1)
        expect(
            await screen.findByText('No pending claims. Claim players from the Players tab.'),
        ).toBeVisible()
    })

    it('shows the last batch’s results', async () => {
        waiversPage({
            ...base,
            lastRunAt: '2026-03-21T01:00:00Z',
            lastResults: [
                claim('C3', 'Won Player', undefined, { status: 'awarded' }),
                claim('C4', 'Lost Player', undefined, {
                    teamID: 'T2',
                    status: 'failed',
                    failureReason: 'Another team already has that player.',
                }),
            ],
        })
        const results = within(await screen.findByRole('list', { name: 'Last batch' }))
        expect(results.getByText(/Commish Crew: Won Player/)).toHaveTextContent('Awarded')
        expect(results.getByText(/Friend’s Five: Lost Player/)).toHaveTextContent('Not awarded')
        expect(results.getByText('Another team already has that player.')).toBeVisible()
    })
})
