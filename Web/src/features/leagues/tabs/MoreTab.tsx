import { ChevronRight } from 'lucide-react'
import { Link } from 'react-router'
import { isSimulationServer, useSimulationStatus } from '@/features/simulation/simulation'
import { useCurrentLeague } from '../leagueContext'

/**
 * More: waivers, league settings, and, on a server in simulation mode, the
 * simulation tools. Account comes in a later slice.
 */
export function MoreTab() {
    const league = useCurrentLeague()
    const simulation = useSimulationStatus()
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
