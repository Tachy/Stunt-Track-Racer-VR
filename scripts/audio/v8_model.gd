class_name V8Model
extends RefCounted
## Physical model of the car's engine: a four-stroke cross-plane V8 with
## a supercharger and eight short open exhaust stubs (no collector, no
## silencer). For each cylinder:
##  - from exhaust valve opening the cylinder empties through the valve
##    (compressible orifice flow, choked while the pressure is high) while the
##    piston pushes the rest out;
##  - that flow drives a pressure wave in the stub, which runs at the speed
##    of sound of the hot gas and is reflected at the open mouth (inverted)
##    and at the valve;
##  - the mouth radiates like a small source: sound pressure ~ change of
##    the volume flow, plus the noise of the gas jet.
## Simplified: plane waves, mean gas temperatures, no intake or block noise.
## Too slow for every frame: meant to be rendered ahead.

const RATE := 32000.0
## Steps of the gas simulation per sample: coarser, the valve flow rings and
## gives clicks that no engine makes.
const SUBSTEPS := 2
const RING := 64 * SUBSTEPS
const MASK := RING - 1
const IDLE_RPM := 900.0
const MAX_RPM := 6500.0

const FIRING_ORDER := [1, 8, 4, 3, 6, 5, 7, 2]   # odd: left bank, even: right
const CYL_VOLUME := 0.625e-3     # m3 displacement of one cylinder (5.0 l engine)
const COMPRESSION := 9.0
const VALVE_OPENS := 130.0       # deg after the firing top dead centre
const VALVE_CLOSES := 380.0
const VALVE_AREA := 1.3e-3       # m2 effective, once open
const PIPE_RADIUS := 0.03        # as on the car model
const PIPE_LENGTH := 0.14        # the bare stub, valve right behind it
const GAMMA := 1.35              # exhaust gas
const GAS_R := 287.0
const P_ATM := 101325.0
const STEEPENING := (GAMMA + 1.0) / (2.0 * GAMMA)   # rise of the wave speed per p / P_ATM
const C_AIR := 343.0
const RHO_AIR := 1.2
## Pressure and gas temperature in the cylinder when the valve opens, and
## gas temperature in the pipe: closed throttle .. full load (supercharged).
const P_OPEN := [1.5e5, 8.5e5]
const T_OPEN := [900.0, 1500.0]
const T_PIPE := [650.0, 1050.0]

const POP_TIME := 0.004          # s a bang in the pipe lasts
const JET_NOISE := 30.0          # Pa at 1 m for a jet at the speed of sound
const BLOWER_PER_CYCLE := 24     # lobe pulses per 720 deg
const BLOWER_LEVEL := 0.9        # Pa at 1 m, full load and speed
const EAR := Vector3(0.0, 0.96, 0.9)      # CarModel.SEAT_EYE
const FIRST_PIPE := Vector3(0.36, 0.36, -1.24)   # front right mouth
const PIPE_SPACING := 0.25
const TAIL := 128                # samples: differences in travel time to the ear

var _rng := RandomNumberGenerator.new()
var peak_mach := 0.0             # highest jet speed so far / speed of sound in air
var _angle := 0.0                # crank angle, deg of 720
var _cyl: Array[Cylinder] = []
var _tail := [PackedFloat32Array(), PackedFloat32Array()]
var _cross := [0.0, 0.0]         # head shadow filter per ear


class Cylinder:
	var bank := 0
	var fires_at := 0.0          # crank angle
	var strength := 1.0          # small lasting differences between cylinders
	var length := 0.0            # m acoustic pipe length
	var distance := 1.0          # m to the ear
	var delay := 0               # samples, relative to the nearest pipe
	var open := false
	var mass := 0.0              # kg gas in the cylinder
	var k := 0.0                 # p = k * (mass / volume) ^ GAMMA
	var arriving := 0.0          # wave pressure at the mouth
	var valve_p := 0.0           # gauge pressure at the valve end of the pipe
	var out := PackedFloat32Array()    # wave towards the mouth
	var back := PackedFloat32Array()   # wave towards the valve
	var pos := 0
	var pop_pressure := 0.0
	var pop_steps := 0           # length of the bang, 0 none
	var pop_step := 0
	var refl := 0.0
	var flow := 0.0
	var rad := 0.0
	var noise := 0.0


func _init(random_seed := 0) -> void:
	_rng.seed = random_seed
	var near := INF
	for i in 8:
		var c := Cylinder.new()
		var number: int = FIRING_ORDER[i]
		c.bank = 0 if number % 2 == 1 else 1
		c.fires_at = 90.0 * i
		c.strength = _rng.randf_range(0.96, 1.04)
		c.length = (PIPE_LENGTH + 0.6 * PIPE_RADIUS) * _rng.randf_range(0.98, 1.02)
		var p := FIRST_PIPE + Vector3(0, 0, ((number - 1) >> 1) * PIPE_SPACING)
		c.distance = p.distance_to(EAR)
		near = minf(near, c.distance)
		c.out.resize(RING)
		c.back.resize(RING)
		_cyl.append(c)
	for c in _cyl:
		c.delay = roundi((c.distance - near) / C_AIR * RATE)
	for b in 2:
		var z := PackedFloat32Array()
		z.resize(TAIL)
		_tail[b] = z


