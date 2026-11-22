import { Minus, Plus } from 'lucide-react'
import { Button } from '@/components/ui/button'

interface StepperProps {
    label: string
    value: number
    min: number
    max: number
    step?: number
    /** What to show for the value, such as "1 hr 30 min". */
    format?: (value: number) => string
    onChange: (value: number) => void
}

/** A value with − and + buttons, like an iOS stepper; it can't leave its range. */
export function Stepper({
    label,
    value,
    min,
    max,
    step = 1,
    format = String,
    onChange,
}: StepperProps) {
    return (
        <div className="flex items-center justify-between gap-4" role="group" aria-label={label}>
            <span>{label}</span>
            <div className="flex items-center gap-2">
                <Button
                    type="button"
                    variant="outline"
                    size="icon"
                    aria-label={`Decrease ${label.toLowerCase()}`}
                    disabled={value - step < min}
                    onClick={() => onChange(Math.max(min, value - step))}
                >
                    <Minus aria-hidden="true" />
                </Button>
                <output aria-live="polite" className="min-w-20 text-center tabular-nums">
                    {format(value)}
                </output>
                <Button
                    type="button"
                    variant="outline"
                    size="icon"
                    aria-label={`Increase ${label.toLowerCase()}`}
                    disabled={value + step > max}
                    onClick={() => onChange(Math.min(max, value + step))}
                >
                    <Plus aria-hidden="true" />
                </Button>
            </div>
        </div>
    )
}
