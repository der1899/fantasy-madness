# Seed Multiplier Analysis

> November 2026. Run against FantasyCore's `MockTournament` and `SimulatedLeague`.
> Led to changes in `RULES.md` §5.2 (formula), §5.3 (projections), and §9 (First Four default).

## Question

Do low seeds dominate only the draft and the first weekend, or the whole
tournament? Low seeds are eliminated early, so their players have to be replaced,
which should lower their draft value.

## Method

- **Per-player value:** 200 mock tournaments (seeds 1–200). For every player,
  total fantasy points over the whole tournament, averaged by team seed. Default
  stat values.
- **Where champions' points come from:** 30 ten-team CPU leagues (seeds 1–30).
  The champion's starter points, split by player seed and by round.
- **Draft behavior:** the first-round picks from the same 30 leagues (300 picks).

## Formulas compared

| | Old formula | New formula (adopted) |
| --- | --- | --- |
| Multiplier | seed × setting | 1 + (seed − 1) × setting |
| 16 seed vs 1 seed, any setting | always 16× | 16× at 1, 8.5× at 0.5, 4.75× at 0.25 |
| Setting 1 | 16 seed ×16, 1 seed ×1 | same |

**Key finding about the old formula:** the setting scales every player by the same
amount, so it never changes who is worth more. Lowering the default from 1 to
0.25 shrank every score but left the CPU draft order exactly the same.

## Results: average whole-tournament points per player (default 0.25)

| Seed | Games played | Old: First Four + R64 points | Old: whole tournament | New: whole tournament |
| --- | --- | --- | --- | --- |
| 1 | 4.00 | 3.8 | 15.3 | 61.1 |
| 2 | 3.61 | 7.6 | 27.3 | 68.4 |
| 3 | 3.21 | 11.5 | 36.7 | 73.5 |
| 4 | 2.81 | 15.3 | 43.0 | 75.3 |
| 5 | 2.39 | 19.0 | 45.4 | 72.6 |
| 6 | 2.20 | 23.0 | 50.5 | 75.8 |
| 7 | 1.92 | 26.5 | 51.0 | 72.9 |
| 8 | 1.73 | 30.3 | 52.3 | 71.9 |
| 9 | 1.50 | 34.3 | 51.5 | 68.6 |
| 10 | 1.37 | 38.3 | 52.4 | 68.1 |
| 11 | 1.52 | 55.6 | 63.5 | 80.8 |
| 12 | 1.23 | 45.5 | 56.2 | 70.3 |
| 13 | 1.10 | 49.4 | 54.6 | 67.2 |
| 14 | 1.07 | 53.2 | 56.6 | 68.8 |
| 15 | 1.03 | 57.3 | 59.3 | 71.2 |
| 16 | 1.36 | 81.1 | 82.6 | 98.1 |

- **Old formula:** elimination narrows the gap (a 15 seed leads a 1 seed about 15×
  after the first weekend, about 4× by the end), but low seeds still win overall.
- **New formula:** every seed lands at 61–81 points over the tournament. Low seeds
  score big immediately; high seeds score less per game but keep playing. Picking
  teams that go deep is a real strategy.
- **First Four bonus (both formulas):** 11 and 16 seeds score more because their
  play-in teams get an extra game. When First Four scoring is on, those players
  are worth more.

## Results: champions and the CPU draft

Three stages: the old formula, the new formula with per-game projections, and
the new formula with survival-aware projections (adopted; RULES.md §5.3).

| | Old formula | New formula, per-game projections | New formula, survival-aware projections |
| --- | --- | --- | --- |
| Champions' points from 1–4 seeds | 6% | 16% | 18% |
| … from 5–8 seeds | 13% | 12% | 16% |
| … from 9–12 seeds | 20% | 20% | 24% |
| … from 13–16 seeds | 61% | 52% | 43% |
| Champions' points from First Four + R64 | 60% | 54% | 51% |
| CPU first-round picks that were 13–16 seeds | ~all | 298 of 300 | 262 of 300 |

**Per-game projections misled the CPU.** Per game, a 16 seed is still worth
4.75× a 1 seed at the default, even though over a tournament every seed is worth
about the same. Every CPU team drafted low seeds, so champions were the CPU teams
whose low seeds got lucky. Projections now multiply by expected games left
(RULES.md §5.3).

## Follow-up: the First Four effect

Even with survival-aware projections, 262 of 300 CPU first-round picks were
13–16 seeds. Splitting by First Four:

| First Four scoring | First-round picks from First Four teams | 1–4 seeds | 5–8 | 9–12 | 13–16 |
| --- | --- | --- | --- | --- | --- |
| On | 298 of 300 | 0 | 2 | 36 | 262 |
| Off | 0 of 300 | 82 | 142 | 22 | 54 |

Value per point of season average (multiplier × expected games, default 0.25):

| Seed | 1 | 4 | 8 | 12 | 15 | 16 | First Four 16 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Value | 3.99 | 4.89 | 4.65 | 4.47 | 4.69 | 4.87 | ~7.2 |

With survival-aware projections, every seed is worth about the same (4.0–4.9),
and with First Four scoring off, the draft spreads across all seeds. With it on,
a First Four 16 seed gets an extra game at the highest multiplier, which makes
First Four players the clear top targets.

**Decision:** First Four scoring now defaults to **off** (RULES.md §9).
Commissioners can still turn it on, knowing First Four players become the top
targets.

## Summary of decisions

1. Seed multiplier formula: 1 + (seed − 1) × setting, default 0.25 (RULES.md §5.2).
2. Draft rankings, auto-picks, and CPU claims use projected **tournament** points:
   per-game projection × expected games left (RULES.md §5.3).
3. First Four scoring defaults to off (RULES.md §9).

With all three, CPU first-round picks in 30 ten-team leagues were 82 from 1–4
seeds, 142 from 5–8, 22 from 9–12, and 54 from 13–16.

## Caveats

- **Player quality doesn't depend on seed in the mock.** Real 1-seed players have
  better season averages, which would shift value toward high seeds under either
  formula.
- **Upset rates are approximate.** The mock uses a logistic win chance from a
  hidden team strength (a 1 seed beats a 16 seed about 95% of the time). Real
  rates differ by matchup.
- **CPU strategy is uniform.** Every CPU team drafts the same way, so league
  results can't show which strategy wins, only how the CPU's strategy plays out.
- **The survival odds come from the mock.** `SeedSurvival` was measured from
  1,000 mock tournaments, so CPU projections match the mock by construction.
  Real NCAA rates will differ.

## Reproducing

The numbers came from a throwaway Swift Testing test in
`Packages/FantasyCore/Tests` that:

1. Played `MockTournament(seed:)` to completion for seeds 1–200 and summed
   `settings.points(for:seed:)` over every `PlayerGameStats`, grouped by the
   player's team seed.
2. Ran `SimulatedLeague.run(teamCount: 10, settings: .defaults(teamCount: 10), seed:)`
   for seeds 1–30 and totaled the champion's starter snapshots by seed and round,
   plus the seeds of the first 10 draft picks. The First Four follow-up repeated
   this with `countsFirstFour` on and off.
3. The `SeedSurvival` table: games per round by seed over `MockTournament` seeds
   1–1000, divided by 4 bracket spots per seed per tournament.

Results are deterministic: the same seeds give the same numbers, as long as
`MockTournament` and the CPU rules are unchanged.
