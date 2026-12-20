class_name LobbyNotices
extends RefCounted
## What is news in the LOBBY the server sends (player count, open races):
## somebody came online, somebody offers a race. No UI, no autoloads: tested
## headless.

const MAX_WAITING := 3
## A count reached within the last so many seconds is nothing new: somebody
## lost the connection and is back.
const COUNT_MEMORY := 30.0

var _waiting: Array = []       # notices not shown yet, oldest first
var _known := {}               # open races seen already
var _count := -1               # players at the last lobby (-1: none yet)
var _past: Array = []          # [count, until when it held]


## The next lobby tells who is there already, not who has just come (signed
## in anew, or no lobby watched for a while).
func restart() -> void:
	_count = -1
	_past.clear()
	_waiting.clear()


## A LOBBY arrived at time now (s): count players online (with us), offers
## [{id, name, track, ...}]. mute_offers: the open races are on the screen anyway.
func lobby(count: int, offers: Array, now: float, mute_offers := false) -> void:
	var open := {}
	var fresh: Array = []
	for o in offers:
		var key := [o["id"], o["name"], o["track"]]
		open[key] = true
		if not _known.has(key):
			_known[key] = true
			if not mute_offers:
				fresh.append({"kind": "offer", "id": o["id"], "name": o["name"], "track": o["track"], "key": key})
	_waiting = _waiting.filter(func(n): return n["kind"] != "offer" or (open.has(n["key"]) and not mute_offers))
	_past = _past.filter(func(p): return now - float(p[1]) <= COUNT_MEMORY)
	if _count >= 0 and count != _count:
		var highest := _count
		for p in _past:
			highest = maxi(highest, p[0])
		if count > highest:
			_waiting = _waiting.filter(func(n): return n["kind"] != "joined")     # one with the latest count
			_waiting.append({"kind": "joined", "count": count})
		_past.append([_count, now])
	_count = count
	_waiting.append_array(fresh)     # first who came, then what they offer
	while _waiting.size() > MAX_WAITING:
		var drop := 0
		for i in _waiting.size():
			if _waiting[i]["kind"] == "offer":
				drop = i
				break
		_waiting.remove_at(drop)


## The notice to show next, {} if there is none.
func next() -> Dictionary:
	return _waiting.pop_front() if not _waiting.is_empty() else {}
