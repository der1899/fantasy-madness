import { describe, expect, it } from 'vitest'
import { createTokenStore, tokenStorageKey } from './tokenStore'

class MemoryStorage implements Storage {
    private items = new Map<string, string>()
    get length() {
        return this.items.size
    }
    clear() {
        this.items.clear()
    }
    getItem(key: string) {
        return this.items.get(key) ?? null
    }
    key(index: number) {
        return [...this.items.keys()][index] ?? null
    }
    removeItem(key: string) {
        this.items.delete(key)
    }
    setItem(key: string, value: string) {
        this.items.set(key, value)
    }
}

class BlockedStorage extends MemoryStorage {
    override getItem(): string | null {
        throw new DOMException('Blocked', 'SecurityError')
    }
    override setItem() {
        throw new DOMException('Blocked', 'SecurityError')
    }
    override removeItem() {
        throw new DOMException('Blocked', 'SecurityError')
    }
}

describe('tokenStore', () => {
    it('saves the token so a new page load finds it', () => {
        const storage = new MemoryStorage()
        createTokenStore(storage).set('abc')

        expect(storage.getItem(tokenStorageKey)).toBe('abc')
        expect(createTokenStore(storage).get()).toBe('abc')
    })

    it('clears the token from memory and storage', () => {
        const storage = new MemoryStorage()
        const tokens = createTokenStore(storage)
        tokens.set('abc')

        tokens.clear()

        expect(tokens.get()).toBeUndefined()
        expect(storage.getItem(tokenStorageKey)).toBeNull()
    })

    it('keeps the token in memory when storage is blocked', () => {
        const tokens = createTokenStore(new BlockedStorage())

        tokens.set('abc')
        expect(tokens.get()).toBe('abc')

        tokens.clear()
        expect(tokens.get()).toBeUndefined()
    })
})
