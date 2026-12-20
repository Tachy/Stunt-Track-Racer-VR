class_name Leaderboard
extends Node
## The leaderboards of the race server (Net.board): sends the player's best
## laps of the built-in tracks with their drives - only with the player's
## consent (Settings.leaderboard), never during an online race - and fetches
## lists and the drives of others. Which laps the server has settled stands in
## sent.json beside the best laps. Protocol: docs/net-protocol.md.

signal list_changed                     # list
signal placed(track: String, super_league: bool, place: int, count: int)
signal drive_loaded(drive: LapDrive)    # null: it did not arrive

const PART_INTERVAL := 0.02      # s between two parts of a drive ...
const WINDOW := 5                # ... of which so many are under way at once
const PATIENCE := 20.0           # s without an answer: given up until the next connection
const RETRY := 70.0              # s, when the server has had too much at once

static var key_file := "user://player.key"

## The list asked for last: {track, super, count, place, time, lines}
## (NetCodec EV_BOARD), {} while it is on its way.
var list := {}
## The ghost picked from a list: {track, super, name, time, drive}, {} for the
## player's own best lap.
var ghost := {}

var _net: Node                   # Net
var _key := PackedByteArray()
var _want: Array = []            # [track id, super] of the list asked for
var _todo: Array = []            # [track id, super], laps to look at
var _lap := {}                   # the one being sent: {track, super, hash, time, assist, data, at}
var _sending := false            # its drive is wanted
var _wait := 0.0                 # s since the last answer or part
var _pause := 0.0
var _part_t := 0.0
var _task := -1
var _asked := {}                 # drive asked for: {track, super, line}
var _asked_wait := 0.0
var _drive_in := PackedByteArray()
var _drive_parts := 0


func _init(net: Node) -> void:
	_net = net
	name = "Leaderboard"


func _exit_tree() -> void:
	_wait_task()


## Signed in: whatever is not on the server yet goes there.
func restart() -> void:
	_lap = {}
	_sending = false
	_pause = 0.0
	if Settings.leaderboard == Settings.Board.ON:
		for id in TrackLibrary.ORDER:
			for s in [false, true]:
				add(id, s)
	if list.is_empty() and not _want.is_empty():
		_ask()


## The best lap of the track has changed (or might have).
func add(id: String, super_league: bool) -> void:
	if not [id, super_league] in _todo and TrackLibrary.ORDER.has(id):
		_todo.append([id, super_league])


## Is there a lap that could go on a list?
static func has_laps() -> bool:
	for id in TrackLibrary.ORDER:
		for s in [false, true]:
			if FileAccess.file_exists(LapRecords._best_path(id, s)):
				return true
	return false


## The random key that tells one player from another; made when first needed.
func key() -> PackedByteArray:
	if _key.is_empty():
		if FileAccess.file_exists(key_file):
			_key = FileAccess.get_file_as_string(key_file).strip_edges().hex_decode()
		if _key.size() != NetCodec.KEY_SIZE:
			_key = Crypto.new().generate_random_bytes(NetCodec.KEY_SIZE)
			var f := FileAccess.open(key_file, FileAccess.WRITE)
			if f:
				f.store_string(_key.hex_encode())
	return _key


## Zeros (nobody) for a player who never had a lap sent.
func _key_or_none() -> PackedByteArray:
	if Settings.leaderboard == Settings.Board.ON or FileAccess.file_exists(key_file):
		return key()
	var none := PackedByteArray()
	none.resize(NetCodec.KEY_SIZE)
	return none


# --- requests ------------------------------------------------------------------------

## Asks for a list (list_changed); not signed in yet: as soon as we are.
func ask_list(id: String, super_league: bool) -> void:
	list = {}
	_want = [id, super_league]
	if _net.is_online():
		_ask()


func _ask() -> void:
	_net.send_event(NetCodec.EV_ASK_BOARD, NetCodec.ev_ask_board(_want[0], _want[1], _hash(_want[0]), _key_or_none()))


static func _hash(id: String) -> String:
	return LapRecords.track_hash(TrackLibrary.get_def(id))


## Fetches the drive of a line of the list (drive_loaded).
func ask_drive(line: Dictionary) -> void:
	_asked = {"track": list["track"], "super": list["super"], "line": line}
	_asked_wait = 0.0
	_drive_in = PackedByteArray()
	_drive_parts = 0
	_net.send_event(NetCodec.EV_ASK_DRIVE, NetCodec.ev_ask_drive(list["track"], list["super"], _hash(list["track"]), line["id"]))


func is_loading() -> bool:
	return not _asked.is_empty()


## Takes all laps of the player off the lists.
func forget() -> void:
	_todo.clear()
	_lap = {}
	_sending = false
	_net.send_event(NetCodec.EV_FORGET, key())


## The ghost picked for a practice on the track, null: none.
func ghost_drive(id: String, super_league: bool) -> LapDrive:
	return ghost["drive"] if ghost.get("track", "") == id and ghost.get("super", false) == super_league else null


