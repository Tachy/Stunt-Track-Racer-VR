class_name CraneModel
## The look of the Crane: a lattice tower crane. Mast and jib are rows of one
## lattice section each (a multimesh: a 200 m mast costs no more time to build
## than a short one), with the tower head, its tie bars, the driver's cab and
## the counterweight. All heights of the top are above the trolley pivot.

const MAST_W := 1.6               # mast, centre to centre of its legs
const MAST_PANEL := 1.6           # height of a mast section (stretched to fit)
const JIB_W := 1.0                # jib, between its lower chords
const JIB_PANEL := 1.5            # length of a jib section (stretched to fit)
const JIB_LOW := 0.86             # lower chords (the trolley runs on their flanges)
const JIB_HIGH := 1.96            # upper chord
const RAIL_Z := 0.63              # middle of the trolley's rail flange
const RAIL_TOP := 0.84
const MAST_TOP := 0.6             # the mast ends here, below the jib
const HEAD_TOP := 5.0             # tip of the tower head
const LAMP := Color("#ff3020")
const GLASS := Color("#16242e")
const CONCRETE := Color("#8a8a86")

static var _mast_section: ArrayMesh
static var _jib_section: ArrayMesh


## Mast of height h standing at the origin, with its foundation.
static func mast(h: float) -> Node3D:
	var node := Node3D.new()
	var n := maxi(1, roundi(h / MAST_PANEL))
	var step := h / n
	var xfs: Array[Transform3D] = []
	for k in n:
		xfs.append(Transform3D(Basis.from_scale(Vector3(1, step / MAST_PANEL, 1)), Vector3(0, step * k, 0)))
	node.add_child(_row(_mast_mesh(), xfs))
	var kit := MeshKit.new()
	var r := MAST_W * 0.5
	kit.box(Vector3(0, 0.15, 0), Vector3(3.0, 0.3, 3.0), CONCRETE)
	for c in _corners(r):
		kit.box(c + Vector3(0, 0.36, 0), Vector3(0.42, 0.12, 0.42), Palette.CRANE.darkened(0.3))
	node.add_child(kit.build_instance())
	return node


## Everything on top of the mast at x = tx: the jib from x0 (counterweight)
## to x1 (tip, over the road).
static func top(tx: float, x0: float, x1: float) -> Node3D:
	var node := Node3D.new()
	var col := Palette.CRANE
	var dark := _brace_color()
	var dir := signf(x1 - x0)
	# jib and counter jib in one
	var n := maxi(1, roundi(absf(x1 - x0) / JIB_PANEL))
	var step := absf(x1 - x0) / n
	var xfs: Array[Transform3D] = []
	for k in n:
		xfs.append(Transform3D(Basis.from_scale(Vector3(step / JIB_PANEL, 1, 1)), Vector3(minf(x0, x1) + step * k, 0, 0)))
	node.add_child(_row(_jib_mesh(), xfs))
	var kit := MeshKit.new()
	var w := JIB_W * 0.5
	for x in [x0, x1]:
		kit.bar(Vector3(x, JIB_LOW, -w), Vector3(x, JIB_LOW, w), 0.12, col)
		for z in [-w, w]:
			kit.bar(Vector3(x, JIB_LOW, z), Vector3(x, JIB_HIGH, 0), 0.08, col)
	# slewing ring between mast and jib
	kit.cylinder(Vector3(tx, MAST_TOP + 0.07, 0), Vector3.UP, 1.15, 0.14, 20, Palette.CRANE.darkened(0.45))
	# tower head: four legs to the tip, braced on the sides the jib leaves free
	var r := MAST_W * 0.5
	var tip := Vector3(tx, HEAD_TOP, 0)
	var feet := _corners(r)
	var rings: Array = []     # corners at each brace level
	for f: float in [0.0, 0.36, 0.64, 0.84]:
		var ring: Array[Vector3] = []
		for c in feet:
			ring.append((Vector3(tx, MAST_TOP + 0.14, 0) + c).lerp(tip, f))
		rings.append(ring)
	for c: Vector3 in rings[0]:
		kit.bar(c, tip, 0.13, col)
	for k in rings.size():
		for e in 4:
			var e1 := (e + 1) % 4
			kit.bar(rings[k][e], rings[k][e1], 0.08, col)
			# edges 1 and 3 face along the jib, which passes through the lowest level
			if k + 1 < rings.size() and (k > 0 or e % 2 == 0):
				kit.bar(rings[k][e], rings[k + 1][e1], 0.06, dark)
				kit.bar(rings[k][e1], rings[k + 1][e], 0.06, dark)
	kit.box(tip, Vector3(0.3, 0.24, 0.3), col)
	# tie bars from the tip to the jib and the counter jib
	for x in [lerpf(tx, x1, 0.45), lerpf(tx, x1, 0.88), lerpf(tx, x0, 0.85)]:
		kit.bar(tip, Vector3(x, JIB_HIGH, 0), 0.06, dark)
		kit.box(Vector3(x, JIB_HIGH, 0), Vector3(0.3, 0.2, 0.2), col)
	# warning lamps
	for p in [tip + Vector3(0, 0.22, 0), Vector3(x1, JIB_HIGH + 0.16, 0)]:
		kit.box(p, Vector3(0.16, 0.2, 0.16), LAMP)
	# counterweight: slabs hung between the lower chords
	for k in 4:
		kit.box(Vector3(x0 + dir * (0.45 + 0.5 * k), JIB_LOW - 0.65, 0), Vector3(0.44, 1.5, 1.3), CONCRETE)
	_cab(kit, Vector3(tx + dir * 0.35, MAST_TOP - 1.05, r + 0.75), dir)
	node.add_child(kit.build_instance())
	return node


