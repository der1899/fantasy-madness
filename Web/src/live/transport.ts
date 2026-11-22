/**
 * The websocket, behind an interface so tests can fake the server, like the
 * iOS `LiveTransport`.
 */
export interface LiveSocket {
    send(text: string): void
    close(): void
}

export interface LiveSocketHandlers {
    onOpen(): void
    onMessage(text: string): void
    /** `code` 1008 (policy violation) means the server refused the login. */
    onClose(code: number): void
}

export interface LiveTransport {
    connect(url: string, handlers: LiveSocketHandlers): LiveSocket
}

/** The browser's WebSocket. */
export const browserTransport: LiveTransport = {
    connect(url, handlers) {
        const socket = new WebSocket(url)
        socket.onopen = () => handlers.onOpen()
        socket.onmessage = (event) => handlers.onMessage(String(event.data))
        socket.onclose = (event) => handlers.onClose(event.code)
        return {
            send: (text) => {
                if (socket.readyState === WebSocket.OPEN) {
                    socket.send(text)
                }
            },
            close: () => socket.close(),
        }
    },
}

/** `ws://` or `wss://` on this site, which forwards `/ws` to the server (§3.2). */
export function liveSocketURL(location: Location = window.location): string {
    const scheme = location.protocol === 'https:' ? 'wss' : 'ws'
    return `${scheme}://${location.host}/ws`
}