static func firing_hz(rpm: float) -> float:
	return rpm / 15.0


## Sound pressure (Pa at the ear) that gives (soft) full scale. A real open
## V8 spans more than the headphones can: idle is recorded closer.
static func full_scale(rpm: float, load: float) -> float:
	var r := clampf(rpm / MAX_RPM, 0.0, 1.1)
	return 60.0 + 50.0 * r + 330.0 * r * load


## Crank degrees between the firings of one bank (0 left, 1 right).
static func bank_gaps(bank: int) -> Array:
	var at := []
	for i in 8:
		if (FIRING_ORDER[i] % 2 == 0) == (bank == 1):
			at.append(90 * i)
	var gaps := []
	for i in at.size():
		gaps.append(posmod(at[(i + 1) % at.size()] - at[i] - 1, 720) + 1)
	return gaps


static func gas_speed(load: float) -> float:
	return sqrt(GAMMA * GAS_R * lerpf(T_PIPE[0], T_PIPE[1], load))


## Quarter-wave resonance of a stub.
static func pipe_hz(load: float) -> float:
	return gas_speed(load) / (4.0 * (PIPE_LENGTH + 0.6 * PIPE_RADIUS))


## Unburnt mixture goes off in the pipe of firing-order slot `slot`: the
## pressure rises and falls within `seconds` (a single step would be a click).
func pop(slot: int, pressure: float, seconds := POP_TIME) -> void:
	var c := _cyl[slot]
	c.pop_pressure = pressure
	c.pop_steps = int(seconds * RATE * SUBSTEPS)
	c.pop_step = 0


## The next `frames` samples (x left ear, y right ear, -1..1) while revs and
## load (0 closed throttle .. 1 full) go from their first to second value.
func render(frames: int, rpm0: float, rpm1: float, load0: float, load1: float) -> PackedVector2Array:
	var load := clampf((load0 + load1) * 0.5, 0.0, 1.0)
	var banks := [PackedFloat32Array(), PackedFloat32Array()]
	for b in 2:
		var buf := PackedFloat32Array()
		buf.resize(frames + TAIL)
		var tail: PackedFloat32Array = _tail[b]
		for i in TAIL:
			buf[i] = tail[i]
		banks[b] = buf
	for c in _cyl:
		banks[c.bank] = _cylinder(c, banks[c.bank], frames, rpm0, rpm1, load)
	_tail = [banks[0].slice(frames), banks[1].slice(frames)]

	var left: PackedFloat32Array = banks[0]
	var right: PackedFloat32Array = banks[1]
	var sl: float = _cross[0]
	var sr: float = _cross[1]
	# the far ear lies in the shadow of the head: duller, a little quieter
	var shadow := 1.0 - exp(-TAU * 1500.0 / RATE)
	var out := PackedVector2Array()
	out.resize(frames)
	var angle := _angle
	var whine := BLOWER_LEVEL * (0.25 + 0.75 * load) / 2.0
	for i in frames:
		var rpm := lerpf(rpm0, rpm1, float(i) / frames)
		angle += rpm * 6.0 / RATE
		var ph := TAU * angle / 720.0 * BLOWER_PER_CYCLE
		var w := whine * minf(rpm / MAX_RPM, 1.2) * (sin(ph) + 0.4 * sin(2.0 * ph))
		var fs := full_scale(rpm, lerpf(load0, load1, float(i) / frames))
		sl += (left[i] - sl) * shadow
		sr += (right[i] - sr) * shadow
		out[i] = Vector2(tanh((left[i] + 0.75 * sr + w) / fs), tanh((right[i] + 0.75 * sl + w) / fs))
	_angle = fmod(angle, 720.0)
	_cross = [sl, sr]
	return out


