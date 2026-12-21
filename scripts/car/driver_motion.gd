class_name DriverMotion
extends RefCounted
## Motion logic of the boxy driver figure: two-bone IK for arms and legs,
## where the hands hold the steering wheel, the right hand's trip to the gear
## lever and the feet's pedal targets. Pure logic, no nodes; the figure reads
## the state each frame and only moves its boxes.
##
## Hand angles: grip_l / grip_r are angles on the rim in the wheel's own frame,
## in degrees, counter-clockwise as seen by the driver: 3 o'clock = 0,
## 12 o'clock = 90, 9 o'clock = 180. The wheel turns clockwise (as seen by the
## driver) by wheel_deg (CarModel: steering_rot.rotation.z = -deg_to_rad(wheel_deg)),
## so a hand's angle in the car (unturned wheel plane) is
##   world = grip - wheel_deg        (see world_deg)
##
## Standard grip: within -GRIP_RANGE_DEG..+GRIP_RANGE_DEG of wheel angle both
## hands hold the rim at HOME_L / HOME_R of the wheel's own frame and turn with
## it; they never re-grip there. The hand the turn carries down past the
## bottom opens into the thumb grip (thumb_l / thumb_r, see thumb_grip; also
## beyond the range): thumb over the rim at the spoke root, fingers loose.
## Beyond the range the hands go hand over hand: a holding hand turns with the
## wheel up to REGRIP_DEG from its home side, then lets go and grips again
## there (the other hand holds; never both off). When it may not let go yet
## (the other hand is off) the rim slides through it. Back within
## GRIP_BACK_DEG (a little inside the range, so that a wheel resting on the
## limit does not make the hands flicker between the two), a hand that is not
## in the standard grip re-grips onto it (one at a time); in between, a hand
## in the standard grip keeps it and the other one goes on hand over hand.
##
## Shift: the right hand reaches the lever in the first SHIFT_REACH of the
## shift phase, the lever moves out and back in the middle (lever_push) and
## the hand returns in the last SHIFT_REACH. A gear change during a shift is
## queued (the lever is pushed again from the middle) or, when the hand is
## already on its way back, turns it round where it is. A shift waits until
## the left hand holds (inside the range: in its standard grip) and the right
## one holds within SHIFT_BACK_LOW / _HIGH of home (else it re-grips there
## first). It never waits on a blocked lever point: when the left hand is in
## the way of that re-grip, or after SHIFT_TRIES of them, the hand goes to the
## lever from where it is. The hand comes back onto its standard grip
## (beyond the range: at its home side; far round, short of it, then it
## re-grips onto it); it takes the rim where it comes down, even if that
## point has moved on.

## Wheel angle (deg, either way) within which the hands keep the standard
## grip; no hand gets farther than this from its home side.
const GRIP_RANGE_DEG := 135.0
## Hysteresis: out of the standard grip, the hands take it again only once the
## wheel is back within this (deg).
const GRIP_BACK_DEG := 128.0
## Out of the standard grip: how far (deg) a holding hand turns with the wheel
## from its home side before it grips again there (or the rim slides).
const REGRIP_DEG := 90.0
## A hand carried down round the bottom (see thumb_grip) starts opening into
## the thumb grip this far (deg) from its home side ..
const THUMB_FROM_DEG := 75.0
## .. fully open from here on.
const THUMB_FULL_DEG := 115.0
## Whole gear shift: hand to the lever, lever moved, hand back on the wheel (s).
const SHIFT_TIME := 0.35
## One re-grip: off the rim, to its new place, back on (s), for a glide of up
## to REGRIP_GLIDE_DEG; longer glides take proportionally longer.
const REGRIP_TIME := 0.15
const REGRIP_GLIDE_DEG := 100.0
## How fast the hand's rim angle follows its target while it is at the lever
## (deg/s, on top of the wheel's own turn).
const SHIFT_GLIDE := 1100.0
## The hand glides along the rim during a shift only while off_r is past
## x, at full speed from y.
const SHIFT_GLIDE_OFF := Vector2(0.4, 0.7)
## A re-gripping hand's glide keeps this far (deg) from the other hand when
## it can (see _glide_stop).
const PASS_DEG := 60.0
## A shift brings the right hand back at most this far (deg) below / above
## its home side (from the lever it cannot come round the rim further).
const SHIFT_BACK_LOW := 60.0
const SHIFT_BACK_HIGH := 45.0
## Where a re-gripping hand lands: at its home side, on its standard grip, or
## just short of the other hand (on the way to its standard grip).
const LAND_HOME := 0
const LAND_STD := 1
const LAND_BESIDE := 2
## .. or at a given point (the right hand before a shift, _right_far_round).
const LAND_AT := 3
## A waiting shift lets the right hand re-grip within reach of the lever at
## most this often; then it goes to the lever from where it is.
const SHIFT_TRIES := 2
## A hand this close (deg) to its standard grip inside the range takes it
## without re-gripping.
const SNAP_DEG := 0.5
## Home angles (wheel frame, wheel straight): a little above 9 and 3 o'clock
## (left about 9:30, right about 2:30).
const HOME_L := 165.0
const HOME_R := 15.0
## Share of the shift spent going to the lever (and the same coming back).
const SHIFT_REACH := 0.25
## A clutch value this small already moves the left foot fully onto the pedal.
const CLUTCH_ON := 0.1
## Time the right foot takes from the accelerator to the brake or back (s).
const FOOT_MOVE_TIME := 0.12
## How high the right foot lifts on its way across (m, car up = +y).
const FOOT_LIFT := 0.04

