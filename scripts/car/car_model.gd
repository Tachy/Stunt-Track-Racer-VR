class_name CarModel
extends Node3D
## Low-poly stunt car in the style of the original: the cockpit sits far back,
## in front of the driver a long nose with an exposed V-engine and big
## free-standing front wheels on visible double-wishbone suspension with
## coil-over springs that compress and extend with the physics.
## Origin = suspension mount height, forward = -Z.
##
## The cockpit is furnished on every car, not only the own one: a steering
## wheel (turned by update_wheels), three pedals (set_pedals), a gear lever
## right of the seat (set_lever) and a boxy DriverFigure that holds the wheel,
## shifts and works the pedals (drive). The dashboard anchor (DASHBOARD_POS, on
## the cowl, tilted back) exists only for the own car's cockpit view. Head rule:
## the own car in its cockpit view has no head (the camera sits there); every
## other model, and the own car seen from outside, shows the head.

## Wheel mount points (FL, FR, RL, RR) and radii - shared with PlayerCar.
const WHEEL_POS := [Vector3(-1.1, 0.0, -1.75), Vector3(1.1, 0.0, -1.75),
		Vector3(-1.1, 0.0, 1.15), Vector3(1.1, 0.0, 1.15)]
const WHEEL_R := [0.42, 0.42, 0.48, 0.48]
const WHEEL_W := [0.30, 0.30, 0.44, 0.44]
## Visual roundness of tyre and rim (the physics wheel is an exact circle:
## a ray of length WHEEL_R).
const TYRE_SEGMENTS := 48
const RIM_SEGMENTS := 32
## Road tyre tread (visual only - the physics wheel is the bare tyre): block
## height, pitch around the tyre, groove width; the blocks of the inner
## rows slant towards the middle (a directional V), the shoulder blocks are
## cut straight across.
const TREAD_DEPTH := 0.012
const TREAD_PITCH := 0.085
const TREAD_GROOVE := 0.014
const TREAD_SLANT := 0.55          # circumferential offset per lateral metre (V)
const TREAD := Color("#2b2b2b")    # worn rubber of the block tops
## Mount height above the road at rest (rest length - static sag + radius).
const RIDE_HEIGHT := 0.80

## The own driver's eye (the cockpit camera): in the head of the figure,
## 0.06 m behind its visor.
const SEAT_EYE := Vector3(0.0, 0.96, 1.0)
## The steering wheel: centre, tilt about x and rim radius (car space).
const WHEEL_CENTER := Vector3(0.0, 0.56, 0.62)
const WHEEL_TILT_DEG := -35.0
const WHEEL_RIM_R := 0.15
## The dashboard (car space, tilted back by DASHBOARD_TILT_DEG): on the cowl,
## half the panel's height (0.046 m) up its own plane, so that a hand holding
## the wheel near 12 o'clock stays below it, seen from SEAT_EYE.
const DASHBOARD_POS := Vector3(0.0, 0.67, 0.247)
const DASHBOARD_TILT_DEG := -30.0
## Joints of an adult of about 1.8 m sitting on the seat (car space): shoulders
## 0.2 m either side of the torso's top (leaning back with the seat back),
## hips on the cushion.
const SHOULDER_L := Vector3(-0.2, 0.606, 1.084)
const SHOULDER_R := Vector3(0.2, 0.606, 1.084)
const HIP_L := Vector3(-0.09, 0.14, 1.1)
const HIP_R := Vector3(0.09, 0.14, 1.1)
## Pedals: x of clutch / brake / gas, the hinge on the floor, the pad's distance
## from the hinge and the arm's lean from vertical (deg, top forward) at rest
## and pressed.
const PEDAL_X := {"clutch": -0.12, "brake": 0.0, "gas": 0.12}
const PEDAL_HINGE := Vector3(0.0, -0.06, 0.32)
const PEDAL_ARM := 0.2
const PEDAL_REST_DEG := -20.0
const PEDAL_PRESSED_DEG := -35.0
## Where the left foot rests beside the clutch.
const LEFT_REST := Vector3(-0.25, -0.04, 0.38)
## Gear lever: pivot on the floor right of the seat, length, largest swing (deg).
const LEVER_PIVOT := Vector3(0.35, -0.06, 0.86)
const LEVER_LEN := 0.26
const LEVER_SWING_DEG := 25.0
## Seat: cushion, and the back leaning back by SEAT_BACK_TILT_DEG (top
## towards +z), 0.01 m behind the figure's torso.
const SEAT_POS := Vector3(0.0, -0.02, 0.98)
const SEAT_SIZE := Vector3(0.5, 0.16, 0.5)
const SEAT_BACK_POS := Vector3(0.0, 0.36, 1.27)
const SEAT_BACK_SIZE := Vector3(0.5, 0.66, 0.1)
const SEAT_BACK_TILT_DEG := 5.0
## The closed footwell: body width, side walls (x of their middle, rear end
## z), the firewall's bottom (in the tub floor), firewall and cover
## thickness, and the black cowl under the dashboard (stays where it was).
const BODY_W := 1.12
const WALL_X := 0.52
const WALL_BACK_Z := 1.71
const FIREWALL_BOTTOM := -0.14
const FIREWALL_T := 0.08
const COVER_T := 0.06
const COWL_POS := Vector3(0.0, 0.43, 0.33)
const COWL_SIZE := Vector3(1.12, 0.06, 0.2)
const HEADER_Y := 1.32
const HEADER_Z := 0.36
const HEADER_HALF := 0.46
## Rake of the front cage frame (the "windscreen" frame) from the vertical.
const SCREEN_RAKE_DEG := 20.0
## Height of the front cage feet on the cockpit sides.
const PILLAR_FOOT_Y := 0.4

