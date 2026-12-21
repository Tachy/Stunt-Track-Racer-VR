class_name Race
extends Node3D
## One race: track, player car, opponents, crane start ("DROP START"),
## lap counting, falling off + crane recovery, damage, boost and the cockpit
## viewpoint for VR. Opponents (Rival) are the same physical cars (PlayerCar)
## as the player's, driven by an AiDriver instead of wheel and pedals - one
## (request "opponent") or a field of up to 8 ("opponents") - or, online
## (req["online"]), by the other player's car state over the network
## (RemoteDriver); the server sets the drop time and decides the winner.

signal finished(result: Dictionary)

const LAPS := 3
const START_S := 8.0
## Test drive from the editor with a point selected (request "start_x", its
## profile x): the car starts this far before it (where the crane may put
## it down, see TrackPath.recovery_s).
const TEST_RUNUP := 200.0
const START_LAT := 2.4
const HOLD_HEIGHT := 1.5
## Two cars on cranes closer than this (m along the track) are set down side
## by side: symmetric at +-CRANE_SIDE_LAT, or CRANE_BESIDE next to a held car.
const CRANE_NEAR := 15.0
const CRANE_SIDE_LAT := 1.6
const CRANE_BESIDE := 3.2
const CRANE_MAX_LAT := 3.4
const END_DELAY := 4.5
const SILENT := 0.6           # s without news of a computer car: it is driven here
const FINAL_SHOWN := 12.0     # s the complete ranking of an online field stays
## A field: held cars are soft (the others drive under them) until no car is
## this close; nobody is dropped with one coming along within ROAD_FREE m.
const SOFT_DIST := 5.0
const SOFT_SIDE := 2.7
const ROAD_FREE := 45.0

var req: Dictionary
var def: Dictionary
var path: TrackPath
var track: TrackNode
var tuning: CarTuning
var car: PlayerCar
var car_model: CarModel
var dashboard: Dashboard
var banner: Panel3D
var crane: Crane
var engine: EngineSynth
var _refused := 0           # Drivetrain.refused, heard so far
var wind: WindSynth
var _wind_pos := Vector3.INF      # car position last frame (its speed through the air)
var squeal: TyreSquealSynth
var ptrack: CarTracker

## The opponents (Rival): none, one, or a field (request "opponents").
var rivals: Array[Rival] = []
## The only one of a race one against one (also online), else null.
var opp: Rival
var _grid: Array = []         # places of a field (StartGrid), the player's last
var _trackers: Array[CarTracker] = []      # of all cars, the player's first
var _soft: Array[PlayerCar] = []           # dropped, but not solid yet (a car too close)

# online: req["online"] = {slot, host, cars: [{driver, name, color}]}
var online := false
var _my_slot := 0
var _net_drop := -1.0         # our drop on the server clock (s): race clock zero, -1 until then
var _net_order: Array = []    # places in the order of the race from the server,
var _net_settled := 0         # ... the first so many are final
var _lost := false            # no connection any more: what is here drives on
var _coasting := false        # over the line: the computer drives our car on
var _table: Panel3D           # the ranking after our race in a field
var _table_time := 0.0
var _final_time := 0.0
## debug: position errors of the others' cars
var _err_sum := 0.0
var _err_n := 0
var _err_worst := 0.0
# light inside tunnels
var _sun: DirectionalLight3D
var _world_env: Environment
var _sun_energy := 1.0
var _ambient_energy := 1.0
var _latency := -1.0          # age of the opponent's data on arrival (s), -1 = unknown

var state := "hold"
var state_time := 0.0
var race_time := 0.0
var message := ""
## Jump assist of the player (its button held in the last metres before a
## take-off: steering onto the road, then straight).
var _align: JumpAlign
## The player's parachute (its button in the air).
var _chute: ChuteSlot
const CHUTE_CUT_TIME := 0.3


## A car's parachute in the race: fired once a flight, cut away
## CHUTE_CUT_TIME after the touchdown.
class ChuteSlot:
	var chute: Parachute
	var fired := false        # in this flight already
	var ground := 0.0         # s on the ground since

	func _init(c: Parachute) -> void:
		chute = c


## A car this far (m) below the road beside it has fallen off it.
const FALL_BELOW := 1.5
var opp_finished_first := false
var _player_finish := -1.0     # race time at the end of the player's last lap
var result := {}
var autopilot := false
var _chase := OS.get_cmdline_user_args().has("--chase")
var _overview := OS.get_cmdline_user_args().has("--overview")
## debug: a fixed view onto the first tunnel portal (--view-portal[=<side>])
## or onto the start of the first cut (--view-cut[=<side>]); side -1/1 =
## from the left/right, 0 = down the road; --view-wall[=<side>,<n>]: onto
## the n-th vertical wall of a pit or ski jump
var _view_portal := ""
var _view_cut := ""
var _view_wall := ""

## Pose the crane holds the car in. While held the view uses it instead of the
## interpolated transform, which lags a few frames behind a teleport.
var _held_xf := Transform3D()
var _rng := RandomNumberGenerator.new()
var _pause_panel: Panel3D
# best laps (LapRecords): every lap is recorded, a better one saved; in
# practice without an opponent the best one drives along
var _keep_laps := false
var _lap_drive := LapDrive.new()
var _best := {}               # {time, assist, drive}
var _gold := -1.0
var _medal := 0
var _ghost: GhostCar
var _ghost_of: LapDrive       # another player's lap (Leaderboard), null: the own best
var _lap_from := 0.0          # progress and place on the lap at its start
var _lap_from_s := 0.0
var _save_task := -1
var _pause_sel := 0
var _banner_text := ""
var _ap: AiDriver
var _ground_dist := 0.0   # debug: path distance driven with wheel 0 on the ground
var _accept_pressed := false
var _lift_at := -1.0          # online: server time both cranes start lifting (START), -1 until then
var _arrived_time := -1.0     # state_time the player's car may be dropped from

const PAUSE_ITEMS := ["CONTINUE", "RETIRE"]


func _init(request: Dictionary) -> void:
	req = request
	name = "Race"


