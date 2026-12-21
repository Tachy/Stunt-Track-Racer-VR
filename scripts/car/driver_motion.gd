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
## A holding hand keeps its grip fixed and so turns with the wheel, but never
## further than REGRIP_DEG from home: when it may not let go yet (the other
## hand is off), the rim slides through it. A hand that lets go rises off the
## rim and glides back to its home side while it is up (off 0 -> 1 -> 0).
##
## Shift: the right hand reaches the lever in the first SHIFT_REACH of the
## shift phase, the lever moves out and back in the middle (lever_push) and
## the hand returns in the last SHIFT_REACH. A gear change during a shift is
## queued (the lever is pushed again from the middle) or, when the hand is
## already on its way back, turns it round where it is.

## How far (deg) a hand turns with the wheel before it grips again at home.
const REGRIP_DEG := 90.0
## Whole gear shift: hand to the lever, lever moved, hand back on the wheel (s).
const SHIFT_TIME := 0.35
## One re-grip: off the rim, to the home side, back on (s).
const REGRIP_TIME := 0.15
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
## +-REGRIP_DEG): world_deg(grip, wheel) == home + dev (mod 360).
var dev_l := 0.0
var dev_r := 0.0

var _started := false
var _gear := 0
var _wheel := 0.0
# Re-grip timers (-1: holding) and the deviation at the moment of letting go.
var _lift_l := -1.0
var _lift_r := -1.0
var _lift_dev_l := 0.0
var _lift_dev_r := 0.0
# Shift: elapsed time (-1: none), direction, a queued direction (0: none),
# waiting for the left hand to land, the right hand's lift and deviation at
# the start (blended out while it reaches for the lever).
var _shift_t := -1.0
var _shift_dir := 1
var _shift_next := 0
var _shift_wait := false
var _shift_off0 := 0.0
var _shift_dev0 := 0.0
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
		_set_grips()
		return
	var dw := wheel_deg - _wheel
	_wheel = wheel_deg
	if gear != _gear:
		_on_gear_change(1 if gear > _gear else -1)
		_gear = gear
	# Holding hands turn with the wheel; past REGRIP_DEG the rim slides.
	if _lift_l < 0.0:
		dev_l = clampf(dev_l - dw, -REGRIP_DEG, REGRIP_DEG)
	if _holds_r():
		dev_r = clampf(dev_r - dw, -REGRIP_DEG, REGRIP_DEG)
	_advance_lifts(dt)
	_advance_shift(dt)
	_start_lifts()
	_set_grips()


## -1 when no shift runs, else 0..1 through it (0 while the right hand waits
## for the left one to land). A queued second change sends it back from the
## end of the lever's move to its start (the lever is at rest at both).
func shift_phase() -> float:
	if _shift_wait:
		return 0.0
	return -1.0 if _shift_t < 0.0 else clampf(_shift_t / SHIFT_TIME, 0.0, 1.0)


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


func _set_grips() -> void:
	grip_l = fposmod(HOME_L + dev_l + _wheel, 360.0)
	grip_r = fposmod(HOME_R + dev_r + _wheel, 360.0)


## A gear change. During a shift it is queued while the hand is on its way to
## or at the lever, and turns the hand round where it is on its way back. With
## the left hand off the rim the shift waits until it lands.
func _on_gear_change(dir: int) -> void:
	if _shift_t >= 0.0:
		var p := _shift_t / SHIFT_TIME
		if p <= 1.0 - SHIFT_REACH:
			_shift_next = dir
		else:
			# On the way back: the same reach on the way out (off_r unchanged).
			_shift_t = (1.0 - p) * SHIFT_TIME
			_shift_off0 = 0.0
			_shift_dev0 = 0.0
			_shift_dir = dir
		return
	_shift_dir = dir
	if _lift_l < 0.0:
		_begin_shift()
	else:
		_shift_wait = true


func _begin_shift() -> void:
	_shift_wait = false
	_shift_t = 0.0
	_shift_next = 0
	_shift_off0 = off_r
	_shift_dev0 = dev_r
	_lift_r = -1.0


## Runs the shift: off_r rises from where it was to 1 while the hand's angle
## blends home, the lever moves, the hand comes back on at home.
func _advance_shift(dt: float) -> void:
	if _shift_wait:
		if _lift_l >= 0.0:
			return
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
	if p >= 1.0:
		_shift_t = -1.0
		off_r = 0.0
		dev_r = 0.0
	elif p < SHIFT_REACH:
		var r := p / SHIFT_REACH
		off_r = lerpf(_shift_off0, 1.0, r)
		dev_r = _shift_dev0 * (1.0 - r)
	else:
		off_r = clampf((1.0 - p) / SHIFT_REACH, 0.0, 1.0)
		dev_r = 0.0


## Runs the re-grip lifts: off rises 0 -> 1 -> 0 over REGRIP_TIME while the
## hand glides from where it let go to its home side.
func _advance_lifts(dt: float) -> void:
	if _lift_l >= 0.0:
		_lift_l += dt
		off_l = _lift_off(_lift_l)
		dev_l = _lift_dev_l * (1.0 - smoothstep(0.0, REGRIP_TIME, _lift_l))
		if _lift_l >= REGRIP_TIME:
			_lift_l = -1.0
			off_l = 0.0
			dev_l = 0.0
	if _lift_r >= 0.0:
		_lift_r += dt
		off_r = _lift_off(_lift_r)
		dev_r = _lift_dev_r * (1.0 - smoothstep(0.0, REGRIP_TIME, _lift_r))
		if _lift_r >= REGRIP_TIME:
			_lift_r = -1.0
			off_r = 0.0
			dev_r = 0.0


## Lets a hand go when it has reached REGRIP_DEG from home and the other hand
## holds (none during a shift). When both hands are past half of it, the one
## further round goes already, so the two do not reach the limit together.
func _start_lifts() -> void:
	if _lift_l >= 0.0 or not _holds_r() or _shift_wait:
		return
	var a_l := absf(dev_l)
	var a_r := absf(dev_r)
	var half := REGRIP_DEG * 0.5
	var limit := REGRIP_DEG - 1e-6
	var go_l := a_l >= limit or (a_l > half and a_r > half and a_l >= a_r)
	var go_r := a_r >= limit or (a_l > half and a_r > half and a_r > a_l)
	if go_l and (not go_r or a_l >= a_r):
		_lift_l = 0.0
		_lift_dev_l = dev_l
	elif go_r:
		_lift_r = 0.0
		_lift_dev_r = dev_r


static func _lift_off(t: float) -> float:
	return clampf(1.0 - absf(2.0 * t / REGRIP_TIME - 1.0), 0.0, 1.0)