## Each hand's angle on the rim in the wheel's own frame (deg, 0..360).
var grip_l := HOME_L
var grip_r := HOME_R
## 0: hand on the wheel .. 1: fully away (re-grip lift, or at the lever).
var off_l := 0.0
var off_r := 0.0
## Each hand's world angle minus its home angle, unwrapped (deg, within
## +-GRIP_RANGE_DEG): world_deg(grip, wheel) == home + dev (mod 360). In the
## standard grip dev == -wheel.
var dev_l := 0.0
var dev_r := 0.0
## Thumb grip (from dev, see thumb_grip): 0 closed hand .. 1 thumb over the
## rim, fingers loose (the rim may slide through).
var thumb_l := 0.0
var thumb_r := 0.0

var _started := false
var _gear := 0
var _wheel := 0.0
# Each hand in the standard grip (inside the range, dev == -wheel).
var _std_l := true
var _std_r := true
# Re-grip timers (-1: holding), their length, where the hand lands (LAND_*;
# beside: its offset from the other hand then), and at the moment of letting
# go its offset from the landing point.
var _lift_l := -1.0
var _lift_r := -1.0
var _lift_time_l := REGRIP_TIME
var _lift_time_r := REGRIP_TIME
var _lift_mode_l := LAND_HOME
var _lift_mode_r := LAND_HOME
var _lift_beside_l := 0.0
var _lift_beside_r := 0.0
var _lift_dev_l := 0.0
var _lift_dev_r := 0.0
# Shift: elapsed time (-1: none), direction, a queued direction (0: none),
# waiting for the hands (see _shift_ready), the right hand's lift at the start.
var _shift_t := -1.0
var _shift_dir := 1
var _shift_next := 0
var _shift_wait := false
var _shift_off0 := 0.0
# Re-grips of the right hand within reach of the lever while the shift waits.
var _shift_tries := 0
# Right foot: 0 on the accelerator .. 1 on the brake (-1: not placed yet).
var _foot_side := -1.0


## A hand's angle in the car (unturned wheel plane), deg 0..360, from its grip
## angle in the wheel frame and the wheel angle.
static func world_deg(grip: float, wheel_deg: float) -> float:
	return fposmod(grip - wheel_deg, 360.0)


## Two-bone IK. Returns [mid, end]: end is the target if it can be reached,
## else the point on the line from root towards it at len_a + len_b - 1 mm
## (or at |len_a - len_b| + 1 mm when it is too close). mid (elbow / knee)
## lies on the side of pole. pole is a POINT, not a direction: callers pass
## root + direction (e.g. shoulder + out-and-down). Bone lengths are kept.
static func two_bone(root: Vector3, target: Vector3, len_a: float, len_b: float, pole: Vector3) -> Array:
	var d := target - root
	var dist := d.length()
	var axis := d / dist if dist > 1e-6 else (pole - root).normalized()
	if axis == Vector3.ZERO:
		axis = Vector3.FORWARD
	var reach := clampf(dist, absf(len_a - len_b) + 0.001, len_a + len_b - 0.001)
	var end := target if is_equal_approx(reach, dist) else root + axis * reach
	# Distance of the mid point's foot along the axis, and its height off it.
	var x := (len_a * len_a - len_b * len_b + reach * reach) / (2.0 * reach)
	var h := sqrt(maxf(len_a * len_a - x * x, 0.0))
	var p := pole - root
	var side := p - axis * p.dot(axis)
	if side.length() < 1e-6:
		side = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT)
	var mid := root + axis * x + side.normalized() * h
	return [mid, end]


