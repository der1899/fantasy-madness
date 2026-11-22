import type { LiveChannel, LiveMessage } from '@/api/schemas/live'

export type TrackerOutcome = 'deliver' | 'resync' | 'ignore'

/**
 * Decides what to do with each message, using the per-channel sequence
 * numbers (docs/System_Architecture.md §4.4). Mirrors the iOS
 * `LiveSequenceTracker`: subscribing resyncs, the next number delivers, a gap
 * resyncs, and old or unnumbered messages are ignored.
 */
export class SequenceTracker {
    private last = new Map<LiveChannel, number>()

    accept(message: LiveMessage): TrackerOutcome {
        const { channel, sequence } = message
        if (channel === undefined || sequence === undefined) {
            return 'ignore'
        }
        if (message.event.type === 'subscribed') {
            // Anything before this point is unknown: reload.
            this.last.set(channel, sequence)
            return 'resync'
        }
        const previous = this.last.get(channel)
        if (previous === undefined || sequence <= previous) {
            return 'ignore'
        }
        this.last.set(channel, sequence)
        return sequence === previous + 1 ? 'deliver' : 'resync'
    }

    reset(): void {
        this.last.clear()
    }
}
