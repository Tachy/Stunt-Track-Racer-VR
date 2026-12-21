class_name DriverFigure
extends Node3D
## The boxy driver: one box per body part (torso, head, upper arm, forearm,
## hand, finger segments, thumb, thigh, shin, foot), built once and posed every
## frame from a DriverMotion. Hands hold the steering wheel rim (the right one
## goes to the gear lever for a shift), feet stand on the pedals, elbows and
## knees come from two-bone IK off the fixed shoulders and hips.
##
## Joints are gaps: every box stops short of its joints, so no two boxes meet
## in any pose. The figure lives in car space as a child of its CarModel
## (identity transform); all parts are its direct children, so a part's
## transform is its pose in car space.
##
## A hand is laid out in its own frame: x across the hand, y out of the grip
## axis (the rim's centre line or the knob's centre) through the palm, z from
## the knuckles towards the wrist. The palm lies on the y side of the axis, the
## fingers curl round its front (-z), the thumb lies on its back (+z).

## Bone lengths (m), an adult of about 1.8 m.
const UPPER_ARM := 0.32
const FOREARM := 0.3
const THIGH := 0.47
const SHIN := 0.45
## Torso: rigid, leaning back like the seat back (CarModel.SEAT_BACK_TILT_DEG,
## top towards +z) and 0.01 m in front of it, from y 0.27 (the thighs start
## below it) to the shoulders' top at y 0.68.
const TORSO_POS := Vector3(0.0, 0.475, 1.118)
const TORSO_SIZE := Vector3(0.36, 0.418, 0.2)
const TORSO_TILT_DEG := 5.0
## Head with visor (the box CarModel drew before the figure), just ahead of
## the leaning torso's top; CarModel.SEAT_EYE sits in it behind the visor.
const HEAD_POS := Vector3(0.0, 0.96, 1.1)
const HEAD_SIZE := Vector3(0.3, 0.3, 0.32)
const VISOR_POS := Vector3(0.0, 0.96, 0.95)
const VISOR_SIZE := Vector3(0.26, 0.1, 0.04)
## Limb boxes: cross section (width, thickness). Their length follows the
## pose: each end stops short of its joint just so far that the box stays on
## its side of the plane halving the joint's bend (or of the torso's face, the
## palm's back, the foot's top), plus JOINT_MARGIN. The meshes are 1 m long
## and scaled along the bone (a transform, no mesh building per frame).
const UPPER_ARM_T := 0.075
const FOREARM_T := 0.062
const THIGH_W := 0.11
const THIGH_T := 0.09
const SHIN_W := 0.09
const SHIN_T := 0.08
const JOINT_MARGIN := 0.006
## Shortest a limb box gets (m).
const MIN_LIMB := 0.05
## Foot box (width, sole thickness, length) and its place on the pedal: the
## sole's middle FOOT_BALL below the ball (the target), 2 mm above the pad face.
const FOOT_SIZE := Vector3(0.1, 0.05, 0.22)
const PAD_HALF := 0.01
const FOOT_BALL := 0.03
## Ankle (the leg's IK target) in the foot frame: above the sole, towards the heel.
const ANKLE := Vector3(0.0, 0.06, 0.07)
## Lean (deg, like the pedals) of the left foot resting on the floor.
const REST_LEAN_DEG := -65.0
## How far a foot rises off the pads (along the sole's normal, m) while it
## moves across between two pedals (or from the floor onto the clutch): soon
## after leaving one, until shortly before landing on the other.
const FOOT_CROSS_LIFT := 0.05
## Fingers and thumbs are not drawn farther than this from the camera (m).
const FINGER_VIEW_RANGE := 12.0
## Pole directions for the IK (added to the joint root, x mirrored for the
## left side). Elbow: out and forward; its y is set per frame, from
## ELBOW_POLE_Y_LOW (down) to ELBOW_POLE_Y_HIGH (up) as the wrist drops from
## ELBOW_WRIST_Y_HIGH to ELBOW_WRIST_Y_LOW (up only when the wrist is low). Knees: up, forward and out (high knees spread
## clear of the hands at the bottom of the rim).
const ELBOW_POLE := Vector3(1.0, 0.0, 0.2)
## Pole with the hand at the lever (x mirrored): the elbow bends back, along
## the side of the torso, not out over the right side wall.
const ELBOW_POLE_LEVER := Vector3(0.5, 0.0, 0.8)
const ELBOW_POLE_Y_LOW := -0.4
const ELBOW_POLE_Y_HIGH := 0.5
const ELBOW_WRIST_Y_HIGH := 0.56
const ELBOW_WRIST_Y_LOW := 0.47
const KNEE_POLE := Vector3(0.8, 1.0, -1.0)
## Hand: palm (width, thickness, length), its front face's distance from the
## knuckles, the finger centre lines (x), finger cross section, the two finger
## segments' joint-to-joint lengths and how far each box stops short of a joint.
const PALM := Vector3(0.085, 0.028, 0.075)
const PALM_GAP := 0.004
const FINGER_X := [-0.033, -0.011, 0.011, 0.033]
const FINGER_T := 0.017
const FINGER_L := [0.0413, 0.0332]
const FINGER_GAP := 0.007
## Largest bend (deg, either way) of a finger at the knuckle: more would put
## the first segment's corner into the palm.
const KNUCKLE_BEND_DEG := 55.0
## On the rim the fingertips point at most this far round it (deg, from its
## outside towards its front): no farther into the wheel, onto the spokes.
const FINGER_WRAP_DEG := 100.0
## Thumb: x of its pivot (beside the palm), the pivot's z (behind the grip
## axis, or behind the rim where it crosses the thumb if that is farther
## back; clear of the rim), length and the gap from the pivot.
const THUMB_X := 0.0525
const THUMB_PIVOT_Z := 0.035
const THUMB_L := 0.045
const THUMB_GAP := 0.01
## In the thumb grip the fingers keep this share of their curl less (loose
## round the rim's back, not closed).
const THUMB_GRIP_OPEN := 0.6
## .. and the thumb sits this much farther behind the grip axis (m).
const THUMB_GRIP_LIFT := 0.01
## The rim tube's radius (CarModel draws it 0.016) and the rim samples
## _thumb_clear looks at (count, either side of the grip in rad).
const RIM_TUBE := 0.016
const THUMB_SCAN_STEPS := 32
const THUMB_SCAN_RAD := 0.6
## The spokes (CarModel: tube radius 0.01, at these angles of the wheel frame).
const SPOKE_R := 0.01
const SPOKE_DEG := [0.0, 180.0, 270.0]
## Grip radius (knuckle line from the grip axis): round the rim, round the knob.
const GRIP_RIM := 0.04
const GRIP_KNOB := 0.06
## The wrist (the arm's IK target) behind the palm.
const WRIST_GAP := 0.03
## Largest turn (deg) of a hand round the rim, away from facing the driver,
## towards its elbow.
const HAND_ROLL_DEG := 60.0
## Largest turn (deg) of a hand round its palm's normal, either way: the rim
## then runs across the palm (more and the fingers reach the rim or a spoke).
const HAND_YAW_DEG := 40.0
## The same limit in the thumb grip: the rim runs more along the hand, the
## thumb lies over it near the grip.
const THUMB_GRIP_YAW_DEG := 15.0
## Rounds of aiming the hand at the elbow (see _pose_arm).
const HAND_AIM_PASSES := 3
## A hand let go of the rim: how far it lifts (out, towards the wrist) when off = 1.
const LIFT := Vector2(0.02, 0.05)
## On the way to the lever the hand arcs this far up and out (m).
const SHIFT_ARC := Vector3(0.14, 0.08, 0.0)
## Share of the arc's sideways part left when the hand leaves from (or comes
## back to) the rim well below the hub (standard grip with the wheel turned).
const SHIFT_ARC_LOW := 0.2

