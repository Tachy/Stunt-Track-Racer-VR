class_name Drivetrain
extends RefCounted
## Engine and four-speed gearbox of a car: engine speed from the driven
## wheels, choice of the gear, and the torque that reaches the wheels.
##
## Wheel torque = engine torque at these revs x gear x final drive: a low gear
## pulls hard but only up to its revs, and in the two lowest the tyres' grip is
## the limit for much of the way. While it shifts nothing reaches the wheels.
## The automatic takes the tallest gear with enough power for the throttle;
## more throttle than that gear can give shifts down (kickdown), full throttle
## revs each gear out.
##
## MANUAL: the driver's shift paddles choose the gear, the clutch works by
## itself. CLUTCH: gears only go in with the clutch pedal down; the clutch
## carries a limited torque and slips until engine and wheels turn alike. The
## engine never stalls, and no gear goes in that would overrev it.

enum Mode { AUTO, MANUAL, CLUTCH }

## Relative to top gear. Flat out they last to 60, 90 and 133 km/h; top gear
## alone reaches the top speed, with and without boost.
const GEARS := [3.7, 2.45, 1.65, 1.0]
const IDLE := V8Model.IDLE_RPM
const LIMIT := 6700.0                    # ignition cut above this
const CUT_TIME := 0.05                   # s without ignition at the limiter
const POWER_RPM := 5200.0                # most power; most torque at half of it
const SHIFT_RPM := 6500.0                # shifts up here at the latest, flat out not before
const DOWN_RPM := 5900.0                 # a downshift may not rev higher
const LUG_RPM := 1500.0                  # shifts down below this
const CRUISE_RPM := 1800.0               # no upshift to fewer revs
const BRAKE_RPM := 2800.0                # braking: next gear down below this
const LAUNCH_RPM := 3200.0               # converter slips up to here at full throttle
const SHIFT_TIME := 0.15                 # s without drive while shifting
const ENGAGE_TIME := 0.08                # s until the new gear pulls fully
const UP_PAUSE := 0.7                    # s from a shift to the next one up
const DOWN_PAUSE := 0.35                 # ... and to the next one down
const FLAT_OUT := 0.9                    # throttle from which each gear is revved out
const DEMAND_FALL := 0.6                 # 1/s: a lifted foot keeps its gear a while
const FOLLOW := 0.045                    # s the revs lag the wheels
const SPIN_UP := 9000.0                  # rpm/s unloaded, full throttle
const SPIN_DOWN := 3000.0                # rpm/s unloaded, closed throttle
const IDLE_LOAD := 0.12
const CLUTCH_DOWN := 0.6                 # pedal travel from which gears go in
const CLUTCH_RATE := 20000.0             # rpm/s a closed clutch turns the engine
const CLUTCH_GRIP := CLUTCH_RATE / SPIN_UP   # its torque / the engine's
const LUG_TORQUE := 0.45                 # breathes badly at idle, fully from LUG_FULL up
const LUG_FULL := 2500.0

var mode := Mode.AUTO
## The driver's controls (manual modes): paddles held, clutch pedal 0..1.
var paddle_up := false
var paddle_down := false
var clutch := 0.0
## No kickdown: boosting, this gear already gives all the tyres can take, and
## the pause would cost drive (on a ramp: the jump).
var hold := false
## Counts gears that did not go in (clutch not down, or too many revs).
var refused := 0
var engaged := 1.0       # clutch 0 open .. 1 closed

var rpm := IDLE
var load := 0.0          # 0..1 as the cylinders feel it
var overrun := false     # the car pushes the engine, throttle closed
var gear := 0            # index into GEARS
## Torque behind the clutch as a share of the engine's peak torque; times
## ratio() it is the torque at the wheels.
var push := 0.0
var _final := 5.0        # overall ratio in top gear
var _shift := 0.0        # s left of the current shift
var _since_shift := UP_PAUSE
var _cut := 0.0
var _demand := 0.0       # throttle, falling slowly
var _asked := 0          # gears up (+) or down (-) still to shift
var _was_up := false
var _slipping := false
var _was_down := false


func _init(final_drive: float) -> void:
	_final = final_drive


static func wheel_rpm(omega: float) -> float:
	return omega * 60.0 / TAU


## Torque at full throttle, 1 at its peak.
static func torque(r: float) -> float:
	var x := r / POWER_RPM
	var breathing := lerpf(LUG_TORQUE, 1.0, clampf((r - IDLE) / (LUG_FULL - IDLE), 0.0, 1.0))
	return maxf(1.0 + x - x * x, 0.0) / 1.25 * breathing


## Power at full throttle (torque x revs), 1 at its peak.
static func power(r: float) -> float:
	return torque(r) * r / POWER_RPM * 1.25


## Overall ratio engine : wheels in the current gear.
func ratio() -> float:
	return GEARS[gear] * _final


func is_shifting() -> bool:
	return _shift > 0.0


## Power in gear g as a share of what the best gear has at this speed
## (wheels: engine rpm in top gear).
func share(g: int, wheels: float) -> float:
	var best := power(wheels * GEARS[-1])
	for k in GEARS.size() - 1:
		if wheels * GEARS[k] <= SHIFT_RPM:
			best = maxf(best, power(wheels * GEARS[k]))
	# (near a standstill what counts is the torque, as the ratios are)
	return minf(power(wheels * GEARS[g]) / best, 1.0) if best > 1e-3 else GEARS[g] / GEARS[0]


