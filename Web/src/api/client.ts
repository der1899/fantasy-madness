import { z } from './zod'
import type { Endpoint } from './endpoints'
import { APIClientError } from './errors'
import { APIErrorResponse } from './schemas/error'

export interface APIClientOptions {
    /** The current login token, read on every request. */
    getToken: () => string | undefined
    /**
     * Called when a request that carried a token gets a 401: the token has
     * expired or is no longer valid, so the user is signed out (W2). A 401 for
     * a request without a token, such as a wrong password, doesn't call it.
     */
    onUnauthorized?: (error: APIClientError) => void
    /** Where the API lives. Empty means the same address as the web app (§3.2). */
    baseURL?: string
    fetch?: typeof fetch
}

/**
 * Sends REST calls to the server and checks every response with its schema.
 * Mirrors the iOS `APIClient`.
 */
export class APIClient {
    private readonly options: APIClientOptions

    constructor(options: APIClientOptions) {
        this.options = options
    }

    async send<Result>(endpoint: Endpoint<Result>, signal?: AbortSignal): Promise<Result> {
        const token = this.options.getToken()
        const headers: Record<string, string> = { Accept: 'application/json' }
        if (token) {
            headers.Authorization = `Bearer ${token}`
        }
        let body: string | undefined
        if (endpoint.body !== undefined) {
            headers['Content-Type'] = 'application/json'
            body = JSON.stringify(endpoint.body)
        }

        const fetchImpl = this.options.fetch ?? globalThis.fetch
        let response: Response
        try {
            response = await fetchImpl(this.url(endpoint), {
                method: endpoint.method,
                headers,
                body,
                signal,
            })
        } catch (error) {
            // Let cancellation (TanStack Query aborting a query) pass through.
            if (signal?.aborted) {
                throw error
            }
            throw APIClientError.unreachable(error)
        }

        if (!response.ok) {
            throw this.failure(response.status, await readJSON(response), Boolean(token))
        }
        return parse(endpoint, response.status, await readJSON(response))
    }

    private url(endpoint: Endpoint<unknown>): string {
        const query = new URLSearchParams()
        for (const [key, value] of Object.entries(endpoint.query ?? {})) {
            if (value !== undefined) {
                query.set(key, String(value))
            }
        }
        const search = query.size > 0 ? `?${query.toString()}` : ''
        return `${this.options.baseURL ?? ''}${endpoint.path}${search}`
    }

    private failure(status: number, body: unknown, sentToken: boolean): APIClientError {
        const parsed = APIErrorResponse.safeParse(body)
        const errorBody = parsed.success ? parsed.data : undefined
        if (status === 401) {
            const error = APIClientError.unauthorized(errorBody)
            if (sentToken) {
                this.options.onUnauthorized?.(error)
            }
            return error
        }
        return errorBody
            ? APIClientError.server(status, errorBody)
            : APIClientError.serverWithoutBody(status)
    }
}

/** The response body as JSON, or `undefined` when it's empty or not JSON. */
async function readJSON(response: Response): Promise<unknown> {
    const text = await response.text()
    if (text === '') {
        return undefined
    }
    try {
        return JSON.parse(text) as unknown
    } catch {
        return undefined
    }
}

function parse<Result>(endpoint: Endpoint<Result>, status: number, body: unknown): Result {
    const result = endpoint.response.safeParse(body)
    if (!result.success) {
        // A mismatch is a bug, not a user error: log what didn't match
        // (docs/Web_Client_Plan.md §1.2).
        console.error(
            `Unexpected response from ${endpoint.method} ${endpoint.path}:\n${z.prettifyError(result.error)}`,
        )
        throw APIClientError.invalidResponse(status, result.error)
    }
    return result.data
}
