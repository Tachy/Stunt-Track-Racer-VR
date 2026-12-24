class_name Menu
extends Node3D
## VR menu: a panel floating over a track backdrop. Navigation with the wheel
## (turn = select, gas = confirm, brake = back), mapped wheel buttons or the
## keyboard (arrows, Enter, Esc).

signal start_race(request: Dictionary)
signal open_editor

const PX := Vector2i(1024, 896)     # room for the twelve settings
const WORLD := Vector2(2.0, 1.75)   # 512 pixels a metre
const DIST := 2.2
const PANEL_Y := 0.2625           # panel centre above the eye ...
## ... and below it the turning view of the selected track, as wide as the
## panel, not as high
const PREVIEW_WORLD := Vector2(2.0, 0.6)
const PREVIEW_PX := Vector2i(1024, 307)
const PREVIEW_GAP := 0.05

var screen_name := "main"
var sel := 0
var items: Array = []
var panel: Panel3D
var base := Transform3D.IDENTITY
var _practice_track := 0
var _room_of := ""          # track the next one belongs to
var _room := 0              # opponents its start has room for
var _best_of := ""          # track and car class the next two belong to
var _best_def := {}
var _best_time := -1.0
var _showcase: Node3D
var _preview: TrackPreview3D
var _cal: Dictionary = {}
var _bind := {}                 # assigning paddles / clutch: {step, queue, hold, ...}
var _time := 0.0
# online screen: the open races of the others (a window of OFFER_ROWS rows),
# then our own offer
const OFFER_ROWS := 3
const INFO_X := 430.0
const PLAYER_ROWS := 9        # players screen: the same with who is online
var _online_track := 0
var _online_msg := ""
static var _board_asked := false    # the question about the leaderboards, this start
var _board_next := "main"
var _delete_sure := false        # DELETE MY LAPS was pressed once
var _offer_top := 0              # first open race shown
var _player_top := 0             # first player shown
# text entry ("edit" screen): {title, value, chars, max, done: Callable}
var _edit := {}
const NAME_CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_"
const ADDRESS_CHARS := "0123456789.:abcdefghijklmnopqrstuvwxyz-"
const CAR_COLORS := ["#cc2222", "#2266dd", "#22aa44", "#ee9911", "#aa33cc", "#11aaaa", "#dddd22", "#eeeeee"]


func _init(start_screen := "main") -> void:
	screen_name = start_screen
	name = "Menu"


func _ready() -> void:
	var track_id := "first_flight"
	if GameState.has_league() and not GameState.league.season_finished():
		track_id = GameState.league.next_race()["track"]
	var path := TrackPath.new(TrackLibrary.get_def(track_id))
	add_child(TrackNode.new().build(path))
	EnvironmentBuilder.build(self, TrackLibrary.TRACKS[track_id]["theme"], path.bounds(), path.ground_holes())

	# viewpoint: beside the start straight, slightly elevated
	var f := path.frame_at_s(20.0)
	var flat := Vector3(-f.basis.z.x, 0, -f.basis.z.z).normalized()
	var side := Vector3(f.basis.x.x, 0, f.basis.x.z).normalized()
	var eye := f.origin - side * 16.0 + Vector3(0, 2.0, 0) - flat * 6.0
	var look := (f.origin + flat * 40.0 - eye)
	look.y = 0.0
	base = Transform3D(Basis.looking_at(look.normalized(), Vector3.UP), eye)

	panel = Panel3D.new().setup(PX, WORLD)
	add_child(panel)
	panel.transform = base * Transform3D(Basis.IDENTITY, Vector3(0, PANEL_Y, -DIST))
	_preview = TrackPreview3D.new().setup(PREVIEW_PX, PREVIEW_WORLD)
	add_child(_preview)
	var preview_y := PANEL_Y - WORLD.y * 0.5 - PREVIEW_GAP - PREVIEW_WORLD.y * 0.5
	_preview.transform = base * Transform3D(Basis.IDENTITY, Vector3(0, preview_y, -DIST))

	_showcase = CarModel.new().build(Palette.PLAYER_BODY, false)
	add_child(_showcase)
	_showcase.transform = base * Transform3D(Basis.IDENTITY, Vector3(4.2, -1.4, -7.0))

	InputManager.menu_mode = true
	InputManager.capture_mode = false
	InputManager.nav.connect(_on_nav)
	InputManager.nav_side.connect(_on_side)
	InputManager.accept.connect(_on_accept)
	InputManager.back.connect(_on_back)
	InputManager.device_changed.connect(_refresh)
	Net.welcomed.connect(_on_net_change)
	Net.lobby_changed.connect(_on_net_change)
	Net.players_changed.connect(_on_net_change)
	Net.matched.connect(_on_net_matched)
	Net.board.list_changed.connect(_on_net_change)
	Net.board.drive_loaded.connect(_on_board_drive)
	Net.room_changed.connect(_on_net_change)
	Net.failed.connect(_on_net_failed)
	Net.disconnected.connect(_on_net_lost)
	XrManager.set_base(base)
	Sfx.play_music()
	open(screen_name)


func _exit_tree() -> void:
	InputManager.capture_mode = false
	InputManager.nav.disconnect(_on_nav)
	InputManager.nav_side.disconnect(_on_side)
	InputManager.accept.disconnect(_on_accept)
	InputManager.back.disconnect(_on_back)
	InputManager.device_changed.disconnect(_refresh)
	Net.welcomed.disconnect(_on_net_change)
	Net.lobby_changed.disconnect(_on_net_change)
	Net.players_changed.disconnect(_on_net_change)
	Net.list_players(false)
	Net.matched.disconnect(_on_net_matched)
	Net.board.list_changed.disconnect(_on_net_change)
	Net.board.drive_loaded.disconnect(_on_board_drive)
	Net.room_changed.disconnect(_on_net_change)
	Net.failed.disconnect(_on_net_failed)
	Net.disconnected.disconnect(_on_net_lost)


func _process(delta: float) -> void:
	_time += delta
	XrManager.set_base(base)
	if _showcase:
		_showcase.transform = base * Transform3D(Basis(Vector3.UP, _time * 0.4), Vector3(4.2, -1.4, -7.0))
	if screen_name == "calibrate":
		_calibration_step(delta)
		_refresh()
	elif screen_name == "bind":
		_bind_step(delta)
		_refresh()
	elif screen_name == "gears" and Engine.get_process_frames() % 3 == 0:
		_refresh()   # clutch travel
	elif screen_name in ["main", "online", "players", "online_setup", "edit", "practice"] and Engine.get_process_frames() % 30 == 0:
		_refresh()   # connection state, ping


# --- screens -----------------------------------------------------------------------

func open(s: String) -> void:
	_best_of = ""
	MedalRun.forget()
	if UpdateCheck.needed != "":
		s = "update"         # nothing else any more
		Net.leave()
	# the first start: which name do the others see?
	elif s == "main" and not Settings.name_asked:
		_edit = {"title": Lang.t("WHAT IS YOUR NAME?"), "value": "", "chars": NAME_CHARS, "max": 16, "done": _set_name, "back": "main", "first": true}
		s = "edit"
	# before the first best lap goes online the player is asked, once a start
	elif s in ["main", "practice"] and Settings.leaderboard == Settings.Board.ASK and not _board_asked and Leaderboard.has_laps():
		_board_asked = true
		_board_next = s
		s = "board_ask"
	_delete_sure = false
	screen_name = s
	sel = 0
	if s == "main":
		TrackLibrary.clear_shared()   # the track of the last online race was only lent
	if s == "calibrate":
		_cal = {"step": "wake", "t": 0.0, "hold": 0.0, "first": InputManager.snapshot_axes(), "moved": {}}
		InputManager.capture_mode = InputManager.device >= 0
	elif s == "bind":
		InputManager.capture_mode = true
	else:
		InputManager.capture_mode = false
	if s == "board":
		_online_msg = ""
		_online_connect()
		Net.board.ask_list(_practice_ids()[_practice_track])
	Net.list_players(s == "players")
	if s == "players":
		_player_top = 0
		_online_connect()
		Net.watch(true)
	if s == "online":
		_online_msg = ""
		_online_connect()
		Net.watch(true)
	_refresh()


func _refresh() -> void:
	items = []
	var sc := panel.screen
	sc.clear()
	sc.frame(Rect2(0, 0, PX.x, PX.y), Palette.LIGHT_BLUE, 6)
	sc.text_centered(26, "STUNT TRACK RACER VR", Palette.YELLOW, 6.0)
	match screen_name:
		"main":
			_screen_main(sc)
		"league":
			_screen_league(sc)
		"practice":
			_screen_practice(sc)
		"settings":
			_screen_settings(sc)
		"gears":
			_screen_gears(sc)
		"bind":
			_screen_bind(sc)
		"calibrate":
			_screen_calibrate(sc)
		"result":
			_screen_result(sc)
		"online":
			_screen_online(sc)
		"players":
			_screen_players(sc)
		"online_setup":
			_screen_online_setup(sc)
		"board":
			_screen_board(sc)
		"board_ask":
			_screen_board_ask(sc)
		"update":
			_screen_update(sc)
		"edit":
			_screen_edit(sc)
		"credits":
			_screen_credits(sc)
	sel = clampi(sel, 0, maxi(items.size() - 1, 0))   # the item list can shrink
	_update_preview()
	_draw_items(sc)
	sc.text_centered(PX.y - 40, Lang.t("STEER=SELECT  GAS/ENTER=OK  BRAKE/ESC=BACK  F12=RECENTER VR"), Palette.ROAD_DARK, 2.4)
	sc.commit()


