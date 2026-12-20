extends SceneTree
## Lets the computer drive every built-in track and writes
## scripts/race/medal_times.gd. Run it after a built-in track (or the driving
## physics) has changed:
##   godot --headless --xr-mode off --path . --script res://tools/medal_times.gd

const HEAD := """class_name MedalTimes
## Laps the computer drove on the built-in tracks (s): the gold times.
## Written by tools/medal_times.gd - run it again when a track has changed.

const TIMES := {
"""


func _init() -> void:
	var dir := ProjectSettings.globalize_path("user://medal_tool")
	LapRecords.dir = dir
	var out := HEAD
	var ok := true
	for id in TrackLibrary.ORDER:
		var def := TrackLibrary.get_def(id)
		OS.execute(OS.get_executable_path(), ["--headless", "--xr-mode", "off", "--fixed-fps", "120",
			"--path", ProjectSettings.globalize_path("res://"), "--", "--autopilot", "--medal-run=" + id, "--records=" + dir])
		var t: float = LapRecords._read(LapRecords._gold_path(def)).get("gold", 0.0)
		DirAccess.remove_absolute(LapRecords._gold_path(def))
		print("%s %.3f" % [id, t])
		ok = ok and t > 0.0
		out += "\t\"%s\": {\"hash\": \"%s\", \"gold\": %.3f},\n" % [id, LapRecords.track_hash(def), t]
	if ok:
		var f := FileAccess.open("res://scripts/race/medal_times.gd", FileAccess.WRITE)
		f.store_string(out + "}\n")
		f.close()
	else:
		printerr("a track without a time - nothing written")
	DirAccess.remove_absolute(dir.path_join("medals"))
	DirAccess.remove_absolute(dir)
	quit(0 if ok else 1)
