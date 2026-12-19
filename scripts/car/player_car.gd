class_name PlayerCar
extends RigidBody3D
## Player car: RigidBody3D with raycast spring suspension on 4 wheels,
## simple slip-based tyre forces, rear-wheel drive, brakes, boost and damage.
## Car forward is -Z.

signal landed(strength: float)
signal impacted(strength: float)

const WHEELS := CarModel.WHEEL_POS
const WHEEL_R := CarModel.WHEEL_R
const MASK_ENV := TrackNode.LAYER_ROAD | TrackNode.LAYER_WALL | TrackNode.LAYER_GROUND
const LANDING_COOLDOWN := 0.25
## Bottom of the tyre hitboxes above the wheel centre (m).
const WHEEL_BOX_LIFT := 0.15
## Traction control/ABS: share of the friction circle kept for the side
## force (1 = all of it; slightly less keeps some braking while sliding).
const TC_LATERAL_RESERVE := 0.9
const MAX_SANE_SPEED := 120.0   # m/s
## Spin limit and rotational damping (1/s) of the body. With the pitch assist
## on they also steady the car (a crooked take-off settles in the air); with
## it off the car flies as physics has it: the damping is about what the air
## does to a spinning car, the limit only catches solver blow-ups.
const MAX_SPIN := 12.0          # rad/s
const MAX_SPIN_FREE := 40.0
const ANGULAR_DAMP := 0.5
const ANGULAR_DAMP_FREE := 0.02

static var debug := OS.get_cmdline_user_args().has("--debug")

## Debug output only for the car with verbose = true (the player's).
var verbose := false
## Online opponent's copy (RemoteDriver): damage comes from the network.
var remote := false
var tuning: CarTuning
var damage: DamageModel
var input := {"steer": 0.0, "throttle": 0.0, "brake": 0.0, "boost": false}
var controls_enabled := true
var boost_units := 0
var boosting := false
var reverse := false
var steer_angle := 0.0
var speed := 0.0
var grounded := 0
var on_ground_plane := false
var airtime := 0.0
## Fell off the road: no flight alignment, the car tumbles as it comes.
var off_road := false
## Dropped by the crane: no flight alignment until a wheel touches down (it
## falls with the swing it had, a sideways drop must not tip the nose).
var crane_drop := false
## Flight pitch assist on (Settings.pitch_assist; online: the offer's rule).
## Off: no flight alignment, hardly any rotational damping, no spin limit.
var pitch_assist := true:
	set(on):
		pitch_assist = on
		angular_damp = ANGULAR_DAMP if on else ANGULAR_DAMP_FREE
var _wheel_boxes: Array[CollisionShape3D] = []
var engine_load := 0.0
## Engine speed and automatic gearbox (drive and sound).
var drivetrain: Drivetrain

var wheel_comp := PackedFloat32Array([0, 0, 0, 0])
var wheel_contact := [false, false, false, false]
## Wheel rotation angle (rad) and angular velocity (rad/s) per wheel.
## On the ground the wheel rolls without slip on its real radius
## (omega = v / r); in the air it keeps spinning, slowed by bearing friction,
## the driven rear wheels spun up by the engine.
var wheel_spin := PackedFloat32Array([0, 0, 0, 0])
var wheel_omega := PackedFloat32Array([0, 0, 0, 0])
## Distance rolled by the left front wheel (debug check: equals distance driven).
var rolled_distance := 0.0
## How hard the tyres slide (m/s, mean over the 4 wheels): sliding speed of
## each wheel that is asked for more than its grip.
var slip_speed := 0.0
## Per wheel: its sliding speed (m/s) and the load on it (N, 0 in the air) -
## what drives its squeal.
var wheel_slide := PackedFloat32Array([0, 0, 0, 0])
var wheel_load := PackedFloat32Array([0, 0, 0, 0])
## For force feedback: side force of the front tyres (N, + = towards the car's
## right), how much of their grip it uses (1 = at the limit, more = sliding)
## and how fast their suspension moves (m/s, road bumps).
var front_side_force := 0.0
var front_grip_use := 0.0
var front_susp_speed := 0.0

