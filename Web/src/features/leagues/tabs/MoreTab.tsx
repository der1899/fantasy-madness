import { ChevronRight } from 'lucide-react'
import { Link } from 'react-router'
import { useCurrentLeague } from '../leagueContext'

/** More: waivers and league settings; simulation and account come in later slices. */
export function MoreTab() {
    const league = useCurrentLeague()
    return (
        <section className="space-y-4">
            <title>{`More · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">More</h1>
            <ul className="divide-y rounded-lg border">
                <li>
                    <Link
                        to="waivers"
                        className="flex items-center justify-between px-3 py-3 text-foreground no-underline hover:bg-muted"
                    >
                        Waivers
                        <ChevronRight aria-hidden="true" className="size-4 text-muted-foreground" />
                    </Link>
                </li>
                <li>
                    <Link
                        to="settings"
                        className="flex items-center justify-between px-3 py-3 text-foreground no-underline hover:bg-muted"
                    >
                        League settings
                        <ChevronRight aria-hidden="true" className="size-4 text-muted-foreground" />
                    </Link>
                </li>
            </ul>
        </section>
    )
}