const FRAME_X := 0.32
## Damper inside the coil spring: body (on the lower arm, reaching half way
## up the spring at rest) and piston rod (from the top mount, sliding into
## the body). Diameters in m.
const DAMPER_BODY_D := 0.064
const DAMPER_ROD_D := 0.038
## Coil-overs lean in at the top by this much (m): their upper mounts sit on
## outriggers from the towers, front and rear alike.
const SPRING_LEAN_X := 0.1275
const SPRING_TOP_Y := 0.3
## Wheel: rim radius as a share of the tyre's, and the steering axis through
## the two ball joints, inside the rim (metres from the wheel's centre; KING_X
## towards the car).
const RIM_SHARE := 0.64
const KING_X := 0.055
const JOINT_UP := 0.11
const JOINT_DOWN := 0.12
## Wishbones: half the distance of their two pivots on the frame.
const ARM_SPREAD := 0.15
## Steering, ahead of the axle: the arm on the upright and the rack.
const STEER_ARM := Vector3(0.0, 0.03, -0.105)     # from the steering axis
const RACK_Y := -0.115
const RACK_HALF := 0.3
const TIE_ROD_IN := 0.42           # its inner joint, from the middle of the car
const SIDEWALL := Color("#242424")
const BEAD := Color("#0c0c0c")     # the dark seam between tyre and rim
const RIM_LIP := Color("#c4c6ca")
const RIM_BED := Color("#4c5056")
const BRAKE := Color("#a8a29a")
const CALIPER := Color("#d8a21c")
const METAL := Color("#555a60")
const CHROME := Color("#c8c8c8")
const HEADS := Color("#8a8f96")
const EXHAUST := Color("#b89a78")

var wheel_pivots: Array[Node3D] = []
var wheel_spinners: Array[Node3D] = []
var steering_pivot: Node3D
var steering_rot: Node3D
var dashboard_anchor: Node3D
## Foot targets in car space, the input format of DriverMotion.foot_targets:
## {"gas": [rest, pressed], "brake": [...], "clutch": [...], "left_rest": Vector3}.
var pedals: Dictionary = {}
var lever_pivot: Node3D
## The driver in the seat (built with the model).
var driver: DriverFigure
var _pedal_nodes: Dictionary = {}

var _links: Array = []          # per wheel: {arms, spring, damper_body, damper_rod, tie_rod, boot}
var _shown_comp := PackedFloat32Array([0, 0, 0, 0])
var _crack_mi: MeshInstance3D
var _holes_mi: MeshInstance3D
var _crack_points: PackedVector2Array
var _last_crack := -1.0
var _last_holes := -1
var _rest := 0.5
var _outlets: Array = []         # [position, direction] of the 8 exhaust pipes
var _flames: Array[Node3D] = []
var _flame_on := false
static var _flame_mesh: ArrayMesh
static var _flame_material: StandardMaterial3D
static var _unit_arm: ArrayMesh
static var _unit_boot: ArrayMesh
static var _unit_coil: ArrayMesh
static var _unit_rod: ArrayMesh
static var _unit_damper: ArrayMesh


## Builds the car. cockpit: the own car's cockpit view (dashboard anchor,
## crack holder, a driver without head - the camera sits there). show_head:
## the driver's head even so (the own car seen from outside).
func build(body_color: Color, cockpit: bool, show_head := false) -> CarModel:
	var kit := MeshKit.new()
	_build_chassis(kit, body_color)
	_build_engine(kit)
	_build_cabin(kit, body_color, cockpit)
	var body := kit.build_instance()
	body.name = "Body"
	add_child(body)

	_build_wheels()
	_build_flames()
	_build_steering_wheel()
	_build_pedals()
	_build_lever()
	driver = DriverFigure.new().setup(self, show_head or not cockpit)
	if cockpit:
		dashboard_anchor = Node3D.new()
		dashboard_anchor.name = "DashboardAnchor"
		dashboard_anchor.position = DASHBOARD_POS
		dashboard_anchor.rotation = Vector3(deg_to_rad(DASHBOARD_TILT_DEG), 0, 0)
		add_child(dashboard_anchor)
		_build_crack_holder()
	update_wheels(PackedFloat32Array([0.13, 0.13, 0.13, 0.13]), 0.0, PackedFloat32Array([0, 0, 0, 0]), _rest, 0.0)
	return self


# --- static geometry -------------------------------------------------------------

func _build_chassis(kit: MeshKit, body_color: Color) -> void:
	# ladder frame
	for sx in [-1.0, 1.0]:
		kit.box(Vector3(FRAME_X * sx, -0.22, -0.25), Vector3(0.1, 0.14, 4.2), METAL.darkened(0.3))
	for z in [-2.1, -1.75, -0.3, 1.15, 1.75]:
		kit.box(Vector3(0, -0.22, z), Vector3(FRAME_X * 2.0, 0.1, 0.1), METAL.darkened(0.3))
	# radiator and low front spoiler
	kit.box(Vector3(0, 0.08, -2.12), Vector3(0.7, 0.5, 0.1), Palette.BLACK)
	for k in 5:
		kit.box(Vector3(0, -0.1 + k * 0.09, -2.18), Vector3(0.72, 0.025, 0.02), CHROME)
	kit.box(Vector3(0, -0.3, -2.25), Vector3(1.5, 0.08, 0.3), body_color)
	# small front body panel under the engine (keeps the nose readable)
	kit.box(Vector3(0, -0.12, -1.0), Vector3(0.9, 0.1, 2.2), body_color.darkened(0.25))
	# suspension towers
	for z in [-1.75, 1.15]:
		for sx in [-1.0, 1.0]:
			kit.box(Vector3(0.36 * sx, 0.02, z), Vector3(0.1, 0.5, 0.12), METAL)
	# steering rack between the front towers
	kit.cylinder(Vector3(0, RACK_Y, float(WHEEL_POS[0].z) + STEER_ARM.z), Vector3.RIGHT, 0.028, RACK_HALF * 2.0, 12, METAL.lightened(0.15))
	# outriggers from the tower tops carry the upper spring mounts
	for w in 4:
		var top := spring_top(w)
		var sx := signf(top.x)
		kit.bar(Vector3(0.36 * sx, 0.25, top.z), top + Vector3(0.03 * sx, 0.01, 0), 0.055, METAL)
		kit.bar(Vector3(0.36 * sx, 0.12, top.z), top + Vector3(-0.05 * sx, -0.01, 0), 0.035, METAL)   # brace


