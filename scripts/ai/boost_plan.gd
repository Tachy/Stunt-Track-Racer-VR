class_name BoostPlan
extends RefCounted
## How a computer driver shares out its boost over a race.
##
## The jumps come first: a quick run over the track with engine, grip,
## resistance and climbs tells how much boost the run-ups take and where, so
## at every point of the lap the driver knows what it must keep. What is left
## over is free: a part for the standing start, the rest in equal shares for
## the laps. In a lap it goes to the places where a unit wins the most time:
## early on long straights, where the engine alone no longer uses the grip.

const JUMP_FROM := 36.0         # m/s: run-ups to faster jumps are boosted
const RAMP_SLOPE := 0.25        # sin of the climb from which a jump ramp is boosted up
const RAMP_OVER := 0.7          # m/s: up a ramp the car lags behind, boost a bit past the floor
const FLOOR_LOOK := 1.0         # s: how far ahead the speed floors count
const TARGET_LOOK := 0.35       # s: ... and the target speed
const FREE_ERR := 5.0           # m/s below the target from which free boost is worth it
const FREE_GAIN := 0.5          # m/s^2 it must add
const NEED_FACTOR := 1.35       # real run-ups take more than the quick run (shifting, lane changes)
const SHORT_BELOW := 1.1        # x the reserve: the boost is short
const START_SHARE := 0.4        # of the free boost, at most, for the standing start
const START_SPEED := 50.0       # m/s: the start is over
const REAR_LOAD := 0.65         # share of the weight on the driven wheels under power
const WHEEL_RADIUS := 0.48

var path: TrackPath
var profile: PackedFloat32Array
var floors: PackedFloat32Array
var tuning: CarTuning
var skill := 0.9
## Units the run-ups take from each sample to the end of the lap.
var need := PackedFloat32Array()
var per_lap := 0.0              # ... in a whole lap
## What boosting at each sample wins (s per s of boost), 0 where it is no use.
var value := PackedFloat32Array()
## Free boost is used where the value is at least this ...
var least := 0.0
## ... while more than this many units are free.
var keep := 0.0
var starting := true
var _units := PackedFloat32Array()    # boost units that pass per sample
var _order: Array = []          # samples by value, best first
var _scale := 1.0               # what the run-ups really took / as planned


func _init(p: TrackPath, prof: PackedFloat32Array, flo: PackedFloat32Array, t: CarTuning, driver_skill: float) -> void:
	path = p
	profile = prof
	floors = flo
	tuning = t
	skill = driver_skill
	_run()
	_order = range(path.n).filter(func(i: int) -> bool: return value[i] > 0.0)
	_order.sort_custom(func(a: int, b: int) -> bool: return value[a] > value[b])


## Whether the run-up to a jump (or loop) calls for boost at sample i.
func run_up(i: int, v: float, floor_v: float) -> bool:
	var ramp := path.forward[i].y > RAMP_SLOPE
	return floor_v > v + (-RAMP_OVER if ramp else 0.5) and (floor_v > JUMP_FROM or ramp)


## Units the jumps still take from sample i on, laps_left counting this one.
func reserve(i: int, laps_left: int) -> float:
	return (need[i] + per_lap * maxi(laps_left - 1, 0)) * _scale


## Time a flying lap takes over sample i.
func seconds(i: int) -> float:
	return _units[i] * tuning.boost_unit_time


## Speed of a flying lap at sample i.
func speed(i: int) -> float:
	return TrackPath.STEP / seconds(i)


## Whether the boost hardly lasts for the jumps still to come.
func is_short(i: int, units: float, laps_left: int) -> bool:
	return units < reserve(i, laps_left) * SHORT_BELOW


## The driver's own last lap knows better than the plan: units its run-ups took.
func learn(units: float) -> void:
	if per_lap > 0.0:
		_scale = clampf(units / per_lap, 0.8, 1.6)