## The lever's push at a shift phase: 0 at rest .. 1 fully pushed (multiply
## by shift_dir() for up / down). At rest while the hand reaches for the lever
## and comes back (phase <= SHIFT_REACH, >= 1 - SHIFT_REACH) and with no shift.
static func lever_push(phase: float) -> float:
	var u := (phase - SHIFT_REACH) / (1.0 - 2.0 * SHIFT_REACH)
	if u <= 0.0 or u >= 1.0:
		return 0.0
	return sin(PI * u)


## Advances grip and shift state by dt. wheel_deg: steering wheel angle,
## unwrapped (positive = clockwise as seen by the driver); gear: current gear.
## A gear different from the last call starts a shift (up if higher). The
## first call only places the hands at home and records the gear.
func update(wheel_deg: float, gear: int, dt: float) -> void:
	if not _started:
		_started = true
		_gear = gear
		_wheel = wheel_deg
		_std_l = absf(wheel_deg) <= GRIP_RANGE_DEG
		_std_r = _std_l
		dev_l = -wheel_deg if _std_l else 0.0
		dev_r = dev_l
		_set_grips()
		return
	var dw := wheel_deg - _wheel
	_wheel = wheel_deg
	if gear != _gear:
		_on_gear_change(1 if gear > _gear else -1)
		_gear = gear
	if _lift_l < 0.0:
		var h := _hold(dev_l, _std_l, dw)
		dev_l = h[0]
		_std_l = h[1]
	if _holds_r():
		var h := _hold(dev_r, _std_r, dw)
		dev_r = h[0]
		_std_r = h[1]
	_advance_lifts(dt)
	_advance_shift(dt, dw)
	_start_lifts()
	_set_grips()


## The thumb grip of hand side (0 left, 1 right) at its deviation dev from
## home: a hand carried down round the bottom (the right one clockwise, the
## left one counter-clockwise as the driver sees it) opens from
## THUMB_FROM_DEG to THUMB_FULL_DEG. In the standard grip dev == -wheel.
static func thumb_grip(side: int, dev: float) -> float:
	var down := -dev if side == 1 else dev
	return smoothstep(THUMB_FROM_DEG, THUMB_FULL_DEG, down)


## -1 when no shift runs, else 0..1 through it (0 while the right hand waits
## for the left one to land). A queued second change sends it back from the
## end of the lever's move to its start (the lever is at rest at both).
func shift_phase() -> float:
	if _shift_wait:
		return 0.0
	return -1.0 if _shift_t < 0.0 else clampf(_shift_t / SHIFT_TIME, 0.0, 1.0)


## True while a shift waits for the left hand (the right one may then still
## re-grip on the rim; it is not on its way to the lever).
func shift_waiting() -> bool:
	return _shift_wait


## Direction of the current (or last) shift: +1 up, -1 down.
func shift_dir() -> int:
	return _shift_dir


## Foot targets {"right", "left"} from the pedal values (0..1) and the pedals'
## rest / pressed points {"gas": [rest, pressed], "brake": [...],
## "clutch": [...], "left_rest": Vector3}. The right foot is on the pedal that
## is pressed more (gas when equal); the left foot is on the clutch when it is
## pressed, else beside it at left_rest (it slides over in the first CLUTCH_ON).
static func foot_targets(throttle: float, brake: float, clutch: float, pedals: Dictionary) -> Dictionary:
	var right := _gas_point(throttle, pedals) if brake <= throttle else _brake_point(brake, pedals)
	return {"right": right, "left": _left_foot(clutch, pedals)}


## Like foot_targets, but the right foot moves across between accelerator and
## brake over FOOT_MOVE_TIME, lifting FOOT_LIFT on the way. The first call
## places it at once.
func update_feet(throttle: float, brake: float, clutch: float, dt: float, pedals: Dictionary) -> Dictionary:
	var goal := 1.0 if brake > throttle else 0.0
	if _foot_side < 0.0:
		_foot_side = goal
	else:
		_foot_side = move_toward(_foot_side, goal, dt / FOOT_MOVE_TIME)
	var s := smoothstep(0.0, 1.0, _foot_side)
	var right := _gas_point(throttle, pedals).lerp(_brake_point(brake, pedals), s)
	right += Vector3.UP * FOOT_LIFT * sin(PI * _foot_side)
	return {"right": right, "left": _left_foot(clutch, pedals)}


