import type { LiveSocket, LiveSocketHandlers, LiveTransport } from './transport'

/** A fake server for live connection tests, like the iOS tests' fake transport. */
export class FakeSocket implements LiveSocket {
    readonly sent: unknown[] = []
    closed = false
    private readonly handlers: LiveSocketHandlers

    constructor(handlers: LiveSocketHandlers) {
        this.handlers = handlers
    }

    send(text: string) {
        this.sent.push(JSON.parse(text))
    }

    close() {
        this.closed = true
    }

    open() {
        this.handlers.onOpen()
    }

    receive(message: object) {
        this.handlers.onMessage(JSON.stringify(message))
    }

    receiveText(text: string) {
        this.handlers.onMessage(text)
    }

    /** The server or network drops the connection. */
    drop(code = 1006) {
        this.handlers.onClose(code)
    }
}

export class FakeTransport implements LiveTransport {
    readonly sockets: FakeSocket[] = []

    connect(_url: string, handlers: LiveSocketHandlers): LiveSocket {
        const socket = new FakeSocket(handlers)
        this.sockets.push(socket)
        return socket
    }

    get latest(): FakeSocket {
        const socket = this.sockets.at(-1)
        if (!socket) throw new Error('No connection yet')
        return socket
    }
}

/** Server messages, as `LiveMessage` JSON. */
export const live = {
    subscribed: (channel: string, sequence: number) => ({
        channel,
        sequence,
        type: 'subscribed',
        payload: { channel },
    }),
    event: (channel: string, sequence: number, type: string, payload: object = {}) => ({
        channel,
        sequence,
        type,
        payload,
    }),
}
