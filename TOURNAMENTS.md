# Arena tournaments

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

Open **Tournaments** from the launcher. Registered accounts can organize Warcraft I or Warcraft II events in 1v1, 2v2, 3v3, or 4v4 mode. Formats are single elimination and round robin.

Team events use captain-created rosters. A player can create an open team, or select an incomplete roster and join it. Each player checks in individually; the organizer can start once at least two full teams have checked in. The event screen lists team names, members, roster capacity, check-in state, seed, and rank badge. Team seed rating is the average of the members' saved MMR in that game's selected ladder mode.

While registration is open, the organizer or an Arena moderator can remove a player from a roster or drop a whole team. Remaining players must check in again after a roster change. During an active bracket, the organizer or moderator can disqualify a team from its current match; the opponent advances by forfeit. These actions are recorded in the tournament's private moderation audit.

Player profiles list tournament participation, team, seed, match record, and finish. Gold and silver cups mark first and second place; the bronze cup marks a unique third-place finish in round robin standings. Single-elimination events do not show a bronze award because they have no third-place match.

In 1v1 events, joining creates an individual entrant. In team events, the entrant represents a team and the bracket advances teams as units. Team captains report results for their side. Organizers and moderators can decide unresolved matches, including conflicting or unconfirmed reports, and correct completed results. Correcting an earlier elimination match clears and rebuilds its dependent bracket matches; the reason and moderator name remain with the corrected result and in the moderation audit. Round-robin events schedule each team pairing.

Tournament records are stored in the auth service's sibling `accounts.json.tournaments.json` file. Existing 1v1 records are migrated into one-member rosters when loaded.

The launcher talks to these authenticated service endpoints:

- `GET /v1/tournaments`
- `POST /v1/tournaments`
- `GET /v1/tournaments/{id}`
- `POST /v1/tournaments/{id}/join`, `/team-join`, `/leave`, `/check-in`, `/start`, `/report`, `/resolve`
- Organizer/moderator actions: `/remove-team`, `/remove-player`, `/disqualify-team`, `/moderate-result`

## Navigation and settings

**Back to Arena** is fixed in the footer; the top-right **X** also closes the page.
Both remain available while requests are pending. Game, team size, format and
organizer roster selection use dropdowns. Use Tab to focus creation settings,
arrows to browse an open menu, Enter to choose and Escape to dismiss. Outside
clicks dismiss a dropdown without activating the control beneath it. A closed
menu and inactive text editor allow Escape to return to Arena.

The page uses Arena-owned stone/bronze controls and serif text. Event, team and
match lists paginate independently; long names fit their columns, and polling
retains selected event/team/match IDs when server ordering changes. Tournament
creation and selected-match moderation occupy separate panels.

## Limits and evidence

The backend manages tournament records and submitted/staff-decided results. It
does not allocate game servers, launch scheduled tournament matches, ingest an
authoritative gateway result into a bracket, or attach tournament replays.
It does not implement FFA brackets or an automated tournament scheduler.

On 2026-11-05, local UI logic checks and populated visual previews covered
navigation, dropdowns, overflow and selection retention. Go regressions now cover
rejected team-start rollback, organizer/captain permissions, conflicting reports,
moderated resolution, persistence, 2–64 entrant brackets/byes, dependent-round
corrections and round-robin pair uniqueness. A rejected start previously mutated
stored rosters through shared slices; routes now clone staged state before edits.
Full team enrollment/check-in and multi-client acceptance remain open. UI presence
is not tournament completion or original-game replication.
