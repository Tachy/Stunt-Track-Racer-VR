class_name Standings
## Order of a field: the finished cars by their time, then those under way by
## their progress, the wrecked ones last.


## cars: [{finish: race time (-1: not finished), progress, out: bool}].
## Returns their indices, the leader first.
static func order(cars: Array) -> Array:
	var ids := range(cars.size())
	ids.sort_custom(func(a: int, b: int) -> bool: return _before(cars[a], cars[b]))
	return ids


static func _before(a: Dictionary, b: Dictionary) -> bool:
	var fa: float = a["finish"]
	var fb: float = b["finish"]
	if fa >= 0.0 or fb >= 0.0:
		return fa >= 0.0 and (fb < 0.0 or fa < fb)
	if a["out"] != b["out"]:
		return b["out"]
	return a["progress"] > b["progress"]
