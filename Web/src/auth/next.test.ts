import { describe, expect, it } from 'vitest'
import { safeNextPath, signInPath } from './next'

describe('safeNextPath', () => {
    it('keeps paths inside the app', () => {
        expect(safeNextPath('/leagues/L1/team?x=1')).toBe('/leagues/L1/team?x=1')
    })

    it.each([null, '', 'https://evil.example', '//evil.example', '/\\evil.example', 'leagues'])(
        'sends %s to the home page instead',
        (next) => {
            expect(safeNextPath(next)).toBe('/')
        },
    )
})

describe('signInPath', () => {
    it('adds the page to return to', () => {
        expect(signInPath('/leagues/L1?tab=x')).toBe('/login?next=%2Fleagues%2FL1%3Ftab%3Dx')
        expect(signInPath('/join/ABC', '/signup')).toBe('/signup?next=%2Fjoin%2FABC')
    })

    it('leaves it out for the home page', () => {
        expect(signInPath('/')).toBe('/login')
    })
})
