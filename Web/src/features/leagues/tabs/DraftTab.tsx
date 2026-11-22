import { draftTabLabel } from '../labels'
import { useCurrentLeague } from '../leagueContext'
import { LeagueSetupView } from './LeagueSetupView'
import { PlaceholderTab } from './PlaceholderTab'

/** League setup before the draft, the draft room during it (W5), standings after (W9). */
export function DraftTab() {
    const league = useCurrentLeague()
    return league.status === 'setup' ? (
        <LeagueSetupView league={league} />
    ) : (
        <PlaceholderTab title={draftTabLabel(league.status)} />
    )
}
