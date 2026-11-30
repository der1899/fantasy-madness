import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { AccountMenu } from './AccountMenu'

/** A signed-in page outside any league: the app name, the account menu, and one column. */
export function SimplePage({ title, children }: { title: string; children: ReactNode }) {
    return (
        <div className="min-h-screen">
            <title>{`${title} · Fantasy Madness`}</title>
            <header className="flex items-center justify-between border-b bg-card/95 px-4 py-2">
                <Link to="/" className="font-semibold text-foreground no-underline">
                    Fantasy Madness
                </Link>
                <AccountMenu />
            </header>
            <main className="mx-auto max-w-lg space-y-6 p-4">{children}</main>
        </div>
    )
}
