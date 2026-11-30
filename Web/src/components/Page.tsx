import type { ReactNode } from 'react'
import { Link, type To } from 'react-router'
import { cn } from '@/lib/utils'

/**
 * One screen: the browser tab's title, an optional back link, the heading,
 * an optional line under it, then the content. `narrow` (the default) is a
 * readable column, like an iOS list; `wide` uses the whole page for screens
 * laid out in columns (the draft room, the bracket, Players).
 */
export function Page({
    title,
    documentTitle = title,
    back,
    subtitle,
    width = 'narrow',
    children,
}: {
    /** The heading. */
    title: string
    /** The browser tab's title; usually "<title> · <league>". */
    documentTitle?: string
    back?: { to: To; label: string; state?: unknown }
    subtitle?: ReactNode
    width?: 'narrow' | 'wide'
    children?: ReactNode
}) {
    return (
        <section className={cn('space-y-6', width === 'narrow' && 'mx-auto max-w-2xl')}>
            <title>{documentTitle}</title>
            <div className="space-y-1">
                {back && (
                    <Link to={back.to} relative="path" state={back.state} className="text-sm">
                        {back.label}
                    </Link>
                )}
                <h1 className="text-2xl font-bold">{title}</h1>
                {subtitle && <div className="text-muted-foreground">{subtitle}</div>}
            </div>
            {children}
        </section>
    )
}