## The turning track view below the panel: on the screens where a track is
## chosen (practice, multiplayer), the chosen one.
func _update_preview() -> void:
	if _preview == null:
		return
	if screen_name == "practice" or screen_name == "board":
		_preview.show_track(_practice_ids()[_practice_track])
	elif screen_name == "online":
		# the open race under the cursor, else the track we offer / pick
		var it: Dictionary = items[sel] if sel < items.size() else {}
		var id: String = it["offer"]["track"] if it.has("offer") else str(Net.room.get("track", _online_ids()[_online_track]))
		var theirs: bool = it.has("offer") or not Net.room.get("host", true)
		# the editor track of another player is not here yet (it comes with MATCH)
		if _online_ids().has(id) and not (theirs and TrackLibrary.is_custom(id)):
			_preview.show_track(id)
		else:
			_preview.hide_track()
	else:
		_preview.hide_track()


func _draw_items(sc: PixelScreen) -> void:
	if items.is_empty():
		return
	var y0 := PX.y - 90 - items.size() * 50
	for i in items.size():
		var it: Dictionary = items[i]
		var active := i == sel
		var col := Palette.WHITE if active else Palette.ROAD_DARK
		if active:
			sc.rect(Rect2(60, y0 + i * 50 - 8, PX.x - 120, 44), Palette.DARK_BLUE)
		if it.has("color"):      # e.g. the car colour of an open race
			sc.rect(Rect2(68, y0 + i * 50 + 4, 16, 20), it["color"])
		var label := ("> " if active else "  ") + str(it["label"])
		var scale := minf(4.0, (PX.x - 160) / maxf(PixelFont.text_width(label, 1.0), 1.0))
		if it.has("info"):       # a second column
			scale = 3.0
			var info_scale := minf(2.6, (PX.x - 80 - INFO_X) / maxf(PixelFont.text_width(it["info"], 1.0), 1.0))
			sc.text(INFO_X, y0 + i * 50 + (4.0 - info_scale) * 3.5, it["info"], it.get("text_color", col), info_scale)
		sc.text(90, y0 + i * 50 + (4.0 - scale) * 3.5, label, it.get("text_color", col), scale)


func _screen_main(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("INSPIRED BY STUNT CAR RACER (1989)"), Palette.LIGHT_BLUE, 3.0)
	var dev := InputManager.current_device_name()
	sc.text_centered(140, Lang.t("INPUT: ") + dev.left(40), Palette.WHITE, 3.0)
	if InputManager.device >= 0 and not InputManager.calibrated:
		sc.text_centered(180, Lang.t("PLEASE CALIBRATE THE WHEEL FIRST!"), Palette.RED, 3.0)
	if XrManager.xr_active:
		sc.text_centered(220, Lang.t("VR MODE"), Palette.GREEN, 3.0)
	else:
		sc.text_centered(220, Lang.t("DESKTOP MODE"), Palette.YELLOW, 3.0)
	sc.text_right(PX.x - 16, 14, "V" + GameVersion.VERSION, Palette.LIGHT_BLUE, 2.0)     # top right: the help line is at the bottom
	if Net.others_online() > 0:
		sc.text_centered(256, PlayerName.others_text(Net.others_online()), Palette.LIGHT_BLUE if Net.offers.is_empty() else Palette.YELLOW, 3.0)
	items = [
		{"label": Lang.t("LEAGUE"), "do": func(): open("league")},
		{"label": Lang.t("SINGLEPLAYER"), "do": func(): open("practice")},
		{"label": Lang.t("MULTIPLAYER"), "do": func(): open("online")},
		{"label": Lang.t("TRACK EDITOR"), "do": func(): open_editor.emit()},
		{"label": Lang.t("CALIBRATE WHEEL"), "do": func(): open("calibrate")},
		{"label": Lang.t("SETTINGS"), "do": func(): open("settings")},
		{"label": Lang.t("CREDITS"), "do": func(): open("credits")},
		{"label": Lang.t("QUIT"), "do": func(): Sfx.quit()},
	]
	if XrManager.xr_active:
		items = items.filter(func(it): return not it.get("desktop", false))


## Who made the game, and how.
func _screen_credits(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("CREDITS"), Palette.LIGHT_BLUE, 4.0)
	sc.text_centered(142, Lang.t("A GAME BY"), Palette.ROAD_DARK, 2.4)
	sc.text_centered(172, "JOHANNES GÜNTERT", Palette.YELLOW, 3.4)
	sc.text_centered(206, Lang.t("IDEA, DESIGN AND TEST DRIVES"), Palette.LIGHT_BLUE, 2.2)
	sc.text_centered(240, "CLAUDE (ANTHROPIC)", Palette.YELLOW, 3.4)
	sc.text_centered(274, Lang.t("ALL OF THE CODE, VIA CLAUDE CODE"), Palette.LIGHT_BLUE, 2.2)
	sc.text_centered(322, Lang.t("HOW IT WAS MADE"), Palette.LIGHT_BLUE, 2.8)
	var y := 358.0
	for line in _wrap(Lang.t(CREDITS_STORY), PX.x - 120, 2.2):
		sc.text_centered(y, line, Palette.WHITE, 2.2)
		y += 26.0
	sc.text_centered(y + 12.0, Lang.t("INSPIRED BY STUNT CAR RACER (1989) BY GEOFF CRAMMOND"), Palette.ROAD_DARK, 2.2)
	sc.text_centered(y + 50.0, Lang.t("ENJOY IT? SUPPORT IT:"), Palette.YELLOW, 2.4)
	sc.text_centered(y + 78.0, Lang.t("%s OR %s") % [SPONSOR_URL, KOFI_URL], Palette.YELLOW, 2.4)
	items = [{"label": Lang.t("BACK"), "do": func(): open("main")}]


## Voluntary support (also in .github/FUNDING.yml and the READMEs).
const SPONSOR_URL := "GITHUB.COM/SPONSORS/TACHY"
const KOFI_URL := "KO-FI.COM/TACHYAI"
const CREDITS_STORY := "THIS GAME WAS MADE IN CONVERSATION BETWEEN A HUMAN AND AN AI. UP TO ITS FIRST RELEASE IT TOOK 6 DAYS. WHAT IT SHOULD BECOME WAS DESCRIBED IN PLAIN WORDS; THE AI WROTE THE CODE - PHYSICS, TRACKS, EDITOR, NETWORK, SERVER AND TESTS, EVERY SOUND SYNTHESIZED, NO AUDIO FILES - AND CHECKED IT WITH SIMULATED RACES, SCREENSHOTS AND THOUSANDS OF TESTS. WHETHER IT FEELS RIGHT WAS DECIDED IN THE DRIVER'S SEAT, AT THE WHEEL AND IN VR."


## text in lines at most `width` pixels wide at `scale` (split at spaces).
static func _wrap(text: String, width: float, scale: float) -> Array:
	var lines := []
	var line := ""
	for w in text.split(" ", false):
		var t: String = w if line == "" else line + " " + w
		if line != "" and PixelFont.text_width(t, scale) > width:
			lines.append(line)
			line = w
		else:
			line = t
	if line != "":
		lines.append(line)
	return lines


func _screen_league(sc: PixelScreen) -> void:
	if not GameState.has_league():
		GameState.new_league()
	var lg: League = GameState.league
	if lg.season_finished():
		lg.finish_season()
		GameState.save_game()
	var div := lg.player_division()
	var title := Lang.t("SEASON %d  -  DIVISION %d") % [lg.season, div]
	sc.text_centered(90, title, Palette.LIGHT_BLUE, 4.0)
	var y := 150
	for d in 4:
		var ids: Array = lg.standings(d)
		var col := Palette.WHITE if d == div - 1 else Palette.ROAD_DARK
		sc.text(60, y, "DIV %d" % (d + 1), Palette.YELLOW if d == div - 1 else Palette.ROAD_DARK, 2.6)
		var x := 190
		for id in ids:
			var nm := League.driver_name(id)
			var c := Palette.GREEN if id == League.PLAYER else col
			sc.text(x, y, nm.left(12), c, 2.6)
			sc.text_right(x + 255, y, str(lg.points[id]), c, 2.6)
			x += 275
		y += 40
	var race := lg.next_race()
	if not race.is_empty():
		sc.text_centered(330, Lang.t("RACE %d/4: %s VS %s") % [lg.race_index + 1,
			TrackLibrary.display_name(race["track"]), League.driver_name(race["opponent"])], Palette.WHITE, 3.0)
	if lg.holes > 0:
		sc.text_centered(370, Lang.t("HOLES IN THE FRAME: %d") % lg.holes, Palette.RED, 3.0)
	if lg.last_season_report != "":
		sc.text_centered(410, lg.last_season_report, Palette.YELLOW, 3.0)
	items = [
		{"label": Lang.t("START RACE"), "do": func(): start_race.emit(GameState.league_request())},
		{"label": Lang.t("NEW LEAGUE"), "do": _act_new_league},
		{"label": Lang.t("BACK"), "do": func(): open("main")},
	]


func _screen_practice(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("SINGLEPLAYER"), Palette.LIGHT_BLUE, 4.0)
	var id: String = _practice_ids()[_practice_track]
	sc.text_centered(160, "DIVISION %d" % TrackLibrary.division_of(id), Palette.WHITE, 3.0)
	_best_lines(sc, id)
	items = [
		{"label": Lang.t("TRACK: ") + TrackLibrary.display_name(id), "side": _side_track},
		{"label": _opponents_label(id), "side": _side_opponents},
	]
	if Settings.opponents == 0:
		items.append({"label": Lang.t("GHOST: ") + _ghost_label(id), "side": _side_ghost})
	if TrackLibrary.ORDER.has(id):
		items.append({"label": Lang.t("LEADERBOARD"), "do": func(): open("board")})
	items.append_array([
		{"label": "START", "do": _act_practice_start},
		{"label": Lang.t("BACK"), "do": func(): open("main")},
	])


