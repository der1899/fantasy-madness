import { describe, expect, it, vi } from 'vitest'
import { z } from './zod'
import { APIClient } from './client'
import { createLeague, invitePreview, me, NoContent, type Endpoint } from './endpoints'
import { APIClientError } from './errors'

function jsonResponse(body: unknown, status = 200): Response {
    return new Response(JSON.stringify(body), {
        status,
        headers: { 'Content-Type': 'application/json' },
    })
}

/** A client whose fetch answers with `result`, or fails with it if it isn't a Response. */
function makeClient(result: Response | Error | DOMException, token?: string) {
    const fetch = vi.fn<typeof globalThis.fetch>()
    if (result instanceof Response) {
        fetch.mockResolvedValue(result)
    } else {
        fetch.mockRejectedValue(result)
    }
    const onUnauthorized = vi.fn()
    const client = new APIClient({ getToken: () => token, onUnauthorized, fetch })
    return { client, fetch, onUnauthorized }
}

async function failure(promise: Promise<unknown>): Promise<APIClientError> {
    const error: unknown = await promise.then(
        () => undefined,
        (reason: unknown) => reason,
    )
    expect(error).toBeInstanceOf(APIClientError)
    return error as APIClientError
}

describe('APIClient', () => {
    it('parses a successful response with the endpoint schema', async () => {
        const { client } = makeClient(jsonResponse({ id: 'ABC', username: 'commish' }))

        await expect(client.send(me)).resolves.toEqual({ id: 'ABC', username: 'commish' })
    })

    it('sends the token, JSON headers, and body', async () => {
        const { client, fetch } = makeClient(jsonResponse({}), 'secret')
        const endpoint = createLeague({ name: 'Office Pool', teamName: 'Crew' })

        await client.send({ ...endpoint, response: z.unknown() })

        expect(fetch).toHaveBeenCalledWith('/leagues', {
            method: 'POST',
            headers: {
                Accept: 'application/json',
                Authorization: 'Bearer secret',
                'Content-Type': 'application/json',
            },
            body: JSON.stringify({ name: 'Office Pool', teamName: 'Crew' }),
            signal: undefined,
        })
    })

    it('adds query parameters, leaving out undefined ones', async () => {
        const { client, fetch } = makeClient(jsonResponse([]))
        const endpoint: Endpoint<unknown> = {
            method: 'GET',
            path: '/leagues/L1/players',
            query: { position: 'G', search: undefined, limit: 50, available: true },
            response: z.unknown(),
        }

        await client.send(endpoint)

        expect(fetch.mock.calls[0]?.[0]).toBe(
            '/leagues/L1/players?position=G&limit=50&available=true',
        )
    })

    it('normalizes and encodes invite codes in the path', () => {
        expect(invitePreview(' ab/cd2345 ').path).toBe('/invites/AB%2FCD2345')
    })

    it('turns an error body into a server error with its reason and details', async () => {
        const { client } = makeClient(
            jsonResponse(
                {
                    error: true,
                    reason: 'Some league settings need fixing.',
                    code: 'invalid_settings',
                    details: ['Leagues need 2 to 64 teams (you chose 1).'],
                },
                400,
            ),
            'secret',
        )

        const error = await failure(client.send(me))

        expect(error.kind).toBe('server')
        expect(error.status).toBe(400)
        expect(error.code).toBe('invalid_settings')
        expect(error.response?.details).toEqual(['Leagues need 2 to 64 teams (you chose 1).'])
        expect(error.message).toBe(
            'Some league settings need fixing.\nLeagues need 2 to 64 teams (you chose 1).',
        )
    })

    it('gives a generic message for an error that isn’t JSON, like a proxy’s 502 page', async () => {
        const { client } = makeClient(new Response('<html>Bad Gateway</html>', { status: 502 }))

        const error = await failure(client.send(me))

        expect(error.kind).toBe('server')
        expect(error.message).toBe('The server had a problem (502). Try again.')
    })

    it('calls the unauthorized handler when a request with a token gets a 401', async () => {
        const body = { error: true, reason: 'Your session expired.', details: [] }
        const { client, onUnauthorized } = makeClient(jsonResponse(body, 401), 'expired')

        const error = await failure(client.send(me))

        expect(error.kind).toBe('unauthorized')
        expect(error.message).toBe('Your session expired.')
        expect(onUnauthorized).toHaveBeenCalledWith(error)
    })

    it('doesn’t call the unauthorized handler for a 401 without a token, like a wrong password', async () => {
        const body = { error: true, reason: 'Wrong username or password.', details: [] }
        const { client, onUnauthorized } = makeClient(jsonResponse(body, 401))

        const error = await failure(client.send(me))

        expect(error.kind).toBe('unauthorized')
        expect(error.message).toBe('Wrong username or password.')
        expect(onUnauthorized).not.toHaveBeenCalled()
    })

    it('reports the server as unreachable when the request fails', async () => {
        const { client } = makeClient(new TypeError('Failed to fetch'))

        const error = await failure(client.send(me))

        expect(error.kind).toBe('unreachable')
    })

    it('passes cancellation through instead of reporting it as unreachable', async () => {
        const controller = new AbortController()
        controller.abort()
        const abort = new DOMException('Aborted', 'AbortError')
        const { client } = makeClient(abort)

        await expect(client.send(me, controller.signal)).rejects.toBe(abort)
    })

    it('reports a response that doesn’t match the schema as invalid and logs why', async () => {
        const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
        const { client } = makeClient(jsonResponse({ id: 42 }))

        const error = await failure(client.send(me))

        expect(error.kind).toBe('invalidResponse')
        expect(consoleError).toHaveBeenCalledWith(expect.stringContaining('GET /me'))
        consoleError.mockRestore()
    })

    it('accepts an empty body for No Content endpoints', async () => {
        const { client } = makeClient(new Response(null, { status: 204 }))
        const endpoint: Endpoint<undefined> = {
            method: 'DELETE',
            path: '/x',
            response: NoContent,
        }

        await expect(client.send(endpoint)).resolves.toBeUndefined()
    })
})
