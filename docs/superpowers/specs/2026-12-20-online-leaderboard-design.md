# Online leaderboard per track

## Intent
Best laps of all players, per track, and the drive that goes with each: you
see where you stand and can race the ghost of anybody on the list.

## Approaches
- **Times only**: least work, but any invented time is accepted.
- **Times with the recorded drive** (chosen): the ghosts of others can be
  raced and the server can check that the drive fits the time.
- **Server drives the lap again**: would be proof, but needs the whole game
  physics on the server, and the physics is not the same on every machine.

## What the player sees
- *Practice*: a new item LEADERBOARD under the track. It shows the first ten
  (place, name, time, a mark for laps without the pitch assist), the player's
  own place below if it is further down, and the number of entries.
- Choosing an entry makes its drive the ghost of the next practice (the name
  stands at the dashboard gap); "own best lap" switches back. The choice holds
  until another track or class is picked. The ghost needs a practice without
  opponents, as today.
- The first time a best lap could go online, the menu asks once: "Show your
  name and best laps to everybody?" Until then nothing is sent. The answer is
  a setting (*Leaderboard: on / off*). On yes the best laps already stored go
  up too.
- *Delete my laps online* in the same settings removes all own entries.
- After a new best lap: a message "PLACE 4 OF 37" when the server has answered.

## Rules
- Lists: the built-in tracks, each for the standard and the super class.
  Editor tracks have none.
- Only laps that count as a best lap today (no autopilot, no test drive).
  Laps of practice, league and online races alike.
- One entry per player and list, the best one. 100 entries per list; slower
  ones are not kept.
- Equal times: who was first stays ahead.
- A changed track starts an empty list (track hash).

## Who is who
No accounts. The game makes a random key once (`user://player.key`); the
server stores only its SHA-256. The same name may appear twice. The key is not
encrypted on the way (like everything in the protocol); a stolen key could only
change that player's laps. A new installation without the file is a new player.

## Sending
- New events (the protocol goes to version 6): ask for a list, list, offer a
  lap, drive parts in both directions, answer (place / refused), ask for a
  drive, delete mine.
- A packed drive has 25 to 80 KB (measured: 38 s lap 26 KB, 119 s lap 78 KB).
  It goes in parts of 1000 bytes, only a few under way at once, so that it
  stays far below the server's limit of 120 packets a second: about 1 to 2 s.
- Drives are sent and fetched only outside online races. A lap driven without
  a connection waits and goes up the next time the game is connected.
- The client asks first with the time alone; the drive follows only if the lap
  would make the list.

## What the server checks
It knows the valid lists from a file built into it: track id, hash, length and
16 gates along the lap (written by a script of the game; a test fails when it
is out of date). A lap is refused unless
- list and hash are known and the drive unpacks to whole states (with a size
  limit while unpacking),
- the times rise from 0 to the claimed time, without gaps,
- the car passes all gates in order,
- speed stays below the game's limit and the car moves no farther between two
  states than its speed allows, except where a crane sets it down.

This catches clumsy fakes, not a carefully forged drive. Laps can also be
removed by hand: deleting a line in the list file and restarting the server.

## Storage
One JSON file per list and one file per drive in the service's state directory
(systemd `StateDirectory`), written beside and swapped in. At most 100 drives
of about 80 KB per list. The deploy script keeps the directory. Names are cut
to the characters the game can show.

## Limits against misuse
One upload at a time per session, at most 20 a minute per address; unfinished
uploads are dropped after 30 s.

## Tests
- Go: list order, one entry per player, the 100 limit, restart keeps the lists,
  each refusal above, delete mine, interrupted upload.
- Golden files for the new events on both sides; the built-in track file.
- Real drives recorded by the autopilot on all built-in tracks are accepted.
- Local server with delay and loss: upload, list, fetch another's ghost.

## Not included
Editor tracks, race times, league tables, weekly lists, accounts.

## Release
Server and game go out together once more; best as one release with the online
field, so that players update only once.
