extends SceneTree
## Headless logic tests. Run:
##   godot --headless --xr-mode off --path . --script res://tests/run_tests.gd

var _passed := 0
var _failed := 0
var _current := ""


func _init() -> void:
	var tests := [
		"test_cockpit_half_pitch", "test_cockpit_half_roll", "test_cockpit_extremes",
		"test_recenter", "test_examples_install", "test_tracks_closed", "test_track_heights", "test_track_mesh",
		"test_lap_tracker", "test_recovery", "test_bridge", "test_fallen_on_bridge", "test_below_road", "test_damage", "test_league", "test_division_1_won",
		"test_league_roundtrip", "test_input_norm", "test_ffb_model", "test_ai_profile", "test_boost_plan", "test_bridge_plan", "test_front_suspension",
		"test_custom1_layout", "test_loop_geometry", "test_tilt_rule", "test_tumble_view", "test_shifted_loop_view", "test_crane_chains",
		"test_no_unintended_crossings", "test_legacy_save_ids", "test_translations",
		"test_lobby_notices", "test_player_name", "test_lap_records", "test_before_the_line", "test_start_grid", "test_standings", "test_traffic", "test_ai_side_drift", "test_quit_through_sfx", "test_draw_drivers", "test_lap_drive", "test_medal_times", "test_net_golden", "test_board_tracks", "test_version_needed", "test_net_roundtrip", "test_title_music", "test_doppler_source", "test_doppler_listener", "test_sound_travel_time", "test_tunnel_track", "test_tunnel_mesh_and_ground", "test_stunts_below_ground", "test_editor_basics", "test_editor_grid_lines", "test_editor_step_piece", "test_editor_closing", "test_editor_crossings", "test_editor_cut", "test_editor_widen_gap", "test_editor_widen_tail_heights", "test_editor_drag_history", "test_road_map", "test_editor_history", "test_editor_move", "test_editor_move_start", "test_editor_nudge", "test_editor_reverse", "test_track_waves", "test_editor_move_points", "test_height_ribbon", "test_editor_view_dome", "test_editor_plane_hit", "test_gap_mask", "test_gap_preview", "test_wall_on_sample", "test_wall_mesh_upright", "test_official_in_editor", "test_loop_radius", "test_corkscrew", "test_corkscrews_in_a_row", "test_slab_meets_walls", "test_corkscrew_flat_across", "test_corkscrew_editor", "test_editor_heights", "test_editor_crossing_heights", "test_custom_track_delete", "test_track_share", "test_editor_deep_tunnel", "test_road_stripes", "test_steep_road_black", "test_crane_before_black_walls", "test_jump_align", "test_parachute", "test_road_on_ground", "test_bank_hold", "test_crane_motor_sound", "test_engine_start_stop", "test_v8_firing", "test_v8_pipe", "test_v8_load", "test_v8_loops", "test_v8_clean", "test_drivetrain", "test_manual_gears", "test_clutch", "test_wind_noise", "test_speed_signs", "test_tyre_squeal", "test_wall_point_roles", "test_piece_tiles", "test_palette_bridge", "test_piece_mini", "test_open_path_ends", "test_piece_palette_layout", "test_league_pits_vertical", "test_driver_ik", "test_driver_grip", "test_driver_shift", "test_driver_pedals", "test_driver_fast_wheel", "test_driver_shift_fast", "test_driver_shift_blends", "test_driver_hand_state", "test_driver_grip_range", "test_driver_grip_hysteresis", "test_driver_shift_after_flick", "test_driver_grip_fuzz", "test_driver_lever", "test_driver_feet", "test_cockpit_parts", "test_closed_footwell", "test_driver_figure", "test_driver_figure_grip_range", "test_driver_wrist_line", "test_driver_in_model", "test_driver_clear_of_dashboard", "test_ghost_driver_hidden",
	]
	for t in tests:
		_current = t
		call(t)
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, what: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL [%s] %s" % [_current, what])


func near(a: float, b: float, eps := 1e-3) -> bool:
	return absf(a - b) <= eps


# --- cockpit / VR view ----------------------------------------------------------------

func test_cockpit_half_pitch() -> void:
	var yaw := 0.7
	var car := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(20.0))
	var b := CockpitMath.view_basis(car, 0.5)
	check(near(rad_to_deg(CockpitMath.pitch_of(b)), 10.0, 0.05), "pitch 20 -> 10 (got %f)" % rad_to_deg(CockpitMath.pitch_of(b)))
	check(near(CockpitMath.yaw_of(b), yaw, 1e-3), "yaw preserved")


func test_cockpit_half_roll() -> void:
	var car := Basis(Vector3.UP, -1.2) * Basis(Vector3.FORWARD, deg_to_rad(30.0))
	var b := CockpitMath.view_basis(car, 0.5)
	check(near(absf(rad_to_deg(CockpitMath.roll_of(b))), 15.0, 0.05), "roll 30 -> 15 (got %f)" % rad_to_deg(CockpitMath.roll_of(b)))


func test_cockpit_extremes() -> void:
	var car := Basis(Vector3.UP, 0.3) * Basis(Vector3.RIGHT, 0.4) * Basis(Vector3.FORWARD, 0.2)
	var b0 := CockpitMath.view_basis(car, 0.0)
	check(near(CockpitMath.pitch_of(b0), 0.0) and near(CockpitMath.roll_of(b0), 0.0), "tilt 0 is level")
	var b1 := CockpitMath.view_basis(car, 1.0)
	check(b1.is_equal_approx(car.orthonormalized()), "tilt 1 follows car")
	# nose straight up must not produce NaN
	var vertical := Basis(Vector3.RIGHT, PI * 0.5)
	var bv := CockpitMath.view_basis(vertical, 0.5)
	check(not is_nan(bv.x.x), "vertical car no NaN")
	var xf := Transform3D(car, Vector3(5, 6, 7))
	var bt := CockpitMath.base_transform(xf, Vector3(0, 1, 0.3), 0.5)
	check(bt.origin.is_equal_approx(xf * Vector3(0, 1, 0.3)), "eye point at seat")


func test_recenter() -> void:
	var base := Transform3D(CockpitMath.view_basis(Basis(Vector3.UP, 0.4) * Basis(Vector3.RIGHT, 0.2), 0.5), Vector3(10, 5, -3))
	var head := Transform3D(Basis(Vector3.UP, 0.9) * Basis(Vector3.RIGHT, -0.15), Vector3(0.2, 1.1, 0.4))
	var off := CockpitMath.recenter_offset(head)
	var origin := CockpitMath.origin_transform(base, off)
	var cam := origin * head
	check(cam.origin.is_equal_approx(base.origin), "head at eye point after recenter")
	check(near(CockpitMath.yaw_of(cam.basis), CockpitMath.yaw_of(base.basis), 1e-3), "head yaw matches base yaw")
	# moving the head 10 cm to the left moves the camera 10 cm along base -X
	var head2 := Transform3D(head.basis, head.origin + Basis(Vector3.UP, 0.9) * Vector3(-0.1, 0, 0))
	var cam2 := origin * head2
	check(near((cam2.origin - cam.origin).dot(base.basis.x.normalized()), -0.1, 1e-3), "6DOF relative to base")


# --- tracks ---------------------------------------------------------------------------

## The league tracks and the shipped example tracks.
func _track_ids() -> Array:
	return TrackLibrary.ORDER + TrackLibrary.EXAMPLES.map(func(e): return TrackLibrary.EXAMPLE_PREFIX + e)


## The example tracks: shipped, copied once into the own tracks (never over
## an own file of the same name, a deleted one does not come back).
func test_examples_install() -> void:
	var dir := "user://test_examples"
	var marker := dir.path_join("installed.txt")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for ex in TrackLibrary.EXAMPLES:
		var d := TrackLibrary.load_example(ex)
		check(d.get("def") is Dictionary and not d.has("official"), "example %s shipped as an own track" % ex)
		check(not TrackLibrary.is_official(ex), "example %s is no official track" % ex)
	# an own file of the same name stays
	var own := FileAccess.open(dir.path_join("grand_tour.json"), FileAccess.WRITE)
	own.store_string("{\"name\": \"mine\"}")
	own.close()
	var copied := TrackLibrary.install_examples(dir, marker)
	check(copied == ["loop_and_jump"], "copied the missing example only (%s)" % [copied])
	check(FileAccess.get_file_as_string(dir.path_join("grand_tour.json")).contains("mine"), "own file not overwritten")
	check(FileAccess.get_file_as_string(dir.path_join("loop_and_jump.json")) == FileAccess.get_file_as_string(TrackLibrary.example_path("loop_and_jump")), "example copied as it is")
	DirAccess.remove_absolute(dir.path_join("loop_and_jump.json"))
	check(TrackLibrary.install_examples(dir, marker).is_empty(), "a deleted example does not come back")
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


func test_tracks_closed() -> void:
	check(TrackLibrary.ORDER.size() == 8, "8 tracks")
	for id in TrackLibrary.ORDER:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		check(p.closure_error < 0.5, "%s closed (err %.3f)" % [id, p.closure_error])
		check(p.heading_error < 0.01, "%s heading closed" % id)
		check(p.total_length > 700.0, "%s length %.0f" % [id, p.total_length])
		check(p.n > 600, "%s samples" % id)


func test_track_heights() -> void:
	for id in TrackLibrary.ORDER:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var ok := true
		for i in p.n:
			var j := (i + 1) % p.n
			# steps only at the vertical walls of pits and ski jumps
			if p.road[i] == 1 and p.road[j] == 1 and p.steep[i] == 0 and p.step[i] == 0 and absf(p.center[j].y - p.center[i].y) > 1.0:
				ok = false
		check(ok, "%s no height steps on road" % id)
		check(p.center[0].distance_to(p.center[p.n - 1]) < 2.0, "%s seam continuous" % id)


func test_track_mesh() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/grand_tour"))     # has a drawbridge
	var node := TrackNode.new().build(p)
	var mi: MeshInstance3D = node.get_node("TrackMesh")
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	check(verts.size() > 1000 and verts.size() % 3 == 0, "mesh triangles")
	check(node.get_node("RoadBody") != null and node.get_node("WallBody") != null, "collision bodies")
	var leaves := 0
	for c in node.get_children():
		if c is AnimatableBody3D:
			leaves += 1
	check(leaves == 2, "drawbridge has 2 leaves")
	node.free()


func test_lap_tracker() -> void:
	var lt := LapTracker.new(6, 0)
	var laps := 0
	for piece in [1, 2, 3, 4, 5, 0]:
		if lt.update(piece):
			laps += 1
	check(laps == 1 and lt.laps_done == 1, "one lap")
	var lt2 := LapTracker.new(10, 0)
	lt2.update(1)
	lt2.update(6)        # shortcut, ignored
	lt2.update(0)
	check(lt2.laps_done == 0, "shortcut not counted")
	var lt3 := LapTracker.new(10, 0)
	for piece in [1, 2, 4, 5, 6, 7, 9, 0]:  # skipping single short pieces is ok
		lt3.update(piece)
	check(lt3.laps_done == 1, "skip one piece ok")


## The crane sets the car down where it left the road, back to at least
## JUMP_RUNUP before a jump and before a tunnel; never on a loop, a gap, a
## drawbridge, a deck, a "no crane" piece or under another road. Curves and
## open cuts are fine. (Checked here against the track data, not with the
## crane's own rule.)
func test_recovery() -> void:
	var curves := 0
	var cuts := 0
	for id in _track_ids():
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var jumps := p.crane_jumps()
		var bad := ""
		var runup := true
		var exact := true
		var behind := true
		var s := 0.0
		while s < p.total_length:
			var rs := p.recovery_s(s)
			var k := p.index_at_s(rs)
			var why := _no_crane_reason(p, k)
			if why != "" and bad == "":
				bad = "%s at s=%.0f (from %.0f)" % [why, rs, s]
			runup = runup and _jump_clear(p, jumps, rs, 0.5)
			if _no_crane_reason(p, p.index_at_s(s)) == "" and _jump_clear(p, jumps, s, 0.0):
				exact = exact and is_equal_approx(rs, p.wrap_s(s))
				var pc: Dictionary = p.pieces[p.piece_of[k]]
				if pc["type"] != "S":
					curves += 1
				if p.cut[k] == 1:
					cuts += 1
			elif p.delta_s(rs, s) <= 0.0:
				behind = false
			s += 7.0
		check(bad == "", "%s: crane sets down on plain road only %s" % [id, bad])
		check(runup, "%s: crane sets down %d m before a jump at least" % [id, TrackPath.JUMP_RUNUP])
		check(exact, "%s: crane sets down where the car left the road" % id)
		check(behind, "%s: crane goes back, not on" % id)
	check(curves > 0, "crane sets down in curves (%d spots)" % curves)
	check(cuts > 0, "crane sets down in open cuts (%d spots)" % cuts)

## Why the crane must not set a car down at sample i ("" = it may).
func _no_crane_reason(p: TrackPath, i: int) -> String:
	var pc: Dictionary = p.pieces[p.piece_of[i]]
	if p.road[i] != 1:
		return "no road"
	if p.tunnel[i] == 1:
		return "tunnel"
	if p.loop_mask[i] == 1:
		return "loop"
	if p.deck[i] == 1:
		return "deck"
	if pc["bridge"] or p.bridge_zone[i] == 1:
		return "drawbridge"
	if (p.pit_mask.size() == p.n and p.pit_mask[i] == 1) or (p.step.size() == p.n and p.step[i] == 1):
		return "pit"
	for j in p.n:
		if p.center[j].y > p.center[i].y + 2.0 and absf(p.delta_s(p.s_arr[i], p.s_arr[j])) > 30.0:
			var d := Vector2(p.center[j].x - p.center[i].x, p.center[j].z - p.center[i].z).length()
			if d < p.half_width[i] + p.half_width[j] + 2.0:
				return "under a road"
	return ""


## No jump within JUMP_RUNUP (less tolerance, m) ahead of s, and s not on one.
func _jump_clear(p: TrackPath, jumps: Array, s: float, tolerance: float) -> bool:
	var k := p.index_at_s(s)
	for jp in jumps:
		var ahead := fposmod(p.s_arr[jp[0]] - s, p.total_length)
		if ahead < TrackPath.JUMP_RUNUP - tolerance or p._fwd_dist(jp[0], k) <= p._fwd_dist(jp[0], jp[1]):
			return false
	return true


## Below the road: straight down from the road's height (not along its
## normal: past a steep take-off lip a flying car would count as under it -
## The Tower's big jump switched the flight assist off that way).
func test_below_road() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("the_tower"))
	var lip := -1
	for i in range(p.index_at_s(400.0), p.index_at_s(470.0)):
		if p.forward[i].y > 0.5 and p.center[i + 1].y < p.center[i].y - 10.0:
			lip = i
			break
	check(lip >= 0, "The Tower: the take-off lip found")
	var fwd := Vector3(p.forward[lip].x, 0.0, p.forward[lip].z).normalized()
	var flying := p.center[lip] + fwd * 26.0
	flying.y = 52.6
	check(p.nearest(flying, lip, 40) == lip, "in flight the lip is still the nearest road point")
	check(p.height_above(flying, lip) < -1.2, "along the lip's normal the car seems under it (the old test)")
	check(not p.below_road(flying, p.index_at_s(p.s_of(flying, lip))), "flying over the jump: not below the road under it")
	# Ski Flyer: in flight below the lip's height, high over the road under it
	var sk := TrackPath.new(TrackLibrary.get_def("ski_flyer"))
	var k := sk.index_at_s(1263.6)
	check(not sk.below_road(sk.center[k] + Vector3.UP * 50.0, k), "Ski Flyer: 50 m over the road in flight - not below")
	var j := p.index_at_s(380.0)
	var beside := p.center[j] + p.right_flat[j] * (p.half_width[j] + 3.0) + Vector3.DOWN * 5.0
	check(p.below_road(beside, j), "beside a straight 5 m lower: below the road")
	check(not p.below_road(p.center[j] + Vector3.UP * 0.6, j), "on the road: not below")


## A car on a drawbridge has not fallen off (its engine must not stall
## there); through the open bridge, beside or below the road it has.
func test_fallen_on_bridge() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/loop_and_jump"))
	var i := -1
	for k in p.n:
		if p.bridge_zone[k] == 1:
			i = k
			break
	check(i >= 0, "bridge zone found")
	var h := p.road_height(i)
	check(not p.fallen(i, 0.0, h + 0.5), "on the bridge leaves: not fallen")
	check(p.fallen(i, 0.0, h - 8.0), "through the open bridge: fallen")
	var j := 0
	while p.road[j] != 1 or p.ground_floor[j] == 1 or (p.pit_mask.size() == p.n and p.pit_mask[j] == 1):
		j += 1
	var hj := p.road_height(j)
	check(not p.fallen(j, 0.0, hj + 0.5), "on the road: not fallen")
	check(not p.fallen(j, p.half_width[j] + 2.0, hj + 0.5), "beside the road, as high: not fallen")
	check(p.fallen(j, p.half_width[j] + 2.0, hj - 5.0), "beside and below the road: fallen")


func test_bridge() -> void:
	check(near(TrackPath.bridge_angle(0.0), 0.0), "bridge closed at t=0")
	var max_a := 0.0
	for k in 200:
		max_a = maxf(max_a, TrackPath.bridge_angle(k * 0.1))
	check(near(max_a, TrackPath.BRIDGE_MAX_ANGLE, 1e-3), "bridge opens fully")
	var p := TrackPath.new(TrackLibrary.get_def("example/grand_tour"))     # has a drawbridge
	var bp: Dictionary = {}
	for pc in p.pieces:
		if pc["bridge"]:
			bp = pc
	check(not bp.is_empty(), "draw bridge piece exists")
	var s_mid: float = float(bp["s0"]) + float(bp["length"]) * 0.5 - 0.5
	check(near(p.surface_height(s_mid, 0.0), float(bp["h1"]), 0.05), "closed bridge is flat")
	var t_open := TrackPath.BRIDGE_PERIOD * 0.7
	check(p.surface_height(s_mid, t_open) == -INF, "open bridge has a gap in the middle")
	var s_leaf: float = float(bp["s0"]) + float(bp["length"]) * 0.3
	check(p.surface_height(s_leaf, t_open) > float(bp["h1"]) + 1.0, "raised leaf is a ramp")


# --- damage / league / input -------------------------------------------------------------

func test_damage() -> void:
	var d := DamageModel.new(0)
	d.hit(0.05)
	check(near(d.crack, 0.05), "crack grows")
	d.hit(0.2)
	check(d.holes == 1, "heavy hit makes a hole")
	var before := d.crack
	d.hit(0.05)
	check(near(d.crack - before, 0.05 * (1.0 + DamageModel.HOLE_FACTOR)), "holes amplify damage")
	d.hit(5.0)
	check(d.is_wrecked and near(d.crack, 1.0), "wrecked at 1")


func test_league() -> void:
	var l := League.new_game()
	check(l.player_division() == 4, "start in div 4")
	check(l.schedule.size() == 4, "4 races per season")
	for i in 4:
		l.record_player_race({"won": true, "player_fastest": true})
	check(l.season_finished(), "season done")
	check(l.points[League.PLAYER] == 12, "12 points")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var rep := l.finish_season(rng)
	check(l.player_division() == 3, "promoted to div 3: " + rep)
	check(l.season == 2 and l.race_index == 0, "new season")
	var all := []
	for d in l.divisions:
		all.append_array(d)
	check(all.size() == 12 and League.PLAYER in all, "12 drivers")
	# losing everything relegates (from div 3)
	for i in 4:
		l.record_player_race({"won": false, "player_fastest": false})
	l.finish_season(rng)
	check(l.player_division() == 4, "relegated back to div 4")


## Winning Division 1 is told; the car stays the same.
func test_division_1_won() -> void:
	var l := League.new_game()
	l.divisions = [[0, League.PLAYER, 2], [1, 3, 4], [5, 6, 7], [8, 9, 10]]
	l.start_season()
	for i in 4:
		l.record_player_race({"won": true, "player_fastest": true})
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	l.finish_season(rng)
	check(l.player_division() == 1 and Lang.t(" - DIVISION 1 WON!") in l.last_season_report, "Division 1 won: stays there, and is told")
	for i in 4:
		l.record_player_race({"won": false, "player_fastest": false})
	l.finish_season(rng)
	check(l.player_division() == 2, "relegated")


func test_league_roundtrip() -> void:
	var l := League.new_game()
	l.record_player_race({"won": true, "player_fastest": false, "holes": 2})
	var json := JSON.stringify(l.to_dict())
	var l2 := League.from_dict(JSON.parse_string(json))
	check(l2.race_index == 1 and l2.points[League.PLAYER] == 2 and l2.holes == 2, "save/load league")
	check(l2.next_race()["track"] == l.next_race()["track"], "schedule preserved")


func test_input_norm() -> void:
	check(near(InputMath.pedal_norm(0.0, -1.0, 1.0), 0.5), "pedal half")
	check(near(InputMath.pedal_norm(-1.0, -1.0, 1.0), 0.0), "pedal rest")
	check(near(InputMath.pedal_norm(1.0, 1.0, -1.0), 0.0), "inverted pedal rest")
	check(near(InputMath.pedal_norm(-1.0, 1.0, -1.0), 1.0), "inverted pedal full")
	check(near(InputMath.pedal_norm(0.0, 0.0, -1.0), 0.0) and near(InputMath.pedal_norm(0.5, 0.0, -1.0), 0.0), "combined axis: other side ignored")
	check(near(InputMath.axis_norm(-0.8, -0.8, 0.8), -1.0), "steer left")
	check(near(InputMath.axis_norm(0.8, 0.8, -0.8), -1.0), "inverted steer left")
	check(near(InputMath.axis_norm(0.0, -0.8, 0.8), 0.0), "steer centre")
	# centre not halfway between the end stops (seen on a G923): centre 0, both stops full lock
	check(near(InputMath.axis_norm(0.0, -0.797, 0.924), 0.0), "asymmetric calibration: centre 0")
	check(near(InputMath.axis_norm(0.924, -0.797, 0.924), 1.0), "asymmetric: right stop full")
	check(near(InputMath.axis_norm(-0.797, -0.797, 0.924), -1.0), "asymmetric: left stop full")
	check(near(InputMath.axis_norm(-0.3985, -0.797, 0.924), -0.5), "asymmetric: left half")
	check(near(InputMath.axis_norm(0.462, -0.797, 0.924), 0.5), "asymmetric: right half")
	check(near(InputMath.axis_norm(0.1, 0.9, -0.7, 0.1), 0.0), "inverted with offset centre")
	check(near(InputMath.axis_norm(0.5, 0.9, -0.7, 0.1), -0.5), "inverted half left")
	check(near(InputMath.axis_norm(0.9, 0.9, -0.7, 0.1), -1.0), "inverted left stop full")
	check(near(InputMath.axis_norm(-0.7, 0.9, -0.7, 0.1), 1.0), "inverted right stop full")
	# gearbox: only what the assigned controls allow
	var lever := func(v: float, was: int) -> int: return InputMath.lever_dir(v, 0.02, -1.0, 1.0, was)
	check(lever.call(0.0, 0) == 0 and lever.call(-0.9, 0) == 1 and lever.call(0.9, 0) == -1, "shift lever: up, middle, down")
	check(lever.call(-0.5, 0) == 0 and lever.call(-0.5, 1) == 1 and lever.call(-0.2, 1) == 0, "it lets go later than it takes")
	check(InputMath.usable_shift_mode(2, false, true, true) == 2 and InputMath.usable_shift_mode(2, false, true, false) == 1, "clutch mode needs a clutch")
	check(InputMath.usable_shift_mode(1, false, false, true) == 0 and InputMath.usable_shift_mode(2, true, false, false) == 2, "wheel needs paddles, the keyboard has keys")
	# end stop is the axis limit: a calibration held short of it (G923: -0.784 / +0.918) still maps 1:1
	var c := 0.008
	var lo := InputMath.steer_stop(-0.784, c)
	var hi := InputMath.steer_stop(0.918, c)
	check(near(lo, -1.0) and near(hi, 1.0), "steer stops are the axis limits")
	check(near(InputMath.steer_stop(0.8, 0.0), 1.0) and near(InputMath.steer_stop(-0.8, 0.0), -1.0), "inverted axis keeps its direction")
	check(near(InputMath.axis_norm(-0.784, lo, hi, c), -0.784, 0.01), "held point short of the stop is not full lock")
	check(near(InputMath.axis_norm(-1.0, lo, hi, c), -1.0) and near(InputMath.axis_norm(1.0, lo, hi, c), 1.0), "axis limits = full lock")
	check(near(InputMath.axis_norm(0.5, lo, hi, c), -InputMath.axis_norm(-0.5, lo, hi, c), 0.02), "both sides (nearly) equal")


func test_ffb_model() -> void:
	var base := {"speed": 25.0, "grounded": 4, "side_force": 4000.0, "ref_force": 6600.0, "grip_use": 0.5,
		"susp_speed": 0.0, "off_road": false, "active": true}
	var f := FfbMath.drive(base)
	check(float(f["constant"]) < -0.2, "right turn: wheel pulled back left (%.2f)" % f["constant"])
	var slide := base.duplicate()
	slide["grip_use"] = 1.5
	check(absf(float(FfbMath.drive(slide)["constant"])) < absf(float(f["constant"])) * 0.5, "front sliding: wheel goes light")
	var left := base.duplicate()
	left["side_force"] = -4000.0
	check(near(float(FfbMath.drive(left)["constant"]), -float(f["constant"])), "left turn mirrored")
	var air := base.duplicate()
	air["grounded"] = 0
	var fa := FfbMath.drive(air)
	check(near(float(fa["constant"]), 0.0) and near(float(fa["spring"]), 0.0), "in the air: no force")
	var still := base.duplicate()
	still["speed"] = 0.0
	var fs := FfbMath.drive(still)
	check(near(float(fs["constant"]), 0.0) and float(fs["damper"]) > float(f["damper"]), "standing: no pull, heavier")
	var bumpy := base.duplicate()
	bumpy["susp_speed"] = 1.5
	check(float(FfbMath.drive(bumpy)["rumble"]) > 0.1 and near(float(f["rumble"]), 0.0), "bumps rumble, smooth road not")
	check(FfbMath.kick(0.0, 0.5) > 0.0 and FfbMath.kick(FfbMath.KICK_PERIOD * 1.5, 0.5) < 0.0, "kick alternates")
	check(near(FfbMath.kick(FfbMath.KICK_TIME, 0.5), 0.0) and near(FfbMath.kick(-0.1, 0.5), 0.0), "kick ends")
	var off := FfbMath.scaled(f, 0.0)
	check(near(float(off["constant"]), 0.0) and near(float(off["spring"]), 0.0) and near(float(off["damper"]), 0.0), "strength 0 = off")
	var crash := FfbMath.scaled({"constant": 3.0, "spring": 2.0, "damper": -1.0, "rumble": 0.5, "rumble_hz": 20.0}, 1.0)
	check(near(float(crash["constant"]), 1.0) and near(float(crash["spring"]), 1.0) and near(float(crash["damper"]), 0.0), "clamped")


func test_ai_profile() -> void:
	for id in TrackLibrary.ORDER:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var v := AiProfile.compute(p)
		var ok := v.size() == p.n
		var vmin := INF
		for x in v:
			vmin = minf(vmin, x)
		check(ok and vmin >= 12.0, "%s ai profile (min %.1f)" % [id, vmin])
		for g in AiProfile.jumps(p):
			var js := AiProfile.plan_jump(p, g[0], g[1], AiProfile.VMAX).x
			check(js < AiProfile.VMAX and AiProfile.touchdown_speed(p, g[0], g[1], js) < INF, "%s jump %d planned at %.1f m/s" % [id, g[0], js])


## The computer drivers' boost: the jumps of all laps come first, what is left
## goes to the start, to each lap alike and there to the best places.
## A car that follows a curve exactly does not drift: no saw-tooth from sample
## to sample (it made the computer drivers' steering wheels shake).
func test_ai_side_drift() -> void:
	const V := 25.0
	const SPAN := 20
	var path := TrackPath.new(TrackLibrary.get_def("big_dipper"))
	var curves := 0
	var worst := 0.0
	for i in range(0, path.n - SPAN - 1, SPAN):
		var a := path.forward[i]
		var b := path.forward[i + SPAN]
		var mid := path.forward[i + SPAN / 2]
		# a steady flat curve: its direction turns evenly
		if path.loop_mask[i] == 1 or a.angle_to(b) < 0.2 or a.slerp(b, 0.5).angle_to(mid) > 0.002 or absf(a.y) > 0.01 or absf(b.y) > 0.01:
			continue
		curves += 1
		for k in SPAN * 5:
			var t := float(k) / (SPAN * 5)
			var s := lerpf(path.s_arr[i], path.s_arr[i + SPAN], t)
			worst = maxf(worst, absf(AiDriver.side_drift(path, s, a.slerp(b, t) * V)))
	check(curves > 3, "steady curves found (%d)" % curves)
	check(worst < 0.06, "no drift on the line of a curve (%.3f m/s)" % worst)


## Quitting with sounds playing can crash (Sfx.silence): the game quits
## through Sfx.quit only. XrManager quits before any sound exists.
func test_quit_through_sfx() -> void:
	var seen := 0
	var dirs: Array[String] = ["res://scripts"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for d in DirAccess.get_directories_at(dir):
			dirs.append(dir + "/" + d)
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd") or f in ["sfx.gd", "xr_manager.gd"]:
				continue
			seen += 1
			check(not FileAccess.get_file_as_string(dir + "/" + f).contains("get_tree().quit("), "%s quits through Sfx.quit" % f)
	check(seen > 50, "scripts found (%d)" % seen)


func test_boost_plan() -> void:
	for id in TrackLibrary.ORDER:
		var def := TrackLibrary.get_def(id)
		var p := TrackPath.new(def)
		var plan := BoostPlan.new(p, AiProfile.compute(p), AiProfile.floors(p), CarTuning.standard(), 0.95)
		var units := float(def["boost"])
		var falling := near(plan.need[0], plan.per_lap, 0.01)
		for i in range(1, p.n):
			falling = falling and plan.need[i] <= plan.need[i - 1]
		check(falling, "%s: need falls along the lap (%.1f units)" % [id, plan.per_lap])
		check(near(plan.reserve(0, 3), 3.0 * plan.per_lap, 0.01) and plan.reserve(p.n - 1, 1) < 1.0, "%s: reserve for all laps, none after the last jump" % id)
		check(not plan.free_boost(0, 35.0, 20.0, plan.reserve(0, 3), 3), "%s: the reserve is not spent on straights" % id)
		var free := maxf(units - plan.reserve(0, 3), 0.0)
		plan.share_out(units, 0, 3)
		check(near(plan.keep, free * (1.0 - BoostPlan.START_SHARE), 0.01), "%s: a part for the start" % id)
		check(plan.free_boost(0, 35.0, 20.0, units, 3) == (free > 0.0), "%s: boosts the start" % id)
		plan.starting = false
		plan.share_out(units, 0, 3)
		check(near(plan.keep, free * 2.0 / 3.0, 0.01), "%s: two thirds kept for two more laps" % id)
		var cost := 0.0
		for i in p.n:
			if plan.value[i] > plan.least:
				cost += plan._units[i]
		check(cost <= free / 3.0 + 0.01, "%s: the chosen places take %.1f of %.1f units" % [id, cost, free / 3.0])
	var m := TrackPath.new(TrackLibrary.get_def("mega_ramp"))
	var q := BoostPlan.new(m, AiProfile.compute(m), AiProfile.floors(m), CarTuning.standard(), 0.95)
	var before := q.reserve(0, 2)
	q.learn(q.per_lap * 1.2)
	check(near(q.reserve(0, 2), before * 1.2, 0.01), "learns from the lap driven")
	check(q.gain(15.0) < 0.1 and q.gain(35.0) > 1.5, "boost is no use while the engine alone spins the tyres")


## The drawbridge: arrive a little later or earlier when that finds it down.
func test_bridge_plan() -> void:
	var period := TrackPath.BRIDGE_PERIOD
	check(near(BridgePlan.delay(1.0), 0.0), "bridge down: no change")
	check(near(BridgePlan.delay(period * 0.65), 0.0), "up for long: drive on")
	var fixed := 0
	for k in 140:
		var t := k * 0.1
		var d := BridgePlan.delay(t)
		if d != 0.0:
			fixed += 1
			check(BridgePlan.flat(t + d) and d <= BridgePlan.MAX_WAIT + 0.01 and d >= -BridgePlan.MAX_HURRY - 0.01, "at %.1f s: %+.1f s finds it down" % [t, d])
	check(fixed > 25, "%d of 140 arrivals put right" % fixed)
	var p := TrackPath.new(TrackLibrary.get_def("example/grand_tour"))
	var bridge := BridgePlan.new(p)
	var plan := BoostPlan.new(p, AiProfile.compute(p), AiProfile.floors(p), CarTuning.standard(), 0.95)
	check(bridge.starts.size() == 1, "one drawbridge")
	var i := (bridge.starts[0] - 200 + p.n) % p.n
	var eta := 0.0
	for k in 200:
		eta += plan.seconds((i + k) % p.n)
	check(near(bridge.pace(i, period - eta + 0.5, plan), 1.0), "comes in time: normal pace")
	check(bridge.pace(i, period * 0.87 - eta, plan) < 0.95, "coming down soon: lifts")
	check(bridge.pace(i, period * 0.415 - eta, plan) > 1.0, "going up soon: hurries")
	check(near(bridge.pace((bridge.starts[0] + 30) % p.n, period * 0.87, plan), 1.0), "on it: normal pace")
	var m := TrackPath.new(TrackLibrary.get_def("bridge_run"))
	check(BridgePlan.new(m).starts.is_empty(), "bridge run has none any more")


## Front wheels: wishbones and tie rod reach the upright through the open
## inside of the rim, at any steering angle and suspension travel.
func test_front_suspension() -> void:
	var tuning := CarTuning.new()
	var lock := deg_to_rad(tuning.max_steer_deg)
	for w in 2:
		var r: float = CarModel.WHEEL_R[w]
		var half: float = CarModel.WHEEL_W[w] * 0.5
		var pos: Vector3 = CarModel.WHEEL_POS[w]
		var sx := signf(pos.x)
		var free := r * CarModel.RIM_SHARE - 0.036
		var widest := 0.0
		var lengths := []
		var slide := []
		for k in 5:
			for y: float in [-0.5, -0.35, -0.15]:
				var pivot := Transform3D(Basis(Vector3.UP, lock * (k - 2) / 2.0), Vector3(pos.x, y, pos.z))
				var tie := CarModel.joint(w, pivot, CarModel.STEER_ARM)
				var inner := CarModel.rack_end(w, tie)
				lengths.append(inner.distance_to(tie))
				slide.append(inner.x)
				var up := CarModel.joint(w, pivot, Vector3(0, CarModel.JOINT_UP, 0))
				var down := CarModel.joint(w, pivot, Vector3(0, -CarModel.JOINT_DOWN, 0))
				var bars := [[inner, tie, 0.012]]
				for leg: float in [-1.0, 1.0]:
					bars.append([Vector3(0.36 * sx, 0.0, pos.z + leg * CarModel.ARM_SPREAD * 0.8), up, 0.017])
					bars.append([Vector3(CarModel.FRAME_X * sx, -0.3, pos.z + leg * CarModel.ARM_SPREAD), down, 0.022])
				for bar in bars:
					# where it passes the plane of the rim's inner edge
					var a: Vector3 = pivot.affine_inverse() * (bar[0] as Vector3)
					var b: Vector3 = pivot.affine_inverse() * (bar[1] as Vector3)
					var at := a.lerp(b, inverse_lerp(a.x, b.x, -half * sx))
					widest = maxf(widest, Vector2(at.y, at.z).length() + float(bar[2]))
		check(widest < free, "wheel %d: arms and tie rod pass inside the rim (%.3f of %.3f m)" % [w, widest, free])
		check(near(lengths.min(), lengths.max(), 1e-4), "tie rod keeps its length")
		check(slide.max() - slide.min() > 0.08, "the rack slides with the steering")


# --- custom track, loops, underpass ------------------------------------------------------

func test_custom1_layout() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/loop_and_jump"))
	check(p.closure_error < 0.5 and p.heading_error < 0.01, "loop_and_jump closed (err %.2f)" % p.closure_error)
	var decks := 0
	var lowest_under := INF
	for i in p.n:
		if p.deck[i] == 1 and p.loop_mask[i] == 0:
			decks += 1
	check(decks > 10, "underpass deck detected (%d samples)" % decks)
	# the low branch passes under the deck with enough clearance
	var ok := true
	for i in p.n:
		if p.deck[i] == 1 and p.loop_mask[i] == 0:
			for j in p.n:
				var d := Vector2(p.center[j].x - p.center[i].x, p.center[j].z - p.center[i].z).length()
				if d < 3.0 and absf(p.delta_s(p.s_arr[i], p.s_arr[j])) > 40.0:
					lowest_under = minf(lowest_under, p.center[i].y - p.center[j].y)
	check(lowest_under > 7.0 and lowest_under < INF, "underpass clearance %.1f m" % lowest_under)
	var crane_ok := true
	for pi_ in p.pieces.size():
		var s: float = float(p.pieces[pi_]["s0"]) + float(p.pieces[pi_]["length"]) * 0.5
		if p.deck[p.index_at_s(p.recovery_s(s))] == 1:
			crane_ok = false
	check(crane_ok, "crane never drops onto a deck")
	var v := AiProfile.floors(p)
	var loop_floor := 0.0
	for i in p.n:
		if p.loop_mask[i] == 1:
			loop_floor = maxf(loop_floor, v[i])
	check(loop_floor > 10.0, "AI has a loop speed floor (%.1f)" % loop_floor)


func test_loop_geometry() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/loop_and_jump"))
	var lp: Dictionary = {}
	for pc in p.pieces:
		if pc["type"] == "O":
			lp = pc
			break
	check(not lp.is_empty(), "loop piece present")
	var i0: int = lp["i0"]
	var i1: int = lp["i1"]
	var top := -INF
	var overhead := 0
	for i in range(i0, i1):
		top = maxf(top, p.center[i].y)
		if p.up[i].y < -0.9:
			overhead += 1
	check(near(top - float(lp["h0"]), 2.0 * TrackPath.LOOP_RADIUS, 0.3), "loop height 2R (%.2f)" % (top - float(lp["h0"])))
	check(overhead > 5, "road is upside down at the top")
	var mid := (i0 + i1) / 2
	check(p.deck[mid] == 1, "overhead part is a deck")
	check(p.deck[i0 + 2] == 0, "rising part keeps the wall to the ground")
	# s_of/nearest stay consistent in the loop (3D)
	var probe := p.center[mid] + p.up[mid] * 0.7
	check(p.nearest(probe, mid - 3, 10) == mid, "nearest works upside down")
	check(p.height_above(probe, mid) > 0.5, "height above surface upside down")


## Runs the car through a sequence of orientations and returns the largest
## amount (deg) by which the view turned faster than 1.5x the car per step.
func _view_overspeed(cars: Array) -> float:
	var worst := 0.0
	for k in range(1, cars.size()):
		var v0 := Quaternion(CockpitMath.view_basis(cars[k - 1], 0.5))
		var v1 := Quaternion(CockpitMath.view_basis(cars[k], 0.5))
		var dc := Quaternion(cars[k - 1]).angle_to(Quaternion(cars[k]))
		worst = maxf(worst, rad_to_deg(v0.angle_to(v1) - 1.5 * dc))
	return worst


## Lag of the view behind the car as a signed angle about the given car axis
## (checks that it is a pure rotation about that axis).
func _lag_about(car: Basis, view: Basis, axis: Vector3, what: String, min_dot := 0.999) -> float:
	var rel := Quaternion(car.inverse() * view)
	# below 2 deg the axis means nothing (a shifted loop's exit still banks
	# 1-2 deg; the roll is checked on its own)
	if rel.get_angle() < deg_to_rad(2.0):
		return 0.0
	var ax := rel.get_axis().normalized()
	check(absf(ax.dot(axis)) > min_dot, "%s: view only turns about the car axis %s (axis %s)" % [what, axis, ax])
	return rad_to_deg(rel.get_angle()) * signf(ax.dot(axis))


func test_tilt_rule() -> void:
	# rounded triangle
	var max_kink := 0.0
	var h := deg_to_rad(0.5)
	for k in range(-720, 720):
		var a := float(k) * h
		var s0 := (CockpitMath.smooth_triangle(a) - CockpitMath.smooth_triangle(a - h)) / h
		var s1 := (CockpitMath.smooth_triangle(a + h) - CockpitMath.smooth_triangle(a)) / h
		max_kink = maxf(max_kink, absf(s1 - s0))
	check(max_kink < 0.06, "smooth triangle: slope changes gradually (max step %.3f)" % max_kink)
	check(near(rad_to_deg(CockpitMath.smooth_triangle(PI * 0.5)), 80.0, 1e-3), "smooth triangle: peak 80 (lag 40 at share 0.5)")
	check(near(CockpitMath.smooth_triangle(deg_to_rad(30.0)), deg_to_rad(30.0), 1e-4), "smooth triangle: straight away from the corner")
	# pure pitch through a full circle (like a loop) and pure roll (roll-over),
	# at any heading: lag 0 -> 40 -> 0 -> 40 -> 0, only about the car's own axis
	for yaw in [0.0, 0.4, -2.5]:
		var entry := Basis(Vector3.UP, yaw)
		for mode in ["pitch", "roll"]:
			var axis := Vector3.RIGHT if mode == "pitch" else Vector3.FORWARD
			var cars := []
			for k in 361:
				var car := entry * Basis(axis, deg_to_rad(float(k)))
				cars.append(car)
				var view := CockpitMath.view_basis(car, 0.5)
				var lag := _lag_about(car, view, Vector3.RIGHT if mode == "pitch" else Vector3.BACK, "%s %d" % [mode, k])
				var expect := {0: 0.0, 30: 15.0, 90: 40.0, 180: 0.0, 270: 40.0, 330: 15.0}
				if expect.has(k):
					check(near(absf(lag), expect[k], 0.05), "%s %d deg: lag %.1f (got %.2f)" % [mode, k, expect[k], lag])
				if k == 180:
					check(view.is_equal_approx(car), "%s: upside down the view is with the car" % mode)
			check(_view_overspeed(cars) < 0.1, "%s: no jumps (%.2f)" % [mode, _view_overspeed(cars)])
	# upright car on a ramp / banked curve: heading kept, tilt halved
	var tilted := Basis(Vector3.UP, 0.3) * Basis(Vector3.RIGHT, 0.6) * Basis(Vector3.BACK, 0.4)
	var tv := CockpitMath.view_basis(tilted, 0.5)
	check(near(CockpitMath.tilt_of(tv), CockpitMath.tilt_of(tilted) * 0.5, 1e-3), "small tilt: view follows half")


func test_tumble_view() -> void:
	# a car tumbling freely about mixed axes (fell off the road): the view is
	# defined for every attitude, never NaN, and never jumps
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for run in 5:
		var car := Basis(Vector3.UP, rng.randf() * TAU)
		var w := Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6))
		var cars := []
		for k in 600:
			car = (Basis(w.normalized(), w.length() / 240.0) * car).orthonormalized()
			cars.append(car)
			var view := CockpitMath.view_basis(car, 0.5)
			if is_nan(view.x.x) or is_nan(view.y.y):
				check(false, "tumble %d: NaN at step %d" % [run, k])
				break
			# view tilt = car tilt - lag
			var lag := CockpitMath.tilt_lag(CockpitMath.tilt_of(car), 0.5)
			if not near(CockpitMath.tilt_of(view), CockpitMath.tilt_of(car) - lag, 1e-3):
				check(false, "tumble %d step %d: view tilt %.2f vs %.2f" % [run, k, CockpitMath.tilt_of(view), CockpitMath.tilt_of(car) - lag])
				break
		check(_view_overspeed(cars) < 0.5, "tumble %d: no jumps (%.2f deg/step)" % [run, _view_overspeed(cars)])
	# exactly upright / upside down
	check(CockpitMath.view_basis(Basis(), 0.5).is_equal_approx(Basis()), "upright: view = car")
	var flipped := Basis(Vector3.FORWARD, PI)
	check(CockpitMath.view_basis(flipped, 0.5).is_equal_approx(flipped), "upside down: view = car")


