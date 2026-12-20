# Online notices - design

## Intent
Players hardly find each other online: you only see others while you stand in
the MULTIPLAYER menu. The game shall tell you, wherever you are in it, when
somebody else starts the game and when somebody offers a race.

First of a series, each with its own design: notices -> ghost car and medal
times -> corkscrew -> field of up to 8 AI opponents -> the same field online,
humans and AI mixed -> online leaderboard.

## Goals
- The game signs in to the server when it starts and stays signed in.
- Notice when a player comes online: "A PLAYER CAME ONLINE (3 ONLINE)".
- Notice for each new open race: "ANNA OFFERS A RACE: CAMEL BACK".
- Shown in the menu, in the track editor and while driving offline; desktop and VR.

## Non-goals
- Names of players who only start the game (would need a new protocol; the
  default name is the Windows user name). Revisit with the online field.
- Accepting a race straight from the notice; reaching people outside the game.
- Any change to the server or the protocol (stays at version 3).

## Anti-goals
- A notice that interrupts, pauses, takes input or causes a frame hitch.
- An error message or delay at start without internet or server.

## Approaches
- **A, picked: derive notices from LOBBY** (player count, open races), which
  the server already sends to everyone who WATCHes. Works with the server as
  deployed and next to 0.4.0 players; no name on sign-in.
- B: new server event with the name. More personal, but a server and client
  update now and again for the online field, and it shows names of people who
  never meant to play online.
- C: message outside the game (e.g. Discord). Reaches more people, needs an
  external service. Possible later addition.

## Behaviour (decided with the user)
- About 6 s on screen with a quiet sound; no interruption.
- Not during an online race.
- Setting ONLINE NOTICES (MULTIPLAYER > SETTINGS, with name and server; the
  general settings list is full): ON / OFF, default ON. OFF: the game signs in only in
  the MULTIPLAYER menu, as before.

## Calls made here
- Several notices queue up, at most 3 waiting; the oldest offers drop out
  first. An offer withdrawn while its notice waits is not shown.
- The first LOBBY after signing in gives no "came online" notice. Races
  already open then are announced: that is what you want to know at start.
- Reconnects must not look like new players: a notice only when the count
  rises above its highest value of the last 30 s. An open race is announced
  once, also across our own reconnects.
- Inside the MULTIPLAYER menu no offer notices (the list is on screen).
- A lost or failed connection is silent outside the MULTIPLAYER menu; retry
  after 30 s. A version mismatch is silent too and not retried; the
  MULTIPLAYER menu reports it as now.
- The host name is resolved without blocking the main thread (today
  IP.resolve_hostname blocks, which would freeze the start when offline).
- Leaving the MULTIPLAYER menu keeps the connection (setting ON) and withdraws
  an own offer, as now. Changed name, colour or server: sign in anew.
- Runs with --online, --autopilot, --quit-after or headless do not sign in.

## Parts
- `scripts/net/lobby_notices.gd` (class_name, no autoloads, headless testable):
  gets count, offers and time, returns the notices due.
- `Net`: background sign-in, retry, non-blocking name lookup.
- A notice panel: hung on the view like the FPS panel (`xr_manager.gd`), in the
  upper part of the view, clear of the dashboard and the race banner.
- Setting and menu entry; German texts in `lang.gd`; README (both languages).

## Tests
- LobbyNotices: first lobby, join, reconnect within 30 s, new / withdrawn /
  repeated offer, queue limit, no notices during an online race.
- By hand: local server with two clients, menu and race, screenshot of the
  panel; start without a network shows no delay. VR readability: the user.

## Known limits
- The server allows 256 sessions and 4 per IP address. With everybody signed
  in all the time these limits are reached sooner; enough for now.
- A player who leaves within the same half second another one joins hides that join.
