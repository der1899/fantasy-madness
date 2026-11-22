import { useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { updateSettings } from '@/api/endpoints'
import type { LeagueSettings } from '@/api/schemas/league'
import { useApiClient } from '@/app/apiContext'
import { ErrorMessage } from '@/components/ErrorMessage'
import { Alert, AlertTitle } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import { useCurrentLeague } from '../leagueContext'
import { LeagueSettingsFields, LeagueSettingsSummary } from '../LeagueSettingsFields'
import { useLeagueAction } from '../useLeagueAction'
import { useSignedInUser } from '../useSignedInUser'

/**
 * The league's settings. The commissioner edits them until the draft starts
 * (RULES.md §1); everyone else sees them read-only, as on iOS.
 */
export function LeagueSettingsPage() {
    const league = useCurrentLeague()
    const user = useSignedInUser()
    const client = useApiClient()
    const canEdit = league.status === 'setup' && league.commissionerUserID === user.id
    // Edits a copy; `undefined` means no changes yet.
    const [draft, setDraft] = useState<LeagueSettings | undefined>()
    const [statsAreValid, setStatsAreValid] = useState(true)
    // Bumped after a save or discard, so the fields show the league's values
    // again (number fields keep what was typed otherwise).
    const [revision, setRevision] = useState(0)
    const save = useLeagueAction((settings: LeagueSettings) =>
        client.send(updateSettings(settings, league.id)),
    )
    const settings = draft ?? league.settings
    const hasChanges =
        draft !== undefined && JSON.stringify(draft) !== JSON.stringify(league.settings)

    function reset() {
        setDraft(undefined)
        setStatsAreValid(true)
        setRevision((value) => value + 1)
    }

    function submit(event: FormEvent<HTMLFormElement>) {
        event.preventDefault()
        if (draft && hasChanges && statsAreValid) {
            save.mutate(draft, { onSuccess: reset })
        }
    }

    return (
        <section className="mx-auto max-w-lg space-y-6">
            <title>{`League settings · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    More
                </Link>
                <h1 className="text-2xl font-bold">League settings</h1>
            </div>
            {canEdit ? (
                <form onSubmit={submit} className="space-y-6" noValidate>
                    {save.error && <ErrorMessage error={save.error} />}
                    {save.isSuccess && !hasChanges && (
                        <p role="status" className="text-sm text-muted-foreground">
                            Settings saved.
                        </p>
                    )}
                    <LeagueSettingsFields
                        key={revision}
                        settings={settings}
                        onChange={setDraft}
                        minimumTeams={league.teams.length}
                        onValidityChange={setStatsAreValid}
                    />
                    <div className="flex gap-2">
                        <Button
                            type="submit"
                            disabled={!hasChanges || !statsAreValid || save.isPending}
                        >
                            {save.isPending ? 'Saving…' : 'Save'}
                        </Button>
                        {hasChanges && (
                            <Button type="button" variant="outline" onClick={reset}>
                                Discard changes
                            </Button>
                        )}
                    </div>
                </form>
            ) : (
                <>
                    <Alert role="status">
                        <AlertTitle>
                            {league.status === 'setup'
                                ? 'Only the commissioner can change settings.'
                                : 'Settings locked when the draft started.'}
                        </AlertTitle>
                    </Alert>
                    <LeagueSettingsSummary settings={league.settings} />
                </>
            )}
        </section>
    )
}