static func _gas_point(throttle: float, pedals: Dictionary) -> Vector3:
	return (pedals["gas"][0] as Vector3).lerp(pedals["gas"][1], clampf(throttle, 0.0, 1.0))


static func _brake_point(brake: float, pedals: Dictionary) -> Vector3:
	return (pedals["brake"][0] as Vector3).lerp(pedals["brake"][1], clampf(brake, 0.0, 1.0))


static func _left_foot(clutch: float, pedals: Dictionary) -> Vector3:
	var on_clutch := (pedals["clutch"][0] as Vector3).lerp(pedals["clutch"][1], clampf(clutch, 0.0, 1.0))
	return (pedals["left_rest"] as Vector3).lerp(on_clutch, clampf(clutch / CLUTCH_ON, 0.0, 1.0))


func _holds_r() -> bool:
	return _lift_r < 0.0 and _shift_t < 0.0


## A holding hand after the wheel turned by dw: returns [dev, std]. In the
## standard grip inside the range it turns with the wheel; otherwise it turns
## with it up to REGRIP_DEG from home, past that the rim slides through
## it. Reaching its standard grip within GRIP_BACK_DEG it takes it.
func _hold(dev: float, std: bool, dw: float) -> Array:
	if std and absf(_wheel) <= GRIP_RANGE_DEG:
		return [-_wheel, true]
	# After a jump of the wheel by more than half a turn the hand is at the
	# same place on the turned wheel, a full turn round (only then: a hand far
	# round may well be more than half a turn from where it would be carried).
	var want := wrapf(dev - dw, -180.0, 180.0) if absf(dw) > 180.0 else dev - dw
	var held := clampf(want, minf(-REGRIP_DEG, dev), maxf(REGRIP_DEG, dev))
	if _back_inside() and absf(held + _wheel) < SNAP_DEG:
		return [-_wheel, true]
	return [held, false]


## The wheel is back within GRIP_BACK_DEG: hands out of the standard grip
## take it again (a re-grip). Between that and GRIP_RANGE_DEG a hand in the
## standard grip keeps it, the other one goes on hand over hand.
func _back_inside() -> bool:
	return absf(_wheel) <= GRIP_BACK_DEG


## Where hand side's re-grip lands (dev) for a LAND_* mode: at its home side,
## on its standard grip (as near as the range allows) or beside (offset) the
## other hand.
func _lift_target(side: int, mode: int, beside: float) -> float:
	if mode == LAND_STD:
		return clampf(-_wheel, -GRIP_RANGE_DEG, GRIP_RANGE_DEG)
	if mode == LAND_BESIDE:
		return clampf((dev_r if side == 0 else dev_l) + beside, -GRIP_RANGE_DEG, GRIP_RANGE_DEG)
	if mode == LAND_AT:
		return beside
	return 0.0


## Lets hand side go to re-grip, landing by mode (LAND_*; beside: the offset
## from the other hand for LAND_BESIDE, the point for LAND_AT).
func _let_go(side: int, mode: int, beside := 0.0) -> void:
	var dev := dev_l if side == 0 else dev_r
	var target := _lift_target(side, mode, beside)
	var time := REGRIP_TIME * maxf(1.0, absf(dev - target) / REGRIP_GLIDE_DEG)
	if side == 0:
		_lift_l = 0.0
		_lift_time_l = time
		_lift_mode_l = mode
		_lift_beside_l = beside
		_lift_dev_l = dev - target
		_std_l = false
	else:
		_lift_r = 0.0
		_lift_time_r = time
		_lift_mode_r = mode
		_lift_beside_r = beside
		_lift_dev_r = dev - target
		_std_r = false


func _set_grips() -> void:
	grip_l = fposmod(HOME_L + dev_l + _wheel, 360.0)
	grip_r = fposmod(HOME_R + dev_r + _wheel, 360.0)
	thumb_l = thumb_grip(0, dev_l)
	thumb_r = thumb_grip(1, dev_r)


