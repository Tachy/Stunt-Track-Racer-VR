extends Node
## Persistent user settings (user://settings.cfg).

const PATH := "user://settings.cfg"

## 0 = view always level with the horizon, 1 = view fixed to the car.
var tilt_follow := 0.5
## Physical rotation range configured for the wheel (Thrustmaster control panel).
var wheel_range_deg := 900.0
## Maximum road-wheel steering angle. The steering wheel at its end stop
## (wheel_range_deg / 2) gives exactly this angle - linear 1:1 mapping.
var max_wheel_angle_deg := 32.0
## Force feedback strength 0..1 (0 = off), wheels with a motor only.
var ffb_strength := 0.7
## Gearbox: Drivetrain.Mode (0 automatic, 1 shift paddles, 2 paddles and
## clutch pedal). What is really used: InputManager.shift_mode().
var shift_mode := 0
var speed_kmh := false
## Flight pitch assist (the nose follows the flight path in the air): part of
## the difficulty; online the one who offers the race decides.
var pitch_assist := true
var volume := 8
var music := true
var shadows := true
## UI language: "en" (default) or "de".
var language := "en"
var seat_height := 0.0
## Online race server: "host" or "host:port" (default port 27015), set in
## the ONLINE menu, as are the player's name and car colour. Not set (or
## left empty): the game's own server.
const DEFAULT_SERVER := "217.160.63.61"
var server_address := DEFAULT_SERVER
## "" = none chosen: others see an anonymous one (shown_name). The player is
## asked at the first start (name_asked).
var player_name := ""
var guest_number := 0
var name_asked := false
var player_color := Palette.PLAYER_BODY
## Stay signed in to the race server and tell when somebody comes online or
## offers a race (OnlineNotices); off: signed in only in the MULTIPLAYER menu.
var online_notices := true
## Practice without an opponent: the own best lap drives along.
var ghost := true
## Computer opponents in practice (0..8).
var opponents := 1
## An online race we offer: cars (2..9), computer drivers on the free places.
var online_cars := 2
var online_fill := true
## Best laps and the player's name on the server's leaderboards: the player
## is asked first.
enum Board { ASK, ON, OFF }
var leaderboard := Board.ASK
var recenter_offset := Transform3D.IDENTITY
var has_recenter := false


func _ready() -> void:
	load_settings()
	if guest_number <= 0:
		guest_number = randi_range(1, 9999)
	Lang.current = language


## The name others see.
func shown_name() -> String:
	return PlayerName.shown(player_name, guest_number)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	tilt_follow = cfg.get_value("view", "tilt_follow", tilt_follow)
	seat_height = cfg.get_value("view", "seat_height", seat_height)
	has_recenter = cfg.get_value("view", "has_recenter", false)
	recenter_offset = cfg.get_value("view", "recenter_offset", Transform3D.IDENTITY)
	wheel_range_deg = cfg.get_value("wheel", "range_deg", wheel_range_deg)
	max_wheel_angle_deg = cfg.get_value("wheel", "max_wheel_angle_deg", max_wheel_angle_deg)
	ffb_strength = cfg.get_value("wheel", "ffb_strength", ffb_strength)
	shift_mode = clampi(cfg.get_value("wheel", "shift_mode", shift_mode), 0, 2)
	speed_kmh = cfg.get_value("game", "speed_kmh", speed_kmh)
	pitch_assist = cfg.get_value("game", "pitch_assist", pitch_assist)
	volume = cfg.get_value("game", "volume", volume)
	music = cfg.get_value("game", "music", music)
	shadows = cfg.get_value("view", "shadows", shadows)
	language = cfg.get_value("game", "language", language)
	server_address = cfg.get_value("online", "server", server_address)
	if str(server_address).strip_edges() == "":
		server_address = DEFAULT_SERVER
	player_name = cfg.get_value("online", "player_name", player_name)
	guest_number = cfg.get_value("online", "guest_number", guest_number)
	name_asked = cfg.get_value("online", "name_asked", PlayerName.was_chosen(player_name, OS.get_environment("USERNAME")))
	if not name_asked:
		player_name = ""
	player_color = cfg.get_value("online", "player_color", player_color)
	ghost = cfg.get_value("game", "ghost", ghost)
	opponents = clampi(cfg.get_value("game", "opponents", opponents), 0, Rival.MOST)
	online_cars = clampi(cfg.get_value("game", "online_cars", online_cars), 2, Rival.MOST + 1)
	online_fill = cfg.get_value("game", "online_fill", online_fill)
	online_notices = cfg.get_value("online", "notices", online_notices)
	leaderboard = clampi(cfg.get_value("online", "leaderboard", leaderboard), 0, 2) as Board
	apply_volume()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("view", "tilt_follow", tilt_follow)
	cfg.set_value("view", "seat_height", seat_height)
	cfg.set_value("view", "has_recenter", has_recenter)
	cfg.set_value("view", "recenter_offset", recenter_offset)
	cfg.set_value("wheel", "range_deg", wheel_range_deg)
	cfg.set_value("wheel", "max_wheel_angle_deg", max_wheel_angle_deg)
	cfg.set_value("wheel", "ffb_strength", ffb_strength)
	cfg.set_value("wheel", "shift_mode", shift_mode)
	cfg.set_value("game", "speed_kmh", speed_kmh)
	cfg.set_value("game", "pitch_assist", pitch_assist)
	cfg.set_value("game", "volume", volume)
	cfg.set_value("game", "music", music)
	cfg.set_value("view", "shadows", shadows)
	cfg.set_value("game", "language", language)
	cfg.set_value("online", "server", server_address)
	cfg.set_value("online", "player_name", player_name)
	cfg.set_value("online", "guest_number", guest_number)
	cfg.set_value("online", "name_asked", name_asked)
	cfg.set_value("online", "player_color", player_color)
	cfg.set_value("online", "notices", online_notices)
	cfg.set_value("online", "leaderboard", leaderboard)
	cfg.set_value("game", "ghost", ghost)
	cfg.set_value("game", "opponents", opponents)
	cfg.set_value("game", "online_cars", online_cars)
	cfg.set_value("game", "online_fill", online_fill)
	cfg.save(PATH)


func apply_volume() -> void:
	var db := linear_to_db(clampf(volume / 10.0, 0.0001, 1.0))
	AudioServer.set_bus_volume_db(0, db)