func _ready() -> void:
	_rng.randomize()
	autopilot = OS.get_cmdline_user_args().has("--autopilot")
	online = req.has("online")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view-portal"):
			_view_portal = a.get_slice("=", 1) if "=" in a else "1"
		if a.begins_with("--view-cut"):
			_view_cut = a.get_slice("=", 1) if "=" in a else "1"
		if a.begins_with("--view-wall"):
			_view_wall = a.get_slice("=", 1) if "=" in a else "1"
	Sfx.stop_music()
	def = TrackLibrary.get_def(req["track"])
	path = TrackPath.new(def)
	_align = JumpAlign.new(path)
	track = TrackNode.new().build(path)
	add_child(track)
	add_child(SpeedSigns.new().build(path, Settings.speed_kmh))
	EnvironmentBuilder.build(self, def["theme"], path.bounds(), path.ground_holes())
	# our own sun (the group may still hold the menu's, freed right after)
	_sun = get_node("Sun") as DirectionalLight3D
	_world_env = (get_node("WorldEnvironment") as WorldEnvironment).environment
	_sun_energy = _sun.light_energy
	_ambient_energy = _world_env.ambient_light_energy

	tuning = CarTuning.standard()
	tuning.max_steer_deg = Settings.max_wheel_angle_deg
	car = PlayerCar.new()
	car.name = "PlayerCar"
	car.setup(tuning, int(req.get("holes", 0)))
	add_child(car)
	car.boost_units = def["boost"]
	car.pitch_assist = req.get("pitch_assist", Settings.pitch_assist)
	# the driver's head only where the camera is not in it (debug outside views)
	var outside := _chase or _overview or _view_portal != "" or _view_cut != "" or _view_wall != ""
	car_model = CarModel.new().build(Palette.PLAYER_BODY, true, outside)
	_lit_by_tunnel_lamps(car_model)
	car.add_child(car_model)
	dashboard = Dashboard.new()
	car_model.dashboard_anchor.add_child(dashboard)
	if XrManager.xr_active:
		# VR: half its height higher, in its own (tilted) plane
		dashboard.position.y += Dashboard.SIZE.y * 0.5
	banner = Panel3D.new().setup(Vector2i(512, 96), Vector2(0.8, 0.15))
	banner.position = Vector3(0, 1.05, -1.7)
	banner.visible = false
	car_model.add_child(banner)
	engine = EngineSynth.new().setup(false, -4.0)
	car.add_child(engine)
	wind = WindSynth.new().setup(-6.0)
	car.add_child(wind)
	squeal = TyreSquealSynth.new().setup(false, -2.0)
	car.add_child(squeal)
	car.landed.connect(_on_landed)
	car.impacted.connect(_on_impact)
	Ffb.car = car
	car.landed.connect(Ffb.kick)
	car.impacted.connect(Ffb.kick)
	car.landed.connect(func(_v: float) -> void: _stall_on_ground(car, ptrack))
	car.impacted.connect(func(_v: float) -> void: _stall_on_ground(car, ptrack))
	car.damage.wrecked.connect(_on_wrecked)
	car.damage.hole_added.connect(func(): Sfx.play("crash", 0.0, 0.8))

	crane = Crane.new()
	add_child(crane)
	var pc := Parachute.new(car)
	add_child(pc)
	_chute = ChuteSlot.new(pc)

	car.verbose = true
	var profile := AiProfile.compute(path)
	var floors := AiProfile.floors(path)
	var start_s := START_S
	if req.has("start_x"):
		start_s = path.recovery_s(path.s_arr[path._index_at_x(float(req["start_x"]))] - TEST_RUNUP)
	var lat := 0.0
	var start_lat := minf(START_LAT, path.half_width[path.index_at_s(start_s)] * 0.5)
	var who := []
	if online:
		# everybody but us, in the order of the grid
		_my_slot = int(req["online"]["slot"])
		for k in req["online"]["cars"].size():
			if k != _my_slot:
				var c: Dictionary = req["online"]["cars"][k]
				var d: Dictionary = c if int(c["driver"]) == NetCodec.HUMAN else Drivers.get_driver(c["driver"])
				who.append(d.merged({"slot": k}))
	else:
		for k in req.get("opponents", [req["opponent"]] if int(req.get("opponent", -1)) >= 0 else []):
			who.append(Drivers.get_driver(k))
	if who.size() == 1:
		lat = start_lat if online and _my_slot == 1 else -start_lat
		opp = Rival.new(self, who[0], online, START_S)
		rivals.append(opp)
		if online:
			opp.slot = who[0]["slot"]
		else:
			_crane_lift(opp.car, opp.crane, START_S, -lat, 1.0)
			opp.drive(profile, floors, -lat)
	elif who.size() > 1:
		_grid = StartGrid.places(path, who.size() + 1)
		var mine := _my_slot if online else _grid.size() - 1
		start_s = _grid[mine][0]
		lat = _grid[mine][1]
		for k in _grid.size() - 1:
			var at: Array = _grid[k if k < mine else k + 1]
			var human: bool = online and who[k].get("driver", -1) == NetCodec.HUMAN
			var rv := Rival.new(self, who[k], online and (human or int(req["online"]["host"]) != _my_slot), at[0])
			rivals.append(rv)
			rv.slot = who[k].get("slot", -1)
			_crane_lift(rv.car, rv.crane, at[0], at[1], 1.0)
			rv.car.collision_layer = 0
			if not human:
				rv.drive(profile, floors, at[1])
				rv.ai.prepare_field()
		car.collision_layer = 0

	_crane_lift(car, crane, start_s, lat, 1.0)
	_held_xf = car.global_transform
	ptrack = CarTracker.new(path, car, start_s)
	_trackers.append(ptrack)
	for rv in rivals:
		_trackers.append(rv.tracker)
	if autopilot:
		_ap = AiDriver.new(ptrack, profile, floors, 0.95, [])
		if rivals.size() > 1:
			_ap.prepare_field()
		_ap.lat = lat
		_ap.lat_target = lat
	_setup_records()
	state = "hold"
	state_time = 0.0

	InputManager.menu_mode = false
	InputManager.back.connect(_on_back)
	InputManager.accept.connect(_on_accept)
	InputManager.nav.connect(_on_nav)
	_update_view()
	if online:
		Net.start_at.connect(_on_net_start)
		Net.opponent_event.connect(_on_net_opponent)
		Net.host_changed.connect(_on_net_host)
		Net.room_closed.connect(_on_net_closed)
		Net.result_received.connect(_on_net_result)
		Net.disconnected.connect(_on_net_lost)
		Net.send_ready()
		message = Lang.t("WAITING FOR OPPONENT" if opp else "WAITING FOR THE OTHERS")
	print("[Race] %s vs %s (pitch assist=%s%s)" % [def["name"], ", ".join(rivals.map(func(rv: Rival) -> String: return rv.shown_name())) if not rivals.is_empty() else "-", car.pitch_assist, ", online" if online else ""])


## Best laps count in every race of the player over the whole lap - not the
## autopilot's (but with --records: testing), not a test drive from the
## middle, not on the lent track of an online opponent.
func _setup_records() -> void:
	var testing := false
	for a in OS.get_cmdline_user_args():
		testing = testing or a.begins_with("--records")
		if a.begins_with("--medal-run"):
			return
	if (autopilot and not testing) or req.has("start_x") or req["track"] == TrackLibrary.SHARED_ID:
		return
	_keep_laps = true
	Net.board.placed.connect(_on_placed)
	_best = LapRecords.load_best(req["track"], def)
	_gold = LapRecords.gold_time(req["track"], def)
	_medal = LapRecords.medal(_best.get("time", -1.0), _gold)
	if rivals.is_empty() and Settings.ghost:
		_ghost_of = Net.board.ghost_drive(req["track"])
		_ghost = GhostCar.new(path, Palette.PLAYER_BODY if _ghost_of == null else Palette.LIGHT_BLUE, tuning.suspension_rest)
		_ghost.max_steer_deg = tuning.max_steer_deg
		_ghost.wheel_range_deg = Settings.wheel_range_deg
		add_child(_ghost)


## A lap begins (at the drop, then over the line): recorded from here on, and
## the ghost starts.
func _begin_lap() -> void:
	_lap_drive = LapDrive.new()
	_lap_from = ptrack.progress
	_lap_from_s = path.delta_s(0.0, ptrack.s)
	if _keep_laps:
		_record_lap()
	if _ghost:
		_ghost.restart(_ghost_of if _ghost_of else _best.get("drive"))


func _record_lap() -> void:
	_lap_drive.add(RemoteDriver.capture(car, race_time - ptrack.lap_start, state))


## The lap just driven is kept if it is the best one so far. Returns what to
## tell about it ("" = nothing).
func _keep_lap(time: float) -> String:
	if not _keep_laps or (not _best.is_empty() and time >= float(_best["time"])):
		return ""
	_lap_drive.add(RemoteDriver.capture(car, time, state))
	_best = {"time": time, "assist": car.pitch_assist, "drive": _lap_drive}
	# in a worker: packing and writing it must not hold up a frame
	_wait_saved()
	_save_task = WorkerThreadPool.add_task(_save_lap.bind(req["track"], def, time, car.pitch_assist, _lap_drive))
	var was := _medal
	_medal = LapRecords.medal(time, _gold)
	if _medal > was:
		return "%s! %s" % [Lang.t(LapRecords.MEDAL_NAMES[_medal]), Dashboard.fmt_time(time)]
	return Lang.t("NEW BEST LAP %s") % Dashboard.fmt_time(time)