var _boost_timer := 0.0
var _prev_vel := Vector3.ZERO
var _expected_dv := Vector3.ZERO
var _landing_cd := PackedFloat32Array([0, 0, 0, 0])
var _skip_impact := 2
var _impact_suppress := 0.0
## A parachute hangs on the car (no flight pitch assist then) and the force
## of its line this step (world, and where it pulls).
var chute_attached := false
## The engine runs (started when the crane swings the car in over the road,
## stopped when the parachute is fired): without it no drive, no boost.
var engine_on := true
var _ext_force := Vector3.ZERO
var _ext_at := Vector3.ZERO
var touchdown_normal := Vector3.UP


func setup(t: CarTuning, holes: int) -> void:
	tuning = t
	drivetrain = Drivetrain.new(t.final_drive)
	mass = t.mass
	damage = DamageModel.new(holes)
	damage.hole_threshold = t.hole_threshold
	collision_layer = TrackNode.LAYER_CAR
	collision_mask = MASK_ENV | TrackNode.LAYER_CAR
	continuous_cd = true
	can_sleep = false
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.3, -0.28)   # ~0.5 m above the road: low buggy
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = ANGULAR_DAMP if pitch_assist else ANGULAR_DAMP_FREE
	var pm := PhysicsMaterial.new()
	pm.friction = 0.5
	pm.bounce = 0.05
	physics_material_override = pm

	var chassis := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2, 0.5, 4.5)
	chassis.shape = box
	chassis.position = Vector3(0, 0.05, -0.2)
	add_child(chassis)
	var cage := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(1.0, 0.75, 1.3)
	cage.shape = cbox
	cage.position = Vector3(0, 0.85, 0.9)
	add_child(cage)
	var eng := CollisionShape3D.new()
	var ebox := BoxShape3D.new()
	ebox.size = Vector3(0.6, 0.4, 1.2)
	eng.shape = ebox
	eng.position = Vector3(0, 0.4, -0.95)
	add_child(eng)
	# wheels: upper part of each tyre (from WHEEL_BOX_LIFT above the wheel
	# centre to its top), so cars and walls hit the tyres. The boxes move with
	# the suspension (_place_wheel_box), so they stay r + lift above the road
	# under their wheel; the road itself is touched only by the rays.
	for w in 4:
		var r: float = WHEEL_R[w]
		var wheel := CollisionShape3D.new()
		var wbox := BoxShape3D.new()
		wbox.size = Vector3(CarModel.WHEEL_W[w], r - WHEEL_BOX_LIFT, r * 1.8)
		wheel.shape = wbox
		add_child(wheel)
		_wheel_boxes.append(wheel)
		_place_wheel_box(w, t.suspension_rest - (CarModel.RIDE_HEIGHT - r))


## Wheel hitbox w for the wheel centre (rest - comp) below its mount. Only
## moved when the wheel travelled > 2 cm (a moved shape rebuilds the body).
func _place_wheel_box(w: int, comp: float) -> void:
	var r: float = WHEEL_R[w]
	var p: Vector3 = WHEELS[w]
	var y := -(tuning.suspension_rest - comp) + (r + WHEEL_BOX_LIFT) * 0.5
	var box: CollisionShape3D = _wheel_boxes[w]
	if absf(box.position.y - y) > 0.02 or box.position.x != p.x:
		box.position = Vector3(p.x, y, p.z)


func teleport(xform: Transform3D) -> void:
	global_transform = xform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_vel = Vector3.ZERO
	_expected_dv = Vector3.ZERO
	_skip_impact = 3
	off_road = false
	for w in 4:
		wheel_comp[w] = 0.0
		wheel_contact[w] = false
	reset_physics_interpolation()


