import { useQuery } from '@tanstack/react-query'
import { simulationStatus } from '@/api/endpoints'
import { APIClientError } from '@/api/errors'
import { APIErrorCode } from '@/api/schemas/error'
import { useApiClient } from '@/app/apiContext'

/** Clock speeds to pick from. Mirrors the iOS `SimulationModel.Speed.choices`. */
export const speedChoices = [
    { value: 0, label: 'Paused' },
    { value: 1, label: 'Real time' },
    { value: 60, label: '1 min = 1 hour' },
    { value: 360, label: '1 min = 6 hours' },
    { value: 1440, label: '1 min = 1 day' },
] as const

/** While the clock runs on its own, the status reloads this often. */
export const runningRefreshMs = 2000

/**
 * The simulation status, under `['sim']`. Refreshes every 2 seconds while
 * the clock runs on its own.
 */
export function useSimulationStatus() {
    const client = useApiClient()
    return useQuery({
        queryKey: ['sim'],
        queryFn: ({ signal }) => client.send(simulationStatus, signal),
        retry: false,
        refetchInterval: (query) => ((query.state.data?.speed ?? 0) > 0 ? runningRefreshMs : false),
    })
}

/**
 * Whether the server has the simulation tools: they answer, or say no
 * tournament is loaded yet. Outside simulation mode the routes don't exist.
 */
export function isSimulationServer(status: ReturnType<typeof useSimulationStatus>): boolean {
    return (
        status.isSuccess ||
        (status.error instanceof APIClientError && status.error.code === APIErrorCode.noTournament)
    )
}

/** Not in simulation mode: the server answered 404 without one of its own codes. */
export function isNotSimulationServer(error: unknown): boolean {
    return error instanceof APIClientError && error.status === 404 && error.code === undefined
}

/**
 * A seed to show. The server's own random seeds can be larger than a
 * browser number holds exactly; those can't be shown or typed back in.
 */
export function seedLabel(seed: number | undefined): string {
    if (seed === undefined) return '—'
    return Number.isSafeInteger(seed) ? String(seed) : 'Random (too long to show)'
}

/** A random seed short enough to read and type back in. */
export function randomSeed(): number {
    return Math.floor(Math.random() * 999_999) + 1
}

/** The seed typed in: empty, a whole number the browser holds exactly, or not valid. */
export function parseSeed(text: string): number | undefined | 'invalid' {
    const trimmed = text.trim()
    if (trimmed === '') return undefined
    if (!/^\d+$/.test(trimmed)) return 'invalid'
    const seed = Number(trimmed)
    return Number.isSafeInteger(seed) ? seed : 'invalid'
}
