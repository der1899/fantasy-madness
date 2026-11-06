# Fantasy Madness — League Rules

> Single source of truth for game rules. Scoring/rules code must match this file.
> If something is ambiguous or missing, ask — do not invent rules.
> Decisions were worked out in `docs/QandA.md`.

Leagues cover the NCAA March Madness tournament only. Regular-season leagues
are a possible future addition.

## 1. League setup
- League size: 2–64 fantasy teams, chosen at setup.
- Any team can be a CPU-managed team (see §10).
- The league creator is the **commissioner**.
- All league settings lock once the draft starts.
- A user can join many leagues, but has only one team per league.

## 2. Rosters and positions
- Roster size and lineup are set at setup.
  - Default: 10 players — 5 starters, 5 bench.
  - Leagues with **more than 16 teams**: maximum roster size is 6. The commissioner
    may choose fewer. Default for these leagues: 5 starters, 1 bench.
  - Minimum roster size: the number of starters (5).
  - Leagues with 16 or fewer teams have no maximum roster size.
  - Bench size = roster size − starters. A team can't put more players on the
    bench than that (e.g., a 10-player roster can't have 3 starters and 7 bench).
- Starting lineup position modes:
  - **Strict** (default): PG, SG, SF, PF, C.
  - **Simple**: G, G, F, F, C (for when the data source only provides G/F/C).
  - In strict mode, a player listed only as G can fill PG or SG; a player listed
    only as F can fill SF or PF.
  - In simple mode, a player listed as PG or SG can fill a G slot; a player listed
    as SF or PF can fill an F slot.
  - A PG can't fill an SG slot (or vice versa), and an SF can't fill a PF slot
    (or vice versa).
- Each player has one listed position (no combo positions like G-F for now).
- Any position can sit on the bench.
- Teams may leave roster spots empty.
- A player can be on only one fantasy team per league.

## 3. Player pool
- All players on teams in the NCAA tournament field, including First Four teams.
- Players on eliminated teams can't be drafted or picked up (see §8).

## 4. Draft
- Format: snake draft. Draft order is random.
- Timing: after Selection Sunday. The draft must **start** before the first game
  that counts for scoring (the first First Four game, or the first Round of 64
  game if First Four scoring is off — see §9).
  - A draft that has already started finishes as normal, even after games tip off.
  - Players can be drafted even if their game has started (an exception to the
    §6 lock rule). A game that tipped off before the pick doesn't count for the
    drafting team; later games do.
- The league must be full to start the draft. The commissioner can fill open
  spots with CPU teams.
- Each pick's timer starts when the previous pick is made. CPU teams pick
  immediately.
- Only a team's owner picks for that team. The commissioner can force an
  auto-pick for the team on the clock, but can't choose the player.
- When the last pick is made, rosters are final and the league is active.
- Pick timer, set at setup: 30s, 45s, **60s (default)**, 90s, 120s, or no timer.
- When the timer runs out, the best available player at a needed position is
  auto-picked.
  - "Needed position" means an empty starter slot the player can fill. Auto-pick
    takes the highest-projected player who fills one; only if nobody does, it
    takes the highest-projected player for the bench.
  - Ties in projected points go to the player whose name sorts first.
  - If no available player fits the team's roster (very rare), that pick is skipped.
- With no timer, the commissioner can force an auto-pick for the team on the clock.
- Draft rankings and auto-picks use **projected tournament points** (§5.3).
  Season averages are shown to users during the draft.
- A drafted player goes into the first empty starter slot they can fill, otherwise
  the bench. Users can rearrange their lineup afterward.

## 5. Scoring

### 5.1 Stat values
Set at setup. Defaults:

| Stat | Points |
| --- | --- |
| Point | 1 |
| Rebound | 1 |
| Assist | 1 |
| Steal | 1 |
| Block | 1 |
| Turnover | -1 |

### 5.2 Seed multiplier
- Checkbox at setup to enable or disable the seed multiplier. Default: enabled.
  - Disabled: a player's points = raw fantasy points (no seed effect).
- Setting chosen at setup: 0.25 to 2 in steps of 0.25. Default 0.25.
- A player's points for a game = raw fantasy points × multiplier, where
  **multiplier = 1 + (team seed − 1) × setting**.
  - A 1 seed is always ×1. Each seed line below that adds the setting.
  - Setting 1: a 16 seed with 10 raw points earns 160; a 1 seed with 30 raw
    points earns 30.
  - Setting 0.5: a 16 seed is ×8.5, an 8 seed ×4.5.
  - Setting 0.25 (default): a 16 seed is ×4.75, an 8 seed ×2.75.
  - Why this formula: a plain seed × setting scales every player equally, so the
    setting would never change who's worth more. See
    `docs/analysis/seed-multiplier.md`.
- The multiplier applies to negative stats too (a 16-seed turnover at setting 1
  is -16).
- First Four teams use the seed they were given.

### 5.3 Projected points (draft rankings and CPU decisions)
- **Projected points per game** = regular-season average fantasy points per game ×
  the seed multiplier (§5.2), using the league's stat values.
- **Projected tournament points** = projected points per game × the games the
  player's team is expected to play from now on.
  - Expected games come from each seed's chance of reaching each round, counting
    only from the round the team plays next. A team that's still alive always
    counts at least its next game.
  - A team waiting on its First Four game: that game counts only if First Four
    scoring is on (§9), plus a 50% chance of reaching the Round of 64.
  - Eliminated players and the champion (after the title game) project to 0.
  - The current odds are estimates from 1,000 mock tournaments. Replace them with
    historical NCAA rates once the live data source is chosen.
- Draft rankings, auto-picks, and CPU waiver claims use projected **tournament**
  points. CPU lineups use projected points **per game**, since a lineup only
  matters for the current round.
- Why: per-game projections ignore elimination, so they overrate low seeds. See
  `docs/analysis/seed-multiplier.md`.

### 5.4 What counts
- Only **starters** add to a team's score.
- **Bench points** are calculated the same way (with the seed multiplier) and
  tracked separately, only for the tiebreaker (§11).
- A player counts as a starter or bench player based on where they sat when
  their game started (§6).
- Stat corrections from the data provider update scores at any time until the
  tournament is over.

## 6. Scoring periods and lineup locks
- Each **round** of the tournament is one scoring period.
- During a round, each player locks at the tip-off of their own game. From then
  until the round ends, nobody can add, drop, bench, or start them.
  - This includes eliminated players, so a locked player can't be dropped to open
    a roster spot mid-round.
- Players whose game hasn't started can still be moved, added, or dropped.
- When the round's last game ends, all players unlock.
  - League setting: an **unlock delay**, the minutes to wait after the round's
    last game ends before players unlock. 0 to 360 minutes (6 hours); default 0.
  - The cap keeps the delay shorter than the shortest gap between rounds (about
    12 hours, late Friday to Saturday noon), so lineups always reopen.

## 7. Waivers and free agents
- Claims can be submitted at any time.
- The claims batch runs when lineups unlock (§6).
- Waiver order: reverse of current standings.
  - First waiver run: reverse draft order.
  - Ties in the standings: broken by reverse draft order.
- How the batch runs:
  - Teams take turns in waiver order. Each turn, a team gets **at most one**
    player, then the next team goes. Turns repeat until every claim has been tried.
  - On its turn, a team gets its first claim that can still succeed. Claims that
    fail (player taken, roster full, drop player gone) are skipped.
  - A team's own claims are tried in the order the team ranked them. Unranked
    claims go after ranked ones, oldest first.
- An added player goes into the first empty starter slot they can fill, otherwise
  the bench.
  - If the bench is full but a starting spot is open that the new player can't
    play, a bench player who can play it moves up (the first one listed), and the
    new player takes his bench spot. If no bench player can, the add fails.
- Instant (first-come-first-served) pickups: any unowned player who isn't locked
  (§6), eliminated (§8), or in a drop wait (below) can be added right away.
  - This includes the window between the draft and the first claims batch.
- **Drop wait period** (league setting): how long a dropped player is claim-only
  before anyone can add him instantly. Options: instant, 1, 2, 6, 12, or 24
  hours, or until the next batch. **Default: until the next batch.**
  - A claims batch that runs during the wait ends it: claims on the player are
    processed, and afterward he can be added instantly.
- Claims can target any unowned player, including ones available instantly.
- A team can have at most **25 pending claims**.
- A team's pending claims are visible only to its owner. Results are visible to
  the whole league after the batch runs.
- Lineup changes are allowed before the tournament, until each player's first
  game tips off (§6).
- No limit on adds and drops.

## 8. Eliminated players
- Players on eliminated teams score nothing from then on.
- They can be dropped at any time they aren't locked (§6).
- They can't be picked up.

## 9. First Four
- First Four players are always in the draft pool.
- Whether First Four games count for scoring is a league setting. **Default: off.**
  - If off, the draft can run until the Round of 64 tips off, and players on
    First Four losing teams are removed from the pool.
  - Why off: with it on, First Four players get an extra game, and a First Four
    16 seed gets it at the highest multiplier. That makes First Four players the
    clear top draft targets (298 of 300 CPU first-round picks in testing). See
    `docs/analysis/seed-multiplier.md`.
- Players on First Four losing teams count as eliminated.

## 10. CPU teams
- CPU teams auto-draft, auto-set lineups, and drop eliminated players.
- They draft and claim by projected tournament points, and set lineups by
  projected points per game (§5.3).
- They follow the same lock rules as everyone else, and only make moves when a
  round unlocks (§6), in this order:
  1. Drop eliminated players.
  2. Submit waiver claims: 3 per open roster spot, for the available players
     who fit the roster with the most projected tournament points, ranked best
     first. The extras are
     backups in case other teams take the same players; claims past a full
     roster simply fail.
  3. Set the lineup: fill every open starter slot first, then choose the lineup
     with the most projected points. Eliminated players count as 0.
- CPU teams don't make first-come-first-served pickups.

## 11. Winning and tiebreakers
- Champion: the team with the most total points at the end of the tournament.
- Tiebreaker: most total bench points during the tournament.
- If still tied, the league ends in a tie.

## 12. Not in scope
- Trades.
- Head-to-head matchups.
- Regular-season scoring (possible future addition).

## 13. Possible future settings
- A checkbox to turn off the seed multiplier for negative stats.

## Open questions
- None.
