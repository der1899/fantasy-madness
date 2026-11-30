import { Navigate, type RouteObject } from 'react-router'
import { LoginPage } from '@/features/auth/LoginPage'
import { RequireSignedIn } from '@/features/auth/RequireSignedIn'
import { BracketPage } from '@/features/bracket/BracketPage'
import { GameDetailPage } from '@/features/bracket/GameDetailPage'
import { SignupPage } from '@/features/auth/SignupPage'
import { NotFoundPage } from '@/features/home/NotFoundPage'
import { CreateLeaguePage } from '@/features/leagues/CreateLeaguePage'
import { HomePage } from '@/features/leagues/HomePage'
import { JoinInvitePage } from '@/features/leagues/JoinInvitePage'
import { JoinPage } from '@/features/leagues/JoinPage'
import { LeagueLayout } from '@/features/leagues/LeagueLayout'
import { AppearancePage } from '@/features/leagues/more/AppearancePage'
import { LeagueSettingsPage } from '@/features/leagues/more/LeagueSettingsPage'
import { WaiversPage } from '@/features/leagues/more/WaiversPage'
import { DraftTab } from '@/features/leagues/tabs/DraftTab'
import { MoreTab } from '@/features/leagues/tabs/MoreTab'
import { PlayerDetailPage } from '@/features/players/PlayerDetailPage'
import { PlayersPage } from '@/features/players/PlayersPage'
import { TeamPage } from '@/features/team/TeamPage'

/** Every screen (docs/Web_Client_Plan.md §1.3). */
export const routes: RouteObject[] = [
    { path: '/login', element: <LoginPage /> },
    { path: '/signup', element: <SignupPage /> },
    {
        element: <RequireSignedIn />,
        children: [
            { index: true, element: <HomePage /> },
            { path: '/leagues/new', element: <CreateLeaguePage /> },
            { path: '/join', element: <JoinPage /> },
            { path: '/join/:code', element: <JoinInvitePage /> },
            {
                path: '/leagues/:leagueID',
                element: <LeagueLayout />,
                children: [
                    // Each league opens on My Team, as on iOS.
                    { index: true, element: <Navigate to="team" replace /> },
                    { path: 'team', element: <TeamPage /> },
                    { path: 'team/:teamID', element: <TeamPage /> },
                    { path: 'players', element: <PlayersPage /> },
                    { path: 'players/:playerID', element: <PlayerDetailPage /> },
                    { path: 'draft', element: <DraftTab /> },
                    { path: 'bracket', element: <BracketPage /> },
                    { path: 'bracket/games/:gameID', element: <GameDetailPage /> },
                    { path: 'more', element: <MoreTab /> },
                    { path: 'more/settings', element: <LeagueSettingsPage /> },
                    { path: 'more/waivers', element: <WaiversPage /> },
                    { path: 'more/appearance', element: <AppearancePage /> },
                    // Testing tools: loaded only when opened (§1.3).
                    {
                        path: 'more/simulation',
                        lazy: async () => ({
                            Component: (await import('@/features/simulation/SimulationPage'))
                                .SimulationPage,
                        }),
                    },
                    {
                        path: 'more/simulation/correct',
                        lazy: async () => ({
                            Component: (await import('@/features/simulation/StatCorrectionPage'))
                                .StatCorrectionPage,
                        }),
                    },
                ],
            },
        ],
    },
    { path: '*', element: <NotFoundPage /> },
]
