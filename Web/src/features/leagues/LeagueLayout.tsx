import { useEffect } from 'react'
import { Link, NavLink, Outlet, useParams } from 'react-router'
import { APIClientError } from '@/api/errors'
import { AccountMenu } from '@/components/AccountMenu'
import { ErrorMessage } from '@/components/ErrorMessage'
import { SimplePage } from '@/components/SimplePage'
import { Button } from '@/components/ui/button'
import { cn } from '@/lib/utils'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { leagueChannel } from '@/api/schemas/live'
import { useLiveChannel } from '@/live/liveContext'
import { ReconnectingNotice } from '@/live/ReconnectingNotice'
import { draftTabLabel } from './labels'
import type { LeagueContext } from './leagueContext'
import { LeagueSwitcher } from './LeagueSwitcher'
import { useLeague } from './queries'
import { forgetLeague, rememberedLeague, rememberLeague } from './selectedLeague'
import { useSignedInUser } from './useSignedInUser'

/**
 * `/leagues/:leagueID`: the league switcher and account menu on top, then
 * the tabs (docs/System_Architecture.md §3, navigation). The tab bar sits
 * under the header on wide screens and along the bottom on phones.
 */
export function LeagueLayout() {
    const leagueID = useParams().leagueID ?? ''
    const user = useSignedInUser()
    const league = useLeague(leagueID)
    const notFound = league.error instanceof APIClientError && league.error.status === 404
    // Live updates for this league reload what they change (§6).
    useLiveChannel(leagueChannel(leagueID))

    useEffect(() => {
        if (league.data) {
            rememberLeague(user.id, league.data.id)
        } else if (notFound && rememberedLeague(user.id) === leagueID) {
            forgetLeague(user.id)
        }
    }, [league.data, notFound, leagueID, user.id])

    if (league.isPending) {
        return <LoadingScreen label="Loading the league…" />
    }
    if (league.isError) {
        return (
            <SimplePage title="League">
                <h1 className="text-xl font-semibold">
                    {notFound ? 'We couldn’t find that league' : 'Couldn’t load the league'}
                </h1>
                <ErrorMessage error={league.error} />
                {notFound ? (
                    <Link to="/">Go to your leagues</Link>
                ) : (
                    <Button onClick={() => void league.refetch()}>Try again</Button>
                )}
            </SimplePage>
        )
    }

    const tabs = [
        { to: 'team', label: 'My Team' },
        { to: 'players', label: 'Players' },
        { to: 'draft', label: draftTabLabel(league.data.status) },
        { to: 'bracket', label: 'Bracket' },
        { to: 'more', label: 'More' },
    ]
    const context: LeagueContext = { league: league.data }

    return (
        <div className="min-h-screen pb-16 md:pb-0">
            <header className="sticky top-0 z-10 border-b bg-card/95 backdrop-blur">
                <div className="mx-auto flex max-w-5xl items-center justify-between gap-2 px-2 py-1">
                    <LeagueSwitcher current={league.data} />
                    <div className="flex items-center gap-2">
                        <ReconnectingNotice />
                        <AccountMenu />
                    </div>
                </div>
            </header>
            <nav
                aria-label="League"
                className="fixed inset-x-0 bottom-0 z-10 border-t bg-card/95 backdrop-blur md:static md:border-t-0 md:border-b"
            >
                <ul className="mx-auto flex max-w-5xl justify-around md:justify-start md:gap-1 md:px-2">
                    {tabs.map((tab) => (
                        <li key={tab.to}>
                            <NavLink
                                to={tab.to}
                                className={({ isActive }) =>
                                    cn(
                                        'block px-3 py-3 text-sm no-underline md:py-2',
                                        isActive
                                            ? 'font-semibold text-link md:border-b-2 md:border-primary'
                                            : 'text-muted-foreground hover:text-foreground',
                                    )
                                }
                            >
                                {tab.label}
                            </NavLink>
                        </li>
                    ))}
                </ul>
            </nav>
            {/* Keyed by league, so switching leagues starts each page fresh. */}
            <main key={league.data.id} className="mx-auto max-w-5xl p-4">
                <Outlet context={context} />
            </main>
        </div>
    )
}