## Whose lap drives along.
func _ghost_label(id: String) -> String:
	if not Settings.ghost:
		return Lang.t("OFF")
	if Net.board.ghost_drive(id):
		return "%s %s" % [Net.board.ghost["name"], Dashboard.fmt_time(Net.board.ghost["time"])]
	return Lang.t("OWN BEST LAP")


## The first laps of the track's leaderboard; OK on one: its drive is the
## ghost of the practice.
func _screen_board(sc: PixelScreen) -> void:
	var id: String = _practice_ids()[_practice_track]
	var l := Net.board.list
	var lines: Array = l.get("lines", [])
	sc.text_centered(80, "%s: %s" % [Lang.t("LEADERBOARD"), TrackLibrary.display_name(id)], Palette.LIGHT_BLUE, 3.6)
	var text := ""
	if _online_msg != "":
		text = _online_msg
	elif Net.board.is_loading():
		text = Lang.t("LOADING THE DRIVE ...")
	elif l.is_empty():
		text = Lang.t("CONNECTING ...")
	elif lines.is_empty():
		text = Lang.t("NO LAPS YET - BE THE FIRST")
	elif int(l["place"]) > 0:
		text = Lang.t("YOU: PLACE %d OF %d  %s") % [l["place"], l["count"], Dashboard.fmt_time(l["time"])]
	else:
		text = Lang.t("%d LAPS") % l["count"]
	sc.text_centered(124, text, Palette.RED if _online_msg != "" else Palette.YELLOW, 3.0)
	if lines.any(func(e: Dictionary) -> bool: return e["no_assist"]):
		sc.text_centered(156, Lang.t("* = WITHOUT PITCH ASSIST"), Palette.ROAD_DARK, 2.2)
	for k in lines.size():
		var e: Dictionary = lines[k]
		var row := {"label": "%2d  %s  %s%s" % [k + 1, str(e["name"]).left(16).rpad(16), Dashboard.fmt_time(e["time"]), " *" if e["no_assist"] else ""],
			"do": _act_board_ghost.bind(e)}
		if e["own"]:
			row["text_color"] = Palette.YELLOW
		items.append(row)
	items.append({"label": Lang.t("BACK"), "do": _act_board_back})


func _act_board_ghost(e: Dictionary) -> void:
	if not Net.board.is_loading():
		_online_msg = ""
		Net.board.ask_drive(e)
		_refresh()


## The drive is there: back to the practice, where its ghost is chosen.
func _on_board_drive(d: LapDrive) -> void:
	if screen_name != "board":
		return
	if d == null:
		_online_msg = Lang.t("THE DRIVE DID NOT ARRIVE")
		_refresh()
		return
	Settings.ghost = true
	Settings.opponents = 0      # the ghost drives in a practice alone
	Settings.save_settings()
	_act_board_back()


func _act_board_back() -> void:
	if not Settings.online_notices:
		Net.disconnect_from()
	open("practice")


## This version is too old (UpdateCheck): all that is left is to end the game.
func _screen_update(sc: PixelScreen) -> void:
	sc.text_centered(110, Lang.t("UPDATE NEEDED"), Palette.LIGHT_BLUE, 5.0)
	sc.text_centered(210, Lang.t("THIS IS VERSION %s.") % GameVersion.VERSION, Palette.WHITE, 3.0)
	sc.text_centered(250, Lang.t("TO PLAY ON YOU NEED VERSION %s OR NEWER.") % UpdateCheck.needed, Palette.WHITE, 3.0)
	sc.text_centered(290, Lang.t("THE GAME WILL BE CLOSED NOW."), Palette.WHITE, 3.0)
	items = [
		{"label": Lang.t("OPEN THE DOWNLOAD PAGE AND QUIT"), "do": func():
			OS.shell_open(UpdateCheck.URL)
			Sfx.quit()},
		{"label": Lang.t("QUIT"), "do": func(): Sfx.quit()},
	]


## The question before anything goes onto the leaderboards.
func _screen_board_ask(sc: PixelScreen) -> void:
	sc.text_centered(100, Lang.t("ONLINE LEADERBOARDS"), Palette.LIGHT_BLUE, 4.0)
	var y := 190.0
	for t in [Lang.t("SHOW YOUR BEST LAPS TO ALL PLAYERS?"), Lang.t("THE SERVER GETS YOUR NAME, YOUR LAP TIMES"), Lang.t("AND THE RECORDED DRIVES. OTHERS CAN RACE"),
			Lang.t("YOUR GHOST. YOU CAN SWITCH IT OFF AND DELETE"), Lang.t("YOUR LAPS: MULTIPLAYER - SETTINGS.")]:
		sc.text_centered(y, t, Palette.WHITE, 3.0)
		y += 40.0
	items = [
		{"label": Lang.t("NAME: %s") % Settings.shown_name(), "do": _act_edit_name.bind("board_ask")},
		{"label": Lang.t("YES, SHOW THEM"), "do": _act_board_answer.bind(Settings.Board.ON)},
		{"label": Lang.t("NO"), "do": _act_board_answer.bind(Settings.Board.OFF)},
	]


func _act_board_answer(a: int) -> void:
	_set_board(a)
	open(_board_next)


func _set_board(a: int) -> void:
	Settings.leaderboard = a as Settings.Board
	Settings.save_settings()
	if a == Settings.Board.ON:
		Net.board.forget_sent()
		Net.board.restart()


func _side_board(_d: int) -> void:
	_set_board(Settings.Board.OFF if Settings.leaderboard == Settings.Board.ON else Settings.Board.ON)


## Pressed twice: the laps go from the server. Nothing new is sent either,
## until it is switched on again.
func _act_board_delete() -> void:
	if not Net.is_online():
		_online_connect()
	elif not _delete_sure:
		_delete_sure = true
	else:
		_delete_sure = false
		_set_board(Settings.Board.OFF)
		Net.board.forget()
		_online_msg = Lang.t("YOUR LAPS ARE DELETED")
	_refresh()


## The opponents chosen - and how many of them the start has room for.
func _opponents_label(id: String) -> String:
	var label := Lang.t("OPPONENTS: %d") % Settings.opponents
	if Settings.opponents > 1 and _room_on(id) < Settings.opponents:
		label += Lang.t(" (ROOM FOR %d)") % _room
	return label


## How many opponents the start of the track has room for.
func _room_on(id: String) -> int:
	if _room_of != id:
		_room_of = id
		_room = StartGrid.places(TrackPath.new(TrackLibrary.get_def(id)), Rival.MOST + 1).size() - 1
	return _room


## Cars of the race we offer on the track: what is chosen, if there is room.
func _cars_on(id: String) -> int:
	return Settings.online_cars if Settings.online_cars == 2 else clampi(_room_on(id) + 1, 2, Settings.online_cars)


## Best lap with its medal, and the medal times, of the practice track.
func _best_lines(sc: PixelScreen, id: String) -> void:
	if _best_of != id:
		_best_of = id
		_best_def = TrackLibrary.get_def(id)
		_best_time = LapRecords.load_best(id, _best_def).get("time", -1.0)
	var gold := LapRecords.gold_time(id, _best_def)
	var m := LapRecords.medal(_best_time, gold)
	var best := Lang.t("YOUR BEST LAP: ") + Dashboard.fmt_time(_best_time)
	if m > 0:
		best += "  " + Lang.t(LapRecords.MEDAL_NAMES[m])
	sc.text_centered(220, best, LapRecords.MEDAL_COLORS[m], 4.0)
	if gold > 0.0:
		MedalRun.forget()
		var l := LapRecords.limits(gold)
		for k in 3:
			var t := "%s %s" % [Lang.t(LapRecords.MEDAL_NAMES[3 - k]), Dashboard.fmt_time(l[k])]
			sc.text(PX.x * (2 * k + 1) / 6.0 - PixelFont.text_width(t, 3.0) * 0.5, 280, t, LapRecords.MEDAL_COLORS[3 - k], 3.0)
	elif gold < 0.0 and MedalRun.want(id, _best_def):
		sc.text_centered(280, Lang.t("MEDAL TIMES: THE COMPUTER IS DRIVING ..."), Palette.ROAD_DARK, 2.6)
	else:
		sc.text_centered(280, Lang.t("NO MEDAL TIMES FOR THIS TRACK"), Palette.ROAD_DARK, 2.6)


