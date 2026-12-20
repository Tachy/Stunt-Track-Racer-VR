extends SceneTree
## Lets the computer drive every built-in track in both car classes and writes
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
		var t := []
		for sup in [false, true]:
			var args := ["--headless", "--xr-mode", "off", "--fixed-fps", "120", "--path", ProjectSettings.globalize_path("res://"),
				"--", "--autopilot", "--medal-run=" + id, "--records=" + dir]
			if sup:
				args.append("--super")
			OS.execute(OS.get_executable_path(), args)
			t.append(LapRecords._read(LapRecords._gold_path(def, sup)).get("gold", 0.0))
			DirAccess.remove_absolute(LapRecords._gold_path(def, sup))
		print("%s %.3f  super %.3f" % [id, t[0], t[1]])
		ok = ok and t[0] > 0.0 and t[1] > 0.0
		out += "\t\"%s\": {\"hash\": \"%s\", \"std\": %.3f, \"super\": %.3f},\n" % [id, LapRecords.track_hash(def), t[0], t[1]]
	if ok:
		var f := FileAccess.open("res://scripts/race/medal_times.gd", FileAccess.WRITE)
		f.store_string(out + "}\n")
		f.close()
	else:
		printerr("a track without a time - nothing written")
	DirAccess.remove_absolute(dir.path_join("medals"))
	DirAccess.remove_absolute(dir)
	quit(0 if ok else 1)
