class_name LapDrive
extends RefCounted
## One lap as it was driven: the car's states (NetCodec, 36 bytes) at 30 Hz
## with the time since the start of the lap, and the pose at any time between.

## Two states this much farther apart (m) than the car can drive in their
## time: set down by the crane - no way between them.
const JUMP := 4.0

var states: Array = []      # NetCodec.decode_state dictionaries, by time
var _bytes := PackedByteArray()
var _at := 0                # last segment looked up


## s: a car state (RemoteDriver.capture) with "t" since the start of the lap.
func add(s: Dictionary) -> void:
	_bytes.append_array(NetCodec.encode_state(s))
	states.append(s)


func duration() -> float:
	return float(states[-1]["t"]) if not states.is_empty() else 0.0


func to_bytes() -> PackedByteArray:
	return _bytes


## null if the data is no drive.
static func from_bytes(data: PackedByteArray) -> LapDrive:
	if data.size() < NetCodec.STATE_SIZE * 2 or data.size() % NetCodec.STATE_SIZE != 0:
		return null
	var d := LapDrive.new()
	d._bytes = data
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var last := -1.0
	while b.get_available_bytes() >= NetCodec.STATE_SIZE:
		var s := NetCodec.decode_state(b)
		if float(s["t"]) < last:
			return null
		last = s["t"]
		d.states.append(s)
	return d


## The car at lap time t: [pose, state before t].
func pose(t: float) -> Array:
	var n := states.size()
	if t < float(states[_at]["t"]):
		_at = 0
	while _at < n - 2 and float(states[_at + 1]["t"]) <= t:
		_at += 1
	var a: Dictionary = states[_at]
	var b: Dictionary = states[mini(_at + 1, n - 1)]
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	var va: Vector3 = a["vel"]
	var vb: Vector3 = b["vel"]
	var dt := float(b["t"]) - float(a["t"])
	var u := clampf((t - float(a["t"])) / dt, 0.0, 1.0) if dt > 1e-4 else 0.0
	if pa.distance_to(pb) > maxf(va.length(), vb.length()) * dt + JUMP:
		return [Transform3D(Basis(a["rot"] as Quaternion), pa), a]
	var pos := pa.lerp(pb, u)
	if not a["held"] and not b["held"]:
		# a cubic through both positions with their velocities: no kinks
		pos = pa.bezier_interpolate(pa + va * dt / 3.0, pb - vb * dt / 3.0, pb, u)
	return [Transform3D(Basis((a["rot"] as Quaternion).slerp(b["rot"], u)), pos), a]
