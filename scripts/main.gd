extends Node
## Switches between the menu and races.
##
## Command line (after `--`):
##   --track=<id>        start a race directly (ids: see TrackLibrary.ORDER)
##   --opponent=<n>      opponent driver index 0..10 (default none)
##   --opponents=<n>     a field of n drawn opponents (--seed=<n>: another draw)
##   --autopilot         the player car drives itself (testing)
##   --no-xr             force desktop mode
##   --quit-after=<sec>  quit after some seconds (testing)
##   --screenshot=<sec>[,<sec>...]  save screenshots after some seconds
##                       (auto.png; with several times auto_1.png, auto_2.png ...)
##   --menu=<screen>     open a menu screen (main, league, practice, settings, calibrate)
##   --chase             debug camera behind the car
##   --render-scale=<x>  3D render scale (benchmark VR-like pixel counts)
##   --vr-bench          render 2 off-screen Pimax-size eyes and log GPU time
##   --fps               log frame rate every second
##   --joydump           print joypad axes/buttons twice a second
##   --lang=<en|de>      UI language for this run (not saved)
##   --online=<host[:port]> quick match on that server (with --track=<id>);
##                       with --offer: offer the track in the list, with
##                       --take: race the first open race in the list
##   --no-pitch-assist   race (or offer online) without the flight pitch assist
##   --name=<name>       online player name for this run
##   --notices           online notices and medal runs in test runs too (they
##                       go without, see _is_players_game)
##   --update-check      ask the server for the version needed in every run
##                       (else only the installed game does)
##   --board             best laps go onto the leaderboards (testing)
##   --records=<folder>  best laps and medal times there; the autopilot's
##                       laps count too (testing)
##   --medal-run=<id>    the computer drives three laps and leaves its best
##                       one as the medal time (MedalRun; with --autopilot)
##   --server=<host[:port]>  online server for this run (menu; not saved)
##   --car-photos        save close-ups of the car model, then quit
##   --editor[=<name>]   open the track editor, optionally a saved track (or
##                       an official one by its id)
##   --admin             (track editor) official tracks are saved back to
##                       server/official (run from the project only)
##   --editor-vr-screen  (with --editor) the VR screen panel on the desktop

var current: Node
var _args := {}
var _elapsed := 0.0
var _shots_taken := 0


func _ready() -> void:
	print("[Main] Stunt Track Racer VR v%s" % GameVersion.VERSION)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if _args.get("lang", "") in Lang.LANGUAGES:
		Lang.current = _args["lang"]
	if _args.has("server"):
		Settings.server_address = _args["server"]
	if _args.has("render-scale"):
		# benchmark: render the 3D scene at a multiple of the window size
		get_viewport().scaling_3d_scale = float(_args["render-scale"])
		var vp := get_viewport()
		print("[Main] window %s, 3D render scale %.2f -> %s px" % [DisplayServer.window_get_size(), vp.scaling_3d_scale, Vector2(DisplayServer.window_get_size()) * vp.scaling_3d_scale])
	TrackLibrary.install_examples()     # the example tracks, once, into the own ones
	if _args.has("vr-bench"):
		add_child(VrBench.new())
	if _args.has("fps-bench"):
		add_child(FpsBench.new())     # debug: load test, VSync off
	if _args.has("records"):
		LapRecords.dir = _args["records"]
		Leaderboard.key_file = LapRecords.dir.path_join("player.key")
	if _args.has("board"):
		Settings.leaderboard = Settings.Board.ON     # testing (not saved)
	if _is_players_game():
		add_child(OnlineNotices.new(self))
		add_child(MedalRun.new(self))
	# (a game run from the project is not asked to be updated)
	if _args.has("update-check") or _is_players_game() and not OS.has_feature("editor"):
		var check := UpdateCheck.new()
		check.outdated.connect(func():
			if current is Menu:
				(current as Menu).open("update"))
		add_child(check)
	if _args.has("editor"):
		var ed: String = _args["editor"]
		# an official or example track by its id (admin), else an own one by its file name
		show_editor("" if ed == "1" else (ed if TrackLibrary.is_official(ed) or TrackLibrary.is_example(ed) else TrackLibrary.CUSTOM_PREFIX + ed))
	elif _args.has("car-photos"):
		_swap(CarPhotos.new())   # debug: close-ups of the car model, then quit
	elif _args.has("medal-run"):
		_start_race({"track": _args["medal-run"], "opponent": -1, "league": false,
			"holes": 0, "pitch_assist": true})
	elif _args.has("online"):
		_start_online()
	elif _args.has("track"):
		var req := {"track": _args["track"], "opponent": int(_args.get("opponent", "-1")),
			"league": false, "holes": 0,
			"pitch_assist": not _args.has("no-pitch-assist")}
		if _args.has("opponents"):
			var rng := RandomNumberGenerator.new()
			rng.seed = int(_args.get("seed", "1"))
			req["opponents"] = Drivers.draw(int(_args["opponents"]), rng)
		if _args.has("start-x"):
			req["start_x"] = float(_args["start-x"])      # debug: as a test drive from a point
		_start_race(req)
	else:
		show_menu(_args.get("menu", "main"))