func _build_engine(kit: MeshKit) -> void:
	var z0 := -0.95
	# block
	kit.box(Vector3(0, -0.02, z0), Vector3(0.5, 0.36, 1.05), METAL)
	# V cylinder heads
	for sx in [-1.0, 1.0]:
		var head := Basis(Vector3.FORWARD, deg_to_rad(30.0) * sx)
		var head_c := Vector3(0.2 * sx, 0.24, z0)
		kit.box(head_c, Vector3(0.2, 0.26, 1.0), HEADS, head)
		# exhaust: four short open stubs per side (eight in all), standing on
		# the sloped top of each head, leaning 60 deg back from its normal
		var n := head.y                                  # top face normal: up and out
		var on_face: Vector3 = head_c + n * 0.13 - head.x * sx * 0.04
		var lean := deg_to_rad(60.0)   # from the face normal toward the back (+Z)
		var dir := (n * cos(lean) + Vector3.BACK * sin(lean)).normalized()
		for k in 4:
			var base: Vector3 = on_face + Vector3(0, 0, -0.38 + k * 0.25)
			# the slanted pipe reaches deep enough into the head that its
			# whole rim is buried: no gap where it meets the sloped face
			var visible := 0.11
			var sink := 0.03 * tan(lean) + 0.015
			kit.cylinder(base + dir * ((visible - sink) * 0.5), dir, 0.03, visible + sink, 10, EXHAUST, Palette.BLACK)
			_outlets.append([base + dir * visible, dir])
	# supercharger + scoop
	kit.box(Vector3(0, 0.42, z0), Vector3(0.28, 0.16, 0.6), CHROME)
	kit.box(Vector3(0, 0.55, z0 - 0.08), Vector3(0.3, 0.1, 0.3), Palette.BLACK)
	kit.box(Vector3(0, 0.56, z0 - 0.235), Vector3(0.26, 0.06, 0.02), Palette.ROCK_DARK)
	# belt drive at the front
	kit.cylinder(Vector3(0, 0.3, z0 - 0.56), Vector3.BACK, 0.11, 0.06, 10, Palette.BLACK)
	kit.cylinder(Vector3(0, -0.05, z0 - 0.56), Vector3.BACK, 0.09, 0.06, 10, Palette.BLACK)


func _build_cabin(kit: MeshKit, body_color: Color, _cockpit: bool) -> void:
	var dark := Palette.INTERIOR
	var foot_z := pillar_foot_z()
	# closed footwell: tub floor, side walls, firewall below the A-pillar
	# feet, the cover from there up to the black cowl
	for b: Dictionary in footwell_boxes():
		kit.box(b["pos"], b["size"], dark if b["name"] in ["tub", "cowl"] else body_color, b["basis"])
	kit.box(Vector3(0, 0.16, 1.72), Vector3(1.12, 0.64, 0.08), body_color)
	# fuel tank behind the seat
	kit.box(Vector3(0, 0.62, 1.9), Vector3(0.9, 0.36, 0.26), body_color.darkened(0.15))
	# seat
	kit.box(SEAT_POS, SEAT_SIZE, dark.lightened(0.12))
	kit.box(SEAT_BACK_POS, SEAT_BACK_SIZE, dark.lightened(0.12), Basis(Vector3.RIGHT, deg_to_rad(SEAT_BACK_TILT_DEG)))
	# roll cage
	var t := 0.065
	for sx in [-1.0, 1.0]:
		kit.bar(Vector3(0.52 * sx, PILLAR_FOOT_Y, foot_z), Vector3(HEADER_HALF * sx, HEADER_Y, HEADER_Z), t, Palette.CAGE)
		kit.bar(Vector3(HEADER_HALF * sx, HEADER_Y, HEADER_Z), Vector3(HEADER_HALF * sx, HEADER_Y, 1.4), t, Palette.CAGE)
		kit.bar(Vector3(HEADER_HALF * sx, HEADER_Y, 1.4), Vector3(0.52 * sx, 0.42, 1.68), t, Palette.CAGE)
	kit.box(Vector3(0, HEADER_Y, HEADER_Z), Vector3(HEADER_HALF * 2.0 + t, 0.11, 0.05), Palette.CAGE)
	kit.bar(Vector3(-HEADER_HALF, HEADER_Y, 1.4), Vector3(HEADER_HALF, HEADER_Y, 1.4), t, Palette.CAGE)
	kit.bar(Vector3(-HEADER_HALF, HEADER_Y, 1.4), Vector3(0.4, 0.45, 1.68), t * 0.8, Palette.CAGE)


## z of the front cage feet: this far ahead of the header (raked frame).
static func pillar_foot_z() -> float:
	return HEADER_Z - (HEADER_Y - PILLAR_FOOT_Y) * tan(deg_to_rad(SCREEN_RAKE_DEG))


