
# Follow-ups from per-round scoring and per-player locking

1. When is a player locked? If a player's game has started or finished this round, can they still be dropped, benched, or picked up by another team? Without a lock, one player's game could count for two teams. For example, a player scores Thursday, gets dropped, and another team picks them up before Friday's games.
• Default: a player is locked to their roster spot (starter or bench) from tip-off until the round ends. Nobody can add, drop, or move them during that time.

ANSWER: Default is correct.

2. When do waiver claims run? Some gaps between rounds are short. The Round of 64 ends late Friday and the Round of 32 starts Saturday around noon.
• Default:
   • Claims can be submitted at any time.
   • The batch runs when lineups reopen: either when the round's last game ends, or at midnight if the delay setting is on.
   • After the batch runs, any player still unowned is first-come-first-served until their next game tips off.

ANSWER: Default is correct.

3. What is the waiver order before any scores exist? It also needs a rule for teams tied in the standings.
• Default: reverse draft order for the first waiver run. After that, ties in the standings are broken by reverse draft order.

ANSWER: Default is correct.

4. If First Four scoring is off, can the draft start later?
• Default: the draft must finish before the first game that counts. With First Four scoring off, the draft can run until the Round of 64 tips off. Players on First Four losing teams are removed from the draft pool.

ANSWER: Default is correct.


Small rule details

5. Do bench points for the tiebreaker get the seed multiplier?
• Default: yes. They're scored exactly like starter points, but tracked separately.

ANSWER: Default is correct. 

6. How does the 6-player cap for leagues over 16 teams work?
• Is 6 the maximum, so the commissioner can pick fewer? Or is it fixed?
• What's the lineup? Default: 5 starters and 1 bench player, same positions as before.

ANSWER: 6 is the maximum but commissioner can set it to fewer. Default is 5 starters with same positions as before and 1 bench player.

7. Roster flexibility.
• Default:
   • Teams can leave roster spots empty.
   • Any position can sit on the bench.
   • With strict positions, a player listed only as "G" can play PG or SG, and an "F" can play SF or PF.

ANSWER: Default is correct.

8. How do CPU teams and auto-picks rank players?
• Default: by regular-season average fantasy points × seed × the multiplier setting.
• This means the data source has to provide season averages, not just tournament box scores.

ANSWER: Default is correct. The season averages should also be displayed to user's during the draft and dictate the draft rankings.

9. Limits on the seed multiplier setting.
• Default: 0 to 2, in steps of 0.25.

ANSWER: Default is correct

10. Corrections to stats after a game. Data providers sometimes revise box scores.
• Default: scores update with each correction until the round ends, then they're final.

ANSWER: Because this is not weekly head to head but rather tournament long total scoring leagues, score revisions/updates can happen at any point before the tournament is over.

11. A stalled draft with no timer. If someone is absent, the draft can't move.
• Default: the commissioner can force an auto-pick for the team that's up.

ANSWER: Default is correct.

After you answer these, I'll rewrite RULES.md once into clean sections with all the decisions, then move to the architecture. Any future scoring code will check against that file, so it needs to be clean.

Your note about one developer testing with CPU teams and a simulated tournament matters a lot for the design. It points toward a server that can replay a fake tournament on a sped-up clock. That's one of the first things I'll suggest when we get to the architecture.









---

Questions that change the design

1. What does the "1x" seed multiplier setting mean? Your example (a 16 seed scoring 10 points earns 160) means the final score is fantasy points × seed × setting. Is the setting adjustable, for example 0.5x so a 16 seed counts ×8? Or is it really just on/off?
• Default: final points = raw points × (seed × setting). Setting 0 means no seed bonus.

ANSWER: the default you described is correct, as is your 0.5x so a 16seed counts as x8 description. It is not just an on/off. 

2. Does the seed multiplier also apply to negative stats? With a 1x setting, a turnover by a 16 seed would cost -16.
• Default: yes. The multiplier applies to the player's total for the scoring period.

ANSWER: Yes the multiplier applies to negatives as well. Optional future implementation - add this as a checkbox on/off setting for the person setting up the league scoring.