var motion := DriverMotion.new()
## name -> MeshInstance3D, every box of the figure.
var parts: Dictionary = {}

var _model: CarModel
var _hands: Array = []      # per side: {palm, fingers[[seg0, seg1] x4], thumb}
var _limbs: Array = []      # per side: [upper_arm, forearm, thigh, shin, foot]
var _elbow := [Vector3.ZERO, Vector3.ZERO]
static var _meshes: Dictionary = {}
# Torso faces ([point, normal], car space) the limbs keep clear of: per arm
# its side and the front; for the legs the front, the bottom and the edge
# between them.
static var _arm_planes: Array = []
static var _leg_planes: Array = []


## Builds the boxes into model (adds itself as its child) and places them at
## rest. with_head: the head (and visor) as before; false for the own car's
## cockpit view.
func setup(model: CarModel, with_head: bool) -> DriverFigure:
	name = "Driver"
	_model = model
	if _leg_planes.is_empty():
		var tb := Basis(Vector3.RIGHT, deg_to_rad(TORSO_TILT_DEG))
		var front := [TORSO_POS - tb.z * (TORSO_SIZE.z * 0.5), -tb.z]
		_arm_planes = [[[TORSO_POS - tb.x * (TORSO_SIZE.x * 0.5), -tb.x], front], [[TORSO_POS + tb.x * (TORSO_SIZE.x * 0.5), tb.x], front]]
		var bottom_front := TORSO_POS - tb.y * (TORSO_SIZE.y * 0.5) - tb.z * (TORSO_SIZE.z * 0.5)
		_leg_planes = [front, [TORSO_POS - tb.y * (TORSO_SIZE.y * 0.5), -tb.y], [bottom_front, -tb.z, -tb.y]]
	_elbow = [CarModel.SHOULDER_L, CarModel.SHOULDER_R]
	var suit := Palette.DRIVER_SUIT
	var torso := _part("torso", TORSO_SIZE, suit)
	torso.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(TORSO_TILT_DEG)), TORSO_POS)
	if with_head:
		var kit := MeshKit.new()
		kit.box(HEAD_POS, HEAD_SIZE, Palette.WHITE)
		kit.box(VISOR_POS, VISOR_SIZE, Palette.BLACK)
		var head := MeshInstance3D.new()
		head.mesh = kit.build()
		head.name = "head"
		add_child(head)
		parts["head"] = head
	for s in ["l", "r"]:
		var limbs := [
			_part("upper_arm_" + s, Vector3(UPPER_ARM_T, UPPER_ARM_T, 1.0), suit),
			_part("forearm_" + s, Vector3(FOREARM_T, FOREARM_T, 1.0), suit),
			_part("thigh_" + s, Vector3(THIGH_W, THIGH_T, 1.0), suit),
			_part("shin_" + s, Vector3(SHIN_W, SHIN_T, 1.0), suit),
			_part("foot_" + s, FOOT_SIZE, Palette.DRIVER_SHOE),
		]
		_limbs.append(limbs)
		var fingers := []
		for f in FINGER_X.size():
			fingers.append([
				_part("finger_%s_%d_0" % [s, f], Vector3(FINGER_T, FINGER_T, FINGER_L[0] - 2.0 * FINGER_GAP), Palette.DRIVER_GLOVE),
				_part("finger_%s_%d_1" % [s, f], Vector3(FINGER_T, FINGER_T, FINGER_L[1] - 2.0 * FINGER_GAP), Palette.DRIVER_GLOVE),
			])
		_hands.append({
			"palm": _part("hand_" + s, PALM, Palette.DRIVER_GLOVE),
			"fingers": fingers,
			"thumb": _part("thumb_" + s, Vector3(FINGER_T, FINGER_T, THUMB_L), Palette.DRIVER_GLOVE),
		})
	if get_parent() == null:
		model.add_child(self)
	pose(0.0, 0.0, 0.0, 0.0, 0, 0.0)
	return self


