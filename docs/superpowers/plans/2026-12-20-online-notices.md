# Online Notices Implementation Plan

**Goal:** Tell the player, anywhere in the game, when somebody comes online or offers a race.

**Architecture:** `LobbyNotices` (pure logic) turns LOBBY contents into notices.
`OnlineNotices` (child of Main) keeps the game signed in and shows them.
`Net` resolves host names without blocking.

**Spec:** docs/superpowers/specs/2026-12-20-online-notices-design.md

## Global Constraints
- Protocol 3 and the server stay unchanged.
- 6 s per notice, at most 3 waiting, 30 s count memory, 30 s retry.
- UI texts through `Lang.t`, German in `lang.gd`; code and docs in English.

## Review Focus
- Clicks go through the notice (desktop editor): mouse filter ignore.
- Server unreachable or name unknown: no freeze, no message outside MULTIPLAYER.
- Leaving MULTIPLAYER with an own offer open: the offer must go.
- After an online race: watching again, players who came meanwhile are not "new".
- Setting switched off: signed out on leaving the MULTIPLAYER menu.

### Task 1: LobbyNotices
Create `scripts/net/lobby_notices.gd`, test `test_lobby_notices` in `tests/run_tests.gd`.
Produces: `lobby(count: int, offers: Array, now: float, mute_offers := false)`,
`next() -> Dictionary` ({} = none; {kind "joined", count} or {kind "offer", id, name, track}),
`restart()` (the next lobby is the first one again).
- [x] failing test: first lobby, join, reconnect within / after 30 s, new, repeated, withdrawn, muted offer, queue limit
- [x] implement, test passes

### Task 2: Net without blocking
Modify `scripts/net/net_client.gd`: `connect_to` queues the lookup
(`IP.resolve_hostname_queue_item`), status "connecting" meanwhile; failure or 5 s:
`disconnected("unresolved")`. Produces `is_watching() -> bool`.
- [x] implement; menu shows SERVER NOT FOUND for "unresolved"

### Task 3: OnlineNotices, setting, menu
Create `scripts/net/online_notices.gd`; modify `main.gd`, `settings.gd`
(`online_notices := true`), `menu.gd`, `xr_manager.gd` (`attach_to_view(node)`), `lang.gd`, READMEs.
Debug switch `--notices` signs in even in test runs.
- [x] implement; check with a local server and two clients: menu, editor, race, no server
- [x] full test suite, commit
