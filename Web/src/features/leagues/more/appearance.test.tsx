import { screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it } from 'vitest'
import { makeLeague } from '@/test/leagues'
import { commish, fakeAPI, json, renderApp } from '@/test/renderApp'
import { setTheme } from '@/theme/theme'

const league = makeLeague({ id: 'L1', status: 'active' })

function appearancePage(path = '/leagues/L1/more/appearance') {
    return renderApp({
        token: 't',
        path,
        server: fakeAPI({
            'GET /me': () => json(commish),
            'GET /leagues': () => json([league]),
            'GET /leagues/L1': () => json(league),
        }),
    })
}

afterEach(() => {
    setTheme('hardwood')
    localStorage.clear()
})

describe('appearance', () => {
    it('starts on Hardwood and switches to Classic, saved on this device', async () => {
        appearancePage()
        const user = userEvent.setup()

        expect(await screen.findByRole('radio', { name: 'Hardwood' })).toBeChecked()
        await user.click(screen.getByRole('radio', { name: 'Classic' }))

        expect(screen.getByRole('radio', { name: 'Classic' })).toBeChecked()
        expect(document.documentElement.dataset.theme).toBe('classic')
        expect(localStorage.getItem('fantasyMadness.theme')).toBe('classic')
    })

    it('shows the theme in More', async () => {
        setTheme('classic')
        appearancePage('/leagues/L1/more')

        expect(await screen.findByRole('link', { name: /Appearance.*Classic/ })).toBeVisible()
    })

    it('names positions in full for screen readers', async () => {
        appearancePage()
        expect(await screen.findByText('Point guard')).toHaveClass('sr-only')
        expect(screen.getByText('PG')).toHaveAttribute('aria-hidden', 'true')
    })
})
