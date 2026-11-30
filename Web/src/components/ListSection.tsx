import { ChevronRight } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link, type To } from 'react-router'
import { cn } from '@/lib/utils'

/**
 * A titled group of rows on a card, with an optional note under it, like an
 * iOS list section (More, Appearance).
 */
export function ListSection({
    title,
    footer,
    children,
}: {
    title?: string
    footer?: ReactNode
    children: ReactNode
}) {
    return (
        <div className="space-y-2">
            {title && <h2 className="text-lg font-semibold">{title}</h2>}
            <ul className="divide-y rounded-lg border bg-card" aria-label={title}>
                {children}
            </ul>
            {footer && <p className="text-sm text-muted-foreground">{footer}</p>}
        </div>
    )
}

const row = 'flex w-full items-center justify-between gap-3 px-3 py-3 text-left'

/** A row that opens another screen, with an optional value on the right. */
export function LinkRow({
    to,
    value,
    children,
}: {
    to: To
    value?: ReactNode
    children: ReactNode
}) {
    return (
        <li>
            <Link to={to} className={cn(row, 'text-foreground no-underline hover:bg-muted')}>
                {children}
                {/* Keeps the label and value apart when read aloud. */}{' '}
                <span className="flex items-center gap-2 text-sm text-muted-foreground">
                    {value}
                    <ChevronRight aria-hidden="true" className="size-4" />
                </span>
            </Link>
        </li>
    )
}

/** A label and its value, like iOS `LabeledContent`. */
export function ValueRow({ label, value }: { label: ReactNode; value: ReactNode }) {
    return (
        <li className={row}>
            <span>{label}</span> <span className="text-right text-muted-foreground">{value}</span>
        </li>
    )
}

/** A row that does something, such as Sign out. */
export function ButtonRow({
    onClick,
    destructive = false,
    children,
}: {
    onClick: () => void
    destructive?: boolean
    children: ReactNode
}) {
    return (
        <li>
            <button
                type="button"
                onClick={onClick}
                className={cn(
                    row,
                    'hover:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50 focus-visible:outline-none',
                    destructive && 'text-destructive',
                )}
            >
                {children}
            </button>
        </li>
    )
}
