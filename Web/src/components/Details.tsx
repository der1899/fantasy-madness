/** Label and value pairs, like iOS `LabeledContent` rows. */
export function Details({ rows }: { rows: [label: string, value: string][] }) {
    return (
        <dl className="divide-y rounded-lg border">
            {rows.map(([label, value]) => (
                <div key={label} className="flex justify-between gap-4 px-3 py-2">
                    <dt className="text-muted-foreground">{label}</dt>
                    <dd className="text-right">{value}</dd>
                </div>
            ))}
        </dl>
    )
}