## The boxes that close the footwell, in car space: tub floor, firewall
## (centred on the A-pillar feet), the two side walls from the firewall's
## front face back to the rear wall, the cover and the cowl. Each is
## {"name", "pos", "size", "basis"}. The cover's top runs from the cowl's
## front top edge down to the firewall's front top edge along the line of
## sight from SEAT_EYE over that edge: it meets the cowl without a step and
## hides no more of the road than the cowl does.
static func footwell_boxes() -> Array:
	var front := pillar_foot_z() - FIREWALL_T * 0.5
	var edge := Vector2(COWL_POS.y + COWL_SIZE.y * 0.5, COWL_POS.z - COWL_SIZE.z * 0.5)   # (y, z)
	var slope := (SEAT_EYE.y - edge.x) / (SEAT_EYE.z - edge.y)
	var top_front := edge.x - slope * (edge.y - front)
	var along := Vector3(0.0, edge.x - top_front, edge.y - front)
	var u := along.normalized()
	var n := Vector3(0.0, u.z, -u.y)        # the cover's top face normal (up and forward)
	var top_mid := Vector3(0.0, (top_front + edge.x) * 0.5, (front + edge.y) * 0.5)
	var floor_len := WALL_BACK_Z - 0.01 - front
	var wall_len := WALL_BACK_Z - front
	return [
		{"name": "tub", "pos": Vector3(0, -0.14, front + floor_len * 0.5), "size": Vector3(1.04, 0.08, floor_len), "basis": Basis.IDENTITY},
		{"name": "firewall", "pos": Vector3(0, (FIREWALL_BOTTOM + top_front) * 0.5, pillar_foot_z()),
			"size": Vector3(BODY_W, top_front - FIREWALL_BOTTOM, FIREWALL_T), "basis": Basis.IDENTITY},
		{"name": "wall left", "pos": Vector3(-WALL_X, 0.12, front + wall_len * 0.5), "size": Vector3(0.08, 0.56, wall_len), "basis": Basis.IDENTITY},
		{"name": "wall right", "pos": Vector3(WALL_X, 0.12, front + wall_len * 0.5), "size": Vector3(0.08, 0.56, wall_len), "basis": Basis.IDENTITY},
		{"name": "cover", "pos": top_mid - n * (COVER_T * 0.5), "size": Vector3(BODY_W, COVER_T, along.length()),
			"basis": Basis(Vector3.RIGHT, n, u)},
		{"name": "cowl", "pos": COWL_POS, "size": COWL_SIZE, "basis": Basis.IDENTITY},
	]


# --- boost flames ---------------------------------------------------------------------

## A flame cone along +Y: yellow core inside an orange-red mantle.
static func _flame() -> ArrayMesh:
	if _flame_mesh == null:
		var k := MeshKit.new()
		k.peak(Vector3.ZERO, 0.055, 0.42, 6, Color(1.0, 0.35, 0.05, 0.75))
		k.peak(Vector3(0, 0.01, 0), 0.03, 0.26, 6, Color(1.0, 0.9, 0.35, 0.95))
		_flame_mesh = k.build()
		_flame_material = StandardMaterial3D.new()
		_flame_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flame_material.vertex_color_use_as_albedo = true
		_flame_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flame_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flame_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _flame_mesh


func _build_flames() -> void:
	var mesh := _flame()
	for o in _outlets:
		var pos: Vector3 = o[0]
		var dir: Vector3 = o[1]
		var f := Node3D.new()
		f.position = pos
		var x := dir.cross(Vector3.FORWARD).normalized()
		f.basis = Basis(x, dir, x.cross(dir))   # +Y along the pipe
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _flame_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.add_child(mi)
		f.visible = false
		add_child(f)
		_flames.append(f)


## Flames out of all eight pipes while boosting, flickering every frame.
func set_boost(on: bool) -> void:
	if not on and not _flame_on:
		return
	_flame_on = on
	for f in _flames:
		f.visible = on
		if on:
			var w := randf_range(0.8, 1.15)
			f.scale = Vector3(w, randf_range(0.55, 1.35), w)


# --- wheels & suspension ------------------------------------------------------------

## Round steel tube of unit length and diameter along -Z (wishbone legs).
static func _arm_mesh() -> ArrayMesh:
	if _unit_arm == null:
		var k := MeshKit.new()
		k.cylinder(Vector3(0, 0, -0.5), Vector3.BACK, 0.5, 1.0, 10, METAL.lightened(0.15))
		_unit_arm = k.build()
	return _unit_arm


## Rubber bellows of unit length and diameter along -Z, over the end of the
## steering rack.
static func _boot_mesh() -> ArrayMesh:
	if _unit_boot == null:
		var k := MeshKit.new()
		var folds := []
		for i in 11:
			folds.append([-float(i) / 10.0, (0.5 if i % 2 == 0 else 0.36) * lerpf(1.0, 0.7, i / 10.0)])
		_lathe(k, folds, Vector3.BACK, 12, Palette.TYRE.lightened(0.04))
		_unit_boot = k.build()
	return _unit_boot


## Surface of revolution around axis through the origin: profile =
## [[distance along the axis, radius], ...].
static func _lathe(kit: MeshKit, profile: Array, axis: Vector3, segments: int, col: Color) -> void:
	var helper := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(helper).normalized()
	var v := axis.cross(u).normalized()
	for i in segments:
		var d0 := u * cos(TAU * i / segments) + v * sin(TAU * i / segments)
		var d1 := u * cos(TAU * (i + 1) / segments) + v * sin(TAU * (i + 1) / segments)
		for k in profile.size() - 1:
			var a: Array = profile[k]
			var b: Array = profile[k + 1]
			kit.quad(axis * float(a[0]) + d0 * float(a[1]), axis * float(a[0]) + d1 * float(a[1]),
				axis * float(b[0]) + d1 * float(b[1]), axis * float(b[0]) + d0 * float(b[1]), col)


## Coil spring of unit length along -Z (scaling along Z compresses the
## coils): a round wire helix between two spring seats.
static func _coil_mesh() -> ArrayMesh:
	if _unit_coil == null:
		var k := MeshKit.new()
		var turns := 8
		var seg := 18
		var r := 0.058
		var pts := PackedVector3Array()
		for i in turns * seg + 1:
			var a := TAU * i / seg
			pts.append(Vector3(cos(a) * r, sin(a) * r, -0.03 - 0.94 * float(i) / (turns * seg)))
		k.tube(pts, 0.009, 6, Palette.YELLOW)
		for z in [-0.015, -0.985]:
			k.cylinder(Vector3(0, 0, z), Vector3.BACK, r + 0.018, 0.03, 14, METAL.lightened(0.25))
		_unit_coil = k.build()
	return _unit_coil


## Round rod of unit length and diameter along -Z (damper piston rod).
static func _rod_mesh() -> ArrayMesh:
	if _unit_rod == null:
		var k := MeshKit.new()
		k.cylinder(Vector3(0, 0, -0.5), Vector3.BACK, 0.5, 1.0, 10, CHROME)
		_unit_rod = k.build()
	return _unit_rod