## Poses the figure for one frame and moves the model's steering wheel, pedals
## and lever with it. wheel_deg: steering wheel angle (clockwise positive, as
## CarModel.set_steering_wheel_deg); throttle, brake, clutch 0..1; gear: the
## current gear (a change starts a shift); dt: frame time (s).
func pose(wheel_deg: float, throttle: float, brake: float, clutch: float, gear: int, dt: float) -> void:
	motion.update(wheel_deg, gear, dt)
	var phase := motion.shift_phase()
	var dir := motion.shift_dir()
	_model.set_steering_wheel_deg(wheel_deg)
	_model.set_pedals(throttle, brake, clutch)
	_model.set_lever(phase, dir)
	_pose_arm(0, motion.grip_l, motion.off_l, 0.0, 0.0, wheel_deg, motion.thumb_l)
	# During a shift off_r runs 0 -> 1 on the way to the lever and back to 0
	# on the way back; the hand leaves the rim once its fingers are open.
	var to_lever := phase >= 0.0 and not motion.shift_waiting()
	var at_lever := smoothstep(0.3, 1.0, motion.off_r) if to_lever else 0.0
	var to_rim := smoothstep(0.3, 0.7, motion.off_r) if to_lever else 0.0
	_pose_arm(1, motion.grip_r, motion.off_r, at_lever, to_rim, wheel_deg, motion.thumb_r)
	var feet := motion.update_feet(throttle, brake, clutch, dt, _model.pedals)
	# Right foot: the pads' lean between brake and gas by where it is across.
	var gas_x: float = CarModel.PEDAL_X["gas"]
	var brake_x: float = CarModel.PEDAL_X["brake"]
	var right: Vector3 = feet["right"]
	var u := clampf((right.x - brake_x) / (gas_x - brake_x), 0.0, 1.0)
	var lean_r := lerpf(_pedal_lean(brake), _pedal_lean(throttle), u)
	var n_r := _sole_normal(lean_r)
	right += n_r * _cross_lift(u)
	_pose_leg(1, right, lean_r)
	# Left foot: from resting on the floor onto the clutch, lifting on the way.
	var k := clampf(clutch / DriverMotion.CLUTCH_ON, 0.0, 1.0)
	var lean_l := lerpf(REST_LEAN_DEG, _pedal_lean(clutch), k)
	var left: Vector3 = feet["left"]
	_pose_leg(0, left + _sole_normal(lean_l) * _cross_lift(k), lean_l)


## True if the two boxes (mesh AABBs under their transforms, same parent) overlap.
static func boxes_overlap(a: MeshInstance3D, b: MeshInstance3D) -> bool:
	var ba := a.get_aabb()
	var bb := b.get_aabb()
	var ta := a.transform
	var tb := b.transform
	var ca := ta * ba.get_center()
	var cb := tb * bb.get_center()
	var ha := ba.size * 0.5
	var hb := bb.size * 0.5
	var ax := [ta.basis.x, ta.basis.y, ta.basis.z]
	var bx := [tb.basis.x, tb.basis.y, tb.basis.z]
	var axes := [ax[0], ax[1], ax[2], bx[0], bx[1], bx[2]]
	for i in 3:
		for j in 3:
			var c: Vector3 = (ax[i] as Vector3).cross(bx[j])
			if c.length_squared() > 1e-10:
				axes.append(c)
	var d := cb - ca
	for l: Vector3 in axes:
		var ra := absf(ax[0].dot(l)) * ha.x + absf(ax[1].dot(l)) * ha.y + absf(ax[2].dot(l)) * ha.z
		var rb := absf(bx[0].dot(l)) * hb.x + absf(bx[1].dot(l)) * hb.y + absf(bx[2].dot(l)) * hb.z
		if absf(d.dot(l)) >= ra + rb:
			return false
	return true


