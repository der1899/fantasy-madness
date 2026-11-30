import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ChevronRight } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import {
    advanceSimulation,
    setSimulationSpeed,
    startSimulation,
    tournament as tournamentEndpoint,
} from '@/api/endpoints'
import { APIClientError } from '@/api/errors'
import { APIErrorCode } from '@/api/schemas/error'
import type { AdvanceSimulationRequest } from '@/api/schemas/simulation'
import { useApiClient } from '@/app/apiContext'
import { Details } from '@/components/Details'
import { ErrorMessage } from '@/components/ErrorMessage'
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
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { LoadingScreen } from '@/features/auth/LoadingScreen'
import { roundLabels } from '@/features/leagues/labels'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import {
    isNotSimulationServer,
    parseSeed,
    randomSeed,
    runningRefreshMs,
    seedLabel,
    speedChoices,
    useSimulationStatus,
} from './simulation'

const timeFormat = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' })

/**
 * Testing tools for a server in simulation mode (`more/simulation`): load a
 * mock tournament, move tournament time forward, set how fast the clock
 * runs, and correct a box score. Every league reloads after each step.
 * Mirrors the iOS `SimulationView`.
 */
export function SimulationPage() {
    const league = useCurrentLeague()
    const client = useApiClient()
    const queryClient = useQueryClient()
    const status = useSimulationStatus()
    const isRunning = (status.data?.speed ?? 0) > 0
    const tournament = useQuery({
        queryKey: ['tournament'],
        queryFn: ({ signal }) => client.send(tournamentEndpoint, signal),
        retry: false,
        refetchInterval: isRunning ? runningRefreshMs : false,
    })
    const [hoursText, setHoursText] = useState('6')
    // 1 to 48 whole hours; anything else disables the button.
    const hours = Number(hoursText)
    const hoursValid = Number.isInteger(hours) && hours >= 1 && hours <= 48
    const [seedText, setSeedText] = useState('')
    const [confirmingEnd, setConfirmingEnd] = useState(false)
    // The server's reason a restart needs confirming (a league has started).
    const [restartReason, setRestartReason] = useState<string>()

    const step = useMutation({
        mutationFn: async (action: () => Promise<unknown>) => action(),
        // League statuses change as the tournament moves (complete) or
        // restarts (setup); scores, locks, and the bracket change too.
        onSettled: () => queryClient.invalidateQueries(),
    })

    function advance(request: AdvanceSimulationRequest) {
        step.mutate(() => client.send(advanceSimulation(request)))
    }

    function load(force: boolean) {
        const parsed = parseSeed(seedText)
        if (parsed === 'invalid') return
        // Picked here when left empty, so it's short enough to show and reuse.
        const seed = parsed ?? randomSeed()
        setRestartReason(undefined)
        step.mutate(() => client.send(startSimulation({ seed, force: force || undefined })), {
            onSuccess: () => setSeedText(''),
            onError: (error) => {
                if (
                    error instanceof APIClientError &&
                    error.code === APIErrorCode.leaguesInProgress
                ) {
                    setSeedText(String(seed))
                    setRestartReason(error.response?.reason)
                }
            },
        })
    }

    if (status.isPending || tournament.isPending) {
        return <LoadingScreen label="Loading the simulation…" />
    }
    const heading = (
        <>
            <title>{`Simulation · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    More
                </Link>
                <h1 className="text-2xl font-bold">Simulation</h1>
            </div>
        </>
    )
    if (status.isError && isNotSimulationServer(status.error)) {
        return (
            <section className="mx-auto max-w-2xl space-y-4">
                {heading}
                <p className="text-muted-foreground">
                    Simulation tools aren’t turned on for this server. To use them, start the server
                    with SIMULATION_MODE=true.
                </p>
            </section>
        )
    }

    const sim = status.data
    const loaded = tournament.data
    const seedError = parseSeed(seedText) === 'invalid'
    const isWorking = step.isPending
    // A restart conflict shows in its dialog instead.
    const problem = restartReason === undefined ? step.error : null

    return (
        <section className="mx-auto max-w-2xl space-y-6">
            {heading}

            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Tournament</h2>
                {loaded && sim ? (
                    <Details
                        rows={[
                            [
                                'Round',
                                loaded.isComplete
                                    ? 'Complete'
                                    : loaded.currentRound
                                      ? roundLabels[loaded.currentRound]
                                      : '—',
                            ],
                            ['Tournament time', timeFormat.format(sim.simulatedTime)],
                            ...(sim.nextEventAt
                                ? [
                                      [
                                          'Next tip-off or final',
                                          timeFormat.format(sim.nextEventAt),
                                      ] as [string, string],
                                  ]
                                : []),
                            ['Events played', String(sim.eventsPlayed)],
                            ['Seed', seedLabel(loaded.seed)],
                        ]}
                    />
                ) : (
                    <p className="text-muted-foreground">No tournament is loaded.</p>
                )}
            </div>

            {tournament.isError &&
                !(
                    tournament.error instanceof APIClientError &&
                    tournament.error.code === APIErrorCode.noTournament
                ) && <ErrorMessage error={tournament.error} />}
            {problem && <ErrorMessage error={problem} />}

            {sim && loaded && !loaded.isComplete && (
                <div className="space-y-3">
                    <h2 className="text-lg font-semibold">Move time forward</h2>
                    <div className="flex flex-wrap gap-2">
                        <Button disabled={isWorking} onClick={() => advance({ mode: 'nextEvent' })}>
                            Next tip-off or final
                        </Button>
                        <Button
                            disabled={isWorking}
                            onClick={() => advance({ mode: 'endOfRound' })}
                        >
                            End of this round
                        </Button>
                        <Button
                            variant="outline"
                            disabled={isWorking}
                            onClick={() => setConfirmingEnd(true)}
                        >
                            Through the championship
                        </Button>
                    </div>
                    <div className="flex flex-wrap items-end gap-2">
                        <div className="space-y-1">
                            <Label htmlFor="sim-hours">Hours</Label>
                            <Input
                                id="sim-hours"
                                type="number"
                                min={1}
                                max={48}
                                value={hoursText}
                                onChange={(event) => setHoursText(event.target.value)}
                                aria-invalid={!hoursValid}
                                className="w-24"
                            />
                        </div>
                        <Button
                            variant="outline"
                            disabled={isWorking || !hoursValid}
                            onClick={() => advance({ mode: 'hours', hours })}
                        >
                            {hoursValid
                                ? `Forward ${hours} ${hours === 1 ? 'hour' : 'hours'}`
                                : 'Forward (1 to 48 hours)'}
                        </Button>
                    </div>
                    <div className="space-y-1">
                        <Label htmlFor="sim-speed">Clock speed</Label>
                        <select
                            id="sim-speed"
                            value={sim.speed}
                            disabled={isWorking}
                            onChange={(event) => {
                                const speed = Number(event.target.value)
                                step.mutate(() => client.send(setSimulationSpeed(speed)))
                            }}
                            className="h-9 rounded-md border bg-card px-2 text-sm"
                        >
                            {speedChoices.map((choice) => (
                                <option key={choice.value} value={choice.value}>
                                    {choice.label}
                                </option>
                            ))}
                            {!speedChoices.some((choice) => choice.value === sim.speed) && (
                                <option value={sim.speed}>{`${sim.speed}×`}</option>
                            )}
                        </select>
                    </div>
                    <p className="text-sm text-muted-foreground">
                        Everything in between happens in order: games, lineup locks, unlocks, and
                        claims batches. “End of this round” also waits out each league’s unlock
                        delay.
                    </p>
                    {isWorking && (
                        <p role="status" className="text-sm text-muted-foreground">
                            Working…
                        </p>
                    )}
                </div>
            )}

            {sim && (league.status === 'active' || league.status === 'complete') && (
                <div className="space-y-2">
                    <ul className="divide-y rounded-lg border bg-card">
                        <li>
                            <Link
                                to="correct"
                                className="flex items-center justify-between px-3 py-3 text-foreground no-underline hover:bg-muted"
                            >
                                Correct a box score
                                <ChevronRight
                                    aria-hidden="true"
                                    className="size-4 text-muted-foreground"
                                />
                            </Link>
                        </li>
                    </ul>
                    <p className="text-sm text-muted-foreground">
                        Uses {league.name}’s player list. Every league’s scores update.
                    </p>
                </div>
            )}

            <form
                className="space-y-3"
                onSubmit={(event) => {
                    event.preventDefault()
                    load(false)
                }}
            >
                <h2 className="text-lg font-semibold">Mock tournament</h2>
                <div className="space-y-1">
                    <Label htmlFor="sim-seed">Seed (optional)</Label>
                    <Input
                        id="sim-seed"
                        inputMode="numeric"
                        value={seedText}
                        onChange={(event) => setSeedText(event.target.value)}
                        aria-invalid={seedError}
                        aria-describedby="sim-seed-help"
                        className="w-48"
                    />
                    <p id="sim-seed-help" className="text-sm text-muted-foreground">
                        {seedError
                            ? 'Enter a whole number, or leave it empty for a random one.'
                            : 'The same seed always plays out the same way. Leave it empty for a random one.'}
                    </p>
                </div>
                <Button type="submit" disabled={isWorking || seedError}>
                    {loaded ? 'Load new tournament' : 'Load tournament'}
                </Button>
            </form>

            <AlertDialog open={confirmingEnd} onOpenChange={setConfirmingEnd}>
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Play the rest of the tournament?</AlertDialogTitle>
                        <AlertDialogDescription>
                            Every game, unlock, and claims batch happens in order. This can take a
                            moment.
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction onClick={() => advance({ mode: 'endOfTournament' })}>
                            Play through the championship
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>

            <AlertDialog
                open={restartReason !== undefined}
                onOpenChange={(open) => !open && setRestartReason(undefined)}
            >
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>Restart the tournament?</AlertDialogTitle>
                        <AlertDialogDescription>{restartReason}</AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel>Cancel</AlertDialogCancel>
                        <AlertDialogAction variant="destructive" onClick={() => load(true)}>
                            Restart and reset leagues
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </section>
    )
}
