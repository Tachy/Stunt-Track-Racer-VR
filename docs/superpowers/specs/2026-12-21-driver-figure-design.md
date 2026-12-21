# Driver figure - design

Status: approved by the user (2026-12-21).

## Why

Today the driver is only a white head box with a black visor (cars of the
others, the menu showcase, ghosts); the own car in the cockpit view has a
steering wheel but no body. The user wants a driver who visibly drives:
hands on the wheel, re-gripping, a hand on the gear lever, feet on the
pedals - in the game's boxy style.

## Goals (user)

- Boxy, like the rest of the game. The head stays as it is
  (CarModel._build_cabin: 0.3 m white box, black visor).
- Seat: two flat boxes (cushion and back) - the existing seat boxes in
  CarModel._build_cabin are that seat (keep or reshape them, one seat only).
- Upper body: one box, rigid in the seat.
- Legs: thigh, shin, foot - one box each, per leg.
- Arms: upper arm, forearm, hand, and each finger segment - one box each.
- No visible joints: joints are invisible; the boxes stand so far apart
  that they never overlap within their range of motion.
- Hands on the steering wheel. Turning the wheel, the hands go with it; at
  their limits they let go and grip again further round (one hand at a
  time, the other keeps holding). The hands pull forearm and upper arm
  along (two-bone IK from the fixed shoulder).
- The right hand goes to a gear lever on the right for every gear change
  (up / down), also automatic ones (user), then back to the wheel.
- The feet press accelerator, brake and clutch and pull shin and thigh along
  (two-bone IK from the fixed hip).
- In VR the own driver's head is not drawn: the camera sits there (user).

## Behaviour (my calls, to be corrected)

- Right foot: accelerator or brake (moves across between them, presses by
  the pedal value); left foot: clutch (its pedal value; manual modes with a
  clutch), else resting beside the clutch pedal.
- Grip points: the standard grip a little above 9 and 3 o'clock of the
  wheel itself (DriverMotion HOME_L 165 / HOME_R 15 deg in the wheel's
  frame). Within -135..+135 deg of wheel angle both hands keep it and turn
  with the wheel, never re-gripping (the lower hand may be in the thumb
  grip, see below). Beyond that they go hand over hand: a hand follows the
  wheel up to about 90 deg from its home side, then lets go and grips again
  there; the other hand holds meanwhile (never both off). Back inside the
  range the hands re-grip onto the standard grip, one at a time. Hysteresis
  (DriverMotion GRIP_RANGE_DEG 135 / GRIP_BACK_DEG 128): the hands leave the
  standard grip only past +-135 deg and, once out of it, re-grip onto it
  only when the wheel is back within +-128 deg; in between a hand in the
  standard grip keeps it and a hand out of it goes on hand over hand. So a
  wheel resting on the limit (noise, or the player holding it there) gives
  one hand-over-hand change, not a flicker of re-grips. Steering
  wheel range: Settings.wheel_range_deg (900 deg, 1:1) on the own car; other
  cars turn their wheel by their steer value over the same range.
- Gear change: the right hand leaves the wheel, moves to the lever, pushes
  it up (up-shift) or pulls it down (down-shift), returns - about 0.35 s in
  all; while away the left hand alone holds the wheel. A right hand too far
  round for the way to the lever first re-grips within reach of it, but the
  shift never waits on that: when the left hand blocks the re-grip point,
  or after two such re-grips, the hand goes to the lever from where it is
  (the shift always starts within about 1 s of the gear change).
- Network cars: the protocol sends steer, throttle and brake, not clutch or
  gear: their clutch foot and shifting hand stay at rest. No protocol change.
- AI cars and the own car: steer, throttle, brake, clutch and gear from
  their own drive state.
- Every car model gets the driver, the pedals, the lever and a steering
  wheel (other cars have none today): rivals, ghosts, the menu showcase, the
  car photos. The own car in the cockpit view (desktop and VR) hides only
  the head.
- Proportions: an adult of about 1.8 m sitting; sizes chosen so the
  cockpit view (SEAT_EYE) looks natural down onto the own arms and legs and
  the dashboard stays readable.
- Colours: suit in one colour (dark), gloves and shoes darker; the head as
  today.

## Non-goals / anti-goals

- No skeleton / skinning, no smooth meshes, no visible joint spheres.
- Boxes that pierce each other, the seat, the wheel or the cockpit walls in
  any pose - anti-goal.
- The driver hiding the dashboard or the road in the cockpit view.
- Per-frame mesh building: the boxes are built once; only transforms move.
- No network protocol change.

## Approaches

1. **Boxes as separate MeshInstance3D nodes in a simple hierarchy, posed
   each frame by code (chosen).** Two-bone IK for arm and leg, hand / foot
   targets from wheel angle, lever and pedals. Cheap, testable as math in a
   class_name script without autoloads.
2. Skeleton3D with box meshes bound to bones. More machinery, no gain for
   rigid boxes.
3. Baked animations. Cannot follow continuous wheel and pedal values.

## Left to the builder

- Exact box sizes and joint gaps (within the no-overlap rule), pedal and
  lever positions in the footwell / right of the seat, finger segment
  count (e.g. 3 per finger plus a 2-segment thumb, or fewer if it reads
  the same), the re-grip limit within 60..120 deg.
- Tests: the IK and grip / shift / pedal logic in run_tests; a scene check
  or screenshots from the cockpit and from outside.

## Changes after the first build (user, 2026-12-21)

- The footwell is extended forward and closed: the red side walls and the
  firewall box are pulled forward to below the A-pillar feet (the raked
  front cage posts, CarModel foot_z), with a red cover (top panel) from
  there back to the dashboard. The black dashboard / cowl stays where it is.
- The pedals move forward into the longer footwell (legs less bent).
- The driver leans back a little in the seat (seat back and torso tilted
  further back).
- The arms are a little longer.
- Grip range (user): within a wheel angle of -135..+135 deg the hands always
  hold the wheel in the standard position (left at 9, right at 3 o'clock of
  the wheel itself, turning with it) and never re-grip there. Only beyond
  +-135 deg do they re-grip (hand over hand, never both off). When the wheel
  comes back into -135..+135 deg from a larger turn, the standard grip applies
  again: the hands re-grip back to 9 and 3 o'clock of the wheel (one at a
  time) so that inside the range they are always in the standard position.
  Builder's choice: the return happens once the wheel is back within
  +-128 deg (hysteresis, see "Grip points").
- The hands' palms continue the forearms in a line as far as possible
  (tilted somewhat down and towards the driver).
- Thumb grip (user): within that range the lower hand (the one the turn
  carries down past the bottom) may open into a thumb grip and let the rim
  slide through it instead of turning all the way down with the wheel; it
  closes into the standard grip again as the wheel comes back.
  Reference (user's photo of a real wheel turned about 135 deg): the lower
  hand comes up from below with the forearm and the wrist in a straight
  line; the thumb lies over the rim's front face, hooked at the spoke root;
  the fingers hang loosely round the rim's underside / back, not closed.
  The rim can slide through this hand.
- Standard grip reference (user's photo, left hand, wheel straight): the hand
  holds the rim a little above 9 o'clock (about 9:30-10); the fingers wrap
  the rim from the outside round its back; the thumb lies on the inner side
  of the rim along the spoke root, not around it; the back of the hand faces
  the driver and outward, the forearm comes from below-outside and wrist and
  forearm form one straight line. The right hand mirrors it (about 2-2:30).