static func _save_lap(id: String, d: Dictionary, time: float, assist: bool, drive: LapDrive) -> void:
	if LapRecords.save_best(id, d, time, assist, drive):
		Net.board.add.call_deferred(id)


## A lap of ours got onto the leaderboard.
func _on_placed(track_id: String, place: int, count: int) -> void:
	if track_id == req["track"]:
		_flash(Lang.t("LEADERBOARD: PLACE %d OF %d") % [place, count])


func _wait_saved() -> void:
	if _save_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1


func _exit_tree() -> void:
	_wait_saved()
	get_tree().paused = false
	Ffb.car = null
	Sfx.set_tunnel_echo(0.0)
	if online:
		Net.leave()
		Net.start_at.disconnect(_on_net_start)
		Net.opponent_event.disconnect(_on_net_opponent)
		Net.host_changed.disconnect(_on_net_host)
		Net.room_closed.disconnect(_on_net_closed)
		Net.result_received.disconnect(_on_net_result)
		Net.disconnected.disconnect(_on_net_lost)
	if InputManager.back.is_connected(_on_back):
		InputManager.back.disconnect(_on_back)
		InputManager.accept.disconnect(_on_accept)
		InputManager.nav.disconnect(_on_nav)
	XrManager.set_fade(0.0)


func _hold_transform(s: float, lat: float, height: float) -> Transform3D:
	var i := path.index_at_s(s)
	var f := path.frame_at_s(s)
	var flat := Vector3(-f.basis.z.x, 0, -f.basis.z.z).normalized()
	var basis := Basis.looking_at(flat, Vector3.UP)
	var pos := f.origin + path.right_flat[i] * lat
	pos.y = path.road_height(i, lat) + CarModel.RIDE_HEIGHT + height
	return Transform3D(basis, pos)


## The crane's two poses for a car set down at s, lat: [over the road (drop
## pose), on the ground beside the road on side (-1 left, 1 right)].
func _crane_frames(s: float, lat: float, side: float) -> Array:
	var target := _hold_transform(s, lat, HOLD_HEIGHT)
	var i := path.index_at_s(s)
	var pos := path.frame_at_s(s).origin + path.right_flat[i] * side * (path.half_width[i] + Crane.GROUND_GAP)
	pos.y = CarModel.RIDE_HEIGHT
	return [target, Transform3D(target.basis, pos)]


## Car c starts on the ground beside the road (on the side of lat, else of
## fallback_side) and its crane lifts it over the road to s, lat.
func _crane_lift(c: PlayerCar, cr: Crane, s: float, lat: float, fallback_side: float) -> void:
	var side := signf(lat) if absf(lat) > 0.1 else (signf(fallback_side) if fallback_side != 0.0 else 1.0)
	var f := _crane_frames(s, lat, side)
	c.teleport(f[1])
	c.hold(true)
	if rivals.size() > 1:
		c.collision_layer = 0
	c.engine_on = false      # started when the crane swings it in over the road
	var hw := path.half_width[path.index_at_s(s)]
	cr.start(f[0], f[1], c.mass, Vector2(-hw - lat, hw - lat), _crane_travel(s, f[0], side))


## How high (crane y over the drop pose) the crane carries a car over the
## road at s, coming from side: its drop height over the road it passes -
## on a banked road the edge on its side, if that is the higher one (from the
## lower side the drop pose is the highest point on the way).
func _crane_travel(s: float, target: Transform3D, side: float) -> float:
	var i := path.index_at_s(s)
	var edge := path.road_height(i, side * path.half_width[i])
	return maxf(edge + CarModel.RIDE_HEIGHT + HOLD_HEIGHT - target.origin.y, 0.0)


## One step of the crane carrying c (no-op once dropped).
func _crane_step(c: PlayerCar, cr: Crane, dt: float) -> void:
	if c.freeze and cr.lifting():
		cr.step(dt)
		c.global_transform = cr.car_xform()
		if not c.engine_on and cr.over_road():
			c.engine_on = true


## Car c's parachute: fired in the air when `want` (once a flight), cut
## away CHUTE_CUT_TIME after the touchdown, and when the car is no longer
## `racing` (crane, finish); its line pulls the car before the car's own
## step. True when it was fired just now.
func _chute_step(c: PlayerCar, slot: ChuteSlot, racing: bool, want: bool, dt: float) -> bool:
	var fired := false
	if c.grounded > 0 or c.freeze:
		slot.ground += dt
		if slot.ground > CHUTE_CUT_TIME:
			slot.chute.cut()
			slot.fired = false
	else:
		slot.ground = 0.0
	if not racing:
		slot.chute.cut()
	elif want and not slot.fired and c.grounded == 0 and not c.freeze:
		slot.chute.fire()
		slot.fired = true
		c.engine_on = false    # on again only when the crane swings the car in
		fired = true
		if PlayerCar.debug:
			print("[Race] %s parachute at y=%.1f vy=%.1f" % ["player" if c == car else "opponent", c.global_position.y, c.linear_velocity.y])
	slot.chute.step(dt)
	return fired


## The AI (and the autopilot) fires its parachute where a player would:
## fallen off beside the road (in the air, sinking, below the road's edge),
## with a drop below that would land too hard. (Not by the car's off_road:
## a jump's steep take-off lip sets that too.)
func _ai_wants_chute(c: PlayerCar, t: CarTracker) -> bool:
	if c.grounded != 0 or c.linear_velocity.y >= 0.0:
		return false
	var lat := t.lateral()
	var y := c.global_position.y
	return absf(lat) > path.half_width[t.idx] + 1.0 and y < path.road_height(t.idx, lat) - FALL_BELOW \
		and ParachuteSim.needed(y - path.base_y[t.idx], c.linear_velocity.y, c.tuning.landing_damage_speed)


## Online: the other player's parachute, as its game sends it (drawn only).
func _remote_chute(rv: Rival, s: Dictionary, dt: float) -> void:
	var on: bool = s.get("chute", false)
	if on and not rv.chute.chute.active():
		rv.chute.chute.fire()
		if PlayerCar.debug:
			print("[Race] remote opponent parachute at y=%.1f" % rv.car.global_position.y)
	elif not on and rv.chute.chute.active():
		rv.chute.chute.cut()
	rv.chute.chute.step(dt)


## The crane lets go: c falls with the velocity of its swing.
func _crane_drop(c: PlayerCar, cr: Crane) -> void:
	var v := cr.car_velocity(c.center_of_mass)
	c.hold(false)
	c.engine_on = true
	c.crane_drop = true
	if rivals.size() > 1:
		_soft.append(c)
	c.linear_velocity = v[0]
	c.angular_velocity = v[1]
	cr.release()


# --- simulation ----------------------------------------------------------------