## omega: rad/s of the driven wheels; gripping: they are on the road (else
## the engine revs freely: in the air, or in neutral on the crane).
func update(dt: float, omega: float, throttle: float, brake: float, gripping: bool) -> void:
	_shift = maxf(0.0, _shift - dt)
	_since_shift += dt
	_cut = maxf(0.0, _cut - dt)
	_demand = maxf(throttle, _demand - DEMAND_FALL * dt)
	load = throttle
	push = 0.0
	_slipping = false
	engaged = 1.0 - smoothstep(0.25, 0.75, clutch) if mode == Mode.CLUTCH else 1.0
	_read_paddles()
	if gripping:
		var wheels := wheel_rpm(absf(omega)) * _final
		var to := _choose_gear(wheels, throttle, brake) if mode == Mode.AUTO else _asked_gear(wheels)
		if to != gear:
			gear = to
			_shift = SHIFT_TIME if mode != Mode.CLUTCH else 0.0
			_since_shift = 0.0
		var want := maxf(wheels * GEARS[gear], IDLE)
		if mode == Mode.CLUTCH:
			_clutch_drive(dt, want, throttle)
		else:
			if gear == 0:
				want = maxf(want, lerpf(IDLE, LAUNCH_RPM, throttle))
			rpm += (want - rpm) * (1.0 - exp(-dt / FOLLOW))
		if _shift <= 0.0 and mode != Mode.CLUTCH:
			# the automatic opens the engine wider in a taller gear, so the pedal
			# asks for the same drive in each; by hand the pedal is the throttle
			if mode == Mode.AUTO:
				load = minf(throttle / maxf(share(gear, wheels), 0.05), 1.0)
			push = load * torque(rpm) * clampf((_since_shift - SHIFT_TIME) / ENGAGE_TIME, 0.0, 1.0)
	else:
		_shift = 0.0
		if mode != Mode.AUTO:
			gear = _asked_gear(wheel_rpm(absf(omega)) * _final)
		_rev_freely(dt, throttle)
	if rpm > LIMIT and _cut <= 0.0:
		_cut = CUT_TIME
	if _cut > 0.0 and not _slipping:     # (a slipping clutch lives on the flywheel)
		push = minf(push, 0.0)
	rpm = clampf(rpm, IDLE, LIMIT + 200.0)
	overrun = gripping and engaged > 0.5 and throttle < 0.05 and _shift <= 0.0 and _cut <= 0.0
	if _cut > 0.0 or _shift > 0.0:
		load = 0.0
	elif rpm < IDLE * 1.4:
		load = maxf(load, IDLE_LOAD)


func _rev_freely(dt: float, throttle: float) -> void:
	var accel := lerpf(-SPIN_DOWN, SPIN_UP, throttle)
	if _cut > 0.0:
		accel = -SPIN_DOWN
	# a steady throttle holds steady revs: each opening has its own
	var held := lerpf(IDLE, LIMIT + 400.0, throttle)
	if accel > 0.0 or rpm > held:
		rpm = move_toward(rpm, held, absf(accel) * dt)


## Pedal clutch. Closed and turning alike, the engine drives directly. Else it
## slips: it hands on what it can carry, pushing while the engine turns
## faster than the gear wants (want), braking while it turns slower.
func _clutch_drive(dt: float, want: float, throttle: float) -> void:
	var carries := CLUTCH_GRIP * engaged * engaged
	var pull := CLUTCH_RATE * engaged * engaged * dt
	if absf(rpm - want) <= maxf(pull, 1.0) and carries >= throttle and engaged > 0.0:
		rpm = want
		# hardly any torque at idle: setting off needs revs and a slipping clutch
		push = throttle * torque(rpm)
		return
	_slipping = true
	_rev_freely(dt, throttle)
	var slip := rpm - want
	push = minf(carries, 1.0) if slip > 0.0 else -minf(carries, 0.5)
	rpm = move_toward(rpm, want, pull)


## Each pull of a paddle is one gear, also when pulled twice quickly.
func _read_paddles() -> void:
	if mode == Mode.AUTO:
		_asked = 0
	else:
		_asked = clampi(_asked + int(paddle_up and not _was_up) - int(paddle_down and not _was_down), -2, 2)
	_was_up = paddle_up
	_was_down = paddle_down


func _asked_gear(wheels: float) -> int:
	if _asked == 0 or _shift > 0.0:
		return gear
	var to := gear + signi(_asked)
	_asked -= signi(_asked)
	if to < 0 or to >= GEARS.size():
		_asked = 0
		return gear
	if mode == Mode.CLUTCH and clutch < CLUTCH_DOWN or to < gear and wheels * GEARS[to] > LIMIT:
		_asked = 0
		refused += 1
		return gear
	return to


func _choose_gear(wheels: float, throttle: float, brake: float) -> int:
	var top := GEARS.size() - 1
	var now: float = wheels * GEARS[gear]
	if gear < top and now > SHIFT_RPM and _shift <= 0.0:
		return gear + 1
	if gear > 0 and _since_shift > DOWN_PAUSE:
		if now < (BRAKE_RPM if brake > 0.1 else LUG_RPM):
			return gear - 1
		if brake <= 0.1 and not hold and share(gear, wheels) < throttle * 0.95:
			# kickdown: the tallest gear that gives what is asked, else the
			# strongest one (several gears at once if need be)
			var to := gear
			for g in range(gear - 1, -1, -1):
				if wheels * GEARS[g] > DOWN_RPM:
					break
				if share(g, wheels) > share(to, wheels):
					to = g
				if share(to, wheels) >= throttle:
					break
			return to
	if gear < top and _since_shift > UP_PAUSE and brake <= 0.1 and _demand < FLAT_OUT:
		if wheels * GEARS[gear + 1] > CRUISE_RPM and share(gear + 1, wheels) >= minf(_demand + 0.1, 1.0):
			return gear + 1
	return gear