## Damper body of unit length and diameter along -Z, with a collar where
## the piston rod comes out (at -Z).
static func _damper_mesh() -> ArrayMesh:
	if _unit_damper == null:
		var k := MeshKit.new()
		k.cylinder(Vector3(0, 0, -0.47), Vector3.BACK, 0.5, 0.94, 14, METAL.darkened(0.15))
		k.cylinder(Vector3(0, 0, -0.97), Vector3.BACK, 0.42, 0.06, 14, Palette.BLACK)
		_unit_damper = k.build()
	return _unit_damper


func _link(mesh: ArrayMesh, thickness: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_meta("t", thickness)
	add_child(mi)
	return mi


static func _place(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var length := d.length()
	if length < 1e-4:
		return
	var up := Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT
	var t: float = mi.get_meta("t", 1.0)
	mi.transform = Transform3D(Basis.looking_at(d / length, up) * Basis.from_scale(Vector3(t, t, length)), a)


## Tread of a road tyre of radius r and width w (axis along x): four rows of
## blocks between three circumferential grooves - the two inner rows
## slanted into a V, the shoulders cut straight across - on the tyre's
## surface.
func _tread(kit: MeshKit, r: float, w: float) -> void:
	var base := r * cos(PI / TYRE_SEGMENTS) - 0.002   # just inside the tyre's flats
	var top := r + TREAD_DEPTH
	var n := int(round(TAU * r / TREAD_PITCH))
	var g := TREAD_GROOVE
	var h := w * 0.5
	# rows across the width: [x0, x1, slant, block share of the pitch]
	var rows := [[-h, -0.26 * w - g * 0.5, 0.0, 0.78], [-0.26 * w + g * 0.5, -g * 0.5, 1.0, 0.82],
		[g * 0.5, 0.26 * w - g * 0.5, -1.0, 0.82], [0.26 * w + g * 0.5, h, 0.0, 0.78]]
	for row in rows:
		var x0: float = row[0]
		var x1: float = row[1]
		var slant: float = float(row[2]) * TREAD_SLANT / r     # radians per metre across
		var share: float = row[3]
		for k in n:
			var a0 := TAU * float(k) / n
			var a1 := a0 + TAU / n * share
			# offset of the edges with x (V): the inner edge leads
			var d0 := slant * absf(x0)
			var d1 := slant * absf(x1)
			_block(kit, [[x0, a0 + d0], [x1, a0 + d1], [x1, a1 + d1], [x0, a1 + d0]], base, top)


## One tread block: corners [x, angle] on the tyre, from radius r0 up to r1.
static func _block(kit: MeshKit, c: Array, r0: float, r1: float) -> void:
	var lo := []
	var hi := []
	for p in c:
		var x: float = p[0]
		var a: float = p[1]
		lo.append(Vector3(x, cos(a) * r0, sin(a) * r0))
		hi.append(Vector3(x, cos(a) * r1, sin(a) * r1))
	kit.quad(hi[0], hi[1], hi[2], hi[3], TREAD)
	for i in 4:
		var j := (i + 1) % 4
		kit.quad(lo[i], lo[j], hi[j], hi[i], Palette.TYRE)


## Wheel of radius r and width w around the x axis; out = side facing away
## from the car (+1 / -1). Tyre and rim are separate: rounded sidewalls down
## to a dark seam, then the bright lip of the rim. Inside the rim is open:
## bed, the back of the wheel disc with its ribs, brake disc and hub.
static func _wheel(kit: MeshKit, r: float, w: float, out: float) -> void:
	var h := w * 0.5
	var rim := r * RIM_SHARE
	_lathe(kit, [[-h, r], [h, r]], Vector3.RIGHT, TYRE_SEGMENTS, Palette.TYRE)
	for s: float in [-1.0, 1.0]:
		var side := Vector3.RIGHT * s
		var wall := r - rim
		_lathe(kit, [[h, r], [h + 0.010, r - wall * 0.2], [h + 0.014, r - wall * 0.5], [h + 0.009, rim + wall * 0.18]],
			side, TYRE_SEGMENTS, SIDEWALL)
		_lathe(kit, [[h + 0.009, rim + wall * 0.18], [h - 0.006, rim + 0.009], [h - 0.010, rim]], side, TYRE_SEGMENTS, BEAD)
		_lathe(kit, [[h - 0.010, rim], [h + 0.006, rim - 0.002], [h + 0.006, rim - 0.014], [h - 0.010, rim - 0.018]],
			side, TYRE_SEGMENTS, RIM_LIP)
	var axis := Vector3.RIGHT * out
	# outside: the closed wheel disc, a little inside the lip
	kit.cylinder(axis * (h - 0.014), axis, rim - 0.016, 0.012, TYRE_SEGMENTS, Palette.HUB)
	kit.cylinder(axis * (h + 0.005), axis, r * 0.18, 0.05, 6, Palette.HUB.darkened(0.3))
	# inside: the bed steps down to the back of the disc
	var back := h - 0.05
	_lathe(kit, [[-h + 0.010, rim - 0.018], [-h + 0.035, rim - 0.022], [-h + 0.055, rim - 0.036], [back, rim - 0.036]],
		axis, RIM_SEGMENTS, RIM_BED)
	_lathe(kit, [[back, rim - 0.036], [back + 0.015, 0.06]], axis, RIM_SEGMENTS, RIM_BED.darkened(0.45))
	for k in 5:
		var a := TAU * k / 5.0
		var dir := Vector3(0, cos(a), sin(a))
		kit.box(axis * (back - 0.004) + dir * (rim * 0.5), Vector3(0.028, rim * 0.78, 0.045), RIM_BED, Basis(Vector3.RIGHT, a))
	# brake disc on its hub
	var disc := disc_x(w)
	var disc_r := disc_radius(r)
	for x: float in [disc - 0.008, disc + 0.008]:
		_lathe(kit, [[x, disc_r], [x, disc_r * 0.56]], axis, RIM_SEGMENTS, BRAKE)
	_lathe(kit, [[disc - 0.008, disc_r], [disc + 0.008, disc_r]], axis, RIM_SEGMENTS, BRAKE.darkened(0.45))
	_lathe(kit, [[disc - 0.014, 0.035], [disc - 0.014, disc_r * 0.56], [back, disc_r * 0.56]], axis, RIM_SEGMENTS, METAL)


## Brake disc of a wheel: distance outwards from its centre, and radius.
static func disc_x(w: float) -> float:
	return w * 0.5 - 0.085


static func disc_radius(r: float) -> float:
	return r * RIM_SHARE - 0.06


## What carries the wheel and steers but does not turn with it: the upright
## between the two ball joints, the hub's bearing, the brake caliper and (in
## front) the steering arm.
static func _upright(kit: MeshKit, r: float, w: float, out: float, steered: bool) -> void:
	var king := Vector3(-KING_X * out, 0, 0)
	var up := king + Vector3(0, JOINT_UP, 0)
	var down := king + Vector3(0, -JOINT_DOWN, 0)
	var disc := disc_x(w)
	kit.bar(up, king, 0.042, METAL.lightened(0.3))
	kit.bar(down, king, 0.048, METAL.lightened(0.3))
	kit.cylinder(Vector3(out * (disc - 0.03 - KING_X) * 0.5, 0, 0), Vector3.RIGHT, 0.052, disc - 0.03 + KING_X, 14, METAL.lightened(0.3))
	kit.cylinder(Vector3(-out * (KING_X + 0.034), 0, 0), Vector3.RIGHT, 0.026, 0.024, 6, CHROME)
	for j: Vector3 in [up, down]:
		kit.cylinder(j, Vector3.UP, 0.03, 0.034, 12, Palette.TYRE)      # rubber boot
		kit.cylinder(j + Vector3(0, 0.024 * signf(j.y), 0), Vector3.UP, 0.016, 0.02, 8, CHROME)
	# caliper astride the disc, behind the axle, on a bracket
	var reach := disc_radius(r) - 0.022
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-12.0))
	kit.box(Vector3(out * disc, 0, 0) + tilt * Vector3(0, 0, reach), Vector3(0.07, 0.125, 0.052), CALIPER, tilt)
	kit.bar(Vector3(0, 0, 0.03), Vector3(out * (disc - 0.03), 0, 0) + tilt * Vector3(0, 0, reach - 0.01), 0.026, METAL.lightened(0.3))
	if steered:
		var end := king + STEER_ARM
		kit.bar(king + Vector3(0, STEER_ARM.y, 0), end, 0.03, METAL.lightened(0.3))
		kit.cylinder(end, Vector3.UP, 0.022, 0.036, 10, Palette.TYRE)