## A gear change. During a shift it is queued while the hand is on its way to
## or at the lever, and turns the hand round where it is on its way back. With
## the left hand off the rim (or, inside the range, not in its standard grip)
## the shift waits until it holds there.
func _on_gear_change(dir: int) -> void:
	if _shift_t >= 0.0:
		var p := _shift_t / SHIFT_TIME
		if p <= 1.0 - SHIFT_REACH:
			_shift_next = dir
		else:
			# On the way back: the same reach on the way out (off_r unchanged).
			_shift_t = (1.0 - p) * SHIFT_TIME
			_shift_off0 = 0.0
			_shift_dir = dir
		return
	_shift_dir = dir
	if _shift_ready():
		_begin_shift()
	elif not _shift_wait:
		_shift_wait = true
		_shift_tries = 0


## A shift can start: the left hand holds (inside the range in its standard
## grip) and the right one holds within reach of the lever.
func _shift_ready() -> bool:
	return _lift_l < 0.0 and _lift_r < 0.0 and not _left_off_standard() and not _right_far_round()


## True while the right hand is too far round for the way to the lever (it
## would cross the rim or the leg): past SHIFT_BACK_LOW / _HIGH from home. A
## shift lets it re-grip there first.
func _right_far_round() -> bool:
	return dev_r < -SHIFT_BACK_LOW - 1e-6 or dev_r > SHIFT_BACK_HIGH + 1e-6


## True inside the range while the left hand is not in its standard grip: a
## shift waits for it to re-grip there (the right hand comes back to its
## standard grip, which the left one may be near).
func _left_off_standard() -> bool:
	return _back_inside() and not _std_l


func _begin_shift() -> void:
	_shift_wait = false
	_shift_t = 0.0
	_shift_next = 0
	_shift_off0 = off_r
	_lift_r = -1.0
	_std_r = false


## Runs the shift: off_r rises from where it was to 1, the lever moves, the
## hand comes back on. Meanwhile its rim angle glides to its standard grip
## (inside the range; beyond it to its home side), at SHIFT_GLIDE on top of
## the wheel's turn dw.
func _advance_shift(dt: float, dw: float) -> void:
	if _shift_wait:
		if _shift_ready():
			_begin_shift()
		return
	if _shift_t < 0.0:
		return
	_shift_t += dt
	var p := _shift_t / SHIFT_TIME
	if _shift_next != 0 and p >= 1.0 - SHIFT_REACH:
		# Lever back at rest, hand still on it: push it again.
		_shift_dir = _shift_next
		_shift_next = 0
		p = SHIFT_REACH + (p - (1.0 - SHIFT_REACH))
		_shift_t = p * SHIFT_TIME
	# Back onto the standard grip inside the range as far as it lies within
	# SHIFT_BACK_LOW / _HIGH of home (the way from the lever; a re-grip does
	# the rest), else onto its home side (clear of the left hand).
	var inside := absf(_wheel) <= GRIP_RANGE_DEG
	var target := clampf(-_wheel, -SHIFT_BACK_LOW, SHIFT_BACK_HIGH) if inside else 0.0
	target = _clear_of_other(1, target, PASS_DEG)
	if p >= 1.0:
		# Back on the rim where it is (the target may have moved on while the
		# hand came down; a re-grip does the rest).
		_shift_t = -1.0
		off_r = 0.0
		_std_r = inside and absf(dev_r + _wheel) < SNAP_DEG
		if _std_r:
			dev_r = -_wheel
		return
	if p < SHIFT_REACH:
		off_r = lerpf(_shift_off0, 1.0, p / SHIFT_REACH)
	else:
		off_r = clampf((1.0 - p) / SHIFT_REACH, 0.0, 1.0)
	# Along the rim (beyond following its landing point as the wheel turns)
	# only once well off it: open fingers would brush it.
	var free := smoothstep(SHIFT_GLIDE_OFF.x, SHIFT_GLIDE_OFF.y, off_r)
	dev_r = move_toward(dev_r, target, SHIFT_GLIDE * dt * free + absf(dw))


## Runs the re-grip lifts: off rises 0 -> 1 -> 0 over the lift's time while
## the hand glides from where it let go to its landing point (which moves
## with the wheel when it is the standard grip).
func _advance_lifts(dt: float) -> void:
	if _lift_l >= 0.0:
		_guard_lift(0)
		_lift_l += dt
		var r := _advance_lift(0, _lift_l, _lift_time_l, _lift_mode_l, _lift_beside_l, _lift_dev_l)
		dev_l = r[0]
		off_l = r[1]
		if _lift_l >= _lift_time_l:
			_lift_l = -1.0
			_std_l = r[2]
	if _lift_r >= 0.0 and not _guard_lift(1):
		_lift_r += dt
		var r := _advance_lift(1, _lift_r, _lift_time_r, _lift_mode_r, _lift_beside_r, _lift_dev_r)
		dev_r = r[0]
		off_r = r[1]
		if _lift_r >= _lift_time_r:
			_lift_r = -1.0
			_std_r = r[2]


