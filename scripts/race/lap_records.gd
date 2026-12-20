class_name LapRecords
## The player's best lap of every track with its drive (LapDrive, the ghost
## car), and the medal times. Files in user://records: one per track and car
## class, worth nothing once the track has changed. Medal times: built-in
## tracks from MedalTimes, the others from laps the computer drove in the
## background (MedalRun), one file per track layout.

const SILVER := 1.05
const BRONZE := 1.15
## What shapes the drive; name, theme and division do not.
const LAYOUT := ["pieces", "heights", "waves", "base", "boost", "boost_super"]
const MEDAL_NAMES := ["", "BRONZE", "SILVER", "GOLD"]
const MEDAL_COLORS := [Color.WHITE, Color("#d08a4a"), Color("#c8d0d8"), Color("#ffd23c")]
const MAX_DRIVE := 8 * 1024 * 1024

static var dir := "user://records"


# --- which track ---------------------------------------------------------------------

## The same for tracks that drive alike, however their numbers are written.
static func track_hash(def: Dictionary) -> String:
	var parts := PackedStringArray()
	for k in LAYOUT:
		parts.append(k + "=" + _plain(def.get(k)))
	return "|".join(parts).md5_text()


static func _plain(v: Variant) -> String:
	if v is Dictionary:
		var keys: Array = v.keys()
		keys.sort()
		var out := PackedStringArray()
		for k in keys:
			out.append("%s:%s" % [k, _plain(v[k])])
		return "{" + ",".join(out) + "}"
	if v is Array:
		return "[" + ",".join(PackedStringArray(v.map(_plain))) + "]"
	if v is int or v is float:
		var t := "%.3f" % float(v)
		return "0.000" if t == "-0.000" else t
	return "" if v == null or (v is bool and not v) else str(v)


static func _class(super_league: bool) -> String:
	return "super" if super_league else "std"


static func _best_path(id: String, super_league: bool) -> String:
	return dir.path_join("%s.%s.json" % [id.replace("/", "_"), _class(super_league)])


# --- best lap ------------------------------------------------------------------------

## {time, assist, data (the packed drive)}, {} if there is none for the track
## as it is.
static func load_packed(id: String, def: Dictionary, super_league: bool) -> Dictionary:
	var data := _read(_best_path(id, super_league))
	if str(data.get("hash", "")) != track_hash(def) or not data.get("time") is float or not data.get("drive") is String:
		return {}
	var raw := Marshalls.base64_to_raw(data["drive"])
	if raw.is_empty() or data["time"] <= 0.0:
		return {}
	return {"time": data["time"], "assist": data.get("assist", true), "data": raw}


## {time, assist, drive (LapDrive)}, {} if there is none for the track as it is.
static func load_best(id: String, def: Dictionary, super_league: bool) -> Dictionary:
	var p := load_packed(id, def, super_league)
	if p.is_empty():
		return {}
	var drive := LapDrive.from_bytes((p["data"] as PackedByteArray).decompress_dynamic(MAX_DRIVE, FileAccess.COMPRESSION_DEFLATE))
	if drive == null:
		return {}
	return {"time": p["time"], "assist": p["assist"], "drive": drive}


static func save_best(id: String, def: Dictionary, super_league: bool, time: float, assist: bool, drive: LapDrive) -> bool:
	return _write(_best_path(id, super_league), {"hash": track_hash(def), "time": time, "assist": assist,
		"drive": Marshalls.raw_to_base64(drive.to_bytes().compress(FileAccess.COMPRESSION_DEFLATE))})


## The track file was renamed: its best laps go along.
static func rename(old_id: String, new_id: String) -> void:
	erase(new_id)
	for s in [false, true]:
		if FileAccess.file_exists(_best_path(old_id, s)):
			DirAccess.rename_absolute(_best_path(old_id, s), _best_path(new_id, s))


static func erase(id: String) -> void:
	for s in [false, true]:
		if FileAccess.file_exists(_best_path(id, s)):
			DirAccess.remove_absolute(_best_path(id, s))


# --- medals --------------------------------------------------------------------------

static func _gold_path(def: Dictionary, super_league: bool) -> String:
	return dir.path_join("medals/%s.%s.json" % [track_hash(def), _class(super_league)])


## The computer's best lap: -1 not driven yet, 0 it does not manage the track.
static func gold_time(id: String, def: Dictionary, super_league: bool) -> float:
	var m: Dictionary = MedalTimes.TIMES.get(id, {})
	if m.get("hash", "") == track_hash(def):
		return m[_class(super_league)]
	var data := _read(_gold_path(def, super_league))
	return data["gold"] if data.get("gold") is float else -1.0


static func save_gold(def: Dictionary, super_league: bool, time: float) -> bool:
	return _write(_gold_path(def, super_league), {"gold": time})


## Times to beat [gold, silver, bronze], to the tenth as they are shown.
static func limits(gold: float) -> Array:
	return [snappedf(gold, 0.1), snappedf(gold * SILVER, 0.1), snappedf(gold * BRONZE, 0.1)]


## 3 gold, 2 silver, 1 bronze, 0 none - by the times as shown.
static func medal(time: float, gold: float) -> int:
	if time <= 0.0 or gold <= 0.0:
		return 0
	var l := limits(gold)
	for k in 3:
		if snappedf(time, 0.1) <= l[k] + 0.01:
			return 3 - k
	return 0


# --- files ---------------------------------------------------------------------------

static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()     # (parse_string would report a damaged file as an error)
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data


## Written beside and swapped in: never half a file.
static func _write(path: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "", true, true))
	f.close()
	return DirAccess.rename_absolute(path + ".tmp", path) == OK