func _build_wheels() -> void:
	for w in 4:
		var pos: Vector3 = WHEEL_POS[w]
		var side := signf(pos.x)
		var pivot := Node3D.new()
		pivot.position = Vector3(pos.x, -0.37, pos.z)
		add_child(pivot)
		var carrier := MeshKit.new()
		_upright(carrier, WHEEL_R[w], WHEEL_W[w], side, w < 2)
		pivot.add_child(carrier.build_instance())
		var spinner := Node3D.new()
		pivot.add_child(spinner)
		var kit := MeshKit.new()
		_wheel(kit, WHEEL_R[w], WHEEL_W[w], side)
		_tread(kit, WHEEL_R[w], WHEEL_W[w])
		spinner.add_child(kit.build_instance())
		wheel_pivots.append(pivot)
		wheel_spinners.append(spinner)
		var links := {
			# wishbones: front and rear leg of the lower and the upper one
			"arms": [_link(_arm_mesh(), 0.044), _link(_arm_mesh(), 0.044), _link(_arm_mesh(), 0.034), _link(_arm_mesh(), 0.034)],
			"spring": _link(_coil_mesh(), 1.0),
			"damper_body": _link(_damper_mesh(), DAMPER_BODY_D),
			"damper_rod": _link(_rod_mesh(), DAMPER_ROD_D),
		}
		if w < 2:
			links["tie_rod"] = _link(_rod_mesh(), 0.024)
			links["boot"] = _link(_boot_mesh(), 0.066)
		_links.append(links)


## Upper coil-over mount of wheel w: SPRING_LEAN_X inside the point where
## the spring meets the lower arm (3/4 out along it), so all four lean alike.
static func spring_top(w: int) -> Vector3:
	var pos: Vector3 = WHEEL_POS[w]
	var sx := signf(pos.x)
	var hub_x := absf(pos.x) - float(WHEEL_W[w]) * 0.5 - 0.06
	var bottom_x := lerpf(FRAME_X, hub_x, 0.75)
	return Vector3((bottom_x - SPRING_LEAN_X) * sx, SPRING_TOP_Y, pos.z + 0.08)


## Ball joint of wheel w (its pivot at `pivot`): upper, lower or the one of
## the steering arm, at = its place from the steering axis.
static func joint(w: int, pivot: Transform3D, at: Vector3) -> Vector3:
	return pivot * (Vector3(-KING_X * signf(WHEEL_POS[w].x), 0, 0) + at)


## Inner end of the tie rod to a steering arm's end at `outer`: it keeps its
## length, so the rack slides sideways as the wheel steers.
static func rack_end(w: int, outer: Vector3) -> Vector3:
	var sx := signf(WHEEL_POS[w].x)
	var z: float = WHEEL_POS[w].z + STEER_ARM.z
	var rest := Vector3((absf(WHEEL_POS[w].x) - KING_X) * sx, -0.37 + STEER_ARM.y, z)
	var length := rest.distance_to(Vector3(TIE_ROD_IN * sx, RACK_Y, z))
	var off := Vector2(outer.y - RACK_Y, outer.z - z).length()
	return Vector3(outer.x - sx * sqrt(maxf(length * length - off * off, 0.0)), RACK_Y, z)


