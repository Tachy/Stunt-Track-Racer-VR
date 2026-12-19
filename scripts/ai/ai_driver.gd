class_name AiDriver
extends RefCounted
## Computer driver for a physically simulated car. It produces exactly the
## same controls as the player's wheel and pedals (steer, throttle, brake,
## boost, 1:1 direct steering) - the car physics are identical.
##
## Steering: pure pursuit on the centre line plus a lateral lane offset.
## Speed: per-sample target speed (AiProfile) scaled by skill, never below
## the jump floors. Personality flags from the original game:
## push (rubs against you), obstruct (blocks you), edge (drives near the edge).

const WHEELBASE := 2.9
## Lateral centre distance of two cars side by side (car width ~2.4 m).
const SIDE_GAP := 3.0       # car width 2.64 m + margin
const MAX_LAT := 3.4

var car: PlayerCar
var tracker: CarTracker
var path: TrackPath
var profile: PackedFloat32Array
var floors: PackedFloat32Array
var jumps: Array             # AiProfile.jumps()
var laps_total := 3
var plan: BoostPlan
var bridge: BridgePlan
var skill := 0.9
var flags: Array = []
var finished := false
var track_time := 0.0         # clock of the drawbridge, set by the race
var race_time := 0.0          # set by the race; no pushing right after the start

var lat := 0.0
var _driven := 0.0             # s under way
var _run_up_used := 0.0        # boost units, this lap
var _chosen_at := 0.0
var _shared_for := -1          # laps to go when the boost was last shared out
var lat_target := 0.0

const START_TIME := 12.0      # s: by then the standing start is over
const CHOOSE_EVERY := 3.0     # s
const SHORT_PUSH := 0.06       # skill on top while the boost is short
const RUN_UP_LEAD := 1.0      # m/s above the floor up to which a run-up is driven flat out
const FOOT_SLOPE := 0.45       # sin of the climb (27 deg) from which the foot of a ramp is hit hard
const LANE_GAIN := 0.018      # rad per metre off the lane
const LANE_DAMP := 0.035      # rad per (m/s) of sideways drift
const COMMIT_AHEAD := 70      # samples: before loops/jumps keep to the centre
const COMMIT_SIDE_LAT := 2.0  # m: side by side in a loop/jump, each on its half
const LOOP_LOOK := 5.0        # m: pure pursuit look-ahead inside a loop


func _init(t: CarTracker, prof: PackedFloat32Array, flo: PackedFloat32Array, driver_skill: float, driver_flags: Array) -> void:
	tracker = t
	car = t.car
	path = t.path
	profile = prof
	floors = flo
	skill = driver_skill
	flags = driver_flags
	jumps = AiProfile.jumps(path)
	plan = BoostPlan.new(path, profile, floors, car.tuning, skill)
	bridge = BridgePlan.new(path)
	lat = t.lateral()
	lat_target = lat


