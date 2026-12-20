extends Node
## Force feedback for wheels that have a motor (e.g. Logitech G923). Godot
## has no force feedback API beyond rumble, so this starts the native helper
## ffb_helper.exe (native/ffb_helper, DirectInput) for the joypad the
## InputManager uses and sends it the forces from FfbMath over its stdin.
## Wheels without a motor (Thrustmaster T80): the helper finds no force
## feedback device and quits - nothing else changes.
## The helper switches all forces off when the game stops sending (hang)
## and quits when the game ends (stdin closed).

const EXE := "ffb_helper.exe"
const SEND_INTERVAL := 1.0 / 120.0

## The player's car while racing (null in menus).
var car: PlayerCar
## True while the helper runs and drives a wheel.
var active := false

var _pid := -1
var _pipe: FileAccess
var _send_timer := 0.0
var _kick_t := INF
var _kick_amp := 0.0
## FFB_LOG=1 in the environment: the sent forces into the log (twice a second).
var _log := OS.has_environment("FFB_LOG")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputManager.device_changed.connect(_restart)
	_restart.call_deferred()


func _helper_path() -> String:
	# exported: next to the game's exe; from the project: bin/ (tools/build_ffb.ps1)
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join(EXE)
	return ProjectSettings.globalize_path("res://bin").path_join(EXE)


func _restart() -> void:
	_stop()
	if OS.get_name() != "Windows" or DisplayServer.get_name() == "headless":
		return
	var dev := InputManager.device
	if dev < 0:
		return
	var path := _helper_path()
	if not FileAccess.file_exists(path):
		print("[FFB] helper not found: %s" % path)
		return
	var args := PackedStringArray(["--name", Input.get_joy_name(dev)])
	var info := Input.get_joy_info(dev)
	if info.has("vendor_id") and info.has("product_id"):
		args.append_array(["--vid", str(int(info["vendor_id"])), "--pid", str(int(info["product_id"]))])
	var r := OS.execute_with_pipe(path, args, false)
	if r.is_empty():
		print("[FFB] helper could not be started")
		return
	_pid = int(r["pid"])
	_pipe = r["stdio"]
	active = true
	print("[FFB] helper started for %s %s" % [Input.get_joy_name(dev), args])


func _stop() -> void:
	if _pipe:
		_pipe.store_string("Q\n")
		_pipe.flush()
		_pipe.close()
		_pipe = null
	_pid = -1
	active = false


## Landing / impact kick (strength in m/s into the surface).
func kick(strength: float) -> void:
	_kick_t = 0.0
	_kick_amp = FfbMath.kick_amp(strength)


func _physics_process(dt: float) -> void:
	if not active:
		return
	if not OS.is_process_running(_pid):
		# no force feedback wheel (NODEVICE) or the helper failed
		print("[FFB] helper ended - no force feedback")
		_stop()
		return
	_read_status()
	_kick_t += dt
	_send_timer -= dt
	if _send_timer > 0.0:
		return
	_send_timer = SEND_INTERVAL
	var f := _forces()
	f["constant"] = float(f["constant"]) + FfbMath.kick(_kick_t, _kick_amp)
	f = FfbMath.scaled(f, Settings.ffb_strength)
	# the helper's + turns towards higher raw axis values; the game's + is
	# the calibrated right
	var dir := 1.0
	if InputManager.calibrated and InputManager.steer_max < InputManager.steer_min:
		dir = -1.0
	_pipe.store_string("F %.4f %.4f %.4f %.4f %.1f %.4f %.1f\n" % [float(f["constant"]) * dir, f["spring"], f["damper"],
		f["rumble"], f["rumble_hz"], f["engine"], f["engine_hz"]])
	_pipe.flush()
	if _log and Engine.get_physics_frames() % 60 == 0:
		print("[FFB] %s" % [f])


## The helper's status lines (READY <device> / ERROR ...) into the log.
func _read_status() -> void:
	while _pipe.get_length() > 0:
		var line := _pipe.get_line().strip_edges()
		if line != "":
			print("[FFB] helper: %s" % line)


func _forces() -> Dictionary:
	if not is_instance_valid(car) or get_tree().paused:
		return FfbMath.idle()
	var active_car := car.controls_enabled and not car.freeze and not car.is_wrecked()
	var f := FfbMath.drive({
		"speed": car.speed,
		"grounded": car.grounded,
		"side_force": car.front_side_force,
		"ref_force": car.tuning.grip * car.tuning.mass * 9.81 * 0.5,
		"grip_use": car.front_grip_use,
		"susp_speed": car.front_susp_speed,
		"off_road": car.off_road,
		"active": active_car,
	})
	# (also in the air and on the crane, as long as it runs)
	if car.engine_on and not car.is_wrecked():
		f.merge(FfbMath.engine(car.drivetrain.rpm, car.drivetrain.load, car.tuning.boost_factor if car.boosting else 1.0))
	return f


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_stop()
