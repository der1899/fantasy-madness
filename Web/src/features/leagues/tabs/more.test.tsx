import { screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { describe, expect, it } from 'vitest'
import type { LeagueResponse } from '@/api/schemas/league'
import { makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'

function morePage(status: LeagueResponse['status'], simulation = true) {
    const league = makeLeague({ id: 'L1', status })
    return renderApp({
        token: 't',
        path: '/leagues/L1/more',
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
            ...(simulation
                ? {
                      'GET /admin/sim': () =>
                          json({
                              simulatedTime: '2027-03-16T22:00:00Z',
                              speed: 0,
                              eventsPlayed: 0,
                              isComplete: false,
                          }),
                  }
                : {}),
        }),
    })
}

describe('More', () => {
    it('shows the iOS sections: the league, Testing, Account, and App', async () => {
        morePage('active')

        const leagueSection = await screen.findByRole('list', { name: 'Office Pool' })
        expect(within(leagueSection).getByRole('link', { name: 'Waivers' })).toBeVisible()
        expect(
            within(leagueSection).getByRole('link', {
                name: /^League settings 4 teams · \d+ players/,
            }),
        ).toBeVisible()
        expect(within(leagueSection).getByText('Commish Crew')).toBeVisible()
        expect(
            within(await screen.findByRole('list', { name: 'Testing' })).getByRole('link', {
                name: 'Simulation',
            }),
        ).toBeVisible()
        const account = screen.getByRole('list', { name: 'Account' })
        expect(within(account).getByText('commish')).toBeVisible()
        expect(
            within(screen.getByRole('list', { name: 'App' })).getByRole('link', {
                name: /Appearance.*Hardwood/,
            }),
        ).toBeVisible()
    })

    it('leaves out Waivers before the draft, and Testing off simulation servers', async () => {
        morePage('setup', false)

        expect(await screen.findByRole('link', { name: /^League settings/ })).toBeVisible()
        expect(screen.queryByRole('link', { name: 'Waivers' })).not.toBeInTheDocument()
        expect(screen.queryByRole('list', { name: 'Testing' })).not.toBeInTheDocument()
    })

    it('asks before signing out', async () => {
        const { tokens } = morePage('active')
        const user = userEvent.setup()

        await user.click(await screen.findByRole('button', { name: 'Sign out' }))
        const dialog = screen.getByRole('alertdialog', { name: 'Sign out of Fantasy Madness?' })
        await user.click(within(dialog).getByRole('button', { name: 'Cancel' }))
        expect(tokens.get()).toBe('t')

        await user.click(screen.getByRole('button', { name: 'Sign out' }))
        await user.click(
            within(screen.getByRole('alertdialog')).getByRole('button', { name: 'Sign out' }),
        )
        expect(await screen.findByRole('button', { name: 'Sign in' })).toBeVisible()
        expect(tokens.get()).toBeUndefined()
    })
})
