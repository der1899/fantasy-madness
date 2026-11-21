import { z } from 'zod'

// Zod normally probes for `eval` (when a schema is created) to compile faster
// parsers. The app's Content Security Policy forbids `eval`, and browsers
// report the probe as a violation even though Zod catches it, so turn it off.
// Import `z` from this file, never from 'zod' directly (ESLint enforces it),
// so the setting always runs before any schema is created.
z.config({ jitless: true })

export { z }