func _screen_settings(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("SETTINGS"), Palette.LIGHT_BLUE, 4.0)
	sc.text_centered(126, Lang.t("VIEW TILT: SHARE OF THE CAR'S PITCH/ROLL IN THE VIEW"), Palette.ROAD_DARK, 2.0)
	items = [
		{"label": Lang.t("VIEW TILT: %d%%") % int(round(Settings.tilt_follow * 100.0)), "side": _side_tilt},
		{"label": Lang.t("WHEEL RANGE: %d DEG") % int(Settings.wheel_range_deg), "side": _side_range},
		{"label": Lang.t("MAX. STEERING ANGLE: %d DEG") % int(Settings.max_wheel_angle_deg), "side": _side_lock},
		{"label": _ffb_label(), "side": _side_ffb},
		{"label": Lang.t("GEARBOX: ") + _shift_mode_name(Settings.shift_mode) + " ...", "do": func(): open("gears"), "side": _side_shift_mode},
		{"label": Lang.t("SEAT HEIGHT: %+.2f M") % Settings.seat_height, "side": _side_seat},
		{"label": Lang.t("SPEEDO: ") + ("KMH" if Settings.speed_kmh else "MPH"), "side": _side_units},
		{"label": Lang.t("PITCH ASSIST: ") + (Lang.t("ON") if Settings.pitch_assist else Lang.t("OFF")), "side": _side_pitch_assist},
		{"label": Lang.t("SHADOWS: ") + (Lang.t("ON") if Settings.shadows else Lang.t("OFF")), "side": _side_shadows},
		{"label": Lang.t("VOLUME: %d") % Settings.volume, "side": _side_volume},
		{"label": Lang.t("MUSIC: ") + (Lang.t("ON") if Settings.music else Lang.t("OFF")), "side": _side_music},
		{"label": Lang.t("LANGUAGE: %s") % ("DEUTSCH" if Lang.current == "de" else "ENGLISH"), "side": _side_language},
		{"label": Lang.t("BACK"), "do": _act_settings_back},
	]


func _screen_result(sc: PixelScreen) -> void:
	var r: Dictionary = GameState.last_result
	var title := Lang.t("RESULT")
	var col := Palette.WHITE
	if r.get("wrecked", false):
		title = Lang.t("CAR WRECKED - RACE LOST")
		col = Palette.RED
	elif r.get("retired", false):
		title = Lang.t("RETIRED")
		col = Palette.RED
	elif r.get("won", false):
		title = Lang.t("YOU WIN!")
		col = Palette.GREEN
	elif not r.get("standings", []).is_empty():
		title = Race.place_text(r["standings"])
		col = Palette.YELLOW
	else:
		title = Lang.t("YOU LOSE")
		col = Palette.RED
	sc.text_centered(100, title, col, 6.0)
	sc.text_centered(180, TrackLibrary.display_name(r.get("track", "first_flight")), Palette.LIGHT_BLUE, 4.0)
	var medal: int = r.get("medal", 0)
	var field: Array = r.get("standings", [])
	if field.is_empty():
		sc.text_centered(240, Lang.t("YOUR BEST LAP: ") + Dashboard.fmt_time(r.get("player_best", -1.0)), Palette.WHITE, 3.0)
	else:
		_standings_list(sc, field)
	if medal > 0 and field.is_empty():
		sc.text_centered(350, "%s: %s" % [Lang.t(LapRecords.MEDAL_NAMES[medal]), Dashboard.fmt_time(r["record"])], LapRecords.MEDAL_COLORS[medal], 3.0)
	if r.get("opponent_name", "") != "":
		sc.text_centered(280, "%s: %s" % [str(r["opponent_name"]).to_upper(), Dashboard.fmt_time(r.get("opp_best", -1.0))], Palette.WHITE, 3.0)
		sc.text_centered(320, Lang.t("FASTEST LAP: ") + (Lang.t("YOU") if r.get("player_fastest", false) else Lang.t("OPPONENT")), Palette.YELLOW, 3.0)
	if r.has("season_report"):
		sc.text_centered(380, str(r["season_report"]), Palette.YELLOW, 3.0)
	var is_league: bool = GameState.request.get("league", false)
	var next := "league" if is_league else ("online" if r.get("online", false) else "main")
	items = [
		{"label": Lang.t("CONTINUE"), "do": func(): open(next)},
	]


## The order of a field: place, name, best lap.
func _standings_list(sc: PixelScreen, field: Array) -> void:
	for k in field.size():
		var e: Dictionary = field[k]
		var own: bool = e["name"] == ""
		var col := Palette.YELLOW if own else Palette.WHITE
		var y := 230.0 + k * 36.0
		sc.text_right(PX.x * 0.5 - 200.0, y, "%d" % (k + 1), col, 3.0)
		sc.text(PX.x * 0.5 - 170.0, y, Lang.t("YOU") if own else str(e["name"]).to_upper(), col, 3.0)
		sc.text_right(PX.x * 0.5 + 220.0, y, Lang.t("WRECKED") if e["out"] else Dashboard.fmt_time(e["best"]), col, 3.0)


func _screen_online(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("MULTIPLAYER"), Palette.LIGHT_BLUE, 4.0)
	_online_status(sc)
	var id: String = _online_ids()[_online_track]
	if _online_msg != "":
		sc.text_centered(220, _online_msg, Palette.RED, 2.6)
	if not Net.room.is_empty():
		_room_screen(sc)
		return
	# the open races of the others: OK = race them
	var offers := Net.offers
	_offer_top = clampi(_offer_top, 0, maxi(offers.size() - OFFER_ROWS, 0))
	for k in range(_offer_top, mini(offers.size(), _offer_top + OFFER_ROWS)):
		var o: Dictionary = offers[k]
		var known := _can_race(o["track"])
		var label := "%s  %s  %d/%d" % [str(o["name"]).left(12), offer_track_name(o["track"]), o["players"], o["size"]]
		if not o.get("pitch_assist", true):
			label += "  " + Lang.t("NO PITCH ASSIST")
		var row := {"label": label, "offer": o, "color": o["color"], "do": _act_take.bind(o)}
		if not known:
			row["text_color"] = Palette.ROAD_DARK.darkened(0.4)
		items.append(row)
	items.append({"label": Lang.t("TRACK: ") + TrackLibrary.display_name(id), "side": _side_online_track})
	var cars := Lang.t("CARS: %d") % Settings.online_cars
	if _cars_on(id) < Settings.online_cars:
		cars += Lang.t(" (ROOM FOR %d)") % _cars_on(id)
	items.append({"label": cars, "side": _side_online_cars})
	if Settings.online_cars > 2:
		items.append({"label": Lang.t("FREE PLACES: ") + (Lang.t("COMPUTER DRIVERS") if Settings.online_fill else Lang.t("EMPTY")), "side": _side_online_fill})
	items.append({"label": Lang.t("OFFER A RACE"), "do": _act_offer})
	items.append({"label": Lang.t("WHO IS ONLINE (%d)") % Net.others_online(), "do": func(): open("players")})
	items.append({"label": Lang.t("SETTINGS"), "do": func(): open("online_setup")})
	items.append({"label": Lang.t("BACK"), "do": _act_online_back})
	# heading of the list, right above the items
	var y0 := PX.y - 90 - items.size() * 50
	if offers.is_empty():
		if Net.is_online():
			sc.text_centered(y0 - 50, Lang.t("NO OPEN RACES YET - OFFER ONE"), Palette.ROAD_DARK, 2.6)
	else:
		var head := Lang.t("OPEN RACES")
		if offers.size() > OFFER_ROWS:
			head += "  %d-%d / %d" % [_offer_top + 1, mini(offers.size(), _offer_top + OFFER_ROWS), offers.size()]
		sc.text(90, y0 - 44, head, Palette.LIGHT_BLUE, 2.6)


## Who is online and what they are doing. OK on an open race joins it.
func _screen_players(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("WHO IS ONLINE"), Palette.LIGHT_BLUE, 4.0)
	_online_status(sc)
	sc.text_centered(185, Lang.t("YOU: %s") % Settings.shown_name(), Palette.WHITE, 2.6)
	var list := Net.players
	_player_top = clampi(_player_top, 0, maxi(list.size() - PLAYER_ROWS, 0))
	for k in range(_player_top, mini(list.size(), _player_top + PLAYER_ROWS)):
		var p: Dictionary = list[k]
		var who := str(p["name"]).left(16) if p["name"] != "" else Lang.t("ANONYMOUS")
		var row := {"label": who, "info": doing_text(p["doing"], p["track"]), "color": p["color"], "do": _act_player.bind(p)}
		if p["offer"] != 0:
			row["text_color"] = Palette.YELLOW
		items.append(row)
	items.append({"label": Lang.t("BACK"), "do": func(): open("online")})
	if Net.is_online() and list.is_empty():
		sc.text_centered(400, Lang.t("NOBODY ELSE IS ONLINE"), Palette.ROAD_DARK, 3.0)
	elif Net.players_count > PLAYER_ROWS:
		sc.text_centered(215, "%d-%d / %d" % [_player_top + 1, mini(list.size(), _player_top + PLAYER_ROWS), Net.players_count], Palette.LIGHT_BLUE, 2.6)


static func doing_text(doing: int, track: String) -> String:
	var where := ""
	if track != "":
		where = ": " + (Lang.t("OWN TRACK") if TrackLibrary.is_custom(track) else offer_track_name(track))
	match doing:
		NetCodec.Doing.MENU:
			return Lang.t("IN THE MENU")
		NetCodec.Doing.SINGLEPLAYER:
			return Lang.t("SINGLEPLAYER") + where
		NetCodec.Doing.LEAGUE:
			return Lang.t("LEAGUE") + where
		NetCodec.Doing.EDITOR:
			return Lang.t("TRACK EDITOR")
		NetCodec.Doing.OFFER:
			return Lang.t("OFFERS A RACE") + where
		NetCodec.Doing.WAITING:
			return Lang.t("WAITS FOR A RACE") + where
		NetCodec.Doing.RACE:
			return Lang.t("ONLINE RACE") + where
	return ""


## The open race of p: into its room, on the online screen.
func _act_player(p: Dictionary) -> void:
	for o in Net.offers:
		if p["offer"] != 0 and o["id"] == p["offer"]:
			open("online")
			_act_take(o)
			return