func hold(on: bool) -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = on
	_skip_impact = 3
	# on the crane: drawn at its exact pose each step, as the chains, the
	# hook and the view are (interpolated it would trail them and shake)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if on else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	if not on:
		reset_physics_interpolation()
	if not on:
		# dropped from rest: a held (kinematic) car that was moved picks up
		# the implied velocity of the move, which must not carry over
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO


func is_wrecked() -> bool:
	return damage.is_wrecked


func _physics_process(dt: float) -> void:
	if freeze:
		_prev_vel = Vector3.ZERO
		# on the crane: in neutral, the throttle only revs the engine; first
		# gear is in for the start
		_drivetrain_controls(input)
		drivetrain.gear = 0
		drivetrain.update(dt, 0.0, float(input.get("throttle", 0.0)) if engine_on else 0.0, 0.0, false)
		return
	var st := global_transform
	var b := st.basis
	var up := b.y.normalized()
	var fwd := -b.z.normalized()
	var com := st * center_of_mass
	# guard against solver blow-ups (deep penetration into near-vertical faces)
	if linear_velocity.length() > MAX_SANE_SPEED:
		linear_velocity = linear_velocity.limit_length(MAX_SANE_SPEED * 0.5)
	var max_spin := MAX_SPIN if pitch_assist else MAX_SPIN_FREE
	if angular_velocity.length() > max_spin:
		angular_velocity = angular_velocity.limit_length(max_spin)
	speed = linear_velocity.dot(fwd)

	_check_impact()

	var ctl := input if controls_enabled and not damage.is_wrecked else {"steer": 0.0, "throttle": 0.0, "brake": 0.4, "boost": false}
	var throttle: float = ctl["throttle"] if engine_on else 0.0
	var brk: float = ctl["brake"]

	# steering, less lock at speed
	if ctl.get("direct", false):
		# steering wheel: 1:1 linear, wheel end stop = road-wheel end stop
		steer_angle = float(ctl["steer"]) * deg_to_rad(tuning.max_steer_deg)
	else:
		# keyboard / autopilot: smoothed, less lock at speed
		var lock := deg_to_rad(lerpf(tuning.max_steer_deg, tuning.high_speed_steer_deg,
				clampf(absf(speed) / tuning.steer_falloff_speed, 0.0, 1.0)))
		steer_angle = move_toward(steer_angle, float(ctl["steer"]) * lock, deg_to_rad(240.0) * dt)

	# reverse gear: brake while (almost) stopped
	if brk > 0.2 and throttle < 0.1 and speed < 0.8:
		reverse = true
	elif throttle > 0.1 or speed > 2.0:
		reverse = false

	# boost
	boosting = false
	if ctl["boost"] and boost_units > 0 and grounded >= 2 and throttle > 0.1 and not reverse:
		boosting = true
		_boost_timer += dt
		if _boost_timer >= tuning.boost_unit_time:
			_boost_timer -= tuning.boost_unit_time
			boost_units -= 1

	var rear: bool = wheel_contact[2] or wheel_contact[3]
	var omega := (wheel_omega[2] + wheel_omega[3]) * 0.5
	if wheel_contact[2] != wheel_contact[3]:
		omega = wheel_omega[2] if wheel_contact[2] else wheel_omega[3]
	# (in reverse the brake pedal is the throttle)
	_drivetrain_controls(ctl)
	if reverse:
		drivetrain.gear = 0
	var grip_force := tuning.grip * (wheel_load[2] + wheel_load[3])
	drivetrain.hold = boosting and tuning.engine_torque * tuning.boost_factor * Drivetrain.torque(drivetrain.rpm) \
			* drivetrain.ratio() / float(WHEEL_R[2]) > grip_force
	drivetrain.update(dt, omega, brk if reverse and engine_on else throttle, 0.0 if reverse else brk, rear)

	var drive := 0.0
	if reverse:
		drive = -tuning.reverse_force * drivetrain.engaged * brk * maxf(0.0, 1.0 - pow(maxf(-speed, 0.0) / tuning.reverse_top_speed, 2.0))
		brk = 0.0
	else:
		var torque := tuning.engine_torque * (tuning.boost_factor if boosting else 1.0)
		drive = torque * drivetrain.push * drivetrain.ratio() / float(WHEEL_R[2])
	engine_load = throttle

	var space := get_world_3d().direct_space_state
	var total := Vector3.ZERO
	var max_load := tuning.mass * 9.81 * 1.6
	var new_grounded := 0
	var slip_sum := 0.0
	var front_fy := 0.0
	var front_use := 0.0
	var front_susp := 0.0
	on_ground_plane = false
	var rear_contacts := 0
	var hits := []
	for w in 4:
		var mount: Vector3 = st * WHEELS[w]
		var ray_len: float = tuning.suspension_rest + float(WHEEL_R[w])
		var q := PhysicsRayQueryParameters3D.create(mount, mount - up * ray_len, MASK_ENV, [get_rid()])
		var hit := space.intersect_ray(q)
		hits.append(hit)
		if not hit.is_empty() and w >= 2:
			rear_contacts += 1

	for w in 4:
		_landing_cd[w] = maxf(0.0, _landing_cd[w] - dt)
		var hit: Dictionary = hits[w]
		var mount: Vector3 = st * WHEELS[w]
		var ray_len: float = tuning.suspension_rest + float(WHEEL_R[w])
		if hit.is_empty():
			wheel_comp[w] = 0.0
			wheel_contact[w] = false
			wheel_slide[w] = 0.0
			wheel_load[w] = 0.0
			_place_wheel_box(w, 0.0)
			var om := wheel_omega[w] * maxf(0.0, 1.0 - 0.4 * dt)
			if w >= 2:
				om += (throttle * tuning.engine_torque * 0.0072 - brk * 60.0 * signf(om)) * dt
			wheel_omega[w] = om
			wheel_spin[w] += om * dt
			continue
		new_grounded += 1
		var collider = hit["collider"]
		if collider is CollisionObject3D and (collider as CollisionObject3D).collision_layer == TrackNode.LAYER_GROUND:
			on_ground_plane = true
		var p: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var comp := ray_len - mount.distance_to(p)
		var pv := linear_velocity + angular_velocity.cross(p - com)
		var approach := -pv.dot(normal)
		var comp_vel := approach if not wheel_contact[w] else (comp - wheel_comp[w]) / dt
		if not wheel_contact[w] and approach > 2.5 and _landing_cd[w] <= 0.0 and grounded > 0:
			_landing_cd[w] = LANDING_COOLDOWN
			landed.emit(approach * 0.5)
		if grounded == 0 and new_grounded == 1:
			touchdown_normal = normal
		wheel_comp[w] = comp
		wheel_contact[w] = true
		_place_wheel_box(w, comp)

		var damp := tuning.damping if comp_vel > 0.0 else tuning.damping_rebound
		var fs := tuning.spring * comp + damp * comp_vel
		var stop_start := tuning.suspension_rest * 0.85
		if comp > stop_start:
			fs += tuning.bump_stop * (comp - stop_start) * (1.0 if comp_vel > 0.0 else tuning.bump_stop_return)
		fs = maxf(fs, 0.0)
		var f_susp := up * fs

		# tyre forces in the contact plane
		var wheel_fwd := fwd
		if w < 2:
			wheel_fwd = fwd.rotated(up, -steer_angle)
		var wf := (wheel_fwd - normal * wheel_fwd.dot(normal)).normalized()
		var wr := wf.cross(normal).normalized()
		var v_long := pv.dot(wf)
		var v_lat := pv.dot(wr)
		var load := minf(fs, max_load)
		# side force from the slip angle (not the sideways speed), so the
		# tyre does not get stiffer the faster the car goes
		var c_alpha := tuning.cornering_stiffness_front if w < 2 else tuning.cornering_stiffness_rear
		var f_lat := -atan2(v_lat, maxf(absf(v_long), tuning.slip_min_speed)) * c_alpha
		var limit := tuning.grip * load
		var f_long := -v_long * tuning.rolling
		if w >= 2 and rear_contacts > 0:
			f_long += drive / rear_contacts
		if brk > 0.0:
			f_long -= clampf(v_long * 2.0, -1.0, 1.0) * tuning.brake_force * brk * 0.25
		wheel_slide[w] = 0.0
		if limit > 0.0:
			# beyond the grip the tyre slides over the road (sound only)
			var sat := Vector2(f_long, f_lat).length() / limit
			var lat_slide := absf(v_lat) * smoothstep(0.85, 1.25, sat)
			var long_slide := absf(v_long) * clampf(1.0 - limit / maxf(absf(f_long), 1.0), 0.0, 1.0) * 0.5
			wheel_slide[w] = sqrt(lat_slide * lat_slide + long_slide * long_slide)
			slip_sum += wheel_slide[w]
		wheel_load[w] = load
		if tuning.traction_control and limit > 0.0:
			var lat_share := minf(absf(f_lat) / limit, 1.0)
			var avail := limit * sqrt(1.0 - TC_LATERAL_RESERVE * lat_share * lat_share)
			f_long = clampf(f_long, -avail, avail)
		var f := Vector2(f_long, f_lat)
		if w < 2 and limit > 0.0:
			front_use = maxf(front_use, f.length() / limit)
		if f.length() > limit:
			f = f * (limit / f.length())
		if w < 2:
			front_fy += f.y
			front_susp += absf(comp_vel) * 0.5
		var f_tyre := wf * f.x + wr * f.y
		var force := f_susp + f_tyre
		apply_force(force, p - global_position)
		total += force
		wheel_omega[w] = v_long / float(WHEEL_R[w])
		wheel_spin[w] += wheel_omega[w] * dt
		if w == 0:
			rolled_distance += absf(wheel_omega[w]) * float(WHEEL_R[w]) * dt

	# anti-roll bars
	for axle in [[0, 1], [2, 3]]:
		var l: int = axle[0]
		var r: int = axle[1]
		if wheel_contact[l] and wheel_contact[r]:
			var diff := (wheel_comp[l] - wheel_comp[r]) * tuning.anti_roll
			apply_force(up * diff, st * WHEELS[l] - global_position)
			apply_force(-up * diff, st * WHEELS[r] - global_position)

	if grounded == 0 and new_grounded > 0 and airtime > 0.2:
		_touchdown()
	grounded = new_grounded
	slip_speed = slip_sum / 4.0
	front_side_force = front_fy
	front_grip_use = front_use
	front_susp_speed = front_susp
	if grounded == 0:
		airtime += dt
		if pitch_assist and not off_road and not crane_drop and not chute_attached:
			_align_to_flight(b, dt)
	else:
		airtime = 0.0
		crane_drop = false

	var drag_f := -linear_velocity * linear_velocity.length() * tuning.drag
	apply_central_force(drag_f)
	total += drag_f
	# a parachute's line: one of our own forces, no impact
	if _ext_force != Vector3.ZERO:
		apply_force(_ext_force, _ext_at - global_position)
		total += _ext_force
		_ext_force = Vector3.ZERO

	_expected_dv = (total / mass + Vector3.DOWN * 9.81 * gravity_scale) * dt
	_prev_vel = linear_velocity