## Distance from point p (parent space) to the box (0 inside).
static func box_distance(mi: MeshInstance3D, p: Vector3) -> float:
	var bb := mi.get_aabb()
	var local := mi.transform.affine_inverse() * p
	var q := local.clamp(bb.position, bb.end)
	return (mi.transform * q).distance_to(p)


func _part(part_name: String, size: Vector3, col: Color) -> MeshInstance3D:
	var key := "%s|%s" % [size, col.to_html()]
	if not _meshes.has(key):
		var kit := MeshKit.new()
		kit.box(Vector3.ZERO, size, col)
		_meshes[key] = kit.build()
	var mi := MeshInstance3D.new()
	mi.name = part_name
	if part_name.begins_with("finger_") or part_name.begins_with("thumb_"):
		mi.visibility_range_end = FINGER_VIEW_RANGE
	mi.mesh = _meshes[key]
	add_child(mi)
	parts[part_name] = mi
	return mi


## Finger bend angles (deg from straight, seg 0 and seg 1) that lay the two
## segments on a circle round the grip axis, starting at the knuckle (r out
## along y from the hand's grip line); c: where the axis crosses the finger's
## plane, (y, z) off that line. Each chord turns by half the arc it spans past
## the last one; the first by at most KNUCKLE_BEND_DEG.
static func _curl(r: float, c := Vector2.ZERO) -> Vector2:
	var rad := Vector2(r - c.x, -c.y).length()
	var a0 := atan2(c.y, r - c.x)
	var a1 := a0 + 2.0 * asin(FINGER_L[0] / (2.0 * rad))
	var a2 := a1 + 2.0 * asin(FINGER_L[1] / (2.0 * rad))
	var b0 := clampf(rad_to_deg((a0 + a1) * 0.5), -KNUCKLE_BEND_DEG, KNUCKLE_BEND_DEG)
	return Vector2(b0, rad_to_deg((a1 + a2) * 0.5))


## Basis with z along dir and x as close to side as possible.
static func _orient(dir: Vector3, side: Vector3) -> Basis:
	var z := dir.normalized()
	var x := side - z * side.dot(z)
	if x.length_squared() < 1e-8:
		x = z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.FORWARD)
	x = x.normalized()
	return Basis(x, z.cross(x), z)


## Gaps (x: at the root, y: at the end) a box needs to stay on the positive
## side of the plane through p with normal n, JOINT_MARGIN off it. The box runs
## len from root along b.z with cross half sizes half (along b.x, b.y). A gap
## of len or more: no gap can do it.
static func _plane_gap(root: Vector3, b: Basis, len: float, half: Vector2, p: Vector3, n: Vector3) -> Vector2:
	var e := absf(b.x.dot(n)) * half.x + absf(b.y.dot(n)) * half.y
	var f0 := (root - p).dot(n) - e - JOINT_MARGIN
	var dn := b.z.dot(n)
	if dn > 1e-6:
		return Vector2(maxf(-f0 / dn, 0.0), 0.0)
	if dn < -1e-6:
		return Vector2(0.0, maxf(len - f0 / -dn, 0.0)) if f0 >= 0.0 else Vector2(len, len)
	return Vector2.ZERO if f0 >= 0.0 else Vector2(len, len)


## The gap at a joint's two boxes: box a (basis ba, half sizes ha) ends there,
## box b starts there; each keeps to its side of the plane halving the bend.
## Returns (gap at a's end, gap at b's root).
static func _joint_gap(ba: Basis, ha: Vector2, bb: Basis, hb: Vector2) -> Vector2:
	var m := ba.z + bb.z
	if m.length_squared() < 1e-8:
		m = bb.z
	m = m.normalized()
	var ea := absf(ba.x.dot(m)) * ha.x + absf(ba.y.dot(m)) * ha.y
	var eb := absf(bb.x.dot(m)) * hb.x + absf(bb.y.dot(m)) * hb.y
	return Vector2((ea + JOINT_MARGIN) / maxf(ba.z.dot(m), 0.05), (eb + JOINT_MARGIN) / maxf(bb.z.dot(m), 0.05))


