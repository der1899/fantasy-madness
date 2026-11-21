import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert'

/**
 * Shows an error from the server: the reason, then one line per detail
 * (`APIClientError.message` joins them with line breaks).
 */
export function ErrorMessage({ error }: { error: Error }) {
    const [reason, ...details] = error.message.split('\n')
    return (
        <Alert variant="destructive" role="alert">
            <AlertTitle>{reason}</AlertTitle>
            {details.length > 0 && (
                <AlertDescription>
                    <ul className="list-disc pl-4">
                        {details.map((detail) => (
                            <li key={detail}>{detail}</li>
                        ))}
                    </ul>
                </AlertDescription>
            )}
        </Alert>
    )
}
