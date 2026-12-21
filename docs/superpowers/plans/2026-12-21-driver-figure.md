# Driver Figure Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A boxy driver in every car who steers (hands on the wheel, re-gripping at their limits), shifts (right hand to a gear lever on every gear change) and works the pedals (feet on accelerator, brake, clutch), arms and legs following by two-bone IK.

**Architecture:** Pure motion logic (two-bone IK, hand grip state, shift motion, pedal targets) in class_name RefCounted scripts without autoloads, tested in run_tests. A `DriverFigure` Node3D builds the boxes once and poses them each frame from that logic. `CarModel` gains a steering wheel on every car, pedals, a gear lever, the two-box seat and the figure, plus one per-frame call `drive(...)`. Race / ghost call it.

**Tech Stack:** Godot 4.7.2, GDScript.

**Spec:** docs/superpowers/specs/2026-12-21-driver-figure-design.md

## Global Constraints

- Godot: `GODOT="D:/Eigene_Programme/Godot 4/Godot_v4.7.2-stable_win64_console.exe"`. Suite: `$GODOT --headless --xr-mode off --path . --script res://tests/run_tests.gd`, last line must read `0 failed` ("ERROR: Decompression failed." is known noise). After adding a class_name script: `$GODOT --headless --path . --import`.
- Testable logic in class_name scripts without autoload references (--script mode cannot compile XrManager, Settings, InputManager...). Pass such values in as arguments.
- Car frame: forward is -z, up +y (CarModel). Existing: steering wheel pivot `Vector3(0, 0.56, 0.58)` tilted -35 deg about x, rim radius 0.15 (CarModel._build_steering_wheel, rotation via `steering_rot.rotation.z = -deg_to_rad(deg)`); seat cushion box at `(0, -0.02, 0.98)` size `(0.5, 0.16, 0.5)`, back at `(0, 0.36, 1.26)` size `(0.5, 0.66, 0.1)` tilted -12 deg; head box `(0, 0.96, 1.0)` size 0.3 with visor `(0, 0.96, 0.85)` (only built when not cockpit today); SEAT_EYE `(0, 0.96, 0.9)`; firewall at z 0.24.
- Boxy only: every body part is one box (MeshKit box or BoxMesh); no joint spheres, no skinning. Boxes built once; per frame only transforms change (no mesh building per frame).
- No two boxes of the figure overlap, and no box pierces the seat, the steering wheel rim or the lever, in any reachable pose (joints invisible: gaps between neighbouring boxes).
- Grip: hands at about 9 and 3 o'clock; a hand follows the wheel until REGRIP_DEG (90) from where it gripped, then lets go and grips again at its home side; never both hands off; the other hand holds meanwhile.
- Shift: on every gear change (also automatic) the right hand goes to the lever, pushes it up (up-shift) / pulls it down (down-shift), returns: SHIFT_TIME 0.35 s in all; the left hand holds the wheel alone meanwhile.
- Feet: right foot on accelerator or brake (whichever is pressed more; moves across), pressing by the pedal value; left foot on the clutch by its value, else resting beside it.
- Own car in the cockpit view (desktop and VR): head not drawn. Every other model (rivals, ghost, menu showcase, car photos): head drawn as today.
- Network rivals (Rival.remote != null): clutch 0 and no shifting (protocol sends only steer, throttle, brake); no protocol change.
- Colours: suit dark, gloves and shoes darker; head as today. Use or add Palette colours.
- English in code; commits conventional, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and `Claude-Session: https://claude.ai/code/session_01WYV5w3CpmKCHB5PAWMXm3q`. Never delete files you did not create.
- Another agent may be working in scripts/editor/ at the same time: do not touch scripts/editor/ or tests/editor_scene_check.gd; commit only your own paths (`git commit -m ... -- <paths>`).

## Review Focus

1. Fast wheel turns (lock to lock in under a second, 900 deg range): the hands keep re-gripping cleanly, never both off, no arm stretched past its reach or bent backwards.
2. A gear change while a hand is re-gripping, or two gear changes within SHIFT_TIME: no stuck hand, the motion ends on the wheel.
3. Pedal extremes (full throttle + full brake, full clutch): legs reach without overstretching; no box through the firewall, the tub or the seat.
4. The cockpit view: the figure does not hide the dashboard or the road (screenshot from SEAT_EYE), and in VR no head box in front of the eyes.
5. Many cars (8 rivals + ghost): per-frame cost stays small (no allocations in the per-frame pose beyond a few vectors).

---

### Task 1: Motion logic - IK, grip, shift, pedals

