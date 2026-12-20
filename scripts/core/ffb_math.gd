class_name FfbMath
## Force feedback model: the car's state -> the forces on the steering wheel
## rim. Forces are -1..1 with + = to the right (driver's view); spring and
## damper are 0..1 (centre = straight wheel). The Ffb autoload sends them to
## the native helper.

## Aligning torque at the static front grip limit (the tyres pull the wheel
## back towards the direction of travel).
const ALIGN_GAIN := 0.9
const ALIGN_MAX := 0.85
## Pneumatic trail fades as the front tyres reach their grip limit: the
## wheel goes light when the front slides.
const LIGHT_FROM := 0.85
const LIGHT_TO := 1.3
const LIGHT_KEEP := 0.25
## Kick on landings / impacts: alternating push, period and length (s).
const KICK_PERIOD := 0.045
const KICK_TIME := 0.16
## Engine vibration: at idle, and added at full power (the boost gives more).
const ENGINE_IDLE := 0.04
const ENGINE_POWER := 0.22
const ENGINE_MAX := 0.5


## Forces while driving. s: speed (m/s, signed), grounded (wheels on the
## ground), side_force (front tyres, N, + = right), ref_force (static front
## grip limit, N), grip_use, susp_speed (m/s), off_road, active (false when
## wrecked or held).
static func drive(s: Dictionary) -> Dictionary:
	var speed := absf(float(s.get("speed", 0.0)))
	var grounded := int(s.get("grounded", 0))
	if not bool(s.get("active", true)):
		return {"constant": 0.0, "spring": 0.3, "damper": 0.2, "rumble": 0.0, "rumble_hz": 20.0}
	if grounded == 0:
		# in the air: wheels unloaded, only a little friction
		return {"constant": 0.0, "spring": 0.0, "damper": 0.05, "rumble": 0.0, "rumble_hz": 20.0}
	var ref := maxf(float(s.get("ref_force", 1.0)), 1.0)
	var light := 1.0 - (1.0 - LIGHT_KEEP) * smoothstep(LIGHT_FROM, LIGHT_TO, float(s.get("grip_use", 0.0)))
	var align := -float(s.get("side_force", 0.0)) / ref * ALIGN_GAIN * light
	align *= smoothstep(0.3, 3.0, speed)
	align = clampf(align, -ALIGN_MAX, ALIGN_MAX)
	# parking: heavy wheel; at speed the aligning torque does the centring
	var slow := 1.0 - smoothstep(1.0, 10.0, speed)
	var spring := 0.06 + 0.1 * slow
	var damper := 0.12 + 0.25 * slow
	var moving := smoothstep(1.0, 5.0, speed)
	var rumble := clampf(float(s.get("susp_speed", 0.0)) * 0.15, 0.0, 0.35) * moving
	if bool(s.get("off_road", false)):
		rumble = maxf(rumble, 0.18 * smoothstep(2.0, 12.0, speed))
	var hz := clampf(8.0 + speed * 0.6, 8.0, 45.0)
	return {"constant": align, "spring": spring, "damper": damper, "rumble": rumble, "rumble_hz": hz}


## The running V8 in the rim: as strong as the power it is asked for, at the
## frequency of its firing (the one heard, V8Model). load: 0..1 as the
## cylinders feel it, boost: factor on the power.
static func engine(rpm: float, load: float, boost := 1.0) -> Dictionary:
	var power := clampf(load, 0.0, 1.0) * Drivetrain.power(rpm) * boost
	return {"engine": minf(ENGINE_IDLE + ENGINE_POWER * power, ENGINE_MAX), "engine_hz": V8Model.firing_hz(rpm)}


## Menus and pauses: a gentle centring spring.
static func idle() -> Dictionary:
	return {"constant": 0.0, "spring": 0.35, "damper": 0.1, "rumble": 0.0, "rumble_hz": 20.0}


## Push of a kick t seconds after it started (amp 0..1): alternating, decaying.
static func kick(t: float, amp: float) -> float:
	if t < 0.0 or t >= KICK_TIME:
		return 0.0
	var side := 1.0 if int(t / KICK_PERIOD) % 2 == 0 else -1.0
	return side * amp * (1.0 - t / KICK_TIME)


## Kick amplitude for a landing / impact strength (m/s into the surface).
static func kick_amp(strength: float) -> float:
	return clampf(strength / 12.0, 0.15, 0.9)


## Scale by the user's strength (0..1) and clamp for the helper.
static func scaled(f: Dictionary, strength: float) -> Dictionary:
	var k := clampf(strength, 0.0, 1.0)
	return {
		"constant": clampf(float(f["constant"]) * k, -1.0, 1.0),
		"spring": clampf(float(f["spring"]) * k, 0.0, 1.0),
		"damper": clampf(float(f["damper"]) * k, 0.0, 1.0),
		"rumble": clampf(float(f["rumble"]) * k, 0.0, 1.0),
		"rumble_hz": float(f["rumble_hz"]),
		"engine": clampf(float(f.get("engine", 0.0)) * k, 0.0, 1.0),
		"engine_hz": float(f.get("engine_hz", 50.0)),
	}
