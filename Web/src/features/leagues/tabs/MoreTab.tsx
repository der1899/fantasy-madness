import { ChevronRight } from 'lucide-react'
import { Link } from 'react-router'
import { isSimulationServer, useSimulationStatus } from '@/features/simulation/simulation'
import { themes, useTheme } from '@/theme/theme'
import { useCurrentLeague } from '../leagueContext'

/**
 * More: waivers, league settings, and, on a server in simulation mode, the
 * simulation tools. Account comes in a later slice.
 */
export function MoreTab() {
    const league = useCurrentLeague()
    const simulation = useSimulationStatus()
    const theme = useTheme()
    return (
        <section className="space-y-4">
            <title>{`More · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">More</h1>
            <ul className="divide-y rounded-lg border bg-card">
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
                <li>
                    <Link
                        to="appearance"
                        className="flex items-center justify-between px-3 py-3 text-foreground no-underline hover:bg-muted"
                    >
                        Appearance
                        <span className="flex items-center gap-2 text-sm text-muted-foreground">
                            {themes.find((option) => option.value === theme)?.label}
                            <ChevronRight aria-hidden="true" className="size-4" />
                        </span>
                    </Link>
                </li>
                {isSimulationServer(simulation) && (
                    <li>
                        <Link
                            to="simulation"
                            className="flex items-center justify-between px-3 py-3 text-foreground no-underline hover:bg-muted"
                        >
                            Simulation
                            <ChevronRight
                                aria-hidden="true"
                                className="size-4 text-muted-foreground"
                            />
                        </Link>
                    </li>
                )}
            </ul>
        </section>
    )
}