func test_shifted_loop_view() -> void:
	# real loops are shifted sideways: through the whole loop the view only
	# pitches relative to the car (no roll), lag -40 (nose up) -> 0 (top) ->
	# +40 (nose down), and it does not jump at entry or exit (before and
	# after the loop only where the road itself is not banked: a curve's
	# banking may begin right after it)
	var p := TrackPath.new(TrackLibrary.get_def("example/loop_and_jump"))
	var loops := 0
	for pc in p.pieces:
		if pc["type"] != "O":
			continue
		loops += 1
		var i0: int = pc["i0"]
		var i1: int = pc["i1"]
		var cars := []
		var best := {"up": [INF, 0.0], "top": [INF, 0.0], "down": [INF, 0.0]}
		var max_lag := 0.0
		for i in range(i0 - 20, i1 + 20):
			var car := Basis(p.right[i], p.up[i], -p.forward[i]).orthonormalized()
			cars.append(car)
			if (i < i0 or i >= i1) and absf(p.right[i].y) > 0.02:
				continue
			# the lag turns about the horizontal tilt axis; the shifted loop's
			# surface banks up to ~10 deg sideways, so that axis is up to ~20 deg
			# off the car's cross axis (the view levels part of that real roll)
			var view := CockpitMath.view_basis(car, 0.5)
			var lag := _lag_about(car, view, Vector3.RIGHT, "loop %d sample %d" % [loops, i], 0.94)
			var rel := (car.inverse() * view).get_euler(EULER_ORDER_YXZ)
			check(absf(rad_to_deg(rel.z)) < 9.0, "loop %d sample %d: view roll relative to the car below 9 deg (%.1f)" % [loops, i, rad_to_deg(rel.z)])
			max_lag = maxf(max_lag, absf(lag))
			var nose := (-car.z).y   # +1 nose up, -1 nose down
			for key in best:
				var target: float = {"up": 1.0, "top": 0.0, "down": -1.0}[key]
				var d := absf(nose - target) + (0.0 if key != "top" or car.y.y < 0.0 else 9.0)
				if d < best[key][0]:
					best[key] = [d, lag]
		check(max_lag < 40.3, "loop %d: lag within 40 deg (max %.1f)" % [loops, max_lag])
		check(near(best["up"][1], -40.0, 1.0), "loop %d: nose up -> view 40 below nose (got %.1f)" % [loops, best["up"][1]])
		check(near(best["top"][1], 0.0, 1.5), "loop %d: upside down -> view along driving direction (got %.1f)" % [loops, best["top"][1]])
		check(near(best["down"][1], 40.0, 1.0), "loop %d: nose down -> view 40 above nose (got %.1f)" % [loops, best["down"][1]])
		check(_view_overspeed(cars) < 0.1, "loop %d: no jumps (%.2f)" % [loops, _view_overspeed(cars)])
	check(loops == 2, "two loops checked")


func test_crane_chains() -> void:
	var crane := Crane.new()
	root.add_child(crane)
	var basis := Basis(Vector3.UP, 0.7)
	var target := Transform3D(basis, Vector3(10, 9, -20))
	var ground := Transform3D(basis, target * Vector3(7.0, 0, 0))
	ground.origin.y = CarModel.RIDE_HEIGHT
	crane.start(target, ground, 900.0)
	check(crane.car_xform().origin.is_equal_approx(ground.origin), "crane: the car starts on the ground")
	# lift + trolley: then the car hangs over the road, swinging a little
	var dt := 1.0 / 120.0
	var t := 0.0
	var max_phi := 0.0
	var t_drop := -1.0
	while not crane.arrived() and t < 30.0:
		crane.step(dt)
		t += dt
		max_phi = maxf(max_phi, absf(crane._phi))
		if t_drop < 0.0 and crane.droppable():
			t_drop = t
	var t_x: float = crane._plan_x[0]["t0"]
	var chain_then: float = Crane._eval_axis(crane._plan_c, t_x, 0.0)[0]
	check(near(chain_then, Crane.CHAIN_LEN + Crane.TROLLEY_LEAD, 0.01), "crane: the trolley sets off %.1f m before the chain is all in" % (chain_then - Crane.CHAIN_LEN))
	check(t_drop > 0.0 and t_drop < t - 0.5, "crane: droppable once the car swings over the road (%.1f s, done %.1f s)" % [t_drop, t])
	check(crane.arrived() and near(t, crane.duration(), 0.02), "crane: over the road after %.1f s" % t)
	var narrow := Crane.new()
	root.add_child(narrow)
	narrow.start(target, ground, 900.0, Vector2(-1.0, 1.0))   # no room for the car anywhere
	var t_narrow := -1.0
	var tn := 0.0
	while tn < 30.0 and t_narrow < 0.0:
		narrow.step(dt)
		tn += dt
		if narrow.droppable():
			t_narrow = tn
	check(near(t_narrow, narrow.duration(), 0.02), "crane: an early drop only over the road (%.1f s, done %.1f s)" % [t_narrow, narrow.duration()])
	narrow.free()
	var off := crane.car_xform().origin - target.origin
	check(off.length() < 2.0, "crane: the car hangs near its drop pose (%.2f m)" % off.length())
	check(max_phi > deg_to_rad(2.0) and max_phi < deg_to_rad(25.0), "crane: the car swings (max %.1f deg)" % rad_to_deg(max_phi))
	# taut chains: trolley -> hook -> car corners
	crane._pin_chains()
	var xf := crane.car_xform()
	var hook := xf * Vector3(0, Crane.HOOK_HEIGHT, 0)
	var main: PackedVector3Array = crane._chains[0]["pts"]
	check(main[0].is_equal_approx(crane._pivot) and main[main.size() - 1].is_equal_approx(hook), "main chain from the trolley to the hook")
	check(near(crane._pivot.distance_to(hook), Crane.CHAIN_LEN, 1e-3), "main chain %.1f m long" % Crane.CHAIN_LEN)
	for c in Crane.CORNERS.size():
		var pts: PackedVector3Array = crane._chains[c + 1]["pts"]
		check(pts[0].is_equal_approx(hook) and pts[pts.size() - 1].is_equal_approx(xf * (Crane.CORNERS[c] as Vector3)), "sling %d from the hook to the car corner" % c)
	# the swing: a physical pendulum, period 2 pi sqrt(I / (m g d))
	var crossings: Array = []
	var prev := crane._phi
	for k in 120 * 30:
		crane.step(dt)
		if signf(crane._phi) != signf(prev) and prev != 0.0:
			crossings.append(k * dt)
		prev = crane._phi
	var expect := TAU * sqrt(crane._inertia / (900.0 * 9.81 * crane._com_dist))
	var period := 2.0 * (float(crossings[-1]) - float(crossings[0])) / (crossings.size() - 1) if crossings.size() > 2 else 0.0
	check(near(period, expect, expect * 0.03), "crane: swing period %.2f s (pendulum %.2f s)" % [period, expect])
	var v: Array = crane.car_velocity(Crane.CAR_COM)
	check((v[1] as Vector3).length() > 0.0 and absf((v[1] as Vector3).normalized().dot(target.basis.z)) > 0.99, "crane: dropped car keeps the swing (roll rate)")
	# released: the chains swing down from the trolley and settle
	crane.release()
	var pivot := crane._pivot
	var max_stretch := 0.0
	var swing_late := 0.0
	for k in 1200:   # 10 s at 120 Hz
		var before: Vector3 = main[main.size() - 1]
		crane._simulate(dt)
		main = crane._chains[0]["pts"]
		if k > 1080:
			swing_late = maxf(swing_late, before.distance_to(main[main.size() - 1]) * 120.0)
	var total := 0.0
	for c in crane._chains.size():
		var ch: Dictionary = crane._chains[c]
		var pts: PackedVector3Array = ch["pts"]
		var seg: float = ch["seg"]
		total += seg * (pts.size() - 1)
		for i in pts.size() - 1:
			max_stretch = maxf(max_stretch, absf(pts[i].distance_to(pts[i + 1]) - seg) / seg)
		var end := pts[pts.size() - 1]
		check(not is_nan(end.x), "chain %d: no NaN" % c)
		check(Vector2(end.x - pivot.x, end.z - pivot.z).length() < 0.15 * total, "chain %d hangs below the trolley" % c)
	check(max_stretch < 0.03, "chain links keep their length (max stretch %.1f %%)" % (max_stretch * 100.0))
	check(swing_late < 0.3, "swinging dies down (end speed %.2f m/s after 9 s)" % swing_late)
	# then the trolley runs back off the road, over the ground spot
	for k in int((Crane.RETURN_DELAY + Crane.RETURN_TIME + 0.5) / dt):
		crane._physics_process(dt)
	check(near(crane._pos.x, 7.0, 0.01), "crane: trolley back over the ground spot (x %.2f)" % crane._pos.x)
	var main_end: Vector3 = crane._chains[0]["pts"][crane._chains[0]["pts"].size() - 1]
	check(not is_nan(main_end.x) and Vector2(main_end.x - crane._pivot.x, main_end.z - crane._pivot.z).length() < Crane.CHAIN_LEN, "crane: the chain came along")
	# banked road: carried over the upper edge, then let down onto the drop pose
	crane.start(target, ground, 900.0, Vector2(-INF, INF), 2.0)
	var top := -INF
	t = 0.0
	while not crane.arrived() and t < 30.0:
		crane.step(dt)
		t += dt
		if absf((target.affine_inverse() * crane.car_xform().origin).x) < 3.0:
			top = maxf(top, (target.affine_inverse() * crane.car_xform().origin).y)
	check(top > 1.9, "crane: carried over the upper edge (%.2f m over the drop pose)" % top)
	check(near((target.affine_inverse() * crane.car_xform().origin).y, 0.0, 0.3), "crane: then let down to its drop pose")
	# winch: starts and stops gently (no jump in speed or acceleration)
	var lift: Dictionary = crane._plan_c[0]
	var v0: Array = Crane._eval_axis(crane._plan_c, float(lift["t0"]) + 0.01, 0.0)
	check(absf(v0[1]) < 0.05 and absf(v0[2]) < 1.0, "crane: the winch starts gently (v %.3f, a %.2f)" % [v0[1], v0[2]])
	crane.free()


func test_no_unintended_crossings() -> void:
	# two parts of a track may only overlap in plan view as an underpass
	# (at least 7 m apart vertically)
	for id in _track_ids():
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var worst := INF
		for i in range(0, p.n, 3):
			for j in range(i + 3, p.n, 3):
				if absf(p.delta_s(p.s_arr[i], p.s_arr[j])) < 40.0:
					continue
				var d := Vector2(p.center[j].x - p.center[i].x, p.center[j].z - p.center[i].z).length()
				if d < p.half_width[i] + p.half_width[j]:
					worst = minf(worst, absf(p.center[i].y - p.center[j].y))
		check(worst >= 7.0, "%s: no crossing at road level (closest %.1f m)" % [id, worst])


func test_legacy_save_ids() -> void:
	var d := League.new_game().to_dict()
	d["schedule"] = [{"track": "little_ramp", "opponent": 9}, {"track": "hump_back", "opponent": 10}]
	var l := League.from_dict(d)
	check(l.schedule[0]["track"] == "first_flight" and l.schedule[1]["track"] == "camel_back", "old save track ids are translated")


func test_translations() -> void:
	# every UI text passed to Lang.t() has a German entry
	var re := RegEx.create_from_string("Lang\\.t\\(\"((?:[^\"\\\\]|\\\\.)*)\"\\)")
	var missing := []
	var count := 0
	for dir in ["res://scripts/ui", "res://scripts/race", "res://scripts/hud", "res://scripts/league", "res://scripts/autoload", "res://scripts/editor", "res://scripts/net"]:
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string(dir.path_join(f))
			for m in re.search_all(text):
				var key := m.get_string(1).c_unescape()
				count += 1
				if not Lang.DE.has(key):
					missing.append(key)
	# the steps of assigning paddles and clutch are a table too
	var steps := RegEx.create_from_string("\"(?:btn_shift|clutch)_\\w+\": \"([^\"]+)\"")
	var found := steps.search_all(FileAccess.get_file_as_string("res://scripts/ui/menu.gd"))
	check(found.size() == 5, "steps of assigning found (%d)" % found.size())
	for m in found:
		if not Lang.DE.has(m.get_string(1)):
			missing.append(m.get_string(1))
	# the editor help is a table (Lang.t() at runtime)
	for key in EditorHelp.texts():
		count += 1
		if not Lang.DE.has(key):
			missing.append(key)
	check(count > 60, "UI texts found (%d)" % count)
	check(missing.is_empty(), "German translation for every UI text, missing: %s" % [missing])
	Lang.current = "de"
	check(Lang.t("LEAGUE") == "LIGA", "German lookup")
	Lang.current = "en"
	check(Lang.t("LEAGUE") == "LEAGUE", "English default")


# --- online protocol -----------------------------------------------------------------

func _golden(name: String) -> String:
	return FileAccess.get_file_as_string("res://server/testdata/%s.hex" % name).strip_edges()


## 4 states, 0.1 s apart, 30 m/s - the last one 84 m on (the crane).
func _test_drive() -> LapDrive:
	var d := LapDrive.new()
	for k in 4:
		d.add({"t": k * 0.1, "pos": Vector3(0, 1, -3.0 * k if k < 3 else -90.0), "rot": Quaternion.IDENTITY,
			"vel": Vector3(0, 0, -30), "angvel": Vector3.ZERO, "steer": 0.0, "throttle": 1.0, "brake": 0.0,
			"boosting": false, "reverse": false, "held": false, "state": "racing", "boost": 1, "crack": 0.0, "holes": 0})
	return d


func test_lap_drive() -> void:
	var d := LapDrive.from_bytes(_test_drive().to_bytes())
	check(d != null and absf(d.duration() - 0.3) < 0.001, "a drive comes back from its bytes")
	check((d.pose(0.05)[0] as Transform3D).origin.distance_to(Vector3(0, 1, -1.5)) < 0.01, "halfway between two states")
	check((d.pose(0.25)[0] as Transform3D).origin.distance_to(Vector3(0, 1, -6)) < 0.01, "no way between two states the crane lies between")
	check((d.pose(0.15)[0] as Transform3D).origin.distance_to(Vector3(0, 1, -4.5)) < 0.01, "back in time again")
	check(LapDrive.from_bytes(PackedByteArray([1, 2, 3])) == null, "no drive from broken data")


func test_lap_records() -> void:
	var old_dir := LapRecords.dir
	LapRecords.dir = "user://test_records"
	var def := {"name": "A", "theme": 0, "base": 6.0, "pieces": [{"t": "S", "l": 40}], "heights": [[10, 8.0, false, 0]]}
	var same: Dictionary = JSON.parse_string(JSON.stringify(def))
	same["name"] = "B"
	check(LapRecords.track_hash(def) == LapRecords.track_hash(same), "same layout: same hash, whatever its name")
	var other := def.duplicate(true)
	other["heights"][0][1] = 8.5
	check(LapRecords.track_hash(def) != LapRecords.track_hash(other), "another height: another track")
	check(LapRecords.load_best("custom/x", def).is_empty(), "no record yet")
	check(LapRecords.save_best("custom/x", def, 51.234, true, _test_drive()), "record saved")
	var best := LapRecords.load_best("custom/x", def)
	check(absf(best.get("time", 0.0) - 51.234) < 1e-6 and best["drive"].states.size() == 4, "record read back")
	check(LapRecords.load_best("custom/x", other).is_empty(), "none once the track has changed")
	LapRecords.rename("custom/x", "custom/y")
	check(LapRecords.load_best("custom/x", def).is_empty() and not LapRecords.load_best("custom/y", def).is_empty(), "goes along when the track is renamed")
	var f := FileAccess.open(LapRecords._best_path("custom/y"), FileAccess.WRITE)
	f.store_string("{ broken")
	f.close()
	check(LapRecords.load_best("custom/y", def).is_empty(), "a damaged file: no record")
	LapRecords.save_best("custom/y", def, 50.0, true, _test_drive())
	LapRecords.erase("custom/y")
	check(LapRecords.load_best("custom/y", def).is_empty(), "gone with the track")
	check(LapRecords.gold_time("custom/x", def) == -1.0, "medal time not known yet")
	LapRecords.save_gold(def, 50.0)
	check(LapRecords.gold_time("custom/x", def) == 50.0, "medal time kept (a whole number too)")
	DirAccess.remove_absolute(LapRecords._gold_path(def))
	DirAccess.remove_absolute(LapRecords.dir.path_join("medals"))
	DirAccess.remove_absolute(LapRecords.dir)
	LapRecords.dir = old_dir
	check(LapRecords.medal(50.04, 49.96) == 3 and LapRecords.medal(50.06, 49.96) == 2, "gold by the time as shown")
	check(LapRecords.medal(52.5, 50.0) == 2 and LapRecords.medal(57.5, 50.0) == 1 and LapRecords.medal(57.7, 50.0) == 0, "silver + 5 %, bronze + 15 %")
	check(LapRecords.medal(-1.0, 50.0) == 0 and LapRecords.medal(50.0, 0.0) == 0, "no medal without a lap or a medal time")


func test_medal_times() -> void:
	for id in TrackLibrary.ORDER:
		var def := TrackLibrary.get_def(id)
		check(MedalTimes.TIMES.get(id, {}).get("hash", "") == LapRecords.track_hash(def), "medal times of %s are up to date (else run tools/medal_times.gd)" % id)
		check(LapRecords.gold_time(id, def) > 20.0, "medal times of %s" % id)


## All notices waiting, in short: "3" = a player came (3 online), "ANN" = her offer.
func _notices(n: LobbyNotices) -> Array:
	var out := []
	while true:
		var x := n.next()
		if x.is_empty():
			return out
		out.append(str(x["count"]) if x["kind"] == "joined" else x["name"])
	return out


func test_lobby_notices() -> void:
	var ann := {"id": 1, "name": "ANN", "track": "camel_back"}
	var bob := {"id": 2, "name": "BOB", "track": "first_flight"}
	var n := LobbyNotices.new()
	n.lobby(3, [ann], 0.0)
	check(_notices(n) == ["ANN"], "first lobby: the open race, not the players there")
	n.lobby(4, [ann], 100.0)
	check(_notices(n) == ["4"], "a player came; a race is told once")
	n.lobby(3, [ann], 200.0)
	n.lobby(4, [ann], 220.0)
	check(_notices(n) == [], "back within 30 s is nobody new")
	n.lobby(3, [], 300.0)
	n.lobby(4, [], 331.0)
	check(_notices(n) == ["4"], "after 30 s it is")
	n.lobby(4, [bob], 400.0)
	n.lobby(4, [], 401.0)
	check(_notices(n) == [], "an offer withdrawn while it waits is not told")
	n.lobby(4, [{"id": 3, "name": "CAT", "track": "x"}], 500.0, true)
	n.lobby(4, [{"id": 3, "name": "CAT", "track": "x"}], 501.0)
	check(_notices(n) == [], "an offer seen in the list is not told later")
	var many := []
	for k in 5:
		many.append({"id": 10 + k, "name": "P%d" % k, "track": "x"})
	n.lobby(5, many, 600.0)
	check(_notices(n) == ["5", "P3", "P4"], "at most 3 wait, the oldest offers go first")
	n.restart()
	n.lobby(9, many, 700.0)
	check(_notices(n) == [], "signed in anew: neither players nor known races are news")


func test_player_name() -> void:
	check(PlayerName.shown("ANN", 7) == "ANN", "a chosen name")
	check(PlayerName.shown("", 7) == "PLAYER 0007", "none chosen: anonymous")
	check(not PlayerName.was_chosen("JOHN DOE", "John Doe"), "the Windows name was not chosen")
	check(not PlayerName.was_chosen("A VERY LONG WIND", "A very long Windows name"), "nor a cut one")
	check(not PlayerName.was_chosen("PLAYER", "") and not PlayerName.was_chosen("", ""), "nor the default")
	check(PlayerName.was_chosen("ANN", "John Doe"), "another name was")
	check(PlayerName.others_text(1) == "1 OTHER PLAYER ONLINE" and PlayerName.others_text(3) == "3 OTHER PLAYERS ONLINE", "others in words")


func test_net_golden() -> void:
	# the same messages as server/protocol_test.go: byte-identical encoding
	var st := {
		"t": 12.345, "pos": Vector3(123.456, -7.89, 1000.001), "rot": Quaternion(0.1, -0.9, 0.3, 0.3),
		"vel": Vector3(12.344, -3.21, 45.678), "angvel": Vector3(0.1234, -2.3456, 11.0),
		"steer": -0.3, "throttle": 0.8, "brake": 0.12, "boosting": true, "reverse": false,
		"held": true, "state": "racing", "boost": 7, "crack": 0.4, "holes": 2,
	}
	var pkt := NetCodec.packet(NetCodec.STATE, 65535, 2, 0xDEADBEEF, NetCodec.encode_states({3: st, 0: st}))
	check(pkt.hex_encode() == _golden("state"), "state packet matches Go: %s" % pkt.hex_encode())
	pkt = NetCodec.packet(NetCodec.HELLO, 1, 0, 0, NetCodec.encode_hello("Jöhn", Color8(255, 128, 0)))
	check(pkt.hex_encode() == _golden("hello"), "hello packet matches Go: %s" % pkt.hex_encode())
	pkt = NetCodec.packet(NetCodec.EVENT, 7, 0, 42, NetCodec.encode_event(1, NetCodec.EV_JOIN,
		NetCodec.ev_join(NetCodec.JOIN_CREATE, "abcd", "camel_back", true)))
	check(pkt.hex_encode() == _golden("join"), "join packet matches Go: %s" % pkt.hex_encode())
	# decode a server message encoded by Go
	var h := NetCodec.parse(_golden("match").hex_decode())
	check(h.get("type", 0) == NetCodec.EVENT and h["seq"] == 9 and h["ack"] == 4 and h["token"] == 42, "match header")
	var e := NetCodec.decode_event(h["body"])
	check(e.get("kind", 0) == NetCodec.EV_MATCH and e["id"] == 3 and e["slot"] == 2 and e["host"] == 1, "match event")
	var cars: Array = e["cars"]
	check(cars.size() == 3 and cars[0]["driver"] == 4 and cars[1]["driver"] == NetCodec.HUMAN and cars[2]["name"] == "Jöhn", "match line-up")
	check(e.get("track", "") == "camel_back" and cars[1]["name"] == "Max" and e.get("super", true) == false and e.get("pitch_assist", false) == true, "match fields")
	check((cars[1]["color"] as Color).is_equal_approx(Color8(34, 102, 221)), "match colour")
	pkt = NetCodec.packet(NetCodec.EVENT, 12, 5, 42, NetCodec.encode_event(2, NetCodec.EV_OFFER,
		NetCodec.ev_offer("big_dipper", true, false, 9, true)))
	check(pkt.hex_encode() == _golden("offer"), "offer packet matches Go: %s" % pkt.hex_encode())
	pkt = NetCodec.packet(NetCodec.EVENT, 13, 5, 42, NetCodec.encode_event(3, NetCodec.EV_TAKE, NetCodec.ev_take(513)))
	check(pkt.hex_encode() == _golden("take"), "take packet matches Go: %s" % pkt.hex_encode())
	var part := PackedByteArray([0x78, 0x9c, 0x01, 0xff])
	pkt = NetCodec.packet(NetCodec.EVENT, 14, 5, 42, NetCodec.encode_event(4, NetCodec.EV_TRACK, NetCodec.ev_track(1, 3, part)))
	check(pkt.hex_encode() == _golden("track"), "track packet matches Go: %s" % pkt.hex_encode())
	h = NetCodec.parse(_golden("track").hex_decode())
	e = NetCodec.decode_event(h["body"])
	check(e.get("kind", 0) == NetCodec.EV_TRACK and e["part"] == 1 and e["parts"] == 3 and e["data"] == part, "track event")
	pkt = NetCodec.packet(NetCodec.EVENT, 15, 5, 42, NetCodec.encode_event(5, NetCodec.EV_GO, NetCodec.ev_go([4, 10, 0])))
	check(pkt.hex_encode() == _golden("go"), "go packet matches Go: %s" % pkt.hex_encode())
	pkt = NetCodec.packet(NetCodec.EVENT, 16, 5, 42, NetCodec.encode_event(6, NetCodec.EV_FINISH, NetCodec.ev_finish(3, 99.0, 31.0)))
	check(pkt.hex_encode() == _golden("finish"), "finish packet matches Go: %s" % pkt.hex_encode())
	e = NetCodec.decode_event(NetCodec.parse(_golden("room").hex_decode())["body"])
	check(e["kind"] == NetCodec.EV_ROOM and e["code"] == "ABCD" and e["track"] == "camel_back" and e["super"] and e["size"] == 9 and e["fill"] and e["host"]
			and e["cars"].size() == 2 and e["cars"][1]["name"] == "Jöhn", "room event")
	e = NetCodec.decode_event(NetCodec.parse(_golden("opp").hex_decode())["body"])
	check(e["slot"] == 3 and e["what"] == NetCodec.EV_LAP and e["laps"] == 2 and e["ms"] == 64000, "car event")
	e = NetCodec.decode_event(NetCodec.parse(_golden("result").hex_decode())["body"])
	check(e["settled"] == 1 and e["order"] == [2, 0, 1], "result event")
	_net_golden_board()
	var got := NetCodec.decode_states(NetCodec.parse(_golden("state").hex_decode())["body"])
	check(got.keys() == [3, 0] and near(got[0]["t"], 12.345), "states of two cars")
	h = NetCodec.parse(_golden("lobby").hex_decode())
	e = NetCodec.decode_event(h["body"])
	var offers: Array = e.get("offers", [])
	check(e.get("kind", 0) == NetCodec.EV_LOBBY and e["id"] == 5 and e["online"] == 300 and offers.size() == 2, "lobby event")
	if offers.size() == 2:
		check(offers[0]["id"] == 513 and offers[0]["name"] == "Max" and offers[0]["track"] == "camel_back" and not offers[0]["super"]
				and offers[0]["players"] == 3 and offers[0]["size"] == 9 and offers[0]["fill"], "lobby offer 1")
		check(offers[1]["id"] == 7 and offers[1]["name"] == "Jöhn" and offers[1]["track"] == "big_dipper" and offers[1]["super"], "lobby offer 2")
		check((offers[1]["color"] as Color).is_equal_approx(Color8(255, 128, 0)), "lobby colour")
	var pd := NetCodec.packet(NetCodec.EVENT, 26, 5, 42, NetCodec.encode_event(16, NetCodec.EV_DOING, NetCodec.ev_doing(NetCodec.Doing.SINGLEPLAYER, "camel_back")))
	check(pd.hex_encode() == _golden("doing"), "doing packet matches Go: %s" % pd.hex_encode())
	e = NetCodec.decode_event(NetCodec.parse(_golden("players").hex_decode())["body"])
	var pl: Array = e.get("players", [])
	check(e["online"] == 300 and pl.size() == 2, "players event")
	if pl.size() == 2:
		check(pl[0]["name"] == "Jöhn" and pl[0]["doing"] == NetCodec.Doing.OFFER and pl[0]["track"] == "big_dipper" and pl[0]["offer"] == 513, "player 1")
		check(pl[1]["name"] == "" and pl[1]["doing"] == NetCodec.Doing.UNKNOWN and pl[1]["offer"] == 0, "player 2: an older game")


func _bytes_from(v: int) -> PackedByteArray:
	return PackedByteArray(range(v, v + 16))


func test_version_needed() -> void:
	for c in [["0.4.0", "0.5.0", true], ["0.5.0", "0.5.0", false], ["0.5.0-local", "0.5.0", false], ["0.9.0", "0.10.0", true],
			["1.0.0", "0.99.99", false], ["0.4.9", "v0.5.0", true], ["0.4.0", "", false], ["0.4.0", "soon", false]]:
		check(GameVersion.is_older(c[0], c[1]) == c[2], "%s older than %s: %s" % c)
	check(NetCodec.packet(NetCodec.ASK_VERSION, 0, 0, 0).hex_encode() == _golden("askversion"), "version question matches Go")
	var h := NetCodec.parse(_golden("version").hex_decode())
	check(h["type"] == NetCodec.VERSION_NEEDED and NetCodec.get_str(h["body"]) == "1.12.3", "version answer matches Go")


func _net_golden_board() -> void:
	var hash := _bytes_from(16).hex_encode()
	var key := _bytes_from(160)
	for m in [
		["askboard", 19, 9, NetCodec.EV_ASK_BOARD, NetCodec.ev_ask_board("camel_back", true, hash, key)],
		["record", 21, 11, NetCodec.EV_RECORD, NetCodec.ev_record("camel_back", false, hash, key, 71.234, true, 79)],
		["drive", 23, 13, NetCodec.EV_DRIVE, NetCodec.ev_drive(78, 79, PackedByteArray([1, 2, 0xff]))],
		["askdrive", 24, 14, NetCodec.EV_ASK_DRIVE, NetCodec.ev_ask_drive("camel_back", true, hash, 0xDEADBEEF)],
		["forget", 25, 15, NetCodec.EV_FORGET, key],
	]:
		var pkt := NetCodec.packet(NetCodec.EVENT, m[1], 5, 42, NetCodec.encode_event(m[2], m[3], m[4]))
		check(pkt.hex_encode() == _golden(m[0]), "%s packet matches Go: %s" % [m[0], pkt.hex_encode()])
	var e := NetCodec.decode_event(NetCodec.parse(_golden("board").hex_decode())["body"])
	check(e["track"] == "camel_back" and e["super"] and e["count"] == 37 and e["place"] == 12 and near(e["time"], 71.234) and e["lines"].size() == 2, "leaderboard event")
	var l: Dictionary = e["lines"][1]
	check(e["lines"][0]["id"] == 0xDEADBEEF and not e["lines"][0]["own"] and l["name"] == "JÖHN" and near(l["time"], 71.234) and l["own"] and l["no_assist"], "leaderboard lines")
	e = NetCodec.decode_event(NetCodec.parse(_golden("place").hex_decode())["body"])
	check(e["status"] == NetCodec.PLACE_ON and e["place"] == 4 and e["count"] == 37 and e["super"], "place event")
	e = NetCodec.decode_event(NetCodec.parse(_golden("drive").hex_decode())["body"])
	check(e["part"] == 78 and e["parts"] == 79 and e["data"] == PackedByteArray([1, 2, 0xff]), "drive event")


## The server knows the built-in tracks as they are.
func test_board_tracks() -> void:
	check(FileAccess.get_file_as_string("res://server/tracks.json").replace("\r", "") == load("res://tools/board_tracks.gd").text(),
		"server/tracks.json is up to date (else run tools/board_tracks.gd)")


func test_net_roundtrip() -> void:
	var rot := Quaternion(Vector3(0.3, 1.0, -0.2).normalized(), 2.5)
	var st := {
		"t": 61.5, "pos": Vector3(-812.25, 33.1, 2.0), "rot": rot,
		"vel": Vector3(-41.0, 3.33, 0.07), "angvel": Vector3(-1.5, 0.25, 9.9),
		"steer": 1.0, "throttle": 0.0, "brake": 1.0, "boosting": false, "reverse": true,
		"held": false, "airborne": true, "chute": true, "state": "wrecked", "boost": 0, "crack": 1.0, "holes": 8,
	}
	var data := NetCodec.encode_state(st)
	check(data.size() == NetCodec.STATE_SIZE, "state is %d bytes" % data.size())
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var d := NetCodec.decode_state(b)
	check(near(d["t"], 61.5) and (d["pos"] as Vector3).is_equal_approx(st["pos"]), "time and position")
	check(((d["vel"] - st["vel"]) as Vector3).length() < 0.01 and ((d["angvel"] - st["angvel"]) as Vector3).length() < 0.002, "velocities")
	var dq: Quaternion = d["rot"]
	check(absf(dq.dot(rot)) > 0.99999, "rotation (dot %f)" % absf(dq.dot(rot)))
	check(d["reverse"] and d["airborne"] and not d["boosting"] and not d["held"] and d["state"] == "wrecked" and d["holes"] == 8, "flags")
	check(d["chute"], "parachute flag (bit 7, next to the race state)")
	st["chute"] = false
	b.data_array = NetCodec.encode_state(st)
	check(not NetCodec.decode_state(b)["chute"], "no parachute")
	check(near(d["steer"], 1.0) and near(d["brake"], 1.0) and near(d["crack"], 1.0), "inputs")
	check(NetCodec.seq_newer(2, 65534) and not NetCodec.seq_newer(65534, 2) and not NetCodec.seq_newer(5, 5), "sequence wrap-around")
	check(NetCodec.parse(PackedByteArray([1, 2, 3])).is_empty(), "short packet rejected")
	check(NetCodec.parse_address("1.2.3.4") == ["1.2.3.4", 27015], "address without port")
	check(NetCodec.parse_address(" racer.example.org:4000 ") == ["racer.example.org", 4000], "address with port")
	check(NetCodec.parse_address("1.2.3.4:abc") == ["1.2.3.4", 27015], "bad port -> default")
	check(NetCodec.parse_address("udp://host/") == ["host", 27015], "scheme and slash stripped")
	check(NetCodec.parse_address("")[0] == "", "empty address")