## The room we wait in: who is there; its host starts the race (one of two
## cars starts by itself).
func _room_screen(sc: PixelScreen) -> void:
	var r := Net.room
	var cars: Array = r["cars"]
	var track := TrackLibrary.display_name(r["track"]) if r["host"] else offer_track_name(r["track"])
	sc.text_centered(252, "%s   %d/%d" % [track, cars.size(), r["size"]], Palette.YELLOW, 3.4)
	for k in cars.size():
		var y := 300.0 + k * 34.0
		sc.rect(Rect2(PX.x * 0.5 - 190, y, 16, 20), cars[k]["color"])
		sc.text(PX.x * 0.5 - 160, y, str(cars[k]["name"]).left(16) + (Lang.t("  (HOST)") if k == 0 else ""), Palette.WHITE, 3.0)
	var free := int(r["size"]) - cars.size()
	if free > 0 and r["fill"]:
		sc.text(PX.x * 0.5 - 160, 300.0 + cars.size() * 34.0, Lang.t("+ %d COMPUTER DRIVERS") % free, Palette.LIGHT_BLUE, 3.0)
	var wait := ""
	if r["host"] and cars.size() >= 2 and int(r["size"]) > 2:
		items.append({"label": Lang.t("START THE RACE"), "do": _act_go})
	elif r["host"]:
		wait = Lang.t("WAITING FOR OTHER PLAYERS ...")
	else:
		wait = Lang.t("THE HOST STARTS THE RACE")
	items.append({"label": Lang.t("WITHDRAW THE OFFER") if r["host"] else Lang.t("LEAVE"), "do": _act_online_cancel})
	if wait != "":
		sc.text_centered(PX.y - 100 - items.size() * 50 - 30, wait, Palette.ROAD_DARK, 2.6)


func _act_go() -> void:
	var free: int = int(Net.room["size"]) - Net.room["cars"].size()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	Net.go(Drivers.draw(free, rng) if Net.room["fill"] else [])


## Connection state line of the online screens.
func _online_status(sc: PixelScreen) -> void:
	var status := Lang.t("NOT CONNECTED")
	var col := Palette.RED
	if Net.status == "connecting":
		status = Lang.t("CONNECTING ...")
		col = Palette.YELLOW
	elif Net.is_online():
		status = Lang.t("CONNECTED, PING %d MS") % int(Net.rtt * 1000.0)
		col = Palette.GREEN
	if Settings.server_address == "":
		status = Lang.t("ENTER THE SERVER ADDRESS FIRST")
	sc.text_centered(140, status, col, 3.0)


func _screen_online_setup(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("ONLINE SETTINGS"), Palette.LIGHT_BLUE, 4.0)
	_online_status(sc)
	if _online_msg != "":
		sc.text_centered(190, _online_msg, Palette.YELLOW, 3.0)
	var server := Settings.server_address if Settings.server_address != "" else "-"
	items = [
		{"label": Lang.t("NAME: %s") % Settings.shown_name(), "do": _act_edit_name},
		{"label": Lang.t("CAR COLOUR: ") + _color_name(), "side": _side_color},
		{"label": Lang.t("SERVER: %s") % server, "do": _act_edit_server},
		{"label": Lang.t("ONLINE NOTICES: ") + (Lang.t("ON") if Settings.online_notices else Lang.t("OFF")), "side": _side_notices},
		{"label": Lang.t("MY LAPS ON THE LEADERBOARDS: ") + (Lang.t("ON") if Settings.leaderboard == Settings.Board.ON else Lang.t("OFF")), "side": _side_board},
		{"label": Lang.t("REALLY DELETE THEM? PRESS AGAIN") if _delete_sure else Lang.t("DELETE MY LAPS FROM THE SERVER"), "do": _act_board_delete},
		{"label": Lang.t("BACK"), "do": func(): open("online")},
	]


## Wheel / arrows on the online and the players screen: past the last (first)
## visible line the list scrolls instead of the cursor moving on.
func _online_scroll(dir: int) -> bool:
	if screen_name == "players":
		var rows := mini(Net.players.size() - _player_top, PLAYER_ROWS)
		if dir > 0 and sel == rows - 1 and _player_top + rows < Net.players.size() or dir < 0 and sel == 0 and _player_top > 0:
			_player_top += dir
			return true
		return false
	if not Net.room.is_empty():
		return false
	var shown := mini(Net.offers.size() - _offer_top, OFFER_ROWS)
	if dir > 0 and sel == shown - 1 and _offer_top + shown < Net.offers.size():
		_offer_top += 1
		return true
	if dir < 0 and sel == 0 and _offer_top > 0:
		_offer_top -= 1
		return true
	return false


# --- gearbox -------------------------------------------------------------------------

static func _shift_mode_name(m: int) -> String:
	return [Lang.t("AUTOMATIC"), Lang.t("MANUAL"), Lang.t("MANUAL + CLUTCH")][m]


func _screen_gears(sc: PixelScreen) -> void:
	var im := InputManager
	sc.text_centered(90, Lang.t("GEARBOX"), Palette.LIGHT_BLUE, 4.0)
	var paddles := im.has_paddles()
	sc.text(90, 150, Lang.t("PADDLES: ") + (Lang.t("UP %d, DOWN %d") % [im.btn_shift_up, im.btn_shift_down] if paddles else Lang.t("NOT ASSIGNED")),
		Palette.WHITE if paddles else Palette.ROAD_DARK, 3.0)
	var lid := im.lever_id()
	var lever := Lang.t("NOT ASSIGNED")
	if im.lever_axis >= 0:
		lever = (Lang.t("AXIS %d") % im.lever_axis) + ", " + (im.lever_device.left(24) if lid >= 0 else Lang.t("NOT CONNECTED"))
	sc.text(90, 190, Lang.t("SHIFT LEVER: ") + lever, Palette.WHITE if lid >= 0 else Palette.ROAD_DARK, 3.0)
	if lid >= 0:
		# lights up at the side it is pushed to: down, up
		var dir := im.lever()
		sc.rect(Rect2(90, 222, 205, 14), Palette.YELLOW if dir < 0 else Palette.BLACK)
		sc.rect(Rect2(305, 222, 205, 14), Palette.YELLOW if dir > 0 else Palette.BLACK)
	var id := im.clutch_id()
	var clutch := Lang.t("NOT ASSIGNED")
	if im.clutch_axis >= 0:
		clutch = (Lang.t("AXIS %d") % im.clutch_axis) + ", " + (im.clutch_device.left(30) if id >= 0 else Lang.t("NOT CONNECTED"))
	sc.text(90, 250, Lang.t("CLUTCH: ") + clutch, Palette.WHITE if id >= 0 else Palette.ROAD_DARK, 3.0)
	if id >= 0:
		sc.rect(Rect2(90, 282, 420, 20), Palette.BLACK)
		sc.rect(Rect2(92, 284, 416.0 * im.clutch(), 16), Palette.GREEN)
	sc.text(90, 325, Lang.t("KEYBOARD: R = UP, Q = DOWN, C = CLUTCH"), Palette.ROAD_DARK, 2.4)
	sc.text(90, 352, Lang.t("CLUTCH: PRESS IT, SHIFT, RELEASE IT."), Palette.ROAD_DARK, 2.4)
	sc.text(90, 379, Lang.t("THE ENGINE NEVER STALLS."), Palette.ROAD_DARK, 2.4)
	if im.shift_mode() != Settings.shift_mode:
		sc.text(90, 409, Lang.t("NOT ALL ASSIGNED YET - DRIVING WITH: ") + _shift_mode_name(im.shift_mode()), Palette.YELLOW, 2.6)
	items = [
		{"label": Lang.t("GEARBOX: ") + _shift_mode_name(Settings.shift_mode), "side": _side_shift_mode},
		{"label": Lang.t("ASSIGN SHIFT PADDLES"), "do": _act_bind_paddles},
		{"label": Lang.t("ASSIGN SHIFT LEVER AXIS"), "do": _act_bind_lever},
		{"label": Lang.t("ASSIGN CLUTCH AXIS"), "do": _act_bind_clutch},
		{"label": Lang.t("BACK"), "do": _act_gears_back},
	]


func _side_shift_mode(d: int) -> void:
	Settings.shift_mode = wrapi(Settings.shift_mode + d, 0, 3)


func _act_gears_back() -> void:
	Settings.save_settings()
	open("settings")


func _act_bind_paddles() -> void:
	if InputManager.device < 0:
		open("calibrate")        # says that there is no wheel
		return
	_bind = {"queue": ["btn_shift_up", "btn_shift_down"], "released": false, "hold": 0.0}
	open("bind")


func _act_bind_clutch() -> void:
	_bind_axis(["clutch_wake", "clutch_press", "clutch_release"])


func _act_bind_lever() -> void:
	_bind_axis(["lever_wake", "lever_up", "lever_middle", "lever_down"])


func _bind_axis(steps: Array) -> void:
	_bind = {"queue": steps, "hold": 0.0,
		"first": InputManager.snapshot_all(), "last": InputManager.snapshot_all(), "moved": false}
	open("bind")


const BIND_TEXT := {
	"btn_shift_up": "PULL THE PADDLE FOR SHIFTING UP",
	"btn_shift_down": "PULL THE PADDLE FOR SHIFTING DOWN",
	"clutch_wake": "MOVE THE CLUTCH (PEDAL OR STICK) ONCE, THEN LET GO",
	"clutch_press": "PRESS THE CLUTCH FULLY AND HOLD",
	"clutch_release": "RELEASE THE CLUTCH",
	"lever_wake": "MOVE THE SHIFT LEVER ONCE, THEN LET GO",
	"lever_up": "PUSH THE LEVER FOR SHIFTING UP AND HOLD",
	"lever_middle": "LET THE LEVER GO",
	"lever_down": "PUSH THE LEVER FOR SHIFTING DOWN AND HOLD",
}
## Buttons a paddle may have been used for until now.
const OTHER_BUTTONS := ["btn_boost", "btn_align", "btn_chute", "btn_accept", "btn_back", "btn_recenter"]