## Keeps a lift of hand side from landing on the other, holding hand (after a
## jump of the wheel it may have slid next to the landing point): the hand
## then lands PASS_DEG from it (LAND_BESIDE), its glide re-based so that it
## goes on from where it is. The right hand's re-grip before a shift
## (LAND_AT) is not re-based (beside the left hand it would land out of reach
## of the lever again): the shift starts, the hand goes on up to the lever.
## Returns true when it started the shift (the lift is over).
func _guard_lift(side: int) -> bool:
	var mode := _lift_mode_l if side == 0 else _lift_mode_r
	if mode == LAND_BESIDE or not (_holds_r() if side == 0 else _lift_l < 0.0):
		return false
	var target := _lift_target(side, mode, _lift_beside_l if side == 0 else _lift_beside_r)
	var other := dev_r if side == 0 else dev_l
	var dev := dev_l if side == 0 else dev_r
	var best := _clear_of_other(side, target, PASS_DEG * 0.75)
	if best == target:
		return false
	if side == 1 and mode == LAND_AT and _shift_wait and not _left_off_standard():
		_begin_shift()
		return true
	var t := _lift_l if side == 0 else _lift_r
	var time := _lift_time_l if side == 0 else _lift_time_r
	var rest := maxf(1.0 - smoothstep(0.0, time, t), 0.05)
	if side == 0:
		_lift_mode_l = LAND_BESIDE
		_lift_beside_l = best - other
		_lift_dev_l = (dev - best) / rest
	else:
		_lift_mode_r = LAND_BESIDE
		_lift_beside_r = best - other
		_lift_dev_r = (dev - best) / rest
	return false


## target (dev of hand side), or if that is within near (deg) of the other
## hand, the nearest point PASS_DEG from it either side (within the range of
## dev; target if there is none).
func _clear_of_other(side: int, target: float, near: float) -> float:
	var other := dev_r if side == 0 else dev_l
	var home_gap := HOME_L - HOME_R if side == 0 else HOME_R - HOME_L
	# The point's angle on the rim from the other hand's.
	var sep := wrapf(target + home_gap - other, -180.0, 180.0)
	if absf(sep) >= near:
		return target
	var away := signf(sep) if sep != 0.0 else 1.0
	var best := target
	for cand: float in [target + away * (PASS_DEG - absf(sep)), target - away * (PASS_DEG + absf(sep))]:
		if absf(cand) <= GRIP_RANGE_DEG and (best == target or absf(cand - target) < absf(best - target)):
			best = cand
	return best


## One lift at time t of time: [dev, off, lands in the standard grip].
## offset: where it let go, from its landing point at that moment.
func _advance_lift(side: int, t: float, time: float, mode: int, beside: float, offset: float) -> Array:
	var target := _lift_target(side, mode, beside)
	if t >= time:
		var land := mode == LAND_STD and absf(_wheel) <= GRIP_RANGE_DEG
		return [-_wheel if land else target, 0.0, land]
	var s := smoothstep(0.0, time, t)
	# Never away from the landing point (it moves with the wheel).
	var cur := dev_l if side == 0 else dev_r
	var dev := clampf(target + offset * (1.0 - s), minf(cur, target), maxf(cur, target))
	dev = clampf(dev, -GRIP_RANGE_DEG, GRIP_RANGE_DEG)
	return [dev, _lift_off(t / time), false]


## Where the left (left = true) or right hand's glide to target (dev; its
## standard grip -wheel by default) would first come within PASS_DEG of the
## other hand: the dev to stop at, or INF if the way is free. The other hand
## holds; for the standard grip it turns with the wheel like the landing
## point, so only their offsets count. The hands meet where
## dev_l - dev_r == -(HOME_L - HOME_R) (mod 360).
func _glide_stop(left: bool, target := NAN) -> float:
	if is_nan(target):
		target = -_wheel
	var from := dev_l if left else dev_r
	var other := dev_r if left else dev_l
	var meet := other - (HOME_L - HOME_R) if left else other + (HOME_L - HOME_R)
	var dir := signf(target - from)
	var best := INF
	for k in [-360.0, 0.0, 360.0]:
		var m: float = meet + k
		# Ahead of the hand (or already too close) and before the target's far side.
		var ahead := (m - from) * dir
		if ahead > -PASS_DEG and ahead < absf(target - from) + PASS_DEG:
			var stop := m - dir * PASS_DEG
			if best == INF or absf(stop - from) < absf(best - from):
				best = stop
	return best