# --- title music ---------------------------------------------------------------------

func test_title_music() -> void:
	var bars := TitleMusic.song()
	check(bars.size() == 38, "38 bars (%d)" % bars.size())
	var ok := true
	for b in bars:
		var sixteenths := 0
		for tok in String(b["melody"]).split(" ", false):
			sixteenths += int(tok.split(":")[1])
		if sixteenths != 0 and sixteenths != 16:
			ok = false
			printerr("bar %s melody has %d sixteenths" % [b["chord"], sixteenths])
		TitleMusic.chord(b["chord"])   # parses
	check(ok, "every melody bar fills 4/4")
	check(TitleMusic.midi("A4") == 69 and TitleMusic.midi("C#5") == 73 and TitleMusic.midi("Bb4") == 70, "note names")
	check(TitleMusic.chord("Bbm") == [10, [0, 3, 7]] and TitleMusic.chord("C7") == [0, [0, 4, 7, 10]], "chord names")
	check(TitleMusic.below(76, 4, [0, 3, 7]) == 71 and TitleMusic.below(72, 9, [0, 3, 7]) == 69, "second voice: next chord tone below")
	var s := TitleMusic.render(8, 10)
	check(s.size() == 2 * TitleMusic.bar_samples(), "two bars rendered")
	var peak := 0.0
	var finite := true
	for x in s:
		peak = maxf(peak, absf(x))
		finite = finite and is_finite(x)
	check(finite and peak > 0.2 and peak <= 0.951, "audible, finite, not clipping (peak %.2f)" % peak)


# --- sound propagation (Doppler, travel time) ----------------------------------------

## Emits a 1000 Hz tone for `secs`; source and listener move with constant
## velocity. Returns the heard frequency over the last second.
func _heard_freq(src0: Vector3, src_v: Vector3, lis0: Vector3, lis_v: Vector3, secs := 3.0) -> float:
	var rate := 16000.0
	var sp := SoundPropagation.new(rate)
	var heard := PackedFloat32Array()
	var n := 0
	var block := 256
	while n < int(secs * rate):
		var emitted := PackedFloat32Array()
		emitted.resize(block)
		for i in block:
			emitted[i] = sin(TAU * 1000.0 * (n + i) / rate)
		n += block
		var t := n / rate
		heard.append_array(sp.process(emitted, src0 + src_v * t, lis0 + lis_v * t))
	# frequency from interpolated rising zero crossings in the last second
	var first := -1.0
	var last := -1.0
	var count := 0
	for i in range(heard.size() - int(rate), heard.size()):
		if heard[i - 1] < 0.0 and heard[i] >= 0.0:
			var x := (i - 1) + heard[i - 1] / (heard[i - 1] - heard[i])
			if first < 0.0:
				first = x
			last = x
			count += 1
	return (count - 1) / ((last - first) / rate)


func test_doppler_source() -> void:
	var c := SoundPropagation.SPEED_OF_SOUND
	# source approaches at 0.1 c: f / (1 - 0.1) = 1111.1 Hz (not 1100)
	var f := _heard_freq(Vector3(0, 0, 400), Vector3(0, 0, -0.1 * c), Vector3.ZERO, Vector3.ZERO)
	check(near(f, 1000.0 / 0.9, 1.0), "approaching source: %.1f Hz, want 1111.1" % f)
	# source recedes at 0.1 c: f / 1.1 = 909.1 Hz
	f = _heard_freq(Vector3(0, 0, 20), Vector3(0, 0, 0.1 * c), Vector3.ZERO, Vector3.ZERO)
	check(near(f, 1000.0 / 1.1, 1.0), "receding source: %.1f Hz, want 909.1" % f)


func test_doppler_listener() -> void:
	var c := SoundPropagation.SPEED_OF_SOUND
	# listener approaches at 0.1 c: f (1 + 0.1) = 1100 Hz (not 1111)
	var f := _heard_freq(Vector3(0, 0, 400), Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, 0.1 * c))
	check(near(f, 1100.0, 1.0), "approaching listener: %.1f Hz, want 1100" % f)
	# moving side by side at the same speed: no shift
	f = _heard_freq(Vector3(30, 0, 0), Vector3(0, 0, -40), Vector3.ZERO, Vector3(0, 0, -40))
	check(near(f, 1000.0, 1.0), "same velocity: %.1f Hz, want 1000" % f)


func test_sound_travel_time() -> void:
	var rate := 16000.0
	var sp := SoundPropagation.new(rate)
	var heard := PackedFloat32Array()
	for k in 100:
		var b := PackedFloat32Array()
		b.resize(320)
		if k == 0:
			b[0] = 1.0   # a click at t = 0
		heard.append_array(sp.process(b, Vector3(343.0, 0, 0), Vector3.ZERO))
	var at := -1
	for i in heard.size():
		if heard[i] > 0.5:
			at = i
			break
	check(at >= 0 and absi(at - 16000) <= 1, "click from 343 m heard after 1 s (sample %d)" % at)
	check(near(sp.delay(), 1.0, 1e-4), "delay 1 s (%.4f)" % sp.delay())


# --- tunnels -------------------------------------------------------------------------

func test_tunnel_track() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/grand_tour"))
	check(p.closure_error < 0.5 and p.heading_error < 0.01, "grand_tour closed (err %.3f)" % p.closure_error)
	check(p.total_length > 3500.0, "grand_tour is long (%.0f m)" % p.total_length)
	var covered := 0
	var cut := 0
	var roof_ok := true
	for i in p.n:
		covered += p.tunnel[i]
		cut += p.cut[i]
		if p.tunnel[i] == 1:
			var c := p.tunnel_corners(i)
			if maxf(c[2].y, c[3].y) + TrackPath.TUNNEL_ROOF > 0.0:
				roof_ok = false
	check(covered > 300, "covered tunnel (%d m)" % covered)
	check(cut > 20 and cut < 200, "open cuts at both ends (%d m)" % cut)
	check(roof_ok, "tunnel roof below the ground everywhere")
	var holes := p.ground_holes()
	check(holes.size() == 2, "two openings in the ground (%d)" % holes.size())
	# the start straight runs over the tunnel, not into it
	var over := false
	for i in p.n:
		if p.tunnel[i] == 0:
			continue
		for j in range(0, p.n, 2):
			if p.tunnel[j] == 0 and p.road[j] == 1 and Vector2(p.center[j].x - p.center[i].x, p.center[j].z - p.center[i].z).length() < 6.0 and p.center[j].y > 5.0:
				over = true
				break
		if over:
			break
	check(over, "a road crosses over the tunnel")
	var crane_ok := true
	for pi_ in p.pieces.size():
		var rs := p.recovery_s(float(p.pieces[pi_]["s0"]) + float(p.pieces[pi_]["length"]) * 0.5)
		var k := p.index_at_s(rs)
		if p.road[k] != 1 or p.tunnel[k] == 1:
			crane_ok = false
	check(crane_ok, "crane never sets down in a tunnel")


func test_tunnel_mesh_and_ground() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("example/grand_tour"))
	var node := TrackNode.new().build(p)
	check(node.has_node("TunnelMesh") and node.has_node("TunnelLamps"), "tunnel mesh and lamps")
	var lights := 0
	for c in node.get_children():
		if c is OmniLight3D:
			lights += 1
	check(lights > 10, "tunnel lights (%d)" % lights)
	node.free()
	# ground: open over the cut, closed over the covered tunnel
	var tris := PackedVector3Array()
	GroundMesh.area(Rect2(-4000, -4000, 8000, 8000), p.ground_holes(), tris)
	var in_cut := -1
	var in_tunnel := -1
	for i in p.n:
		if p.cut[i] == 1 and p.center[i].y < -3.0 and in_cut < 0:
			in_cut = i
		if p.tunnel[i] == 1 and p.tunnel_depth[i] > 50.0 and in_tunnel < 0:
			in_tunnel = i
	check(not _ground_covers(tris, p.center[in_cut]), "no ground over the open cut")
	check(_ground_covers(tris, p.center[in_tunnel]), "ground over the covered tunnel")
	var area := 0.0
	for t in range(0, tris.size(), 3):
		area += 0.5 * absf((tris[t + 1] - tris[t]).cross(tris[t + 2] - tris[t]).y)
	var hole_area := 0.0
	for h in p.ground_holes():
		hole_area += absf(_poly_area(h))
	check(absf(area + hole_area - 8000.0 * 8000.0) < 50.0, "ground + holes = whole square (diff %.1f m2)" % (area + hole_area - 64e6))


## A lap with a loop (or corkscrew) at height base; both sides of the lap are
## straight and level.
func _below_track(t: String, base: float, count := 1) -> TrackPath:
	var ps := [{"t": "S", "l": 200.0}]
	for k in count:
		ps.append({"t": t, "side": 1.0})
	ps.append_array([{"t": "S", "l": 120.0}, {"t": "R", "r": 50.0, "a": 180.0},
		{"t": "S", "l": 320.0}, {"t": "R", "r": 50.0, "a": 180.0}])
	return TrackPath.new({"name": "below", "theme": 0, "base": base, "heights": [], "pieces": ps})


## Loops and corkscrews below the ground: open pits along the road where they
## reach out of it, the tunnel around them if not.
func test_stunts_below_ground() -> void:
	for t in ["O", "K"]:
		var above := _below_track(t, 8.0)
		check(above.excavations.is_empty() and above.tubes.is_empty(), "%s above the ground: nothing dug" % t)
		for base in [-5.0, -14.0, -40.0]:
			var what := "%s at %d m" % [t, base]
			var p := _below_track(t, base)
			var deep: bool = base < -30.0
			check(p.excavations.size() == (0 if deep else 1) and p.tubes.size() == (1 if deep else 0), "%s: %s" % [what, "a tube" if deep else "a pit"])
			var tris := PackedVector3Array()
			GroundMesh.area(Rect2(-1000, -1000, 2000, 2000), p.ground_holes(), tris)
			var node := TrackNode.new().build(p)
			check(node.has_node("PitFloor") != deep, "%s: a floor in a pit only" % what)
			var faces: PackedVector3Array = node.get_node("WallBody").get_child(0).shape.get_faces()
			var pc: Dictionary = p.pieces[1]
			var open := true
			var free := true
			var kind := true
			for i in range(int(pc["i0"]) - 20, int(pc["i1"]) + 20, 3):
				var j := i + 1
				for lat in [-4.0, 0.0, 4.0]:
					# along the road, a little above it: nothing in the way
					var a := p.center[i] + p.right[i] * float(lat) + p.up[i] * 0.8
					var b := p.center[j] + p.right[j] * float(lat) + p.up[j] * 0.8
					free = free and not _hits(faces, a, b)
					if a.y < 0.0 and p.loop_mask[i] == 1:
						open = open and _ground_covers(tris, a) == deep
				if p.loop_mask[i] == 1:
					kind = kind and (p.tunnel[i] == 1) == deep and p.cut[i] == 0 and not p._crane_spot(i)
			check(free, "%s: free way through" % what)
			check(open, "%s: the ground is open over a pit only" % what)
			check(kind, "%s: tunnel or pit, no crane" % what)
			for e in p.excavations:
				check(not p._crane_spot(posmod(e.first, p.n)), "%s: no crane at its edge" % what)
				var area := 0.0
				for h in e.ground_holes():
					area += absf(_poly_area(h))
				check(area < 11.8 * (e.last - e.first) * 1.3, "%s: the pit fits the road (%d m2)" % [what, area])
			node.free()
	# two loops in a row: one tube, open between them
	var two := _below_track("O", -40.0, 2)
	check(two.tubes.size() == 1, "two loops in a row: one tube")
	var wall := TrackNode.new().build(two)
	var wf: PackedVector3Array = wall.get_node("WallBody").get_child(0).shape.get_faces()
	var pc2: Dictionary = two.pieces[1]
	var top := (int(pc2["i0"]) + int(pc2["i1"])) / 2
	var from := two.center[top] + two.up[top] * 2.0
	check(_hits(wf, from, from - two.right_flat[top] * 7.0), "a wall on the outer side of the first loop")
	check(not _hits(wf, from, from + two.right_flat[top] * 7.0), "none towards the second loop")
	wall.free()


func _hits(faces: PackedVector3Array, a: Vector3, b: Vector3) -> bool:
	for t in range(0, faces.size(), 3):
		if Geometry3D.segment_intersects_triangle(a, b, faces[t], faces[t + 1], faces[t + 2]) != null:
			return true
	return false


func _ground_covers(tris: PackedVector3Array, pos: Vector3) -> bool:
	var q := Vector2(pos.x, pos.z)
	for t in range(0, tris.size(), 3):
		if Geometry2D.point_is_inside_triangle(q, Vector2(tris[t].x, tris[t].z), Vector2(tris[t + 1].x, tris[t + 1].z), Vector2(tris[t + 2].x, tris[t + 2].z)):
			return true
	return false


func _poly_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var j := (i + 1) % poly.size()
		a += poly[i].x * poly[j].y - poly[j].x * poly[i].y
	return a * 0.5


# --- track editor ---------------------------------------------------------------------

func _closes(m: TrackEditorModel) -> bool:
	var p := TrackPath.new(m.to_def("t"))
	return p.closure_error < 0.5 and p.heading_error < 0.01


## Two flat wide curves in a row (the ends of the 30 deg curves of all radii
## lie only metres apart): the radius of the latest curve is kept; zoomed in
## (smaller head start) another radius can be picked.
func _check_curve_chain() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -200))
	m.place(m.group_for(TrackEditorModel.curve("R", 30, 100)))
	var e: Array = m.end_pose()
	var ends := {}
	for r in TrackEditorModel.RADII:
		var pose := e
		for p in m.group_for(TrackEditorModel.curve("R", 30, r)):   # with its run-out
			pose = TrackEditorModel.advance(pose[0], pose[1], p)
		ends[r] = pose[0]
	for k in 8:
		var c := m.candidate(ends[100] + Vector2.from_angle(TAU * k / 8.0) * 4.0)
		check(c.size() == 1 and c[0]["t"] == "R" and c[0]["a"] == 30 and c[0]["r"] == 100, "second R30 r100 near its end (%s)" % [c])
	var c := m.candidate(ends[75], 1.5)
	check(c[-1]["a"] == 30 and c[-1]["r"] == 75, "zoomed in: another radius (%s)" % [c])
	c = m.candidate(ends[75])
	check(c.size() == 1 and c[0]["r"] == 100, "zoomed out: the radius is kept (%s)" % [c])


func test_editor_basics() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	var f := m.first_straight_for(Vector2(3, -52))
	check(f[0] == Vector2(0, -1) and near(f[1], 50.0), "first straight: axis direction, 5 m grid (%s)" % [f])
	m.place_first(Vector2(3, -52))
	# straight ahead
	var c := m.candidate(Vector2(1, -130))
	check(c.size() == 1 and c[0]["t"] == "S" and near(c[0]["l"], 80.0), "straight on to the mouse (%s)" % [c])
	# off to the right: a right curve
	c = m.candidate(Vector2(80, -60))
	check(c.size() == 1 and c[0]["t"] == "R", "curve towards the mouse (%s)" % [c])
	m.place(c)
	# a left curve now needs a run-out for the change of banking
	var e: Array = m.end_pose()
	var d: Vector2 = e[1]
	c = m.candidate(e[0] + d * 120.0 + d.rotated(-PI * 0.5) * 120.0)
	check(c.size() == 2 and c[0].get("auto", false) and c[0]["t"] == "S" and c[1]["t"] == "L", "run-out before a counter curve (%s)" % [c])
	check(near(c[0]["l"], TrackEditorModel.snap(TrackEditorModel.TRANSITION_FULL * absf(c[1]["bank"] - m.last_piece()["bank"]) / 72.0)), "run-out length from the change of banking")
	m.place(c)
	var n := m.pieces.size()
	m.undo()
	check(m.pieces.size() == n - 2, "Esc removes the curve with its run-out")
	m.redo()
	check(m.pieces.size() == n, "redo puts it back")
	_check_curve_chain()
	# loops and corkscrews join directly - only loops to opposite sides would
	# run through each other
	check(m.loop_group(1).size() == 1, "loop right after a curve")
	m.place(m.loop_group(1))
	check(m.loop_group(1).size() == 1 and m.corkscrew_group(-1, Vector2.ZERO).size() == 1, "loop and corkscrew right after a loop")
	check(m.group_for(TrackEditorModel.curve("L", 90, 55)).size() == 1, "curve right after a loop")
	var lg := m.loop_group(-1)
	check(lg.size() == 2 and lg[0]["l"] == TrackEditorModel.LOOP_GAP and lg[1]["t"] == "O", "a straight before a loop to the other side")


## After diagonal pieces the end lies off the ground grid: a straight along
## one of its axes ends exactly on a grid line near the mouse, else it is
## 5 m steps long.
func test_editor_grid_lines() -> void:
	var line := TrackEditorModel.GRID_LINES
	for turn in ["R", "L"]:
		for first in [Vector2(0, -1), Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0)]:
			var m := TrackEditorModel.new()
			m.set_start(Vector2(5, 10))
			m.place_first(m.start + first * 50.0)
			m.place([TrackEditorModel.curve(turn, 45, 55)])
			var e: Array = m.end_pose()
			# diagonal: never drawn to the grid lines
			for l in [48.0, 50.0, 53.0, 71.0]:
				var diag := m.candidate(e[0] + e[1] * l)
				check(diag.size() == 1 and near(diag[0]["l"], TrackEditorModel.snap(l)), "diagonal %.0f m: 5 m steps (%s)" % [l, diag])
			m.place([TrackEditorModel.straight(35.0)])
			m.place([TrackEditorModel.curve(turn, 45, 55)])
			e = m.end_pose()
			var pos: Vector2 = e[0]
			var dir: Vector2 = e[1]
			var at := pos.dot(dir.abs().round())
			var s := signf(dir.x + dir.y)
			# the first grid line at least 30 m ahead
			var to := (ceilf((at * s + 30.0) / line) * line - at * s)
			check(absf(to / 5.0 - roundf(to / 5.0)) > 0.01, "the end is off the grid (%.3f)" % to)
			for off in [-2.4, 0.0, 2.4]:
				var c := m.candidate(pos + dir * (to + off))
				check(c.size() == 1 and c[0]["t"] == "S", "straight on (%s)" % [c])
				var end: Vector2 = TrackEditorModel.advance(pos, dir, c[0])[0]
				var v := end.dot(dir.abs().round())
				check(absf(v - roundf(v / line) * line) < 0.01, "mouse %.1f m off the line: ends on it (%.3f)" % [off, v])
			for off in [-12.0, 12.0]:
				var c := m.candidate(pos + dir * (to + off))
				check(c.size() == 1 and near(c[0]["l"], TrackEditorModel.snap(to + off)), "away from the lines: 5 m steps (%s)" % [c])
			# a line nearer than the shortest straight is not offered
			check(near(TrackEditorModel.straight_length(dir * -6.0, dir, 7.0), TrackEditorModel.MIN_STRAIGHT), "never shorter than the shortest straight")


func test_editor_step_piece() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	var g := m.group_for(TrackEditorModel.curve("R", 60, 55))
	var s := TrackEditorModel.stepped(g, 1, 0, m.last_piece())
	check(s[-1]["t"] == "R" and int(s[-1]["a"]) == 90 and int(s[-1]["r"]) == 55, "angle up: 60 -> 90")
	s = TrackEditorModel.stepped(g, 0, -1, m.last_piece())
	check(int(s[-1]["r"]) == 40 and near(float(s[-1]["bank"]), 36.0), "radius down: 55 -> 40, banking follows")
	s = TrackEditorModel.stepped(TrackEditorModel.stepped(g, 9, 9, m.last_piece()), 0, 0, m.last_piece())
	check(int(s[-1]["a"]) == 120 and int(s[-1]["r"]) == 100, "clamped at the ends")
	var st := [TrackEditorModel.straight(40)]
	check(TrackEditorModel.stepped(st, 1, 1, m.last_piece()) == st, "a straight: unchanged")
	var lp := m.loop_group(1)
	check(TrackEditorModel.stepped(lp, 1, 0, m.last_piece()) == lp, "a loop: unchanged")
	# the run-out follows the new banking
	m.place(m.group_for(TrackEditorModel.curve("R", 90, 40)))
	var l := m.group_for(TrackEditorModel.curve("L", 90, 40))
	var l2 := TrackEditorModel.stepped(l, 0, 3, m.last_piece())
	check(l[0].get("auto", false) and l2[0].get("auto", false) and float(l2[0]["l"]) < float(l[0]["l"]), "run-out recomputed")


func test_editor_closing() -> void:
	# square: three right turns, the solver adds the last one
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -100))
	m.place([TrackEditorModel.curve("R", 90, 55)])
	m.place([TrackEditorModel.straight(100)])
	m.place([TrackEditorModel.curve("R", 90, 55)])
	m.place([TrackEditorModel.straight(100)])
	m.place([TrackEditorModel.curve("R", 90, 55)])
	var g := m.closing_group()
	check(not g.is_empty(), "closing pieces found")
	m.place(g, true)
	check(m.closed and _closes(m), "square closes exactly")
	# irregular: odd angles and an S-bend, closed by the solver
	var m2 := TrackEditorModel.new()
	m2.set_start(Vector2(10, 20))
	m2.place_first(Vector2(150, 22))
	for p in [TrackEditorModel.curve("L", 60, 75), TrackEditorModel.straight(85), TrackEditorModel.curve("R", 30, 40),
			TrackEditorModel.curve("L", 120, 55), TrackEditorModel.straight(40), TrackEditorModel.curve("L", 45, 100)]:
		m2.place(m2.group_for(p))
	var g2 := m2.closing_group()
	check(not g2.is_empty(), "irregular layout: closing pieces found")
	m2.place(g2, true)
	check(_closes(m2), "irregular layout closes exactly")
	var bad := false
	for p in m2.pieces:
		if p["t"] == "S" and float(p["l"]) < 0.0:
			bad = true
	check(not bad, "no negative straights")
	# save / load
	var j: Dictionary = JSON.parse_string(JSON.stringify(m2.to_dict("x")))
	var m3 := TrackEditorModel.from_dict(j)
	check(m3.closed and m3.pieces.size() == m2.pieces.size() and _closes(m3), "save/load round trip")


func test_editor_crossings() -> void:
	# figure eight crosses itself once
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -200))
	for p in [TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55),
			TrackEditorModel.straight(220)]:
		m.place(m.group_for(p))
	check(m.crossings().size() >= 1, "crossing found (%d)" % m.crossings().size())
	m.undo()
	check(m.crossings().is_empty(), "crossing gone with the piece that crossed")
	m.redo()
	check(m.crossings().size() >= 1, "crossing back with the piece")


## Marked pieces deleted in the middle of a closed lap; the gap drawn anew
## and closed onto its anchor.
func test_editor_history() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	m.add_point(m.piece_x(1) + 10.0, 12.0)
	check(m.cut(3, 3) and m.has_gap(), "cut")
	m.place(m.closing_group(), true)
	check(m.closed and not m.has_gap(), "gap closed")
	check(m.undo() and m.has_gap() and not m.closed and m.pieces.size() == 3, "undo: the gap is open again")
	check(m.undo() and m.closed and m.pieces.size() == n and m.heights.size() == 1, "undo: the lap before the cut")
	check(m.redo() and m.has_gap() and m.pieces.size() == 3, "redo: cut again")
	check(m.redo() and m.closed, "redo: closed again")
	check(not m.redo(), "nothing left to redo")
	# height edits and plan edits in one history (a fresh lap: the stretch to move must fit)
	m = _editor_oval()
	var s0 := JSON.stringify(m.to_dict("x"))
	m.add_point(m.piece_x(2) + 5.0, 20.0)
	var s1 := JSON.stringify(m.to_dict("x"))
	check(s1 != s0, "the height point changed the state")
	check(m.move_block(3, 3, Vector2(60, 0)), "moved")
	var s2 := JSON.stringify(m.to_dict("x"))
	check(s2 != s1, "the move changed the state")
	check(m.undo() and JSON.stringify(m.to_dict("x")) == s1, "undo: the move")
	check(m.undo() and JSON.stringify(m.to_dict("x")) == s0, "undo: the height point")
	# a new edit drops the redo list
	m.add_point(m.piece_x(2) + 5.0, 20.0)
	check(not m.redo(), "redo cleared by a new edit")
	check(JSON.stringify(m.to_dict("x")) == s1, "the same edit gives the same state")
	# a drag: one record(), many moves without, one undo
	m.record()
	var x0 := float(m.points()[1][0])
	var h0 := float(m.points()[1][1])
	for k in 5:
		m.move_point(1, float(m.points()[1][0]) + 1.0, 15.0, false)
	check(not near(float(m.points()[1][0]), x0) or not near(float(m.points()[1][1]), h0), "the drag moved the point")
	check(m.undo(), "undo the drag")
	check(near(float(m.points()[1][0]), x0) and near(float(m.points()[1][1]), h0) and JSON.stringify(m.to_dict("x")) == s1,
		"a whole drag is one step")
	check(m.undo() and JSON.stringify(m.to_dict("x")) == s0, "the next undo reverts the edit before the drag")


func test_editor_cut() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	check(m.piece_at(Vector2(2, -100)) == 0 and m.piece_at(Vector2(200, 200)) == -1, "piece under the mouse")
	check(not m.cut(0, n - 1), "not the whole lap")
	# a click marks one piece (with its run-out), not all the closing pieces
	check(m.pieces[6].get("g") == m.pieces[7].get("g") and m.group_range(6) == Vector2i(6, 6) and m.group_range(7) == Vector2i(7, 7),
		"the closing pieces one by one")
	var mr := TrackEditorModel.new()
	mr.set_start(Vector2.ZERO)
	mr.place_first(Vector2(0, -100))
	mr.place(mr.group_for(TrackEditorModel.curve("R", 90, 55)))
	mr.place(mr.group_for(TrackEditorModel.curve("L", 90, 55)))
	check(mr.pieces[2].get("auto", false) and mr.group_range(3) == Vector2i(2, 3) and mr.group_range(2) == Vector2i(2, 3),
		"a curve with its run-out")
	m.add_point(m.piece_x(2) * 0.5, 10.0)                # before the gap
	m.add_point(m.piece_x(5) + 20.0, 14.0)               # after it
	var after_x := float(m.heights[1][0]) - m.piece_x(4)
	var e: Array = [m.start, m.start_dir]
	for k in 3:
		e = TrackEditorModel.advance(e[0], e[1], m.pieces[k])
	check(m.cut(3, 3), "cut out the second curve")
	check(not m.closed and m.has_gap() and m.pieces.size() == 3 and m.tail.size() == n - 4, "head and tail")
	check(m.end_pose()[0].distance_to(e[0]) < 0.01, "the head ends at the gap")
	check(m.heights.size() == 1, "profile points: the head's stay")
	# Esc right after the cut: the lap as before
	m.undo()
	check(m.closed and not m.has_gap() and m.pieces.size() == n and m.heights.size() == 2, "Esc undoes the cut")
	# a longer cut (straight and curve), closed onto the anchor by other pieces
	m.cut(2, 3)
	m.place(m.group_for(TrackEditorModel.straight(20)))
	check(m.near_target(m.tail_pos) and not m.near_target(m.start), "closing is offered at the anchor")
	var g := m.closing_group()
	check(not g.is_empty(), "closing pieces onto the anchor")
	m.place(g, true)
	check(m.closed and not m.has_gap() and _closes(m), "the gap closes exactly")
	var tail_start := m.pieces.size() - (n - 4)
	check(m.heights.size() == 2 and near(float(m.heights[1][0]), m.piece_x(tail_start) + after_x),
		"profile points after the gap move along (%s)" % [m.heights])
	# with the start straight: the head is empty, the start stays
	m = _editor_oval()
	check(m.cut(0, 1) and m.pieces.is_empty() and m.start_dir != Vector2.ZERO, "cut at the start")
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closed from the start onto the anchor")
	# up to the end: closed onto the start as usual
	m = _editor_oval()
	n = m.pieces.size()
	check(m.cut(n - 2, n - 1) and not m.has_gap(), "cut at the end")
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closed onto the start")
	# saved with a gap
	m = _editor_oval()
	m.cut(2, 3)
	var m2 := TrackEditorModel.from_dict(JSON.parse_string(JSON.stringify(m.to_dict("x"))))
	check(m2.has_gap() and not m2.closed and m2.tail.size() == m.tail.size(), "save/load with a gap")
	m2.place(m2.closing_group(), true)
	check(m2.closed and _closes(m2), "a loaded gap closes")


## A marked stretch dragged in the plan: the gaps before and after it are
## filled, the straights next to it solved anew; profile points go along.
func test_editor_move() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	var curve: Dictionary = m.pieces[3]          # the second curve: east -> south
	var p3: Vector2 = m.poses()[3][0]
	m.add_point(m.piece_x(3) + 20.0, 12.0)
	m.add_point(m.piece_x(1) + 10.0, 8.0)        # on the first curve: stays
	var x_first := float(m.heights[0][0])
	var into := float(m.heights[1][0]) - m.piece_x(3)     # (points are put on whole metres)
	# sideways too little for an S-bend of catalogue curves: no move
	check(m.moved(3, 3, Vector2(2, 0)).is_empty() and not m.move_block(3, 3, Vector2(2, 0)), "too small a shift cannot be filled")
	check(m.pieces.size() == n and m.heights.size() == 2, "nothing changed")
	# further on along the straight before it: an S-bend down the long one after it
	check(m.move_block(3, 3, Vector2(60, 0)), "moved")
	check(_closes(m), "the moved lap closes")
	var k := -1
	for i in m.pieces.size():
		if is_same(m.pieces[i], curve):
			k = i
	check(k >= 0 and m.poses()[k][0].distance_to(p3 + Vector2(60, 0)) < 0.05, "the stretch is where it was dragged to")
	check(m.heights.size() == 2 and near(float(m.heights[0][0]), x_first), "the point before stays")
	check(near(float(m.heights[1][0]), m.piece_x(k) + into) and near(float(m.heights[1][1]), 12.0),
		"the point on the stretch goes along (%s)" % [m.heights])
	check(m.pieces[k - 1]["t"] == "S" and near(float(m.pieces[k - 1]["l"]), 120.0), "the straight before is longer")
	# Esc: back
	m.undo()
	check(m.closed and m.pieces.size() == n and m.poses()[3][0].distance_to(p3) < 0.01 and near(float(m.heights[1][0]), m.piece_x(3) + into), "Esc undoes the move")
	# with the start straight: the start line goes along
	var r := m.moved(0, 3, Vector2(0, -40))
	check(not r.is_empty() and (r["start"] as Vector2).distance_to(m.start + Vector2(0, -40)) < 0.05, "the start moves with its straight")
	check(m.move_block(0, 3, Vector2(0, -40)) and _closes(m), "moved with the start")
	# a point on a straight replaced by the gap stays at its place on the new
	# one; the start straight before the stretch: the start stays
	m = _editor_oval()
	m.add_point(m.piece_x(4) + 200.0, 9.0)       # 50 m before the end of the long straight
	var to_end := m.piece_x(5) - float(m.heights[0][0])
	check(m.move_block(1, 3, Vector2(0, 40)) and _closes(m), "moved down")
	check(m.start.distance_to(Vector2.ZERO) < 0.01 and near(float(m.pieces[0]["l"]), 210.0), "the start straight is shorter, the start stays")
	var after: Dictionary = m.pieces[4]
	check(after["t"] == "S" and near(float(after["l"]), 210.0), "the straight after it is shorter (%s)" % [after])
	check(m.heights.size() == 1 and near(float(m.heights[0][0]), m.piece_x(5) - to_end), "its point keeps its distance to the end")


## Cursor keys: the marked pieces one grid step on, or to the nearest step
## further on that fits.
func test_editor_nudge() -> void:
	var m := _editor_oval()
	var r := m.nudge(1, 3, Vector2(0, 1))
	check(not r.is_empty() and r["offset"] == Vector2(0, TrackEditorModel.GRID) and _closes(m), "one step down")
	check(r["block"] == Vector2i(1, 3), "the moved pieces (%s)" % [r["block"]])
	m = _editor_oval()
	var p3: Vector2 = m.poses()[3][0]
	r = m.nudge(3, 3, Vector2(1, 0))
	var off: Vector2 = r.get("offset", Vector2.ZERO)
	check(not r.is_empty() and off.x > TrackEditorModel.GRID and is_zero_approx(fmod(off.x, TrackEditorModel.GRID)) and off.y == 0.0,
		"too small a step: on to the next one that fits (%s)" % off)
	var bk: Vector2i = r["block"]
	check(_closes(m) and m.poses()[bk.x][0].distance_to(p3 + off) < 0.05, "moved there")
	# sideways off the start with nothing ahead to bend in: no step fits
	m = _editor_oval()
	var n := m.pieces.size()
	check(m.nudge(0, 3, Vector2(-1, 0)).is_empty() and m.pieces.size() == n and m.start == Vector2.ZERO, "nothing fits: unchanged")


## The direction of a closed lap reversed: the pieces backwards and
## mirrored, the start line where it is, the heights at the same places.
func test_editor_reverse() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -150))
	m.place(m.loop_group(1))
	for p in [TrackEditorModel.straight(80), TrackEditorModel.curve("R", 90, 55), TrackEditorModel.straight(60),
			TrackEditorModel.curve("L", 45, 75), TrackEditorModel.curve("R", 135, 55), TrackEditorModel.straight(200), TrackEditorModel.curve("R", 90, 55)]:
		m.place(m.group_for(p))
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "a lap with a loop and run-outs")
	m.heights = [[100.0, 12.0, true, 0], [300.0, 20.0, false, 0], [300.0, 4.0, false, 1], [420.0, 9.0, false, 0]]
	m._tidy_heights()
	var before := m.to_dict("x")
	var pts0 := m.points()
	var length := m.profile_length()
	var n := m.pieces.size()
	var first: Dictionary = m.pieces[0].duplicate()
	var last: Dictionary = m.pieces[n - 1].duplicate()
	check(m.reverse(), "reversed")
	check(_closes(m), "the reversed lap closes")
	check(m.start == Vector2.ZERO and m.start_dir.distance_to(Vector2(0, 1)) < 1e-6, "the start line stays, the direction turns")
	check(m.pieces[n - 1]["t"] == first["t"] and m.pieces[0].get("l", 0.0) == last.get("l", 0.0), "the pieces backwards")
	var mirrored := true
	for k in n:
		var a: Dictionary = m.pieces[k]
		var b: Dictionary = before["pieces"][n - 1 - k]
		if TrackEditorModel.is_curve(b):
			mirrored = mirrored and a["t"] != b["t"] and near(float(a["bank"]), -float(b["bank"]))
		else:
			mirrored = mirrored and a["t"] == b["t"]
	check(mirrored, "curves turn the other way and bank the other way")
	var pts := m.points()
	var same := true
	for x in [50.0, 100.0, 250.0, 299.0, 301.0, 420.0, 600.0]:
		same = same and near(HeightSpline.height(pts, length - x), HeightSpline.height(pts0, x), 0.01)
	check(same, "the same heights at the same places")
	check(pts.size() == pts0.size() and HeightSpline.is_wall(pts, pts.size() - 4), "the wall stays a wall (%s)" % [pts])
	var same_lap := func() -> bool:
		var ok: bool = JSON.stringify(m.pieces) == JSON.stringify(before["pieces"]) and m.start_dir.is_equal_approx(Vector2(0, -1)) and m.heights.size() == before["heights"].size()
		for i in mini(m.heights.size(), before["heights"].size()):
			var a: Array = m.heights[i]
			var b: Array = before["heights"][i]
			ok = ok and near(float(a[0]), float(b[0])) and near(float(a[1]), float(b[1])) and a[2] == b[2] and int(a[3]) == int(b[3])
		return ok
	m.reverse()
	check(same_lap.call(), "reversed twice: the lap as before")
	m.reverse()
	m.undo()
	check(same_lap.call(), "Esc undoes the reversing")
	check(not TrackEditorModel.new().reverse(), "not an open lap")
	# a curve and its run-out are marked together the other way round too
	var mr := TrackEditorModel.new()
	mr.set_start(Vector2.ZERO)
	mr.place_first(Vector2(0, -100))
	mr.place(mr.group_for(TrackEditorModel.curve("R", 90, 55)))
	mr.place(mr.group_for(TrackEditorModel.curve("L", 90, 55)))
	mr.pieces.reverse()        # (as reverse() orders them)
	check(mr.pieces[1].get("auto", false) and mr.group_range(0) == Vector2i(0, 1) and mr.group_range(1) == Vector2i(0, 1)
		and mr.group_range(2) == Vector2i(2, 2), "run-out after its curve")