func _drivetrain_controls(ctl: Dictionary) -> void:
	drivetrain.paddle_up = ctl.get("shift_up", false)
	drivetrain.paddle_down = ctl.get("shift_down", false)
	drivetrain.clutch = ctl.get("clutch", 0.0)


## A force from outside this step (a parachute's line), pulling at the
## world point at; counted as one of the car's own forces (no impact).
func external_force(f: Vector3, at: Vector3) -> void:
	_ext_force += f
	_ext_at = at


## In the air the car pitches into its flight direction (tangent of the
## parabola): the nose follows the velocity vector, turning about the car's
## own cross axis only. Roll and yaw stay free (they keep what the car took
## off with). Very slow falls (e.g. sliding off the edge) only get the nose
## levelled.
func _align_to_flight(b: Basis, dt: float) -> void:
	if airtime < tuning.air_align_delay:
		return
	var v := linear_velocity
	var dir := v.normalized()
	if v.length() < tuning.air_align_min_speed:
		dir = Vector3(-b.z.x, 0.0, -b.z.z).normalized()
		if dir.length() < 0.1:
			return
	# limit pitch so a near-vertical fall does not flip the car on its nose
	var max_pitch := deg_to_rad(tuning.air_align_max_pitch)
	var flat := Vector2(dir.x, dir.z).length()
	var pitch := clampf(atan2(dir.y, flat), -max_pitch, max_pitch)
	var heading := Vector3(dir.x, 0.0, dir.z).normalized() if flat > 0.05 else Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	dir = heading * cos(pitch) + Vector3.UP * sin(pitch)
	# pitch error: the flight direction in the car's plane of symmetry
	# against its nose, about its cross axis
	var side := b.x.normalized()
	var fwd := -b.z.normalized()
	var in_plane := dir - side * dir.dot(side)
	if in_plane.length() < 0.1:
		return   # flying sideways: no pitch to follow
	in_plane = in_plane.normalized()
	var error := atan2(side.dot(fwd.cross(in_plane)), fwd.dot(in_plane))
	var desired := error * tuning.air_align_rate
	# feed-forward: the parabola turns at w = v x g / |v|^2 (removes the lag)
	if v.length() >= tuning.air_align_min_speed:
		desired += side.dot(v.cross(Vector3.DOWN * 9.81 * gravity_scale)) / v.length_squared()
	var w_pitch := angular_velocity.dot(side)
	angular_velocity += side * (lerpf(w_pitch, desired, clampf(dt * tuning.air_align_blend, 0.0, 1.0)) - w_pitch)
	if debug and verbose and Engine.get_physics_frames() % 15 == 0:
		print("[Air] t=%.2fs flight angle %+.1f deg, car pitch %+.1f deg, roll %+.1f deg, pitch error %.1f deg" % [airtime, rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length())), rad_to_deg(asin(clampf(-b.z.y, -1.0, 1.0))), rad_to_deg(atan2(b.x.y, b.y.y)), rad_to_deg(error)])