func _physics_process(dt: float) -> void:
	var driven := autopilot or _coasting
	if driven:
		_ap.track_time = track.time
	car.input = _ap.compute(dt, opp.tracker if opp else null, traffic_for(ptrack), rivals.size() > 1) if driven else InputManager.get_drive()
	car.drivetrain.mode = (Drivetrain.Mode.AUTO if driven else InputManager.shift_mode()) as Drivetrain.Mode
	if car.drivetrain.refused != _refused:
		_refused = car.drivetrain.refused
		Sfx.play("scrape", -12.0, 1.8)      # the gear does not go in
	if state == "racing" and not autopilot:
		var was := _align.mode
		car.input = _align.apply(car.input, car.input.get("align", false), ptrack.s, -car.global_transform.basis.z,
			path.forward[ptrack.idx], deg_to_rad(car.tuning.max_steer_deg))
		if _align.mode != was:
			message = {"align": Lang.t("ALIGN"), "straight": Lang.t("STRAIGHT ON")}.get(_align.mode, "")
	var want_chute: bool = _ai_wants_chute(car, ptrack) if autopilot else car.input.get("chute", false)
	if _chute_step(car, _chute, state == "racing", want_chute, dt):
		Sfx.play("thump", -8.0, 1.6)
	for rv in rivals:
		if rv.remote == null and not rv.gone:
			_chute_step(rv.car, rv.chute, rv.state == "racing", _ai_wants_chute(rv.car, rv.tracker), dt)
	if not online or state != "hold" or _lifting():
		_crane_step(car, crane, dt)
	if car.freeze:
		_held_xf = car.global_transform
	for rv in rivals:
		if rv.remote:
			_update_remote(rv, dt)
		else:
			rv.step(dt)
	_harden()
	state_time += dt
	match state:
		"hold" when online:
			if _lifting():
				# both cranes started together: drop at the first chance
				message = "DROP START"
				if crane.droppable() and _rivals_droppable():
					_drop_start()
			elif _lift_at >= 0.0:
				message = "DROP START"
			elif not Net.is_online():
				message = Lang.t("CONNECTION LOST")
		"hold":
			# both cars at the first chance (mirrored start: the same moment)
			message = "DROP START"
			if crane.droppable() and _rivals_droppable():
				_drop_start()
		"racing":
			race_time += dt
			if PlayerCar.debug and Engine.get_physics_frames() % 12 == 0:
				var i := ptrack.idx
				var in_pit := path.pit_mask.size() == path.n and (path.pit_mask[i] == 1 or path.pit_mask[(i + 40) % path.n] == 1)
				in_pit = in_pit or path.loop_mask[i] == 1 or path.loop_mask[(i + 60) % path.n] == 1
				in_pit = in_pit or path.road[(i + 30) % path.n] == 0 or path.road[i] == 0
				if in_pit or OS.get_cmdline_user_args().has("--trace-all"):
					print("[Trace] s=%.0f i=%d v=%.1f y=%.1f road=%.1f lat=%.1f grounded=%d up=%s steer=%.2f" % [ptrack.s, i, car.speed, car.global_position.y, path.center[i].y, ptrack.lateral(), car.grounded, car.global_transform.basis.y.snapped(Vector3.ONE * 0.01), car.steer_angle])
			if car.wheel_contact[0]:
				_ground_dist += car.linear_velocity.length() * dt
			ptrack.update_position()
			if ptrack.update_laps(race_time):
				_lap_completed()
			if not car.is_wrecked() and ptrack.check_off(dt):
				print("[Race] player off track at s=%.1f piece=%d %s" % [ptrack.s, path.piece_of[ptrack.idx], _piece_desc(path.piece_of[ptrack.idx])])
				state = "falling"
				state_time = 0.0
		"falling":
			race_time += dt
			ptrack.update_position()
			if state_time > 0.9 and state_time - dt <= 0.9:
				XrManager.fade_to(1.0, 0.3).tween_callback(_crane_reposition)
		"craned":
			race_time += dt
			var over := crane.droppable()
			message = Lang.t("GAS = DROP") if over else ""
			if over and _arrived_time < 0.0:
				_arrived_time = state_time
			if over and (car.input["throttle"] > 0.5 or _accept_pressed or (autopilot and state_time - _arrived_time > 1.0)):
				_crane_drop(car, crane)
				Sfx.play("drop", -6.0)
				message = ""
				state = "racing"
				state_time = 0.0
		"finished", "wrecked":
			if _coasting:
				ptrack.update_position()
				if ptrack.check_off(dt):
					_coasting = false
					car.controls_enabled = false
			if online and rivals.size() > 1 and not result.get("retired", false):
				_field_over(dt)
			# online: wait (a while) for the server's verdict
			elif state_time > END_DELAY and (not online or _decided() or state_time > END_DELAY + 8.0):
				_leave_race()
	if online:
		if _under_way() and _net_drop >= 0.0:
			race_time = clock()   # one clock for all players
		if Engine.get_physics_frames() % 4 == 0:   # 30 Hz
			var out := {_my_slot: RemoteDriver.capture(car, clock(), state)}
			for rv in rivals:
				if rv.remote == null and not rv.gone:
					out[rv.slot] = RemoteDriver.capture(rv.car, clock(), rv.state)
			Net.send_states(out)
		if PlayerCar.debug and Engine.get_physics_frames() % 120 == 0:
			print("[Net] t=%.1f rtt=%d ms states=%d err avg %.2f worst %.2f m  %s" % [race_time, Net.rtt * 1000.0, Net.states_received, _err_sum / maxi(_err_n, 1), _err_worst, "  ".join(_status_lines())])
	_accept_pressed = false
	if _keep_laps and state in ["racing", "falling", "craned"] and Engine.get_physics_frames() % 4 == 0:
		_record_lap()


## Race time now, the same in all games online; it runs on after our finish.
func clock() -> float:
	return Net.server_time() - _net_drop if online and _net_drop >= 0.0 else race_time


func _rivals_droppable() -> bool:
	return rivals.all(func(rv: Rival) -> bool: return rv.remote != null or rv.crane.droppable())


## Our place is certain.
func _decided() -> bool:
	return _lost or result.get("retired", false) or _net_order.slice(0, _net_settled).has(_my_slot) or rivals.all(func(rv: Rival) -> bool: return rv.gone)


func _leave_race() -> void:
	if not result.get("_sent", false):
		result["_sent"] = true
		finished.emit(result)


## Our race in an online field is over: the ranking fills up while the
## others drive; accept leaves, at the end the race closes by itself.
func _field_over(dt: float) -> void:
	if state_time < END_DELAY:
		return
	if _table == null:
		_table = Panel3D.new().setup(Vector2i(640, 520), Vector2(0.8, 0.65))
		_table.position = Vector3(0, 1.05, -1.2)
		car_model.add_child(_table)
		InputManager.menu_mode = true
		_accept_pressed = false
	_table_time -= dt
	if _table_time <= 0.0:
		_table_time = 0.5
		_draw_table()
	if _lost or _net_settled == rivals.size() + 1:
		_final_time += dt
	if _accept_pressed or _final_time > FINAL_SHOWN:
		result["standings"] = standings()
		result["won"] = _won()
		_leave_race()


func _draw_table() -> void:
	var sc := _table.screen
	sc.clear()
	sc.frame(Rect2(0, 0, 640, 520), Palette.YELLOW, 4)
	var list := standings()
	sc.text_centered(22, place_text(list), Palette.YELLOW, 5.0)
	for k in list.size():
		var e: Dictionary = list[k]
		var col := Palette.YELLOW if e["name"] == "" else (Palette.ROAD_DARK if e["out"] else Palette.WHITE)
		var y := 84.0 + k * 40.0
		sc.text_right(70, y, str(k + 1), col, 3.4)
		sc.text(96, y, (Lang.t("YOU") if e["name"] == "" else str(e["name"]).to_upper()).left(14), col, 3.4)
		sc.text_right(610, y, Lang.t("WRECKED") if e["out"] else (Dashboard.fmt_time(e["time"]) if e["time"] >= 0.0 else Lang.t("DRIVING")), col, 3.4)
	sc.text_centered(470, Lang.t("GAS / ENTER = LEAVE"), Palette.LIGHT_BLUE, 3.0)
	sc.commit()