## Waves: one edge of the road lifted (or lowered) at a point, fading out
## as a cosine over 20 m each way; they go along with the pieces.
func test_track_waves() -> void:
	var m := _editor_oval()
	var flat := TrackPath.new(m.to_def("t"))
	check(m.add_wave(100.0, 1) == 0 and m.waves[0] == [100.0, 1, TrackEditorModel.WAVE_HEIGHT], "wave added")
	check(m.undo() and m.waves.is_empty(), "Esc takes it back")
	m.add_wave(100.0, 1)
	var p := TrackPath.new(m.to_def("t"))
	check(p.n == flat.n and p.closure_error < 0.5, "the lap as before")
	var edges := func(path: TrackPath, x: float) -> Array:
		var i := path._index_at_x(x)
		return [path.center[i] - path.right[i] * path.half_width[i], path.center[i] + path.right[i] * path.half_width[i]]
	for c in [[100.0, 1.0], [110.0, 0.5], [90.0, 0.5], [125.0, 0.0], [75.0, 0.0]]:
		var e0: Array = edges.call(flat, c[0])
		var e1: Array = edges.call(p, c[0])
		check(near(e1[1].y - e0[1].y, c[1], 0.02) and near(e1[0].y - e0[0].y, 0.0, 0.02),
			"right edge up %.1f m at %d m, left edge stays (%.3f / %.3f)" % [c[1], c[0], e1[1].y - e0[1].y, e1[0].y - e0[0].y])
		check(Vector2(e1[1].x, e1[1].z).distance_to(Vector2(e0[1].x, e0[1].z)) < 0.02, "the edge stays above its place at %d m" % c[0])
	var i100 := p._index_at_x(100.0)
	check(near(p.road_height(i100, p.half_width[i100] * (p.right[i100].dot(p.right_flat[i100]))), (edges.call(p, 100.0) as Array)[1].y, 0.02),
		"the road surface follows the edge")
	# a hollow; never 0 (over 0: the other way)
	check(m.set_wave(0, 100.0, -1.0) == 0, "hollow")
	var e2: Array = edges.call(TrackPath.new(m.to_def("t")), 100.0)
	check(near(e2[1].y - (edges.call(flat, 100.0) as Array)[1].y, -1.0, 0.02), "the right edge goes down")
	m.set_wave(0, 100.0, -0.5)
	m.set_wave(0, 100.0, 0.0)
	check(near(float(m.waves[0][2]), 0.5), "over 0 to the other side (%s)" % [m.waves[0]])
	m.set_wave(0, 100.0, 1.0)
	# saved and loaded
	var back := TrackEditorModel.from_dict(JSON.parse_string(JSON.stringify(m.to_dict("x"))))
	check(back.waves == m.waves and typeof(back.waves[0][1]) == TYPE_INT, "save / load (%s)" % [back.waves])
	check(m.to_def("x")["waves"] == m.waves, "in the track definition")
	# along with a moved stretch: on the straight after it, its distance to the end
	m = _editor_oval()
	m.add_wave(m.piece_x(4) + 100.0, -1)
	m.add_wave(m.piece_x(2) + 30.0, 1)          # on the moved stretch
	var into := float(m.waves[0][0]) - m.piece_x(2)
	m.move_block(1, 3, Vector2(0, 40))
	check(m.waves.size() == 2 and near(float(m.waves[0][0]), m.piece_x(2) + into), "a wave on the stretch goes along")
	check(near(float(m.waves[1][0]), m.piece_x(4) + 60.0, 0.5) and int(m.waves[1][1]) == -1, "a wave on the straight after it keeps its distance to the end (%s)" % [m.waves])
	# the start line moved, the lap reversed
	m = _editor_oval()
	m.add_wave(150.0, 1)
	m.move_start(0, 100.0)
	check(near(float(m.waves[0][0]), 50.0), "the start line moved: the wave stays where it is")
	var length := m.profile_length()
	m.reverse()
	check(near(float(m.waves[0][0]), length - 50.0) and int(m.waves[0][1]) == -1, "reversed: mirrored, on the other edge")
	# a cut: the waves in the gap go, Esc brings them back
	m = _editor_oval()
	m.add_wave(m.piece_x(3) + 20.0, 1)
	m.add_wave(m.piece_x(5) + 20.0, 1)
	m.cut(3, 3)
	check(m.waves.is_empty() and m._cut["waves"].size() == 1, "the wave in the gap goes, the one after it waits with the tail")
	m.undo()
	check(m.waves.size() == 2, "Esc after the cut: back")


## The start line dragged along the lap: only onto straights, which it
## splits; the straights it split before are one again; the height profile
## keeps its shape.
func test_editor_move_start() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	var length := m.total_length()
	m.add_point(150.0, 14.0)
	m.add_point(400.0, 3.0)
	var old_pts := m.points()
	var lp := m.profile_length()
	var h100 := HeightSpline.height(old_pts, 100.0)
	check(m.start_spot(Vector2(0, -100)) == [0, 100.0], "spot on the start straight")
	check(m.start_spot(Vector2(0, -3)) == [0, 0.0], "near its start: its start")
	check(m.start_spot(Vector2(0, -245)) == [0, 240.0], "near its end: the last 10 m stay")
	check(m.start_spot(Vector2(300, 300)).is_empty(), "not beside the road")
	var c: Array = m.poses()[1]
	check(m.start_spot((c[0] as Vector2) + Vector2(20, -20)).is_empty() or m.start_spot((c[0] as Vector2) + Vector2(20, -20))[0] != 1, "not on a curve")
	check(not m.move_start(1, 0.0), "not onto a curve")
	check(m.move_start(0, 100.0), "moved")
	check(m.start.distance_to(Vector2(0, -100)) < 0.01 and m.start_dir.distance_to(Vector2(0, -1)) < 0.01, "start pose")
	check(_closes(m) and near(m.total_length(), length, 0.05), "the same lap")
	check(m.pieces[0]["t"] == "S" and near(float(m.pieces[0]["l"]), 150.0), "the straight split at the line")
	check(near(m.base, h100), "start height = the height there before")
	check(near(HeightSpline.height(m.points(), 50.0), 14.0) and near(HeightSpline.height(m.points(), 300.0), 3.0), "points stay on the road")
	check(near(HeightSpline.height(m.points(), lp - 100.0), old_pts[0][1]), "the old start is a point at the old start height")
	# back: the two halves are one straight again
	var back := m.start_spot(Vector2(0, 0))
	check(m.move_start(back[0], back[1]), "moved back")
	check(m.pieces.size() == n and m.start.distance_to(Vector2.ZERO) < 0.01 and near(float(m.pieces[0]["l"]), 250.0), "joined again (%d pieces)" % m.pieces.size())
	check(_closes(m), "still closed")
	check(m.heights.size() == 3 and near(float(m.heights[0][0]), 100.0) and near(float(m.heights[0][1]), h100) 		and near(m.base, float(old_pts[0][1])), "the old start point is the start again, the line before a point (%s)" % [m.heights])
	m.undo()
	check(m.start.distance_to(Vector2(0, -100)) < 0.01 and m.heights.size() == 3, "Esc undoes the start move")


## Several profile points moved together: distances and heights to each
## other stay; not past the next point, a wall's other point goes along.
func test_editor_move_points() -> void:
	var m := _editor_oval()
	m.heights = [[100.0, 8.0, false, 0], [130.0, 12.0, false, 0], [160.0, 10.0, false, 0], [300.0, 10.0, false, 0]]
	m._tidy_heights()
	var got := m.move_points([1, 2, 3], 20.0, 2.0)
	check(got == Vector2(20, 2), "moved by the offset (%s)" % got)
	var pts := m.points()
	check(near(pts[1][0], 120.0) and near(pts[2][0], 150.0) and near(pts[3][0], 180.0), "distances stay")
	check(near(pts[1][1], 10.0) and near(pts[2][1], 14.0) and near(pts[3][1], 12.0), "heights to each other stay")
	check(near(pts[4][0], 300.0) and near(pts[4][1], 10.0), "the point not moved stays")
	check(m.undo() and near(m.points()[1][0], 100.0), "Esc: one step back")
	# not past the next point
	got = m.move_points([1, 2, 3], 500.0, 0.0)
	pts = m.points()
	check(got.x > 0.0 and float(pts[3][0]) <= 300.0 - TrackEditorModel.MIN_POINT_GAP + 0.01, "stops before the next point (%s)" % [pts])
	check(near(float(pts[2][0]) - float(pts[1][0]), 30.0) and near(float(pts[3][0]) - float(pts[2][0]), 30.0), "distances stay at the stop")
	m.undo()
	# far up: no slope limit, only the height range
	got = m.move_points([2, 3], 0.0, 45.0)
	pts = m.points()
	check(got.y == 45.0, "as steep as it gets (%s)" % got)
	got = m.move_points([2, 3], 0.0, 500.0)
	check(got.y == TrackEditorModel.MAX_HEIGHT - 57.0, "up to MAX_HEIGHT (%s)" % got)
	check(near(float(m.points()[3][1]) - float(m.points()[2][1]), -2.0), "heights to each other stay at the top")
	# a wall: its other point goes along
	m = _editor_oval()
	m.heights = [[200.0, 15.0, false, 0], [200.0, 5.0, false, 1], [260.0, 5.0, false, 0]]
	m._tidy_heights()
	check(HeightSpline.is_wall(m.points(), 1), "a wall")
	m.move_points([1], 10.0, 0.0)
	pts = m.points()
	check(near(pts[1][0], 210.0) and near(pts[2][0], 210.0) and HeightSpline.is_wall(pts, 1), "the wall moves as a whole (%s)" % [pts])
	check(m.move_points([0, pts.size() - 1], 10.0, 0.0) == Vector2.ZERO, "start and end are not moved")
	# several marked points deleted at once (one undo step); a wall's other point stays as a plain one
	m = _editor_oval()
	m.heights = [[100.0, 8.0, false, 0], [130.0, 12.0, false, 0], [200.0, 15.0, false, 0], [200.0, 5.0, false, 1], [300.0, 9.0, false, 0]]
	m._tidy_heights()
	check(m.delete_points([1, 3, 0, 7]) and m.heights.size() == 3, "two marked points gone, start / end / out of range ignored (%s)" % [m.heights])
	pts = m.points()
	check(near(pts[1][0], 130.0) and near(pts[2][0], 200.0) and int(pts[2][3]) == 0 and not HeightSpline.is_wall(pts, 1),
		"the wall's other point is a plain point now")
	check(m.undo() and m.heights.size() == 5, "one Esc brings both back")
	check(not m.delete_points([0]), "nothing to delete: false")


## The height surface of the 3D height editor: profile x <-> plan, mouse
## rays onto it, clicks on the road.
func test_height_ribbon() -> void:
	var m := _editor_oval()
	var path := TrackPath.new(m.to_def("t"))
	var rb := HeightRibbon.new(path)
	check(near(rb.length, m.profile_length()), "ribbon length = profile length")
	var i := path.n / 3
	check(rb.plan_at(path.px[i]).distance_to(Vector2(path.center[i].x, path.center[i].z)) < 0.05, "plan_at follows the centre line")
	check(rb.plan_at(0.0).distance_to(rb.plan_at(rb.length)) < 0.05, "the lap closes")
	check(rb.plan_at(100.0).distance_to(Vector2(0, -100)) < 0.05, "start straight heads -z")
	check(rb.tangent_at(100.0).distance_to(Vector2(0, -1)) < 0.01, "tangent along the lap")
	# a ray across both long sides of the oval: the hint picks the side
	var from := Vector3(-60, 20, -100)
	var dir := Vector3(1, -0.05, 0).normalized()
	var near_side: Vector2 = rb.hit(from, dir, 110.0)
	check(near(near_side.x, 100.0, 0.05) and near(near_side.y, 17.0, 0.05), "ray hits the near side (%s)" % near_side)
	var far_x := 250.0 + 55.0 * PI * 0.5 + 60.0 + 55.0 * PI * 0.5 + 150.0
	var far_side: Vector2 = rb.hit(from, dir, far_x - 20.0)
	check(near(far_side.x, far_x, 0.1) and near(far_side.y, 20.0 - 230.0 * 0.05, 0.1), "hint on the far side: the far side (%s)" % far_side)
	# on a curve: the point the ray aims at comes back
	var x_c := 250.0 + 40.0
	var target := rb.point_at(x_c, 12.0)
	var eye := target + Vector3(30, 25, -40)
	var on_curve: Vector2 = rb.hit(eye, (target - eye).normalized(), x_c + 5.0)
	check(near(on_curve.x, x_c, 0.05) and near(on_curve.y, 12.0, 0.05), "ray onto a curve (%s)" % on_curve)
	# nothing within the window: the vertical plane at the hint
	var off: Variant = rb.hit(Vector3(-60, 20, -100), Vector3(1, 0, 0), 150.0, 10.0)
	check(off != null and near(off.x, 100.0, 0.05) and near(off.y, 20.0, 0.05), "outside the window: the plane at the hint (%s)" % [off])
	check(near(rb.lap_distance(5.0, rb.length - 5.0), 10.0), "distance across the start")
	# wall snap: WALL_SNAP near, 10 pixels' worth far away
	check(near(HeightRibbon.wall_snap(10.0, 60.0, 1000.0), TrackEditorModel.WALL_SNAP), "wall snap near")
	check(near(HeightRibbon.wall_snap(1000.0, 60.0, 1000.0), 10.0 * 2.0 * 1000.0 * tan(deg_to_rad(30.0)) / 1000.0), "wall snap far")


## VR screen sphere: the head moved inside it (6DOF) - the mouse ray runs
## from the eye through the pointer's spot on the sphere, and a world point
## on that ray comes back to the same screen point.
func test_editor_view_dome() -> void:
	var dome := Node3D.new()
	var cam := Camera3D.new()
	dome.transform = Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, -0.4), Vector3(5, 20, -3))
	cam.position = dome.position + Vector3(0.3, -0.1, 0.2)     # leaning aside
	var v := EditorView.new(cam, dome, 2.0, 0.05, Vector2(3200, 2200))
	for pos in [Vector2(1600, 1100), Vector2(900, 1500), Vector2(2800, 300)]:
		var r := v.ray(pos)
		var from: Vector3 = r[0]
		var dir: Vector3 = r[1]
		var through := (v.sphere_point(pos) - from).cross(dir).length()
		var back: Variant = v.to_screen(from + dir * 150.0)
		check(through < 1e-4 and back != null and (back as Vector2).distance_to(pos) < 0.05,
			"dome ray at %s: through the pointer (%.5f), back to %s" % [pos, through, back])
	check(v.to_screen(cam.position - dome.transform.basis.z * -50.0) == null, "behind: no screen point")
	dome.free()
	cam.free()


func test_gap_preview() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	var e := m.end_pose()
	var r := GapPreview.ribbon(m, e[0], e[1], [TrackEditorModel.straight(40)], 6.0, GapPreview.SUGGEST)
	var vs: PackedVector3Array = r[0]
	check(vs.size() > 0 and vs.size() % 3 == 0, "triangles")
	var ok := true
	for v in vs:
		ok = ok and near(v.y, 6.0 + GapPreview.LIFT, 0.01)
	check(ok, "flat at the plane height")
	var far := 0.0
	for v in vs:
		far = maxf(far, Vector2(v.x, v.z).distance_to(m.plan_to_path(e[0])))
	check(far > 39.0 and far < 41.0 + TrackPath.ROAD_WIDTH, "40 m long (%f)" % far)
	# a crossing mark: a flat ring around the plan point, above the ribbons
	var c := Vector2(30, -60)
	var ring := GapPreview.ring(m, c, 6.0, GapPreview.NO_FIT)
	var rv: PackedVector3Array = ring[0]
	check(rv.size() > 0 and rv.size() % 3 == 0 and (ring[1] as PackedColorArray).size() == rv.size(), "ring: triangles")
	var cp := m.plan_to_path(c)
	ok = true
	for v in rv:
		var rd := Vector2(v.x, v.z).distance_to(cp)
		ok = ok and v.y > 6.0 + GapPreview.LIFT and v.y < 6.0 + GapPreview.LIFT + 0.1 \
			and rd > GapPreview.RING_RADIUS - GapPreview.RING_WIDTH - 0.01 and rd < GapPreview.RING_RADIUS + 0.01
	check(ok, "ring: around the crossing, just above the ribbons")


func test_editor_plane_hit() -> void:
	# Dome variant (R4: a desktop camera needs a viewport, none in _init): the
	# screen middle looks along the dome's -z, the eye sits at its centre.
	var dome := Node3D.new()
	var cam := Camera3D.new()
	var v := EditorView.new(cam, dome, 2.0, 0.05, Vector2(1000, 800))
	var mid := Vector2(500, 400)
	cam.position = Vector3(0, 100, 0)
	dome.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.25), cam.position)
	var p: Variant = v.plane_hit(mid, 10.0)
	check(p != null and near((p as Vector3).y, 10.0) and near((p as Vector3).z, -90.0, 0.5), "45 deg down onto y=10")
	dome.transform = Transform3D(Basis(Vector3.RIGHT, -0.001), cam.position)
	check(v.plane_hit(mid, 0.0) == null, "near the horizon: beyond PLANE_REACH")
	dome.transform = Transform3D(Basis(), cam.position)
	check(v.plane_hit(mid, 0.0) == null, "looking level at y=0 from above: none")
	dome.transform = Transform3D(Basis(Vector3.RIGHT, 0.5), cam.position)
	check(v.plane_hit(mid, 0.0) == null, "looking up: none")
	dome.free()
	cam.free()
	var m := TrackEditorModel.new()
	m.set_start(Vector2(30, 40))
	check(m.plan_to_path(Vector2(30, 0)).is_equal_approx(Vector2(0, -40)), "no direction yet: -z")
	var k0 := m.frame_key()
	m.place_first(Vector2(130, 40))
	check(m.frame_key() != k0, "first straight turns the frame")


## A wall right on a sample (whole metres on a 400 m start straight: there
## 400 * (57 / 400) is 56.99999999999999, not 57 - TrackPath.sample_x) and
## one between samples: the step is built on the segment the height jumps
## on, not as a steep slope next to it.
func test_wall_on_sample() -> void:
	for wx in [57.0, 57.5, 120.0, 230.0]:
		for down in [true, false]:
			var m := TrackEditorModel.new()
			m.set_start(Vector2(0, 0))
			m.place_first(Vector2(0, -400))
			for pc in [TrackEditorModel.curve("R", 90, 55), TrackEditorModel.straight(60), TrackEditorModel.curve("R", 90, 55),
					TrackEditorModel.straight(400), TrackEditorModel.curve("R", 90, 55)]:
				m.place(m.group_for(pc))
			m.place(m.closing_group(), true)
			var hi := 12.5
			var lo := 6.0
			m.heights = [[wx - 30.0, hi if down else lo, false, 0], [wx, hi if down else lo, false, 0],
				[wx, lo if down else hi, false, 1], [wx + 40.0, lo if down else hi, false, 0]]
			m._tidy_heights()
			var p := TrackPath.new(m.to_def("t"))
			var steps := []
			for i in p.n:
				if p.step[i] == 1:
					steps.append(i)
			var ok := steps.size() == 1
			if ok:
				var i: int = steps[0]
				ok = absf(p.center[(i + 1) % p.n].y - p.center[i].y) > 5.0
			check(ok, "wall at x %.1f (%s): one step on the jump (%s)" % [wx, "down" if down else "up", steps])
			check(m.problems(p).filter(func(o): return o["kind"] == "steep").is_empty(), "wall at x %.1f (%s): not reported steep" % [wx, "down" if down else "up"])


## A wall down whose foot is above the ground, on it, below it (a cut) and
## one deep in a tunnel, on a whole metre (a sample) and between samples:
## every triangle of the built track that spans the drop stands upright (the
## tunnel / cut pieces drew it as a slope), and right at the wall's place
## the mesh reaches both its points - the road runs up to the wall at the
## top's height (it ended a sample early) and on from the foot's (it ran on
## at the next sample's height: a ledge).
func test_wall_mesh_upright() -> void:
	for wall in [[13.0, 6.0], [13.0, 0.0], [13.0, -3.0], [-12.0, -25.0]]:
		for wx in [56.0, 56.5]:
			var top: float = wall[0]
			var foot: float = wall[1]
			var m := TrackEditorModel.new()
			m.set_start(Vector2(0, 0))
			m.place_first(Vector2(0, -400))
			for pc in [TrackEditorModel.curve("R", 90, 55), TrackEditorModel.straight(60), TrackEditorModel.curve("R", 90, 55),
					TrackEditorModel.straight(400), TrackEditorModel.curve("R", 90, 55)]:
				m.place(m.group_for(pc))
			m.place(m.closing_group(), true)
			m.heights = [[20.0, top, false, 0], [wx, top, false, 0], [wx, foot, false, 1], [110.0, foot + 2.0, false, 0]]
			m._tidy_heights()
			var p := TrackPath.new(m.to_def("t"))
			var node := TrackNode.new().build(p)
			var slanted := 0
			var at_top := false
			var at_foot := false
			for c in node.get_children():
				if not (c is MeshInstance3D) or (c as MeshInstance3D).mesh == null:
					continue
				var mesh := (c as MeshInstance3D).mesh
				for sf in mesh.get_surface_count():
					var v: PackedVector3Array = mesh.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX]
					for t in range(0, v.size(), 3):
						var lo := minf(v[t].y, minf(v[t + 1].y, v[t + 2].y))
						var hi := maxf(v[t].y, maxf(v[t + 1].y, v[t + 2].y))
						var a0 := minf(-v[t].z, minf(-v[t + 1].z, -v[t + 2].z))     # along the start straight
						var a1 := maxf(-v[t].z, maxf(-v[t + 1].z, -v[t + 2].z))
						var nrm := (v[t + 1] - v[t]).cross(v[t + 2] - v[t])
						# spanning the drop and not upright (walls and side walls are)
						var spans: bool = lo < foot + 2.0 and hi > top - 2.0 and a1 > wx - 5.0 and a0 < wx + 5.0
						if spans and nrm.length() > 1e-6 and absf(nrm.normalized().y) > 0.05:
							slanted += 1
						for q in [v[t], v[t + 1], v[t + 2]]:
							if absf(-q.z - wx) < 0.02 and absf(q.x) < TrackPath.HALF_WIDTH:
								at_top = at_top or absf(q.y - top) < 0.05
								at_foot = at_foot or absf(q.y - foot) < 0.05
			var lip := p._lip_at_x(wx)
			var kind := "tunnel" if p.tunnel[lip] == 1 else ("cut" if p.cut[(lip + 1) % p.n] == 1 else "open")
			var what := "wall at %.1f, %.0f -> %.0f m (%s)" % [wx, top, foot, kind]
			check(slanted == 0, "%s: drop built upright (%d slanted triangles)" % [what, slanted])
			check(at_top and at_foot, "%s: the road meets the wall at the top (%s) and the foot (%s)" % [what, at_top, at_foot])
			node.free()


## An official track in the editor: its theme and boost values stay, and a
## league track gets no division of its own (the league table gives it);
## old crane marks and gap pieces are dropped.
func test_official_in_editor() -> void:
	check(TrackLibrary.TRACKS.size() == TrackLibrary.ORDER.size(), "all official tracks loaded (the league)")
	var raw := TrackLibrary.load_official("camel_back")
	raw["pieces"][2]["no_crane"] = true      # old flags
	raw["pieces"][3]["gap"] = true
	var m := TrackEditorModel.from_dict(raw)
	check(m.official == "camel_back" and not m.pieces[2].has("no_crane") and not m.pieces[3].has("gap"), "old crane mark and gap dropped")
	var def := m.to_def("Camel Back")
	check(int(def.get("theme", -1)) == 1 and int(def.get("boost", 0)) == 40 and not def.has("division"), "official: theme / boost kept, no division (%s)" % [def])


## Loop radius: set per loop in the editor (clamped, snapped, undo), carried
## into the definition; the built loop is 2 r high.
func test_loop_radius() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -100))
	m.place(m.loop_group(1))
	var k := -1
	for i in m.pieces.size():
		if m.pieces[i].get("t", "S") == "O":
			k = i
	check(k >= 0 and near(TrackEditorModel.loop_radius(m.pieces[k]), TrackPath.LOOP_RADIUS), "new loop has the default radius")
	check(not m.set_loop_radius(0, 15.0), "only a loop has a loop radius")
	check(m.set_loop_radius(k, 16.2) and near(m.pieces[k]["r"], 16.0), "radius snapped to %.1f m (%s)" % [TrackEditorModel.LOOP_R_STEP, m.pieces[k].get("r")])
	check(near(TrackEditorModel.piece_length(m.pieces[k]), TAU * 16.0), "loop length 2 pi r")
	check(m.set_loop_radius(k, 99.0) and near(m.pieces[k]["r"], TrackEditorModel.LOOP_R_MAX), "clamped to the largest radius")
	check(not m.set_loop_radius(k, 99.0), "no change: false")
	check(m.undo() and near(m.pieces[k]["r"], 16.0), "undo")
	check(m.set_loop_radius(k, TrackPath.LOOP_RADIUS) and not m.pieces[k].has("r"), "default radius not stored")
	# the definition: TrackPath builds the loop with it
	var def: Dictionary = TrackLibrary.get_def("example/loop_and_jump").duplicate(true)
	var lk := -1
	for i in (def["pieces"] as Array).size():
		if def["pieces"][i].get("t", "S") == "O":
			lk = i
			break
	def["pieces"][lk]["r"] = 17.0
	var p := TrackPath.new(def)
	var lp: Dictionary = p.pieces[lk]
	var top := -INF
	for i in range(int(lp["i0"]), int(lp["i1"])):
		top = maxf(top, p.center[i].y)
	check(near(top - float(lp["h0"]), 34.0, 0.3), "loop of radius 17 is 34 m high (%.2f)" % (top - float(lp["h0"])))
	check(p.closure_error < 0.5, "the lap stays closed (err %.2f)" % p.closure_error)


## A lap with a corkscrew on both long sides (their shifts cancel out).
func _corkscrew_oval(l: float, side: int, after := 40.0) -> TrackEditorModel:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -250))
	var k := {"t": "K", "side": side, "l": l}
	for p in [k, TrackEditorModel.straight(after), TrackEditorModel.curve("R", 90, 55), TrackEditorModel.curve("R", 90, 55),
			TrackEditorModel.straight(250), k, TrackEditorModel.straight(after), TrackEditorModel.curve("R", 90, 55),
			TrackEditorModel.curve("R", 90, 55)]:
		if float(p.get("l", 1.0)) > 0.0:
			m.place(m.group_for(p))
	m.closed = true
	return m


func test_corkscrew() -> void:
	for l in [Corkscrew.L_MIN, Corkscrew.L_DEFAULT, Corkscrew.L_MAX]:
		for side in [1, -1]:
			var what := "corkscrew %d m %s" % [l, "right" if side > 0 else "left"]
			var m := _corkscrew_oval(l, side)
			var p := TrackPath.new(m.to_def("t"))
			check(p.closure_error < 0.01, "%s: out in the same direction, SHIFT to the side (err %.2f)" % [what, p.closure_error])
			check(near(p.profile_length, m.profile_length(), 0.01), "%s: no length in the height profile" % what)
			var k: Dictionary = p.pieces[1]
			var v := AiProfile.corkscrew_speed(p, k)
			var top := 0.0
			var turned := 0.0
			var kink := 0.0
			var least := INF
			for i in range(int(k["i0"]) - 5, int(k["i1"]) + 5):
				var h := p.center[i].y - float(k["h0"])
				top = maxf(top, h)
				turned += p.up[i].signed_angle_to(p.up[i + 1], p.forward[i])
				kink = maxf(kink, rad_to_deg(p.up[i].angle_to(p.up[i + 1])))
				var bend := (p.forward[i + 3] - p.forward[i - 3]).dot(p.up[i]) / 6.0
				least = minf(least, bend * (v * v / 9.81 - 2.0 * h) + p.up[i].y)
			check(near(top, Corkscrew.HEIGHT, 0.1), "%s: %.1f m high" % [what, top])
			check(near(absf(turned), TAU, 0.35) and signf(turned) == side, "%s: one full turn (%.2f rad)" % [what, turned])
			check(kink < 8.0, "%s: turns evenly (%.1f deg/m)" % [what, kink])
			check(least > 0.3, "%s: the road always pushes the car at the computer's speed (%.2f g)" % [what, least])
			check(v < AiProfile.VMAX * 0.75, "%s: the computer's speed is within reach (%.1f m/s)" % [what, v])
			var mid := (int(k["i0"]) + int(k["i1"])) / 2
			check(p.up[mid].y < -0.9 and p.deck[mid] == 1, "%s: upside down, a slab" % what)
			var probe := p.center[mid] + p.right[mid] * 2.0 + p.up[mid] * 0.5
			check(near(p.lateral(probe, mid), 2.0, 0.01) and near(p.height_above(probe, mid), 0.5, 0.01), "%s: beside the middle and above the road, upside down" % what)
			check(near(p.recovery_s(float(k["s0"]) + 60.0), float(k["s0"]) - TrackPath.JUMP_RUNUP, 1.5), "%s: the crane leaves a run-up" % what)
			# a banked curve right after it: its banking runs out on the corkscrew, smoothly
			p = TrackPath.new(_corkscrew_oval(l, side, 0.0).to_def("t"))
			kink = 0.0
			for i in range(int(p.pieces[1]["i0"]) - 5, int(p.pieces[1]["i1"]) + 5):
				kink = maxf(kink, rad_to_deg(p.up[i].angle_to(p.up[i + 1])))
			check(p.pieces[2]["type"] == "R" and kink < 8.0, "%s: straight into a curve (%.1f deg/m)" % [what, kink])


## Corkscrews turning the same way join seamlessly: at the joint the road
## turns and bends on as it does at the top; next to one turning the other
## way (and at the free ends) the turn comes to rest.
func test_corkscrews_in_a_row() -> void:
	for lengths in [[100.0, 100.0], [100.0, 100.0, 100.0], [80.0, 160.0]]:
		for side in [1, -1]:
			var what := "corkscrews %s %s" % [lengths, "right" if side > 0 else "left"]
			var pieces := [{"t": "S", "l": 200.0}]
			for l in lengths:
				pieces.append({"t": "K", "side": side, "l": l})
			pieces.append({"t": "S", "l": 100.0})
			var first := Corkscrew.of(pieces, 1, true)
			var second := Corkscrew.of(pieces, 2, true)
			check(near(first.point(1.0, side).z, side * Corkscrew.SHIFT, 0.01) and near(first.point(1.0, side).y, 0.0, 0.001), "%s: ends where it did" % what)
			var top := 0.0
			for q in 201:
				top = maxf(top, first.point(q / 200.0, side).y)
			check(near(top, Corkscrew.HEIGHT, 0.02), "%s: %.2f m high" % [what, top])
			var d := 1.0      # metres ahead
			var turn_a := rad_to_deg(absf(first.lift(1.0 - d / first.length, side).angle_to(first.lift(1.0, side))))
			var turn_b := rad_to_deg(absf(second.lift(0.0, side).angle_to(second.lift(d / second.length, side))))
			check(turn_a > 2.0 and turn_b > 2.0 and near(turn_a, turn_b, 3.0), "%s: turns on over the joint (%.1f, %.1f deg/m)" % [what, turn_a, turn_b])
			if lengths[0] == lengths[1]:
				check(near(turn_a, turn_b, 0.2), "%s: evenly (%.2f, %.2f deg/m)" % [what, turn_a, turn_b])
			var free := rad_to_deg(absf(first.lift(0.0, side).angle_to(first.lift(d / first.length, side))))
			check(free < 0.5, "%s: sets in gently (%.2f deg/m)" % [what, free])
			pieces[2]["side"] = -side
			check(Corkscrew.of(pieces, 1, true) == Corkscrew.shape(lengths[0]), "%s: the other way round does not join" % what)


## The underside of a corkscrew grows into its walls on both sides of the
## slab, but not where a road passes underneath; bridge sides are upright in
## banked curves too.
func test_slab_meets_walls() -> void:
	var p := TrackPath.new(_corkscrew_oval(100.0, 1).to_def("t"))
	var node := TrackNode.new().build(p)
	var borders := 0
	for i in p.n:
		var j := (i + 1) % p.n
		if p.loop_mask[i] == 1 and p.deck[i] != p.deck[j]:
			borders += 1
			check(near(p.haunch[j], 1.0), "corkscrew slab reaches the ground at its wall (%d)" % i)
		if p.deck[i] == 1 and p.up[i].y < -0.5:
			check(near(p.haunch[i], 0.0), "thin slab where the corkscrew is upside down (%d)" % i)
		if p.deck[i] == 1 and p.loop_mask[i] == 1:
			check(near(node._slab_down(i).normalized().dot(p.up[i]), -1.0), "corkscrew slab square to the road (%d)" % i)
	check(borders == 4, "two corkscrews, four walls (%d)" % borders)
	check(near(TrackNode._haunch_depth(1.0), 1.0) and near(TrackNode._haunch_depth(0.0), 0.0), "arch from the ground to the slab")
	var flat := TrackPath.new({"id": "t", "name": "t", "pieces": [{"t": "S", "l": 100}, {"t": "R", "r": 60, "a": 360, "bank": 30}, {"t": "S", "l": 100}]})
	node.path = flat
	var mid := (int(flat.pieces[1]["i0"]) + int(flat.pieces[1]["i1"])) / 2
	check(flat.up[mid].y < 0.95 and node._slab_down(mid).normalized() == Vector3.DOWN, "bridge sides upright in a banked curve")
	# the same slab with a road underneath: no arch in its way
	var grid := {}
	var cell := 12.0
	var first := -1
	for i in p.n:
		if first < 0 and p.loop_mask[i] == 1 and p.deck[i] == 1:
			first = i
	var other := (first + p.n / 2) % p.n
	p.center[other] = p.center[first + 3] + Vector3.DOWN * (TrackPath.DECK_CLEARANCE + 1.0)
	grid[Vector2i(floori(p.center[other].x / cell), floori(p.center[other].z / cell))] = [other]
	p.haunch.fill(0.0)
	p._add_haunch(first, 1, grid, cell)
	check(near(p.haunch[first], 0.0), "no arch over a road")
	node.free()


## The road surface (collision) is straight across everywhere in a corkscrew:
## no face stands out from the line between the two edges.
func test_corkscrew_flat_across() -> void:
	for side in [1, -1]:
		var p := TrackPath.new(_corkscrew_oval(Corkscrew.L_MIN, side).to_def("t"))
		var node := TrackNode.new().build(p)
		var faces: PackedVector3Array = node.get_node("RoadBody").get_child(0).shape.get_faces()
		var k: Dictionary = p.pieces[1]
		var worst := 0.0
		var seen := 0
		for f in range(0, faces.size(), 3):
			for e in 3:      # middles of the edges of the faces
				var at := (faces[f + e] + faces[f + (e + 1) % 3]) * 0.5
				var i := p.nearest(at)
				if i < int(k["i0"]) + 1 or i >= int(k["i1"]) - 1:
					continue
				var rel := at - p.center[i]
				var j := i + 1 if rel.dot(p.forward[i]) >= 0.0 else i - 1
				# share of the way from i to j where the cross-section through the point is
				var t := 0.5
				for step in 12:
					var c := p.center[i].lerp(p.center[j], t)
					var r := p.right[i].lerp(p.right[j], t)
					var along := p.center[j] - p.center[i]
					t += (at - c - r * (at - c).dot(r) / r.length_squared()).dot(along) / along.length_squared()
				var mid := p.center[i].lerp(p.center[j], t)
				var across := p.right[i].lerp(p.right[j], t).normalized()
				worst = maxf(worst, absf((at - mid).dot(across.cross(p.forward[i]).normalized())))
				seen += 1
		check(seen > 500 and worst < 0.008, "corkscrew %s: flat across (%.1f mm)" % ["right" if side > 0 else "left", worst * 1000.0])
		node.free()


func test_corkscrew_editor() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	check(m.corkscrew_group(1, Vector2(30, -100 - 123))[-1]["l"] == 120.0, "as long as the mouse is ahead, in steps")
	check(m.corkscrew_group(1, Vector2(0, 0))[-1]["l"] == Corkscrew.L_MIN and m.corkscrew_group(1, Vector2(0, -900))[-1]["l"] == Corkscrew.L_MAX, "within its limits")
	m.place(m.corkscrew_group(-1, Vector2(0, -200)))
	var e := m.end_pose()
	check((e[0] as Vector2).is_equal_approx(Vector2(-40, -200)) and (e[1] as Vector2).is_equal_approx(Vector2(0, -1)), "to the left: %s" % [e])
	var g := m.group_for(TrackEditorModel.curve("R", 90, 55))
	check(g.size() == 1, "curve right after it")
	m.place(g)
	check(m.corkscrew_group(1, Vector2(500, -295)).size() == 1, "and right after a curve")
	m.undo()
	m.undo()
	check(m.pieces.size() == 1, "undone")
	m = _corkscrew_oval(100.0, 1)
	check(m.reverse() and TrackPath.new(m.to_def("t")).closure_error < 0.01, "still closed the other way round")
	var back := TrackEditorModel.from_dict(JSON.parse_string(JSON.stringify(m.to_dict("t"))))
	check(LapRecords.track_hash(back.to_def("t")) == LapRecords.track_hash(m.to_def("t")), "the same after saving and loading")


func test_editor_widen_gap() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	check(m.delete(3, 3) and m.has_gap(), "first delete cuts")
	check(m.pieces.size() == 3 and m.tail.size() == n - 4, "head 3, tail n-4")
	# head side
	var x2 := m.piece_x(2)
	m.add_point(x2 + 5.0, 9.0)
	check(m.delete(2, 2) and m.pieces.size() == 2 and m.heights.is_empty(), "head side: piece and its points go")
	# tail side: lap index pieces.size() is tail[0]
	var anchor_before := m.tail_pos
	var t0: Dictionary = m.tail[0]
	var after := TrackEditorModel.advance(m.tail_pos, m.tail_dir, t0)
	check(m.delete(m.pieces.size(), m.pieces.size()) and m.tail.size() == n - 5, "tail side")
	check(m.tail_pos.distance_to(after[0]) < 0.01 and m.tail_pos != anchor_before, "the anchor moved on")
	# not next to the gap
	check(not m.delete(0, 0), "elsewhere: refused while the gap is open")
	# piece_at finds tail pieces in lap index space
	var mid: Vector2 = TrackEditorModel.sample(m.tail_pos, m.tail_dir, m.tail[0])[2]
	check(m.piece_at(mid) == m.pieces.size(), "piece_at: tail piece")
	# still closes
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closes after widening")
	# whole head gone: closes from the start pose onto the anchor
	m = _editor_oval()
	m.delete(1, 1)
	check(m.delete(0, 0) and m.pieces.is_empty() and m.has_gap(), "head empty")
	# tail emptied: the gap reaches the start
	m = _editor_oval()
	n = m.pieces.size()
	m.delete(n - 3, n - 3)
	m.delete(m.pieces.size(), m.pieces.size() + 1)
	check(not m.has_gap() and not m.closed, "tail empty: closes onto the start")
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closed onto the start")
	# an open new track: no deleting
	var o := TrackEditorModel.new()
	o.set_start(Vector2.ZERO)
	o.place_first(Vector2(0, -100))
	check(not o.delete(0, 0), "new track: no delete")
	# undo of a widening
	m = _editor_oval()
	m.delete(3, 3)
	var size := m.pieces.size()
	m.delete(2, 2)
	check(m.undo() and m.pieces.size() == size, "undo widen")


