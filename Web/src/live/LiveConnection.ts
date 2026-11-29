import {
    parseLiveMessage,
    type LiveChannel,
    type LiveEvent,
    type LiveRequest,
} from '@/api/schemas/live'
import { SequenceTracker } from './sequenceTracker'
import type { LiveSocket, LiveTransport } from './transport'

/** What a screen following a channel hears. */
export type LiveUpdate =
    /** Something happened; apply it. */
    | { kind: 'event'; event: LiveEvent }
    /** Updates may have been missed (subscribed, reconnected, or a gap). Reload over REST. */
    | { kind: 'resync' }

export type LiveStatus = 'idle' | 'connecting' | 'connected' | 'waitingToReconnect'

export interface LiveState {
    status: LiveStatus
    /** True after a dropped connection until it's back, for the "Reconnecting…" notice. */
    isReconnecting: boolean
}

export interface LiveConnectionOptions {
    transport: LiveTransport
    url: string
    /** The login token, sent as the first message (§4.5). */
    getToken: () => string | undefined
    /** The server refused the login (close code 1008): check it over REST. */
    onLoginRejected?: () => void
    retryDelaysMs?: number[]
}

type Listener = (update: LiveUpdate) => void

const policyViolation = 1008

/**
 * The one live update connection for the signed-in user. Mirrors the iOS
 * `LiveConnection` (docs/System_Architecture.md §3): it opens when the first
 * screen listens, subscribes to every channel someone listens to, reconnects
 * with backoff (1 s up to 30 s), and closes when nobody listens or while
 * paused. Every (re)subscribe tells listeners to resync.
 */
export class LiveConnection {
    private readonly options: LiveConnectionOptions
    private readonly retryDelaysMs: number[]
    private readonly listeners = new Map<number, { channel: LiveChannel; listener: Listener }>()
    private readonly stateListeners = new Set<() => void>()
    private readonly tracker = new SequenceTracker()
    private nextListenerID = 0
    private socket: LiveSocket | undefined
    /** Open, with the login sent: subscribe requests can go out. */
    private isOpen = false
    private subscribed = new Set<LiveChannel>()
    private retryTimer: ReturnType<typeof setTimeout> | undefined
    private attempt = 0
    private isPaused = false
    private state: LiveState = { status: 'idle', isReconnecting: false }

    constructor(options: LiveConnectionOptions) {
        this.options = options
        this.retryDelaysMs = options.retryDelaysMs ?? [1000, 2000, 4000, 8000, 15000, 30000]
    }

    /** Calls `listener` with updates for `channel` until the returned function is called. */
    listen(channel: LiveChannel, listener: Listener): () => void {
        const id = this.nextListenerID++
        this.listeners.set(id, { channel, listener })
        // As soon as the socket is open, not only once the server has
        // answered: a listener added in between would otherwise never be
        // subscribed.
        if (this.isOpen) {
            this.subscribe(channel)
        }
        this.start()
        return () => this.removeListener(id)
    }

    /** Closes the connection, such as while the tab has been hidden a while. */
    pause(): void {
        this.isPaused = true
        this.stop()
    }

    /** Reconnects (and so resyncs) after `pause()`. */
    resume(): void {
        this.isPaused = false
        this.start()
    }

    // For useSyncExternalStore: stable references.
    readonly getState = (): LiveState => this.state
    readonly subscribeState = (listener: () => void): (() => void) => {
        this.stateListeners.add(listener)
        return () => this.stateListeners.delete(listener)
    }

    // MARK: The connection

    private get channels(): Set<LiveChannel> {
        return new Set([...this.listeners.values()].map((entry) => entry.channel))
    }

    private start(): void {
        if (
            this.socket ||
            this.retryTimer !== undefined ||
            this.isPaused ||
            this.listeners.size === 0
        ) {
            return
        }
        const token = this.options.getToken()
        if (!token) {
            this.setState('idle')
            return
        }
        this.setState('connecting')
        const socket = this.options.transport.connect(this.options.url, {
            onOpen: () => {
                if (this.socket !== socket) return
                this.send({ action: 'authenticate', token })
                this.isOpen = true
                this.tracker.reset()
                this.subscribed = new Set()
                for (const channel of this.channels) {
                    this.subscribe(channel)
                }
            },
            onMessage: (text) => {
                if (this.socket !== socket) return
                this.attempt = 0
                this.setState('connected')
                this.handle(text)
            },
            onClose: (code) => {
                if (this.socket !== socket) return
                this.socket = undefined
                this.isOpen = false
                this.subscribed = new Set()
                if (code === policyViolation) {
                    this.options.onLoginRejected?.()
                }
                this.scheduleReconnect()
            },
        })
        this.socket = socket
    }

    private scheduleReconnect(): void {
        if (this.isPaused || this.listeners.size === 0) {
            this.setState('idle')
            return
        }
        const delay =
            this.retryDelaysMs[Math.min(this.attempt, this.retryDelaysMs.length - 1)] ?? 30000
        this.attempt += 1
        this.setState('waitingToReconnect')
        this.retryTimer = setTimeout(() => {
            this.retryTimer = undefined
            this.start()
        }, delay)
    }

    private stop(): void {
        if (this.retryTimer !== undefined) {
            clearTimeout(this.retryTimer)
            this.retryTimer = undefined
        }
        const socket = this.socket
        // Cleared first, so this socket's close doesn't schedule a reconnect.
        this.socket = undefined
        this.isOpen = false
        socket?.close()
        this.subscribed = new Set()
        this.attempt = 0
        this.setState('idle')
    }

    private subscribe(channel: LiveChannel): void {
        if (!this.isOpen || this.subscribed.has(channel)) return
        this.subscribed.add(channel)
        this.send({ action: 'subscribe', channel })
    }

    private handle(text: string): void {
        const message = parseLiveMessage(text)
        if (!message) return
        const outcome = this.tracker.accept(message)
        if (outcome === 'ignore' || !message.channel) return
        const update: LiveUpdate =
            outcome === 'resync' ? { kind: 'resync' } : { kind: 'event', event: message.event }
        for (const entry of this.listeners.values()) {
            if (entry.channel === message.channel) {
                entry.listener(update)
            }
        }
    }

    private removeListener(id: number): void {
        const removed = this.listeners.get(id)
        if (!removed) return
        this.listeners.delete(id)
        if (this.listeners.size === 0) {
            this.stop()
        } else if (!this.channels.has(removed.channel) && this.subscribed.has(removed.channel)) {
            this.subscribed.delete(removed.channel)
            this.send({ action: 'unsubscribe', channel: removed.channel })
        }
    }

    private send(request: LiveRequest): void {
        this.socket?.send(JSON.stringify(request))
    }

    private setState(status: LiveStatus): void {
        const isReconnecting =
            status === 'waitingToReconnect' || (status === 'connecting' && this.attempt > 0)
        if (status === this.state.status && isReconnecting === this.state.isReconnecting) return
        this.state = { status, isReconnecting }
        for (const listener of this.stateListeners) {
            listener()
        }
    }
}