## The other cars on the road as a computer driver at t sees them; empty
## one against one (it knows its one rival).
func traffic_for(t: CarTracker) -> Array[CarTracker]:
	var out: Array[CarTracker] = []
	if rivals.size() > 1:
		for o in _trackers:
			if o != t and not o.car.freeze and not o.car.off_road:
				out.append(o)
	return out


## A field: where the crane may set down the car of t, wanted at s: further
## back as long as another car hangs there.
func free_spot(s: float, t: CarTracker) -> float:
	for _k in 12:
		var taken := false
		for o in _trackers:
			taken = taken or (o != t and o.car.freeze and o.car.visible and absf(path.delta_s(o.s, s)) < CRANE_NEAR)
		if not taken:
			break
		s = path.recovery_s(s - CRANE_NEAR)
	return s


## A field: no car is below the one of t on its crane or comes along.
func road_free(t: CarTracker) -> bool:
	for o in _trackers:
		if o == t or o.car.freeze:
			continue
		var d := path.delta_s(o.s, t.s)      # this far ahead of o
		if absf(d) < SOFT_DIST * 1.5 or d > 0.0 and d < ROAD_FREE and o.car.speed > 5.0:
			return false
	return true


## A field: dropped cars become solid as soon as none is inside another one.
func _harden() -> void:
	for c in _soft.duplicate():
		var alone := true
		for o in _trackers:
			if o.car != c and not o.car.freeze:
				var d: Vector3 = c.global_transform.affine_inverse() * o.car.global_position
				alone = alone and (absf(d.z) > SOFT_DIST or absf(d.x) > SOFT_SIDE or absf(d.y) > SOFT_SIDE)
		if alone or c.freeze:
			_soft.erase(c)
			c.collision_layer = 0 if c.freeze else TrackNode.LAYER_CAR


## Online: the car of rv follows the received state (RemoteDriver);
## held = on its crane at the transmitted pose.
func _update_remote(rv: Rival, dt: float) -> void:
	rv.state_time += dt
	var got: Dictionary = Net.states.get(rv.slot, {})
	if got.is_empty() or rv.gone:
		return
	var s: Dictionary = got["state"]
	var c := rv.car
	var field := rivals.size() > 1
	if s["held"]:
		var xf := RemoteDriver.target(s, float(s["t"]))
		if not c.freeze or c.global_position.distance_to(xf.origin) > 2.0:
			c.teleport(xf)
			c.hold(true)
			if field:
				c.collision_layer = 0
			rv.tracker.move_to(path.s_of(xf.origin, path.nearest(xf.origin)))
		else:
			# 30 states a second: glide between them (the car swings on its crane)
			c.global_transform = c.global_transform.interpolate_with(xf, minf(1.0, dt * 15.0))
		if not rv.crane.covers(xf.origin):
			_remote_crane(rv, xf.origin)
		rv.crane.hang(c.global_transform)
	elif c.freeze:
		c.hold(false)
		rv.crane.release()
		if field:
			_soft.append(c)
	# the shared clock also runs on after our own finish
	var silent: bool = rv.ai != null and _net_drop >= 0.0 and clock() - float(s["t"]) > SILENT and not s["held"] and not rv.car.freeze
	if silent:
		rv.drive_alone(dt)
	else:
		rv.alone = false
		rv.remote.update(s, clock(), dt)
	if not s["held"] and not silent:
		_err_sum += rv.remote.error
		_err_n += 1
		_err_worst = maxf(_err_worst, rv.remote.error)
	_remote_chute(rv, s, dt)
	_measure_latency(rv, got)
	rv.tracker.update_position()
	if not s["held"] and _net_drop >= 0.0:
		# our own count, for taking over; the times are the server's
		rv.tracker.update_laps(clock())
		rv.tracker.best_lap = rv.net_best
	var st: String = s["state"]
	if rv.state != "finished" and rv.state != "wrecked":
		rv.state = "held" if st == "hold" else st
	if st == "wrecked":
		_remote_wrecked(rv)
		if field and rv.state_time > Rival.WRECK_TIME:
			rv.remove()


## Latency = how old the opponent's state is when it arrives: sent at its
## race time t, received at (server clock - drop). Both clocks are the
## server's, so this is the real one-way delay opponent -> server -> us
## (up to the clock sync error). Only while both cars race.
func _measure_latency(rv: Rival, got: Dictionary) -> void:
	if int(got["ms"]) == rv.states_seen:
		return
	rv.states_seen = got["ms"]
	var s: Dictionary = got["state"]
	if _net_drop < 0.0 or float(s["t"]) <= 0.0 or s["state"] == "finished" or s["state"] == "wrecked":
		return
	var age := maxf((float(got["server_s"]) - _net_drop) - float(s["t"]), 0.0)
	_latency = age if _latency < 0.0 else lerpf(_latency, age, 0.1)


## Cockpit status: frame rate, online also latency (or ping) - one entry
## per small line.
func _status_lines() -> PackedStringArray:
	var lines := PackedStringArray(["%d FPS" % Engine.get_frames_per_second()])
	if online:
		if not Net.is_online():
			lines.append(Lang.t("OFFLINE"))
		elif _latency >= 0.0 and rivals.any(func(rv: Rival) -> bool: return rv.remote != null and Net.local_ms() - rv.states_seen < 1000):
			lines.append(Lang.t("LATENCY %d MS") % roundi(_latency * 1000.0))
		else:
			lines.append(Lang.t("PING %d MS") % roundi(Net.rtt * 1000.0))
	return lines


## Puts the other player's crane up for its car held at pos: on the ground
## beside the road its side tells where the crane stands.
func _remote_crane(rv: Rival, pos: Vector3) -> void:
	var i := path.nearest(pos)
	var s := path.s_of(pos, i)
	var lat := path.lateral(pos, i)
	var side := signf(lat) if absf(lat) > 0.1 else 1.0
	if absf(lat) > path.half_width[i]:
		lat = side * minf(START_LAT, path.half_width[i] * 0.5)
	var f := _crane_frames(s, lat, side)
	rv.crane.setup(f[0], f[1], _crane_travel(s, f[0], side))


## Lateral offset of the drop pose of a crane (where its car hangs or will).
func _crane_lat(cr: Crane) -> float:
	var o := cr.drop_pose().origin
	return path.lateral(o, path.nearest(o))


func _remote_wrecked(rv: Rival) -> void:
	if rv.car.damage.is_wrecked:
		return
	rv.car.damage.is_wrecked = true
	rv.car.damage.wrecked.emit()


func _on_net_start(server_s: float) -> void:
	_lift_at = server_s
	print("[Race] online: cranes lift in %.2f s" % (server_s - Net.server_time()))


## Online, at the start: the cranes lift from the server's START time on
## (alone: right away).
func _lifting() -> bool:
	return _lost or (_lift_at >= 0.0 and Net.server_time() >= _lift_at)


func _rival_at(slot: int) -> Rival:
	for rv in rivals:
		if rv.slot == slot:
			return rv
	return null


func _on_net_opponent(slot: int, what: int, laps: int, race_s: float) -> void:
	var rv := _rival_at(slot)
	if rv == null:
		return
	match what:
		NetCodec.EV_LAP:
			var lap := race_s - rv.net_lap_at
			rv.net_lap_at = race_s
			rv.net_laps = laps
			if rv.net_best < 0.0 or lap < rv.net_best:
				rv.net_best = lap
			rv.tracker.best_lap = rv.net_best
			print("[Race] opponent lap %d: %s (%s)" % [laps, Dashboard.fmt_time(lap), rv.shown_name()])
		NetCodec.EV_FINISH:
			rv.state = "finished"
			rv.finish_time = race_s
			_on_rival_finished(rv)
		NetCodec.EV_WRECKED:
			_remote_wrecked(rv)
		NetCodec.EV_LEAVE:
			_rival_left(rv, Lang.t("OPPONENT LEFT") if opp else Lang.t("%s LEFT") % rv.shown_name().to_upper())


