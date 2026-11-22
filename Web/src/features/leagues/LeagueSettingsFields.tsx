import { useId, useState, type ReactNode } from 'react'
import type { LeagueSettings, StatValues } from '@/api/schemas/league'
import { Details } from '@/components/Details'
import { Stepper } from '@/components/Stepper'
import { Input } from '@/components/ui/input'
import { seedMultiplierLabel } from './labels'
import {
    benchSize,
    dropWaitLabels,
    lineupModeLabels,
    pickTimerLabel,
    pickTimerOptions,
    rosterMaximum,
    seedMultiplierExplanation,
    seedMultiplierValues,
    starterCount,
    teamCountRange,
    unlockDelayLabel,
    unlockDelayRange,
} from './settings'

const statNames: [keyof StatValues, string][] = [
    ['point', 'Point'],
    ['rebound', 'Rebound'],
    ['assist', 'Assist'],
    ['steal', 'Steal'],
    ['block', 'Block'],
    ['turnover', 'Turnover'],
]

interface FieldsProps {
    settings: LeagueSettings
    onChange: (settings: LeagueSettings) => void
    /** Teams already in the league; the team count can't go below this. */
    minimumTeams?: number
    /** Reports whether every stat value is a number, so the form can block saving. */
    onValidityChange?: (isValid: boolean) => void
}

/**
 * The league settings form (RULES.md §1, §2, §4–§7, §9), shared by Create
 * league and League settings. Mirrors the iOS `LeagueSettingsForm`. Controls
 * stay inside the allowed ranges; the server checks everything on save.
 */
export function LeagueSettingsFields({
    settings,
    onChange,
    minimumTeams = 1,
    onValidityChange,
}: FieldsProps) {
    const id = useId()
    const [invalidStats, setInvalidStats] = useState<Set<keyof StatValues>>(new Set())

    function update(changes: Partial<LeagueSettings>) {
        const next = { ...settings, ...changes }
        // RULES.md §2: big leagues have a smaller roster cap.
        next.rosterSize = Math.min(next.rosterSize, rosterMaximum(next.teamCount))
        next.rosterSize = Math.max(next.rosterSize, starterCount(next))
        onChange(next)
    }

    function updateStat(name: keyof StatValues, value: number | undefined) {
        const invalid = new Set(invalidStats)
        if (value === undefined) {
            invalid.add(name)
        } else {
            invalid.delete(name)
            update({ statValues: { ...settings.statValues, [name]: value } })
        }
        setInvalidStats(invalid)
        onValidityChange?.(invalid.size === 0)
    }

    return (
        <div className="space-y-6">
            <Section title="Teams and rosters">
                <Stepper
                    label="Teams"
                    value={settings.teamCount}
                    min={Math.max(teamCountRange.min, minimumTeams)}
                    max={teamCountRange.max}
                    onChange={(teamCount) => update({ teamCount })}
                />
                <Stepper
                    label="Roster size"
                    value={settings.rosterSize}
                    min={starterCount(settings)}
                    max={rosterMaximum(settings.teamCount)}
                    format={(size) => `${size}`}
                    onChange={(rosterSize) => update({ rosterSize })}
                />
                <p className="text-sm text-muted-foreground">
                    {starterCount(settings)} starters and {benchSize(settings)} on the bench.
                </p>
                <SelectRow
                    id={`${id}-lineup`}
                    label="Lineup"
                    value={settings.lineupMode}
                    options={Object.entries(lineupModeLabels)}
                    onChange={(lineupMode) =>
                        update({ lineupMode: lineupMode as LeagueSettings['lineupMode'] })
                    }
                />
            </Section>

            <Section
                title="Points per stat"
                footer="Negative values take points away, like the default −1 per turnover."
            >
                <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                    {statNames.map(([name, label]) => (
                        <StatField
                            key={name}
                            id={`${id}-stat-${name}`}
                            label={label}
                            value={settings.statValues[name]}
                            onChange={(value) => updateStat(name, value)}
                        />
                    ))}
                </div>
            </Section>

            <Section title="Scoring" footer={seedMultiplierExplanation(settings.seedMultiplier)}>
                <CheckboxRow
                    id={`${id}-seed`}
                    label="Seed multiplier"
                    checked={settings.seedMultiplier.isEnabled}
                    onChange={(isEnabled) =>
                        update({ seedMultiplier: { ...settings.seedMultiplier, isEnabled } })
                    }
                />
                {settings.seedMultiplier.isEnabled && (
                    <SelectRow
                        id={`${id}-seed-value`}
                        label="Per seed line"
                        value={String(settings.seedMultiplier.value)}
                        options={seedMultiplierValues.map((value) => [String(value), `×${value}`])}
                        onChange={(value) =>
                            update({
                                seedMultiplier: {
                                    ...settings.seedMultiplier,
                                    value: Number(value),
                                },
                            })
                        }
                    />
                )}
                <CheckboxRow
                    id={`${id}-first-four`}
                    label="First Four games count"
                    checked={settings.countsFirstFour}
                    onChange={(countsFirstFour) => update({ countsFirstFour })}
                />
            </Section>

            <Section title="Draft">
                <SelectRow
                    id={`${id}-timer`}
                    label="Pick timer"
                    value={String(settings.pickTimer)}
                    options={pickTimerOptions.map((timer) => [
                        String(timer),
                        pickTimerLabel(timer),
                    ])}
                    onChange={(timer) =>
                        update({ pickTimer: Number(timer) as LeagueSettings['pickTimer'] })
                    }
                />
            </Section>

            <Section
                title="Rounds and waivers"
                footer="Players unlock this long after a round’s last game ends. Dropped players can only be added by waiver claim until their wait is over."
            >
                <Stepper
                    label="Unlock delay"
                    value={settings.unlockDelayMinutes}
                    min={unlockDelayRange.min}
                    max={unlockDelayRange.max}
                    step={unlockDelayRange.step}
                    format={unlockDelayLabel}
                    onChange={(unlockDelayMinutes) => update({ unlockDelayMinutes })}
                />
                <SelectRow
                    id={`${id}-drop-wait`}
                    label="Dropped players wait"
                    value={settings.dropWaitPeriod}
                    options={Object.entries(dropWaitLabels)}
                    onChange={(period) =>
                        update({ dropWaitPeriod: period as LeagueSettings['dropWaitPeriod'] })
                    }
                />
            </Section>
        </div>
    )
}

