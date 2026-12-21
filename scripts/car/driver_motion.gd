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
## A holding hand keeps its grip fixed and so turns with the wheel. A hand that
## lets go keeps its world angle (it stays where it was in the car), rises off
## the rim, switches to its home side at the top and comes down there.

## How far (deg) a hand turns with the wheel before it grips again at home.
const REGRIP_DEG := 90.0
## Whole gear shift: hand to the lever, lever moved, hand back on the wheel (s).
const SHIFT_TIME := 0.35
## One re-grip: off the rim, to the home side, back on (s).
const REGRIP_TIME := 0.15
## Home angles (wheel frame, wheel straight): left 9 o'clock, right 3 o'clock.
const HOME_L := 180.0
const HOME_R := 0.0
## Share of the shift spent going to the lever (and the same coming back).
const SHIFT_REACH := 0.25
## A clutch value this small already moves the left foot fully onto the pedal.
const CLUTCH_ON := 0.1

## Each hand's angle on the rim in the wheel's own frame (deg, 0..360).
var grip_l := HOME_L
var grip_r := HOME_R
## 0: hand on the wheel .. 1: fully away (re-grip lift, or at the lever).
var off_l := 0.0
var off_r := 0.0

var _started := false
var _gear := 0
# Re-grip timers (-1: holding) and the world angle a lifted hand hovers at.
var _lift_l := -1.0
var _lift_r := -1.0
var _hover_l := 0.0
var _hover_r := 0.0
# Shift: elapsed time (-1: none), direction, right hand's lift at the start.
var _shift_t := -1.0
var _shift_dir := 1
var _shift_off0 := 0.0


## A hand's angle in the car (unturned wheel plane), deg 0..360, from its grip
## angle in the wheel frame and the wheel angle.
static func world_deg(grip: float, wheel_deg: float) -> float:
	return fposmod(grip - wheel_deg, 360.0)


## Two-bone IK. Returns [mid, end]: end is the target if it can be reached,
## else the point on the line from root towards it at len_a + len_b - 1 mm
## (or at |len_a - len_b| + 1 mm when it is too close). mid (elbow / knee)
## lies on the side of the point pole. Bone lengths are always kept.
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


## Advances grip and shift state by dt. wheel_deg: steering wheel angle
## (positive = clockwise as seen by the driver); gear: current gear. A gear
## different from the last call starts a shift (up if higher). The first call
## only places the hands at home and records the gear.
func update(wheel_deg: float, gear: int, dt: float) -> void:
	if not _started:
		_started = true
		_gear = gear
		grip_l = fposmod(HOME_L + wheel_deg, 360.0)
		grip_r = fposmod(HOME_R + wheel_deg, 360.0)
		return
	if gear != _gear:
		_start_shift(1 if gear > _gear else -1)
		_gear = gear
	if _shift_t >= 0.0:
		_shift_t += dt
		if _shift_t >= SHIFT_TIME:
			_shift_t = -1.0
			off_r = 0.0
			grip_r = fposmod(HOME_R + wheel_deg, 360.0)
		else:
			var p := _shift_t / SHIFT_TIME
			var reach := clampf(minf(p, 1.0 - p) / SHIFT_REACH, 0.0, 1.0)
			off_r = maxf(reach, _shift_off0 * clampf(1.0 - p / SHIFT_REACH, 0.0, 1.0))
			grip_r = fposmod(HOME_R + wheel_deg, 360.0)
	_advance_lifts(wheel_deg, dt)
	_start_lifts(wheel_deg)


## -1 when no shift runs, else 0..1 through it.
func shift_phase() -> float:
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
	var right: Vector3
	if brake > throttle:
		right = (pedals["brake"][0] as Vector3).lerp(pedals["brake"][1], clampf(brake, 0.0, 1.0))
	else:
		right = (pedals["gas"][0] as Vector3).lerp(pedals["gas"][1], clampf(throttle, 0.0, 1.0))
	var on_clutch := (pedals["clutch"][0] as Vector3).lerp(pedals["clutch"][1], clampf(clutch, 0.0, 1.0))
	var left := (pedals["left_rest"] as Vector3).lerp(on_clutch, clampf(clutch / CLUTCH_ON, 0.0, 1.0))
	return {"right": right, "left": left}


func _start_shift(dir: int) -> void:
	_shift_dir = dir
	if _shift_t >= 0.0:
		# Already at (or going to) the lever: stay there and move it again.
		_shift_t = minf(_shift_t, SHIFT_REACH * SHIFT_TIME)
		return
	_shift_t = 0.0
	_shift_off0 = off_r
	_lift_r = -1.0
	if _lift_l >= 0.0:
		# The left hand must hold alone: it drops onto the rim where it is.
		_lift_l = -1.0
		off_l = 0.0


## Runs the re-grip lifts: off rises 0 -> 1 -> 0 over REGRIP_TIME. Going up the
## hand hovers where it let go; from the top on it is over its home side.
func _advance_lifts(wheel_deg: float, dt: float) -> void:
	if _lift_l >= 0.0:
		_lift_l += dt
		if _lift_l >= REGRIP_TIME * 0.5:
			_hover_l = HOME_L
		grip_l = fposmod(_hover_l + wheel_deg, 360.0)
		off_l = _lift_off(_lift_l)
		if _lift_l >= REGRIP_TIME:
			_lift_l = -1.0
			off_l = 0.0
	if _lift_r >= 0.0:
		_lift_r += dt
		if _lift_r >= REGRIP_TIME * 0.5:
			_hover_r = HOME_R
		grip_r = fposmod(_hover_r + wheel_deg, 360.0)
		off_r = _lift_off(_lift_r)
		if _lift_r >= REGRIP_TIME:
			_lift_r = -1.0
			off_r = 0.0


## Lets a hand go when it has turned REGRIP_DEG from home and the other hand
## holds. When both hands are past half of it, the one further round goes
## already, so the two never reach the limit together (the one left waiting
## would be carried past it while the other re-grips).
func _start_lifts(wheel_deg: float) -> void:
	var holding_l := _lift_l < 0.0
	var holding_r := _lift_r < 0.0 and _shift_t < 0.0
	if not (holding_l and holding_r):
		return
	var dev_l := absf(rad_to_deg(angle_difference(deg_to_rad(HOME_L), deg_to_rad(world_deg(grip_l, wheel_deg)))))
	var dev_r := absf(rad_to_deg(angle_difference(deg_to_rad(HOME_R), deg_to_rad(world_deg(grip_r, wheel_deg)))))
	var half := REGRIP_DEG * 0.5
	var go_l := dev_l > REGRIP_DEG or (dev_l > half and dev_r > half and dev_l >= dev_r)
	var go_r := dev_r > REGRIP_DEG or (dev_l > half and dev_r > half and dev_r > dev_l)
	if go_l and (not go_r or dev_l >= dev_r):
		_lift_l = 0.0
		_hover_l = world_deg(grip_l, wheel_deg)
	elif go_r:
		_lift_r = 0.0
		_hover_r = world_deg(grip_r, wheel_deg)


static func _lift_off(t: float) -> float:
	return clampf(1.0 - absf(2.0 * t / REGRIP_TIME - 1.0), 0.0, 1.0)