## The player at slot drives the computer cars from now on: perhaps we.
func _on_net_host(slot: int) -> void:
	print("[Race] host: place %d%s" % [slot, " (we)" if slot == _my_slot else ""])
	if slot == _my_slot:
		_take_over()


func _take_over() -> void:
	for rv in rivals:
		if rv.ai and rv.remote and not rv.gone:
			rv.take_over()


func _on_net_result(order: Array, settled: int) -> void:
	_net_order = order
	_net_settled = settled
	print("[Race] online result: order %s, %d final, we are at place %d of the grid" % [order, settled, _my_slot])
	if state == "finished" and not result.get("retired", true) and _decided():
		result["won"] = _won()
		result["standings"] = standings()
		var text := _verdict()
		if text != message:
			message = text
			_flash(message)


func _on_net_lost(_reason: String) -> void:
	_on_net_closed()


## Out of the race of the others: the computer cars drive on here.
func _on_net_closed() -> void:
	if _lost:
		return
	_lost = true
	_take_over()
	for rv in rivals:
		if rv.remote:
			_rival_left(rv, "")
	if _under_way() or state == "hold":
		_flash(Lang.t("CONNECTION LOST"))


## A player is gone for good: the car disappears, the race goes on.
func _rival_left(rv: Rival, text: String) -> void:
	if rv.gone:
		return
	if rv.finish_time < 0.0:
		rv.state = "wrecked"
	rv.remove()
	if text != "" and state != "finished" and state != "wrecked":
		_flash(text)


## The opponent hangs on its crane close to s.
func _opp_held_near(s: float) -> bool:
	return opp != null and opp.car.freeze and absf(path.delta_s(opp.tracker.s, s)) < CRANE_NEAR


func _drop_start() -> void:
	if online:
		# the shared race clock starts at the drop (all cranes run alike)
		_net_drop = Net.server_time()
	_crane_drop(car, crane)
	for rv in rivals:
		if rv.remote == null:
			_crane_drop(rv.car, rv.crane)
			rv.state = "racing"
			rv.state_time = 0.0
	Sfx.play("drop")
	message = ""
	state = "racing"
	state_time = 0.0
	race_time = 0.0
	_begin_lap()


func _lap_completed() -> void:
	print("[Race] lap %d: %s" % [ptrack.laps_done(), Dashboard.fmt_time(ptrack.last_lap)])
	if online:
		Net.send_lap(_my_slot, ptrack.laps_done(), race_time)
	var news := _keep_lap(ptrack.last_lap)
	if ptrack.laps_done() >= LAPS:
		_finish(false)
		if news != "":
			_flash(news)     # (who has won stands on the dashboard)
	else:
		_begin_lap()
		Sfx.play("beep")
		if news != "":
			_flash(news)
		elif ptrack.laps_done() == LAPS - 1:
			_flash(Lang.t("FINAL LAP"))


func _crane_reposition() -> void:
	if state != "falling" or car.is_wrecked():
		# wrecked during the fade (or the race is over): no crane, show it
		XrManager.fade_to(0.0, 0.35)
		return
	var rs := path.recovery_s(ptrack.off_s())
	var fell := ptrack.lateral()
	if rivals.size() > 1:
		rs = free_spot(rs, ptrack)
	ptrack.move_to(rs)
	var lat := 0.0
	var opp_beside := _opp_held_near(rs)
	if opp_beside and online:
		# the other player's car is theirs: set down beside it
		var olat := _crane_lat(opp.crane)
		var side := -signf(olat) if absf(olat) > 0.1 else 1.0
		lat = clampf(olat + side * CRANE_BESIDE, -CRANE_MAX_LAT, CRANE_MAX_LAT)
		opp_beside = false
	elif opp_beside:
		# both on the crane at the same spot: one left, one right (the
		# opponent is moved, the player is placed during the fade)
		var olat := _crane_lat(opp.crane)
		lat = (-signf(olat) if absf(olat) > 0.1 else -1.0) * CRANE_SIDE_LAT
	_crane_lift(car, crane, rs, lat, fell)
	_held_xf = car.global_transform
	if opp_beside:
		# the opponent starts its lift anew on the other side
		_crane_lift(opp.car, opp.crane, opp.tracker.s, -lat, -lat)
		opp.state_time = 0.0
	Sfx.play("clank")
	state = "craned"
	state_time = 0.0
	_arrived_time = -1.0
	message = ""
	_update_view()
	XrManager.fade_to(0.0, 0.35)


func _finish(retired: bool) -> void:
	if state == "finished":
		return
	state = "finished"
	state_time = 0.0
	_player_finish = race_time if not retired else -1.0
	car.controls_enabled = false
	if online:
		if retired:
			Net.leave()
		else:
			Net.send_finish(_my_slot, race_time, ptrack.best_lap)
			_coast()
	var opp_best := _rivals_best()
	var best_lap := ptrack.best_lap
	var won := _won() and not retired
	var fastest := best_lap > 0.0 and (opp_best < 0.0 or best_lap <= opp_best) and not retired
	result = {
		"won": won, "player_fastest": fastest, "wrecked": false, "retired": retired,
		"holes": car.damage.holes, "player_best": best_lap, "opp_best": opp_best,
		"race_time": race_time, "track": req["track"], "record": _best.get("time", -1.0), "medal": _medal,
		"opponent_name": opp.shown_name() if opp else "", "online": online, "standings": standings(),
	}
	if retired:
		message = Lang.t("RETIRED")
	else:
		message = _verdict()
		Sfx.play("beep_low" if not won else "beep", 0.0, 1.0 if won else 0.8)
	_flash(message)


func _won() -> bool:
	if _net_settled > 0 and not _lost:
		return int(_net_order[0]) == _my_slot
	return state == "finished" and not opp_finished_first


func _verdict() -> String:
	if _won():
		return Lang.t("YOU WIN!")
	return place_text(standings()) if rivals.size() > 1 else Lang.t("YOU LOSE")


## Over the line in an online field: the computer drives our car on, so that
## it does not stand in the way of the others.
func _coast() -> void:
	if rivals.size() < 2:
		return
	if _ap == null:
		_ap = AiDriver.new(ptrack, AiProfile.compute(path), AiProfile.floors(path), 0.85, [])
		_ap.prepare_field()
		_ap.race_time = race_time
	_ap.finished = true
	_coasting = true
	car.controls_enabled = true


func _on_wrecked() -> void:
	if state == "finished" or state == "wrecked":
		return
	state = "wrecked"
	state_time = 0.0
	car.controls_enabled = false
	if online:
		Net.send_wrecked(_my_slot)
	Sfx.play("wreck")
	message = Lang.t("WRECKED!")
	_flash(Lang.t("CAR WRECKED!"))
	result = {
		"won": false, "player_fastest": false, "wrecked": true, "retired": false,
		"holes": car.damage.holes, "player_best": ptrack.best_lap, "opp_best": _rivals_best(),
		"race_time": race_time, "track": req["track"], "record": _best.get("time", -1.0), "medal": _medal,
		"opponent_name": opp.shown_name() if opp else "", "online": online, "standings": standings(),
	}


func _rivals_best() -> float:
	var best := -1.0
	for rv in rivals:
		if rv.tracker.best_lap > 0.0 and (best < 0.0 or rv.tracker.best_lap < best):
			best = rv.tracker.best_lap
	return best


