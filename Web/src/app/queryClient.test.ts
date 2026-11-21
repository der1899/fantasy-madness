import { describe, expect, it } from 'vitest'
import { APIClientError } from '@/api/errors'
import { shouldRetry } from './queryClient'

describe('shouldRetry', () => {
    it('retries an unreachable server twice', () => {
        const error = APIClientError.unreachable(new TypeError('Failed to fetch'))

        expect(shouldRetry(0, error)).toBe(true)
        expect(shouldRetry(1, error)).toBe(true)
        expect(shouldRetry(2, error)).toBe(false)
    })

    it('doesn’t retry answers from the server', () => {
        expect(shouldRetry(0, APIClientError.serverWithoutBody(500))).toBe(false)
        expect(shouldRetry(0, APIClientError.unauthorized())).toBe(false)
        expect(shouldRetry(0, APIClientError.invalidResponse(200))).toBe(false)
    })

    it('doesn’t retry other errors', () => {
        expect(shouldRetry(0, new Error('bug'))).toBe(false)
    })
})