## comp = suspension compression per wheel (m), rest = rest length.
## dt > 0 smooths extension so wheels drop visibly instead of snapping.
func update_wheels(comp: PackedFloat32Array, steer: float, spin: PackedFloat32Array, rest: float, dt := 0.0) -> void:
	_rest = rest
	for w in 4:
		var target := comp[w]
		if dt > 0.0 and target < _shown_comp[w]:
			_shown_comp[w] = maxf(target, _shown_comp[w] - 3.5 * dt)
		else:
			_shown_comp[w] = target
		var y := -(rest - _shown_comp[w])
		var pos: Vector3 = WHEEL_POS[w]
		var pivot := wheel_pivots[w]
		pivot.position = Vector3(pos.x, y, pos.z)
		pivot.rotation.y = -steer if w < 2 else 0.0
		wheel_spinners[w].rotation.x = -fposmod(spin[w], TAU)

		# double wishbone: inner pivots fixed on the frame, outer ends on the
		# ball joints of the upright
		var sx := signf(pos.x)
		var lk: Dictionary = _links[w]
		var lower_in := Vector3(FRAME_X * sx, -0.3, pos.z)
		var lower_out := joint(w, pivot.transform, Vector3(0, -JOINT_DOWN, 0))
		var upper_in := Vector3(0.36 * sx, 0.0, pos.z)
		var upper_out := joint(w, pivot.transform, Vector3(0, JOINT_UP, 0))
		var arms: Array = lk["arms"]
		for k in 2:
			var leg := Vector3(0, 0, ARM_SPREAD * (2 * k - 1))
			_place(arms[k], lower_in + leg, lower_out)
			_place(arms[2 + k], upper_in + leg * 0.8, upper_out)
		if w < 2:
			var tie := joint(w, pivot.transform, STEER_ARM)
			var inner := rack_end(w, tie)
			_place(lk["tie_rod"], inner, tie)
			_place(lk["boot"], Vector3((RACK_HALF - 0.02) * sx, RACK_Y, inner.z), inner + (tie - inner).normalized() * 0.04)
		# coil-over from the end of the tower outrigger to the lower arm
		var top := spring_top(w)
		var bottom := lower_in.lerp(lower_out, (absf(spring_top(w).x) + SPRING_LEAN_X - FRAME_X) / (absf(lower_out.x) - FRAME_X))
		bottom += Vector3(0, 0.03, 0.08)
		_place(lk["spring"], top, bottom)
		# telescopic damper: the body stands on the lower arm, the piston rod
		# hangs from the top mount and slides in and out of it
		# body length fixed at the first (resting) placement: half the spring
		if not lk.has("body_len"):
			lk["body_len"] = 0.5 * top.distance_to(bottom)
		var body_len: float = lk["body_len"]
		var axis := (top - bottom).normalized()
		_place(lk["damper_body"], bottom, bottom + axis * body_len)
		_place(lk["damper_rod"], top, bottom + axis * (body_len * 0.4))


func _build_steering_wheel() -> void:
	steering_pivot = Node3D.new()
	steering_pivot.name = "SteeringWheel"
	steering_pivot.position = WHEEL_CENTER
	steering_pivot.rotation = Vector3(deg_to_rad(WHEEL_TILT_DEG), 0, 0)
	add_child(steering_pivot)
	steering_rot = Node3D.new()
	steering_pivot.add_child(steering_rot)
	var kit := MeshKit.new()
	# round rim: one closed tube, three spokes into a round hub
	var r := WHEEL_RIM_R
	var rim := PackedVector3Array()
	for i in 48:
		var a := TAU * i / 48
		rim.append(Vector3(cos(a) * r, sin(a) * r, 0))
	kit.tube(rim, 0.016, 8, Palette.TYRE, true)
	# top-centre marker: a yellow sleeve over the rim
	var mark := PackedVector3Array()
	for i in 7:
		var a := PI * 0.5 + deg_to_rad(-9.0 + 3.0 * i)
		mark.append(Vector3(cos(a) * r, sin(a) * r, 0))
	kit.tube(mark, 0.0185, 8, Palette.YELLOW)
	for a in [0.0, PI, PI * 1.5]:
		var d := Vector3(cos(a), sin(a), 0)
		kit.tube(PackedVector3Array([d * 0.03 + Vector3(0, 0, -0.015), d * (r - 0.01)]), 0.01, 6, Palette.HUB)
	kit.cylinder(Vector3(0, 0, -0.02), Vector3.BACK, 0.04, 0.05, 16, Palette.HUB, Palette.HUB.darkened(0.2))
	steering_rot.add_child(kit.build_instance())
	var col := MeshKit.new()
	col.bar(Vector3(0, 0, -0.05), Vector3(0, 0, -0.3), 0.04, Palette.HUB.darkened(0.4))
	steering_pivot.add_child(col.build_instance())


## Three pedals in the footwell ahead of the seat (clutch left, brake middle,
## gas right). Each is an arm and a pad that turns about a hinge on the floor.
func _build_pedals() -> void:
	pedals = {"left_rest": LEFT_REST}
	for k in PEDAL_X:
		var x: float = PEDAL_X[k]
		var node := Node3D.new()
		node.name = "Pedal_" + k
		node.position = PEDAL_HINGE + Vector3(x, 0.0, 0.0)
		add_child(node)
		var kit := MeshKit.new()
		kit.bar(Vector3.ZERO, Vector3(0, PEDAL_ARM - 0.06, 0), 0.02, METAL)
		kit.box(Vector3(0, PEDAL_ARM, 0), Vector3(0.09, 0.12, 0.02), Palette.BLACK)
		node.add_child(kit.build_instance())
		node.rotation.x = deg_to_rad(PEDAL_REST_DEG)
		_pedal_nodes[k] = node
		pedals[k] = [_pedal_point(k, 0.0), _pedal_point(k, 1.0)]


## The centre of a pedal's pad in car space, value 0 (rest) .. 1 (pressed).
func _pedal_point(key: String, value: float) -> Vector3:
	var a := deg_to_rad(lerpf(PEDAL_REST_DEG, PEDAL_PRESSED_DEG, clampf(value, 0.0, 1.0)))
	return PEDAL_HINGE + Vector3(PEDAL_X[key], 0.0, 0.0) + Basis(Vector3.RIGHT, a) * Vector3(0, PEDAL_ARM, 0)


