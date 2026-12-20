# Ghost car and medal times - design

## Intent
A reason to drive a track again, offline and on every track, own ones
included: race your own best lap, and earn bronze, silver and gold. Second of
the series in `2026-12-20-online-notices-design.md`; the online leaderboard
later ranks the same best laps and shares the same ghosts.

## Goals
- Best lap per track, kept for good, with the drive itself as a ghost car.
- Medals per track from laps the computer driver really drove.
- Both work for the built-in tracks and for any closed own track.

## Non-goals
- Online leaderboard, sharing ghosts, ghosts of other players, replays.
- Best times of whole races.

## Anti-goals
- A ghost that distracts in VR (solid, noisy, in the way) or can be hit.
- Medals from a guess; a hitch in the frame rate while driving.

## Approaches
Ghost: record the car's pose (picked). Recording the inputs is smaller, but
the physics are not guaranteed to repeat exactly, the ghost would drift off.

Medal times for own tracks:
- **A, picked: the computer drives in the background** - a second, headless
  game process drives 3 laps at full computing speed (measured: 12 s First
  Flight, about 20 s for the 5.4 km "chaos").
- B: from the last race against the computer. Simple, but no medals until
  then, and the time depends on the opponent and the race.
- Rejected: computed from AiProfile's speeds. Against driven laps it was
  between 19 % too fast and 39 % too slow.

## Behaviour (agreed)
- The ghost shows only in practice without an opponent; it can be switched off.
- Best laps count from every race of the player. The first lap counts too
  (from the start line, standing start).
- Gold: the computer's best lap. Silver: + 5 %. Bronze: + 15 %.
- A track changed in the editor loses its best lap and ghost.
- Super League cars have best laps (and medal times) of their own.

## Calls made here
- What makes two tracks the same is a hash of what shapes the drive (pieces,
  heights, waves, base, boost) - not name or theme. Renaming keeps the records.
  Changing the track back does not bring them back: one record per track file.
- No records from: the autopilot, test drives started in mid-lap, the lent
  track of an online opponent. A lap with a crane recovery counts as it is.
- Pitch assist on or off does not split the records; it is stored along, so
  that the leaderboard can tell.
- The ghost is always the best lap. It starts anew with each lap of the player
  and vanishes when its lap is over. A better lap is the ghost from the next lap on.
- See-through in the player's car colour, no shadow, no sound, no collision,
  no tunnel lamps. It fades out closer than about 6 m, so that it never fills
  the view.
- The gap field of the dashboard shows the gap to the ghost.
- A drawbridge may stand differently than in the ghost's lap: it then drives
  through the air. Accepted.
- Medal time run: the `--autopilot` driver, pitch assist on, best of 3 laps;
  started when practice is opened on a track without medal times for its hash,
  one at a time, at low priority, never during an online race. If the computer
  does not finish within 3 laps' generous time limit: no medals for that
  version of the track, no new try.
- The 8 built-in tracks ship with measured times (both car classes), made by a
  tool script; a test fails when a built-in track changed and its times did not.

## What is seen
Practice menu, below the track: `BEST 0:52.3  SILVER` and
`GOLD 0:50.0  SILVER 0:52.5  BRONZE 0:57.5` (`MEDAL TIMES: THE COMPUTER IS
DRIVING ...` while it does). Race: `NEW BEST LAP 0:51.8` and `GOLD!` when a
medal is new. Result screen: best lap with its medal. GHOST: ON / OFF in the
practice menu.

## Parts
- `LapRecords` (class_name, no autoloads): file format, hash, medals, load /
  save in `user://records/` - times as JSON, the drive in the 36 byte car state
  of NetCodec at 30 Hz (about 65 KB a minute).
- `LapRecorder`: collects the states of the running lap, hands over a better one.
- `GhostCar`: the see-through CarModel, between two samples interpolated with
  their velocities (smooth at 90 Hz and more).
- `MedalRun`: starts and watches the second process; `--medal-run=<track>` in
  `main.gd` is its other end. Must work in the exported game too.

## Tests
- Hash, medal limits, best lap kept / replaced / dropped after a change,
  file round trip and a damaged file (no record, no crash), interpolation.
- Built-in medal times belong to the tracks as they are.
- By hand: a ghost race on the desktop (screenshots, frame times), a medal run
  from the project and from a built game. Looks in VR: the user.