func _process(delta: float) -> void:
	_elapsed += delta
	if _args.has("joydump") and fmod(_elapsed, 0.5) < delta:
		print("[Joy] live axes: %s  gas=%.2f brake=%.2f" % [InputManager._live_axes, InputManager.gas(), InputManager.brake()])
		for id in Input.get_connected_joypads():
			var axes := []
			for a in 10:
				axes.append("%+.2f" % Input.get_joy_axis(id, a as JoyAxis))
			var btns := []
			for b in 64:
				if Input.is_joy_button_pressed(id, b as JoyButton):
					btns.append(b)
			print("[Joy %d] %s | known=%s | axes %s | buttons %s" % [id, Input.get_joy_name(id), Input.is_joy_known(id), " ".join(axes), btns])
	if _args.has("screenshot"):
		var times: PackedStringArray = _args["screenshot"].split(",")
		if _shots_taken < times.size() and _elapsed >= float(times[_shots_taken]):
			_shots_taken += 1
			var file := "auto.png" if times.size() == 1 else "auto_%d.png" % _shots_taken
			XrManager.save_screenshot("user://screenshots/" + file)
	if _args.has("medal-run") and current is Race:
		# far too slow: what it has got by now (0: it does not manage the track)
		var r: Race = current
		if r.ptrack and _elapsed > r.path.total_length * Race.LAPS / MEDAL_RUN_SPEED + 60.0:
			_end_medal_run(r.ptrack.best_lap)
	if _args.has("quit-after") and _elapsed >= float(_args["quit-after"]):
		_report_and_quit()


## No test run: signed in to the race server from the start on
## (OnlineNotices), medal times driven in the background (MedalRun).
func _is_players_game() -> bool:
	if _args.has("notices"):
		return true
	for a in ["online", "autopilot", "medal-run", "quit-after", "screenshot", "car-photos", "vr-bench", "fps-bench"]:
		if _args.has(a):
			return false
	return DisplayServer.get_name() != "headless"


## Command line: connect, quick match, race (testing without the menu).
func _start_online() -> void:
	var nm: String = _args.get("name", Settings.shown_name())
	Net.matched.connect(func(info: Dictionary):
		Net.watch(false)
		_start_race(GameState.online_request(info)))
	var track: String = _args.get("track", "first_flight")
	if _args.has("take"):
		Net.watch(true)
		Net.lobby_changed.connect(func():
			if Net.slot < 0 and Net.room.is_empty() and not Net.offers.is_empty():
				Net.take(Net.offers[0]["id"]))
	elif _args.has("offer"):
		# --cars=<2..9> [--no-computers]; starts with --players=<n> in the room
		var cars := int(_args.get("cars", 2))
		Net.welcomed.connect(func(): Net.offer(track, not _args.has("no-pitch-assist"), cars, not _args.has("no-computers")), CONNECT_ONE_SHOT)
		Net.room_changed.connect(func():
			if cars > 2 and Net.room["cars"].size() == int(_args.get("players", 2)):
				Net.go(range(cars - 2)))
	else:
		Net.welcomed.connect(func(): Net.join(NetCodec.JOIN_QUICK, "", track, not _args.has("no-pitch-assist")), CONNECT_ONE_SHOT)
	if not Net.connect_to(_args["online"], nm, Settings.player_color):
		push_error("[Main] cannot connect to %s" % _args["online"])
		Sfx.quit(1)


