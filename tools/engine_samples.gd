extends SceneTree
## Renders listening samples of the engine model (V8Model) as WAV files:
##   godot --headless --path . --script res://tools/engine_samples.gd -- --out=<folder>

const BLOCK := 160

## name: points [time s, rpm, load]
const SAMPLES := {
	"1_idle": [[0.0, 900.0, 0.12], [6.0, 900.0, 0.12]],
	"2_rev_up": [[0.0, 900.0, 0.12], [1.0, 900.0, 0.12], [1.1, 1100.0, 1.0], [5.0, 6500.0, 1.0], [5.6, 6500.0, 1.0]],
	"3_full_load": [[0.0, 5500.0, 1.0], [4.0, 5500.0, 1.0]],
	"4_lift_off": [[0.0, 6200.0, 1.0], [1.5, 6200.0, 1.0], [1.6, 6150.0, 0.0], [6.0, 1200.0, 0.0], [7.0, 900.0, 0.12]],
}


func _init() -> void:
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			dir = a.trim_prefix("--out=")
	if dir == "":
		printerr("--out=<folder> missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(dir)
	for n: String in SAMPLES:
		var t0 := Time.get_ticks_msec()
		var pcm := _render(SAMPLES[n])
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = int(V8Model.RATE)
		w.stereo = true
		w.data = pcm
		var err := w.save_to_wav(dir.path_join(n + ".wav"))
		print("%s: %.1f s, rendered in %d ms, error %d" % [n, pcm.size() / 4.0 / V8Model.RATE, Time.get_ticks_msec() - t0, err])
	quit()


func _render(points: Array) -> PackedByteArray:
	var m := V8Model.new(7)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var first: Array = points[0]
	m.render(int(V8Model.RATE * 0.5), first[1], first[1], first[2], first[2])
	var pcm := PackedByteArray()
	var length: float = points[-1][0]
	var t := 0.0
	var dt := BLOCK / V8Model.RATE
	while t < length:
		var a := _at(points, t)
		var b := _at(points, t + dt)
		# overrun: now and then unburnt mixture goes off in a pipe
		if a.y < 0.05 and a.x > 2200.0 and rng.randf() < 5.0 * dt:
			m.pop(rng.randi() % 8, rng.randf_range(10000.0, 35000.0))
		var start := pcm.size()
		pcm.resize(start + BLOCK * 4)
		var x := m.render(BLOCK, a.x, b.x, a.y, b.y)
		for i in BLOCK:
			pcm.encode_s16(start + i * 4, int(x[i].x * 32000.0))
			pcm.encode_s16(start + i * 4 + 2, int(x[i].y * 32000.0))
		t += dt
	print("  peak jet Mach %.2f" % m.peak_mach)
	return pcm


func _at(points: Array, t: float) -> Vector2:
	for i in range(1, points.size()):
		if t <= points[i][0]:
			var u: float = (t - points[i - 1][0]) / (points[i][0] - points[i - 1][0])
			return Vector2(lerpf(points[i - 1][1], points[i][1], u), lerpf(points[i - 1][2], points[i][2], u))
	return Vector2(points[-1][1], points[-1][2])