## Velocity change not explained by our own forces and gravity = collision.
## One damage evaluation per landing, from the speed into the road surface.
func _touchdown() -> void:
	var v_n := -linear_velocity.dot(touchdown_normal)
	landed.emit(v_n)
	_impact_suppress = 0.35
	if v_n > tuning.landing_damage_speed:
		_damage(minf((v_n - tuning.landing_damage_speed) * tuning.landing_damage_factor, tuning.max_hit_damage), "landing v_n=%.1f air=%.2fs" % [v_n, airtime])


func _check_impact() -> void:
	_impact_suppress = maxf(0.0, _impact_suppress - get_physics_process_delta_time())
	if _skip_impact > 0:
		_skip_impact -= 1
		return
	if _impact_suppress > 0.0:
		return
	var unexplained := (linear_velocity - _prev_vel) - _expected_dv
	var m := unexplained.length()
	if m > MAX_SANE_SPEED:
		return    # solver glitch, not a real crash (velocity is clamped below)
	if m > tuning.impact_threshold:
		impacted.emit(m)
		_damage(minf((m - tuning.impact_threshold) * tuning.impact_damage_factor, tuning.max_hit_damage), "impact dv=%.1f" % m)


func _damage(amount: float, why := "") -> void:
	if remote:
		return
	var eff := damage.hit(amount)
	if debug and verbose:
		print("[Car] damage %.3f (%s) speed=%.1f crack=%.3f holes=%d pos=%s" % [eff, why, speed, damage.crack, damage.holes, global_position])