## Trolley below the jib: an open frame on four wheels with the chain drum.
static func trolley() -> MeshInstance3D:
	var kit := MeshKit.new()
	var col := Palette.CRANE
	var dark := _brace_color()
	var z := RAIL_Z + 0.12
	for s in [-1.0, 1.0]:
		for x in [-0.6, 0.6]:
			kit.cylinder(Vector3(x, RAIL_TOP + 0.12, s * RAIL_Z), Vector3.BACK, 0.12, 0.1, 12, Palette.CHAIN)
			kit.bar(Vector3(x, RAIL_TOP + 0.16, s * z), Vector3(x, 0.1, s * z), 0.08, col)
		kit.bar(Vector3(-0.64, 0.1, s * z), Vector3(0.64, 0.1, s * z), 0.1, col)
		kit.bar(Vector3(-0.64, 0.6, s * z), Vector3(0.64, 0.6, s * z), 0.08, col)
		kit.bar(Vector3(-0.6, 0.1, s * z), Vector3(0.0, 0.6, s * z), 0.06, dark)
		kit.bar(Vector3(0.6, 0.1, s * z), Vector3(0.0, 0.6, s * z), 0.06, dark)
	for x in [-0.6, 0.6]:
		kit.bar(Vector3(x, 0.1, -z), Vector3(x, 0.1, z), 0.1, col)
		kit.bar(Vector3(x, 0.1, -z), Vector3(x, 0.6, z), 0.06, dark)
	# the drum on its axle, the motor beside it; the chain runs off at the pivot
	kit.cylinder(Vector3(0, 0.2, 0), Vector3.BACK, 0.05, z * 2.0, 8, Palette.CHAIN)
	kit.cylinder(Vector3(0, 0.2, 0), Vector3.BACK, 0.18, 0.5, 14, Palette.CHAIN.darkened(0.2))
	for s in [-0.27, 0.27]:
		kit.cylinder(Vector3(0, 0.2, s), Vector3.BACK, 0.26, 0.04, 14, col)
	kit.box(Vector3(0, 0.2, 0.52), Vector3(0.4, 0.36, 0.28), Palette.CRANE.darkened(0.45))
	return kit.build_instance()


## Driver's cab hung beside the mast, its windscreen towards the road (dir).
static func _cab(kit: MeshKit, c: Vector3, dir: float) -> void:
	var size := Vector3(1.5, 1.7, 1.2)
	kit.box(c, size, Palette.CRANE)
	kit.box(c + Vector3(0, size.y * 0.5 + 0.04, 0), Vector3(size.x + 0.16, 0.08, size.z + 0.16), _brace_color())
	kit.box(c + Vector3(dir * size.x * 0.5, 0.12, 0), Vector3(0.04, 1.2, size.z - 0.2), GLASS)
	kit.box(c + Vector3(dir * 0.12, 0.28, size.z * 0.5), Vector3(size.x - 0.5, 0.85, 0.04), GLASS)
	# carried by two beams from the mast
	for x in [-0.45, 0.45]:
		kit.bar(c + Vector3(x, size.y * 0.5 + 0.12, size.z * 0.5), c + Vector3(x, size.y * 0.5 + 0.12, -size.z * 0.5 - 0.3), 0.1, Palette.CRANE)


static func _brace_color() -> Color:
	return Palette.CRANE.darkened(0.18)


static func _corners(r: float) -> Array[Vector3]:
	return [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]


## Mast section: four legs, a ring of struts, crossed braces on all sides.
static func _mast_mesh() -> ArrayMesh:
	if _mast_section == null:
		var kit := MeshKit.new()
		var up := Vector3(0, MAST_PANEL, 0)
		var corners := _corners(MAST_W * 0.5)
		for e in 4:
			var a := corners[e]
			var b := corners[(e + 1) % 4]
			kit.bar(a, a + up, 0.15, Palette.CRANE)
			kit.bar(a + up, b + up, 0.08, Palette.CRANE)
			kit.bar(a, b + up, 0.06, _brace_color())
			kit.bar(b, a + up, 0.06, _brace_color())
		_mast_section = kit.build()
	return _mast_section


## Jib section along x: a triangle of three chords, zigzag braces on both
## sides, struts and a diagonal below, the trolley's rails outside.
static func _jib_mesh() -> ArrayMesh:
	if _jib_section == null:
		var kit := MeshKit.new()
		var col := Palette.CRANE
		var dark := _brace_color()
		var l := JIB_PANEL
		var w := JIB_W * 0.5
		var peak := Vector3(l * 0.5, JIB_HIGH, 0)
		kit.bar(Vector3(0, JIB_HIGH, 0), Vector3(l, JIB_HIGH, 0), 0.13, col)
		for z in [-w, w]:
			kit.bar(Vector3(0, JIB_LOW, z), Vector3(l, JIB_LOW, z), 0.12, col)
			kit.box(Vector3(l * 0.5, RAIL_TOP - 0.02, signf(z) * RAIL_Z), Vector3(l, 0.04, 0.14), dark)
			kit.bar(Vector3(0, JIB_LOW, z), peak, 0.07, dark)
			kit.bar(peak, Vector3(l, JIB_LOW, z), 0.07, dark)
		kit.bar(Vector3(0, JIB_LOW, -w), Vector3(0, JIB_LOW, w), 0.07, col)
		kit.bar(Vector3(0, JIB_LOW, -w), Vector3(l, JIB_LOW, w), 0.06, dark)
		_jib_section = kit.build()
	return _jib_section


static func _row(mesh: ArrayMesh, xfs: Array[Transform3D]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi
