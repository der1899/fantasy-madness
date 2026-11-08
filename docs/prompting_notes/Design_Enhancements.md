# Design Enhancements

## Plan

Agreed 2026-11-08. Built in phases, each reviewed before the next starts.

### Decisions
- Position colors: PG orange, SG amber, SF maroon, PF forest green, C navy.
  Simple mode reuses the families: G orange, F maroon, C navy.
- Bracket bold rule: for games that have started, bold players who were on my
  team at tip-off; for games not yet played, bold players on my roster now.
- "Points by Player" moves to the player detail screen as the player's total
  points for my team.
- Lineup moves save on each tap, with no confirm step.

### Phase 1: Theme and position badges (app only)
1. `Theme/` folder with two themes: **Classic** (today's look, kept as is) and
   **Hardwood** (maple backgrounds, black and white text, basketball orange
   accent, Virginia Tech maroon as an occasional second accent). Picked in a
   new More › Appearance screen.
2. One shared `PositionBadge` view, colored by position, used everywhere a
   position appears.

### Phase 2: Quick layout changes (app only)
3. Players tab: position filter moves from the toolbar menu to a row under
   Free Agents | All | On Rosters.
4. Draft › Players: same filter row under Players | Board | My Picks.
5. Draft › My Picks becomes **By Team**, with a team menu defaulting to My Team.
6. My Team header: title reads "TeamName – ####.# Points".
7. (From Future_Ideas) Clearer seed multiplier wording in League Setup, with a
   worked example.

### Phase 3: Hide players you can't draft (FantasyCore, server, app)
8. Tested FantasyCore helper built on `LeagueSettings.placement(for:in:)`.
9. Players route option to return only players that fit a team's roster
   (filtered on the server because the list is paged). The position filter
   shrinks to positions the team can still fill.

### Phase 4: Lineup changes without Edit mode (app only)
10. Tap a player's position badge for a menu: starters get "Move to Bench" and
    "Swap with X"; bench players get "Start at POS (replacing Y)". Each choice
    saves right away and rolls back if the server rejects it. Locked players'
    badges are disabled.
11. Remove the Edit Lineup / Cancel / Save buttons.

### Phase 5: Points by Round with lineups (FantasyCore, server, app)
12. New route `GET leagues/:id/teams/:teamID/rounds`: each round's starters and
    bench (from tip-off lineup snapshots) with each player's points.
13. "Points by Player" becomes **Points by Round** on My Team and Standings ›
    Team: tap a round to see its lineup. Player totals move to player detail.

### Phase 6: Bracket (FantasyCore, server, app)
14. Keep today's list as a "Classic" bracket layout, switchable in
    More › Appearance.
15. New default: swipe sideways between rounds.
16. Tap a game for a matchup screen with both schools' box scores and fantasy
    points under the league's scoring, with my players in bold (tagged Starter
    or Bench). New route `GET leagues/:id/games/:gameID`.

Each phase: update `docs/System_Architecture.md` for new routes, publish live
events where needed, add previews, and update affected UI tests.

## Requests

## Design Improvements and Changes:

- Overall Theme
  - Save the current theme off as an option, I do not hate it and may want to come back to it
  - I would like to see if we can modify the color scheme to fit a basketball hardwood court vibe
    - White and Black are also good colors to mix in particularly for text
    - Orange similar to a basketball is a good accent color to incorporate
    - Virginia Tech Maroon also would be a good accent to mix in on occasion
  - All players position's have a bubble/badge (which I really like), each position should have a different colored bubble/badge
- Bracket Tab
  - Save the current view settings somewhere for now, I do not hate it and may want to come back to it.
  - I would like to see if we can modify so that you do not need to use the drop down to change the Round, you just have to swipe sideways and it shifts to the next round.
  - Additionally I would like to be able to click on a matchup and see more information on player stats, with bold lettering to note any fantasy relevant players to my team (on my team for that round and/or at the start of that game)
- Players (overall) Tab
  - Let's move the position filter options from the upper right to another sub row below the Free Agents | All | On-Rosters filter row
- Draft Tab
  - When Drafting you should not be able to see player's you cannot draft
    - for example if you have drafted 9/10 players, but no Centers then the only people visible under the Players (Drafting subtab) tab for people you can draft should be Centers
  - Similar to the Players (overall) tab the Players (drafting subtab) tab should have the filter options as another row below the Players | Board | My Picks subtab
  - Let's modify the My Picks subtab to be "By Team" with a dropdown for which team you are viewing all of their picks, with the default being "My Team"
- My Team Tab
  - Instead of having the title of the page read My Team with 2 rows below for the Team name and Points so far, lets just set the header to TeamName - ####.# Points
  - Instead of needing to go into an Edit Lineup state, you should be able at any time to tap the position bubble/badge next to a player and be given the option to move into a start or bench ro
  - Instead of a Points By Player, lets turn that section into a "Points By Round" similar to the Standings -> Team page, where you see all Round's Points split by Starters and Bench, but you tap a round and then see the lineup (Starters and Bench players). Also update the Standings -> Team to match this change