## other: tracker of the rival car (or null).
func compute(dt: float, other: CarTracker) -> Dictionary:
	var v := car.speed
	var s := tracker.s
	var look_i := path.index_at_s(s + maxf(v, 0.0) * BoostPlan.TARGET_LOOK)
	var laps_left := maxi(laps_total - tracker.laps_done(), 1)
	var target := profile[look_i] * skill
	if plan.is_short(tracker.idx, car.boost_units, laps_left):
		# speed carried through the corners is boost saved in the run-ups
		target = profile[look_i] * maxf(skill, minf(skill + SHORT_PUSH, 1.0))

	var gap := 0.0
	var other_lat := 0.0
	if other:
		gap = tracker.progress - other.progress
		other_lat = other.lateral()
		if gap > 150.0:
			target *= 0.93            # mild rubber band, as in the original
		elif gap < -150.0:
			target *= 1.03
		# don't plough into a car right in front
		if gap < 0.0 and gap > -9.0 and absf(lat - other_lat) < SIDE_GAP:
			var cap := other.car.speed + (2.0 if "push" in flags else -1.0)
			target = minf(target, maxf(cap, 5.0))
	if finished:
		target *= 0.7
	# jump run-ups: be at the floor early rather than late (the car lags
	# behind its target, and on the ramp it can hardly gain any more)
	var floor_v := maxf(floors[look_i], floors[path.index_at_s(s + maxf(v, 0.0) * BoostPlan.FLOOR_LOOK)])
	target = maxf(target, floor_v)
	var pace := bridge.pace(tracker.idx, track_time, plan)
	if pace < 1.0:
		target = minf(target, plan.speed(tracker.idx) * pace)
	# a fast jump's run-up and a steep ramp take the boost: there the engine
	# alone hardly gains any more
	if v > 1.0:
		_driven += dt
	_share_boost(v, laps_left)
	var run_up_boost := plan.run_up(tracker.idx, v, floor_v)

	_choose_lane(gap, other_lat, other != null)
	if _committed(look_i):
		# loops/jumps: straight down the middle - unless the rival is close,
		# then each car keeps to its own half (no lane changes, no contact)
		lat_target = 0.0
		if other and absf(gap) < 20.0:
			var side := signf(lat - other_lat)
			if side == 0.0:
				side = 1.0 if gap >= 0.0 else -1.0
			lat_target = side * COMMIT_SIDE_LAT
	lat = move_toward(lat, lat_target, (2.2 if absf(gap) > 6.0 or other == null else 1.0) * dt)

	# pure pursuit steering towards a point ahead on the chosen lane
	var look := 10.0 + 0.3 * maxf(v, 0.0)
	if path.loop_mask[tracker.idx] == 1:
		look = LOOP_LOOK   # 20 m would be a quarter of the loop: target above/behind the car
	var ts := s + look
	var tp := path.center_at_s(ts) + path.right_flat[path.index_at_s(ts)] * lat
	var local := car.global_transform.affine_inverse() * tp
	var alpha := atan2(local.x, -local.z)
	var wheel_angle := atan(2.0 * WHEELBASE * sin(alpha) / look)
	# pure pursuit cuts corners: pull back towards the chosen lane, and damp
	# the drift across the road
	var lat_now := tracker.lateral()
	# sideways drift from the velocity (not from differencing lateral(), which
	# jumps whenever the nearest sample changes, e.g. in the shifted loops),
	# minus the sideways run of the path itself
	var rf := path.right_flat[tracker.idx]
	var pf := path.forward[tracker.idx]
	var vel := car.linear_velocity
	var lat_rate := vel.dot(rf) - vel.dot(pf) * pf.dot(rf)
	wheel_angle += LANE_GAIN * (lat - lat_now) - LANE_DAMP * lat_rate
	var steer := clampf(wheel_angle / deg_to_rad(car.tuning.max_steer_deg), -1.0, 1.0)

	var err := target - v
	var throttle := clampf(0.4 + err * 0.3, 0.0, 1.0) if err > -0.5 else 0.0
	if run_up_boost:
		throttle = 1.0     # (the boost scales with the throttle)
		if car.boosting:
			_run_up_used += dt / car.tuning.boost_unit_time
	elif floor_v > BoostPlan.JUMP_FROM and path.forward[tracker.idx].y < BoostPlan.RAMP_SLOPE and v < floor_v + (RUN_UP_LEAD if not _ramp_ahead(s, v) else -RUN_UP_LEAD):
		throttle = 1.0     # the engine does what it can, the boost only the rest
	var hurry := pace > 1.0 and err > 1.0 and car.boost_units > plan.reserve(tracker.idx, laps_left)
	var brk := clampf((-err - 1.0) * 0.25, 0.0, 1.0)
	return {"steer": steer, "throttle": throttle, "brake": brk,
		"boost": (run_up_boost or hurry or plan.free_boost(tracker.idx, v, err, car.boost_units, laps_left)) and car.boost_units > 0, "direct": true}


## Whether the foot of a steep ramp comes next: too fast into it and the nose
## hits the road.
func _ramp_ahead(s: float, v: float) -> bool:
	return path.forward[path.index_at_s(s + maxf(v, 0.0) * BoostPlan.FLOOR_LOOK)].y > FOOT_SLOPE


## Shares the boost out anew when the standing start is over and each lap.
func _share_boost(v: float, laps_left: int) -> void:
	if plan.starting and (v > BoostPlan.START_SPEED - 1.0 or _driven > START_TIME):
		plan.starting = false
		_shared_for = -1
	if _shared_for != laps_left:
		if laps_left < _shared_for:
			plan.learn(_run_up_used)
			_run_up_used = 0.0
		_shared_for = laps_left
		plan.share_out(car.boost_units, tracker.idx, laps_left)
		_chosen_at = _driven
	elif _driven - _chosen_at > CHOOSE_EVERY:
		plan.choose(car.boost_units, tracker.idx, laps_left)
		_chosen_at = _driven


func _choose_lane(gap: float, other_lat: float, has_other: bool) -> void:
	lat_target = -3.0 if "edge" in flags else 0.0
	if not has_other:
		return
	var side := signf(lat - other_lat)
	if side == 0.0:
		side = 1.0
	if gap < 0.0 and gap > -25.0 and "push" in flags and race_time > 8.0:
		lat_target = other_lat + side * SIDE_GAP           # come alongside, up to contact
	elif gap > 6.0 and gap < 30.0 and "obstruct" in flags:
		lat_target = other_lat                            # block the car behind
	elif gap < 0.0 and gap > -14.0 and absf(lat - other_lat) < SIDE_GAP:
		lat_target = other_lat - 3.4 if other_lat > 0.0 else other_lat + 3.4  # overtake
	if absf(gap) < 6.0 and side * (lat_target - other_lat) < SIDE_GAP:
		lat_target = other_lat + side * SIDE_GAP          # alongside: keep room
	var max_lat := minf(MAX_LAT, path.half_width[tracker.idx] - 1.5)
	lat_target = clampf(lat_target, -max_lat, max_lat)


## True when a loop or a jump lies just ahead: no lane changes there.
func _committed(i: int) -> bool:
	for k in range(0, COMMIT_AHEAD, 5):
		var j := (i + k) % path.n
		if path.loop_mask[j] == 1 or floors[j] > 0.0 and path.road[j] == 0:
			return true
	for g in jumps:
		var d := (int(g[0]) - i + path.n) % path.n
		if d < COMMIT_AHEAD:
			return true
	return false
