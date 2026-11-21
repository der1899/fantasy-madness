import type { APIErrorResponse } from './schemas/error'

/**
 * Why a call to the server failed, with a message ready to show. Mirrors the
 * iOS `APIClientError` so both apps say the same things.
 */
export type APIClientErrorKind =
    /** The server answered with an error (docs/System_Architecture.md §4.3.1). */
    | 'server'
    /** 401: not signed in, or the login token has expired. */
    | 'unauthorized'
    /** The server couldn't be reached at all. */
    | 'unreachable'
    /** The server answered with something the app couldn't read. */
    | 'invalidResponse'

export class APIClientError extends Error {
    readonly kind: APIClientErrorKind
    /** The HTTP status, when the server answered. */
    readonly status?: number
    /** The server's error body, when it sent one. */
    readonly response?: APIErrorResponse

    private constructor(
        kind: APIClientErrorKind,
        message: string,
        options: { status?: number; response?: APIErrorResponse; cause?: unknown } = {},
    ) {
        super(message, { cause: options.cause })
        this.name = 'APIClientError'
        this.kind = kind
        this.status = options.status
        this.response = options.response
    }

    /** The server's error code (`APIErrorCode`), for branching on specific errors. */
    get code(): string | undefined {
        return this.response?.code
    }

    /** The server's reason followed by one line per detail. */
    static server(status: number, response: APIErrorResponse): APIClientError {
        const message = [response.reason, ...response.details].join('\n')
        return new APIClientError('server', message, { status, response })
    }

    /** An error status without a readable error body, such as a proxy's 502 page. */
    static serverWithoutBody(status: number): APIClientError {
        return APIClientError.server(status, {
            error: true,
            reason: `The server had a problem (${status}). Try again.`,
            details: [],
        })
    }

    static unauthorized(response?: APIErrorResponse): APIClientError {
        return new APIClientError('unauthorized', response?.reason ?? 'Please sign in again.', {
            status: 401,
            response,
        })
    }

    static unreachable(cause: unknown): APIClientError {
        return new APIClientError(
            'unreachable',
            "Can't reach the server. Check your connection and that the server is running.",
            { cause },
        )
    }

    static invalidResponse(status: number, cause?: unknown): APIClientError {
        return new APIClientError(
            'invalidResponse',
            'The server sent a response the app couldn’t read.',
            { status, cause },
        )
    }
}
