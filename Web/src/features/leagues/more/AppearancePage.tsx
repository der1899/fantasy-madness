import { Link } from 'react-router'
import { PositionBadge } from '@/components/PositionBadge'
import { useCurrentLeague } from '@/features/leagues/leagueContext'
import { setTheme, themes, useTheme } from '@/theme/theme'

/**
 * More › Appearance: the theme, saved on this device. Mirrors the iOS
 * `AppearanceView`.
 */
export function AppearancePage() {
    const league = useCurrentLeague()
    const theme = useTheme()
    return (
        <section className="mx-auto max-w-2xl space-y-6">
            <title>{`Appearance · ${league.name}`}</title>
            <div className="space-y-1">
                <Link to=".." relative="path" className="text-sm">
                    More
                </Link>
                <h1 className="text-2xl font-bold">Appearance</h1>
            </div>
            <fieldset className="space-y-2">
                <legend className="text-lg font-semibold">Theme</legend>
                <div className="divide-y rounded-lg border bg-card">
                    {themes.map((option) => (
                        <label
                            key={option.value}
                            className="flex cursor-pointer items-center justify-between gap-3 px-3 py-3"
                        >
                            {option.label}
                            <input
                                type="radio"
                                name="theme"
                                value={option.value}
                                checked={theme === option.value}
                                onChange={() => setTheme(option.value)}
                                className="size-4 accent-primary"
                            />
                        </label>
                    ))}
                </div>
                <p className="text-sm text-muted-foreground">
                    Hardwood is the basketball court look. Classic is the plain look. Saved on this
                    device.
                </p>
            </fieldset>
            <div className="space-y-2">
                <h2 className="text-lg font-semibold">Position badges</h2>
                <div className="flex flex-wrap gap-2 rounded-lg border bg-card px-3 py-3">
                    {(['PG', 'SG', 'SF', 'PF', 'C'] as const).map((position) => (
                        <PositionBadge key={position} position={position} />
                    ))}
                </div>
            </div>
        </section>
    )
}
