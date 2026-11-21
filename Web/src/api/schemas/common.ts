import { z } from '../zod'

/**
 * A UUID from the server. Swift sends uppercase strings; treat them as opaque
 * IDs and never change their case (docs/Web_Client_Plan.md §1.2).
 */
export const Id = z.string()
export type Id = z.infer<typeof Id>

/** Swift's `Date`, sent as ISO 8601 text (`2026-03-17T18:00:00Z`). */
export const IsoDate = z.iso.datetime().transform((value) => new Date(value))
