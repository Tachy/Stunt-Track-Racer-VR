class_name GapMask
extends RefCounted
## Cuts deleted pieces out of a built road (TrackNode): every triangle whose
## centroid is nearest to a centre sample of a deleted piece is dropped.
## Works on a node outside the scene tree (worker thread). Only MeshInstance3D
## nodes with an ArrayMesh are touched; lights, bodies and collision shapes are
## left alone (the editor build has no physics bodies).

const CELL := 20.0


## `gone` holds piece indices of `path`, the path the node was built from.
## Apply it to the TrackNode only, not to the environment around it.
static func cut_out(node: Node3D, path: TrackPath, gone: PackedInt32Array) -> void:
	if gone.is_empty() or path.n == 0:
		return
	var grid := _grid(path)
	var gone_set := {}
	for g in gone:
		gone_set[g] = true
	_cut_below(node, Transform3D.IDENTITY, path, grid, gone_set)


static func _cell_of(v: Vector3) -> Vector3i:
	return Vector3i(floori(v.x / CELL), floori(v.y / CELL), floori(v.z / CELL))


static func _grid(path: TrackPath) -> Dictionary:
	var grid := {}
	for i in path.n:
		var c := _cell_of(path.center[i])
		if not grid.has(c):
			grid[c] = PackedInt32Array()
		grid[c].append(i)
	return grid


## Index of the centre sample nearest to v (lowest index wins a tie).
static func _nearest(path: TrackPath, grid: Dictionary, v: Vector3) -> int:
	var c0 := _cell_of(v)
	var best := -1
	var best_d := INF
	var r := 0
	while true:
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				for dz in range(-r, r + 1):
					if maxi(absi(dx), maxi(absi(dy), absi(dz))) != r:
						continue    # only the new shell
					var cell: Variant = grid.get(c0 + Vector3i(dx, dy, dz))
					if cell == null:
						continue
					for i in (cell as PackedInt32Array):
						var d := v.distance_squared_to(path.center[i])
						if d < best_d or (d == best_d and i < best):
							best_d = d
							best = i
		# everything not searched yet is farther than r * CELL
		if best >= 0 and sqrt(best_d) <= r * CELL:
			return best
		r += 1
		if r > 64:    # far off the road: brute force
			for i in path.n:
				var d := v.distance_squared_to(path.center[i])
				if d < best_d:
					best_d = d
					best = i
			return best
	return best


static func _cut_below(n: Node, to_node: Transform3D, path: TrackPath, grid: Dictionary, gone: Dictionary) -> void:
	for ch in n.get_children():
		var t := to_node
		if ch is Node3D:
			t = to_node * (ch as Node3D).transform
		if ch is MeshInstance3D and ch.mesh is ArrayMesh:
			_cut_mesh(ch, t, path, grid, gone)
		_cut_below(ch, t, path, grid, gone)


static func _cut_mesh(mi: MeshInstance3D, to_node: Transform3D, path: TrackPath, grid: Dictionary, gone: Dictionary) -> void:
	var src := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var changed := false
	for s in src.get_surface_count():
		if src.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			_copy_surface(src, s, out)
			continue
		var arr := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var corners := idx.size() if not idx.is_empty() else verts.size()
		var keep := PackedInt32Array()    # kept vertex indices (de-indexed)
		for t in range(0, corners - corners % 3, 3):
			var a := idx[t] if not idx.is_empty() else t
			var b := idx[t + 1] if not idx.is_empty() else t + 1
			var c := idx[t + 2] if not idx.is_empty() else t + 2
			var centroid := to_node * ((verts[a] + verts[b] + verts[c]) / 3.0)
			if gone.has(path.piece_of[_nearest(path, grid, centroid)]):
				changed = true
			else:
				keep.append_array([a, b, c])
		if keep.size() == corners and idx.is_empty():
			_copy_surface(src, s, out)
			continue
		if keep.is_empty():
			continue    # surface left empty: dropped
		var new_arr := []
		new_arr.resize(Mesh.ARRAY_MAX)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			var a_k: Variant = arr[k]
			if a_k == null or a_k.size() != verts.size():
				continue
			var picked: Variant = a_k.duplicate()
			picked.resize(keep.size())
			for q in keep.size():
				picked[q] = a_k[keep[q]]
			new_arr[k] = picked
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arr)
		out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(s))
	if changed:
		mi.mesh = out


static func _copy_surface(src: ArrayMesh, s: int, out: ArrayMesh) -> void:
	out.add_surface_from_arrays(src.surface_get_primitive_type(s), src.surface_get_arrays(s))
	out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(s))