## The order of all cars (indices: 0 the player, then the rivals), the leader first.
func _order() -> Array:
	var out := state == "wrecked" or state == "finished" and _player_finish < 0.0
	var cars := [{"finish": _player_finish, "progress": ptrack.progress, "out": out}]
	for rv in rivals:
		cars.append({"finish": rv.finish_time, "progress": rv.tracker.progress, "out": rv.state == "wrecked"})
	var ids := Standings.order(cars)
	# what the server has settled comes first, in its order
	var first := []
	for k in _net_settled if not _lost else 0:
		var slot := int(_net_order[k])
		first.append(0 if slot == _my_slot else rivals.find(_rival_at(slot)) + 1)
	return first + ids.filter(func(i: int) -> bool: return not i in first)


## A field as it stands: [{name ("": the player), best, time (-1: not finished), out}], the leader
## first; empty one against one.
func standings() -> Array:
	var list := []
	if rivals.size() > 1:
		for k in _order():
			if k == 0:
				list.append({"name": "", "best": ptrack.best_lap, "time": _player_finish, "out": state == "wrecked" or state == "finished" and _player_finish < 0.0})
			else:
				var rv := rivals[k - 1]
				list.append({"name": rv.shown_name(), "best": rv.tracker.best_lap, "time": rv.finish_time, "out": rv.state == "wrecked" and rv.finish_time < 0.0})
	return list


## "PLACE 3 OF 9": the player's in standings().
static func place_text(field: Array) -> String:
	for k in field.size():
		if field[k]["name"] == "":
			return Lang.t("PLACE %d OF %d") % [k + 1, field.size()]
	return ""


func _under_way() -> bool:
	return state == "racing" or state == "falling" or state == "craned"


func _on_rival_finished(rv: Rival) -> void:
	if _under_way() and not opp_finished_first:
		opp_finished_first = true
		_flash(Lang.t("OPPONENT FINISHED") if opp else Lang.t("%s FINISHED") % rv.shown_name().to_upper())


func _on_rival_wrecked(rv: Rival) -> void:
	print("[Race] opponent wrecked (%s)" % rv.shown_name())
	if _under_way():
		_flash(Lang.t("OPPONENT WRECKED!") if opp else Lang.t("%s WRECKED!") % rv.shown_name().to_upper())


## A car comes down (or crashes) on the ground after a fall off the road,
## or into a pit or a hole: its engine stalls (through the fall it ran on).
## The crane starts it again when it swings the car in. (Sliding off the
## road onto ground as high as the road is no fall.)
func _stall_on_ground(c: PlayerCar, t: CarTracker) -> void:
	if t == null or not c.engine_on or c.freeze or not _fallen(c, t):
		return
	c.engine_on = false
	if PlayerCar.debug:
		print("[Race] %s engine stalled on the ground at s=%.0f" % ["player" if c == car else "opponent", t.s])


## Whether car c has fallen off (TrackPath.fallen(): not on a drawbridge's
## leaves).
func _fallen(c: PlayerCar, t: CarTracker) -> bool:
	return path.fallen(t.idx, t.lateral(), c.global_position.y, FALL_BELOW)


func _on_landed(strength: float) -> void:
	if strength > 4.0:
		Sfx.play("thump", clampf(-14.0 + strength * 1.5, -14.0, 4.0), randf_range(0.9, 1.1))
	else:
		Sfx.play("bump", -12.0)


func _on_impact(strength: float) -> void:
	if PlayerCar.debug:
		print("[Trace] impact %.1f at s=%.0f piece=%d i=%d v=%.1f y=%.1f road=%.1f" % [strength, ptrack.s, path.piece_of[ptrack.idx], ptrack.idx, car.speed, car.global_position.y, path.center[ptrack.idx].y])
	Sfx.play("crash", clampf(-12.0 + strength, -12.0, 3.0))


func _flash(text: String) -> void:
	_banner_text = text
	banner.visible = true
	var sc := banner.screen
	sc.clear()
	sc.background = Palette.BLACK
	sc.frame(Rect2(0, 0, 512, 96), Palette.YELLOW, 4)
	var scale := minf(5.0, 480.0 / maxf(PixelFont.text_width(text, 1.0), 1.0))
	sc.text_centered(30 + (5.0 - scale) * 3.5, text, Palette.YELLOW, scale)
	sc.commit()
	var t := create_tween()
	t.tween_interval(2.2)
	t.tween_callback(func():
		if _banner_text == text:
			banner.visible = false)


# --- per-frame visuals / VR viewpoint ----------------------------------------------

## The tunnel lamps only light what is on their render layer (so they do
## not shine through the ground): the cars join it.
static func _lit_by_tunnel_lamps(node: Node) -> void:
	for vi in node.find_children("*", "VisualInstance3D", true, false):
		(vi as VisualInstance3D).layers |= TrackNode.TUNNEL_LIGHT_LAYER


## Deep in a tunnel daylight fades: less sky light, and without shadows
## (which would keep the sun out by themselves) less sun as well. The
## vehicle sounds echo: fully in the tunnel, in the cut rising smoothly with
## the depth below the ground up to the portal.
func _update_tunnel_light() -> void:
	var f := 0.0
	var echo := 0.0
	var i := ptrack.idx
	if path.tunnel[i] == 1:
		f = smoothstep(2.0, 25.0, path.tunnel_depth[i])
		echo = 1.0
	elif path.cut[i] == 1 or path.dug[i] == 1:
		echo = clampf(-path.center[i].y / (TrackPath.TUNNEL_HEIGHT + TrackPath.TUNNEL_ROOF), 0.0, 1.0)
	Sfx.set_tunnel_echo(echo)
	_world_env.ambient_light_energy = _ambient_energy * (1.0 - 0.55 * f)
	_sun.light_energy = _sun_energy * (1.0 - (0.0 if Settings.shadows else 0.85) * f)


## The wind: the car's speed through the still air, however it moves
## (driving, flying, on the crane - also frozen on its hook), from how far
## it got since the last frame; a teleport counts as standing.
func _update_wind(delta: float) -> void:
	var p := car.global_position
	if _wind_pos != Vector3.INF and delta > 0.0:
		var v := p.distance_to(_wind_pos) / delta
		if v < PlayerCar.MAX_SANE_SPEED:
			wind.speed = lerpf(wind.speed, v, minf(delta * 20.0, 1.0))
	_wind_pos = p


func _process(delta: float) -> void:
	_update_tunnel_light()
	_update_view()
	car_model.update_wheels(car.wheel_comp, car.steer_angle, car.wheel_spin, tuning.suspension_rest, delta)
	var wheel_deg := InputManager.wheel_angle_deg()
	if autopilot:
		wheel_deg = float(car.input["steer"]) * Settings.wheel_range_deg * 0.5
	car_model.drive(wheel_deg, car.input["throttle"], car.input["brake"], car.drivetrain.clutch, _driver_gear(car), delta)
	car_model.set_damage(car.damage.crack, car.damage.holes)
	car_model.set_boost(car.boosting)

	var data := {
		"lap": mini(ptrack.laps_done() + 1, LAPS), "laps": LAPS,
		"boost": car.boost_units, "boosting": car.boosting,
		"lap_time": race_time - ptrack.lap_start if state != "hold" else 0.0,
		"best": ptrack.best_lap, "speed": car.speed, "message": message,
		"status": _status_lines(),
		"gear": "R" if car.reverse else str(car.drivetrain.gear + 1), "rpm": car.drivetrain.rpm,
	}
	if opp:
		data["gap"] = ptrack.progress - opp.tracker.progress
	elif not rivals.is_empty():
		var order := _order()
		var at := order.find(0)
		data["place"] = at + 1
		data["cars"] = order.size()
		# to the car ahead; the leader: to the one behind
		data["gap"] = ptrack.progress - _trackers[order[at - 1 if at > 0 else 1]].progress
	for rv in rivals:
		rv.model.update_wheels(rv.car.wheel_comp, rv.car.steer_angle, rv.car.wheel_spin, rv.car.tuning.suspension_rest, delta)
		rv.model.set_boost(rv.car.boosting)
		var rv_wheel := CarModel.wheel_deg_for(rv.car.steer_angle, rv.car.tuning.max_steer_deg, Settings.wheel_range_deg)
		# online rivals: the wire carries no clutch and no gear
		var online := rv.remote != null
		rv.model.drive(rv_wheel, rv.car.input["throttle"], rv.car.input["brake"], 0.0 if online else rv.car.drivetrain.clutch, 0 if online else _driver_gear(rv.car), delta)
	if _ghost:
		_update_ghost(data, delta)
	dashboard.set_data(data)

	_update_engine(engine, car)
	var cam := get_viewport().get_camera_3d()
	if cam:
		# the banks stay left and right of the car, not of the turned head
		engine.width = absf(cam.global_basis.x.dot(car.global_basis.x))
	_update_wind(delta)
	_update_squeal(squeal, car)
	for rv in rivals:
		_update_engine(rv.engine, rv.car)
		_update_squeal(rv.squeal, rv.car)