## Widening the gap on the tail side: the tail's profile points and waves
## inside the removed piece go, the others move back by its length - and
## land there after the gap is closed again.
func test_editor_widen_tail_heights() -> void:
	var m := _editor_oval()
	m.delete(3, 3)
	var plen := TrackEditorModel.profile_len(m.tail[0])
	check(near(plen, 250.0), "the removed piece is the 250 m straight (%f)" % plen)
	# (through the save format: tail-relative x exactly before / at / after it)
	var d := m.to_dict("t")
	d["tail_heights"] = [[100.0, 9.0, false, 0], [250.0, 11.0, false, 0], [270.0, 13.0, false, 0]]
	d["tail_waves"] = [[120.0, 1, 1.0], [260.0, -1, 1.5]]
	m = TrackEditorModel.from_dict(d)
	check(m.delete(m.pieces.size(), m.pieces.size()), "widened on the tail side")
	var head_n := m.pieces.size()
	var g := m.closing_group()
	m.place(g, true)
	check(m.closed and _closes(m), "closed again")
	var x_join := m.piece_x(head_n + g.size())
	var by_h := {}
	for q in m.heights:
		by_h[float(q[1])] = float(q[0])
	check(not by_h.has(9.0), "a point inside the removed piece is gone")
	check(by_h.has(11.0) and near(by_h[11.0], x_join, 0.01), "a point at its end lands at the join (%s, %f)" % [by_h.get(11.0), x_join])
	check(by_h.has(13.0) and near(by_h[13.0], x_join + 20.0, 0.01), "a point after it moves back by its length (%s)" % [by_h.get(13.0)])
	check(m.waves.size() == 1 and near(float(m.waves[0][0]), x_join + 10.0, 0.01) and int(m.waves[0][1]) == -1,
		"the wave inside is gone, the one after moved back (%s)" % [m.waves])


## A drag (point, wave, hold) is one undo step only if it changed something;
## a press without a change keeps the redo list. A key mid-drag (undo, an
## edit) takes the drag's change first.
func test_editor_drag_history() -> void:
	var m := TrackEditorModel.from_dict(_editor_oval().to_dict("t"))     # no history
	var i := m.add_point(100.0, 9.0)
	check(i > 0 and m.undo(), "a point added and undone: one redo")
	m.begin_drag()
	m.end_drag()
	check(not m.undo(), "a press without a change: no undo step")
	check(m.redo() and m.points()[i][0] == 100.0, "and the redo list is still there")
	m.begin_drag()
	m.move_point(i, 110.0, 9.0, false)
	m.move_point(i, 120.0, 9.0, false)
	m.end_drag()
	check(m.undo() and m.points()[i][0] == 100.0, "a drag that moved: one undo step")
	check(m.undo() and m.points().size() == 2, "then the point added before")
	check(not m.undo(), "nothing more")
	# undo in the middle of a drag: the drag so far goes back, it can be redone
	m.redo()
	m.begin_drag()
	m.move_point(i, 130.0, 9.0, false)
	check(m.undo() and m.points()[i][0] == 100.0, "undo mid-drag takes the drag back")
	m.end_drag()
	check(m.redo() and m.points()[i][0] == 130.0, "redo brings it again, no extra step")
	# another edit in the middle of a drag: the drag is its own step before it
	m.begin_drag()
	m.move_point(i, 140.0, 9.0, false)
	m.add_point(300.0, 5.0)
	m.end_drag()
	check(m.undo() and m.points().size() == 3 and m.points()[i][0] == 140.0, "undo: the edit first")
	check(m.undo() and m.points()[i][0] == 130.0, "then the drag")


## RoadMap: the shown road (built for a closed lap) against the model after
## deleting - which pieces are gone, lap <-> road index, the frame change.
func test_road_map() -> void:
	var m := _editor_oval()
	var built := m.to_dict("t")
	var n := m.pieces.size()
	m.delete(3, 3)
	check(RoadMap.gone(built, m) == PackedInt32Array([3]), "delete(3, 3): piece 3 gone (%s)" % RoadMap.gone(built, m))
	check(RoadMap.prefix(built, m) == 3 and RoadMap.tail_on_road(built, m), "head 3 on the road, tail on it")
	var ok := true
	for k in m.pieces.size() + m.tail.size():
		var r := RoadMap.road_index(built, m, k)
		ok = ok and r == (k if k < 3 else k + 1) and RoadMap.lap_index(built, m, r) == k
	check(ok, "lap <-> road index round trip (head and tail)")
	check(RoadMap.lap_index(built, m, 3) == -1, "the gone piece has no lap index")
	# widened on both sides
	m.delete(2, 2)
	m.delete(m.pieces.size(), m.pieces.size())
	check(RoadMap.gone(built, m) == PackedInt32Array([2, 3, 4]), "widened: 2..4 gone (%s)" % RoadMap.gone(built, m))
	check(RoadMap.road_index(built, m, 2) == 5 and RoadMap.lap_index(built, m, n - 1) == m.pieces.size() + m.tail.size() - 1,
		"the tail after the widening")
	# a piece drawn into the gap is not on the road
	m.place(m.group_for(TrackEditorModel.straight(20)))
	check(RoadMap.road_index(built, m, 2) == -1 and RoadMap.road_index(built, m, 3) == 5, "a new piece: not on the road")
	# reframe: identity, and a frame turned by 90 deg and moved
	var key := Vector3(10, 20, 0.3)
	check(RoadMap.reframe(key, key) == Transform3D.IDENTITY, "the same frame: identity")
	var a := TrackEditorModel.new()
	a.set_start(Vector2.ZERO)
	a.place_first(Vector2(0, -100))
	var b := TrackEditorModel.new()
	b.set_start(Vector2(10, 20))
	b.place_first(Vector2(110, 20))
	check(near(b.frame_key().z, PI * 0.5), "b turned by 90 deg")
	var t := RoadMap.reframe(a.frame_key(), b.frame_key())
	ok = true
	for w in [Vector2(30, -40), Vector2(-5, 7), Vector2(200, 0)]:
		var pa := a.plan_to_path(w)
		var pb := b.plan_to_path(w)
		ok = ok and (t * Vector3(pa.x, 7.0, pa.y)).is_equal_approx(Vector3(pb.x, 7.0, pb.y))
	check(ok, "a plan point keeps its place across the frames")
	check((t * Vector3(1, 0, 0) - t * Vector3.ZERO).is_equal_approx(Vector3(0, 0, -1)), "90 deg: +x turns to -z")


func _editor_oval() -> TrackEditorModel:
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -250))
	for p in [TrackEditorModel.curve("R", 90, 55), TrackEditorModel.straight(60), TrackEditorModel.curve("R", 90, 55),
			TrackEditorModel.straight(250), TrackEditorModel.curve("R", 90, 55)]:
		m.place(m.group_for(p))
	m.place(m.closing_group(), true)
	return m


func _tri_centroids(node: Node) -> PackedVector3Array:
	var out := PackedVector3Array()
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		for ch in (e[0] as Node).get_children():
			var t: Transform3D = e[1] * (ch.transform if ch is Node3D else Transform3D.IDENTITY)
			if ch is MeshInstance3D and ch.mesh is ArrayMesh:
				for s in ch.mesh.get_surface_count():
					var v: PackedVector3Array = ch.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
					for k in range(0, v.size() - v.size() % 3, 3):
						out.append(t * ((v[k] + v[k + 1] + v[k + 2]) / 3.0))
			stack.append([ch, t])
	return out


func _nearest_sample(p: TrackPath, v: Vector3) -> int:
	var best := 0
	var best_d := INF
	for i in p.n:
		var d := v.distance_squared_to(p.center[i])
		if d < best_d:
			best_d = d
			best = i
	return best


func test_gap_mask() -> void:
	var m := _editor_oval()
	var p := TrackPath.new(m.to_def("t"))
	var node := TrackNode.new().build(p, true)
	var before := _tri_centroids(node)
	GapMask.cut_out(node, p, PackedInt32Array([3]))
	var after := _tri_centroids(node)
	check(after.size() < before.size(), "triangles removed")
	var wrong := 0
	for c in after:
		if p.piece_of[_nearest_sample(p, c)] == 3:
			wrong += 1
	check(wrong == 0, "nothing of piece 3 left (%d)" % wrong)
	var kept := 0
	for c in before:
		if p.piece_of[_nearest_sample(p, c)] != 3:
			kept += 1
	check(after.size() == kept, "everything else kept")
	node.free()


func test_editor_heights() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	var length := m.profile_length()
	check(m.points().size() == 2, "at first only the start and the end point")
	check(near(m.points()[1][0], length) and near(m.points()[1][1], m.base), "end point at the start height")
	var p := TrackPath.new(m.to_def("t"))
	check(near(p.profile_length, length), "profile length (%.1f / %.1f)" % [p.profile_length, length])
	check(absf(p.center[p.n / 2].y - m.base) < 0.01, "flat at the start height")
	# free points: the spline passes through them, not flat there
	var i := m.add_point(length * 0.3, 15.0)
	check(i == 1, "new point index")
	check(m.add_point(length * 0.3 + 1.0, 3.0) == -1, "no point right next to another")
	m.add_point(length * 0.6, 10.0)
	p = TrackPath.new(m.to_def("t"))
	var k := p.index_at_s(length * 0.3)
	check(absf(p.center[k].y - 15.0) < 0.3, "spline through the point (%.2f)" % p.center[k].y)
	var k2 := p.index_at_s(length * 0.6)
	check(absf(p.center[k2 + 10].y - p.center[k2 - 10].y) > 0.2, "not flat at a point between a high and a low one")
	check(absf(p.center[p.n - 1].y - p.center[0].y) < 0.3, "no step at the start line")
	# moving, the start drags the end along, delete, corner, undo
	m.move_point(1, length * 0.35, 20.0)
	check(near(m.points()[1][0], roundf(length * 0.35)) and near(m.points()[1][1], 20.0), "point moved")
	m.move_point(0, 99.0, 12.0)
	check(near(m.base, 12.0) and near(m.points()[-1][1], 12.0) and near(m.points()[0][0], 0.0), "start and end move together")
	m.move_point(m.points().size() - 1, 0.0, 4.0)
	check(near(m.base, 4.0), "end point moves the start")
	check(m.toggle_corner(2) and m.points()[2][2], "corner point")
	check(not m.delete_point(0) and not m.delete_point(m.points().size() - 1), "start and end stay")
	check(m.delete_point(1) and m.points().size() == 3, "point deleted")
	for u in 5:
		m.undo()
	check(m.points().size() == 4 and near(m.base, TrackEditorModel.DEFAULT_BASE), "undo")
	# old files: piece end heights become points
	var old := m.to_dict("o")
	old.erase("heights")
	old["pieces"][2]["h"] = 14.0
	var m_old := TrackEditorModel.from_dict(old)
	check(m_old.heights.size() == 1 and near(m_old.heights[0][1], 14.0) and not m_old.pieces[2].has("h"), "old heights converted")
	# no slope limit: a point goes as high as asked
	m = _editor_oval()
	i = m.add_point(30.0, 60.0)
	check(near(m.points()[i][1], 60.0), "no slope limit when added (%.1f)" % m.points()[i][1])
	m.move_point(i, 30.0, 45.0)
	check(near(m.points()[i][1], 45.0), "nor when dragged")
	# a kink next to a kink, even where the curve gets steep (Mega Ramp)
	m = _editor_oval()
	m.move_point(0, 0.0, 12.0)
	m.heights = [[682.0, 12.0, true, 0], [734.0, 25.0, false, 0], [751.0, 13.0, false, 0], [793.0, 24.0, false, 0]]
	m._tidy_heights()
	check(m.toggle_corner(2) and m.toggle_corner(3) and m.points()[2][2] and m.points()[3][2], "kinks next to kinks")
	# walls: a point pulled hard under its neighbour snaps there
	m = _editor_oval()
	m.move_point(0, 0.0, 9.0)
	var count := 0
	var ia := m.add_point(100.0, 11.0)
	var ib := m.add_point(120.0, 11.0)
	m.move_point(ib, 102.0, 6.0)
	var pts := m.points()
	check(near(pts[ib][0], 102.0) and pts[ib][3] == 0, "68 deg to its neighbour: still a slope")
	m.move_point(ib, 100.5, 6.0)
	pts = m.points()
	check(near(pts[ib][0], 100.0) and near(pts[ib][1], 6.0) and pts[ib][3] == 1, "84 deg under its neighbour: a wall down")
	var ic := m.add_point(114.0, 6.0)
	var id := m.add_point(130.0, 30.0)
	check(near(m.points()[id][1], 30.0), "a point as steep as asked")
	m.move_point(id, 114.5, 10.0)
	check(HeightSpline.is_wall(m.points(), ic), "pulled over its neighbour: a wall up")
	p = TrackPath.new(m.to_def("t"))
	var walls := 0
	for j in p.n:
		walls += p.step[j]
	check(walls == 2 and p.pits.size() == 1, "wall down + wall up = pit (%d walls, %d pits)" % [walls, p.pits.size()])
	var pit: Array = p.pits[0]
	check(near(p.px[pit[1]] - p.px[pit[0]], 15.0, 1.5), "pit 14 m wide (%.1f)" % (p.px[pit[1]] - p.px[pit[0]]))
	check(near(p.center[pit[0]].y - p.center[(pit[0] + 1) % p.n].y, 5.0, 0.3), "wall 5 m down")
	check(m.problems(p).filter(func(o): return o["kind"] == "steep").is_empty(), "walls are not reported as steep")
	var node := TrackNode.new().build(p)
	node.free()
	# the wall point moves only up and down; the top point takes the wall along
	m.move_point(ib, 101.0, 7.0)
	check(near(m.points()[ib][0], 100.0) and near(m.points()[ib][1], 7.0), "wall point: only height")
	m.move_point(ia, 104.0, 11.0)
	check(near(m.points()[ia][0], 104.0) and near(m.points()[ib][0], 104.0), "the wall moves with its top")
	# pulled away to the right: a spline point again
	m.move_point(ib, 112.0, 7.0)
	check(m.points()[ib][3] == 0 and not HeightSpline.is_wall(m.points(), ia), "pulled off: a spline point again")
	m.undo()
	check(HeightSpline.is_wall(m.points(), ia), "undo: the wall is back")
	var back := TrackEditorModel.from_dict(JSON.parse_string(JSON.stringify(m.to_dict("x"))))
	check(HeightSpline.is_wall(back.points(), ia) and HeightSpline.is_wall(back.points(), ic), "walls saved")
	check(m.delete_point(ib) and not HeightSpline.is_wall(m.points(), ia), "deleting a wall point removes the wall")
	# a lower wall point near the ground snaps onto it (the top does not)
	m = _editor_oval()
	m.move_point(0, 0.0, 9.0)
	ia = m.add_point(100.0, 11.0)
	ib = m.add_point(110.0, 11.0)
	m.move_point(ib, 101.0, 2.0)
	check(near(m.points()[ib][1], 0.0), "lower wall point 2 m up snaps to the ground")
	m.move_point(ib, 100.0, 3.5)
	check(near(m.points()[ib][1], TrackEditorModel.GROUND_SNAP), "3.5 m up: to 5 m (half of the snap is the border)")
	m.move_point(ib, 100.0, -2.0)
	check(near(m.points()[ib][1], 0.0), "2 m below snaps up to the ground")
	m.move_point(ib, 100.0, -4.0)
	check(near(m.points()[ib][1], -TrackEditorModel.GROUND_SNAP), "4 m below: to 5 m below")
	m.move_point(ib, 100.0, 6.0)
	check(near(m.points()[ib][1], 6.0), "6 m up stays")
	# the cursor keys step out of the snap to its other border
	m.move_point(ib, 100.0, 0.0)
	m.move_point(ib, 100.0, 0.5, true, TrackEditorModel.WALL_SNAP, true)
	check(near(m.points()[ib][1], TrackEditorModel.GROUND_SNAP), "key up from the ground: to 5 m")
	m.move_point(ib, 100.0, 4.5, true, TrackEditorModel.WALL_SNAP, true)
	check(near(m.points()[ib][1], 0.0), "key down from 5 m: to the ground")
	m.move_point(ib, 100.0, -0.5, true, TrackEditorModel.WALL_SNAP, true)
	check(near(m.points()[ib][1], -TrackEditorModel.GROUND_SNAP), "key down from the ground: to 5 m below")
	# ... and a wall point off its wall: right beside it, and no snap back
	m.move_point(ib, 100.0, 4.0)
	var wx := float(m.points()[ib][0])
	m.move_point(ib, wx + 1.0, float(m.points()[ib][1]), true, TrackEditorModel.WALL_SNAP, true)
	check(m.points()[ib][3] == 0 and near(m.points()[ib][0], wx + TrackEditorModel.MIN_POINT_GAP), "key off the wall: 2 m beside it (%s)" % [m.points()[ib]])
	m.move_point(ib, float(m.points()[ib][0]) - 1.0, float(m.points()[ib][1]), true, TrackEditorModel.WALL_SNAP, true)
	check(m.points()[ib][3] == 0, "a key step back does not snap it into the wall again")
	m.move_point(ib, 100.0, 0.0)
	m.move_point(ib, 100.0, 0.0)
	m.move_point(ia, 100.0, 4.0)
	check(near(m.points()[ia][1], 4.0), "the top of a wall does not snap")
	# a wall at a fractional x (older files) can still be moved up and down
	m = _editor_oval()
	m.move_point(0, 0.0, 9.0)
	m.heights = [[150.169602069447, 20.5, false, 0], [150.169602069447, 10.0, false, 1]]
	m.move_point(2, 151.0, 12.0)
	check(near(m.points()[2][1], 12.0) and HeightSpline.is_wall(m.points(), 1), "wall point at a fractional x moves")
	# a pit down to the ground in a banked curve: a gap too (no road, no
	# cut), vertical walls
	m = _editor_oval()
	m.move_point(0, 0.0, 9.0)
	m.add_point(270.0, 9.0)
	ib = m.add_point(280.0, 9.0)
	m.move_point(ib, 271.0, 1.0)
	m.add_point(285.0, 0.0)
	id = m.add_point(295.0, 9.0)
	m.move_point(id, 286.0, 9.0)
	p = TrackPath.new(m.to_def("t"))
	var cuts := 0
	var ground := 0
	walls = 0
	for j in p.n:
		if p.px[j] > 268.0 and p.px[j] < 290.0:
			cuts += p.cut[j]
			walls += p.step[j]
			ground += p.ground_floor[j]
	check(cuts == 0 and walls == 2 and ground >= 10, "ground pit in a curve: a gap with walls (%d cuts, %d walls, %d ground)" % [cuts, walls, ground])
	node = TrackNode.new().build(p)
	node.free()
	# pulled off a wall with a point close beside it: it stays a wall point
	m = _editor_oval()
	ia = m.add_point(100.0, 11.0)
	ib = m.add_point(110.0, 11.0)
	m.move_point(ib, 101.0, 4.0)
	m.add_point(102.0, 4.0)
	count = m.points().size()
	m.move_point(ib, 110.0, 4.0)
	check(m.points().size() == count, "pulling a wall point off next to a close point keeps every point")
	# dragging never removes a point: random drags around the walls
	m = TrackEditorModel.from_dict(back.to_dict("x"))
	count = m.points().size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lost := 0
	for t in 400:
		var kk := rng.randi_range(1, count - 2)
		var q: Array = m.points()[kk]
		m.move_point(kk, float(q[0]) + rng.randf_range(-12.0, 12.0), float(q[1]) + rng.randf_range(-8.0, 8.0), false, 8.0)
		if m.points().size() != count:
			lost += 1
			count = m.points().size()
	check(lost == 0, "no point lost while dragging (%d)" % lost)
	# a single wall down: ski jump; a pit floor on the ground is the ground
	m = _editor_oval()
	m.move_point(0, 0.0, 4.0)
	ia = m.add_point(100.0, 5.0)
	ib = m.add_point(110.0, 5.0)
	m.move_point(ib, 100.0, 0.0)
	ic = m.add_point(116.0, 0.0)
	id = m.add_point(130.0, 4.0)
	m.move_point(id, 116.5, 5.0)      # 84 deg over its neighbour: a wall up
	m.add_point(500.0, 9.0)
	var ie := m.add_point(520.0, 9.0)
	m.move_point(ie, 500.0, 5.0)
	p = TrackPath.new(m.to_def("t"))
	var gf := 0
	for j in p.n:
		gf += p.ground_floor[j]
	check(p.pits.size() == 1 and p.ramps.size() == 1, "pit and ski jump (%d, %d)" % [p.pits.size(), p.ramps.size()])
	check(gf >= 10, "pit floor on the ground (%d samples)" % gf)
	node = TrackNode.new().build(p)
	node.free()


func test_editor_deep_tunnel() -> void:
	# long oval, the back straight 100 m below the ground
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -400))
	for q in [TrackEditorModel.curve("R", 90, 100), TrackEditorModel.straight(100), TrackEditorModel.curve("R", 90, 100),
			TrackEditorModel.straight(800), TrackEditorModel.curve("R", 90, 100)]:
		m.place(m.group_for(q))
	m.place(m.closing_group(), true)
	check(m.closed, "deep oval closes")
	var k := 0
	for i in m.pieces.size():
		if m.pieces[i]["t"] == "S" and float(m.pieces[i]["l"]) >= 800.0:
			k = i
	var x := m.piece_x(k) + 400.0
	var i := m.add_point(x, -130.0)
	check(near(m.points()[i][1], -100.0), "clamped to -100 m")
	var p := TrackPath.new(m.to_def("t"))
	var low := INF
	var tunnel := 0
	for j in p.n:
		low = minf(low, p.center[j].y)
		tunnel += p.tunnel[j]
	check(near(low, -100.0, 0.5), "road down to -100 m (%.1f)" % low)
	check(tunnel > 300, "long covered tunnel (%d m)" % tunnel)
	check(m.problems(p).filter(func(o): return o["kind"] == "steep").is_empty(), "the way down is not too steep")
	var node := TrackNode.new().build(p)
	check(node.has_node("TunnelMesh"), "deep tunnel mesh")
	node.free()


func test_league_pits_vertical() -> void:
	for id in ["camel_back", "stone_hopper", "the_tower"]:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var walls := 0
		var steep := 0
		for i in p.n:
			walls += p.step[i]
			if p.pit_mask[i] == 1:
				steep += p.steep[i]
		check(walls >= 2 * p.pits.size() and steep == 0, "%s: pit walls vertical (%d walls, %d steep)" % [id, walls, steep])
		for pt in p.pits:
			var lip: int = pt[0]
			check(p.center[lip].y - p.center[(lip + 1) % p.n].y > 3.0, "%s: drop right after the lip" % id)


func test_road_stripes() -> void:
	for id in ["camel_back", "example/grand_tour", "stone_hopper"]:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var node := TrackNode.new().build(p)
		var ok_border := true
		var longest := 0.0
		var run := 0.0
		for i in p.n:
			var j := (i + 1) % p.n
			if p.piece_of[i] != p.piece_of[j] and node._stripe[i] == node._stripe[j]:
				ok_border = false
			run += p.delta_s(p.s_arr[i], p.s_arr[j])
			if node._stripe[i] != node._stripe[j]:
				longest = maxf(longest, run)
				run = 0.0
		check(ok_border, "%s: colour changes at every piece border (also at the start)" % id)
		check(longest <= TrackNode.STRIPE_MAX + 1.5, "%s: stripes at most %d m (%.1f)" % [id, TrackNode.STRIPE_MAX, longest])
		node.free()


## Road steeper than 70 deg is drawn black like a real wall.
func test_steep_road_black() -> void:
	var m := _editor_oval()
	m.heights = [[100.0, 6.0, true, 0], [104.0, 20.0, true, 0], [140.0, 20.0, false, 0]]    # 74 deg up
	m._tidy_heights()
	var p := TrackPath.new(m.to_def("t"))
	var node := TrackNode.new().build(p)
	var black := 0
	for i in range(p._index_at_x(100.0), p._index_at_x(104.0)):
		if node._road_color(i) == Palette.JUMP_WALL:
			black += 1
	check(black >= 3, "the 74 deg ramp is black (%d samples)" % black)
	check(node._road_color(p._index_at_x(120.0)) != Palette.JUMP_WALL and node._road_color(p._index_at_x(300.0)) != Palette.JUMP_WALL,
		"the flat road is not")
	node.free()
	# 63 deg: still road coloured
	m.heights = [[100.0, 6.0, true, 0], [107.0, 20.0, true, 0], [140.0, 20.0, false, 0]]
	m._tidy_heights()
	p = TrackPath.new(m.to_def("t"))
	node = TrackNode.new().build(p)
	black = 0
	for i in p.n:
		if node._road_color(i) == Palette.JUMP_WALL:
			black += 1
	check(black == 0, "63 deg: road (%d black)" % black)
	node.free()


## The upper point of a wall takes the lower (yellow) one along; the lower
## one only goes up and down, or off the wall - also when the upper one was
## the snapped one (a wall up).
func test_wall_point_roles() -> void:
	var m := _editor_oval()
	m.move_point(0, 0.0, 9.0)
	m.add_point(100.0, 6.0)
	var up := m.add_point(130.0, 30.0)
	m.move_point(up, 100.0, 20.0)
	var pts := m.points()
	check(HeightSpline.is_wall(pts, 1) and near(pts[1][1], 6.0) and near(pts[2][1], 20.0), "a wall up (%s)" % [pts])
	m.move_point(2, 110.0, 22.0)
	pts = m.points()
	check(near(pts[1][0], 110.0) and near(pts[2][0], 110.0) and near(pts[2][1], 22.0), "the upper point takes the yellow one along")
	m.move_point(1, 113.0, 8.0)
	pts = m.points()
	check(near(pts[1][0], 110.0) and near(pts[2][0], 110.0) and near(pts[1][1], 8.0), "the yellow point: only up and down")
	m.move_point(1, 110.0, 40.0)
	check(near(m.points()[1][1], 21.0), "at least 1 m below the upper one")
	m.move_point(2, 110.0, 5.0)
	check(near(m.points()[2][1], 22.0), "the upper one at least 1 m above the yellow one")
	m.move_point(1, 100.0, 8.0)
	pts = m.points()
	check(near(pts[1][0], 100.0) and near(pts[2][0], 110.0) and near(pts[2][1], 22.0) and int(pts[1][3]) == 0 and int(pts[2][3]) == 0
		and not HeightSpline.is_wall(pts, 1), "the yellow one pulled off: the upper one stays, no wall (%s)" % [pts])
	# a low wall: the ground snap does not lift the yellow point over the top
	m = _editor_oval()
	m.move_point(0, 0.0, 9.0)
	m.add_point(100.0, 4.0)
	var lw := m.add_point(110.0, 4.0)
	m.move_point(lw, 100.0, 0.0)
	m.move_point(lw, 100.0, 3.0)
	check(near(m.points()[lw][1], 0.0), "under a 4 m top: the yellow point stays on the ground (%s)" % [m.points()[lw]])


## A hole between a black drop and a black rise (steeper than 70 deg): one
## jump - the crane puts the car down JUMP_RUNUP before the drop (the
## take-off), never in the hole or on a wall, however wide the hole is.
func test_crane_before_black_walls() -> void:
	for wide in [false, true]:
		var x_up := 540.0 if wide else 340.0
		var m := _editor_oval()
		m.move_point(0, 0.0, 20.0)
		m.heights = [[300.0, 20.0, true, 0], [304.0, 5.0, true, 0], [x_up, 5.0, true, 0], [x_up + 4.0, 20.0, true, 0]]
		m._tidy_heights()
		var p := TrackPath.new(m.to_def("t"))
		var walls := p.wall_jumps()
		check(walls.size() == 1, "drop and rise: one jump (%s)" % [walls])
		var s_drop := p.s_arr[p._index_at_x(300.0)]
		var ok := true
		for x in [290.0, 302.0, 320.0, x_up - 10.0, x_up + 2.0]:
			var rs := p.recovery_s(p.s_arr[p._index_at_x(x)])
			ok = ok and fposmod(s_drop - rs, p.total_length) >= TrackPath.JUMP_RUNUP - 0.5 and not p.wall_steep(p.index_at_s(rs))
		check(ok, "off before / in the %s hole: put down 200 m before the drop" % ("wide" if wide else "narrow"))
		var after := p.s_arr[p._index_at_x(x_up + 60.0)]
		check(near(p.recovery_s(after), after, 0.5), "after the rise: right there")


## Jump assist: only in the last 50 m before a take-off; the front wheels the
## way the road goes, then (within 1 deg) straight as long as it is held.
func test_jump_align() -> void:
	var m := _editor_oval()
	m.move_point(0, 0.0, 20.0)
	m.heights = [[300.0, 20.0, true, 0], [304.0, 5.0, true, 0], [340.0, 5.0, true, 0], [344.0, 20.0, true, 0]]
	m._tidy_heights()
	var p := TrackPath.new(m.to_def("t"))
	var ja := JumpAlign.new(p)
	var s_off := p.s_arr[p._index_at_x(300.0)]
	check(ja.in_zone(s_off - 30.0) and not ja.in_zone(s_off - 60.0) and not ja.in_zone(s_off + 5.0), "zone: the last 50 m before the take-off")
	var road := Vector3(0, 0, -1)
	var car_fwd := road.rotated(Vector3.UP, deg_to_rad(-20.0))      # turned 20 deg to the right
	var lock := deg_to_rad(32.0)
	var drive := {"steer": 0.7, "throttle": 1.0, "brake": 0.0, "boost": false, "direct": false}
	check(ja.apply(drive, true, s_off - 60.0, car_fwd, road, lock)["steer"] == 0.7 and ja.mode == "", "outside the zone: no effect")
	check(ja.apply(drive, false, s_off - 30.0, car_fwd, road, lock)["steer"] == 0.7, "not held: no effect")
	var out := ja.apply(drive, true, s_off - 30.0, car_fwd, road, lock)
	check(ja.mode == "align" and near(out["steer"], -20.0 / 32.0, 0.01) and out["direct"] and out["throttle"] == 1.0,
		"turned right: wheels 20 deg to the left, the road's way (%.3f)" % out["steer"])
	out = ja.apply(drive, true, s_off - 25.0, road.rotated(Vector3.UP, deg_to_rad(0.5)), road, lock)
	check(ja.mode == "straight" and out["steer"] == 0.0, "within 1 deg: straight")
	out = ja.apply(drive, true, s_off - 20.0, car_fwd, road, lock)
	check(ja.mode == "straight" and out["steer"] == 0.0, "held: stays straight")
	ja.apply(drive, false, s_off - 15.0, car_fwd, road, lock)
	out = ja.apply(drive, true, s_off - 10.0, car_fwd, road, lock)
	check(ja.mode == "align", "pressed again: aligns again")


## Parachute: a 900 kg car (a point mass here) fired off at 25 m/s; the
## canopy needs its 50 m through the air, then the car sinks at about
## 6.4 m/s; a slack line pulls nothing, a cut one neither.
func test_parachute() -> void:
	var m := 900.0
	var dt := 1.0 / 120.0
	var car_pos := Vector3(0, 200, 0)
	var car_vel := Vector3(0, 0, -25.0)
	var ps := ParachuteSim.new(car_pos, car_vel)
	check(ps.step(dt, car_pos, car_vel) == Vector3.ZERO, "fired: the line is slack")
	var pull_at_10 := -1.0
	var max_pull := 0.0
	var t := 0.0
	var stable := true
	while t < 30.0:
		var f := ps.step(dt, car_pos, car_vel)
		car_vel += (f / m + Vector3.DOWN * 9.81) * dt
		car_pos += car_vel * dt
		t += dt
		max_pull = maxf(max_pull, f.length())
		if pull_at_10 < 0.0 and ps.dist >= 10.0:
			pull_at_10 = f.length()
		stable = stable and is_finite(car_vel.length()) and car_vel.length() < 200.0
	check(stable, "the simulation stays stable")
	check(pull_at_10 < 0.2 * m * 9.81, "after 10 m hardly any pull (%.0f N)" % pull_at_10)
	check(ps.opening() == 1.0, "fully open after 50 m")
	check(near(-car_vel.y, ParachuteSim.terminal_speed(m), 0.3) and -car_vel.y < 7.0,
		"sinks at %.2f m/s (%.2f expected), below the landing damage" % [-car_vel.y, ParachuteSim.terminal_speed(m)])
	check(Vector2(car_vel.x, car_vel.z).length() < 1.0, "the forward speed is gone (%.2f)" % Vector2(car_vel.x, car_vel.z).length())
	check(max_pull < 8.0 * m * 9.81, "opening shock below 8 g (%.1f g)" % (max_pull / (m * 9.81)))
	ps.cut = true
	check(ps.step(dt, car_pos, car_vel) == Vector3.ZERO, "cut: no pull")
	# when the AI fires it: a drop that would land too hard (9.5 m/s)
	check(not ParachuteSim.needed(3.0, 0.0, 9.5), "AI: 3 m drop - no parachute")
	check(ParachuteSim.needed(20.0, 0.0, 9.5), "AI: 20 m drop - parachute")
	check(ParachuteSim.needed(2.0, -10.0, 9.5), "AI: already falling fast - parachute")
	check(ParachuteSim.needed(4.0, 6.0, 9.5), "AI: still flying up, then 4 m down - parachute")


## Road down on the ground: the ground is left open under it (no flicker);
## between two wall feet on the ground (a pit, also a wide one) the ground
## is the floor and no road is drawn.
func test_road_on_ground() -> void:
	# a wall down to the ground and, 150 m on, a wall up from the ground
	var m := _editor_oval()
	m.move_point(0, 0.0, 20.0)
	m.heights = [[100.0, 20.0, false, 0], [100.0, 0.0, false, 1], [250.0, 0.0, false, -1], [250.0, 20.0, false, 0]]
	m._tidy_heights()
	var p := TrackPath.new(m.to_def("t"))
	var i := p._index_at_x(170.0)
	check(p.ground_floor[i] == 1, "between two wall feet on the ground (150 m apart): the ground")
	# the far wall going up from 2 m: road on the ground, the ground open under it
	m.heights = [[100.0, 20.0, false, 0], [100.0, 0.0, false, 1], [200.0, 0.0, true, 0], [250.0, 2.0, false, -1], [250.0, 20.0, false, 0]]
	m._tidy_heights()
	p = TrackPath.new(m.to_def("t"))
	i = p._index_at_x(150.0)
	check(p.ground_floor[i] == 0 and p.ground_road[i] == 1 and p.cut[i] == 0, "road on the ground: drawn, the ground open")
	var c := Vector2(p.center[i].x, p.center[i].z)
	var inside := false
	for h in p.ground_holes():
		inside = inside or Geometry2D.is_point_in_polygon(c, h)
	check(inside, "a hole in the ground under it")
	check(p.ground_road[p._index_at_x(300.0)] == 0, "road up high: no hole")


## Banking held on into a straight: full up to the point, then the usual
## run-out; on the straight before a curve the same the other way; it goes
## along when the lap is reversed.
func test_bank_hold() -> void:
	var m := _editor_oval()
	var bank_at := func(path: TrackPath, x: float) -> float:
		return rad_to_deg(asin(clampf(-path.right[path._index_at_x(x)].y, -1.0, 1.0)))
	var x4 := m.piece_x(4)          # the long straight after the second curve (banked 30 deg)
	var before: float = bank_at.call(TrackPath.new(m.to_def("t")), x4 + 25.0)
	check(m.add_hold(x4 + 30.0) == [4, "out"] and near(float(m.pieces[4]["bank_out"]), 30.0), "hold point after the curve")
	var p := TrackPath.new(m.to_def("t"))
	check(absf(absf(bank_at.call(p, x4 + 25.0)) - 30.0) < 0.5 and absf(before) < 20.0,
		"full banking up to the point (%.1f, was %.1f)" % [bank_at.call(p, x4 + 25.0), before])
	check(absf(absf(bank_at.call(p, x4 + 50.0)) - 15.0) < 2.0, "half way down 20 m after it (%.1f)" % bank_at.call(p, x4 + 50.0))
	check(absf(bank_at.call(p, x4 + 75.0)) < 0.5, "flat 40 m after it")
	check(m.add_hold(x4 + 240.0) == [4, "in"] and near(float(m.pieces[4]["bank_in"]), 10.0), "near the curve after it: before that one")
	p = TrackPath.new(m.to_def("t"))
	check(absf(absf(bank_at.call(p, x4 + 242.0)) - 30.0) < 0.5, "full banking from the point on, before the curve")
	m.move_hold(4, "out", x4 + 60.0)
	check(near(float(m.pieces[4]["bank_out"]), 60.0) and near(m.hold_x(4, "out"), x4 + 60.0), "moved")
	check(m.hold_marks().size() == 2, "two points shown")
	check(m.delete_hold(4, "in") and not m.pieces[4].has("bank_in") and m.undo() and m.pieces[4].has("bank_in"), "deleted, Esc: back")
	# reversed: the hold after the curve is one before it now
	var n := m.pieces.size()
	m.reverse()
	var r: Dictionary = m.pieces[n - 1 - 4]
	check(near(float(r.get("bank_in", -1.0)), 60.0) and near(float(r.get("bank_out", -1.0)), 10.0), "reversed: out and in swapped (%s)" % [r])
	check(_closes(m), "the reversed lap closes")


## Crane drives: silent while standing, heard while the chain or the trolley
## runs; the tone climbs with the speed without a limit (Shepard-Risset).
func test_crane_motor_sound() -> void:
	var rms := func(x: PackedFloat32Array) -> float:
		var e := 0.0
		for v in x:
			e += v * v
		return sqrt(e / maxf(x.size(), 1))
	var m := CraneMotorSynth.new()
	check(rms.call(m.generate(1600)) < 1e-6, "standing: silent")
	m.hoist = 1.0
	m.generate(1600)
	var slow := m.generate(1600)
	m.hoist = 20.0
	m.generate(1600)
	var fast := m.generate(1600)
	check(rms.call(slow) > 0.02 and rms.call(fast) > rms.call(slow), "chain running: heard, louder when faster (%.3f, %.3f)" % [rms.call(slow), rms.call(fast)])
	check(CraneMotorSynth.pitch_of(CraneMotorSynth.HOIST, 200.0) > CraneMotorSynth.pitch_of(CraneMotorSynth.HOIST, 20.0) + 3.0,
		"the tone climbs on without a limit")
	# Shepard stack: the loudness of the partials is the same whatever the pitch
	var sum_at := func(p: float) -> float:
		var e := 0.0
		for k in range(-10, 10):
			e += CraneMotorSynth.bell(p - k)
		return e
	check(absf(sum_at.call(0.1) - sum_at.call(0.6)) < 1e-4 and absf(sum_at.call(3.3) - sum_at.call(0.3)) < 1e-4, "endless glissando: even loudness")
	m.hoist = 0.0
	m.trolley = 1.5
	m.generate(1600)
	check(rms.call(m.generate(1600)) > 0.02, "trolley running: heard")
	m.muted = true
	m.generate(1600)
	check(rms.call(m.generate(1600)) < 1e-6, "muted: silent")
	m.free()


