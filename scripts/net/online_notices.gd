class_name OnlineNotices
extends Node
## Keeps the game signed in to the race server (Settings.online_notices) and
## tells on the screen when somebody comes online or offers a race
## (LobbyNotices) - in the menus, the editor and races against the computer,
## not during an online race. Interrupts nothing and takes no input.

const SHOW_TIME := 6.0
const RETRY := 30.0
const PX := Vector2i(840, 84)
const WORLD := Vector2(0.84, 0.084)       # VR: m, at DIST
const DIST := 1.6
const UP := 0.5

var _main: Node                  # Main: what is running (current)
var _news := LobbyNotices.new()
var _retry_in := 0.0
var _bad_server := ""            # this one speaks another protocol version
var _show_left := 0.0
var _screen: PixelScreen
var _layer: CanvasLayer          # desktop: over everything, the plan editor too
var _panel: Panel3D              # VR: in front of the eyes


func _init(main: Node) -> void:
	_main = main
	name = "OnlineNotices"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	if XrManager.xr_active:
		_panel = Panel3D.new().setup(PX, WORLD, true)
		_panel.position = Vector3(0, UP, -DIST)
		_panel.visible = false
		XrManager.attach_to_view(_panel)
		_screen = _panel.screen
		_panel.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		_layer = CanvasLayer.new()
		_layer.layer = 100
		_layer.visible = false
		add_child(_layer)
		_screen = PixelScreen.new()
		_screen.size = Vector2(PX)
		_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(_screen)
	Net.welcomed.connect(_news.restart)
	Net.lobby_changed.connect(_on_lobby)
	Net.failed.connect(_on_failed)


func _in_online_menu() -> bool:
	var m := _main.get("current") as Menu
	return m != null and m.screen_name in ["online", "players", "online_setup", "edit", "board"]


func _in_online_race() -> bool:
	var r := _main.get("current") as Race
	return r != null and r.online


func _process(delta: float) -> void:
	if _show_left > 0.0:
		_show_left -= delta
		if _show_left <= 0.0:
			_set_visible(false)
	if not Settings.online_notices or _in_online_race():
		_news.restart()
		if _show_left > 0.0:
			_show_left = 0.0
			_set_visible(false)
		return
	_retry_in -= delta
	if Net.status == "offline":
		if _retry_in <= 0.0 and not _in_online_menu() and Settings.server_address != _bad_server:
			_retry_in = RETRY
			Net.connect_to(Settings.server_address, Settings.shown_name(), Settings.player_color)
	elif not Net.is_watching():
		Net.watch(true)
	if _show_left <= 0.0:
		var n := _news.next()
		if not n.is_empty():
			_show(n)


func _on_lobby() -> void:
	_news.lobby(Net.players_online, Net.offers, Time.get_ticks_msec() / 1000.0, _in_online_menu())


## Another protocol version: no more tries (the MULTIPLAYER menu says so).
func _on_failed(code: int) -> void:
	if code == NetCodec.ERR_VERSION:
		_bad_server = Settings.server_address
		if not _in_online_menu() and not _in_online_race():
			Net.disconnect_from()


func _show(n: Dictionary) -> void:
	var head := Lang.t("A PLAYER CAME ONLINE")
	var line := PlayerName.others_text(int(n.get("count", 0)) - 1)     # without us
	if n["kind"] == "offer":
		head = Lang.t("%s OFFERS A RACE") % str(n["name"]).left(16)
		line = Menu.offer_track_name(n["track"]).left(40)
	print("[Net] notice: %s - %s" % [head, line])
	_screen.clear()
	_screen.frame(Rect2(Vector2.ZERO, Vector2(PX)), Palette.LIGHT_BLUE, 3.0)
	_screen.text_centered(14, head, Palette.YELLOW, 3.0)
	_screen.text_centered(48, line, Palette.WHITE, 3.0)
	_screen.commit()
	if _layer:
		var win := get_viewport().get_visible_rect().size
		_screen.position = Vector2((win.x - PX.x) * 0.5, 70.0)
	else:
		_panel.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_show_left = SHOW_TIME
	_set_visible(true)
	Sfx.play("beep", -16.0, 0.75)


func _set_visible(on: bool) -> void:
	if _layer:
		_layer.visible = on
	else:
		_panel.visible = on