## Shares out what is free: at the start of the race, after the standing
## start and whenever a lap begins.
func share_out(units: float, i: int, laps_left: int) -> void:
	var free := maxf(units - reserve(i, laps_left), 0.0)
	keep = free * (1.0 - (START_SHARE if starting else 1.0 / maxi(laps_left, 1)))
	choose(units, i, laps_left)


## Picks the best places ahead in this lap for what is left of its share.
func choose(units: float, i: int, laps_left: int) -> void:
	var share := maxf(units - reserve(i, laps_left) - keep, 0.0)
	least = 0.0
	for k: int in _order:
		if k >= i:
			share -= _units[k]
			if share < 0.0:
				least = value[k]
				break


## Boost beyond the jumps: err is how far the car is below its target speed.
func free_boost(i: int, v: float, err: float, units: float, laps_left: int) -> bool:
	return err > FREE_ERR and (starting or value[i] >= least and value[i] > 0.0) \
			and units - reserve(i, laps_left) > keep and gain(v) > FREE_GAIN


## Drive at the wheels at full throttle in the best gear, as far as the
## tyres take it (N).
func drive_force(v: float, boost: bool) -> float:
	var wheels := Drivetrain.wheel_rpm(v / WHEEL_RADIUS) * tuning.final_drive
	var best := 0.0
	for g: float in Drivetrain.GEARS:
		var rpm := wheels * g
		if g == Drivetrain.GEARS[0]:
			rpm = maxf(rpm, Drivetrain.LAUNCH_RPM)
		if rpm <= Drivetrain.SHIFT_RPM or g == 1.0:
			best = maxf(best, Drivetrain.torque(rpm) * g)
	best *= tuning.engine_torque * tuning.final_drive / WHEEL_RADIUS * (tuning.boost_factor if boost else 1.0)
	return minf(best, tuning.grip * tuning.mass * 9.81 * REAR_LOAD)


## Acceleration the boost adds at speed v (m/s^2).
func gain(v: float) -> float:
	return (drive_force(v, true) - drive_force(v, false)) / tuning.mass


## Runs a flying lap, boosting only the run-ups: fills need, value and _units.
func _run() -> void:
	var n := path.n
	var used := PackedFloat32Array()
	var at := PackedFloat32Array()        # speed
	var held := PackedByteArray()         # 1 = at the target speed
	for a in [used, at, held, need, value, _units]:
		a.resize(n)
	var v := 25.0
	for step in n * 2:                    # the first lap only finds the speed
		var i := step % n
		at[i] = v
		_units[i] = TrackPath.STEP / maxf(v, 5.0) / tuning.boost_unit_time
		used[i] = 0.0
		held[i] = 0
		if path.road[i] == 0:
			continue
		var s := path.s_arr[i]
		var near := path.index_at_s(s + v * TARGET_LOOK)
		var floor_v := maxf(floors[near], floors[path.index_at_s(s + v * FLOOR_LOOK)])
		var target := maxf(profile[near] * skill, floor_v)
		var boost := run_up(i, v, floor_v)
		if boost:
			used[i] = _units[i]
		var accel := (drive_force(v, boost) - tuning.drag * v * v - 4.0 * tuning.rolling * v) / tuning.mass
		var v2 := v * v + 2.0 * TrackPath.STEP * accel
		if not boost and v2 > target * target:
			held[i] = 1
			v2 = maxf(target * target, v * v - 2.0 * TrackPath.STEP * AiProfile.BRAKE)
		v2 -= 2.0 * 9.81 * (path.center[(i + 1) % n].y - path.center[i].y)
		v = sqrt(maxf(v2, 9.0))
	for k in n:
		var i := n - 1 - k
		per_lap += used[i] * NEED_FACTOR
		need[i] = per_lap
	# more speed here saves time until the car is at its target speed again
	var ahead := 0.0
	for k in n * 2:
		var i := (2 * n - 1 - k) % n
		ahead = 0.0 if held[i] == 1 else ahead + TrackPath.STEP / (at[i] * at[i])
		var g := gain(at[i])
		value[i] = g * ahead if g > FREE_GAIN and used[i] == 0.0 and path.road[i] == 1 else 0.0