func _screen_bind(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("GEARBOX"), Palette.LIGHT_BLUE, 4.0)
	var queue: Array = _bind["queue"]
	if queue.is_empty():
		return
	var step: String = queue[0]
	sc.text_centered(220, Lang.t(BIND_TEXT.get(step, CAL_TEXT.get(step, ""))), Palette.YELLOW, 2.6)
	if step in OTHER_BUTTONS:
		sc.text_centered(180, Lang.t("ITS BUTTON IS A SHIFT PADDLE NOW:"), Palette.WHITE, 2.4)
	var y := 280
	if not step.begins_with("btn_"):
		# what moves, on every device
		var now := InputManager.snapshot_all()
		for id: int in now:
			sc.text(90, y, Input.get_joy_name(id).left(44).to_upper(), Palette.WHITE, 2.4)
			var line := ""
			for a in InputManager.AXES:
				line += "%+.1f " % now[id][a]
			sc.text(110, y + 24, line, Palette.LIGHT_BLUE, 2.0)
			y += 56
	else:
		var b := InputManager.pressed_button()
		sc.text_centered(y, Lang.t("BUTTON: ") + (str(b) if b >= 0 else "-"), Palette.WHITE, 2.4)
	items = [{"label": Lang.t("CANCEL (ESC)"), "do": _bind_cancel}]


func _bind_cancel() -> void:
	InputManager.load_mapping()
	open("gears")


func _bind_next() -> void:
	var queue: Array = _bind["queue"]
	queue.pop_front()
	_bind["hold"] = 0.0
	_bind["released"] = false
	if not queue.is_empty():
		Sfx.play("beep_low", -6.0)
		return
	InputManager.save_mapping()
	Sfx.play("beep")
	open("gears")


func _bind_step(dt: float) -> void:
	var im := InputManager
	var queue: Array = _bind["queue"]
	if queue.is_empty():
		return
	var step: String = queue[0]
	if step.begins_with("btn_"):
		var b := im.pressed_button()
		if b < 0:
			_bind["released"] = true
		elif _bind["released"]:
			if step == "btn_shift_down" and b == im.btn_shift_up or step in OTHER_BUTTONS and b in [im.btn_shift_up, im.btn_shift_down]:
				return           # taken
			im.set(step, b)
			if step == "btn_shift_down":
				# what was on the paddles needs another button
				for o: String in OTHER_BUTTONS:
					if int(im.get(o)) in [im.btn_shift_up, im.btn_shift_down]:
						im.set(o, -1)
						queue.append(o)
			_bind_next()
		return
	match step:
		"clutch_wake", "lever_wake":
			# axes report 0 until first moved: their rest is known only then
			var now := im.snapshot_all()
			var change := 0.0
			for id: int in now:
				if not _bind["last"].has(id) or not _bind["first"].has(id):
					_bind["first"][id] = now[id]
					continue
				for a in im.AXES:
					change = maxf(change, absf(now[id][a] - _bind["last"][id][a]))
			_bind["last"] = now
			if not im.moved_any_axis(_bind["first"], 0.3).is_empty():
				_bind["moved"] = true
			if _bind_held(_bind["moved"] and change < 0.02, dt, 1.2):
				_bind["base"] = now
				_bind_next()
		"clutch_press", "lever_up":
			var m := im.moved_any_axis(_bind["base"], 0.4)
			if _bind_held(not m.is_empty() and m == _bind.get("cand", []), dt, 0.8):
				_bind["found"] = m
				_bind["full"] = Input.get_joy_axis(m[0], m[1])
				_bind_next()
			_bind["cand"] = m
		"lever_middle":
			var m: Array = _bind["found"]
			var v := Input.get_joy_axis(m[0], m[1])
			if _bind_held(absf(v - float(_bind["full"])) > 0.4, dt, 0.8):
				_bind["rest"] = v
				_bind_next()
		"lever_down":
			# the same axis, to the other side
			var m: Array = _bind["found"]
			var v := Input.get_joy_axis(m[0], m[1])
			var rest: float = _bind["rest"]
			if _bind_held((v - rest) * signf(rest - float(_bind["full"])) > 0.4, dt, 0.8):
				im.set_lever(m[0], m[1], rest, _bind["full"], v)
				_bind_next()
		"clutch_release":
			var m: Array = _bind["found"]
			var v := Input.get_joy_axis(m[0], m[1])
			if _bind_held(absf(v - float(_bind["full"])) > 0.4, dt, 0.8):
				im.set_clutch(m[0], m[1], v, _bind["full"])
				_bind_next()


func _bind_held(cond: bool, dt: float, seconds: float) -> bool:
	_bind["hold"] = float(_bind["hold"]) + dt if cond else 0.0
	return float(_bind["hold"]) > seconds


# --- calibration -------------------------------------------------------------------

const CAL_TEXT := {
	"wake": "TURN THE WHEEL, PRESS BOTH PEDALS ONCE (OR ENTER)",
	"rest": "NOW RELEASE EVERYTHING AND KEEP STILL ...",
	"left": "TURN THE WHEEL FULLY LEFT AND HOLD",
	"right": "TURN THE WHEEL FULLY RIGHT AND HOLD",
	"center": "CENTRE THE WHEEL",
	"gas": "PRESS THE GAS PEDAL FULLY AND HOLD",
	"gas_release": "RELEASE THE GAS PEDAL",
	"brake": "PRESS THE BRAKE PEDAL FULLY AND HOLD",
	"brake_release": "RELEASE THE BRAKE PEDAL",
	"btn_boost": "PRESS THE BUTTON FOR BOOST",
	"btn_align": "PRESS THE BUTTON FOR THE JUMP ASSIST (ENTER = NONE)",
	"btn_chute": "PRESS THE BUTTON FOR THE PARACHUTE (ENTER = NONE)",
	"btn_accept": "PRESS THE BUTTON FOR MENU OK (ENTER = NONE)",
	"btn_back": "PRESS THE BUTTON FOR BACK/PAUSE (ENTER = NONE)",
	"btn_recenter": "PRESS THE BUTTON FOR VR RECENTER (ENTER = NONE)",
	"done": "DONE! CALIBRATION SAVED.",
}
const CAL_ORDER := ["wake", "rest", "left", "right", "center", "gas", "gas_release", "brake", "brake_release",
	"btn_boost", "btn_align", "btn_chute", "btn_accept", "btn_back", "btn_recenter", "done"]


func _screen_calibrate(sc: PixelScreen) -> void:
	sc.text_centered(90, Lang.t("CALIBRATE WHEEL"), Palette.LIGHT_BLUE, 4.0)
	if InputManager.device < 0:
		sc.text_centered(200, Lang.t("NO WHEEL / JOYPAD FOUND"), Palette.RED, 4.0)
		sc.text_centered(250, Lang.t("CHECK USB, THEN SEARCH AGAIN"), Palette.WHITE, 3.0)
		items = [
			{"label": Lang.t("SEARCH DEVICE"), "do": _act_find_device},
			{"label": Lang.t("BACK"), "do": func(): open("main")},
		]
		return
	sc.text_centered(140, InputManager.current_device_name().left(48), Palette.WHITE, 3.0)
	var step: String = _cal.get("step", "wake")
	sc.text_centered(200, Lang.t(CAL_TEXT.get(step, "")), Palette.YELLOW, 2.6)
	# live axis bars
	var y := 260
	for a in InputManager.AXES:
		var v := InputManager.raw_axis(a)
		var tag := ""
		if a == InputManager.steer_axis and _cal.has("steer_done"):
			tag = Lang.t("STEERING")
		if a == InputManager.gas_axis and _cal.has("gas_done"):
			tag += Lang.t(" THROTTLE")
		if a == InputManager.brake_axis and _cal.has("brake_done"):
			tag += Lang.t(" BRAKE")
		sc.text(80, y, Lang.t("AXIS %d") % a, Palette.WHITE, 2.0)
		var bar := Rect2(200, y - 2, 420, 16)
		sc.rect(bar, Palette.BLACK)
		var x := bar.position.x + (v + 1.0) * 0.5 * bar.size.x
		sc.rect(Rect2(bar.position.x + bar.size.x * 0.5 - 1, y - 2, 2, 16), Palette.ROAD_DARK)
		sc.rect(Rect2(x - 4, y - 2, 8, 16), Palette.GREEN if tag != "" else Palette.LIGHT_BLUE)
		sc.text(640, y, "%+.2f %s" % [v, tag], Palette.WHITE, 2.0)
		y += 26
	var pb := InputManager.pressed_button()
	sc.text(80, y + 6, Lang.t("BUTTON: ") + (str(pb) if pb >= 0 else "-"), Palette.WHITE, 2.0)
	if step == "done":
		items = [{"label": "OK", "do": func(): open("main")}]
	else:
		items = [{"label": Lang.t("CANCEL (ESC)"), "do": func(): open("main")}]


func _cal_next() -> void:
	var idx := CAL_ORDER.find(_cal["step"])
	_cal["step"] = CAL_ORDER[mini(idx + 1, CAL_ORDER.size() - 1)]
	_cal["t"] = 0.0
	_cal["hold"] = 0.0
	if _cal["step"] == "done":
		InputManager.calibrated = true
		InputManager.save_mapping()
		InputManager.capture_mode = false
		sel = 0
		Sfx.play("beep")
	else:
		Sfx.play("beep_low", -6.0)