## Smallest root gap that keeps a box (starting at root) off the torso:
## outside one of its faces ([point, normal]) or past one of its edges
## ([point, normal a, normal b]: the plane through the edge that runs along
## the box, if it touches the torso only at that edge).
static func _torso_gap(root: Vector3, b: Basis, len: float, half: Vector2, planes: Array) -> float:
	var best := len
	for pl: Array in planes:
		var n: Vector3 = pl[1]
		if pl.size() == 3:
			var na: Vector3 = pl[1]
			var nb: Vector3 = pl[2]
			n = na.cross(nb).cross(b.z)
			if n.dot(na + nb) < 0.0:
				n = -n
			if n.length_squared() < 1e-8 or n.dot(na) < 0.0 or n.dot(nb) < 0.0:
				continue
			n = n.normalized()
		var g := _plane_gap(root, b, len, half, pl[0], n)
		if g.y <= 0.0 and g.x < best:
			best = g.x
	return best


## Sets a unit-length limb box from root along b.z (bone length len), its ends
## gap.x after root and gap.y before the far joint.
static func _set_limb(mi: MeshInstance3D, root: Vector3, b: Basis, len: float, gap: Vector2) -> void:
	var l := maxf(len - gap.x - gap.y, MIN_LIMB)
	mi.transform = Transform3D(Basis(b.x, b.y, b.z * l), root + b.z * (gap.x + l * 0.5))


## A foot's lift at u (0 on one pedal .. 1 on the other).
static func _cross_lift(u: float) -> float:
	return FOOT_CROSS_LIFT * minf(3.0 * sin(PI * clampf(u, 0.0, 1.0)), 1.0)


static func _pedal_lean(value: float) -> float:
	return lerpf(CarModel.PEDAL_REST_DEG, CarModel.PEDAL_PRESSED_DEG, clampf(value, 0.0, 1.0))


## The pad's face normal (towards the driver) at a lean (deg about x).
static func _sole_normal(lean_deg: float) -> Vector3:
	var a := deg_to_rad(lean_deg)
	return Vector3(0.0, -sin(a), cos(a))


