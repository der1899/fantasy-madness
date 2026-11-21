import type { ReactNode } from 'react'

/** A single card-sized column in the middle of the screen. */
export function CenteredPage({ children }: { children: ReactNode }) {
    return (
        <main className="grid min-h-screen place-items-center p-4">
            <div className="w-full max-w-sm">{children}</div>
        </main>
    )
}
