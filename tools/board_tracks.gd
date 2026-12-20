extends SceneTree
## Writes server/tracks.json: the built-in tracks as the server knows them
## for the leaderboards. Run it after a built-in track has changed (the tests
## tell), then deploy the server:
##   godot --headless --xr-mode off --path . --script res://tools/board_tracks.gd

const FILE := "res://server/tracks.json"
const GATES := 16


## [{id, hash, length, gates: [[x, z], ...]}], the last gate on the line.
static func text() -> String:
	var lines := PackedStringArray()
	for id in TrackLibrary.ORDER:
		var def := TrackLibrary.get_def(id)
		var path := TrackPath.new(def)
		var gates := PackedStringArray()
		for k in range(1, GATES + 1):
			var p := path.frame_at_s(path.wrap_s(path.total_length * k / GATES)).origin
			gates.append("[%.1f, %.1f]" % [p.x, p.z])
		lines.append("  {\"id\": \"%s\", \"hash\": \"%s\", \"length\": %.1f, \"gates\": [%s]}" % [id, LapRecords.track_hash(def), path.total_length, ", ".join(gates)])
	return "[\n" + ",\n".join(lines) + "\n]\n"


func _init() -> void:
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	f.store_string(text())
	f.close()
	quit()
