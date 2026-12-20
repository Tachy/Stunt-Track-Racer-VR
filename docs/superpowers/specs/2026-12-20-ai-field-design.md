# Field of up to 8 computer opponents - design

**Why:** more duels and overtaking than one against one. The field is also the
base for the mixed online field (humans and computer), which comes next.

## Approaches

- **Real field with contact** (picked by the user): all start together, the
  drivers learn to watch every car around them. Best duels, most work on the
  drivers.
- Staggered start, scored by time: less crowding, but rarely more than two
  cars in sight.
- Field without contact: simplest, but pushing and blocking would be gone.

## Measured beforehand

8 opponents, both eyes at Pimax resolution: GPU time unchanged (5 to 6 ms),
physics 1.3 instead of 0.6 ms a step. Today's drivers watch one other car
only; with 8 of them there were 1 to 9 falls in the first 95 s of a race,
depending on the track, most of them at jumps.

## The race

- Practice menu: OPPONENTS 0 to 8 instead of yes / no (last choice kept). One
  opponent is today's race, unchanged. League and online stay one against one.
- The drivers are drawn from the 11 known ones, each at most once.
- **Grid:** rows of two, 11 m apart, every car on its own crane, all dropped
  together. The player starts in the last row. The front row keeps the run-up
  to the first jump that the start has today; where that does not fit, the rows
  move back behind the start line, whose first crossing then does not count
  as a lap. No row on a loop, a deck, a bridge, in a tunnel or under another
  road; where fewer cars fit, fewer start, and the menu says how many.
- **After a fall:** each car has its own crane. It is not set down where
  another car hangs or comes along within the next seconds.
- **Position:** by progress, finished cars by finishing order. The dashboard
  shows `P3/9`; the gap field shows the car ahead (the leader: the one behind).
- **End:** when the player has finished 3 laps (or is wrecked or retires). The
  others are ranked by progress. The result screen lists place, name and best
  lap. "YOU WIN" is first place.
- Best laps and medals count as in every race; the ghost only drives alone.

## The drivers

- They see all cars within about 40 m ahead and 20 m behind, humans included.
- A slower car ahead in the same lane: pass on the side with more room, else
  follow with a gap that grows with speed.
- Before jumps, loops and corkscrews they line up early: no passing, and enough
  distance that each car still reaches the speed the jump needs. A car that
  cannot reach it lifts early and takes a new run-up gap, it does not jump short.
- They steer around cars that stand on the road.
- Their characters (pushing, blocking, edge) stay, towards any car near them.
  The mild catching-up help refers to the player only.

**Goal:** on the 8 built-in tracks with 8 opponents at most half as many falls
as today's drivers have in the same test, and in a full race no more than one
car wrecked on average. One against one must not get worse: same lap times
within 1 %.

## Parts

- `Rival`: one opponent with car, model, sounds, crane, parachute, tracker and
  driver, and the hold / race / fall / crane cycle that is now spread over
  `race.gd`. The online opponent uses it too, driven by the network.
- `StartGrid`: places for n cars on a track. `Standings`: order of the field.
  Both without autoloads, so that they can be tested headless.
- `AiDriver.compute()` gets the list of the other cars.
- `--opponents=<n>` for tests.

## Not included

Field races in the league or online, a qualifying, a choice of drivers.

## Tests

Grid on every built-in track and on short or banked starts; the first crossing
from behind the line; standings with finished, wrecked and lapped cars; driver
decisions (pass, follow, line up, standing car). Full races on all built-in
tracks with 1, 4 and 8 opponents, falls and lap times compared with today; a
local online race; frame times with 8 opponents in an exported game. By hand:
screenshots; the VR look: the user.
