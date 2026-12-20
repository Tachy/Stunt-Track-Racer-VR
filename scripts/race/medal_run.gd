class_name MedalRun
extends Node
## Medal times for tracks that have none yet: a second, invisible game
## process lets the computer drive three laps as fast as the processor can
## (10 s to a minute) and leaves the time with LapRecords. One at a time;
## stopped when an online race begins. The other end: --medal-run in Main.

## The track must stay chosen this long (s): no run for every one passed by.
const SETTLE := 1.0

static var current: MedalRun

var _main: Node
var _pid := -1
var _busy := []              # [id, super, layout hash] being driven
var _wanted := []
var _wait := 0.0
var _tried := {}             # hash + class: no second try in this session


func _init(main: Node) -> void:
	_main = main
	name = "MedalRun"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	current = null
	_stop()


func _stop() -> void:
	if _pid >= 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1
	_busy = []


static func _key(job: Array) -> String:
	return "%s.%s" % [job[2], job[1]]


## The menu shows track id, which has no medal time. True: it is being
## driven or will be.
static func want(id: String, def: Dictionary, super_league: bool) -> bool:
	if current == null:
		return false
	var job := [id, super_league, LapRecords.track_hash(def)]
	if current._busy == job:
		return true
	if current._tried.has(_key(job)):
		return false
	if current._wanted != job:
		current._wanted = job
		current._wait = SETTLE
	return true


## The menu shows something else: no run for what it showed before.
static func forget() -> void:
	if current != null:
		current._wanted = []


func _process(delta: float) -> void:
	var race := _main.get("current") as Race
	if race != null and race.online:
		_wanted = []
		_stop()      # all the power for the race; the menu asks again
		return
	if _pid >= 0:
		if not OS.is_process_running(_pid):
			_tried[_key(_busy)] = true
			_pid = -1
			_busy = []
		return
	if _wanted.is_empty():
		return
	_wait -= delta
	if _wait <= 0.0:
		_busy = _wanted
		_wanted = []
		_start()


func _start() -> void:
	# a log of its own: it must not push the player's logs out
	var args := PackedStringArray(["--headless", "--xr-mode", "off", "--fixed-fps", "120",
		"--log-file", ProjectSettings.globalize_path("user://logs/medal_run.log")])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", "--autopilot", "--medal-run=%s" % _busy[0], "--records=%s" % ProjectSettings.globalize_path(LapRecords.dir)])
	if _busy[1]:
		args.append("--super")
	_pid = OS.create_process(OS.get_executable_path(), args)
	print("[Medal] the computer drives %s%s" % [_busy[0], " (super)" if _busy[1] else ""])
	if _pid < 0:
		_tried[_key(_busy)] = true
		_busy = []
