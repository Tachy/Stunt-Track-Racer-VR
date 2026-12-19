class_name BridgePlan
extends RefCounted
## When a computer driver reaches the drawbridge. Over the raised leaves the
## car flies and comes down hard, so it lifts a little on the way there when
## the bridge is about to come down, or hurries when it is about to go up.
## When neither is enough it drives on: waiting costs more than the landing.

const LOOK := 450.0             # m before the bridge from which it plans
const FLAT_ENOUGH := deg_to_rad(6.0)   # leaves up to here are driven over
const MAX_WAIT := 2.5           # s it gives away at most
const MAX_HURRY := 0.7          # s it can win at most
const SLOWEST := 0.75           # of the speed, at least
const STEP_TIME := 0.1
const OWN_FLOOR := 61.0         # m: AiProfile.floors() holds the speed this far before the bridge

var path: TrackPath
var starts: Array[int] = []     # first sample of each drawbridge


func _init(p: TrackPath) -> void:
	path = p
	for i in path.n:
		if path.bridge_zone[i] == 1 and path.bridge_zone[(i - 1 + path.n) % path.n] == 0:
			starts.append(i)


## Share of the target speed to drive at sample i: below 1 to arrive later,
## above 1 to hurry. units: BoostPlan's time per sample (in boost units).
func pace(i: int, time: float, plan: BoostPlan) -> float:
	for b in starts:
		if path.wrap_s(path.s_arr[b] - path.s_arr[i]) > LOOK or path.bridge_zone[i] == 1:
			continue
		var eta := 0.0
		var k := i
		while k != b:
			# (a jump or a loop on the way comes first: it needs its speed)
			if plan.floors[k] > 0.0 and path.wrap_s(path.s_arr[b] - path.s_arr[k]) > OWN_FLOOR:
				return 1.0
			eta += plan.seconds(k)
			k = (k + 1) % path.n
		var d := delay(time + eta)
		return clampf(eta / maxf(eta + d, 0.1), SLOWEST, 1.1)
	return 1.0


## Seconds to arrive later (+) or earlier (-) than at time t to find the
## bridge down; 0 when it is down or too far from it.
static func delay(t: float) -> float:
	if flat(t):
		return 0.0
	var d := STEP_TIME
	while d <= MAX_WAIT:
		if d <= MAX_HURRY and flat(t - d):
			return -d
		if flat(t + d):
			return d
		d += STEP_TIME
	return 0.0


## Whether the leaves are low enough for the second the car is on them.
static func flat(t: float) -> bool:
	return TrackPath.bridge_angle(t) <= FLAT_ENOUGH and TrackPath.bridge_angle(t + 0.6) <= FLAT_ENOUGH