## The engine sound: off until started, the starter turns it over, then it
## runs; stopped it dies away.
func test_engine_start_stop() -> void:
	var rms := func(x: PackedVector2Array) -> float:
		var e := 0.0
		for v in x:
			e += v.x * v.x
		return sqrt(e / maxf(x.size(), 1))
	var e := EngineSynth.new()
	e.tables = V8Tables.new([800.0, 2000.0, 5000.0], 0.1)
	e.tables.render_all()
	e.rpm = 2500.0
	e.load = 0.5
	check(rms.call(e.generate(3200)) < 1e-6, "not started: silent")
	e.running = true
	e.generate(3200)
	var crank: float = rms.call(e.generate(3200))
	for i in 8:
		e.generate(3200)
	var run: float = rms.call(e.generate(3200))
	check(crank > 0.01 and run > crank, "starter heard, then the engine runs (%.3f, %.3f)" % [crank, run])
	# the revs sweep through the loops without a click
	var last := e.generate(64)[63]
	var jump := 0.0
	var inside := 0.0
	for i in 200:
		e.rpm = 900.0 + 25.0 * i
		var x := e.generate(320)
		jump = maxf(jump, last.distance_to(x[0]))
		for k in range(1, 320):
			inside = maxf(inside, x[k].distance_to(x[k - 1]))
		last = x[319]
	check(jump <= inside, "no click between blocks (%.3f, within %.3f)" % [jump, inside])
	e.running = false
	for i in 30:
		e.generate(3200)
	check(rms.call(e.generate(3200)) < run * 0.05, "stopped: died away")
	e.free()


## No clicks from the simulation itself (a valve ringing at the sample rate
## once gave jumps of 0.8): off full load the sound moves in small steps.
func test_v8_clean() -> void:
	for c: Array in [[1000.0, 0.12, 0.1], [3000.0, 0.0, 0.2], [3000.0, 0.4, 0.35], [6000.0, 1.0, 0.6]]:
		var m := V8Model.new(11)
		m.render(8000, c[0], c[0], c[1], c[1])
		var x := m.render(16000, c[0], c[0], c[1], c[1])
		var jump := 0.0
		var peak := 0.0
		for i in range(1, x.size()):
			jump = maxf(jump, absf(x[i].x - x[i - 1].x))
			peak = maxf(peak, absf(x[i].x))
		check(jump < c[2] and peak < 0.8, "%d rpm, load %.1f: largest step %.2f, peak %.2f" % [c[0], c[1], jump, peak])
	# a bang on the overrun is a soft-edged puff, not a click
	var m := V8Model.new(5)
	m.pop(0, 25000.0)
	var x := m.render(2048, 0.0, 0.0, 0.0, 0.0)
	var jump := 0.0
	var peak := 0.0
	for i in range(1, x.size()):
		jump = maxf(jump, absf(x[i].x - x[i - 1].x))
		peak = maxf(peak, absf(x[i].x))
	check(peak > 0.05 and jump < peak * 0.25, "pop: peak %.2f, largest step %.3f" % [peak, jump])


## The loops close without a seam: the step over the end is as small as
## the steps around it.
func test_v8_loops() -> void:
	var t := V8Tables.new([1000.0, 4000.0], 0.1)
	t.render_all()
	for x in t.loops:
		var n := x.size()
		var big := 0.0
		for k in range(1, 400):
			big = maxf(big, x[k].distance_to(x[k - 1]))
			big = maxf(big, x[n - 1 - k].distance_to(x[n - 2 - k]))
		check(x[n - 1] == x[0] and x[n - 2].distance_to(x[0]) <= big, "loop closes")
	var again := V8Tables.new([1000.0, 4000.0], 0.1)
	check(again._from_bytes(t._to_bytes()) and again.loops[1][50].distance_to(t.loops[1][50]) < 1e-3, "cache round trip")
	check(not again._from_bytes(PackedByteArray([1, 2])), "broken cache refused")


## Wheel torque as a share of what the best gear gives at v (m/s).
func _drive_share(d: Drivetrain, v: float) -> float:
	var wheels := Drivetrain.wheel_rpm(v / CarModel.WHEEL_R[2]) * d._final
	var best := 0.0
	for g: float in Drivetrain.GEARS:
		if wheels * g <= Drivetrain.SHIFT_RPM or g == 1.0:
			best = maxf(best, Drivetrain.torque(wheels * g) * g)
	return d.push * Drivetrain.GEARS[d.gear] / best


## Force at the wheels = engine torque x ratio / radius; the top speed on the
## flat, where it meets drag and rolling resistance, is reached in top gear.
func test_wheel_force() -> void:
	var r: float = CarModel.WHEEL_R[2]
	var tops := [[CarTuning.standard(), 43.17, 58.11]]
	for c in tops:
		var t: CarTuning = c[0]
		for boost in 2:
			var best_gear := 0
			var top := 0.0
			for g in Drivetrain.GEARS.size():
				var ratio: float = Drivetrain.GEARS[g] * t.final_drive
				var v := 1.0
				while true:
					var rpm := Drivetrain.wheel_rpm(v / r) * ratio
					var f := t.engine_torque * (t.boost_factor if boost else 1.0) * Drivetrain.torque(rpm) * ratio / r
					if rpm > Drivetrain.LIMIT or f < t.drag * v * v + 100.0 * v:
						break
					v += 0.01
				if v > top:
					top = v
					best_gear = g
			check(near(top, c[1 + boost], 0.1) and best_gear == 3, "top speed %.1f km/h in gear %d" % [top * 3.6, best_gear + 1])
	# same throttle, same revs: the gears multiply the torque
	var d := Drivetrain.new(5.0)
	var forces := []
	for g in Drivetrain.GEARS.size():
		d.mode = Drivetrain.Mode.MANUAL
		d.gear = g
		for i in 120:
			d.update(1.0 / 120.0, 4000.0 / d.ratio() * TAU / 60.0, 0.5, 0.0, true)
		forces.append(d.push * d.ratio())
		check(near(d.push, 0.5 * Drivetrain.torque(4000.0), 0.01), "half throttle: half the torque")
	check(near(forces[0] / forces[3], Drivetrain.GEARS[0], 0.02), "first pulls %.2f times as hard as fourth" % (forces[0] / forces[3]))


## The automatic: revs out at full throttle, cuts the drive while shifting,
## shifts down for more throttle, saves revs when little is asked.
func test_drivetrain() -> void:
	var dt := 1.0 / 120.0
	var r: float = CarModel.WHEEL_R[2]
	var at := func(d: Drivetrain, v: float, throttle: float, seconds: float, brake := 0.0) -> void:
		for i in int(seconds / dt):
			d.update(dt, v / r, throttle, brake, true)
	var d := Drivetrain.new(CarTuning.new().final_drive)
	at.call(d, 0.0, 0.0, 1.0)
	check(near(d.rpm, Drivetrain.IDLE, 1.0) and d.gear == 0, "standing: idle in first")
	# flat out up to top speed
	var shifts := 0
	var gear := 0
	var top := 0.0
	var no_drive := 0
	var weakest := 1.0
	for i in 1200:
		d.update(dt, 60.0 * i / 1200.0 / r, 1.0, 0.0, true)
		top = maxf(top, d.rpm)
		if d.gear != gear:
			shifts += 1
			check(Drivetrain.wheel_rpm(60.0 * i / 1200.0 / r) * d._final * Drivetrain.GEARS[gear] > 6450.0, "gear %d revved out" % (gear + 1))
			check(d.gear == gear + 1 and d.push == 0.0 and d.load == 0.0, "one gear up, drive interrupted")
		gear = d.gear
		if d.push == 0.0:
			no_drive += 1
		elif d._since_shift > 0.3:
			weakest = minf(weakest, d.load)
	check(shifts == 3 and top < Drivetrain.LIMIT, "flat out: three shifts, up to %d rpm" % top)
	check(absf(no_drive * dt - 3.0 * Drivetrain.SHIFT_TIME) < 0.05, "no drive for %.2f s in all" % (no_drive * dt))
	check(weakest > 0.95, "between the shifts full throttle (%.2f)" % weakest)
	# cruising with little throttle: tall gear; flooring it: kickdown
	d = Drivetrain.new(CarTuning.new().final_drive)
	at.call(d, 25.0, 0.2, 6.0)
	var cruise := d.gear
	var revs := d.rpm
	check(cruise == 3 and near(_drive_share(d, 25.0), 0.2, 0.02), "cruising in top gear at %d rpm" % revs)
	d.hold = true
	at.call(d, 25.0, 1.0, 0.2)
	check(d.gear == cruise and d.push > 0.0, "boosting at the limit of grip: no kickdown")
	d.hold = false
	d.update(dt, 25.0 / r, 0.0, 0.0, true)
	check(d.gear == cruise, "no kickdown as the foot comes off")
	d.update(dt, 25.0 / r, 1.0, 0.0, true)
	check(d.gear < cruise and d.push == 0.0, "floored: kickdown to gear %d" % (d.gear + 1))
	at.call(d, 25.0, 1.0, 0.5)
	check(d.rpm > revs * 1.4 and _drive_share(d, 25.0) > 0.8, "more revs (%d), more drive (%.2f)" % [d.rpm, _drive_share(d, 25.0)])
	var kicked := d.gear
	at.call(d, 25.0, 0.2, 0.3)
	check(d.gear == kicked, "lifting briefly keeps the gear")
	at.call(d, 25.0, 0.2, 5.0)
	check(d.gear == cruise, "then shifts up again")
	# braking to a stop: down through the gears
	for i in 600:
		d.update(dt, 25.0 * (1.0 - i / 600.0) / r, 0.0, 1.0, true)
	check(d.gear == 0, "stopped in first")
	# held at any speed and throttle it settles in one gear
	for throttle: float in [0.0, 0.3, 0.5, 0.8, 1.0]:
		for v in range(2, 63, 3):
			at.call(d, v, throttle, 5.0)
			gear = d.gear
			var same := true
			for i in 480:
				d.update(dt, v / r, throttle, 0.0, true)
				same = same and d.gear == gear
			check(same and d.rpm >= Drivetrain.IDLE - 0.1 and d.rpm < Drivetrain.LIMIT, "no hunting at %d m/s, throttle %.1f" % [v, throttle])
			var drive := _drive_share(d, v)
			check(drive >= throttle * 0.85, "enough power at %d m/s, throttle %.1f: %.2f" % [v, throttle, drive])
	# in the air: up to the limiter, which cuts the ignition; closed: down again
	var cuts := 0
	for i in 240:
		d.update(dt, 100.0, 1.0, 0.0, false)
		if d.load == 0.0:
			cuts += 1
	check(d.rpm > 6300.0 and cuts > 5 and d.push == 0.0, "air: at the limiter")
	for i in 360:
		d.update(dt, 100.0, 0.0, 0.0, false)
	check(near(d.rpm, Drivetrain.IDLE, 1.0), "throttle closed: back to idle")


## Paddles: one gear each pull, the drive is cut meanwhile, no overrevving;
## the gearbox does nothing by itself.
func test_manual_gears() -> void:
	var dt := 1.0 / 120.0
	var r: float = CarModel.WHEEL_R[2]
	var d := Drivetrain.new(CarTuning.new().final_drive)
	d.mode = Drivetrain.Mode.MANUAL
	var run := func(d: Drivetrain, v: float, throttle: float, seconds: float) -> void:
		for i in int(seconds / dt):
			d.update(dt, v / r, throttle, 0.0, true)
	run.call(d, 15.0, 1.0, 3.0)
	check(d.gear == 0 and d.load == 1.0 and d.push > 0.5, "stays in first")
	d.paddle_up = true
	d.update(dt, 15.0 / r, 1.0, 0.0, true)
	check(d.gear == 1 and d.push == 0.0, "paddle: second, drive cut")
	run.call(d, 15.0, 1.0, 1.0)
	check(d.gear == 1 and d.push > 0.5, "holding the paddle shifts only once")
	for k in 2:      # two quick pulls
		d.paddle_up = false
		d.update(dt, 15.0 / r, 1.0, 0.0, true)
		d.paddle_up = true
		d.update(dt, 15.0 / r, 1.0, 0.0, true)
	run.call(d, 15.0, 1.0, 1.0)
	check(d.gear == 3 and _drive_share(d, 15.0) < 0.6, "two pulls: fourth, weak at low revs (%.2f)" % _drive_share(d, 15.0))
	d.paddle_up = false
	run.call(d, 60.0, 0.0, 1.0)
	for k in 3:
		d.paddle_down = true
		run.call(d, 60.0, 0.0, 0.3)
		d.paddle_down = false
		run.call(d, 60.0, 0.0, 0.3)
	check(d.refused > 0 and 60.0 / r * 60.0 / TAU * d._final * Drivetrain.GEARS[d.gear] <= Drivetrain.LIMIT, "no gear that overrevs (gear %d)" % (d.gear + 1))
	# first gear flat out: the limiter cuts the drive
	d = Drivetrain.new(CarTuning.new().final_drive)
	d.mode = Drivetrain.Mode.MANUAL
	run.call(d, 30.0, 1.0, 1.0)
	var sum := 0.0
	for i in 120:
		d.update(dt, 30.0 / r, 1.0, 0.0, true)
		sum += d.push
	check(sum / 120.0 < 0.3, "at the limiter hardly any drive (%.2f)" % (sum / 120.0))
	# standing in fourth: far weaker than in first
	check(d.share(3, 0.0) < 0.4 and d.share(0, 0.0) == 1.0, "setting off in fourth is weak")


## Clutch pedal: gears go in only with it down; open no drive, slipping it
## carries part of it; let out with revs it pushes, then runs solid.
func test_clutch() -> void:
	var dt := 1.0 / 120.0
	var r: float = CarModel.WHEEL_R[2]
	var d := Drivetrain.new(CarTuning.new().final_drive)
	d.mode = Drivetrain.Mode.CLUTCH
	var run := func(d: Drivetrain, v: float, throttle: float, seconds: float) -> void:
		for i in int(seconds / dt):
			d.update(dt, v / r, throttle, 0.0, true)
	run.call(d, 15.0, 0.6, 2.0)
	check(near(d.push, 0.6 * Drivetrain.torque(d.rpm), 0.02), "clutch closed: all of the torque (%.2f)" % d.push)
	d.paddle_up = true
	run.call(d, 15.0, 0.6, 0.1)
	check(d.gear == 0 and d.refused == 1, "clutch not down: gear refused")
	d.paddle_up = false
	d.clutch = 1.0
	run.call(d, 15.0, 0.6, 0.1)
	check(d.push == 0.0, "clutch down: no drive")
	d.paddle_up = true
	run.call(d, 15.0, 0.0, 0.1)
	d.paddle_up = false
	check(d.gear == 1, "now it goes in")
	d.clutch = 0.0
	run.call(d, 15.0, 0.6, 1.0)
	var want := Drivetrain.wheel_rpm(15.0 / r) * d._final * Drivetrain.GEARS[1]
	check(near(d.rpm, want, 2.0), "closed again: engine turns with the wheels")
	# standing start: revs, then the clutch let out slipping beats just opening up
	d = Drivetrain.new(CarTuning.new().final_drive)
	d.mode = Drivetrain.Mode.CLUTCH
	run.call(d, 0.0, 1.0, 0.5)
	var lugging := d.push
	d.clutch = 1.0
	run.call(d, 0.0, 1.0, 1.0)
	check(d.rpm > 5000.0, "clutch down: revs freely")
	d.clutch = 0.5
	d.update(dt, 0.0, 1.0, 0.0, true)
	var slipping := d.push
	check(lugging < 0.6 and slipping > lugging, "start: slipping %.2f, lugging %.2f" % [slipping, lugging])
	# too high a gear speed for the engine: closing the clutch brakes first
	d = Drivetrain.new(CarTuning.new().final_drive)
	d.mode = Drivetrain.Mode.CLUTCH
	d.clutch = 1.0
	run.call(d, 15.0, 0.0, 2.0)
	d.clutch = 0.0
	d.update(dt, 15.0 / r, 0.0, 0.0, true)
	check(d.push < 0.0, "engine at idle: pulled up by the car")
	run.call(d, 15.0, 0.0, 1.0)
	check(near(d.push, 0.0), "then solid")


## Amplitude of one frequency in a mono signal.
func _tone_level(x: PackedFloat32Array, hz: float, rate: float) -> float:
	var re := 0.0
	var im := 0.0
	for i in x.size():
		var w := 0.5 - 0.5 * cos(TAU * i / x.size())
		re += x[i] * w * cos(TAU * hz * i / rate)
		im += x[i] * w * sin(TAU * hz * i / rate)
	return 2.0 * sqrt(re * re + im * im) / x.size()


func _v8_mono(rpm: float, load: float, seconds: float) -> PackedFloat32Array:
	var m := V8Model.new(1)
	m.render(int(V8Model.RATE * 0.3), rpm, rpm, load, load)
	var out := PackedFloat32Array()
	for v in m.render(int(V8Model.RATE * seconds), rpm, rpm, load, load):
		out.append(v.x + v.y)
	return out


## Cross-plane V8: a cylinder every 90 deg, uneven within each bank; the
## firing frequency (rpm / 15) stands out of the sound.
func test_v8_firing() -> void:
	for bank in 2:
		var gaps := V8Model.bank_gaps(bank)
		var sorted := gaps.duplicate()
		sorted.sort()
		check(sorted == [90, 180, 180, 270], "bank %d fires unevenly: %s" % [bank, gaps])
	for rpm: float in [1500.0, 3000.0, 6000.0]:
		var x := _v8_mono(rpm, 1.0, 0.5)
		var f := V8Model.firing_hz(rpm)
		check(near(f, rpm / 15.0), "firing frequency")
		var at := _tone_level(x, f, V8Model.RATE)
		check(at > 3.0 * _tone_level(x, f * 1.06, V8Model.RATE), "%d rpm: %d Hz stands out" % [rpm, f])


## An open stub rings as a quarter-wave pipe (closed valve, open mouth).
func test_v8_pipe() -> void:
	var m := V8Model.new(1)
	m.render(64, 0.0, 0.0, 1.0, 1.0)
	m.pop(0, 20000.0)
	var x := PackedFloat32Array()
	for v in m.render(4096, 0.0, 0.0, 1.0, 1.0):
		x.append(v.x + v.y)
	var best := 0.0
	var best_hz := 0.0
	for k in 60:
		var hz := 200.0 + 20.0 * k
		var a := _tone_level(x.slice(0, 1024), hz, V8Model.RATE)
		if a > best:
			best = a
			best_hz = hz
	var want := V8Model.pipe_hz(1.0)
	check(absf(best_hz / want - 1.0) < 0.15, "pipe rings at %d Hz (quarter wave %d Hz)" % [best_hz, want])


## More throttle: louder; every state stays finite and inside its range.
func test_v8_load() -> void:
	var last := 0.0
	for load: float in [0.0, 0.5, 1.0]:
		var e := 0.0
		var peak := 0.0
		var x := _v8_mono(4000.0, load, 0.3)
		for v in x:
			e += v * v
			peak = maxf(peak, absf(v))
		var r := sqrt(e / x.size())
		check(r > last and is_finite(r), "load %.1f: rms %.3f" % [load, r])
		check(peak <= 2.0, "no overflow")
		last = r


## Wind: dipole flow noise, power ~ v^6 (+18 dB per doubled speed), its
## frequencies ~ v (Strouhal); silent standing still.
func test_wind_noise() -> void:
	var rms := func(x: PackedFloat32Array) -> float:
		var e := 0.0
		for v in x:
			e += v * v
		return sqrt(e / maxf(x.size(), 1))
	check(near(WindSynth.level(40.0) / WindSynth.level(20.0), 8.0), "amplitude ~ v^3")
	check(near(WindSynth.shedding_hz(40.0, 0.03), 2.0 * WindSynth.shedding_hz(20.0, 0.03)), "tones ~ v")
	var w := WindSynth.new()
	check(rms.call(w.generate(2205)) == 0.0, "standing: silent")
	var at := func(v: float) -> float:
		w.speed = v
		w.generate(22050)
		return rms.call(w.generate(22050))
	var r20: float = at.call(20.0)
	var r40: float = at.call(40.0)
	var db := 20.0 * log(r40 / r20) / log(10.0)
	check(db > 14.0 and db < 22.0, "doubled speed: about +18 dB (%.1f dB)" % db)
	w.free()


## Advisory speed signs: 150 m before the first jump of a combination, the
## AI's take-off speed rounded to 10 km/h / 5 mph; every figure drawn.
func test_speed_signs() -> void:
	var p := TrackPath.new(TrackLibrary.get_def("the_tower"))
	var sp := SpeedSigns.spots(p)
	check(sp.size() == 1, "the tower: one sign (%d)" % sp.size())
	var g: Array = AiProfile.jumps(p)[0]
	check(sp.size() == 1 and absf(p.delta_s(p.s_arr[g[0]], p.s_arr[sp[0][0]]) + SpeedSigns.SIGN_DIST) < 2.0, "150 m before the take-off")
	check(SpeedSigns.shown(32.8, true) == 120 and SpeedSigns.shown(32.8, false) == 75, "rounded: 120 km/h, 75 mph")
	var m := TrackPath.new(TrackLibrary.get_def("mega_ramp"))
	check(SpeedSigns.spots(m).size() == AiProfile.jumps(m).size() - 1, "mega ramp: the pit right after the first has none")
	var ok := true
	for d in 10:
		ok = ok and not SpeedSigns.figure_lines(d).is_empty()
	check(ok, "figures 0-9")
	var kit := MeshKit.new()
	SpeedSigns.plate(kit, Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK, 120)
	check(kit.verts.size() > 300, "plate built")
	check(kit.colors.has(SpeedSigns.BLUE) and not kit.colors.has(SpeedSigns.US_YELLOW), "km/h: Zeichen 380, blue")
	var us := MeshKit.new()
	SpeedSigns.plate(us, Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK, 75, null, true)
	check(us.colors.has(SpeedSigns.US_YELLOW) and us.colors.has(SpeedSigns.US_BLACK) and not us.colors.has(SpeedSigns.BLUE), "mph: the US plaque, yellow and black")
	check(us.verts.size() > kit.verts.size() * 0.8, "mph: figures and MPH drawn (%d vertices)" % us.verts.size())
	for ch in "MPH":
		check(not SpeedSigns.letter_lines(ch).is_empty(), "letter %s" % ch)


## Tyre squeal: friction-induced vibration per wheel - silent while
## gripping, heard when a loaded wheel slides; friction falls with the
## sliding speed (Stribeck), which lets the mode swing up by itself.
func test_tyre_squeal() -> void:
	var rms := func(x: PackedFloat32Array) -> float:
		var e := 0.0
		for v in x:
			e += v * v
		return sqrt(e / maxf(x.size(), 1))
	var q := TyreSquealSynth.new()
	q.load = PackedFloat32Array([2200, 2200, 2200, 2200])
	check(rms.call(q.generate(2205)) == 0.0, "gripping: silent")
	q.slide = PackedFloat32Array([1.5, 0, 0, 0])
	q.generate(2205)
	check(rms.call(q.generate(2205)) > 0.01, "one wheel sliding: squeals")
	q.load = PackedFloat32Array([0, 0, 0, 0])
	q.generate(2205)
	check(rms.call(q.generate(2205)) < 1e-6, "in the air: silent")
	check(TyreSquealSynth.mu(0.0) > TyreSquealSynth.mu(1.0) and TyreSquealSynth.mu(1.0) > TyreSquealSynth.mu(5.0), "friction falls with the sliding speed")
	q.free()
	# a sudden drop of the sliding speed (one physics frame) gives no burst
	# far above the squeal (it was clipped: crackling)
	var r := TyreSquealSynth.new()
	r.load = PackedFloat32Array([0, 0, 2200, 0])
	r.slide = PackedFloat32Array([0, 0, 8.0, 0])
	for k in 60:
		r.generate(367)
	r.slide = PackedFloat32Array([0, 0, 1.0, 0])
	var peak := 0.0
	for k in 6:
		for v in r.generate(367):
			peak = maxf(peak, absf(v))
	check(peak < 0.6, "slide 8 -> 1 m/s at once: no burst (peak %.2f)" % peak)
	r.free()


func test_custom_track_delete() -> void:
	var id := TrackLibrary.CUSTOM_PREFIX + "zz_test_delete"
	DirAccess.make_dir_recursive_absolute(TrackLibrary.CUSTOM_DIR)
	var f := FileAccess.open(TrackLibrary.custom_path(id), FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	check(TrackLibrary.delete_custom(id), "custom track deleted")
	check(not FileAccess.file_exists(TrackLibrary.custom_path(id)), "file gone")
	check(not TrackLibrary.delete_custom(id), "nothing left to delete")
	check(not TrackLibrary.delete_custom("camel_back"), "built-in tracks cannot be deleted")


## A shared editor track: kept in memory for the race, never saved.
func test_track_share() -> void:
	var src := TrackLibrary.CUSTOM_PREFIX + "zz_test_share"
	var def := TrackLibrary.get_def("camel_back")
	def.erase("id")
	DirAccess.make_dir_recursive_absolute(TrackLibrary.CUSTOM_DIR)
	var f := FileAccess.open(TrackLibrary.custom_path(src), FileAccess.WRITE)
	f.store_string(JSON.stringify({"name": "ZZ Share", "closed": true, "pieces": [], "def": def}))
	f.close()
	var files := DirAccess.get_files_at(TrackLibrary.CUSTOM_DIR).size()
	var id := TrackLibrary.install_shared(TrackLibrary.share_data(src))
	TrackLibrary.delete_custom(src)
	check(id == TrackLibrary.SHARED_ID, "shared track kept as %s" % id)
	check(TrackLibrary.display_name(id) == "ZZ Share" and TrackLibrary.division_of(id) == 1, "shared name")
	var d := TrackLibrary.get_def(id)
	check(d.get("id") == id and d.get("pieces") == JSON.parse_string(JSON.stringify(def["pieces"])), "shared def")
	check(TrackPath.new(d).total_length > 100.0, "shared track drivable")
	check(DirAccess.get_files_at(TrackLibrary.CUSTOM_DIR).size() == files - 1, "nothing saved")
	check(TrackLibrary.install_shared(PackedByteArray([1, 2, 3])) == "", "garbage refused")
	check(TrackLibrary.install_shared(JSON.stringify({"name": "x"}).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE)) == "", "no def refused")
	TrackLibrary.clear_shared()
	check(TrackLibrary.get_def(id).get("pieces") == null, "cleared")


func test_editor_crossing_heights() -> void:
	# figure eight: the third straight crosses the start straight
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -150))
	for p in [TrackEditorModel.curve("L", 90, 55), TrackEditorModel.straight(100), TrackEditorModel.curve("L", 90, 55),
			TrackEditorModel.straight(50), TrackEditorModel.curve("L", 90, 55), TrackEditorModel.straight(300),
			TrackEditorModel.curve("R", 90, 55), TrackEditorModel.straight(100), TrackEditorModel.curve("R", 90, 55),
			TrackEditorModel.straight(150)]:
		m.place(m.group_for(p))
	var g := m.closing_group()
	check(not g.is_empty(), "figure closes")
	m.place(g, true)
	var p := TrackPath.new(m.to_def("t"))
	var crossings := m.problems(p).filter(func(o): return o["kind"] == "crossing")
	check(crossings.size() >= 1, "flat crossing reported (%d)" % crossings.size())
	# lift the branch that crosses the start straight (the straight after the
	# third left curve and its neighbours), back down before the start
	var k := 0
	var lefts := 0
	while lefts < 3:
		if m.pieces[k]["t"] == "L":
			lefts += 1
		k += 1
	m.add_point(m.piece_x(k - 2), 22.0)
	m.add_point(m.piece_x(k + 2), 22.0)
	p = TrackPath.new(m.to_def("t"))
	crossings = m.problems(p).filter(func(o): return o["kind"] == "crossing")
	check(crossings.is_empty(), "no crossing problem once 16 m apart (%d)" % crossings.size())


func test_piece_tiles() -> void:
	var m := TrackEditorModel.new()
	check(not PieceTiles.acts(m), "no start: tiles do not act")
	m.set_start(Vector2.ZERO)
	check(not PieceTiles.acts(m), "no start straight: tiles do not act")
	m.place_first(Vector2(0, -100))
	check(PieceTiles.acts(m), "open end: tiles act")
	check(PieceTiles.KINDS == ["track", "loop", "cork", "bridge"], "four tiles in order")
	var t := PieceTiles.new()
	check(t.loop_side == 1 and t.cork_side == 1 and near(t.bridge_len, 60.0), "defaults: right, bridge 60 m")
	check(t.group("track", m).is_empty(), "the track / curve tile places nothing")
	var g0 := t.group("loop", m)
	check(g0[-1]["t"] == "O" and int(g0[-1]["side"]) == 1 and not g0[-1].has("r"), "loop right, default radius (%s)" % [g0[-1]])
	t.loop_r = 20.0
	t.loop_side = -1
	var g := t.group("loop", m)
	check(g[-1]["t"] == "O" and int(g[-1]["side"]) == -1 and near(TrackEditorModel.loop_radius(g[-1]), 20.0), "loop left, radius 20")
	check(not m.loop_group(1)[-1].has("r"), "default loop: no radius key")
	t.cork_len = 133.0
	var k := t.group("cork", m)
	check(k[-1]["t"] == "K" and int(k[-1]["side"]) == 1 and near(float(k[-1]["l"]), 130.0), "corkscrew right, length snapped to 130")
	t.cork_side = -1
	check(int(t.group("cork", m)[-1]["side"]) == -1, "corkscrew left")
	check(near(float(m.corkscrew_group_len(1, 500.0)[-1]["l"]), Corkscrew.L_MAX), "length clamped")
	check(PieceTiles.loop_sizes()[0] == 8.0 and PieceTiles.loop_sizes()[-1] == 30.0 and PieceTiles.loop_sizes().size() == 12, "loop sizes 8..30 by 2")
	check(PieceTiles.cork_sizes() == [80.0, 90.0, 100.0, 110.0, 120.0, 130.0, 140.0, 150.0, 160.0], "corkscrew sizes")
	check(PieceTiles.bridge_sizes() == [40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0], "drawbridge sizes")
	t.bridge_len = 80.0
	var b := t.group("bridge", m)
	check(b.size() == 1 and b[0]["t"] == "S" and b[0].get("bridge", false) and near(float(b[0]["l"]), 80.0), "drawbridge: a straight of 80 m with the flag (%s)" % [b])
	m.place(g)
	check(m.pieces[-1]["t"] == "O", "placed")
	check(m.undo() and m.pieces[-1]["t"] != "O", "one undo step")
	var tp := t.pieces("track")
	check(tp.size() == 2 and tp[0]["t"] == "S" and TrackEditorModel.is_curve(tp[1]), "track / curve miniature: a straight, then a curve")
	check(PieceTiles.lead_out("track") == 0.0 and PieceTiles.lead_out("loop") == PieceMini.LEAD, "no straight after the track miniature's curve")
	check(t.pieces("cork")[0]["t"] == "K" and int(t.pieces("cork")[0]["side"]) == -1 and t.pieces("bridge")[0].get("bridge", false), "miniature pieces follow side and kind")


## A drawbridge from the palette: the placed straight carries "bridge" into
## the built road, B (toggle_flag) takes it off, undo brings the state back.
func test_palette_bridge() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	var t := PieceTiles.new()
	var n := m.pieces.size()
	m.place(t.group("bridge", m))
	check(m.pieces.size() == n + 1, "one piece placed (%d -> %d)" % [n, m.pieces.size()])
	var k := m.pieces.size() - 1
	check(m.pieces[k].get("bridge", false) and near(float(m.pieces[k]["l"]), 60.0), "the placed straight is a 60 m drawbridge (%s)" % [m.pieces[k]])
	check(m.undo() and m.pieces.size() == n, "one undo step takes it back")
	check(m.redo() and m.pieces[k].get("bridge", false), "redo brings it back")
	# another straight before it: the drawbridge stays its own piece
	m.place(m.group_for(TrackEditorModel.straight(40.0)))
	m.place(t.group("bridge", m))
	check(m.pieces[-1].get("bridge", false) and not m.pieces[-2].get("bridge", false), "a straight then a drawbridge stay two pieces")
	var path := TrackPath.new(m.to_def("bridge"))
	var bridges := 0
	for p in path.pieces:
		if p["bridge"]:
			bridges += 1
	check(bridges == 2, "the built road has two drawbridges (%d)" % bridges)
	check(m.toggle_flag(k, "bridge") and not m.pieces[k].has("bridge"), "B takes the flag off")
	check(m.undo() and m.pieces[k].get("bridge", false), "undo: the flag is back")


func test_piece_mini() -> void:
	var t := PieceTiles.new()
	for kind in PieceTiles.KINDS:
		var mini := PieceMini.build(t.pieces(kind), 1.0, PieceTiles.lead_out(kind))
		var e := mini.extent()
		var big := maxf(e.size.y, Vector2(e.size.x, e.size.z).length())
		check(_mesh_triangles(mini) > 0, "%s: miniature has triangles" % kind)
		check(e.position.x >= -0.51 and e.end.x <= 0.51 and e.position.y >= -0.51 and e.end.y <= 0.51 and e.position.z >= -0.51 and e.end.z <= 0.51, "%s: extent in the cube (%s)" % [kind, e])
		check(big > 0.95 and big < 1.02, "%s: height or footprint diagonal fills the size (%.3f)" % [kind, big])
		check(_collision_count(mini) == 0, "%s: no collision objects" % kind)
		# real meshes (body scale, no yaw) inside a 1.02 cube; pillars may hang BASE m (scaled) below
		var road: Node3D = mini.body.get_child(0)
		var k: float = mini.body.scale.x
		var cube := AABB(Vector3(-0.51, -0.51 - PieceMini.BASE * k, -0.51), Vector3(1.02, 1.02 + PieceMini.BASE * k, 1.02))
		for mi in _mesh_nodes(road):
			var a: AABB = Transform3D(Basis.from_scale(Vector3.ONE * k), road.position * k) * (mi.transform * mi.mesh.get_aabb())
			check(cube.encloses(a.grow(-0.0005)), "%s: mesh %s inside the cube (%s)" % [kind, mi.name, a])
		if kind == "loop":
			check(e.size.y > 0.5, "loop is tall (%.3f)" % e.size.y)
		if kind == "track" or kind == "bridge":
			check(e.size.y < 0.25, "%s tile is flat (%.3f)" % [kind, e.size.y])
		var y0 := mini.body.rotation.y
		mini.spin(1.0, true)
		check(near(absf(mini.body.rotation.y - y0), TAU / 4.0, 0.05), "%s: hover turn of a quarter (%.3f)" % [kind, mini.body.rotation.y - y0])
		mini.spin(10.0, false)
		check(absf(angle_difference(mini.body.rotation.y, mini.rest_yaw)) < 0.01, "%s: back at the rest angle" % kind)
		mini.free()


## An open path (a miniature) keeps its own end frames: no tangent, banking
## or roll is taken across the gap from its last sample to its first, and it
## ends at the end of its last piece.
func test_open_path_ends() -> void:
	var t := PieceTiles.new()
	# straight-then-curve as on the track tile, the straight longer than the
	# curve's bank run-in (BANK_RAMP): sample 0 is level unless banking wraps
	var p := PieceMini.path_of([TrackEditorModel.straight(40.0), TrackEditorModel.curve("R", 90, 40)], 0.0)
	var last: Dictionary = p.pieces[-1]
	var end2: Vector2 = p._piece_pos(last, 1.0)[0]
	check(p.forward[0].distance_to(Vector3(0, 0, -1)) < 0.01, "track: forward at the start along the lead straight (%s)" % p.forward[0])
	# (one-sided: the chord of the last step on the r 40 curve, half a step's turn off)
	check(p.forward[p.n - 1].distance_to(Vector3(1, 0, 0)) < 0.02, "track: forward at the end along the curve's end (%s)" % p.forward[p.n - 1])
	check(absf(p.right[0].y) < 0.01 and p.up[0].y > 0.99, "track: the lead straight is not banked at the start (right %s)" % p.right[0])
	check(Vector2(p.center[p.n - 1].x, p.center[p.n - 1].z).distance_to(end2) < 0.01, "track: the last sample at the curve's end (%s, %s)" % [p.center[p.n - 1], end2])
	var b := PieceMini.path_of(t.pieces("bridge"), PieceTiles.lead_out("bridge"))
	for i in [0, b.n - 1]:
		check(b.up[i].y > 0.99 and b.forward[i].distance_to(Vector3(0, 0, -1)) < 0.01, "bridge: sample %d level and forward (up %s, fwd %s)" % [i, b.up[i], b.forward[i]])
	var c := PieceMini.path_of(t.pieces("cork"), PieceTiles.lead_out("cork"))
	for i in [0, c.n - 1]:
		check(c.up[i].y > 0.99, "cork: sample %d upright (up %s)" % [i, c.up[i]])


