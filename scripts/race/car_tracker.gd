class_name CarTracker
extends RefCounted
## Follows one physically simulated car along the track: position on the
## centre line, continuous progress (for gaps/positions), lap counting with
## piece order, lap times and off-track / upside-down detection.
## Used identically for the player and the opponent.

const OFF_TRACK_TIME := 0.7
const FLIP_TIME := 2.5

var path: TrackPath
var car: PlayerCar
var idx := 0
var s := 0.0
var progress := 0.0
var laps: LapTracker
var lap_start := 0.0
var best_lap := -1.0
var last_lap := -1.0
var off_timer := 0.0
var flip_timer := 0.0
var stuck_timer := 0.0
var dead_timer := 0.0       # engine off and standing
var hang_timer := 0.0
var left_s := -1.0          # where the car left the road (-1: still on it)
const STUCK_TIME := 2.5
const HANG_TIME := 2.0     # no wheel on the ground and not moving: wedged
## Falling freely off the road the crane waits for the touchdown (and its
## damage) - at most this long (a hole without a bottom).
const MAX_FALL_TIME := 6.0
var fall_timer := 0.0


func _init(p: TrackPath, c: PlayerCar, start_s: float) -> void:
	path = p
	car = c
	s = p.wrap_s(start_s)
	progress = start_s
	idx = p.index_at_s(start_s)
	laps = LapTracker.new(p.pieces.size(), p.piece_of[idx], start_s < 0.0)     # (a test drive may start mid-lap)


func laps_done() -> int:
	return maxi(laps.laps_done, 0)


func lateral() -> float:
	return path.lateral(car.global_position, idx)


func update_position() -> void:
	var pos := car.global_position
	idx = path.nearest(pos, idx, 40)
	var ns := path.s_of(pos, idx)
	var d := path.delta_s(s, ns)
	if absf(d) < 60.0:
		progress += d
		s = ns


## Returns true when a lap was completed (pieces passed in order).
func update_laps(race_time: float) -> bool:
	var pos := car.global_position
	var near_road := absf(lateral()) < path.half_width[idx] + 1.0 and path.height_above(pos, idx) > -1.0
	if not near_road or not laps.update(path.piece_of[idx]):
		return false
	last_lap = race_time - lap_start
	lap_start = race_time
	if best_lap < 0.0 or last_lap < best_lap:
		best_lap = last_lap
	return true


## Returns true when the car has fallen off (or lies on its roof) long enough
## to call the crane.
func check_off(dt: float) -> bool:
	var pos := car.global_position
	# below the road where the car is along the lap (TrackPath.below_road();
	# in a loop: beside it). Not at the nearest road point: in flight that is
	# the take-off lip for long, not the road the car flies over.
	var under := path.index_at_s(s)
	var below := path.loop_mask[idx] == 0 and path.below_road(pos, under)
	if path.loop_mask[idx] == 1 and absf(lateral()) > path.half_width[idx] + 2.0:
		below = true
	# over the edge in the air: from here on it falls freely
	if below or car.on_ground_plane or car.grounded == 0 and absf(lateral()) > path.half_width[idx] + 1.0:
		if not car.off_road and left_s < 0.0:
			left_s = s
		car.off_road = true
	elif car.off_road and car.grounded > 0 and absf(lateral()) <= path.half_width[idx]:
		# back on the road with its wheels (landed on it after all): on it again
		car.off_road = false
		left_s = -1.0
	# falling freely (no wheel on anything, still moving): first the
	# touchdown and its damage, then the crane
	var falling := car.grounded == 0 and car.linear_velocity.length() > 1.0
	if car.on_ground_plane or below and not falling:
		off_timer += dt
		fall_timer = 0.0
	elif below and not car.chute_attached:     # (a parachute: down slowly, no limit)
		fall_timer += dt        # (off_timer keeps its count: bouncing)
	else:
		off_timer = 0.0
		fall_timer = 0.0
	if car.global_transform.basis.y.y < 0.25 and car.linear_velocity.length() < 4.0:
		flip_timer += dt
	else:
		flip_timer = 0.0
	# landed in a pit and can't get out
	if path.pit_mask.size() == path.n and path.pit_mask[idx] == 1 and absf(car.speed) < 2.0:
		stuck_timer += dt
	else:
		stuck_timer = 0.0
	# engine off (after a parachute landing) and come to a halt: the crane
	if not car.engine_on and car.grounded > 0 and absf(car.speed) < 1.0:
		dead_timer += dt
	else:
		dead_timer = 0.0
	# wedged somewhere with no wheel on the ground and not moving
	if car.grounded == 0 and car.linear_velocity.length() < 1.0:
		hang_timer += dt
	else:
		hang_timer = 0.0
	if off_timer > OFF_TRACK_TIME or flip_timer > FLIP_TIME or stuck_timer > STUCK_TIME or dead_timer > STUCK_TIME or hang_timer > HANG_TIME 			or fall_timer > MAX_FALL_TIME:
		off_timer = 0.0
		fall_timer = 0.0
		flip_timer = 0.0
		stuck_timer = 0.0
		hang_timer = 0.0
		return true
	return false


## Where the car came off the road (or is now, if it never left it: on its
## roof, stuck, wedged).
func off_s() -> float:
	return left_s if left_s >= 0.0 else s


## The crane put the car back at rs.
func move_to(rs: float) -> void:
	left_s = -1.0
	progress += path.delta_s(s, rs)
	s = rs
	idx = path.index_at_s(rs)
	off_timer = 0.0
	fall_timer = 0.0
	flip_timer = 0.0
	stuck_timer = 0.0
	hang_timer = 0.0
