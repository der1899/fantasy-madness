import { DraftRoom } from '@/features/draft/DraftRoom'
import { draftTabLabel } from '../labels'
import { useCurrentLeague } from '../leagueContext'
import { LeagueSetupView } from './LeagueSetupView'
import { PlaceholderTab } from './PlaceholderTab'

/** League setup before the draft, the draft room during it, standings after (W9). */
export function DraftTab() {
    const league = useCurrentLeague()
    switch (league.status) {
        case 'setup':
            return <LeagueSetupView league={league} />
        case 'drafting':
            return <DraftRoom league={league} />
        default:
            return <PlaceholderTab title={draftTabLabel(league.status)} />
    }
}