func _calibration_step(dt: float) -> void:
	if InputManager.device < 0 or _cal.is_empty():
		return
	var im := InputManager
	_cal["t"] = float(_cal["t"]) + dt
	var step: String = _cal["step"]
	match step:
		"wake":
			# axes report 0 until first moved: wait for the wheel and both pedals
			var first: PackedFloat32Array = _cal["first"]
			var moved: Dictionary = _cal["moved"]
			for a in InputManager.AXES:
				if absf(im.raw_axis(a) - first[a]) > 0.3:
					moved[a] = true
			if moved.size() >= 3 and _cal["t"] > 1.0:
				_cal["last"] = im.snapshot_axes()
				_cal_next()
		"rest":
			var now := im.snapshot_axes()
			var last: PackedFloat32Array = _cal.get("last", now)
			var change := 0.0
			for a in InputManager.AXES:
				change = maxf(change, absf(now[a] - last[a]))
			_cal["last"] = now
			if _held(change < 0.02, dt) and float(_cal["hold"]) > 1.5:
				_cal["base"] = now
				_cal_next()
		"left":
			# the end stop: furthest value reached, done once the wheel rests there
			var base: PackedFloat32Array = _cal["base"]
			var a := im.moved_axis(base, [], 0.4)
			if a >= 0 and a != int(_cal.get("steer_cand", -1)):
				_cal["steer_cand"] = a
				_cal["ext"] = im.raw_axis(a)
			var at_stop := false
			if a >= 0:
				var v := im.raw_axis(a)
				if absf(v - base[a]) > absf(float(_cal["ext"]) - base[a]):
					_cal["ext"] = v
				at_stop = absf(v - float(_cal["ext"])) < 0.03
			if _held(at_stop, dt):
				im.steer_axis = a
				im.steer_center = base[a]
				im.steer_min = InputMath.steer_stop(float(_cal["ext"]), base[a])
				_cal.erase("ext")
				_cal_next()
		"right":
			var base: PackedFloat32Array = _cal["base"]
			var v := im.raw_axis(im.steer_axis)
			var c := base[im.steer_axis]
			var opposite := signf(v - c) != signf(im.steer_min - c) and absf(v - c) > 0.4
			if opposite and (not _cal.has("ext") or absf(v - c) > absf(float(_cal["ext"]) - c)):
				_cal["ext"] = v
			if _held(opposite and absf(v - float(_cal["ext"])) < 0.03, dt):
				im.steer_max = InputMath.steer_stop(float(_cal["ext"]), c)
				_cal["steer_done"] = true
				_cal_next()
		"center":
			var base: PackedFloat32Array = _cal["base"]
			if _held(absf(im.raw_axis(im.steer_axis) - base[im.steer_axis]) < 0.15, dt):
				_cal_next()
		"gas":
			var a := im.moved_axis(_cal["base"], [im.steer_axis], 0.4)
			if _held(a >= 0, dt):
				im.gas_axis = a
				im.gas_full = im.raw_axis(a)
				_cal["gas_done"] = true
				_cal_next()
		"gas_release":
			# the true rest value is only known once the pedal was moved
			if _held(absf(im.raw_axis(im.gas_axis) - im.gas_full) > 0.5, dt):
				im.gas_rest = im.raw_axis(im.gas_axis)
				_cal["base2"] = im.snapshot_axes()
				_cal_next()
		"brake":
			var a := im.moved_axis(_cal["base2"], [im.steer_axis], 0.4)
			if _held(a >= 0, dt):
				im.brake_axis = a
				im.brake_full = im.raw_axis(a)
				_cal["brake_done"] = true
				_cal_next()
		"brake_release":
			if _held(absf(im.raw_axis(im.brake_axis) - im.brake_full) > 0.5, dt):
				im.brake_rest = im.raw_axis(im.brake_axis)
				_cal["released"] = true
				_cal_next()
		"btn_boost", "btn_align", "btn_chute", "btn_accept", "btn_back", "btn_recenter":
			var b := im.pressed_button()
			if not _cal.get("released", false):
				if b < 0:
					_cal["released"] = true
				return
			if b >= 0:
				im.set(step, b)
				# no longer a paddle (the gearbox screen assigns them anew)
				for p in ["btn_shift_up", "btn_shift_down"]:
					if int(im.get(p)) == b:
						im.set(p, -1)
				_cal["released"] = false
				_cal_next()


func _held(cond: bool, dt: float) -> bool:
	if cond:
		_cal["hold"] = float(_cal["hold"]) + dt
	else:
		_cal["hold"] = 0.0
	return float(_cal["hold"]) > 0.8


# --- input -------------------------------------------------------------------------

func _on_nav(dir: int) -> void:
	if items.is_empty():
		return
	if not (screen_name in ["online", "players"] and _online_scroll(dir)):
		sel = wrapi(sel + dir, 0, items.size())
	Sfx.play("beep", -16.0, 1.5)
	_refresh()


func _on_side(dir: int) -> void:
	if items.is_empty():
		return
	var it: Dictionary = items[sel]
	if it.has("side"):
		it["side"].call(dir)
		Sfx.play("beep", -16.0, 1.2)
		_refresh()


func _on_accept() -> void:
	if screen_name == "bind":
		# Enter skips an optional button
		if not _bind["queue"].is_empty() and _bind["queue"][0] in OTHER_BUTTONS:
			_bind_next()
		return
	if screen_name == "calibrate" and InputManager.capture_mode:
		# Enter skips an optional button assignment
		var step: String = _cal.get("step", "")
		if step == "wake":
			# e.g. combined pedal axis: only two axes move
			_cal["last"] = InputManager.snapshot_axes()
			_cal_next()
			_refresh()
		elif step in ["btn_align", "btn_chute", "btn_accept", "btn_back", "btn_recenter"]:
			InputManager.set(step, -1)
			_cal["released"] = false
			_cal_next()
			_refresh()
		return
	if items.is_empty():
		return
	var it: Dictionary = items[sel]
	Sfx.play("beep", -10.0)
	if it.has("do"):
		it["do"].call()
	elif it.has("side"):
		it["side"].call(1)
		_refresh()


func _on_back() -> void:
	match screen_name:
		"main":
			pass
		"settings":
			Settings.save_settings()
			open("main")
		"gears":
			_act_gears_back()
		"bind":
			_bind_cancel()
		"calibrate":
			InputManager.capture_mode = false
			InputManager.load_mapping()
			open("main")
		"result":
			_on_accept()
		"edit":
			_act_edit_cancel()
		"board":
			_act_board_back()
		"board_ask":
			open(_board_next)
		"update":
			Sfx.quit()
		"online_setup", "players":
			open("online")
		"online":
			if not Net.room.is_empty():
				_act_online_cancel()
			else:
				_act_online_back()
		_:
			open("main")


# --- item actions --------------------------------------------------------------------

func _act_new_league() -> void:
	GameState.new_league()
	_refresh()


func _act_practice_start() -> void:
	start_race.emit(GameState.practice_request(_practice_ids()[_practice_track], Settings.opponents))


func _practice_ids() -> Array:
	# built-in tracks, then the closed ones from the track editor
	return TrackLibrary.ORDER + TrackLibrary.custom_ids()


func _online_connect() -> void:
	if Net.status != "offline" or Settings.server_address == "":
		return
	if not Net.connect_to(Settings.server_address, Settings.shown_name(), Settings.player_color):
		_online_msg = Lang.t("SERVER NOT FOUND")


## Our own open race on the chosen track: it shows in the list of the others.
func _act_offer() -> void:
	if not Net.is_online():
		_online_msg = Lang.t("NOT CONNECTED")
		_online_connect()
		_refresh()
		return
	_online_msg = ""
	var id: String = _online_ids()[_online_track]
	Net.offer(id, Settings.pitch_assist, _cars_on(id), Settings.online_fill)
	_refresh()


## Joins the open race o of another player (MATCH starts it).
func _act_take(o: Dictionary) -> void:
	if not _can_race(o["track"]):
		_online_msg = Lang.t("TRACK NOT AVAILABLE")
	else:
		_online_msg = ""
		Net.take(o["id"])
	_refresh()


func _act_online_cancel() -> void:
	Net.leave()
	_refresh()


func _act_online_back() -> void:
	if Settings.online_notices:
		Net.leave()      # an own offer goes; signed in for the notices
	else:
		Net.watch(false)
		Net.disconnect_from()
	open("main")


func _act_edit_name(back := "online_setup") -> void:
	_open_edit(Lang.t("YOUR NAME"), Settings.player_name, NAME_CHARS, 16, _set_name, back)


## Empty: anonymous.
func _set_name(v: String) -> void:
	Settings.player_name = v.strip_edges().to_upper()
	Settings.name_asked = true


func _act_edit_server() -> void:
	_open_edit(Lang.t("SERVER ADDRESS"), Settings.server_address, ADDRESS_CHARS, 40, func(v: String):
		Net.board.forget_sent()     # another server has not got our laps
		Settings.server_address = v.strip_edges().to_lower() if v.strip_edges() != "" else Settings.DEFAULT_SERVER)


## Text entry: typed on the keyboard, or with the wheel (steer = change the
## last character, gas = add one).
func _open_edit(title: String, value: String, chars: String, max_len: int, done: Callable, back := "online_setup") -> void:
	_edit = {"title": title, "value": value, "chars": chars, "max": max_len, "done": done, "back": back}
	open("edit")