**Files:**
- Create: `scripts/car/driver_motion.gd` (`class_name DriverMotion extends RefCounted`)
- Test: `tests/run_tests.gd` (new `test_driver_ik`, `test_driver_grip`, `test_driver_shift`; add to the list at line 18)

**Interfaces:**
- Produces:
  - `static func two_bone(root: Vector3, target: Vector3, len_a: float, len_b: float, pole: Vector3) -> Array` - `[mid, end]`: end = target if reachable, else on the line to it at len_a + len_b (minus 1 mm); mid on the side of `pole`.
  - `const REGRIP_DEG := 90.0`, `const SHIFT_TIME := 0.35`
  - `var grip_l: float`, `var grip_r: float` - each hand's angle on the rim in the wheel's own frame (deg; 9 o'clock = 180, 3 o'clock = 0), `var off_l: float`, `var off_r: float` (0 on the wheel .. 1 fully away, for the re-grip / shift lift)
  - `func update(wheel_deg: float, gear: int, dt: float) -> void` - grip and shift state; a change of `gear` from the last call starts a shift (direction by sign); first call only records the gear.
  - `func shift_phase() -> float` (-1: none, else 0..1 through the shift), `func shift_dir() -> int` (+1 up, -1 down)
  - `static func foot_targets(throttle: float, brake: float, clutch: float, pedals: Dictionary) -> Dictionary` - `{"right": Vector3, "left": Vector3}` from pedal rest/pressed points given in `pedals` (`{"gas": [rest, pressed], "brake": [...], "clutch": [...], "left_rest": Vector3}`).
- [ ] **Step 1: Write the failing tests:**
  - `test_driver_ik`: reachable target -> `end == target` (near), `|mid-root| == len_a`, `|end-mid| == len_b`, mid on the pole side (dot > 0); unreachable -> `|end-root| <= len_a+len_b` and end on the root->target line.
  - `test_driver_grip`: update(0) -> hands at 180 / 0, both on; turning the wheel slowly from 0 to +450 deg in 1 deg steps: at no step both `off_l` and `off_r` > 0; every hand's angle relative to its home stays within `REGRIP_DEG + 1`; the same back to -450; a jump of 300 deg in one step ends with both hands on within 1 s of updates.
  - `test_driver_shift`: gear 2 -> 3 starts a shift (`shift_phase() >= 0`, dir +1); after SHIFT_TIME + 0.05 s of updates `shift_phase() == -1` and `off_r == 0`; a second change mid-shift ends on the wheel too; during the shift `off_l == 0`.
- [ ] **Step 2:** Run the suite; expect FAIL.
- [ ] **Step 3:** Implement. Grip: each hand keeps `grip_*` fixed on the rim while it holds (so it turns with the wheel); when `abs(angle_difference(world angle, home))` exceeds REGRIP_DEG and the other hand is on, it lifts (`off` 0->1->0 over about 0.15 s) and re-grips at home. Shift: the right hand's `off_r` rises to 1, the lever phase runs, back; grip of the right hand resumes at home.
- [ ] **Step 4:** Suite `0 failed`.
- [ ] **Step 5:** Commit `feat: driver motion - two-bone IK, hand grip, gear shift, pedal targets`.

---

### Task 2: Cockpit parts on every car - wheel, pedals, lever, seat

**Files:**
- Modify: `scripts/car/car_model.gd` (`build`, `_build_cabin`, `_build_steering_wheel`, new `_build_pedals`, `_build_lever`)
- Test: `tests/run_tests.gd` (new `test_cockpit_parts`)

**Interfaces:**
- Produces on CarModel: `var pedals: Dictionary` (the `foot_targets` input of Task 1, in car space), `var lever_pivot: Node3D`, `func lever_grip(phase: float, dir: int) -> Vector3` (the knob in car space at that point of a shift), `func set_pedals(throttle: float, brake: float, clutch: float) -> void` (turns the pedal pads), `func wheel_rim_point(angle_deg: float, wheel_deg: float) -> Vector3` (a point on the rim in car space for a hand angle in the wheel's frame at the wheel's turn), `const SHOULDER_L/R`, `const HIP_L/R` (car space).
- The steering wheel is built for every model (cockpit or not). Three pedals in the footwell ahead of the seat (clutch left, brake middle, gas right), a lever right of the seat reachable by the right hand. Seat: two flat boxes (cushion, back) as today, shaped so the figure sits on it.
- [ ] **Step 1: Failing test** `test_cockpit_parts`: `CarModel.new().build(Color.RED, false)` has a steering wheel node; `pedals` has gas/brake/clutch with pressed points lower/further forward than rest; gas.x > brake.x > clutch.x; `lever_grip(0.5, 1)` is right of the seat (x > 0.25) and above the cushion; `wheel_rim_point(180, 0)` is left of the wheel centre and `wheel_rim_point(180, 90)` lies 0.15 m from the centre; free the models.
- [ ] **Step 2:** Run; FAIL. **Step 3:** Implement. **Step 4:** Suite `0 failed`.
- [ ] **Step 5:** Commit `feat: steering wheel, pedals and gear lever in every car`.

