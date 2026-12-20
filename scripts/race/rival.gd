class_name Rival
extends RefCounted
## One opponent in a race: the same physical car as the player's with its
## crane, parachute and sounds, driven by an AiDriver - or, online, by the
## other player's car state (Race does that part). A computer driver runs
## the same crane / lap / off-track cycle as the player, just without fade
## and with automatic drops (step()).

## Opponents in a field at most.
const MOST := 8
const CRANE_DELAY := 1.2
const DROP_DELAY := 1.2
## In a field the crane waits this long at most for the road below to be free.
const DROP_PATIENCE := 8.0
## In a field a wreck is taken off the road after this time (s).
const WRECK_TIME := 6.0

var race: Race
var driver := {}
var car: PlayerCar
var model: CarModel
var engine: EngineSynth
var squeal: TyreSquealSynth
var crane: Crane
var chute: Race.ChuteSlot
var tracker: CarTracker
var ai: AiDriver              # null: online
var state := "held"           # held, racing, falling, craned, finished, wrecked
var state_time := 0.0
var slow_time := 0.0
var finish_time := -1.0       # race time at the end of the last lap
var gone := false             # taken off the road for good


func _init(r: Race, who: Dictionary, super_league: bool, remote: bool, at_s: float) -> void:
	race = r
	driver = who
	car = PlayerCar.new()
	car.name = "Opponent"
	var tuning := CarTuning.super_league() if super_league else CarTuning.standard()
	tuning.max_steer_deg = r.tuning.max_steer_deg
	car.setup(tuning, 0)
	r.add_child(car, true)
	car.boost_units = r.car.boost_units
	car.pitch_assist = r.car.pitch_assist   # same physics for all
	model = CarModel.new().build(Color(who.get("color", "#2266dd")), false)
	Race._lit_by_tunnel_lamps(model)
	car.add_child(model)
	engine = EngineSynth.new().setup(true, -3.0)
	car.add_child(engine)
	squeal = TyreSquealSynth.new().setup(true, 4.0)
	car.add_child(squeal)
	crane = Crane.new()
	r.add_child(crane)
	var pc := Parachute.new(car)
	pc.visual_only = remote
	r.add_child(pc)
	chute = Race.ChuteSlot.new(pc)
	tracker = CarTracker.new(r.path, car, at_s)
	car.damage.wrecked.connect(_on_wrecked)
	if not remote:
		car.landed.connect(func(_v: float) -> void: race._stall_on_ground(car, tracker))
		car.impacted.connect(func(_v: float) -> void: race._stall_on_ground(car, tracker))


## A computer driver at the wheel, in its lane lat from the start on.
func drive(profile: PackedFloat32Array, floors: PackedFloat32Array, lat: float) -> void:
	ai = AiDriver.new(tracker, profile, floors, driver.get("skill", 0.85), driver.get("flags", []))
	ai.lat = lat      # where it is dropped, not beside the road
	ai.lat_target = lat


func shown_name() -> String:
	return str(driver.get("name", ""))


func _on_wrecked() -> void:
	state = "wrecked"
	state_time = 0.0
	car.controls_enabled = false
	race._on_rival_wrecked(self)


## One physics step of a computer driver.
func step(dt: float) -> void:
	state_time += dt
	if gone:
		return
	var idle := {"steer": 0.0, "throttle": 0.0, "brake": 0.0, "boost": false}
	match state:
		"held":
			car.input = idle
			race._crane_step(car, crane, dt)
		"racing", "finished":
			tracker.update_position()
			ai.race_time = race.race_time
			ai.track_time = race.track.time
			car.input = ai.compute(dt, race.ptrack, race.traffic_for(tracker), race.opp == null)
			if tracker.update_laps(race.race_time) and state == "racing":
				_on_lap()
			slow_time = slow_time + dt if absf(car.speed) < 0.5 else 0.0
			if tracker.check_off(dt) or slow_time > 4.0:
				var pi_ := race.path.piece_of[tracker.idx]
				print("[Race] opponent off track at s=%.1f piece=%d %s (%s)" % [tracker.s, pi_, race._piece_desc(pi_), shown_name()])
				slow_time = 0.0
				state = "falling"
				state_time = 0.0
		"falling":
			tracker.update_position()
			car.input = idle
			if state_time > CRANE_DELAY:
				_lift()
		"craned":
			car.input = idle
			race._crane_step(car, crane, dt)
			var waited := state_time - crane.duration() - DROP_DELAY
			if crane.arrived() and waited > 0.0 and (waited > DROP_PATIENCE or race.road_free(tracker)):
				race._crane_drop(car, crane)
				state = "finished" if ai.finished else "racing"
				state_time = 0.0
		"wrecked":
			car.input = {"steer": 0.0, "throttle": 0.0, "brake": 1.0, "boost": false}
			if race.rivals.size() > 1 and state_time > WRECK_TIME:
				gone = true
				car.hold(true)
				car.visible = false
				car.collision_layer = 0


## The crane picks the car up where it left the road (or where there is room).
func _lift() -> void:
	var rs := race.path.recovery_s(tracker.off_s())
	var fell := tracker.lateral()
	var lat := 0.0
	var cr := race.crane
	if race.rivals.size() > 1:
		rs = race.free_spot(rs, tracker)
	elif race.car.freeze and absf(race.path.delta_s(race.ptrack.s, rs)) < Race.CRANE_NEAR:
		# the player hangs on the crane here: set down beside it (the
		# player's view is not moved)
		var plat := race._crane_lat(cr)
		var side := -signf(plat) if absf(plat) > 0.1 else 1.0
		lat = clampf(plat + side * Race.CRANE_BESIDE, -Race.CRANE_MAX_LAT, Race.CRANE_MAX_LAT)
	tracker.move_to(rs)
	race._crane_lift(car, crane, rs, lat, fell)
	state = "craned"
	state_time = 0.0


func _on_lap() -> void:
	if race.opp or PlayerCar.debug:     # (a line on the console can take 10 ms)
		print("[Race] opponent lap %d: %s (%s)" % [tracker.laps_done(), Dashboard.fmt_time(tracker.last_lap), shown_name()])
	if tracker.laps_done() >= Race.LAPS and not ai.finished:
		ai.finished = true
		state = "finished"
		finish_time = race.race_time
		race._on_rival_finished(self)