## Turns the pedal pads by the pedal values (0..1).
func set_pedals(throttle: float, brake: float, clutch: float) -> void:
	_set_pedal("gas", throttle)
	_set_pedal("brake", brake)
	_set_pedal("clutch", clutch)


func _set_pedal(key: String, value: float) -> void:
	var node: Node3D = _pedal_nodes.get(key)
	if node:
		node.rotation.x = deg_to_rad(lerpf(PEDAL_REST_DEG, PEDAL_PRESSED_DEG, clampf(value, 0.0, 1.0)))


## The gear lever right of the seat: a stick with a knob that swings about x.
func _build_lever() -> void:
	lever_pivot = Node3D.new()
	lever_pivot.name = "GearLever"
	lever_pivot.position = LEVER_PIVOT
	add_child(lever_pivot)
	var kit := MeshKit.new()
	kit.bar(Vector3.ZERO, Vector3(0, LEVER_LEN, 0), 0.02, METAL)
	kit.box(Vector3(0, LEVER_LEN, 0), Vector3(0.05, 0.05, 0.05), Palette.BLACK)
	lever_pivot.add_child(kit.build_instance())
	var base := MeshKit.new()
	base.box(LEVER_PIVOT + Vector3(0, -0.02, 0), Vector3(0.1, 0.06, 0.16), METAL.darkened(0.3))
	add_child(base.build_instance())


## The knob in car space at a point (phase 0..1) of a shift going dir (+1 up,
## -1 down). Up-shifts push it forward, down-shifts pull it back; at rest
## (DriverMotion.lever_push is 0) it stands upright, so it never jumps.
func lever_grip(phase: float, dir: int) -> Vector3:
	var swing := -deg_to_rad(LEVER_SWING_DEG) * DriverMotion.lever_push(phase) * float(dir)
	return LEVER_PIVOT + Basis(Vector3.RIGHT, swing) * Vector3(0, LEVER_LEN, 0)


## Swings the lever node to where lever_grip puts the knob. Phase < 0: at rest.
func set_lever(phase: float, dir: int) -> void:
	if lever_pivot:
		var push := DriverMotion.lever_push(phase) if phase >= 0.0 else 0.0
		lever_pivot.rotation.x = -deg_to_rad(LEVER_SWING_DEG) * push * float(dir)


## A point on the steering wheel's rim in car space. angle_deg is in the wheel's
## own frame (3 o'clock = 0, 9 o'clock = 180, counter-clockwise as the driver
## sees it); wheel_deg is the wheel's turn (clockwise positive), as in
## set_steering_wheel_deg.
func wheel_rim_point(angle_deg: float, wheel_deg: float) -> Vector3:
	var a := deg_to_rad(DriverMotion.world_deg(angle_deg, wheel_deg))
	return WHEEL_CENTER + Basis(Vector3.RIGHT, deg_to_rad(WHEEL_TILT_DEG)) * (Vector3(cos(a), sin(a), 0.0) * WHEEL_RIM_R)


# --- damage: crack along the cage header, holes ----------------------------------------

func _build_crack_holder() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_crack_points = PackedVector2Array()
	var steps := 40
	for i in steps + 1:
		var x := -HEADER_HALF + 2.0 * HEADER_HALF * i / steps
		var y := HEADER_Y - 0.01 + rng.randf_range(-0.03, 0.03)
		_crack_points.append(Vector2(x, y))
	_crack_mi = MeshInstance3D.new()
	_crack_mi.name = "Crack"
	_crack_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_crack_mi)
	_holes_mi = MeshInstance3D.new()
	_holes_mi.name = "Holes"
	_holes_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_holes_mi)
	set_damage(0.0, 0)


## Crack grows left to right along the cage header, as in the original.
func set_damage(crack: float, holes: int) -> void:
	if _crack_mi == null:
		return
	if absf(crack - _last_crack) > 0.002:
		_last_crack = crack
		var kit := MeshKit.new()
		var z := HEADER_Z + 0.03
		var count := int(round(crack * (_crack_points.size() - 1)))
		for i in count:
			var p0 := _crack_points[i]
			var p1 := _crack_points[i + 1]
			var w := 0.009
			kit.quad(Vector3(p0.x, p0.y - w, z), Vector3(p1.x, p1.y - w, z),
				Vector3(p1.x, p1.y + w, z), Vector3(p0.x, p0.y + w, z), Palette.BLACK)
			if i % 7 == 3:
				kit.tri(Vector3(p0.x, p0.y, z), Vector3(p0.x + 0.02, p0.y + 0.04, z), Vector3(p0.x + 0.03, p0.y + 0.035, z), Palette.BLACK)
		_crack_mi.mesh = kit.build()
	if holes != _last_holes:
		_last_holes = holes
		var hk := MeshKit.new()
		for h in holes:
			var x := -0.38 + 0.11 * h
			var c := Vector3(x, HEADER_Y + 0.035, HEADER_Z + 0.031)
			for k in 6:
				var a0 := TAU * k / 6.0
				var a1 := TAU * (k + 1) / 6.0
				hk.tri(c, c + Vector3(cos(a0), sin(a0), 0) * 0.02, c + Vector3(cos(a1), sin(a1), 0) * 0.02, Palette.BLACK)
		_holes_mi.mesh = hk.build()


## One frame of driving: the driver turns the steering wheel to wheel_deg,
## presses the pedals (0..1) and shifts when gear changes (reverse counts too).
func drive(wheel_deg: float, throttle: float, brake: float, clutch: float, gear: int, dt: float) -> void:
	driver.pose(wheel_deg, throttle, brake, clutch, gear, dt)


## The steering wheel angle (deg) of a car whose front wheels stand at
## steer_rad: full lock (max_steer_deg) turns it half of wheel_range_deg,
## as the own car's wheel at full lock.
static func wheel_deg_for(steer_rad: float, max_steer_deg: float, wheel_range_deg: float) -> float:
	return rad_to_deg(steer_rad) / max_steer_deg * wheel_range_deg * 0.5


func set_steering_wheel_deg(deg: float) -> void:
	if steering_rot:
		steering_rot.rotation.z = -deg_to_rad(deg)
