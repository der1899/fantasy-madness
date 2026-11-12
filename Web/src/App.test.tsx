import { render, screen } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import App from './App'

describe('App', () => {
    it('shows ok when the server answers /health', async () => {
        vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('ok')))

        render(<App />)

        expect(await screen.findByRole('status')).toHaveTextContent('Server: ok')
        expect(fetch).toHaveBeenCalledWith('/health', expect.anything())
    })

    it('shows unreachable when the request fails', async () => {
        vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new TypeError('Failed to fetch')))

        render(<App />)

        expect(await screen.findByText('Server: unreachable')).toBeInTheDocument()
    })

    it('shows unreachable when the proxy answers with an error', async () => {
        vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('', { status: 502 })))

        render(<App />)

        expect(await screen.findByText('Server: unreachable')).toBeInTheDocument()
    })
})
