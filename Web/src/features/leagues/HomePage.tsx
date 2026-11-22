import { Navigate, Link } from 'react-router'
import { ErrorMessage } from '@/components/ErrorMessage'
import { SimplePage } from '@/components/SimplePage'
import { Button } from '@/components/ui/button'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { useLeagues } from './queries'
import { rememberedLeague } from './selectedLeague'
import { useSignedInUser } from './useSignedInUser'

/**
 * `/`: opens the league the user last had open (or their first), or welcomes
 * someone who isn't in a league yet.
 */
export function HomePage() {
    const user = useSignedInUser()
    const leagues = useLeagues()

    if (leagues.isPending) {
        return <LoadingScreen label="Loading your leagues…" />
    }
    if (leagues.isError) {
        return (
            <SimplePage title="Leagues">
                <h1 className="text-xl font-semibold">Couldn’t load your leagues</h1>
                <ErrorMessage error={leagues.error} />
                <Button onClick={() => void leagues.refetch()}>Try again</Button>
            </SimplePage>
        )
    }

    const remembered = rememberedLeague(user.id)
    const target = leagues.data.find((league) => league.id === remembered) ?? leagues.data[0]
    if (target) {
        return <Navigate to={`/leagues/${target.id}`} replace />
    }

    return (
        <SimplePage title="Welcome">
            <div className="space-y-4 pt-8 text-center">
                <h1 className="text-2xl font-bold">No leagues yet</h1>
                <p className="text-muted-foreground">
                    Create a league and invite friends (or fill it with CPU teams), or join one with
                    an invite code.
                </p>
                <div className="flex justify-center gap-2">
                    <Button asChild>
                        <Link to="/leagues/new" className="no-underline">
                            Create league
                        </Link>
                    </Button>
                    <Button asChild variant="outline">
                        <Link to="/join" className="no-underline">
                            Join with code
                        </Link>
                    </Button>
                </div>
            </div>
        </SimplePage>
    )
}