## The palette's column: which tile is where, the buttons in the tiles,
## where a miniature stands on the dome (desktop projection: the scene check),
## the side buttons and the size dropdowns.
func test_piece_palette_layout() -> void:
	var p := PiecePalette.new()
	var r := Rect2(1700, 100, 200, 900)
	p.place_in(r)
	for kind in PieceTiles.KINDS:
		var t := p.tile_rect(kind)
		check(r.encloses(t) and t.size.x > 50.0 and is_equal_approx(t.size.x, t.size.y), "%s: a square in the bar (%s)" % [kind, t])
		check(t.encloses(p.mini_rect(kind)) and p.mini_rect(kind).size.y > 0.5 * t.size.y, "%s: the miniature's part in the square (%s)" % [kind, p.mini_rect(kind)])
		check(p.tile_at(p.mini_rect(kind).get_center()) == kind, "%s: tile_at of its miniature" % kind)
		for b in p.buttons(kind):
			var br := Rect2((b as Control).position + p.position, (b as Control).size)
			check(t.encloses(br) and not br.intersects(p.mini_rect(kind)), "%s: button %s inside the tile, below the miniature" % [kind, br])
			check(p.tile_at(br.get_center()) == "", "%s: over a button no tile (it is a control)" % kind)
			check((b as Control).focus_mode == Control.FOCUS_NONE, "%s: button takes no focus" % kind)
	check(p.buttons("track").is_empty() and p.buttons("loop").size() == 2 and p.buttons("cork").size() == 2 and p.buttons("bridge") == [p.bridge_menu],
		"buttons: none / side + size / side + size / size")
	check(p.covers(Vector2(1750, 500)), "the bar covers its rect")
	check(not p.covers(Vector2(1690, 500)) and p.tile_at(Vector2(1690, 500)) == "", "nothing left of the bar")
	check(p.tile_rect("track").position.y < p.tile_rect("loop").position.y and p.tile_rect("cork").position.y < p.tile_rect("bridge").position.y, "one column, top-down")
	var cam := Camera3D.new()
	var dome := Node3D.new()
	dome.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(1, 10, 2))
	var v := EditorView.new(cam, dome, 2.0, 0.05, Vector2(3200, 2200))
	p.setup(v)
	check(dome.get_child_count() == 4, "four miniatures on the dome (%d)" % dome.get_child_count())
	for kind in p.minis:
		check(p.minis[kind].physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "%s: not interpolated" % kind)
	var c := p.mini_rect("loop").get_center()
	var spot := p.mini_spot("loop")
	var want := (v.sphere_point(c) - dome.position).normalized()
	check(near(spot.origin.distance_to(dome.position), 1.9, 0.01), "dome: 1.9 m from the centre (%.3f)" % spot.origin.distance_to(dome.position))
	check((spot.origin - dome.position).normalized().dot(want) > 0.9999, "dome: along the tile's direction")
	var sp := v.sphere_point(c)
	var mp := PiecePalette.mini_point(dome.position, sp)
	check(near(mp.distance_to(dome.position), 1.9, 0.01) and (mp - dome.position).normalized().dot(want) > 0.9999,
		"pointer over a tile: the miniature's depth, same direction (%.3f)" % mp.distance_to(dome.position))
	check(near(spot.origin.distance_to(mp), 0.0, 0.01), "pointer over a tile: at the miniature's origin")
	for kind in PieceTiles.KINDS:
		var mn: PieceMini = p.minis[kind]
		var ex := mn.extent()
		var f: Vector2 = p._fit[kind]
		check(near(f.x, Vector2(ex.size.x, ex.size.z).length(), 0.001) and near(f.y, (ex.size.y + PieceMini.BASE * mn.body.scale.x) * cos(PiecePalette.TILT) + f.x * sin(PiecePalette.TILT), 0.001),
			"%s: footprint and tilted height recorded (%s)" % [kind, f])
		var mr := p.mini_rect(kind)
		check(f.x * p._pixels(kind) <= mr.size.x + 0.01 and f.y * p._pixels(kind) <= mr.size.y + 0.01 and f.x * p._pixels(kind) > 0.4 * mr.size.x,
			"%s: fills its part, within it (%.0f x %.0f px of %s)" % [kind, f.x * p._pixels(kind), f.y * p._pixels(kind), mr.size])
	# the loop's size: only its miniature is rebuilt
	var old: Node = p.minis["loop"]
	var cork_old: Node = p.minis["cork"]
	var i := PieceTiles.loop_sizes().find(20.0)
	p.loop_menu.select(i)
	p.loop_menu.item_selected.emit(i)
	check(p.tiles.loop_r == 20.0, "loop dropdown 20 -> loop_r 20 (%.1f)" % p.tiles.loop_r)
	check(p.minis["loop"] != old and p.minis["cork"] == cork_old and dome.get_child_count() == 4, "loop miniature rebuilt, the others kept, still four")
	# the side buttons toggle and mirror the miniature
	check(p.loop_side_btn.text == Lang.t("RIGHT"), "loop side button: right (%s)" % p.loop_side_btn.text)
	old = p.minis["loop"]
	p.loop_side_btn.pressed.emit()
	check(p.tiles.loop_side == -1 and p.loop_side_btn.text == Lang.t("LEFT") and p.minis["loop"] != old, "loop side: left, miniature rebuilt")
	p.cork_side_btn.pressed.emit()
	check(p.tiles.cork_side == -1 and p.cork_side_btn.text == Lang.t("LEFT"), "corkscrew side: left")
	p.cork_side_btn.pressed.emit()
	check(p.tiles.cork_side == 1, "corkscrew side: right again")
	var j := PieceTiles.bridge_sizes().find(90.0)
	p.bridge_menu.select(j)
	p.bridge_menu.item_selected.emit(j)
	check(near(p.tiles.bridge_len, 90.0) and dome.get_child_count() == 4, "drawbridge dropdown 90 -> bridge_len 90")
	p.free()
	cam.free()
	dome.free()


func _collision_count(n: Node) -> int:
	var count := 1 if n is CollisionObject3D else 0
	for ch in n.get_children():
		count += _collision_count(ch)
	return count


## Mesh instances (with a mesh) directly below n (the road's meshes sit one level down).
func _mesh_nodes(n: Node) -> Array:
	var out := []
	for ch in n.get_children():
		if ch is MeshInstance3D and ch.mesh != null:
			out.append(ch)
	return out


## Triangles in the mesh instances below n.
func _mesh_triangles(n: Node) -> int:
	var count := 0
	for ch in n.get_children():
		if ch is MeshInstance3D and ch.mesh != null:
			for s in ch.mesh.get_surface_count():
				var arr: Array = ch.mesh.surface_get_arrays(s)
				var idx: Variant = arr[Mesh.ARRAY_INDEX]
				count += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		count += _mesh_triangles(ch)
	return count


func test_before_the_line() -> void:
	var l := LapTracker.new(4, 3, true)
	check(not l.update(0) and l.laps_done == 0, "crossing the line after the start is no lap")
	for k in [1, 2, 3]:
		check(not l.update(k), "under way")
	check(l.update(0) and l.laps_done == 1, "then a lap counts")


func test_start_grid() -> void:
	for id in TrackLibrary.ORDER:
		var p := TrackPath.new(TrackLibrary.get_def(id))
		var g := StartGrid.places(p, 9)
		check(g.size() >= 7, "%s: room for a field (%d)" % [id, g.size()])
		var run_up := StartGrid.first_stunt(p) - float(g[0][0])
		check(run_up >= minf(TrackPath.JUMP_RUNUP, StartGrid.first_stunt(p) - StartGrid.FIRST) - 0.01, "%s: run-up of the front row" % id)
		for k in g.size():
			var e: Array = g[k]
			check(p._crane_spot(p.index_at_s(e[0])), "%s: crane at place %d" % [id, k])
			check(absf(e[1]) < p.half_width[p.index_at_s(e[0])] - 1.2, "%s: place %d on the road" % [id, k])
			for m in k:
				var apart := absf(float(g[m][0]) - float(e[0]))
				check(apart >= StartGrid.ROW - 0.01 or apart < 0.01 and absf(g[m][1] - e[1]) > 2.7, "%s: places %d and %d apart" % [id, m, k])
	var two := StartGrid.places(TrackPath.new(TrackLibrary.get_def("first_flight")), 3)
	check(two.size() == 3 and is_equal_approx(two[2][0], StartGrid.FIRST), "the last row stands where a single car starts")


func test_standings() -> void:
	var cars := [
		{"finish": -1.0, "progress": 900.0, "out": false},
		{"finish": 80.0, "progress": 3000.0, "out": false},
		{"finish": -1.0, "progress": 2500.0, "out": true},
		{"finish": 75.0, "progress": 3000.0, "out": true},
		{"finish": -1.0, "progress": 1200.0, "out": false},
	]
	check(Standings.order(cars) == [3, 1, 4, 0, 2], "finished by time, then by progress, wrecks last: %s" % [Standings.order(cars)])


func test_traffic() -> void:
	var far := 1000.0
	var d := Traffic.decide(40.0, 0.0, 0.0, 45.0, far, 3.4, [])
	check(d["lane"] == 0.0 and not is_finite(d["cap"]), "free road")
	var slow := {"ahead": 20.0, "v": 30.0, "lat": 1.0}
	d = Traffic.decide(40.0, 1.0, 0.0, 45.0, far, 3.4, [slow])
	check(d["lane"] < -1.5, "passes on the side with more room: %.1f" % d["lane"])
	d = Traffic.decide(40.0, 1.0, 0.0, 45.0, far, 3.4, [slow, {"ahead": 15.0, "v": 30.0, "lat": -2.2}])
	check(d["lane"] > -0.5 and d["cap"] < 40.0, "no way past: follows")
	d = Traffic.decide(40.0, 0.0, 0.0, 45.0, 100.0, 3.4, [{"ahead": 15.0, "v": 38.0, "lat": 0.0}])
	check(absf(d["lane"]) == Traffic.HALF and d["cap"] < 38.0, "before a jump: no pass, opens the gap")
	d = Traffic.decide(40.0, 0.5, 0.0, 45.0, 60.0, 3.4, [{"ahead": 40.0, "v": 0.0, "lat": 0.5}])
	check(absf(d["lane"] - 0.5) > 2.6, "around a car that stands, even before a jump")
	d = Traffic.decide(40.0, 1.0, 0.0, 45.0, far, 3.4, [{"ahead": 1.0, "v": 40.0, "lat": -1.5}])
	check(d["lane"] >= 1.5, "keeps room to a car alongside")
	d = Traffic.decide(40.0, 0.0, 0.0, 45.0, 60.0, 3.4, [{"ahead": 1.0, "v": 40.0, "lat": -3.0}, {"ahead": -1.0, "v": 40.0, "lat": 3.0}])
	check(d["cap"] < 40.0, "three abreast before a jump: the middle one gives way")


func test_draw_drivers() -> void:
	var rng := RandomNumberGenerator.new()
	for k in 20:
		rng.seed = k
		var who := Drivers.draw(8, rng)
		var once := {}
		for w in who:
			once[w] = true
		check(who.size() == 8 and once.size() == 8, "8 different drivers")


# --- driver figure motion ---------------------------------------------------------------

func test_driver_ik() -> void:
	var root := Vector3(0.2, 0.5, 0.9)
	var pole := Vector3(0.6, 0.2, 0.7)
	var target := Vector3(0.1, 0.4, 0.5)
	var r := DriverMotion.two_bone(root, target, 0.3, 0.28, pole)
	var mid: Vector3 = r[0]
	var end: Vector3 = r[1]
	check(end.distance_to(target) < 1e-4, "reachable: end on target")
	check(near(mid.distance_to(root), 0.3), "upper bone length")
	check(near(end.distance_to(mid), 0.28), "lower bone length")
	var axis := (target - root).normalized()
	var side := (mid - root) - axis * (mid - root).dot(axis)
	check(side.dot(pole - root) > 0.0, "mid on the pole side")
	var far := root + Vector3(0.0, 0.0, -2.0)
	r = DriverMotion.two_bone(root, far, 0.3, 0.28, pole)
	end = r[1]
	check(end.distance_to(root) <= 0.58 + 1e-6, "unreachable: within reach")
	check((end - root).normalized().distance_to((far - root).normalized()) < 1e-4, "unreachable: on the line")
	check(near((r[0] as Vector3).distance_to(root), 0.3) and near(end.distance_to(r[0]), 0.28), "unreachable: lengths kept")


func test_driver_grip() -> void:
	var m := DriverMotion.new()
	m.update(0.0, 1, 0.0)
	check(near(m.grip_l, DriverMotion.HOME_L) and near(m.grip_r, DriverMotion.HOME_R), "hands at home")
	check(m.off_l == 0.0 and m.off_r == 0.0, "both hands on")
	var dt := 1.0 / 60.0
	var ok_both := true
	var ok_range := true
	var worst := 0.0
	var w := 0.0
	for pass_target in [450.0, -450.0]:
		var step := 1.0 if pass_target > w else -1.0
		while absf(w - pass_target) > 0.5:
			w += step
			m.update(w, 1, dt)
			if m.off_l > 0.0 and m.off_r > 0.0:
				ok_both = false
			for h in [[m.grip_l, DriverMotion.HOME_L], [m.grip_r, DriverMotion.HOME_R]]:
				var dev := absf(rad_to_deg(angle_difference(deg_to_rad(h[1]), deg_to_rad(DriverMotion.world_deg(h[0], w)))))
				worst = maxf(worst, dev)
				if dev > DriverMotion.GRIP_RANGE_DEG + 1.0:
					ok_range = false
	check(ok_both, "never both hands off")
	check(ok_range, "hands stay within GRIP_RANGE_DEG + 1 of home (worst %f)" % worst)
	m.update(w + 300.0, 1, dt)
	var t := 0.0
	while t < 1.0:
		m.update(w + 300.0, 1, dt)
		t += dt
	check(m.off_l == 0.0 and m.off_r == 0.0, "300 deg jump: both on within 1 s")


func test_driver_shift() -> void:
	var m := DriverMotion.new()
	var dt := 1.0 / 90.0
	m.update(0.0, 2, dt)
	check(m.shift_phase() == -1.0, "first call only records the gear")
	m.update(0.0, 3, dt)
	check(m.shift_phase() >= 0.0 and m.shift_dir() == 1, "2 -> 3 starts an up-shift")
	var left_on := true
	var lifted := 0.0
	var t := 0.0
	while t < DriverMotion.SHIFT_TIME + 0.05:
		m.update(10.0 * t, 3, dt)
		left_on = left_on and m.off_l == 0.0
		lifted = maxf(lifted, m.off_r)
		t += dt
	check(m.shift_phase() == -1.0 and m.off_r == 0.0, "shift over, right hand back on")
	check(near(lifted, 1.0, 0.05), "right hand fully off at the lever")
	check(left_on, "left hand holds during the shift")
	m.update(0.0, 2, dt)
	check(m.shift_dir() == -1, "3 -> 2 is a down-shift")
	t = 0.0
	while t < DriverMotion.SHIFT_TIME * 0.5:
		m.update(0.0, 2, dt)
		t += dt
	m.update(0.0, 1, dt)
	check(m.shift_phase() >= 0.0 and m.shift_dir() == -1, "second change mid-shift")
	t = 0.0
	while t < DriverMotion.SHIFT_TIME + 0.05:
		m.update(0.0, 1, dt)
		left_on = left_on and m.off_l == 0.0
		t += dt
	check(m.shift_phase() == -1.0 and m.off_r == 0.0, "second shift ends on the wheel")
	check(left_on, "left hand holds during both shifts")
	check(near(angle_difference(deg_to_rad(DriverMotion.world_deg(m.grip_r, 0.0)), deg_to_rad(DriverMotion.HOME_R)), 0.0, 1e-4), "right hand back home")


func test_driver_pedals() -> void:
	var p := {
		"gas": [Vector3(0.15, 0.1, 0.3), Vector3(0.15, 0.05, 0.25)],
		"brake": [Vector3(0.0, 0.1, 0.3), Vector3(0.0, 0.05, 0.25)],
		"clutch": [Vector3(-0.15, 0.1, 0.3), Vector3(-0.15, 0.05, 0.25)],
		"left_rest": Vector3(-0.3, 0.05, 0.4),
	}
	var f := DriverMotion.foot_targets(0.0, 0.0, 0.0, p)
	check(f["right"].is_equal_approx(p["gas"][0]) and f["left"].is_equal_approx(p["left_rest"]), "rest: gas pedal and beside the clutch")
	f = DriverMotion.foot_targets(1.0, 0.2, 0.0, p)
	check(f["right"].is_equal_approx(p["gas"][1]), "full throttle")
	f = DriverMotion.foot_targets(0.3, 0.5, 1.0, p)
	check(f["right"].is_equal_approx(p["brake"][0].lerp(p["brake"][1], 0.5)), "brake pressed more: foot on the brake")
	check(f["left"].is_equal_approx(p["clutch"][1]), "clutch pressed")


## Drives a DriverMotion through frames of [wheel_deg, gear] at dt and measures
## each hand from outside: its unwrapped deviation from home (summed per-frame
## world angle changes), whether both hands were off at once, and the worst
## "pop" of off (rate above 1 / 0.07 s) or of the world angle (beyond the
## wheel's own change + 1200 deg/s of blend).
## w0: the wheel angle of the call before the first frame (hands then near home).
func _drive_hands(m: DriverMotion, w0: float, frames: Array, dt: float) -> Dictionary:
	var res := {"both_off": false, "worst_dev": 0.0, "off_pop": 0.0, "angle_pop": 0.0}
	var homes := [DriverMotion.HOME_L, DriverMotion.HOME_R]
	var w := w0
	var world := [DriverMotion.world_deg(m.grip_l, w), DriverMotion.world_deg(m.grip_r, w)]
	var unwrapped := [homes[0] + rad_to_deg(angle_difference(deg_to_rad(homes[0]), deg_to_rad(world[0]))),
		homes[1] + rad_to_deg(angle_difference(deg_to_rad(homes[1]), deg_to_rad(world[1])))]
	var off := [m.off_l, m.off_r]
	for f in frames:
		var nw: float = f[0]
		m.update(nw, f[1], dt)
		var now_world := [DriverMotion.world_deg(m.grip_l, nw), DriverMotion.world_deg(m.grip_r, nw)]
		var now_off := [m.off_l, m.off_r]
		if m.off_l > 0.0 and m.off_r > 0.0:
			res["both_off"] = true
		for i in 2:
			var step := rad_to_deg(angle_difference(deg_to_rad(world[i]), deg_to_rad(now_world[i])))
			unwrapped[i] += step
			res["worst_dev"] = maxf(res["worst_dev"], absf(unwrapped[i] - homes[i]))
			res["off_pop"] = maxf(res["off_pop"], absf(now_off[i] - off[i]) - dt / 0.07)
			res["angle_pop"] = maxf(res["angle_pop"], absf(step) - absf(nw - w) - 1200.0 * dt)
		world = now_world
		off = now_off
		w = nw
	return res


## Frames of a wheel sweep from w0 through the given angles at rate deg/s.
func _sweep(w0: float, points: Array, rate: float, dt: float, gear := 1) -> Array:
	var frames := []
	var w := w0
	for p in points:
		while absf(w - p) > 1e-6:
			w = move_toward(w, p, rate * dt)
			frames.append([w, gear])
	return frames


func test_driver_fast_wheel() -> void:
	var dt := 1.0 / 90.0
	for rate in [900.0, 1800.0]:
		var m := DriverMotion.new()
		m.update(0.0, 1, dt)
		var r := _drive_hands(m, 0.0, _sweep(0.0, [450.0, -450.0, 450.0], rate, dt), dt)
		check(not r["both_off"], "%d deg/s: never both hands off" % rate)
		check(r["worst_dev"] <= DriverMotion.GRIP_RANGE_DEG + 1.0, "%d deg/s: unwrapped deviation within GRIP_RANGE_DEG + 1 (worst %f)" % [rate, r["worst_dev"]])
		check(r["off_pop"] <= 1e-6 and r["angle_pop"] <= 1e-6, "%d deg/s: no pops (off %f, angle %f)" % [rate, r["off_pop"], r["angle_pop"]])
	# One-frame jumps of 300 deg the long way round.
	var j := DriverMotion.new()
	j.update(0.0, 1, dt)
	var frames := [[300.0, 1], [600.0, 1]]
	for k in 90:
		frames.append([600.0, 1])
	var rj := _drive_hands(j, 0.0, frames, dt)
	check(not rj["both_off"], "300 deg jumps: never both off")
	check(j.off_l == 0.0 and j.off_r == 0.0, "300 deg jumps: both on after 1 s")


func test_driver_shift_fast() -> void:
	var dt := 1.0 / 90.0
	var m := DriverMotion.new()
	m.update(0.0, 1, dt)
	var frames := _sweep(0.0, [450.0, -450.0], 900.0, dt)
	for i in frames.size():
		frames[i][1] = 1 if i < 9 else (2 if i < 45 else 3)
	for i in 60:
		frames.append([-450.0, 3])
	var r := _drive_hands(m, 0.0, frames, dt)
	check(not r["both_off"], "shift at 900 deg/s: never both off")
	check(r["worst_dev"] <= DriverMotion.GRIP_RANGE_DEG + 1.0, "shift at 900 deg/s: hands within GRIP_RANGE_DEG + 1 (worst %f)" % r["worst_dev"])
	check(r["off_pop"] <= 1e-6 and r["angle_pop"] <= 1e-6, "shift at 900 deg/s: no pops (off %f, angle %f)" % [r["off_pop"], r["angle_pop"]])
	check(m.shift_phase() == -1.0 and m.off_l == 0.0 and m.off_r == 0.0, "shift at 900 deg/s: both on at the end")


func test_driver_shift_blends() -> void:
	var dt := 1.0 / 90.0
	# Gear change while the right hand re-grips: its angle blends, no jump.
	var m := DriverMotion.new()
	m.update(0.0, 1, dt)
	var w := 0.0
	while m._lift_r < 0.0 and w < 400.0:
		w += 2.0
		m.update(w, 1, dt)
	m.update(w + 2.0, 1, dt)
	m.update(w + 4.0, 1, dt)
	check(m.off_r > 0.0, "right hand re-gripping")
	var r := _drive_hands(m, w + 4.0, _sweep(w + 4.0, [w + 60.0], 180.0, dt, 2), dt)
	check(r["off_pop"] <= 1e-6 and r["angle_pop"] <= 1e-6, "gear change during a re-grip: no pops (off %f, angle %f)" % [r["off_pop"], r["angle_pop"]])
	check(not r["both_off"], "gear change during a re-grip: never both off")
	# A second change late in a shift: off_r does not jump.
	m = DriverMotion.new()
	m.update(0.0, 2, dt)
	var frames := []
	for i in 30:
		frames.append([0.0, 3 if i < 28 else 4])
	for i in 60:
		frames.append([0.0, 4])
	r = _drive_hands(m, 0.0, frames, dt)
	check(r["off_pop"] <= 1e-6, "second change late in a shift: no jump of off_r (%f)" % r["off_pop"])
	check(m.shift_phase() == -1.0 and m.off_r == 0.0, "second late change ends on the wheel")
	# A shift starting while the left hand is lifted: no drop of off_l.
	m = DriverMotion.new()
	m.update(0.0, 1, dt)
	w = 0.0
	while m._lift_l < 0.0 and w < 400.0:
		w += 2.0
		m.update(w, 1, dt)
	m.update(w, 1, dt)
	m.update(w, 1, dt)
	check(m.off_l > 0.0, "left hand re-gripping")
	frames = []
	for i in 90:
		frames.append([w, 2])
	r = _drive_hands(m, w, frames, dt)
	check(r["off_pop"] <= 1e-6, "shift while the left hand is lifted: no drop (%f)" % r["off_pop"])
	check(not r["both_off"], "shift while the left hand is lifted: never both off")
	check(m.shift_phase() == -1.0 and m.off_l == 0.0 and m.off_r == 0.0, "shift while lifted ends with both on")


func test_driver_hand_state() -> void:
	var dt := 1.0 / 90.0
	var m := DriverMotion.new()
	m.update(0.0, 1, dt)
	var ok_bound := true
	var ok_match := true
	var frames := _sweep(0.0, [450.0, -450.0], 1800.0, dt)
	frames.append_array([[-150.0, 1], [150.0, 1], [450.0, 1]])
	for k in 90:
		frames.append([450.0, 2 if k > 30 else 1])
	for f in frames:
		m.update(f[0], f[1], dt)
		for h in [[m.dev_l, m.grip_l, DriverMotion.HOME_L], [m.dev_r, m.grip_r, DriverMotion.HOME_R]]:
			if absf(h[0]) > DriverMotion.GRIP_RANGE_DEG + 1e-6:
				ok_bound = false
			var want := fposmod(h[2] + h[0], 360.0)
			if absf(angle_difference(deg_to_rad(want), deg_to_rad(DriverMotion.world_deg(h[1], f[0])))) > 1e-4:
				ok_match = false
	check(ok_bound, "dev_l / dev_r stay within GRIP_RANGE_DEG (sweeps and 300 deg jumps)")
	check(ok_match, "dev_l / dev_r match the hands' world angles")


## True if a hand is in its standard grip in the wheel frame (grip angle ==
## home; in the thumb grip too, which only opens the hand).
func _in_standard_grip(grip: float, home: float) -> bool:
	return absf(angle_difference(deg_to_rad(grip), deg_to_rad(home))) < 1e-4


func test_driver_grip_range() -> void:
	# Within -135..+135 deg both hands keep the standard grip (turning with the
	# wheel), never re-grip; the lower hand may be in the thumb grip.
	var dt := 1.0 / 90.0
	var range_deg := DriverMotion.GRIP_RANGE_DEG
	for rate in [60.0, 900.0]:
		for peak in [range_deg, -range_deg]:
			var m := DriverMotion.new()
			m.update(0.0, 1, dt)
			var ok_on := true
			var ok_std := true
			var at_peak := []
			for f in _sweep(0.0, [peak, 0.0], rate, dt):
				m.update(f[0], 1, dt)
				ok_on = ok_on and m.off_l == 0.0 and m.off_r == 0.0
				ok_std = ok_std and _in_standard_grip(m.grip_l, DriverMotion.HOME_L) and _in_standard_grip(m.grip_r, DriverMotion.HOME_R)
				if is_equal_approx(f[0], peak):
					at_peak = [m.thumb_l, m.thumb_r]
			check(ok_on, "0 -> %.0f -> 0 at %.0f deg/s: no re-grip" % [peak, rate])
			check(ok_std, "0 -> %.0f -> 0 at %.0f deg/s: hands in the standard grip (grip == home)" % [peak, rate])
			var lower := 1 if peak > 0.0 else 0
			check(at_peak.size() == 2 and near(at_peak[lower], 1.0) and at_peak[1 - lower] == 0.0, "at %.0f deg the lower hand is in the thumb grip, the upper not (%s)" % [peak, at_peak])
			check(m.thumb_l == 0.0 and m.thumb_r == 0.0, "back at 0 deg (%.0f deg/s): both hands closed" % rate)
	# Out to 450 deg and back: hand over hand, at the end the standard grip.
	for rate in [60.0, 900.0]:
		for peak in [450.0, -450.0]:
			var m := DriverMotion.new()
			m.update(0.0, 1, dt)
			var frames := _sweep(0.0, [peak, 0.0], rate, dt)
			for k in 90:
				frames.append([0.0, 1])
			var r := _drive_hands(m, 0.0, frames, dt)
			check(not r["both_off"], "0 -> %.0f -> 0 at %.0f deg/s: never both off" % [peak, rate])
			check(r["worst_dev"] <= range_deg + 1.0, "0 -> %.0f -> 0 at %.0f deg/s: deviation within GRIP_RANGE_DEG + 1 (worst %f)" % [peak, rate, r["worst_dev"]])
			check(r["off_pop"] <= 1e-6 and r["angle_pop"] <= 1e-6, "0 -> %.0f -> 0 at %.0f deg/s: no pops (off %f, angle %f)" % [peak, rate, r["off_pop"], r["angle_pop"]])
			check(m.off_l == 0.0 and m.off_r == 0.0 and near(m.grip_l, DriverMotion.HOME_L) and near(m.grip_r, DriverMotion.HOME_R), "0 -> %.0f -> 0 at %.0f deg/s: both back in the standard grip" % [peak, rate])
	# Coming back into the range the hands are standard again (after the re-grips).
	var m2 := DriverMotion.new()
	m2.update(0.0, 1, dt)
	var ok_back := true
	for f in _sweep(0.0, [400.0, 100.0], 120.0, dt):
		m2.update(f[0], 1, dt)
	for k in 90:
		m2.update(100.0 - k * 0.3, 1, dt)
	for f in _sweep(100.0 - 89 * 0.3, [-100.0, 0.0], 120.0, dt):
		m2.update(f[0], 1, dt)
		ok_back = ok_back and m2.off_l == 0.0 and m2.off_r == 0.0 and _in_standard_grip(m2.grip_l, DriverMotion.HOME_L) and _in_standard_grip(m2.grip_r, DriverMotion.HOME_R)
	check(ok_back, "back inside the range after a big turn: standard grip, no more re-grips")
	# Shifts inside and outside the range end in the standard grip at 0 deg.
	for at in [100.0, -120.0, 300.0]:
		var m := DriverMotion.new()
		m.update(0.0, 1, dt)
		var frames := _sweep(0.0, [at], 300.0, dt)
		for k in 60:
			frames.append([at, 2])
		frames.append_array(_sweep(at, [0.0], 300.0, dt, 2))
		for k in 90:
			frames.append([0.0, 2])
		var r := _drive_hands(m, 0.0, frames, dt)
		if absf(at) <= range_deg:
			var s := DriverMotion.new()
			s.update(0.0, 1, dt)
			for f in _sweep(0.0, [at], 300.0, dt):
				s.update(f[0], 1, dt)
			for k in 90:
				s.update(at, 2, dt)
			check(s.shift_phase() == -1.0 and s.off_r == 0.0 and _in_standard_grip(s.grip_r, DriverMotion.HOME_R) and near(s.grip_l, DriverMotion.HOME_L), "shift at %.0f deg: right hand back in the standard grip" % at)
		check(not r["both_off"] and r["worst_dev"] <= range_deg + 1.0, "shift at %.0f deg: never both off, deviation bound (%f)" % [at, r["worst_dev"]])
		check(r["off_pop"] <= 1e-6 and r["angle_pop"] <= 1e-6, "shift at %.0f deg: no pops (off %f, angle %f)" % [at, r["off_pop"], r["angle_pop"]])
		check(m.shift_phase() == -1.0 and m.off_r == 0.0 and near(m.grip_l, DriverMotion.HOME_L) and near(m.grip_r, DriverMotion.HOME_R), "shift at %.0f deg: both in the standard grip at the end" % at)


## Lift starts (a hand leaving the rim) since the off values prev [l, r].
func _lift_starts(m: DriverMotion, prev: Array) -> int:
	return (1 if prev[0] == 0.0 and m.off_l > 0.0 else 0) + (1 if prev[1] == 0.0 and m.off_r > 0.0 else 0)


## A DriverMotion turned from 0 to wheel angle w at 300 deg/s (gear 1).
func _motion_at(w: float, dt: float) -> DriverMotion:
	var m := DriverMotion.new()
	m.update(0.0, 1, dt)
	for f in _sweep(0.0, [w], 300.0, dt):
		m.update(f[0], 1, dt)
	return m


func test_driver_grip_hysteresis() -> void:
	var dt := 1.0 / 90.0
	var lim := DriverMotion.GRIP_RANGE_DEG
	check(DriverMotion.GRIP_BACK_DEG < lim, "the standard grip is taken again only well inside the range (hysteresis)")
	# Resting on the range limit with noise: the hands go hand over hand once,
	# then keep still (no re-grip flicker).
	for base in [lim, -lim]:
		for amp in [0.3, 3.0]:
			var m := _motion_at(base, dt)
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var prev := [m.off_l, m.off_r]
			var early := 0
			var late := 0
			for k in 270:
				m.update(base + rng.randf_range(-amp, amp), 1, dt)
				if k < 90:
					early += _lift_starts(m, prev)
				else:
					late += _lift_starts(m, prev)
				prev = [m.off_l, m.off_r]
			check(early <= 2 and late == 0, "wheel at %.0f +- %.1f for 3 s: at most one re-grip per hand, then none (%d, then %d)" % [base, amp, early, late])
	# Slow swing across the limit (130..140 at 1 Hz): no re-grip flicker.
	var sw := _motion_at(lim, dt)
	var sprev := [0.0, 0.0]
	var swings := 0
	for k in 540:
		sw.update(lim + 5.0 * sin(k * dt * TAU), 1, dt)
		swings += _lift_starts(sw, sprev)
		sprev = [sw.off_l, sw.off_r]
	check(swings <= 2, "wheel swinging 130..140 for 6 s: at most one re-grip per hand (%d)" % swings)
	# A gear change while the wheel rests on the limit with noise: the hand is
	# soon on its way to the lever, and the shift ends.
	for amp in [0.3, 3.0]:
		var m := _motion_at(lim, dt)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var started := -1.0
		var t := 0.0
		for k in 180:
			m.update(lim + rng.randf_range(-amp, amp), 1 if k < 5 else 2, dt)
			if k >= 5:
				t += dt
				if started < 0.0 and m.shift_phase() > 0.0:
					started = t
		check(started >= 0.0 and started <= 0.6, "gear change at %.0f +- %.1f: shift starts within 0.6 s (%.2f s)" % [lim, amp, started])
		check(m.shift_phase() == -1.0 and m.off_l == 0.0 and m.off_r == 0.0, "gear change at %.0f +- %.1f: shift over, both hands on" % [lim, amp])
	# One frame of 45..90 deg (a hitch) from inside to past the limit: the
	# holding hands do not jump round the rim.
	for c in [[130.0, 60.0], [-130.0, -60.0], [130.0, 45.0], [120.0, 90.0], [-100.0, -90.0]]:
		var m := _motion_at(c[0], dt)
		var frames := [[c[0] + c[1], 1]]
		for k in 90:
			frames.append([c[0] + c[1], 1])
		var r := _drive_hands(m, c[0], frames, dt)
		check(not r["both_off"] and r["angle_pop"] <= 1e-6, "one frame %.0f -> %.0f: no jump of the hands (angle %f)" % [c[0], c[0] + c[1], r["angle_pop"]])
	# A shift while the wheel goes to the limit and rests there with noise,
	# or comes back from far round: the right hand lands where it is, no snap.
	for c in [[120.0, lim, 0.5], [120.0, lim, 3.0], [-120.0, -lim, 0.5], [200.0, 100.0, 0.0], [-200.0, -100.0, 0.0]]:
		var m := _motion_at(c[0], dt)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var frames := []
		for f in _sweep(c[0], [c[1]], 900.0, dt, 2):
			frames.append(f)
		for k in 120:
			frames.append([c[1] + rng.randf_range(-c[2], c[2]), 2])
		var r := _drive_hands(m, c[0], frames, dt)
		check(not r["both_off"] and r["angle_pop"] <= 1e-6, "shift at %.0f, wheel to %.0f +- %.1f: no snap of the right hand (angle %f)" % [c[0], c[1], c[2], r["angle_pop"]])
	# The wheel crosses the limit late in a shift (the hand nearly back on the
	# rim): it lands where it is, no snap to the other side's landing point.
	for c in [[134.5, 135.5], [135.5, 134.5], [-134.5, -135.5], [100.0, 140.0]]:
		for late in [0.8, 0.9, 0.97]:
			var m := _motion_at(c[0], dt)
			for k in 30:
				m.update(c[0], 1, dt)
			var k := 0
			while m.shift_phase() < late and k < 200:
				m.update(c[0], 2, dt)
				k += 1
			var frames := [[c[1], 2]]
			for j in 60:
				frames.append([c[1], 2])
			var r := _drive_hands(m, c[0], frames, dt)
			check(k < 200 and not r["both_off"] and r["angle_pop"] <= 1e-6, "shift at %.1f, wheel %.1f at phase %.2f: no snap of the right hand (angle %f)" % [c[0], c[1], late, r["angle_pop"]])
	# A shift while the wheel turns on (the right hand re-grips within reach
	# of the lever first, the left one comes near its old landing point).
	for c in [[73.0, 108.0, 234.0], [-60.0, -110.0, 234.0], [70.0, 130.0, 400.0]]:
		var m := _motion_at(c[0], dt)
		var frames := [[c[0], 2]]
		frames.append_array(_sweep(c[0], [c[1]], c[2], dt, 2))
		for k in 90:
			frames.append([c[1], 2])
		var r := _drive_hands(m, c[0], frames, dt)
		check(not r["both_off"] and r["angle_pop"] <= 1e-6, "shift while turning %.0f -> %.0f: no jump of the hands (angle %f)" % [c[0], c[1], r["angle_pop"]])


## Re-grips started by DriverMotion m since its lift timers were prev
## ([left, right]; a timer that restarts counts too).
func _new_lifts(m: DriverMotion, prev: Array) -> int:
	var n := 0
	for i in 2:
		var now: float = m._lift_l if i == 0 else m._lift_r
		if now >= 0.0 and (prev[i] < 0.0 or now < prev[i]):
			n += 1
	return n


func test_driver_shift_after_flick() -> void:
	# A gear change in the first frame of a fast flick across the wheel, then
	# the wheel held: the hand goes to the lever within 1 s, the shift ends,
	# and the right hand does not re-grip over and over (the lever point may be
	# blocked by the left hand when the flick ends).
	var cases := [[-125.0, 125.0], [125.0, -125.0], [-135.0, 120.0], [-113.0, 115.0], [120.0, -100.0], [-100.0, 130.0], [-125.0, 90.0], [125.0, -70.0]]
	for fps in [30.0, 45.0, 60.0, 72.0, 90.0, 144.0]:
		var dt: float = 1.0 / fps
		for c in cases:
			for step in [40.0, 50.0, 60.0, 70.0, 80.0, 90.0]:
				var m := _motion_at(c[0], dt)
				for k in 60:
					m.update(c[0], 1, dt)
				var w: float = c[0]
				var t := 0.0
				var started := -1.0
				var both := false
				var lifts := 0
				var prev := [m._lift_l, m._lift_r]
				while t < 3.0:
					w = move_toward(w, c[1], step)
					m.update(w, 2, dt)
					t += dt
					if started < 0.0 and m.shift_phase() > 0.0:
						started = t
					both = both or (m.off_l > 0.0 and m.off_r > 0.0)
					lifts += _new_lifts(m, prev)
					prev = [m._lift_l, m._lift_r]
				var at := "%.0f -> %.0f at %.0f deg/frame, %.0f fps" % [c[0], c[1], step, fps]
				check(started >= 0.0 and started <= 1.0, "gear change on a flick %s: shift starts within 1 s (%.2f s)" % [at, started])
				check(m.shift_phase() == -1.0 and not both, "gear change on a flick %s: shift over, never both hands off" % at)
				check(lifts <= 4, "gear change on a flick %s: no re-grip loop (%d re-grips)" % [at, lifts])


