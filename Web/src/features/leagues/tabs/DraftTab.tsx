import { DraftRoom } from '@/features/draft/DraftRoom'
import { StandingsView } from '@/features/standings/StandingsView'
import { useCurrentLeague } from '../leagueContext'
import { LeagueSetupView } from './LeagueSetupView'

/** League setup before the draft, the draft room during it, standings after. */
export function DraftTab() {
    const league = useCurrentLeague()
    switch (league.status) {
        case 'setup':
            return <LeagueSetupView league={league} />
        case 'drafting':
            return <DraftRoom league={league} />
        default:
            return <StandingsView league={league} />
    }
}
