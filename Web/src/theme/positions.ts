import type { Position } from '@/api/schemas/draft'

/**
 * Badge colors, the same in both themes. Mirrors the iOS `Position.badgeColor`:
 * G is the PG orange and F the SF maroon. Dark mode keeps the light orange,
 * which reads better with white text (4.6:1).
 */
export const positionColors: Record<Position, string> = {
    PG: 'bg-[#c2531a] text-white',
    G: 'bg-[#c2531a] text-white',
    SG: 'bg-[#f2a900] text-black',
    SF: 'bg-[#861f41] text-white dark:bg-[#a0294f]',
    F: 'bg-[#861f41] text-white dark:bg-[#a0294f]',
    PF: 'bg-[#2e6b3a] text-white',
    C: 'bg-[#1f3a68] text-white dark:bg-[#2f5597]',
}