3. What counts as a "week"? The tournament doesn't run in clean weeks. Scoring periods also decide when lineups lock and when waivers run.
• Default: three periods.
   • Period 1: First Four through Round of 32.
   • Period 2: Sweet 16 and Elite 8.
   • Period 3: Final Four and Championship.
   • Waivers run, and lineups can change, only between periods.

ANSWER: Instead of a "week" it is based on each "round" of the tournament. A scoring period is just 1 round of the NCAA tournament. Players can be added/dropped/benched/put into starting lineup right up until their game for the current round. As soon as the current round's final game ends lineups open back up, with optional league setting to delay opening back up until midnight after that final game.

4. Do only starters score?
• Default: yes. Bench players score nothing, and lineups lock when a period's first game tips off.

ANSWER: Yes only starters score. See the answer to question 3 for when players lock.

5. What happens to players whose team is eliminated? Low seeds go out quickly, which matters a lot here because of the seed multiplier.
• Default: they score nothing from then on and can be dropped at the next waiver window. Players from eliminated teams can't be picked up.

ANSWER: Correct they score nothing from that point forward and can be dropped at any point. Also correct they cannot be picked up.

6. How do First Four teams work? The draft has to fit between Selection Sunday and the first Tuesday game.
• Default: First Four players are in the draft pool and their games count. They use the seed they were given (11 or 16). Players on the losing teams count as eliminated.

ANSWER: First Four teams players are in the draft pool and will use the seed they are given. Correct losing teams count as eliminated. Including the First Four games as part of overall league scoring is an optional league setting when creating the league.

7. How do waivers work?
• Default: a waiver order set in reverse of the current standings. Claims are processed in one batch between periods, then any player left over is first-come-first-served. No limit on adds and drops.

ANSWER: Your described Default is correct.

Questions with simpler defaults

8. Positions. College stats sources often list players only as G, F, or C, not PG, SG, SF, PF, C.
• Default: allow strict positions, but add a "G/G/F/F/C" option in case the data source can't support them.

ANSWER: Default is correct.

9. How does the draft run?
• Default: random snake order and a 60-second pick timer. If the timer runs out, the best available player at a needed position is auto-picked.

ANSWER: Default is correct, with the option to adjust the time per pick to 30s, 45s, 60s, 90s, 120s, or no timer when setting up the league.

10. How do CPU teams behave? Are they for testing only, or a real feature (for example, filling out a league)?
• Default: a real feature. They auto-draft, auto-set lineups, and drop eliminated players.

ANSWER: Default is correct.

11. Tiebreakers.
• Default: the team whose best single-period score is highest wins. If still tied, the team with more players left in the tournament wins.

ANSWER: Because there are no head to head matchups the only scenario of a tie breaker is at the end of the tournament where fantasy teams have the same total, and winner is then decided based on bench points throughout the tournament, and if that is equal as well then the league ends in a tie.

12. What isn't in scope?
• Default:
           • No trades.
     • One team per user per league, but a user can join several leagues.
     • The league creator is the commissioner, and settings are locked once the draft starts.

ANSWER: All of these defaults are correct.

13. Is 64 teams the right maximum? At 64 teams × 10 players, 640 of the roughly 900–1,000 tournament players are on rosters, so very few are left for waivers.
• Is that okay, or should the maximum be lower (say 16), or should the roster size shrink for big leagues?

ANSWER: No keep the maximum league size to 64 teams, but limit the roster size to 6 players for any league >16.

Once you answer, I'll clean up RULES.md􀰓. Section 4 got nested under League Setup, and section 3 is still titled "Regular season." Then we'll go through the architecture questions.

One early note on the architecture: login, a server, and websockets mean real online multiplayer. That's a much bigger project than a single-device app. Your answers on the draft timer (9) and live scoring (3) will decide whether you need websockets on day one, so I'll answer the architecture questions with those in mind.

ANSWER: Correct this is meant to be a real online multiplayer. Initial testing will be done by myself as a lone developer with CPU teams and simulating a mock season. Please keep this in mind while we design the system architecture.
