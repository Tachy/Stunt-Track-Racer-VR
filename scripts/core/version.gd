class_name GameVersion
## The game's version. release-please sets it in its release PR (the marker
## comment below must stay on the line); tools/build.ps1 stamps it into the
## exported exe. The race server tells which version is needed (UpdateCheck).

const VERSION := "0.5.1" # x-release-please-version


## Is version a ("1.2.3", what follows is ignored) older than b? Not if one
## of them is no version.
static func is_older(a: String, b: String) -> bool:
	var x := _numbers(a)
	var y := _numbers(b)
	return not x.is_empty() and not y.is_empty() and x < y


static func _numbers(v: String) -> Array:
	var r := RegEx.create_from_string("^v?(\\d{1,6})\\.(\\d{1,6})\\.(\\d{1,6})(?!\\d)").search(v)
	return [int(r.get_string(1)), int(r.get_string(2)), int(r.get_string(3))] if r else []