## DriverMotion fuzz at frame time dt for secs: random driving (fast turns,
## holds, noise on the range limits, one-frame steps of 45..90 deg, driving
## inside the range, fast flicks across the wheel with a gear change in their
## first frame) with gear changes. Returns the first failure of each kind:
## "both_off", "rim_jump" (a hand on the rim moved more than the wheel),
## "not_settled" (not in the standard grip after resting inside the range),
## "regrip_inside" (a re-grip while driving inside the range without a gear
## change, starting from the standard grip), "shift_late", "regrip_loop"
## (more than 6 re-grips while the wheel stays within 10 deg).
func _grip_fuzz(seed: int, dt: float, secs: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var lim := DriverMotion.GRIP_RANGE_DEG
	var m := DriverMotion.new()
	var w := 0.0
	var gear := 1
	m.update(w, gear, dt)
	var res := {}
	var mode := 0
	var mode_t := 0.0
	var vel := 0.0
	var target := 0.0
	var amp := 0.0
	var world := [DriverMotion.world_deg(m.grip_l, w), DriverMotion.world_deg(m.grip_r, w)]
	var off := [0.0, 0.0]
	var rest := 0.0
	var since_gear := 99.0
	var clean := true
	var pending := -1.0
	var flick := 0.0
	var flick_gear := false
	var still_w := w
	var still_lifts := 0
	var lift_t := [m._lift_l, m._lift_r]
	var t := 0.0
	while t < secs:
		mode_t -= dt
		if mode_t <= 0.0:
			mode = rng.randi() % 6
			mode_t = rng.randf_range(0.3, 2.5)
			vel = rng.randf_range(-1800.0, 1800.0)
			target = [rng.randf_range(-lim, lim), rng.randf_range(-500.0, 500.0), lim, -lim][rng.randi() % 4]
			amp = [0.3, 0.5, 3.0][rng.randi() % 3]
			if mode == 5:
				# To a point well round, rest there, then a flick across the
				# wheel at 40..90 deg per frame (a gear change in its first
				# frame), then held.
				mode_t = 3.0
				flick = rng.randf_range(40.0, 90.0)
				amp = rng.randf_range(90.0, lim) * (1.0 if rng.randf() < 0.5 else -1.0)
				target = rng.randf_range(70.0, lim) * -signf(amp)
		var nw := w
		match mode:
			0:
				nw = clampf(w + vel * dt, -700.0, 700.0)
			1:
				nw = move_toward(w, target, absf(vel) * dt)
			2:
				# Noise on a range limit (reached at most 90 deg per frame).
				var side := lim if target >= 0.0 else -lim
				nw = move_toward(w, side + rng.randf_range(-amp, amp), 90.0)
			3:
				if rng.randf() < 0.08:
					nw = w + rng.randf_range(45.0, 90.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			4:
				# Driving inside the range, bouncing off its limits.
				if absf(w) > lim:
					nw = move_toward(w, 0.0, 1800.0 * dt)
				else:
					nw = w + vel * dt
					if absf(nw) > lim:
						vel = -vel
						nw = clampf(nw, -lim, lim)
			5:
				if mode_t > 2.2:
					nw = move_toward(w, amp, 600.0 * dt)
				else:
					flick_gear = flick_gear or mode_t + dt > 2.2
					nw = move_toward(w, target, flick)
		var g := gear
		if rng.randf() < 0.4 * dt or flick_gear:
			g = clampi(gear + (1 if rng.randf() < 0.5 else -1), 1, 5)
			if g == gear:
				g = gear + (1 if gear < 5 else -1)
			flick_gear = false
		var dw := nw - w
		m.update(nw, g, dt)
		t += dt
		if g != gear:
			since_gear = 0.0
			clean = false
			if pending < 0.0 and m.shift_phase() <= 0.0:
				pending = 0.0
		else:
			since_gear += dt
		gear = g
		w = nw
		var now_world := [DriverMotion.world_deg(m.grip_l, w), DriverMotion.world_deg(m.grip_r, w)]
		var now_off := [m.off_l, m.off_r]
		var at := "seed %d dt 1/%.0f t %.2f wheel %.1f" % [seed, 1.0 / dt, t, w]
		if m.off_l > 0.0 and m.off_r > 0.0 and not res.has("both_off"):
			res["both_off"] = at
		for i in 2:
			var step := absf(rad_to_deg(angle_difference(deg_to_rad(world[i]), deg_to_rad(now_world[i]))))
			# On the rim: at most the wheel's turn (+ the snap); nearly on: + blend.
			var bound := INF
			if off[i] == 0.0 and now_off[i] == 0.0:
				bound = absf(dw) + 1.0
			elif maxf(off[i], now_off[i]) <= 0.1:
				bound = absf(dw) + 1200.0 * dt
			if step > bound and not res.has("rim_jump"):
				res["rim_jump"] = "%s hand %d step %.1f dw %.1f" % [at, i, step, dw]
		world = now_world
		off = now_off
		var standard := m.off_l == 0.0 and m.off_r == 0.0 and _in_standard_grip(m.grip_l, DriverMotion.HOME_L) and _in_standard_grip(m.grip_r, DriverMotion.HOME_R)
		# Resting inside the range (back inside the hysteresis) with no gear change.
		if absf(w) <= DriverMotion.GRIP_BACK_DEG - 1.0 and absf(dw) <= 400.0 * dt:
			rest += dt
		else:
			rest = 0.0
		if rest > 2.5 and since_gear > 2.5 and not standard and not res.has("not_settled"):
			res["not_settled"] = "%s dev %.1f %.1f" % [at, m.dev_l, m.dev_r]
		# From the standard grip, driving inside the range: never a re-grip.
		if absf(w) > lim:
			clean = false
		elif clean and not standard and not res.has("regrip_inside"):
			res["regrip_inside"] = "%s off %.2f %.2f" % [at, m.off_l, m.off_r]
		elif not clean and standard and m.shift_phase() < 0.0 and since_gear > 0.0:
			clean = true
		# Re-grips while the wheel stays where it is: a few, not a loop.
		if absf(w - still_w) > 10.0:
			still_w = w
			still_lifts = 0
		still_lifts += _new_lifts(m, lift_t)
		lift_t = [m._lift_l, m._lift_r]
		if still_lifts > 6 and not res.has("regrip_loop"):
			res["regrip_loop"] = "%s dev %.1f %.1f" % [at, m.dev_l, m.dev_r]
		if pending >= 0.0:
			pending += dt
			if m.shift_phase() > 0.0:
				pending = -1.0
			elif pending > 1.0 and not res.has("shift_late"):
				res["shift_late"] = at
	return res


func test_driver_grip_fuzz() -> void:
	# Cheap DriverMotion-only fuzz: several seeds and frame rates.
	var fails := {}
	for dt in [1.0 / 30.0, 1.0 / 45.0, 1.0 / 72.0, 1.0 / 90.0, 1.0 / 144.0]:
		for seed in 6:
			var r := _grip_fuzz(seed + 1, dt, 20.0)
			for k in r:
				if not fails.has(k):
					fails[k] = [0, r[k]]
				fails[k][0] += 1
	for k in ["both_off", "rim_jump", "not_settled", "regrip_inside", "shift_late", "regrip_loop"]:
		check(not fails.has(k), "grip fuzz %s: %s" % [k, str(fails.get(k, "none"))])


func test_driver_lever() -> void:
	check(DriverMotion.lever_push(0.0) == 0.0 and DriverMotion.lever_push(DriverMotion.SHIFT_REACH) == 0.0, "lever at rest while the hand reaches")
	check(near(DriverMotion.lever_push(0.5), 1.0) and DriverMotion.lever_push(1.0 - DriverMotion.SHIFT_REACH) == 0.0 and DriverMotion.lever_push(1.0) == 0.0, "lever pushed in the middle, back at rest")
	check(DriverMotion.lever_push(-1.0) == 0.0, "no shift: lever at rest")
	# Changes at every point of a shift: the lever never jumps.
	var dt := 1.0 / 90.0
	for at in range(1, 33, 3):
		var m := DriverMotion.new()
		m.update(0.0, 2, dt)
		var gear := 3
		var last := 0.0
		var worst := 0.0
		var pushes := 0
		var pushed := false
		for i in 120:
			if i == at:
				gear = 2
			m.update(0.0, gear, dt)
			var lever := DriverMotion.lever_push(m.shift_phase()) * m.shift_dir()
			worst = maxf(worst, absf(lever - last))
			if absf(lever) > 0.9 and not pushed:
				pushes += 1
			pushed = absf(lever) > 0.9
			last = lever
		check(worst <= dt * 20.0, "change at frame %d: lever does not jump (%f)" % [at, worst])
		check(pushes == 2, "change at frame %d: two pushes (%d)" % [at, pushes])
		check(m.shift_phase() == -1.0 and m.off_r == 0.0, "change at frame %d: ends on the wheel" % at)


func test_driver_feet() -> void:
	var p := {
		"gas": [Vector3(0.15, 0.1, 0.3), Vector3(0.15, 0.05, 0.25)],
		"brake": [Vector3(0.0, 0.1, 0.3), Vector3(0.0, 0.05, 0.25)],
		"clutch": [Vector3(-0.15, 0.1, 0.3), Vector3(-0.15, 0.05, 0.25)],
		"left_rest": Vector3(-0.3, 0.05, 0.4),
	}
	var m := DriverMotion.new()
	var dt := 1.0 / 90.0
	var f := m.update_feet(0.0, 0.0, 0.0, dt, p)
	check(f["right"].is_equal_approx(p["gas"][0]), "first call: foot on the gas at once")
	var t := 0.0
	var last: Vector3 = f["right"]
	var worst := 0.0
	var arrived := -1.0
	while t < 0.4:
		f = m.update_feet(0.0, 1.0, 0.0, dt, p)
		t += dt
		worst = maxf(worst, (f["right"] as Vector3).distance_to(last))
		last = f["right"]
		if arrived < 0.0 and last.is_equal_approx(p["brake"][1]):
			arrived = t
	check(arrived > 0.06 and arrived < DriverMotion.FOOT_MOVE_TIME + 0.03, "foot moves across in about FOOT_MOVE_TIME (%f s)" % arrived)
	check(worst < 0.15 * dt / 0.06, "no jump on the way (%f)" % worst)
	check(f["left"].is_equal_approx(p["left_rest"]), "left foot rests")
	var s := DriverMotion.foot_targets(0.0, 1.0, 0.0, p)
	check(s["right"].is_equal_approx(p["brake"][1]), "static foot_targets kept")


func test_cockpit_parts() -> void:
	var car := CarModel.new().build(Color.RED, false)
	check(car.steering_pivot != null and car.steering_rot != null, "steering wheel in a non-cockpit model")
	for k in ["gas", "brake", "clutch"]:
		var pr: Array = car.pedals[k]
		check(pr[1].y < pr[0].y and pr[1].z < pr[0].z, "%s pressed lower and further forward" % k)
	check(car.pedals["gas"][0].x > car.pedals["brake"][0].x and car.pedals["brake"][0].x > car.pedals["clutch"][0].x, "gas right of brake right of clutch")
	var knob := car.lever_grip(0.5, 1)
	check(knob.x > 0.25 and knob.y > 0.06, "lever right of the seat and above the cushion (%s)" % knob)
	check(car.lever_grip(0.0, 1).is_equal_approx(car.lever_grip(1.0, -1)) and car.lever_grip(0.1, 1).is_equal_approx(car.lever_grip(0.1, -1)), "lever at rest outside the push")
	check(car.lever_grip(0.5, 1).z < car.lever_grip(0.5, -1).z, "up-shift pushes forward")
	var centre := car.steering_pivot.position
	check(car.wheel_rim_point(180.0, 0.0).x < centre.x, "9 o'clock left of the centre")
	check(car.wheel_rim_point(0.0, 0.0).x > centre.x, "3 o'clock right of the centre")
	check(near(car.wheel_rim_point(180.0, 90.0).distance_to(centre), 0.15, 1e-4), "rim 0.15 m from the centre")
	# A point fixed on the rim moves with the turned wheel node.
	for wd in [0.0, 37.0, -90.0, 200.0]:
		car.set_steering_wheel_deg(wd)
		var local := Vector3(cos(deg_to_rad(123.0)), sin(deg_to_rad(123.0)), 0.0) * 0.15
		var via_node: Vector3 = car.steering_pivot.transform * car.steering_rot.transform * local
		check(via_node.is_equal_approx(car.wheel_rim_point(123.0, wd)), "rim point follows the node at %f" % wd)
	# Reach for an adult of about 1.8 m.
	var arm := DriverFigure.UPPER_ARM + DriverFigure.FOREARM
	for side in [[CarModel.SHOULDER_L, 180.0], [CarModel.SHOULDER_R, 0.0]]:
		for a in [side[1] - 90.0, side[1], side[1] + 90.0]:
			check(side[0].distance_to(car.wheel_rim_point(a, 0.0)) < arm, "rim point %f within arm reach" % a)
	check(CarModel.SHOULDER_R.distance_to(car.lever_grip(0.5, 1)) < arm and CarModel.SHOULDER_R.distance_to(car.lever_grip(0.5, -1)) < arm, "lever within arm reach")
	var leg := DriverFigure.THIGH + DriverFigure.SHIN
	for hip in [CarModel.HIP_L, CarModel.HIP_R]:
		for k in ["gas", "brake", "clutch"]:
			for i in 2:
				check(hip.distance_to(car.pedals[k][i]) < leg, "%s within leg reach" % k)
		check(hip.distance_to(car.pedals["left_rest"]) < leg, "left rest within leg reach")
	car.set_pedals(1.0, 0.0, 0.0)
	check(car.pedals["gas"][1].y < car.pedals["gas"][0].y, "pedals after set_pedals")
	# A fully pressed pad stays 0.04 m clear of the firewall's back face.
	var firewall_back := CarModel.pillar_foot_z() + CarModel.FIREWALL_T * 0.5
	car.set_pedals(1.0, 1.0, 1.0)
	for k in ["gas", "brake", "clutch"]:
		var pad := (car.get_node("Pedal_" + k) as Node3D).transform * Transform3D(Basis.IDENTITY, Vector3(0, CarModel.PEDAL_ARM, 0))
		var min_z := INF
		for i in 8:
			var c := Vector3(0.045 if i & 1 else -0.045, 0.06 if i & 2 else -0.06, 0.01 if i & 4 else -0.01)
			min_z = minf(min_z, (pad * c).z)
		check(min_z > firewall_back + 0.04, "%s pad pressed clears the firewall (z %f)" % [k, min_z])
	car.free()


func test_closed_footwell() -> void:
	# The footwell reaches forward to the A-pillar feet and is closed: the
	# cover meets the walls, the firewall and the cowl without a gap.
	var boxes := {}
	for b: Dictionary in CarModel.footwell_boxes():
		boxes[b["name"]] = _box_mi(b["pos"], b["size"], b["basis"])
	var fw: MeshInstance3D = boxes["firewall"]
	var cover: MeshInstance3D = boxes["cover"]
	var foot := CarModel.pillar_foot_z()
	check(near(fw.position.z, foot, 1e-6), "firewall below the A-pillar feet")
	for side in ["wall left", "wall right"]:
		var w: MeshInstance3D = boxes[side]
		var front: float = w.position.z - (w.mesh as BoxMesh).size.z * 0.5
		check(near(front, foot - CarModel.FIREWALL_T * 0.5, 1e-6), "%s reaches the firewall's front face" % side)
	# Seams: points just inside the cover's underside / ends lie in both boxes.
	var csz: Vector3 = (cover.mesh as BoxMesh).size
	# Along each side the cover's underside runs in the wall (at the very back,
	# where it rises above the wall's top, in the cowl); its front end face
	# lies in the firewall and its back end face in the cowl, all across.
	var seam_ok := {"walls": true, "firewall": true, "cowl": true}
	for k in 41:
		var s := lerpf(-csz.z * 0.5, csz.z * 0.5, k / 40.0)
		for x in [-CarModel.WALL_X, CarModel.WALL_X]:
			var p := cover.transform * Vector3(x, -csz.y * 0.5 + 0.002, s)
			var w: MeshInstance3D = boxes["wall left" if x < 0.0 else "wall right"]
			if DriverFigure.box_distance(w, p) > 1e-6 and DriverFigure.box_distance(boxes["cowl"], p) > 1e-6:
				seam_ok["walls"] = false
	for k in 21:
		var x := lerpf(-csz.x * 0.5 + 0.002, csz.x * 0.5 - 0.002, k / 20.0)
		for t in 6:
			var y := lerpf(-csz.y * 0.5 + 0.001, csz.y * 0.5 - 0.005, t / 5.0)
			if DriverFigure.box_distance(fw, cover.transform * Vector3(x, y, -csz.z * 0.5 + 0.0005)) > 1e-6:
				seam_ok["firewall"] = false
			if DriverFigure.box_distance(boxes["cowl"], cover.transform * Vector3(x, y, csz.z * 0.5 - 0.0005)) > 1e-6:
				seam_ok["cowl"] = false
	# Firewall into both walls over its whole height.
	var fsz: Vector3 = (fw.mesh as BoxMesh).size
	for k in 11:
		var y := lerpf(-fsz.y * 0.5 + 0.002, fsz.y * 0.5 - 0.002, k / 10.0)
		for x in [-CarModel.WALL_X, CarModel.WALL_X]:
			if DriverFigure.box_distance(boxes["wall left" if x < 0.0 else "wall right"], fw.transform * Vector3(x, y, 0.0)) > 1e-6:
				seam_ok["walls"] = false
	for k in seam_ok:
		check(seam_ok[k], "no gap between the cover and the %s" % k)
	# The cover's top lies in the line of sight over the cowl's front edge:
	# the eye is not below its plane (it hides no more road than the cowl).
	var top := cover.transform * Vector3(0, csz.y * 0.5, 0)
	check((CarModel.SEAT_EYE - top).dot(cover.transform.basis.y.normalized()) > -1e-4, "the cover hides no more road than the cowl")
	var edge := cover.transform * Vector3(0, csz.y * 0.5, csz.z * 0.5)
	check(near(edge.y, CarModel.COWL_POS.y + CarModel.COWL_SIZE.y * 0.5, 1e-4) and near(edge.z, CarModel.COWL_POS.z - CarModel.COWL_SIZE.z * 0.5, 1e-4), "the cover meets the cowl's top front edge (no step)")
	for b in boxes.values():
		b.free()
	# Eye and head: the eye in the head behind the visor, the head clear of the
	# cage and the fuel tank.
	check(near(CarModel.SEAT_EYE.z, DriverFigure.HEAD_POS.z - 0.1, 1e-6) and CarModel.SEAT_EYE.y == DriverFigure.HEAD_POS.y, "the eye sits in the head")
	var head := _box_mi(DriverFigure.HEAD_POS, DriverFigure.HEAD_SIZE)
	var tank := _box_mi(Vector3(0, 0.62, 1.9), Vector3(0.9, 0.36, 0.26))
	check(not DriverFigure.boxes_overlap(head, tank), "the head clear of the fuel tank")
	var hh := CarModel.HEADER_HALF
	var bars := [[Vector3(-hh, CarModel.HEADER_Y, CarModel.HEADER_Z), Vector3(-hh, CarModel.HEADER_Y, 1.4)],
		[Vector3(hh, CarModel.HEADER_Y, CarModel.HEADER_Z), Vector3(hh, CarModel.HEADER_Y, 1.4)],
		[Vector3(-hh, CarModel.HEADER_Y, 1.4), Vector3(hh, CarModel.HEADER_Y, 1.4)],
		[Vector3(-hh, CarModel.HEADER_Y, 1.4), Vector3(0.4, 0.45, 1.68)],
		[Vector3(-hh, CarModel.HEADER_Y, 1.4), Vector3(-0.52, 0.42, 1.68)],
		[Vector3(hh, CarModel.HEADER_Y, 1.4), Vector3(0.52, 0.42, 1.68)]]
	var nearest := INF
	for bar: Array in bars:
		for k in 41:
			nearest = minf(nearest, DriverFigure.box_distance(head, (bar[0] as Vector3).lerp(bar[1], k / 40.0)))
	check(nearest > 0.1, "the head clear of the cage bars (%.3f m)" % nearest)
	head.free()
	tank.free()


## A box in car space for the driver figure's clearance checks.
func _box_mi(center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.transform = Transform3D(basis, center)
	return mi


## The cockpit parts the driver must not pierce, as boxes in car space:
## seat cushion and back first (the brief's seat), then the closed footwell
## (CarModel.footwell_boxes: tub, firewall, side walls, cover, cowl), steering column, lever stick and knob, pedal pads. The
## moving ones (lever, pads) follow the model's nodes (call again per pose).
func _cockpit_boxes(car: CarModel, boxes: Array) -> Array:
	if boxes.is_empty():
		boxes.append(["seat", _box_mi(CarModel.SEAT_POS, CarModel.SEAT_SIZE)])
		boxes.append(["seat back", _box_mi(CarModel.SEAT_BACK_POS, CarModel.SEAT_BACK_SIZE, Basis(Vector3.RIGHT, deg_to_rad(CarModel.SEAT_BACK_TILT_DEG)))])
		for b: Dictionary in CarModel.footwell_boxes():
			boxes.append([b["name"], _box_mi(b["pos"], b["size"], b["basis"])])
		boxes.append(["column", _box_mi(car.steering_pivot.transform * Vector3(0, 0, -0.175), Vector3(0.04, 0.04, 0.25), car.steering_pivot.transform.basis)])
		boxes.append(["lever", _box_mi(Vector3.ZERO, Vector3(0.02, CarModel.LEVER_LEN, 0.02))])
		boxes.append(["knob", _box_mi(Vector3.ZERO, Vector3(0.05, 0.05, 0.05))])
		for k in ["gas", "brake", "clutch"]:
			boxes.append(["pad " + k, _box_mi(Vector3.ZERO, Vector3(0.09, 0.12, 0.02))])
	var lever := car.lever_pivot.transform
	var i := boxes.size() - 5
	(boxes[i][1] as MeshInstance3D).transform = lever * Transform3D(Basis.IDENTITY, Vector3(0, CarModel.LEVER_LEN * 0.5, 0))
	(boxes[i + 1][1] as MeshInstance3D).transform = lever * Transform3D(Basis.IDENTITY, Vector3(0, CarModel.LEVER_LEN, 0))
	i += 2
	for k in ["gas", "brake", "clutch"]:
		(boxes[i][1] as MeshInstance3D).transform = (car.get_node("Pedal_" + k) as Node3D).transform * Transform3D(Basis.IDENTITY, Vector3(0, CarModel.PEDAL_ARM, 0))
		i += 1
	return boxes


## First clearance problem of the posed figure ("" if none): two figure boxes
## overlapping, a box in a cockpit box, or a box nearer than the rim's tube
## radius (0.016 m) to the rim, or 0.01 m to a spoke.
func _figure_problem(fig: DriverFigure, car: CarModel, boxes: Array) -> String:
	var names: Array = fig.parts.keys()
	for i in names.size():
		var a: MeshInstance3D = fig.parts[names[i]]
		for j in range(i + 1, names.size()):
			if DriverFigure.boxes_overlap(a, fig.parts[names[j]]):
				return "%s overlaps %s" % [names[i], names[j]]
		for b in _cockpit_boxes(car, boxes):
			if DriverFigure.boxes_overlap(a, b[1]):
				return "%s overlaps %s" % [names[i], b[0]]
	var wheel := car.steering_pivot.transform * car.steering_rot.transform
	var pts := PackedVector3Array()
	for k in 120:
		var t := TAU * k / 120.0
		pts.append(wheel * (Vector3(cos(t), sin(t), 0.0) * CarModel.WHEEL_RIM_R))
	var spoke := PackedVector3Array()
	for t in [0.0, PI, PI * 1.5]:
		for k in 12:
			spoke.append(wheel * (Vector3(cos(t), sin(t), 0.0) * lerpf(0.04, CarModel.WHEEL_RIM_R - 0.012, k / 11.0)))
	for n in names:
		var mi: MeshInstance3D = fig.parts[n]
		if (mi.transform * mi.get_aabb().get_center()).distance_to(CarModel.WHEEL_CENTER) > 0.4:
			continue
		for p in pts:
			if DriverFigure.box_distance(mi, p) < 0.016:
				return "%s touches the rim" % n
		for p in spoke:
			if DriverFigure.box_distance(mi, p) < 0.01:
				return "%s touches a spoke" % n
	return ""


func test_driver_figure() -> void:
	var car := CarModel.new().build(Color.RED, false)
	var fig := car.driver
	check(fig.get_parent() == car, "the figure lives in the car model")
	check(fig.parts.has("head") and fig.parts.has("torso") and fig.parts.has("hand_l") and fig.parts.has("foot_r") and fig.parts.has("shin_l"), "parts built")
	var boxes := []
	var dt := 1.0 / 60.0
	var problem := ""
	var hands_ok := true
	var feet_ok := true
	var combos := [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0], [1.0, 0.0, 1.0], [0.0, 1.0, 1.0], [1.0, 1.0, 0.0], [1.0, 1.0, 1.0]]
	var wd := -450.0
	var ci := 0
	# Sweep the wheel both ways in 30 deg steps; each step over a few frames
	# (re-grips run), pedals changing on the way.
	for sweep in [[-450.0, 450.0], [450.0, -450.0]]:
		var step := 30.0 * signf(sweep[1] - sweep[0])
		var target: float = sweep[0]
		while problem == "" and absf(target - sweep[1]) > 1.0:
			target += step
			var c: Array = combos[ci % combos.size()]
			ci += 1
			for f in 10:
				wd = move_toward(wd, target, 6.0)
				fig.pose(wd, c[0], c[1], c[2], 1, dt)
				if problem == "":
					problem = _figure_problem(fig, car, boxes)
					if problem != "":
						problem += " (wheel %.0f, pedals %s)" % [wd, c]
			for h in [["hand_l", fig.motion.grip_l, fig.motion.off_l], ["hand_r", fig.motion.grip_r, fig.motion.off_r]]:
				if h[2] == 0.0:
					var hc: Vector3 = fig.parts[h[0]].transform * fig.parts[h[0]].get_aabb().get_center()
					if hc.distance_to(car.wheel_rim_point(h[1], wd)) > 0.06:
						hands_ok = false
			var feet := [["foot_r", "gas", c[0] if c[0] >= c[1] else 0.0], ["foot_r", "brake", c[1] if c[1] > c[0] else 0.0], ["foot_l", "clutch", c[2]]]
			for ft in feet:
				if ft[2] == 1.0:
					var fc: Vector3 = fig.parts[ft[0]].transform * fig.parts[ft[0]].get_aabb().get_center()
					if fc.distance_to(car.pedals[ft[1]][1]) > 0.05:
						feet_ok = false
	check(problem == "", "no box overlaps another, the cockpit, the rim or a spoke while steering: " + problem)
	check(hands_ok, "holding hands within 0.06 m of their rim point")
	# Hands at home (9 and 3 o'clock, wheel straight): elbows hang below the shoulders.
	var home := CarModel.new().build(Color.RED, false)
	var home_fig := home.driver
	for f in 30:
		home_fig.pose(0.0, 0.0, 0.0, 0.0, 1, dt)
	check(home_fig._elbow[0].y < CarModel.SHOULDER_L.y and home_fig._elbow[1].y < CarModel.SHOULDER_R.y, "elbows below the shoulders with the hands at home")
	home.free()
	check(feet_ok, "feet on their pressed pedal (within 0.05 m)")
	# Shifts up and down at a few wheel angles, checked every frame.
	var gear := 1
	for at in [0.0, 80.0, -170.0, 300.0]:
		for dir in [1, -1]:
			gear += dir
			for f in 30:
				fig.pose(at, 0.5, 0.0, 1.0 if f < 15 else 0.0, gear, dt)
				if problem == "":
					problem = _figure_problem(fig, car, boxes)
					if problem != "":
						problem += " (shift at %.0f, phase %.2f)" % [at, fig.motion.shift_phase()]
	check(problem == "", "no overlaps through gear shifts: " + problem)
	# Half-pressed clutch (left foot on its way) and the right foot moving across.
	for c in [[0.0, 0.0, 0.05], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]]:
		for f in 12:
			fig.pose(0.0, c[0], c[1], c[2], gear, dt)
			if problem == "":
				problem = _figure_problem(fig, car, boxes)
	check(problem == "", "no overlaps while the feet move: " + problem)
	# Random driving: fast and slow steering, pedal values in between, gear
	# changes at any moment (re-grips and shifts overlapping).
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var vel := 0.0
	var ped := [0.0, 0.0, 0.0]
	wd = 0.0
	for f in 900:
		if f % 40 == 0:
			vel = rng.randf_range(-900.0, 900.0) * (1.0 if rng.randf() < 0.5 else 0.3)
			ped = [rng.randf() if rng.randf() < 0.5 else float(rng.randi() % 2), rng.randf() if rng.randf() < 0.3 else 0.0, rng.randf() if rng.randf() < 0.3 else float(rng.randi() % 2)]
		if rng.randf() < 0.02:
			gear = clampi(gear + (1 if rng.randf() < 0.5 else -1), 0, 6)
		wd = clampf(wd + vel / 90.0, -450.0, 450.0)
		fig.pose(wd, ped[0], ped[1], ped[2], gear, 1.0 / 90.0)
		if problem == "":
			problem = _figure_problem(fig, car, boxes)
			if problem != "":
				problem += " (random frame %d)" % f
	check(problem == "", "no overlaps while driving at random: " + problem)
	for b in boxes:
		b[1].free()
	car.free()
	var bare := CarModel.new().build(Color.RED, true)
	var fig2 := bare.driver
	check(not fig2.parts.has("head"), "without head: no head part")
	bare.free()


## Closest distance (m) between the left and the right arm's bone axes (upper
## arm and forearm boxes, end to end).
func _arms_gap(fig: DriverFigure) -> float:
	var segs := [[], []]
	for k in 2:
		var s := "l" if k == 0 else "r"
		for part in ["upper_arm_", "forearm_"]:
			var t: Transform3D = (fig.parts[part + s] as MeshInstance3D).transform
			segs[k].append([t * Vector3(0.0, 0.0, -0.5), t * Vector3(0.0, 0.0, 0.5)])
	var best := INF
	for a: Array in segs[0]:
		for b: Array in segs[1]:
			var cp := Geometry3D.get_closest_points_between_segments(a[0], a[1], b[0], b[1])
			best = minf(best, cp[0].distance_to(cp[1]))
	return best


func test_driver_figure_grip_range() -> void:
	# The standard grip and the thumb grip over -135..+135 deg: no box overlaps,
	# the hands reach their rim points, the arms keep clear of each other.
	var car := CarModel.new().build(Color.RED, false)
	var fig := car.driver
	var dt := 1.0 / 90.0
	var boxes := []
	var problem := ""
	var reach_ok := true
	var gap := INF
	var gap_at := ""
	var r := DriverMotion.GRIP_RANGE_DEG
	for f in _sweep(0.0, [r, 0.0, -r, 0.0], 60.0, dt):
		var wd: float = f[0]
		fig.pose(wd, 0.0, 0.0, 0.0, 0, dt)
		if problem == "":
			problem = _figure_problem(fig, car, boxes)
			if problem != "":
				problem += " (wheel %.0f)" % wd
		for h in [["hand_l", fig.motion.grip_l, fig.motion.off_l], ["hand_r", fig.motion.grip_r, fig.motion.off_r]]:
			var hc: Vector3 = fig.parts[h[0]].transform * fig.parts[h[0]].get_aabb().get_center()
			if h[2] != 0.0 or hc.distance_to(car.wheel_rim_point(h[1], wd)) > 0.06:
				reach_ok = false
		var g := _arms_gap(fig)
		if g < gap:
			gap = g
			gap_at = "wheel %.0f" % wd
	check(problem == "", "standard / thumb grip within the range: no overlaps: " + problem)
	check(reach_ok, "standard / thumb grip within the range: hands on their rim points")
	check(gap > (DriverFigure.UPPER_ARM_T + DriverFigure.FOREARM_T) * 0.5, "standard / thumb grip within the range: arms do not cross (closest %.3f m at %s)" % [gap, gap_at])
	for b in boxes:
		b[1].free()
	car.free()


## Angle (deg) between a forearm box and its palm box (0: wrist straight).
func _wrist_bend(fig: DriverFigure, side: String) -> float:
	var fore: Vector3 = (fig.parts["forearm_" + side] as MeshInstance3D).transform.basis.z.normalized()
	var palm: Vector3 = (fig.parts["hand_" + side] as MeshInstance3D).transform.basis.z.normalized()
	return rad_to_deg(fore.angle_to(-palm))


func test_driver_wrist_line() -> void:
	# At home the palms continue the forearms; over a slow wheel sweep a held
	# hand turns smoothly (no jitter, no jumps).
	var car := CarModel.new().build(Color.RED, false)
	var fig := car.driver
	var dt := 1.0 / 60.0
	for f in 30:
		fig.pose(0.0, 0.0, 0.0, 0.0, 1, dt)
	var bend := Vector2(_wrist_bend(fig, "l"), _wrist_bend(fig, "r"))
	check(bend.x < 15.0 and bend.y < 15.0, "wrists straight at home (bend %.1f / %.1f deg)" % [bend.x, bend.y])
	var w := -200.0
	for f in 30:
		fig.pose(w, 0.0, 0.0, 0.0, 1, dt)
	var last := [null, null]
	var worst := 0.0
	var at := ""
	while w < 200.0:
		w += 0.5
		fig.pose(w, 0.0, 0.0, 0.0, 1, dt)
		for k in 2:
			var side := "l" if k == 0 else "r"
			var off: float = fig.motion.off_l if k == 0 else fig.motion.off_r
			var grip: float = fig.motion.grip_l if k == 0 else fig.motion.grip_r
			if off > 0.0:
				last[k] = null
				continue
			var q := (fig.parts["hand_" + side] as MeshInstance3D).transform.basis.get_rotation_quaternion()
			if last[k] != null and is_equal_approx(last[k][1], grip):
				var per_deg := rad_to_deg((last[k][0] as Quaternion).angle_to(q)) / 0.5
				if per_deg > worst:
					worst = per_deg
					at = "%s hand at wheel %.1f" % [side, w]
			last[k] = [q, grip]
	check(worst < 4.0, "held hands turn smoothly with the wheel (worst %.2f deg per wheel deg, %s)" % [worst, at])
	car.free()


func test_driver_in_model() -> void:
	# Every model but the own cockpit view has a driver with head.
	var other := CarModel.new().build(Color.RED, false)
	check(other.driver != null and other.driver.get_parent() == other, "a rival model has a driver")
	check(other.driver.parts.has("head"), "a rival's driver has a head")
	var own := CarModel.new().build(Color.RED, true)
	check(own.driver != null and not own.driver.parts.has("head"), "the own cockpit driver has no head")
	var outside := CarModel.new().build(Color.RED, true, true)
	check(outside.driver.parts.has("head") and outside.dashboard_anchor != null, "own car seen from outside: cockpit parts and a head")
	outside.free()
	# drive(): wheel turned, pedals pressed, a gear change starts a shift.
	var dt := 1.0 / 60.0
	own.drive(90.0, 1.0, 0.0, 0.0, 0, dt)
	check(absf(own.steering_rot.rotation.z + deg_to_rad(90.0)) < 1e-4, "drive turns the steering wheel")
	check(own.driver.motion.shift_phase() < 0.0, "no shift without a gear change")
	own.drive(90.0, 1.0, 0.0, 0.0, 1, dt)
	check(own.driver.motion.shift_phase() >= 0.0 and own.driver.motion.shift_dir() == 1, "a gear change starts an up-shift")
	# Rivals and the ghost: their wheel turns over the player's range.
	check(absf(CarModel.wheel_deg_for(deg_to_rad(15.0), 30.0, 900.0) - 225.0) < 1e-3, "half lock = a quarter of the range")
	check(absf(CarModel.wheel_deg_for(-deg_to_rad(30.0), 30.0, 900.0) + 450.0) < 1e-3, "full lock left = half the range")
	own.free()
	other.free()


## Share of the dashboard panel (0..1) that the arm and hand of one side cover,
## seen from SEAT_EYE: every box projected onto the panel's plane.
func _dash_covered(car: CarModel, side: String) -> float:
	# Panel in the anchor's plane: Dashboard.SIZE * DISPLAY_SCALE around
	# (0, -(OLD_HEIGHT - SIZE.y) / 2) (Dashboard itself needs autoloads).
	var half := Vector2(0.42, 0.42 * 140.0 / 640.0) * 0.8 * 0.5
	var mid := Vector2(0.0, -(0.138 - 0.42 * 140.0 / 640.0) * 0.5)
	var panel := PackedVector2Array([mid + Vector2(-half.x, -half.y), mid + Vector2(half.x, -half.y), mid + half, mid + Vector2(-half.x, half.y)])
	var to_anchor := car.dashboard_anchor.transform.affine_inverse()
	var eye := to_anchor * CarModel.SEAT_EYE
	var area := 0.0
	for key: String in car.driver.parts:
		if not (key.begins_with("hand_") or key.begins_with("finger_") or key.begins_with("thumb_") or key.contains("arm_")):
			continue
		if not (key.ends_with("_" + side) or key.contains("_" + side + "_")):
			continue
		var mi: MeshInstance3D = car.driver.parts[key]
		var bb := mi.get_aabb()
		var flat := PackedVector2Array()
		for c in 8:
			var p := to_anchor * (car.driver.transform * (mi.transform * bb.get_endpoint(c)))
			# ray from the eye through the corner onto the plane z = 0
			var t := eye.z / (eye.z - p.z)
			var hit := eye + (p - eye) * t
			flat.append(Vector2(hit.x, hit.y))
		var hull := Geometry2D.convex_hull(flat)
		for poly in Geometry2D.intersect_polygons(hull, panel):
			var a := 0.0
			for i in poly.size():
				a += poly[i].cross(poly[(i + 1) % poly.size()])
			area += absf(a) * 0.5
	return area / (4.0 * half.x * half.y)


func test_ghost_driver_hidden() -> void:
	# A ghost hidden near the eyes skips posing its driver; seen, it drives.
	var d := LapDrive.new()
	for k in 4:
		d.add({"t": k * 0.1, "pos": Vector3(0, 1, -3.0 * k), "rot": Quaternion.IDENTITY,
			"vel": Vector3(0, 0, -30), "angvel": Vector3.ZERO, "steer": 1.0, "throttle": 1.0, "brake": 0.0, "airborne": false,
			"boosting": false, "reverse": false, "held": false, "state": "racing", "boost": 1, "crack": 0.0, "holes": 0})
	var ghost := GhostCar.new(TrackPath.new(TrackLibrary.get_def("first_flight")), Color.WHITE, 0.4)
	ghost.restart(d)
	var rot := ghost._model.steering_rot
	ghost.show_at(0.05, Vector3(0, 1, -1.5), 1.0 / 60.0)
	check(not ghost.visible and rot.rotation.z == 0.0, "a hidden ghost's driver is not posed")
	ghost.show_at(0.05, Vector3(0, 1, 50.0), 1.0 / 60.0)
	check(ghost.visible and absf(rot.rotation.z) > 0.1, "a seen ghost's driver turns the wheel")
	ghost.free()


func test_driver_clear_of_dashboard() -> void:
	# A hand holding the wheel never covers the dashboard, whatever the angle
	# (a hand lifted for a re-grip may cross a corner for a moment).
	var car := CarModel.new().build(Color.RED, true)
	var worst := 0.0
	var at := ""
	var path := []
	var w := 0.0
	for target in [200.0, -200.0, 0.0]:
		while absf(target - w) > 0.01:
			w = move_toward(w, target, 2.0)
			path.append(w)
	for wd: float in path:
		car.drive(wd, 0.5, 0.0, 0.0, 0, 1.0 / 60.0)
		for side in ["l", "r"]:
			var off: float = car.driver.motion.off_l if side == "l" else car.driver.motion.off_r
			if off > 0.0:
				continue
			var cov := _dash_covered(car, side)
			if cov > worst:
				worst = cov
				at = "%s hand at wheel %.0f deg" % [side, wd]
	check(worst < 0.01, "held hands leave the dashboard clear (worst %.3f, %s)" % [worst, at])
	car.free()