## The ghost between two physics steps, as the player's car is drawn, and
## the gap to it in the dashboard's gap field.
func _update_ghost(data: Dictionary, delta: float) -> void:
	if not state in ["racing", "falling", "craned"]:
		_ghost.visible = false
		return
	var behind := (1.0 - Engine.get_physics_interpolation_fraction()) / Engine.physics_ticks_per_second
	var t := maxf(race_time - ptrack.lap_start - behind, 0.0)
	_ghost.show_at(t, XrManager.head_transform().origin, delta)
	if _ghost.running(t):
		data["gap"] = ptrack.progress - _lap_from + _lap_from_s - _ghost.distance


## The gear the driver's hand shifts to: reverse (-1) counts as a gear.
static func _driver_gear(c: PlayerCar) -> int:
	return -1 if c.reverse else c.drivetrain.gear


func _update_engine(e: EngineSynth, c: PlayerCar) -> void:
	var d := c.drivetrain
	e.rpm = d.rpm
	e.load = d.load
	e.overrun = d.overrun
	e.boost = c.boosting
	e.muted = c.is_wrecked()
	e.running = c.engine_on


## Sliding tyres squeal, each wheel by its own sliding speed and load.
func _update_squeal(d: TyreSquealSynth, c: PlayerCar) -> void:
	d.slide = c.wheel_slide
	d.load = c.wheel_load
	d.muted = c.freeze or not c.visible


func _update_view() -> void:
	var xf := _held_xf if car.freeze else car.get_global_transform_interpolated()
	var eye := CarModel.SEAT_EYE
	if _chase:
		eye = Vector3(-2.6, 1.6, 6.5)   # debug: external view, behind-left
	if (_view_portal != "" or _view_cut != "" or _view_wall != "") and _feature_view():
		return
	if _overview:
		# debug: oblique bird's-eye view of the whole track
		var b := path.bounds()
		var size := maxf(b.size.x, b.size.z)
		var c := b.get_center()
		var cam_pos := Vector3(c.x, size * 0.75, c.z + size * 0.55)
		XrManager.set_base(Transform3D(Basis.looking_at(c - cam_pos, Vector3.UP), cam_pos))
		return
	# view from the car's attitude in space only (loops, flips, roll-overs alike)
	var view := CockpitMath.view_basis(xf.basis, Settings.tilt_follow)
	XrManager.set_base(Transform3D(view, xf * eye))


func _feature_view() -> bool:
	var k := -1
	if _view_wall != "":
		var wa := _view_wall.split(",")
		var nth := int(wa[1]) if wa.size() > 1 else 0
		for i in path.n:
			if path.step[i] == 1:
				if nth == 0:
					k = i
					break
				nth -= 1
		if k < 0:
			return false
		var side := float(wa[0]) if wa[0].is_valid_float() else 1.0
		var eye_w := path.center[(k + 25) % path.n] + path.right_flat[k] * side * 14.0
		eye_w.y = maxf(path.center[k].y, path.center[(k + 1) % path.n].y) + 6.0
		XrManager.set_base(Transform3D(Basis.looking_at(path.center[k] - eye_w, Vector3.UP), eye_w))
		return true
	for i in path.n:
		var prev := (i - 1 + path.n) % path.n
		if (_view_portal != "" and path.tunnel[i] == 1 and path.cut[prev] == 1) 				or (_view_cut != "" and path.cut[i] == 1 and path.cut[prev] == 0 and path.tunnel[prev] == 0):
			k = i
			break
	if k < 0:
		return false
	# <side>[,<metres back>[,<height above the road>]]
	var arg := (_view_portal if _view_portal != "" else _view_cut).split(",")
	var side := float(arg[0]) if arg[0].is_valid_float() else 1.0
	var back := (k - (int(arg[1]) if arg.size() > 1 else 22) + path.n) % path.n
	var target := path.center[k] + Vector3.UP * (3.0 if _view_portal != "" else 0.0)
	var eye := path.center[back] + path.right_flat[k] * side * 12.0
	eye.y = (4.0 if _view_portal != "" else path.center[back].y + 3.0) if side != 0.0 else path.center[back].y + 2.0
	if arg.size() > 2:
		eye.y = path.center[back].y + float(arg[2])
	XrManager.set_base(Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye))
	return true


func _piece_desc(pi_: int) -> String:
	var pc: Dictionary = path.pieces[pi_]
	return "%s%s h%.0f->%.0f bank%.0f" % [pc["type"], (" l%.0f" % pc["length"]), pc["h0"], pc["h1"], rad_to_deg(pc["bank"])]



# --- input / pause ----------------------------------------------------------------

func _on_accept() -> void:
	if _pause_panel and _pause_panel.visible:
		_pause_action()
		return
	_accept_pressed = true


func _on_back() -> void:
	if state == "finished" or state == "wrecked":
		return
	_set_paused(not get_tree().paused)


func _on_nav(dir: int) -> void:
	if _pause_panel and _pause_panel.visible:
		_pause_sel = wrapi(_pause_sel + dir, 0, PAUSE_ITEMS.size())
		_draw_pause()


func _set_paused(p: bool) -> void:
	get_tree().paused = p and not online   # online the race goes on
	if online:
		car.controls_enabled = not p and state != "finished" and state != "wrecked"
	InputManager.menu_mode = p
	if _pause_panel == null:
		_pause_panel = Panel3D.new().setup(Vector2i(512, 256), Vector2(0.7, 0.35))
		_pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
		_pause_panel.position = Vector3(0, 1.0, -1.1)
		car_model.add_child(_pause_panel)
	_pause_panel.visible = p
	_pause_sel = 0
	_draw_pause()


func _draw_pause() -> void:
	var sc := _pause_panel.screen
	sc.clear()
	sc.frame(Rect2(0, 0, 512, 256), Palette.YELLOW, 4)
	sc.text_centered(24, Lang.t("PAUSE"), Palette.YELLOW, 6.0)
	for i in PAUSE_ITEMS.size():
		var col := Palette.WHITE if i == _pause_sel else Palette.ROAD_DARK
		var label: String = ("> " if i == _pause_sel else "  ") + Lang.t(PAUSE_ITEMS[i])
		sc.text(120, 110 + i * 56, label, col, 5.0)
	sc.commit()


func _pause_action() -> void:
	var item: String = PAUSE_ITEMS[_pause_sel]
	_set_paused(false)
	if item == "RETIRE":
		_finish(true)
		state_time = END_DELAY - 1.0
