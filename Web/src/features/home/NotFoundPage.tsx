import { Link } from 'react-router'
import { CenteredPage } from '@/components/CenteredPage'

export function NotFoundPage() {
    return (
        <CenteredPage>
            <title>Page not found · Fantasy Madness</title>
            <div className="space-y-2 text-center">
                <h1 className="text-xl font-semibold">Page not found</h1>
                <p className="text-muted-foreground">
                    There’s nothing here. <Link to="/">Go to the home page</Link>
                </p>
            </div>
        </CenteredPage>
    )
}
