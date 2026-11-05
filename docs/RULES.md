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
- Timing: after Selection Sunday. The draft must finish before the first game
  that counts for scoring (the first First Four game, or the first Round of 64
  game if First Four scoring is off — see §9).
- Pick timer, set at setup: 30s, 45s, **60s (default)**, 90s, 120s, or no timer.
- When the timer runs out, the best available player at a needed position is
  auto-picked.
  - "Needed position" means an empty starter slot the player can fill. Auto-pick
    takes the highest-projected player who fills one; only if nobody does, it
    takes the highest-projected player for the bench.
  - Ties in projected points go to the player whose name sorts first.
  - If no available player fits the team's roster (very rare), that pick is skipped.
- With no timer, the commissioner can force an auto-pick for the team on the clock.
- Draft rankings and auto-picks use **projected points** (§5.3). Season averages
  are shown to users during the draft.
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
- Setting chosen at setup: 0.25 to 2 in steps of 0.25. Default 1.
- A player's points for a game = raw fantasy points × team seed × setting.
  - Setting 1: a 16 seed with 10 raw points earns 160; a 1 seed with 30 raw
    points earns 30.
  - Setting 0.5: a 16 seed's points are multiplied by 8.
- The multiplier applies to negative stats too (a 16-seed turnover at setting 1
  is -16).
- First Four teams use the seed they were given.

### 5.3 Projected points (draft rankings and CPU decisions)
- Projected points = regular-season average fantasy points per game × seed ×
  setting, using the league's stat values.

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
  - Optional league setting: keep them locked until midnight after the last game.
  - "Midnight" is midnight **Eastern time** for every league.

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
- After the batch runs, any unowned player is first-come-first-served until their
  next game tips off.
- No limit on adds and drops.

## 8. Eliminated players
- Players on eliminated teams score nothing from then on.
- They can be dropped at any time they aren't locked (§6).
- They can't be picked up.

## 9. First Four
- First Four players are always in the draft pool.
- Whether First Four games count for scoring is a league setting.
  - If off, the draft can run until the Round of 64 tips off, and players on
    First Four losing teams are removed from the pool.
- Players on First Four losing teams count as eliminated.

## 10. CPU teams
- CPU teams auto-draft, auto-set lineups, and drop eliminated players.
- They rank players by projected points (§5.3).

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
