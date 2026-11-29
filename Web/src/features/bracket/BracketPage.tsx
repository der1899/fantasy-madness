import { useQuery } from '@tanstack/react-query'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import { useSearchParams } from 'react-router'
import { bracket as bracketEndpoint } from '@/api/endpoints'
import { TournamentRound } from '@/api/schemas/teams'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Button } from '@/components/ui/button'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { roundLabels } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import { useMediaQuery } from '@/lib/useMediaQuery'
import { useLiveChannel } from '@/live/liveContext'
import { BracketTree } from './BracketTree'
import { GameLink } from './GameCard'
import { currentRound } from './rounds'

/** Wide enough for the whole bracket (it scrolls sideways). Tailwind's `lg`. */
const desktop = '(min-width: 64rem)'

/**
 * The tournament bracket, the same for every league (`bracket`). Phones show
 * one round at a time with arrows; `?round=` picks one, and without it the
 * page follows the current round as the tournament moves on. Wider screens
 * show the whole bracket as a tree with connecting lines (`BracketTree`).
 * Follows the tournament channel, so tip-offs and finals show up as they
 * happen. Mirrors the iOS `BracketView`.
 */
export function BracketPage() {
    const league = useCurrentLeague()
    const client = useApiClient()
    const [searchParams, setSearchParams] = useSearchParams()
    const isDesktop = useMediaQuery(desktop)
    useLiveChannel('tournament')

    const bracket = useQuery({
        queryKey: ['tournament', 'bracket'],
        queryFn: ({ signal }) => client.send(bracketEndpoint, signal),
    })

    const heading = (
        <>
            <title>{`Bracket · ${league.name}`}</title>
            <h1 className="text-2xl font-bold">Bracket</h1>
        </>
    )
    if (bracket.isPending) return <LoadingScreen label="Loading the bracket…" />
    if (bracket.isError) {
        return (
            <section className="mx-auto max-w-2xl space-y-4">
                {heading}
                <ErrorMessage error={bracket.error} />
            </section>
        )
    }

    const rounds = bracket.data.rounds
    // A round the user picked, if the bracket has it; otherwise the current one.
    const picked = TournamentRound.safeParse(searchParams.get('round'))
    const current = currentRound(bracket.data)
    const shown =
        rounds.find((round) => picked.success && round.round === picked.data) ??
        rounds.find((round) => round.round === current) ??
        rounds[0]
    if (shown === undefined) {
        return (
            <section className="mx-auto max-w-2xl space-y-4">
                {heading}
                <p className="text-muted-foreground">No games yet.</p>
            </section>
        )
    }
    const index = rounds.indexOf(shown)
    // Kept on game links so Back returns to the same round.
    const bracketSearch = searchParams.toString()

    function step(offset: number) {
        const next = rounds[index + offset]
        if (next === undefined) return
        const followsTournament = next.round === current
        setSearchParams(
            (params) => {
                const updated = new URLSearchParams(params)
                // Back on the current round: follow the tournament again.
                if (followsTournament) updated.delete('round')
                else updated.set('round', next.round)
                return updated
            },
            { replace: true },
        )
    }

    const firstFourNote = (
        <p className="text-sm text-muted-foreground">First Four winners join the Round of 64.</p>
    )

    if (isDesktop) {
        return (
            <section className="space-y-4">
                {heading}
                <BracketTree bracket={bracket.data} bracketSearch={bracketSearch} />
            </section>
        )
    }

    const label = roundLabels[shown.round]
    return (
        <section className="mx-auto max-w-2xl space-y-4">
            {heading}
            <div className="flex items-center justify-between gap-2">
                <Button
                    variant="outline"
                    size="icon"
                    aria-label="Previous round"
                    disabled={index === 0}
                    onClick={() => {
                        step(-1)
                    }}
                >
                    <ChevronLeft />
                </Button>
                <div className="text-center" aria-live="polite">
                    <h2 className="text-lg font-semibold">{label}</h2>
                    <p className="text-xs text-muted-foreground">
                        Round {index + 1} of {rounds.length}
                    </p>
                </div>
                <Button
                    variant="outline"
                    size="icon"
                    aria-label="Next round"
                    disabled={index === rounds.length - 1}
                    onClick={() => {
                        step(1)
                    }}
                >
                    <ChevronRight />
                </Button>
            </div>
            <ul className="space-y-2" aria-label={label}>
                {shown.games.map((game) => (
                    <li key={game.id}>
                        <GameLink game={game} roundLabel={label} bracketSearch={bracketSearch} />
                    </li>
                ))}
            </ul>
            {shown.round === 'firstFour' && firstFourNote}
        </section>
    )
}