func _screen_edit(sc: PixelScreen) -> void:
	sc.text_centered(90, _edit["title"], Palette.LIGHT_BLUE, 4.0)
	var v: String = _edit["value"]
	sc.text_centered(190, v + ("_" if int(Engine.get_process_frames() / 30) % 2 == 0 else " "), Palette.YELLOW, 5.0)
	sc.text_centered(270, Lang.t("TYPE ON THE KEYBOARD - OR STEER = CHANGE LETTER, GAS = NEXT LETTER"), Palette.ROAD_DARK, 2.2)
	items = [
		{"label": Lang.t("LETTER: ") + (v.right(1) if v != "" else "-"), "side": _side_edit_char, "do": _act_edit_add},
		{"label": Lang.t("DELETE LETTER"), "do": _act_edit_delete},
		{"label": Lang.t("OK"), "do": _act_edit_ok},
		{"label": Lang.t("CANCEL"), "do": _act_edit_cancel},
	]
	if _edit.has("first"):
		sc.text_centered(320, Lang.t("THE OTHER PLAYERS SEE IT WHEN YOU ARE ONLINE."), Palette.WHITE, 2.6)
		sc.text_centered(350, Lang.t("YOU CAN CHANGE IT: MULTIPLAYER - SETTINGS."), Palette.WHITE, 2.6)
		items[3]["label"] = Lang.t("STAY ANONYMOUS (%s)") % PlayerName.shown("", Settings.guest_number)


## At the first start: no name, and not asked again.
func _act_edit_cancel() -> void:
	if _edit.has("first"):
		_edit["value"] = ""
		_act_edit_ok()
	else:
		open(_edit["back"])


func _side_edit_char(d: int) -> void:
	var v: String = _edit["value"]
	var chars: String = _edit["chars"]
	if v == "":
		v = chars[0]
	else:
		var i := chars.find(v.right(1))
		v = v.left(v.length() - 1) + chars[wrapi(i + d, 0, chars.length())]
	_edit["value"] = v


func _act_edit_add() -> void:
	var v: String = _edit["value"]
	if v.length() < int(_edit["max"]):
		# start the new letter as a copy of the last one: often only +-1 away
		_edit["value"] = v + (v.right(1) if v != "" else str(_edit["chars"])[0])
	_refresh()


func _act_edit_delete() -> void:
	var v: String = _edit["value"]
	_edit["value"] = v.left(v.length() - 1)
	_refresh()


func _act_edit_ok() -> void:
	_edit["done"].call(_edit["value"])
	Settings.save_settings()
	Net.disconnect_from()   # name or server changed: connect anew
	if _edit["back"] == "online_setup" or Settings.online_notices:
		_online_connect()
	open(_edit["back"])


## Keyboard typing on the text entry screen (arrows, Enter, Esc still
## navigate through InputManager).
func _input(event: InputEvent) -> void:
	if screen_name != "edit" or not (event is InputEventKey) or not event.pressed:
		return
	var k := event as InputEventKey
	if k.keycode == KEY_BACKSPACE:
		_act_edit_delete()
		get_viewport().set_input_as_handled()
	elif k.unicode >= 32:
		var c := String.chr(k.unicode)
		var chars: String = _edit["chars"]
		if chars.find(c.to_upper()) >= 0 and chars.find(c) < 0:
			c = c.to_upper()
		elif chars.find(c.to_lower()) >= 0 and chars.find(c) < 0:
			c = c.to_lower()
		if chars.find(c) >= 0 and str(_edit["value"]).length() < int(_edit["max"]):
			_edit["value"] = str(_edit["value"]) + c
			_refresh()
		get_viewport().set_input_as_handled()


func _color_name() -> String:
	var i := CAR_COLORS.find("#" + Settings.player_color.to_html(false))
	var names := [Lang.t("RED"), Lang.t("BLUE"), Lang.t("GREEN"), Lang.t("ORANGE"), Lang.t("PURPLE"), Lang.t("TEAL"), Lang.t("YELLOW"), Lang.t("WHITE")]
	return names[i] if i >= 0 else "#" + Settings.player_color.to_html(false).to_upper()


func _side_color(d: int) -> void:
	var i := CAR_COLORS.find("#" + Settings.player_color.to_html(false))
	Settings.player_color = Color(CAR_COLORS[wrapi(i + d, 0, CAR_COLORS.size())])
	Settings.save_settings()
	Net.disconnect_from()   # the colour goes to the server in HELLO
	_online_connect()


func _side_online_track(d: int) -> void:
	_online_track = wrapi(_online_track + d, 0, _online_ids().size())


func _side_online_cars(d: int) -> void:
	Settings.online_cars = wrapi(Settings.online_cars + d, 2, Rival.MOST + 2)
	Settings.save_settings()


func _side_online_fill(_d: int) -> void:
	Settings.online_fill = not Settings.online_fill
	Settings.save_settings()


## Online: the built-in tracks and the closed ones from the track editor
## (an editor track goes along to the other player).
func _online_ids() -> Array:
	return _practice_ids()


## An open race we can take: a built-in track of ours (a newer game version
## may have more) or an editor track (it comes along).
static func _can_race(id: String) -> bool:
	return TrackLibrary.is_custom(id) or TrackLibrary.ORDER.has(id)


## Track of an open race: built-in by its name, an editor track by the name
## it has at the other player's (ours of that name may differ).
static func offer_track_name(id: String) -> String:
	if TrackLibrary.is_custom(id):
		return id.trim_prefix(TrackLibrary.CUSTOM_PREFIX).replace("_", " ").to_upper() + " *"
	return TrackLibrary.display_name(id) if _can_race(id) else id.to_upper()


func _on_net_change() -> void:
	if screen_name in ["main", "online", "players", "online_setup", "board"]:
		_refresh()


func _on_net_matched(info: Dictionary) -> void:
	if screen_name == "online":
		Net.watch(false)
		start_race.emit(GameState.online_request(info))


func _on_net_failed(code: int) -> void:
	match code:
		NetCodec.ERR_VERSION:
			_online_msg = Lang.t("SERVER VERSION DIFFERS - UPDATE THE GAME")
		NetCodec.ERR_OFFER_GONE:
			_online_msg = Lang.t("THE OFFER IS GONE")   # our own offer (if any) still waits
		NetCodec.ERR_ROOM_FULL:
			_online_msg = Lang.t("THE RACE IS FULL")
		NetCodec.ERR_ROOM_CLOSED:
			_online_msg = Lang.t("THE RACE WAS CALLED OFF")
		NetCodec.ERR_NO_TRACK:
			_online_msg = Lang.t("THE TRACK DID NOT ARRIVE")
		_:
			_online_msg = "ERROR %d" % code
	_refresh()


func _on_net_lost(reason: String) -> void:
	_online_msg = Lang.t("SERVER NOT FOUND") if reason == "unresolved" else Lang.t("CONNECTION LOST")
	if screen_name in ["online", "players", "board"]:
		_refresh()


func _act_settings_back() -> void:
	Settings.save_settings()
	open("main")


func _act_find_device() -> void:
	InputManager.pick_device()
	open("calibrate")


func _side_track(d: int) -> void:
	Net.board.ghost = {}
	_practice_track = wrapi(_practice_track + d, 0, _practice_ids().size())


func _side_opponents(d: int) -> void:
	Settings.opponents = wrapi(Settings.opponents + d, 0, Rival.MOST + 1)
	Settings.save_settings()


## Off, the own best lap, and the one picked from the leaderboard, if any.
func _side_ghost(_d: int) -> void:
	if Settings.ghost and not Net.board.ghost.is_empty():
		Net.board.ghost = {}
	else:
		Settings.ghost = not Settings.ghost
	Settings.save_settings()


func _side_tilt(d: int) -> void:
	Settings.tilt_follow = clampf(snappedf(Settings.tilt_follow + 0.1 * d, 0.1), 0.0, 1.0)


func _side_range(d: int) -> void:
	Settings.wheel_range_deg = clampf(Settings.wheel_range_deg + 90.0 * d, 270.0, 1080.0)


func _side_lock(d: int) -> void:
	Settings.max_wheel_angle_deg = clampf(Settings.max_wheel_angle_deg + 2.0 * d, 10.0, 45.0)


func _ffb_label() -> String:
	if Settings.ffb_strength < 0.05:
		return Lang.t("FORCE FEEDBACK: OFF")
	return Lang.t("FORCE FEEDBACK: %d%%") % int(round(Settings.ffb_strength * 100.0))


func _side_ffb(d: int) -> void:
	Settings.ffb_strength = clampf(snappedf(Settings.ffb_strength + 0.1 * d, 0.1), 0.0, 1.0)


func _side_seat(d: int) -> void:
	Settings.seat_height = clampf(snappedf(Settings.seat_height + 0.05 * d, 0.05), -0.4, 0.4)


func _side_language(_d: int) -> void:
	Settings.language = "de" if Lang.current == "en" else "en"
	Lang.current = Settings.language


func _side_shadows(_d: int) -> void:
	Settings.shadows = not Settings.shadows
	get_tree().call_group("sun", "set", "shadow_enabled", Settings.shadows)


func _side_units(_d: int) -> void:
	Settings.speed_kmh = not Settings.speed_kmh


func _side_pitch_assist(_d: int) -> void:
	Settings.pitch_assist = not Settings.pitch_assist


func _side_music(_d: int) -> void:
	Settings.music = not Settings.music
	if Settings.music:
		Sfx.play_music()
	else:
		Sfx.stop_music(0.3)


func _side_notices(_d: int) -> void:
	Settings.online_notices = not Settings.online_notices
	Settings.save_settings()     # switched off: signed out on leaving the MULTIPLAYER menu


func _side_volume(d: int) -> void:
	Settings.volume = clampi(Settings.volume + d, 0, 10)
	Settings.apply_volume()