## One arm: the hand's grip axis point and frame from the rim (lifted by off)
## or the lever knob (at_lever 0..1), the wrist from them, the elbow by IK.
## to_rim 0..1: how far the hand turns back to the plain rim frame (on the
## way to the lever: aimed at the elbow its wrist would swing out over the
## side wall). thumb_grip 0..1: the thumb grip (DriverMotion.thumb_l / _r):
## the fingers hang loose round the rim, the thumb stays over it.
func _pose_arm(i: int, grip: float, off: float, at_lever: float, to_rim: float, wheel_deg: float, thumb_grip := 0.0) -> void:
	var shoulder := CarModel.SHOULDER_L if i == 0 else CarModel.SHOULDER_R
	var sx := -1.0 if i == 0 else 1.0
	# Rim frame: x along the rim (clockwise as the driver sees it), z towards
	# the driver, y out through the palm; the hand turns from it towards the
	# elbow so that the palm continues the forearm. The elbow it aims at comes
	# from HAND_AIM_PASSES rounds of hand -> wrist -> IK, starting from the
	# rim frame (not from the last frame: no feedback, no jitter).
	var a := deg_to_rad(DriverMotion.world_deg(grip, wheel_deg))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(CarModel.WHEEL_TILT_DEG))
	var radial := tilt * Vector3(cos(a), sin(a), 0.0)
	var along := tilt * Vector3(sin(a), -cos(a), 0.0)
	var rim := CarModel.WHEEL_CENTER + radial * CarModel.WHEEL_RIM_R
	var palm_z := PALM_GAP + PALM.z * 0.5
	var to_wrist := Vector3(0.0, GRIP_RIM, palm_z + PALM.z * 0.5 + WRIST_GAP)
	var rim_b := Basis(along, tilt.z.cross(along), tilt.z)
	var hand_b := rim_b
	for k in HAND_AIM_PASSES:
		var aim: Vector3 = _arm_ik(shoulder, rim + hand_b * to_wrist, sx, 0.0)[0]
		hand_b = _wrist_line(along, radial, tilt.z, aim - rim, lerpf(HAND_YAW_DEG, THUMB_GRIP_YAW_DEG, thumb_grip))
	if to_rim > 0.0:
		hand_b = Basis(hand_b.get_rotation_quaternion().slerp(rim_b.get_rotation_quaternion(), to_rim))
	# The rim across the palm, in hand space: its tangent, the way to the centre.
	var rim_h := hand_b.transposed() * along
	var in_h := hand_b.transposed() * -radial
	var on_rim := 1.0
	# How far the knuckles sit round the rim from its outside, towards its front.
	var knuckle_deg := rad_to_deg(atan2(hand_b.y.dot(-tilt.z), hand_b.y.dot(radial)))
	# The thumb's pivot keeps its distance behind the rim where it crosses the
	# thumb (the farther back of its two sides).
	var thumb_z := maxf(maxf(_rim_cross(rim_h, in_h, (THUMB_X - FINGER_T * 0.5) * -sx).y, _rim_cross(rim_h, in_h, (THUMB_X + FINGER_T * 0.5) * -sx).y), 0.0)
	var lift := smoothstep(0.3, 1.0, off)
	var g := rim + (hand_b.y * LIFT.x + hand_b.z * LIFT.y) * lift
	var r := GRIP_RIM
	var close := (1.0 - smoothstep(0.0, 0.3, off)) * (1.0 - THUMB_GRIP_OPEN * thumb_grip)
	var thumb := 1.0 - smoothstep(0.0, 0.3, off)
	var tuck := 0.0
	var thumb_knob := 0.0
	if at_lever > 0.0:
		var lever := _model.lever_pivot.transform
		var knob := lever * Vector3(0.0, CarModel.LEVER_LEN, 0.0)
		# The arc out to the side shrinks as the rim point drops below the
		# hub (the hand there is already out by the side wall).
		var out := lerpf(SHIFT_ARC_LOW, 1.0, smoothstep(-0.1, 0.03, g.y - CarModel.WHEEL_CENTER.y))
		g = g.lerp(knob, at_lever) + Vector3(SHIFT_ARC.x * out, SHIFT_ARC.y, SHIFT_ARC.z) * sin(PI * at_lever)
		hand_b = Basis(hand_b.get_rotation_quaternion().slerp(lever.basis.get_rotation_quaternion(), at_lever))
		r = lerpf(GRIP_RIM, GRIP_KNOB, at_lever)
		# On the way the thumb lies along the palm (not spread towards the
		# right knee), then closes on the knob.
		tuck = smoothstep(0.3, 0.6, at_lever)
		thumb_z *= 1.0 - smoothstep(0.0, 0.5, at_lever)
		thumb_knob = smoothstep(0.85, 1.0, at_lever)
		if at_lever > 0.5:
			close = thumb_knob
			on_rim = 0.0
	var hand := Transform3D(hand_b, g)
	var wrist := hand * Vector3(0.0, r, to_wrist.z)
	var ik := _arm_ik(shoulder, wrist, sx, at_lever)
	var elbow: Vector3 = ik[0]
	var end: Vector3 = ik[1]
	_elbow[i] = elbow
	# Upper arm and forearm: off the torso, apart at the elbow, behind the palm.
	var limbs: Array = _limbs[i]
	var half_u := Vector2(UPPER_ARM_T, UPPER_ARM_T) * 0.5
	var half_f := Vector2(FOREARM_T, FOREARM_T) * 0.5
	var bu := _orient(elbow - shoulder, Vector3.RIGHT)
	var bf := _orient(end - elbow, Vector3.RIGHT)
	var at_elbow := _joint_gap(bu, half_u, bf, half_f)
	var root_u := _torso_gap(shoulder, bu, UPPER_ARM, half_u, _arm_planes[i])
	# Thumb: on the rim it swings in the plane behind the grip axis from
	# spread out sideways (open) to across the axis's back (held), never
	# through the rim; to the lever it tucks along the palm, then holds again.
	# In the thumb grip, held, it points at the wheel's centre instead (along
	# the spoke root, over the rim's face towards the driver), never back
	# across the palm (x towards its side).
	var held := Vector3(in_h.x if in_h.x * sx < 0.0 else 0.0, in_h.y, 0.0)
	held = held.normalized() if held.y < -0.3 else Vector3.DOWN
	held = Vector3.DOWN.lerp(held, thumb_grip * (1.0 - at_lever)).normalized()
	var t := deg_to_rad(90.0 * thumb)
	var td := (Vector3(-sx, 0.0, 0.0) * cos(t) + held * sin(t)).normalized()
	td = td.lerp(Vector3.FORWARD, tuck).normalized()
	td = td.lerp(Vector3.DOWN, thumb_knob).normalized()
	# Where the rim bends round the hand (bottom of the wheel, hand turned far)
	# it may come back across the thumb farther from the grip point. In the
	# thumb grip the thumb rests a little farther over the rim's face.
	var p_xy := Vector2(THUMB_X * -sx, r)
	var clear := _thumb_clear(Transform3D(hand_b, rim), p_xy, Vector2(td.x, td.y), wheel_deg) * (1.0 - smoothstep(0.0, 0.5, at_lever))
	thumb_z = maxf(thumb_z, clear) + THUMB_GRIP_LIFT * thumb_grip
	var pivot := Vector3(p_xy.x, p_xy.y, THUMB_PIVOT_Z + thumb_z)
	var thumb_t := Transform3D(hand_b * _orient(td, Vector3.BACK), hand * (pivot + td * (THUMB_GAP + THUMB_L * 0.5)))
	# At the wrist: a plane across the bend that the palm (WRIST_GAP off the
	# wrist) and the thumb clear; the forearm stops behind it.
	var dp := -hand_b.z
	var m := bf.z + dp
	m = m.normalized() if m.length_squared() > 1e-8 else dp
	var e_p := absf(hand_b.x.dot(m)) * PALM.x * 0.5 + absf(hand_b.y.dot(m)) * PALM.y * 0.5
	var tb := thumb_t.basis
	var e_t := (absf(tb.x.dot(m)) + absf(tb.y.dot(m))) * FINGER_T * 0.5 + absf(tb.z.dot(m)) * THUMB_L * 0.5
	var near_m := minf(WRIST_GAP * dp.dot(m) - e_p, (thumb_t.origin - wrist).dot(m) - e_t)
	var wrist_plane := wrist + m * (near_m - JOINT_MARGIN)
	var end_f := _plane_gap(elbow, bf, FOREARM, half_f, wrist_plane, -m).y
	_set_limb(limbs[0], shoulder, bu, UPPER_ARM, Vector2(root_u, at_elbow.x))
	_set_limb(limbs[1], elbow, bf, FOREARM, Vector2(at_elbow.y, end_f))
	var h: Dictionary = _hands[i]
	(h["palm"] as MeshInstance3D).transform = Transform3D(hand_b, hand * Vector3(0.0, r, palm_z))
	(h["thumb"] as MeshInstance3D).transform = thumb_t
	# Fingers: two segments from the knuckle, curled round where the rim (or
	# the knob) crosses the finger's plane, opened by close.
	var fingers: Array = h["fingers"]
	for f in FINGER_X.size():
		var curl := _curl(r, _rim_cross(rim_h, in_h, FINGER_X[f]) * on_rim)
		if on_rim > 0.0:
			curl.y = minf(curl.y, FINGER_WRAP_DEG - knuckle_deg)
		curl *= close
		var d0 := Vector3(0.0, -sin(deg_to_rad(curl.x)), -cos(deg_to_rad(curl.x)))
		var d1 := Vector3(0.0, -sin(deg_to_rad(curl.y)), -cos(deg_to_rad(curl.y)))
		var b0 := hand_b * _orient(d0, Vector3.RIGHT)
		var b1 := hand_b * _orient(d1, Vector3.RIGHT)
		var k0 := Vector3(FINGER_X[f], r, 0.0)
		var k1: Vector3 = k0 + d0 * FINGER_L[0]
		var segs: Array = fingers[f]
		(segs[0] as MeshInstance3D).transform = Transform3D(b0, hand * (k0 + d0 * (FINGER_L[0] * 0.5)))
		(segs[1] as MeshInstance3D).transform = Transform3D(b1, hand * (k1 + d1 * (FINGER_L[1] * 0.5)))


