import { CenteredPage } from '@/components/CenteredPage'

export function LoadingScreen({ label = 'Loading…' }: { label?: string }) {
    return (
        <CenteredPage>
            <p role="status" className="text-center text-muted-foreground">
                {label}
            </p>
        </CenteredPage>
    )
}
