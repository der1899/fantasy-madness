import { useState } from 'react'
import { useSession, useSessionState } from '@/auth/sessionContext'
import { ButtonRow, LinkRow, ListSection, ValueRow } from '@/components/ListSection'
import { Page } from '@/components/Page'
import {
    AlertDialog,
    AlertDialogAction,
    AlertDialogCancel,
    AlertDialogContent,
    AlertDialogDescription,
    AlertDialogFooter,
    AlertDialogHeader,
    AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { isSimulationServer, useSimulationStatus } from '@/features/simulation/simulation'
import { themes, useTheme } from '@/theme/theme'
import { myTeam, settingsSummary } from '../labels'
import { useCurrentLeague } from '../leagueContext'

/**
 * More, in the iOS sections (`MoreView`): the league (Waivers once the draft
 * is done, League settings, your team), Testing (Simulation, on a server in
 * simulation mode), Account (who's signed in, Sign out), and App (Appearance).
 */
export function MoreTab() {
    const league = useCurrentLeague()
    const session = useSession()
    const state = useSessionState()
    const simulation = useSimulationStatus()
    const theme = useTheme()
    const [confirmingSignOut, setConfirmingSignOut] = useState(false)
    const user = state.status === 'signedIn' ? state.user : undefined
    const team = user ? myTeam(league, user.id) : undefined
    const drafted = league.status === 'active' || league.status === 'complete'

    return (
        <Page title="More" documentTitle={`More · ${league.name}`}>
            <ListSection title={league.name}>
                {drafted && <LinkRow to="waivers">Waivers</LinkRow>}
                <LinkRow to="settings" value={settingsSummary(league.settings)}>
                    League settings
                </LinkRow>
                {team && <ValueRow label="Your team" value={team.name} />}
            </ListSection>

            {isSimulationServer(simulation) && (
                <ListSection title="Testing">
                    <LinkRow to="simulation">Simulation</LinkRow>
                </ListSection>
            )}

            <ListSection title="Account">
                {user && <ValueRow label="Username" value={user.username} />}
                <ButtonRow destructive onClick={() => setConfirmingSignOut(true)}>
                    Sign out
                </ButtonRow>
            </ListSection>

            <ListSection title="App">
                <LinkRow
                    to="appearance"
                    value={themes.find((option) => option.value === theme)?.label}
                >
                    Appearance
                </LinkRow>
            </ListSection>

            <AlertDialog open={confirmingSignOut} onOpenChange={setConfirmingSignOut}>
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Sign out of Fantasy Madness?</AlertDialogTitle>
                        <AlertDialogDescription>
                            You can sign back in any time with your username and password.
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction variant="destructive" onClick={() => session.signOut()}>
                            Sign out
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </Page>
    )
}
