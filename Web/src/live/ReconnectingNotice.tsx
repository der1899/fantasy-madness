import { useLiveState } from './liveContext'

/** Shown while live updates are reconnecting after a drop. */
export function ReconnectingNotice() {
    const { isReconnecting } = useLiveState()
    return (
        <p role="status" className="text-sm text-muted-foreground">
            {isReconnecting ? 'Reconnecting…' : ''}
        </p>
    )
}
