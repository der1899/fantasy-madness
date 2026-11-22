import { ChevronDown } from 'lucide-react'
import { useNavigate } from 'react-router'
import type { LeagueResponse } from '@/api/schemas/league'
import { Button } from '@/components/ui/button'
import {
    DropdownMenu,
    DropdownMenuContent,
    DropdownMenuItem,
    DropdownMenuRadioGroup,
    DropdownMenuRadioItem,
    DropdownMenuSeparator,
    DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { useLeagues } from './queries'

/** The header menu every league tab shares: switch leagues, or create or join another. */
export function LeagueSwitcher({ current }: { current: LeagueResponse }) {
    const navigate = useNavigate()
    const leagues = useLeagues()
    const list = leagues.data ?? [current]

    return (
        <DropdownMenu>
            <DropdownMenuTrigger asChild>
                <Button
                    variant="ghost"
                    className="min-w-0 gap-1 px-2 text-base font-semibold"
                    aria-label={`League: ${current.name}. Switch league`}
                >
                    <span className="truncate">{current.name}</span>
                    <ChevronDown aria-hidden="true" />
                </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start" className="min-w-56">
                <DropdownMenuRadioGroup
                    value={current.id}
                    // Each league opens on its own My Team tab, as on iOS.
                    onValueChange={(id) => void navigate(`/leagues/${id}`)}
                >
                    {list.map((league) => (
                        <DropdownMenuRadioItem key={league.id} value={league.id}>
                            {league.name}
                        </DropdownMenuRadioItem>
                    ))}
                </DropdownMenuRadioGroup>
                <DropdownMenuSeparator />
                <DropdownMenuItem onSelect={() => void navigate('/leagues/new')}>
                    Create league
                </DropdownMenuItem>
                <DropdownMenuItem onSelect={() => void navigate('/join')}>
                    Join with code
                </DropdownMenuItem>
            </DropdownMenuContent>
        </DropdownMenu>
    )
}
