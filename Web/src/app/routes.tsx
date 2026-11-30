import type { ComponentType } from 'react'
import { Navigate, type RouteObject } from 'react-router'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { LoginPage } from '@/features/auth/LoginPage'
import { RequireSignedIn } from '@/features/auth/RequireSignedIn'
import { SignupPage } from '@/features/auth/SignupPage'
import { NotFoundPage } from '@/features/home/NotFoundPage'
import { HomePage } from '@/features/leagues/HomePage'
import { LeagueLayout } from '@/features/leagues/LeagueLayout'

/**
 * A screen that downloads only when first opened (docs/Web_Client_Plan.md
 * §1.3, W12c), so the first visit fetches just the shell and that screen.
 */
function page(load: () => Promise<ComponentType>): Pick<RouteObject, 'lazy'> {
    return { lazy: async () => ({ Component: await load() }) }
}

/** Every screen (docs/Web_Client_Plan.md §1.3). */
export const routes: RouteObject[] = [
    { path: '/login', element: <LoginPage /> },
    { path: '/signup', element: <SignupPage /> },
    {
        element: <RequireSignedIn />,
        // Shown while the first screen downloads.
        HydrateFallback: () => <LoadingScreen label="Loading…" />,
        children: [
            { index: true, element: <HomePage /> },
            {
                path: '/leagues/new',
                ...page(
                    async () =>
                        (await import('@/features/leagues/CreateLeaguePage')).CreateLeaguePage,
                ),
            },
            {
                path: '/join',
                ...page(async () => (await import('@/features/leagues/JoinPage')).JoinPage),
            },
            {
                path: '/join/:code',
                ...page(
                    async () => (await import('@/features/leagues/JoinInvitePage')).JoinInvitePage,
                ),
            },
            {
                path: '/leagues/:leagueID',
                element: <LeagueLayout />,
                children: [
                    // Each league opens on My Team, as on iOS.
                    { index: true, element: <Navigate to="team" replace /> },
                    ...['team', 'team/:teamID'].map((path) => ({
                        path,
                        ...page(async () => (await import('@/features/team/TeamPage')).TeamPage),
                    })),
                    {
                        path: 'players',
                        ...page(
                            async () =>
                                (await import('@/features/players/PlayersPage')).PlayersPage,
                        ),
                    },
                    {
                        path: 'players/:playerID',
                        ...page(
                            async () =>
                                (await import('@/features/players/PlayerDetailPage'))
                                    .PlayerDetailPage,
                        ),
                    },
                    {
                        path: 'draft',
                        ...page(
                            async () => (await import('@/features/leagues/tabs/DraftTab')).DraftTab,
                        ),
                    },
                    {
                        path: 'bracket',
                        ...page(
                            async () =>
                                (await import('@/features/bracket/BracketPage')).BracketPage,
                        ),
                    },
                    {
                        path: 'bracket/games/:gameID',
                        ...page(
                            async () =>
                                (await import('@/features/bracket/GameDetailPage')).GameDetailPage,
                        ),
                    },
                    {
                        path: 'more',
                        ...page(
                            async () => (await import('@/features/leagues/tabs/MoreTab')).MoreTab,
                        ),
                    },
                    {
                        path: 'more/settings',
                        ...page(
                            async () =>
                                (await import('@/features/leagues/more/LeagueSettingsPage'))
                                    .LeagueSettingsPage,
                        ),
                    },
                    {
                        path: 'more/waivers',
                        ...page(
                            async () =>
                                (await import('@/features/leagues/more/WaiversPage')).WaiversPage,
                        ),
                    },
                    {
                        path: 'more/appearance',
                        ...page(
                            async () =>
                                (await import('@/features/leagues/more/AppearancePage'))
                                    .AppearancePage,
                        ),
                    },
                    {
                        path: 'more/simulation',
                        ...page(
                            async () =>
                                (await import('@/features/simulation/SimulationPage'))
                                    .SimulationPage,
                        ),
                    },
                    {
                        path: 'more/simulation/correct',
                        ...page(
                            async () =>
                                (await import('@/features/simulation/StatCorrectionPage'))
                                    .StatCorrectionPage,
                        ),
                    },
                ],
            },
        ],
    },
    { path: '*', element: <NotFoundPage /> },
]
