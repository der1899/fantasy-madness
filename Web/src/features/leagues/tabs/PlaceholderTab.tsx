import { useCurrentLeague } from '../leagueContext'

/** A tab whose slice isn't built yet (docs/Web_Client_Plan.md §7). */
export function PlaceholderTab({ title }: { title: string }) {
    const league = useCurrentLeague()
    return (
        <section className="space-y-2">
            <title>{`${title} · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">{title}</h1>
            <p className="text-muted-foreground">This page is coming soon.</p>
        </section>
    )
}
