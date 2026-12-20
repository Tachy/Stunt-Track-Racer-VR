# Corkscrew piece - design

**Why:** a second stunt piece beside the loop: the road turns once around
itself, the car rolls through 360 degrees on its wheels.

## Approaches

- **Twisted road** (picked by the user): driven like a loop, held by
  centrifugal force; fits the existing piece model.
- Corkscrew jump (twisted ramp, roll in the air): works only in a narrow speed
  window, needs its own AI and flight assist. May come later as its own piece.

Shape of the twisted road, calculated for 80 to 180 km/h:

- In line (exit on the entry's line): does not work. The road would have to
  start sideways; it pulls away from the wheels (down to -3 g at 108 km/h).
- **Skewed helix** (chosen): the road first climbs, then rolls over, so the
  force always points into the road. The exit keeps the direction but lies
  40 m to the side. Length 100 m, height 12 m: 0.3 to 3.7 g at 108 km/h,
  1 to 6 g at 144 km/h. Below roughly 100 km/h at the entry the car falls off.

## The piece

- Type "K" with `side` (-1 left, 1 right) and `l` (80 to 160 m, default 100).
  Height fixed at 12 m; the twist starts and ends smoothly.
- Like a loop it has no length in the height profile: it keeps the height it
  starts at, no waves, no banking of its own.
- Loops and corkscrews join any piece directly, each other too (decided by the
  user after trying it). Only curves banked differently keep their run-out, and
  two loops shifted to opposite sides a 30 m straight: they would cross.
- Wherever the loop has a special rule (upside-down deck, falling off, crane
  places, no signs, computer driver keeps to the middle), it applies here too.
- Computer driver: entry speed from length and height, boosting in the run-up
  if needed, capped like in loops.

## Editor

- `K` / `Shift+K`: corkscrew to the right / left. How far the mouse is ahead
  sets the length (80 to 160 m, steps of 10 m); the length is fixed once
  placed, because changing it would move the rest of the lap.
- Crossing checks, undo, reversing, saving, help and 3D height view know it.

## Online

A game without the piece would build such a track wrongly. The protocol
version goes up, so game and server are released together.

## Not included

No built-in track changes (their medal times stay). No adjustable height.

## Tests

Shape (closed frames, height, direction, shift, both sides mirrored), force
into the road at the computer's speed, editor placing / undo / reversing /
saving, the computer driver completes laps at 80, 100 and 160 m, crane after
a fall. By hand: screenshots, frame rate; the VR look: the user.