func _report_and_quit() -> void:
	if current is Race:
		var r: Race = current
		print("[Main] quit: state=%s laps=%d progress=%.1f crack=%.3f holes=%d boost=%d time=%.1f best=%s opp=%s" % [
			r.state, r.ptrack.laps_done(), r.ptrack.progress, r.car.damage.crack, r.car.damage.holes,
			r.car.boost_units, r.race_time, Dashboard.fmt_time(r.ptrack.best_lap),
			("%s laps=%d crack=%.2f best=%s" % [r.opp.state, r.opp.tracker.laps_done(), r.opp.car.damage.crack, Dashboard.fmt_time(r.opp.tracker.best_lap)]) if r.opp else "-"])
		for rv in r.rivals if not r.opp else []:
			print("[Main]   %s: %s laps=%d progress=%.0f crack=%.2f best=%s" % [rv.shown_name(), rv.state, rv.tracker.laps_done(), rv.tracker.progress, rv.car.damage.crack, Dashboard.fmt_time(rv.tracker.best_lap)])
		print("[Main] wheel check: rolled on radius %.1f m vs driven on ground %.1f m (%.2f %%)" % [r.car.rolled_distance, r._ground_dist, 100.0 * (r.car.rolled_distance - r._ground_dist) / maxf(r._ground_dist, 1.0)])
	Sfx.quit()


## Slowest average speed (m/s) of a medal run.
const MEDAL_RUN_SPEED := 10.0


func _end_medal_run(best: float) -> void:
	var r: Race = current
	LapRecords.save_gold(r.def, maxf(best, 0.0))
	print("[Medal] %s %.3f" % [_args["medal-run"], maxf(best, 0.0)])
	Sfx.quit()


func _swap(node: Node) -> void:
	if current:
		current.queue_free()
	current = node
	_tell_doing()
	add_child(node)


## For the list of who is online (an online race the server knows itself).
func _tell_doing() -> void:
	if current is Race:
		var req: Dictionary = GameState.request
		if req.has("from_editor"):
			Net.set_doing(NetCodec.Doing.EDITOR)
		elif req.has("online"):
			Net.set_doing(NetCodec.Doing.MENU)
		else:
			Net.set_doing(NetCodec.Doing.LEAGUE if req.get("league", false) else NetCodec.Doing.SINGLEPLAYER, req["track"])
	elif current is TrackEditor or current is VrEditorHost:
		Net.set_doing(NetCodec.Doing.EDITOR)
	else:
		Net.set_doing(NetCodec.Doing.MENU)


func show_menu(screen: String) -> void:
	var m := Menu.new(screen)
	m.start_race.connect(_start_race)
	m.open_editor.connect(func(): show_editor())
	_swap(m)


## Track editor; file_id = a saved custom track to open. In VR (or with
## --editor-vr-screen, for tests on the desktop) on a panel in front of the
## seat, with the mouse as a pointer on it.
func show_editor(file_id := "") -> void:
	var e := TrackEditor.new(file_id)
	e.start_race.connect(_start_race)
	e.leave.connect(func(): show_menu("main"))
	if XrManager.xr_active or _args.has("editor-vr-screen"):
		_swap(VrEditorHost.new(e))
	else:
		_swap(e)


func _start_race(req: Dictionary) -> void:
	GameState.request = req
	var r := Race.new(req)
	r.finished.connect(_on_race_finished)
	_swap(r)


func _on_race_finished(result: Dictionary) -> void:
	print("[Main] race finished: ", result)
	if _args.has("medal-run"):
		_end_medal_run(result.get("player_best", -1.0))
		return
	if GameState.request.has("from_editor"):
		show_editor(GameState.request["from_editor"])   # test drive: back to the editor
		return
	if _args.has("track") or _args.has("online"):
		_report_and_quit()
		return
	GameState.apply_result(result)
	show_menu("result")
