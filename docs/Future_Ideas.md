# Future Ideas

> Ideas we've agreed are worth doing later, but not now. Rules-level ideas also
> live in `RULES.md` §13. Move an item into the plan when it's picked up.

## API
- **`GET /players` browse route.** Player research outside any league, using
  `LeagueSettings.defaults` for projections. Useful for a "player research"
  screen before joining or creating a league.
- **`POST /auth/refresh`.** Refresh login tokens instead of a single 7-day token.

## Accounts and security
- **Real admin accounts.** Admin and simulation routes are open to any logged-in
  user while the server is in simulation mode. Replace with admin roles before
  production.
- **Production-grade authentication.** Sign in with Apple / OAuth, and revisit
  token lifetime and storage.
- **Run migrations deliberately in production** instead of automatically at startup.

## Live updates
- **Re-evaluate the polling safety nets** once the app uses websockets: viewing
  the draft catches up on expired timers, and draft actions return the whole
  draft room. Kept for first load and reconnects; remove if they're unneeded.
  Marked `WEBSOCKETS:` (kept on purpose) in code.
- **`leagueComplete` event.** After the championship, leagues hear about it
  only through `standingsChanged`. A dedicated event could trigger cleanup or
  other end-of-tournament actions (final results screen, archiving).
- **Watch live update bursts.** Advancing the simulation sends every update
  along the way, which can be hundreds at once. If that causes trouble (slow
  apps, dropped connections), batch them or send one "refetch" update instead.
- **Server clock offset for the draft countdown.** The app counts down to the
  pick deadline with the device's clock. Fine on the simulator; on real phones
  a skewed clock would show the wrong time left. The server could send its
  current time so the app can correct for the difference.
- **Multiple server instances.** Live updates are tracked in one server's
  memory (`EventHub`). Running several servers needs a shared message service
  (e.g. Redis pub/sub), and the draft and roster actors would need database row
  locks.

## Draft and rosters
- **Commissioner roster adjustments.** Let the commissioner change rosters during
  and after the draft (fix a wrong pick, move a player between teams).
- **Commissioner draft order adjustments.** Let the commissioner manually set draft order before the draft.
- **Pause the draft.** Let the commissioner pause and resume the draft, stopping
  the pick timer.

## App
- **SwiftData read cache.** Cache the player pool, leagues, rosters, and
  standings for faster launches and offline viewing (docs/System_Architecture.md
  §3, local storage). Deferred until the screens work end to end.
- **Run on a physical iPhone.** Needs the Mac's LAN address in the server
  setting (the Debug ATS exception already allows local addresses) and the
  server listening on `0.0.0.0`. A free Personal Team works, with 7-day
  provisioning.
- **iPad layout.** The app is iPhone only for now.
- **Revisit app icon.** The current icon is a white silhouette cut from a photo
  (`Icon_Silhouettes/`) on an orange-to-navy gradient; it's a placeholder.
  Ideas to improve it:
  - Trace the silhouette as a clean vector shape (SVG/PDF) instead of a
    photo cutout; the source figure is only ~330 px tall, so edges are soft and
    the shorts area is rough.
  - Simplify the figure (less limb detail, bolder shapes) so it reads at
    small home-screen sizes.
  - Add basketball context: a hoop or rim, a bracket shape, or basketball seam
    lines in the background.
  - Try colors that match the app's accent color and other color schemes
    (tournament or team colors).
  - Build it in Icon Composer with layers so it supports the Liquid Glass look
    and the light, dark, and tinted icon variants.
  - Consider a lettermark ("FM") or a bracket-plus-ball mark as an alternative
    to a person.

## Invites
- **Tappable invite links.** `fantasymadness://invite/CODE` or a web link that
  opens the app, carrying the same invite code. Decide with the iOS app.
- Ability for commissioner to remove CPU and Player teams to allow a new person to join

## Performance
- **Projection cache by scoring format.** Only stat values, the seed multiplier
  (on/off and value), and First Four scoring affect projections, so leagues that
  share those can share results. Cache in memory, keyed by format plus tournament
  progress. Only if measurements show it's needed; projections are cheap today.

## Data
- **Live stats source for real tournaments.** The game loop runs only in
  simulation mode. A live `StatsProvider` should drive the same steps (saving
  games, snapshots at tip-off, unlock processing). Marked `LIVE DATA:` in code.
- **Real NCAA survival odds.** Replace `SeedSurvival`'s mock-measured table with
  historical rates once the live data source is chosen.
- **Switch to PostgreSQL.** Only `configure.swift` should need to change.

## Rules
- **Seed multiplier on/off for negative stats** (`RULES.md` §13).
- **Regular-season leagues** (`RULES.md` §12).