## The thumb pivot's extra z (hand space, see _pose_arm) that keeps the thumb
## RIM_TUBE + JOINT_MARGIN off the rim's centre line (rim samples up to
## THUMB_SCAN_RAD either side of the grip) and SPOKE_R + JOINT_MARGIN off the
## spokes'. hand: the hand on the rim (origin on the grip axis); p_xy: the
## pivot's (x, y); d_xy: the thumb's direction in the hand's x-y plane;
## wheel_deg: the wheel's turn (the spokes turn with it).
static func _thumb_clear(hand: Transform3D, p_xy: Vector2, d_xy: Vector2, wheel_deg: float) -> float:
	var inv := hand.affine_inverse()
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(CarModel.WHEEL_TILT_DEG))
	var reach := FINGER_T * 0.5 + RIM_TUBE + JOINT_MARGIN
	var s0 := p_xy + d_xy * THUMB_GAP
	var s1 := p_xy + d_xy * (THUMB_GAP + THUMB_L)
	var u := tilt.inverse() * (hand.origin - CarModel.WHEEL_CENTER)
	var a := atan2(u.y, u.x)
	var need := 0.0
	for k in THUMB_SCAN_STEPS + 1:
		var phi := a + THUMB_SCAN_RAD * (2.0 * k / THUMB_SCAN_STEPS - 1.0)
		var p := inv * (CarModel.WHEEL_CENTER + tilt * (Vector3(cos(phi), sin(phi), 0.0) * CarModel.WHEEL_RIM_R))
		var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.y), s0, s1)
		if q.distance_to(Vector2(p.x, p.y)) < reach:
			need = maxf(need, p.z + reach - THUMB_PIVOT_Z)
	var reach_s := FINGER_T * 0.5 + SPOKE_R + JOINT_MARGIN
	for sa: float in SPOKE_DEG:
		var dir := tilt * Vector3(cos(deg_to_rad(sa - wheel_deg)), sin(deg_to_rad(sa - wheel_deg)), 0.0)
		for k in 6:
			var p := inv * (CarModel.WHEEL_CENTER + dir * lerpf(0.09, CarModel.WHEEL_RIM_R - 0.012, k / 5.0))
			var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.y), s0, s1)
			if q.distance_to(Vector2(p.x, p.y)) < reach_s:
				need = maxf(need, p.z + reach_s - THUMB_PIVOT_Z)
	return need


## Where the rim crosses the hand's plane x = u, as (y, z) in hand space:
## rim_h the rim's tangent there, in_h the way to the wheel's centre.
static func _rim_cross(rim_h: Vector3, in_h: Vector3, u: float) -> Vector2:
	# rim(phi) = R * (in_h * (1 - cos phi) + rim_h * sin phi), x(phi) = u.
	var rr := CarModel.WHEEL_RIM_R
	var k := Vector2(rim_h.x, in_h.x)
	var phi := atan2(in_h.x, rim_h.x) + asin(clampf((u / rr - in_h.x) / k.length(), -1.0, 1.0))
	# Near the hand only (a hand turned far may see no crossing at all).
	phi = clampf(phi, -0.5, 0.5)
	var p := (in_h * (1.0 - cos(phi)) + rim_h * sin(phi)) * rr
	return Vector2(p.y, p.z)