## Adds one cylinder's sound at the ear to buf.
func _cylinder(c: Cylinder, buf: PackedFloat32Array, frames: int, rpm0: float, rpm1: float, load: float) -> PackedFloat32Array:
	var rate := RATE * SUBSTEPS
	var dt := 1.0 / rate
	var area := PI * PIPE_RADIUS * PIPE_RADIUS
	var speed := gas_speed(load)
	var t_pipe: float = lerpf(T_PIPE[0], T_PIPE[1], load)
	var rho := P_ATM / (GAS_R * t_pipe)
	var z := rho * speed / area            # acoustic impedance of the pipe
	var travel := c.length / speed * rate  # samples, one way
	var ti := int(travel)
	var tf := travel - ti
	var mouth_lp := 1.0 - exp(-speed / PIPE_RADIUS / rate)   # reflects only below ka = 1
	var rad_lp := 1.0 - exp(-C_AIR / PIPE_RADIUS * 2.0 / rate)
	var gain := RHO_AIR / (4.0 * PI * c.distance) * rate
	var v_clear := CYL_VOLUME / (COMPRESSION - 1.0)
	var out := c.out
	var back := c.back
	var pos := c.pos
	var angle := _angle - c.fires_at
	# locals: object fields are slow, and stall other threads rendering too
	var arriving := c.arriving
	var is_open := c.open
	var mass := c.mass
	var k := c.k
	var valve_p := c.valve_p
	var refl := c.refl
	var last_flow := c.flow
	var rad := c.rad
	var noise := c.noise
	var strength := c.strength
	var delay := c.delay
	var distance := c.distance
	var pop_pressure := c.pop_pressure
	var pop_steps := c.pop_steps
	var pop_step := c.pop_step
	var peak := peak_mach
	var rng := _rng
	for s in frames * SUBSTEPS:
		angle += lerpf(rpm0, rpm1, float(s) / (frames * SUBSTEPS)) * 6.0 / rate
		var phi := fposmod(angle, 720.0)
		# waves arriving at the valve and at the mouth
		var at_valve := lerpf(back[(pos - ti) & MASK], back[(pos - ti - 1) & MASK], tf)
		# a strong wave runs faster where its pressure is high: its front
		# steepens on the way to the mouth - the crack of open pipes
		var late := travel / (1.0 + STEEPENING * clampf(arriving / P_ATM, -0.4, 1.2))
		var li := int(late)
		var at_mouth := lerpf(out[(pos - li) & MASK], out[(pos - li - 1) & MASK], late - li) * 0.97
		arriving = at_mouth
		# flow through the valve
		var u := 0.0
		if phi >= VALVE_OPENS and phi < VALVE_CLOSES:
			var vol := v_clear + CYL_VOLUME * 0.5 * (1.0 - cos(deg_to_rad(phi)))
			if not is_open and phi < VALVE_OPENS + 20.0:
				is_open = true
				# no two combustions are alike, least of all at light load
				var p0: float = lerpf(P_OPEN[0], P_OPEN[1], load) * strength * (1.0 + rng.randfn(0.0, lerpf(0.12, 0.04, load)))
				var t0: float = lerpf(T_OPEN[0], T_OPEN[1], load)
				mass = p0 * vol / (GAS_R * t0)
				k = p0 / pow(mass / vol, GAMMA)
			if is_open:
				# past an eighth of the lift curve the port, not the valve, is the throat
				var lift := sin(PI * (phi - VALVE_OPENS) / (VALVE_CLOSES - VALVE_OPENS))
				lift = minf(1.0, 8.0 * lift * lift)
				var p := k * pow(mass / vol, GAMMA)
				var pipe := P_ATM + valve_p
				var hi := maxf(p, pipe)
				var ratio := minf(p, pipe) / hi
				var psi := 0.67
				if ratio > 0.54:
					var q := (ratio - 0.54) / 0.46
					psi *= sqrt(maxf(1.0 - q * q, 0.0))
				var temp := p * vol / (mass * GAS_R)
				var raw := VALVE_AREA * lift * hi * psi / sqrt(GAS_R * temp) / rho
				# implicit in the pressures of pipe and cylinder: stable at any
				# valve lift, also with the piston at the top
				var g := raw / maxf(absf(p - pipe), 300.0)
				u = g * (p - P_ATM - 2.0 * at_valve) / (1.0 + g * (z + GAMMA * p * rho * dt / mass))
				mass = maxf(mass - rho * u * dt, 1e-6)
		else:
			is_open = false
		pos = (pos + 1) & MASK
		out[pos] = at_valve * 0.97 + z * u
		if pop_step < pop_steps:
			var w := sin(PI * pop_step / pop_steps)
			out[pos] += pop_pressure * w * w
			pop_step += 1
		valve_p = out[pos] + at_valve
		# open mouth: inverted reflection, the rest leaves
		# (the jet tears the reflected wave apart: little is left of it while
		# the gas rushes out, so each shot stays short and dry)
		var keep := 1.0 - 0.8 * minf(absf(last_flow) / area / C_AIR, 1.0)
		refl += (-at_mouth * keep - refl) * mouth_lp
		back[pos] = refl
		var flow := (at_mouth - refl) / z
		rad += ((flow - last_flow) * gain - rad) * rad_lp
		last_flow = flow
		# the sample is the mean of its steps
		var i := s / SUBSTEPS + delay
		buf[i] += rad / SUBSTEPS
		if s % SUBSTEPS == 0:
			# jet noise: pressure ~ velocity^4 (Lighthill), ~ velocity^1.5 once
			# the jet is supersonic
			var mach := minf(absf(flow) / area / C_AIR, 1.8)
			peak = maxf(peak, mach)
			noise += (rng.randf_range(-1.0, 1.0) - noise) * 0.5
			var jet := mach * mach * mach * mach if mach < 1.0 else pow(mach, 1.5)
			buf[i] += noise * jet * JET_NOISE / distance
	peak_mach = peak
	c.pop_step = pop_step
	c.arriving = arriving
	c.open = is_open
	c.mass = mass
	c.k = k
	c.valve_p = valve_p
	c.refl = refl
	c.flow = last_flow
	c.rad = rad
	c.noise = noise
	c.out = out
	c.back = back
	c.pos = pos
	return buf