## Lets a hand go to re-grip, while the other one holds (none during a shift).
## Inside the range: a hand not in its standard grip, the one farther from it
## first. Beyond it: a hand that has reached REGRIP_DEG from home grips
## again at its home side; when both hands are past half of it, the one
## further round goes already, so the two do not reach the limit together.
## A hand whose glide would pass the other hand waits for that one if its way
## is free (see _glide_stop; inside the range a hand may also stop short of
## the other one, LAND_BESIDE).
func _start_lifts() -> void:
	if _lift_l >= 0.0 or not _holds_r():
		return
	# A waiting shift lets the hands re-grip onto their standard grips (the
	# left one first), then the right one within reach of the lever (see
	# _right_far_round; at most SHIFT_TRIES times, then the shift starts).
	if _shift_wait:
		if not _left_off_standard():
			if _right_far_round():
				if _shift_tries >= SHIFT_TRIES:
					_begin_shift()
				else:
					_shift_tries += 1
					_let_go(1, LAND_AT, clampf(dev_r, -SHIFT_BACK_LOW, SHIFT_BACK_HIGH))
			return
		# Only the left hand onto its standard grip (the right one is going
		# to the lever): straight there if its way is free, else beside the
		# right hand.
		var stop_l := _glide_stop(true)
		if stop_l == INF:
			_let_go(0, LAND_STD)
			return
		if _try_beside(true, stop_l):
			return
	if _back_inside():
		var d_l := -1.0 if _std_l else absf(dev_l + _wheel)
		var d_r := -1.0 if _std_r else absf(dev_r + _wheel)
		if d_l < 0.0 and d_r < 0.0:
			return
		var go_l := d_l >= d_r
		if d_l >= 0.0 and d_r >= 0.0:
			# Not through the other hand: the other one first if its way is
			# free, else as far as the way is free (then the other one).
			var stop := _glide_stop(go_l)
			if stop != INF:
				var stop2 := _glide_stop(not go_l)
				if stop2 == INF:
					go_l = not go_l
				elif _try_beside(go_l, stop) or _try_beside(not go_l, stop2):
					return
		_let_go(0 if go_l else 1, LAND_STD)
		return
	# (Between GRIP_BACK_DEG and GRIP_RANGE_DEG a hand in the standard grip
	# keeps it.)
	var a_l := -1.0 if _std_l else absf(dev_l)
	var a_r := -1.0 if _std_r else absf(dev_r)
	var half := REGRIP_DEG * 0.5
	var limit := REGRIP_DEG - 1e-6
	var go_l := a_l >= limit or (a_l > half and a_r > half and a_l >= a_r)
	var go_r := a_r >= limit or (a_l > half and a_r > half and a_r > a_l)
	if not go_l and not go_r:
		return
	var first_l := go_l and (not go_r or a_l >= a_r)
	# The other one first if only its way home is free of the first's hand.
	if not (_std_r if first_l else _std_l) and _glide_stop(first_l, 0.0) != INF and _glide_stop(not first_l, 0.0) == INF:
		first_l = not first_l
	_let_go(0 if first_l else 1, LAND_HOME)


## Lets the left (left = true) or right hand re-grip at stop, short of the
## other hand, if that gets it at least SNAP_DEG * 10 nearer its standard grip.
func _try_beside(left: bool, stop: float) -> bool:
	var from := dev_l if left else dev_r
	var stop_c := clampf(stop, -GRIP_RANGE_DEG, GRIP_RANGE_DEG)
	if absf(stop_c - from) < SNAP_DEG * 10.0 or absf(-_wheel - stop_c) >= absf(-_wheel - from):
		return false
	_let_go(0 if left else 1, LAND_BESIDE, stop_c - (dev_r if left else dev_l))
	return true


## A lift's off at u (0 letting go .. 1 back on).
static func _lift_off(u: float) -> float:
	return clampf(1.0 - absf(2.0 * u - 1.0), 0.0, 1.0)