/** League settings as read-only rows, like the iOS `LeagueSettingsSummary`. */
export function LeagueSettingsSummary({ settings }: { settings: LeagueSettings }) {
    const values = settings.statValues
    return (
        <div className="space-y-6">
            <Section title="Teams and rosters">
                <Details
                    rows={[
                        ['Teams', `${settings.teamCount}`],
                        [
                            'Roster size',
                            `${settings.rosterSize} (${starterCount(settings)} starters, ${benchSize(settings)} bench)`,
                        ],
                        ['Lineup', lineupModeLabels[settings.lineupMode]],
                    ]}
                />
            </Section>
            <Section title="Points per stat">
                <Details rows={statNames.map(([name, label]) => [label, `${values[name]}`])} />
            </Section>
            <Section title="Scoring">
                <Details
                    rows={[
                        ['Seed multiplier', seedMultiplierLabel(settings.seedMultiplier)],
                        ['First Four games count', settings.countsFirstFour ? 'Yes' : 'No'],
                    ]}
                />
            </Section>
            <Section title="Draft">
                <Details rows={[['Pick timer', pickTimerLabel(settings.pickTimer)]]} />
            </Section>
            <Section title="Rounds and waivers">
                <Details
                    rows={[
                        ['Unlock delay', unlockDelayLabel(settings.unlockDelayMinutes)],
                        ['Dropped players wait', dropWaitLabels[settings.dropWaitPeriod]],
                    ]}
                />
            </Section>
        </div>
    )
}

function Section({
    title,
    footer,
    children,
}: {
    title: string
    footer?: string
    children: ReactNode
}) {
    return (
        <section className="space-y-3">
            <h2 className="text-lg font-semibold">{title}</h2>
            {children}
            {footer && <p className="text-sm text-muted-foreground">{footer}</p>}
        </section>
    )
}

function SelectRow(props: {
    id: string
    label: string
    value: string
    options: [value: string, label: string][]
    onChange: (value: string) => void
}) {
    return (
        <div className="flex items-center justify-between gap-4">
            <label htmlFor={props.id}>{props.label}</label>
            <select
                id={props.id}
                value={props.value}
                onChange={(event) => props.onChange(event.target.value)}
                className="h-9 rounded-md border bg-background px-2"
            >
                {props.options.map(([value, label]) => (
                    <option key={value} value={value}>
                        {label}
                    </option>
                ))}
            </select>
        </div>
    )
}

function CheckboxRow(props: {
    id: string
    label: string
    checked: boolean
    onChange: (checked: boolean) => void
}) {
    return (
        <div className="flex items-center justify-between gap-4">
            <label htmlFor={props.id}>{props.label}</label>
            <input
                id={props.id}
                type="checkbox"
                checked={props.checked}
                onChange={(event) => props.onChange(event.target.checked)}
                className="size-5 accent-primary"
            />
        </div>
    )
}

/** A number field that keeps what's typed (like "-" or "1.") until it's a number. */
function StatField(props: {
    id: string
    label: string
    value: number
    onChange: (value: number | undefined) => void
}) {
    const [text, setText] = useState(String(props.value))
    const value = text.trim() === '' ? NaN : Number(text)
    const isValid = Number.isFinite(value)

    return (
        <div className="space-y-1">
            <label htmlFor={props.id} className="text-sm">
                {props.label}
            </label>
            <Input
                id={props.id}
                inputMode="decimal"
                value={text}
                aria-invalid={!isValid}
                aria-describedby={isValid ? undefined : `${props.id}-error`}
                onChange={(event) => {
                    setText(event.target.value)
                    const next = event.target.value.trim() === '' ? NaN : Number(event.target.value)
                    props.onChange(Number.isFinite(next) ? next : undefined)
                }}
            />
            {!isValid && (
                <p id={`${props.id}-error`} className="text-sm text-destructive">
                    Enter a number, like 1 or -0.5.
                </p>
            )}
        </div>
    )
}