---

### Task 3: DriverFigure - the boxes and their pose

**Files:**
- Create: `scripts/car/driver_figure.gd` (`class_name DriverFigure extends Node3D`)
- Test: `tests/run_tests.gd` (new `test_driver_figure`)

**Interfaces:**
- Consumes: DriverMotion (Task 1), CarModel parts (Task 2) passed in as values (`setup(pedals, shoulders, hips, rim_point: Callable, lever_grip: Callable)` or a reference to the CarModel - no autoloads).
- Produces: `func setup(model: CarModel, with_head: bool) -> DriverFigure`; `func pose(wheel_deg: float, throttle: float, brake: float, clutch: float, gear: int, dt: float) -> void`; `var parts: Dictionary` (name -> MeshInstance3D: torso, head?, upper_arm_l/r, forearm_l/r, hand_l/r, finger segments, thigh_l/r, shin_l/r, foot_l/r); `static func boxes_overlap(a: MeshInstance3D, b: MeshInstance3D) -> bool` (OBB test, for the tests).
- Torso rigid on the seat; arms: shoulder fixed, hand target on the rim (or the lever during a shift, or lifted off the rim by `off` while re-gripping), elbow pole outward-down; legs: hip fixed, foot target from `foot_targets`, knee pole up-forward. Finger segments curl round the rim (fixed curl when holding, open when lifted). Box sizes for an adult of about 1.8 m, gaps at the joints so no boxes overlap.
- [ ] **Step 1: Failing test** `test_driver_figure`: build a model + figure (with head); for a grid of poses (wheel -450..450 in 30 deg steps, throttle/brake/clutch 0/1 combinations, a shift at a few phases) call pose(...) and assert: no pair of figure boxes overlaps (`boxes_overlap`), no box overlaps the seat boxes, hand_l/hand_r centre within 0.06 m of its rim target while holding, feet on their pedal (within 0.05 m) when pressed; without head: no "head" part. Free the nodes.
- [ ] **Step 2:** Run; FAIL. **Step 3:** Implement. **Step 4:** Suite `0 failed`.
- [ ] **Step 5:** Commit `feat: boxy driver figure posed by its motion`.

---

### Task 4: The driver in the game

**Files:**
- Modify: `scripts/car/car_model.gd` (build the figure: head only when not the own cockpit view; `func drive(wheel_deg: float, throttle: float, brake: float, clutch: float, gear: int, dt: float) -> void` -> wheel turn, pedals, lever, figure pose; `set_steering_wheel_deg` stays for callers that only turn the wheel)
- Modify: `scripts/race/race.gd` (~1243-1270: own car and rivals call `drive(...)`; own wheel angle as today, `car.input` throttle/brake, `car.drivetrain.clutch`, `car.drivetrain.gear` (reverse counts as a change too); rivals: `rv.car.steer_angle`-based wheel turn over the same range, their input, remote rivals clutch 0 and a constant gear), `scripts/race/ghost_car.gd` (steer/throttle/brake from its recorded state; no shifting), `scripts/core/car_photos.gd` and `scripts/ui/menu.gd` showcase (static pose: hands on the wheel)
- Test: a screenshot check (temporary scene or an existing race start path run with `--rendering-driver vulkan --xr-mode off`) from SEAT_EYE and from outside, saved to C:\Users\johan\AppData\Local\Temp\claude\s\076104173249\scratchpad\driver_cockpit.png and driver_outside.png, plus `test_driver_in_model` in run_tests (a non-cockpit model has a figure with head; the own-car build without head; drive() twice with a gear change starts a shift).
- [ ] **Step 1:** Failing `test_driver_in_model`. **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** Suite `0 failed`; screenshots taken and described: hands on the wheel, feet in the footwell, nothing covering the dashboard in the cockpit view.
- [ ] **Step 5:** Commit `feat: the driver drives - every car, cockpit without head`.

---

### Task 5: Docs

- [ ] Header comments of car_model.gd (the driver, pedals, lever) and driver_figure.gd / driver_motion.gd; suite once more; commit `docs: describe the driver figure`.