## The arm's IK to wrist: [elbow, end]. sx: -1 left, 1 right.
static func _arm_ik(shoulder: Vector3, wrist: Vector3, sx: float, at_lever: float) -> Array:
	var pole := Vector3(ELBOW_POLE.x * sx, lerpf(ELBOW_POLE_Y_LOW, ELBOW_POLE_Y_HIGH, smoothstep(ELBOW_WRIST_Y_HIGH, ELBOW_WRIST_Y_LOW, wrist.y)), ELBOW_POLE.z)
	pole = pole.lerp(ELBOW_POLE_LEVER * Vector3(sx, 1.0, 1.0), at_lever)
	return DriverMotion.two_bone(shoulder, wrist, UPPER_ARM, FOREARM, shoulder + pole)


## Hand frame on the rim (x the grip axis, y out through the palm, z from the
## knuckles towards the wrist) with the wrist straight: z points from the
## wrist's line (GRIP_RIM out along y) at the elbow (to_elbow, from the grip
## point), turned from the wheel axis w round the rim tangent t (roll, up to
## HAND_ROLL_DEG) and round y (yaw, up to yaw_deg: the rim then runs across
## the palm).
static func _wrist_line(t: Vector3, n: Vector3, w: Vector3, to_elbow: Vector3, yaw_deg := HAND_YAW_DEG) -> Basis:
	var b := _hand_frame(t, n, w, to_elbow, yaw_deg)
	return _hand_frame(t, n, w, to_elbow - b.y * GRIP_RIM, yaw_deg)


## The rim hand frame with z as close to d as the roll and yaw limits allow.
static func _hand_frame(t: Vector3, n: Vector3, w: Vector3, d: Vector3, yaw_deg := HAND_YAW_DEG) -> Basis:
	var roll_max := deg_to_rad(HAND_ROLL_DEG)
	var roll := clampf(atan2(d.dot(n), d.dot(w)), -roll_max, roll_max)
	var yaw_max := deg_to_rad(yaw_deg)
	var yaw := clampf(atan2(d.dot(t), Vector2(d.dot(n), d.dot(w)).length()), -yaw_max, yaw_max)
	var q := w * cos(roll) + n * sin(roll)
	var z := q * cos(yaw) + t * sin(yaw)
	var x := t * cos(yaw) - q * sin(yaw)
	return Basis(x, z.cross(x), z)


## One leg: the foot on its target (the ball of the foot) leaning like the
## pedal, the ankle from it, the knee by IK.
func _pose_leg(i: int, target: Vector3, lean_deg: float) -> void:
	var hip := CarModel.HIP_L if i == 0 else CarModel.HIP_R
	var sx := -1.0 if i == 0 else 1.0
	var n := _sole_normal(lean_deg)
	var toe := Vector3(0.0, cos(deg_to_rad(lean_deg)), sin(deg_to_rad(lean_deg)))
	# Foot frame: x right, y the sole's normal, z towards the heel.
	var foot_b := Basis(Vector3.RIGHT, n, -toe)
	var foot := Transform3D(foot_b, target + n * (PAD_HALF + 0.002 + FOOT_SIZE.y * 0.5) - toe * FOOT_BALL)
	var ankle := foot * ANKLE
	var ik := DriverMotion.two_bone(hip, ankle, THIGH, SHIN, hip + Vector3(KNEE_POLE.x * sx, KNEE_POLE.y, KNEE_POLE.z))
	var knee: Vector3 = ik[0]
	var end: Vector3 = ik[1]
	var limbs: Array = _limbs[i]
	var half_t := Vector2(THIGH_W, THIGH_T) * 0.5
	var half_s := Vector2(SHIN_W, SHIN_T) * 0.5
	# The boxes' width lies along the knee's hinge, their thickness in the bend.
	var hinge := (knee - hip).cross(end - knee)
	if hinge.dot(Vector3.RIGHT) < 0.0:
		hinge = -hinge
	if hinge.length_squared() < 1e-8:
		hinge = Vector3.RIGHT
	var bt := _orient(knee - hip, hinge)
	var bs := _orient(end - knee, hinge)
	var at_knee := _joint_gap(bt, half_t, bs, half_s)
	var root_t := _torso_gap(hip, bt, THIGH, half_t, _leg_planes)
	var end_s := _plane_gap(knee, bs, SHIN, half_s, foot * Vector3(0.0, FOOT_SIZE.y * 0.5, 0.0), n).y
	_set_limb(limbs[2], hip, bt, THIGH, Vector2(root_t, at_knee.x))
	_set_limb(limbs[3], knee, bs, SHIN, Vector2(at_knee.y, end_s))
	(limbs[4] as MeshInstance3D).transform = foot
