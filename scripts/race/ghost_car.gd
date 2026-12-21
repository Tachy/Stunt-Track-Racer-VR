class_name GhostCar
extends Node3D
## The best lap as a see-through car: no collision, no sound, no shadow. It
## fades out close to the eyes, so that it never fills the view.

const ALPHA := 0.32
const FADE_NEAR := 3.0      # m from the eyes: gone ...
const FADE_FAR := 8.0       # ... and fully there
const RESTING := 0.13       # m, suspension compression of the standing car

var drive: LapDrive
## The driver's steering wheel turns as the own one: front wheels at
## max_steer_deg turn it half of wheel_range_deg (set by the race).
var max_steer_deg := 30.0
var wheel_range_deg := 900.0
var distance := 0.0         # m along the lap since its start line
var _path: TrackPath
var _model: CarModel
var _mat: ShaderMaterial
var _rest: float
var _spin := PackedFloat32Array([0, 0, 0, 0])
var _comp := PackedFloat32Array([RESTING, RESTING, RESTING, RESTING])
var _idx := -1
var _s := 0.0


func _init(path: TrackPath, color: Color, rest: float) -> void:
	name = "Ghost"
	_path = path
	_rest = rest
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_model = CarModel.new().build(color, false)
	add_child(_model)
	_mat = MeshKit.see_through_material(ALPHA)
	for g in _model.find_children("*", "GeometryInstance3D", true, false):
		g.material_override = _mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## A new lap begins: the ghost drives d (null: none) from its start.
func restart(d: LapDrive) -> void:
	drive = d
	_idx = -1


func running(t: float) -> bool:
	return drive != null and t >= 0.0 and t <= drive.duration()


## The ghost at lap time t, seen from eye.
func show_at(t: float, eye: Vector3, dt: float) -> void:
	if not running(t):
		visible = false
		return
	var p := drive.pose(t)
	var st: Dictionary = p[1]
	global_transform = p[0]
	_follow(global_position)
	var a := ALPHA * smoothstep(FADE_NEAR, FADE_FAR, eye.distance_to(global_position))
	visible = a > 0.01
	_mat.set_shader_parameter("alpha", a)
	var v := (st["vel"] as Vector3).dot(-global_basis.z)
	for w in 4:
		_spin[w] += v / float(CarModel.WHEEL_R[w]) * dt
		_comp[w] = 0.0 if st["airborne"] else RESTING
	var steer := float(st["steer"]) * deg_to_rad(RemoteDriver.STEER_WIRE_DEG)
	_model.update_wheels(_comp, steer, _spin, _rest, dt)
	# the recording has no clutch and no gear: the driver never shifts;
	# hidden (close to the eyes), the driver is not posed
	if visible:
		_model.drive(CarModel.wheel_deg_for(steer, max_steer_deg, wheel_range_deg), float(st["throttle"]), float(st["brake"]), 0.0, 0, dt)
	_model.set_boost(st["boosting"])


## Distance along the lap, as CarTracker counts the player's.
func _follow(pos: Vector3) -> void:
	if _idx < 0:
		_idx = _path.nearest(pos)
		_s = _path.s_of(pos, _idx)
		distance = _path.delta_s(0.0, _s)
		return
	_idx = _path.nearest(pos, _idx, 40)
	var s := _path.s_of(pos, _idx)
	var d := _path.delta_s(_s, s)
	if absf(d) < 60.0:
		distance += d
		_s = s