# --- sending laps --------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _asked.is_empty():
		_asked_wait += delta
		if _asked_wait > PATIENCE or not _net.is_online():
			_drive_done(null)
	if not _net.is_online() or Settings.leaderboard != Settings.Board.ON or _net.slot >= 0:
		return
	if _pause > 0.0:
		_pause -= delta
		return
	if _lap.is_empty():
		if _task >= 0:
			if WorkerThreadPool.is_task_completed(_task):
				_wait_task()
		elif not _todo.is_empty():
			# reading and unpacking the file must not hold up a frame
			_task = WorkerThreadPool.add_task(_read.bind(_todo.pop_front(), LapRecords.dir))
		return
	_wait += delta
	if _wait > PATIENCE:
		# no answer (an older server): tried again at the next connection
		_lap = {}
		_todo.clear()
		_sending = false
		return
	_part_t += delta
	if _sending and _part_t >= PART_INTERVAL and _net.events_under_way() < WINDOW:
		_part_t = 0.0
		_wait = 0.0
		var data: PackedByteArray = _lap["data"]
		var parts := NetCodec.drive_parts(data.size())
		var k: int = _lap["at"]
		_net.send_event(NetCodec.EV_DRIVE, NetCodec.ev_drive(k, parts, data.slice(k * NetCodec.TRACK_PART, (k + 1) * NetCodec.TRACK_PART)))
		_lap["at"] = k + 1
		_sending = k + 1 < parts


func _wait_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## In a worker: the stored best lap, if the server has not settled it yet.
func _read(what: Array, dir: String) -> void:
	var def := TrackLibrary.get_def(what[0])
	var b := LapRecords.load_packed(what[0], def, what[1])
	if b.is_empty():
		return
	var hash := LapRecords.track_hash(def)
	if LapRecords._read(dir.path_join("sent.json")).get(_name(what[0], what[1]), "") == _mark(hash, b["time"]):
		return
	b.merge({"track": what[0], "super": what[1], "hash": hash, "at": 0})
	_offer.call_deferred(b)


static func _name(id: String, super_league: bool) -> String:
	return "%s.%s" % [id, LapRecords._class(super_league)]


static func _mark(hash: String, time: float) -> String:
	return "%s %d" % [hash, roundi(time * 1000.0)]


func _offer(b: Dictionary) -> void:
	if not _net.is_online() or Settings.leaderboard != Settings.Board.ON:
		return
	_lap = b
	_wait = 0.0
	_sending = false
	_net.send_event(NetCodec.EV_RECORD, NetCodec.ev_record(b["track"], b["super"], b["hash"], key(), b["time"], not b["assist"],
		NetCodec.drive_parts(b["data"].size())))


## Settled: this lap is not offered again.
func _settled() -> void:
	var file := LapRecords.dir.path_join("sent.json")
	var sent := LapRecords._read(file)
	sent[_name(_lap["track"], _lap["super"])] = _mark(_lap["hash"], _lap["time"])
	LapRecords._write(file, sent)


## All laps are offered anew (switched on again, another server).
func forget_sent() -> void:
	var file := LapRecords.dir.path_join("sent.json")
	if FileAccess.file_exists(file):
		DirAccess.remove_absolute(file)


# --- answers (Net) -------------------------------------------------------------------

func handle(e: Dictionary) -> void:
	match e["kind"]:
		NetCodec.EV_BOARD:
			if [e["track"], e["super"]] == _want:
				list = e
				list_changed.emit()
		NetCodec.EV_PLACE:
			if not _lap.is_empty() and e["track"] == _lap["track"] and e["super"] == _lap["super"]:
				_on_place(e)
		NetCodec.EV_DRIVE:
			if _asked.is_empty():
				return
			_asked_wait = 0.0
			if e["parts"] == 0 or e["part"] != _drive_parts:
				_drive_done(null)
				return
			_drive_in.append_array(e["data"])
			_drive_parts += 1
			if _drive_parts == e["parts"]:
				_drive_done(LapDrive.from_bytes(_drive_in.decompress_dynamic(LapRecords.MAX_DRIVE, FileAccess.COMPRESSION_DEFLATE)))


func _on_place(e: Dictionary) -> void:
	_wait = 0.0
	if e["status"] == NetCodec.PLACE_SEND:
		_sending = true
		return
	print("[Net] lap %.3f on %s: status %d, place %d of %d" % [_lap["time"], e["track"], e["status"], e["place"], e["count"]])
	if e["status"] == NetCodec.PLACE_LATER:
		_pause = RETRY
		add(_lap["track"], _lap["super"])
	else:
		_settled()
	_lap = {}
	_sending = false
	if e["status"] == NetCodec.PLACE_ON:
		placed.emit(e["track"], e["super"], e["place"], e["count"])


func _drive_done(d: LapDrive) -> void:
	if d:
		var line: Dictionary = _asked["line"]
		ghost = {"track": _asked["track"], "super": _asked["super"], "name": line["name"], "time": line["time"], "drive": d}
	_asked = {}
	_drive_in = PackedByteArray()
	drive_loaded.emit(d)
