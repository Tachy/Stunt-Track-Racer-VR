class_name NetCodec
extends RefCounted
## Binary encoding of the online protocol (docs/net-protocol.md). Mirrors
## server/protocol.go; both are checked against server/testdata/*.hex.
## No autoload references, so the headless tests can use it.

const MAGIC := 0xB1
const VERSION := 6
## Places in a room, and the driver of a car that a player drives.
const MAX_CARS := 9
const HUMAN := 255
## Race rules byte (set by whoever offers the race): super league (reserved;
## the game has one car class now and always sends false), flight
## pitch assist switched off.
const RULE_SUPER := 1
const RULE_NO_PITCH_ASSIST := 2
const HEADER_SIZE := 10
const STATE_SIZE := 36
const MAX_STR := 32
const DEFAULT_PORT := 27015
## A shared track goes in TRACK events of at most TRACK_PART bytes, at most
## TRACK_PARTS of them.
const TRACK_PART := 1000
const TRACK_PARTS := 16

# packet types
const HELLO := 1
const WELCOME := 2
const PING := 3
const PONG := 4
const STATE := 5
const EVENT := 6
const ACK := 7
const BYE := 8
# outside a session and the same in every protocol version (UpdateCheck)
const ASK_VERSION := 9
const VERSION_NEEDED := 10

# reliable events
const EV_JOIN := 1
const EV_ROOM := 2
const EV_MATCH := 3
const EV_READY := 4
const EV_START := 5
const EV_LAP := 6
const EV_FINISH := 7
const EV_WRECKED := 8
const EV_LEAVE := 9
const EV_OPP := 10
const EV_RESULT := 11
const EV_ERROR := 12
const EV_WATCH := 13
const EV_LOBBY := 14
const EV_OFFER := 15
const EV_TAKE := 16
const EV_TRACK := 17
const EV_GO := 18
const EV_HOST := 19
# leaderboards
const EV_ASK_BOARD := 20
const EV_BOARD := 21
const EV_RECORD := 22
const EV_PLACE := 23
const EV_DRIVE := 24
const EV_ASK_DRIVE := 25
const EV_FORGET := 26
# who is online
const EV_DOING := 27
const EV_ASK_PLAYERS := 28
const EV_PLAYERS := 29
## What a player is doing: the game tells the first ones, the server knows
## the last three itself.
enum Doing { UNKNOWN, MENU, SINGLEPLAYER, LEAGUE, EDITOR, OFFER, WAITING, RACE }

## What becomes of a lap (EV_PLACE).
const PLACE_SEND := 0      # it would get onto the list: the drive, please
const PLACE_ON := 1
const PLACE_SLOW := 2
const PLACE_REFUSED := 3
const PLACE_LATER := 4
const KEY_SIZE := 16

const JOIN_QUICK := 0
const JOIN_CREATE := 1
const JOIN_CODE := 2

# ERROR codes
const ERR_ROOM_NOT_FOUND := 1
const ERR_ROOM_FULL := 2
const ERR_VERSION := 3
const ERR_OFFER_GONE := 4
const ERR_ROOM_CLOSED := 5
## Not on the wire: the shared track of a MATCH did not arrive or is broken.
const ERR_NO_TRACK := 100

## Race states in STATE packets (index = wire value).
const RACE_STATES := ["hold", "racing", "falling", "craned", "finished", "wrecked"]
const SQRT1_2 := 0.70710678118654752


## "host", "host:port", "1.2.3.4:27015" -> [host, port]; the port defaults
## to DEFAULT_PORT. Host "" if nothing usable was entered.
static func parse_address(address: String) -> Array:
	var a := address.strip_edges()
	for prefix in ["udp://", "http://", "https://"]:
		if a.begins_with(prefix):
			a = a.substr(prefix.length())
	a = a.trim_suffix("/")
	var port := DEFAULT_PORT
	if a.count(":") == 1:
		var parts := a.split(":")
		a = parts[0]
		if parts[1].is_valid_int() and int(parts[1]) > 0 and int(parts[1]) < 65536:
			port = int(parts[1])
	return [a, port]


# --- header ------------------------------------------------------------------------

static func packet(type: int, seq: int, ack: int, token: int, payload := PackedByteArray()) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(MAGIC)
	b.put_u8(type)
	b.put_u16(seq & 0xFFFF)
	b.put_u16(ack & 0xFFFF)
	b.put_u32(token & 0xFFFFFFFF)
	b.put_data(payload)
	return b.data_array


## {type, seq, ack, token, body: StreamPeerBuffer at the payload} or {} if
## the packet is not ours.
static func parse(data: PackedByteArray) -> Dictionary:
	if data.size() < HEADER_SIZE or data[0] != MAGIC:
		return {}
	var b := StreamPeerBuffer.new()
	b.data_array = data
	b.seek(1)
	var h := {"type": b.get_u8(), "seq": b.get_u16(), "ack": b.get_u16(), "token": b.get_u32()}
	h["body"] = b
	return h


## true when sequence number a is newer than b (with 16-bit wrap-around).
static func seq_newer(a: int, b: int) -> bool:
	var d := (a - b) & 0xFFFF
	return d != 0 and d < 0x8000


# --- primitives --------------------------------------------------------------------

static func put_str(b: StreamPeerBuffer, s: String) -> void:
	var bytes := s.to_utf8_buffer()
	while bytes.size() > MAX_STR:
		s = s.left(s.length() - 1)
		bytes = s.to_utf8_buffer()
	b.put_u8(bytes.size())
	b.put_data(bytes)


static func get_str(b: StreamPeerBuffer) -> String:
	var n := b.get_u8()
	if n == 0 or b.get_available_bytes() < n:
		return ""
	var r: Array = b.get_data(n)
	return (r[1] as PackedByteArray).get_string_from_utf8()


static func put_i24(b: StreamPeerBuffer, v: int) -> void:
	v = clampi(v, -0x800000, 0x7FFFFF) & 0xFFFFFF
	b.put_u8(v & 0xFF)
	b.put_u8((v >> 8) & 0xFF)
	b.put_u8((v >> 16) & 0xFF)


static func get_i24(b: StreamPeerBuffer) -> int:
	var v := b.get_u8() | (b.get_u8() << 8) | (b.get_u8() << 16)
	return v - 0x1000000 if v & 0x800000 else v


static func put_color(b: StreamPeerBuffer, c: Color) -> void:
	b.put_u8(c.r8)
	b.put_u8(c.g8)
	b.put_u8(c.b8)


static func get_color(b: StreamPeerBuffer) -> Color:
	return Color8(b.get_u8(), b.get_u8(), b.get_u8())


static func put_code(b: StreamPeerBuffer, code: String) -> void:
	var c := (code.to_upper() + "    ").left(4).to_ascii_buffer()
	b.put_data(c)


static func get_code(b: StreamPeerBuffer) -> String:
	var r: Array = b.get_data(4)
	return (r[1] as PackedByteArray).get_string_from_ascii().strip_edges()


## Rotation as "smallest three": index of the largest component (dropped,
## made positive) in bits 30-31, the other three in 10 bits each.
static func pack_quat(q: Quaternion) -> int:
	q = q.normalized()
	var c := [q.x, q.y, q.z, q.w]
	var big := 0
	for i in range(1, 4):
		if absf(c[i]) > absf(c[big]):
			big = i
	var sgn := -1.0 if c[big] < 0.0 else 1.0
	var bits := big << 30
	var shift := 20
	for i in 4:
		if i == big:
			continue
		var v := clampi(roundi((float(c[i]) * sgn / SQRT1_2 + 1.0) * 0.5 * 1023.0), 0, 1023)
		bits |= v << shift
		shift -= 10
	return bits


static func unpack_quat(bits: int) -> Quaternion:
	var big := (bits >> 30) & 3
	var c := [0.0, 0.0, 0.0, 0.0]
	var shift := 20
	var sum := 0.0
	for i in 4:
		if i == big:
			continue
		var v := float((bits >> shift) & 1023) / 1023.0 * 2.0 - 1.0
		c[i] = v * SQRT1_2
		sum += c[i] * c[i]
		shift -= 10
	c[big] = sqrt(maxf(0.0, 1.0 - sum))
	return Quaternion(c[0], c[1], c[2], c[3]).normalized()


# --- car state ---------------------------------------------------------------------

## s: {t (s), pos, rot (Quaternion), vel, angvel, steer (-1..1), throttle,
## brake, boosting, reverse, held, airborne, chute (both optional), state (RACE_STATES),
## boost, crack, holes}
static func encode_state(s: Dictionary) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u32(clampi(roundi(float(s["t"]) * 1000.0), 0, 0xFFFFFFFF))
	var p: Vector3 = s["pos"]
	for k in 3:
		put_i24(b, roundi(p[k] * 1000.0))
	b.put_u32(pack_quat(s["rot"]))
	var v: Vector3 = s["vel"]
	for k in 3:
		b.put_16(clampi(roundi(v[k] * 100.0), -32768, 32767))
	var w: Vector3 = s["angvel"]
	for k in 3:
		b.put_16(clampi(roundi(w[k] * 1000.0), -32768, 32767))
	b.put_8(clampi(roundi(float(s["steer"]) * 127.0), -127, 127))
	b.put_u8(clampi(roundi(float(s["throttle"]) * 255.0), 0, 255))
	b.put_u8(clampi(roundi(float(s["brake"]) * 255.0), 0, 255))
	var flags := (1 if s["boosting"] else 0) | (2 if s["reverse"] else 0) | (4 if s["held"] else 0)
	flags |= 8 if s.get("airborne", false) else 0
	flags |= 128 if s.get("chute", false) else 0
	flags |= maxi(RACE_STATES.find(s["state"]), 0) << 4
	b.put_u8(flags)
	b.put_u8(clampi(int(s["boost"]), 0, 255))
	b.put_u8(clampi(roundi(float(s["crack"]) * 255.0), 0, 255))
	b.put_u8(clampi(int(s["holes"]), 0, 255))
	return b.data_array


## The STATE payload at the buffer position, or {} if too short.
static func decode_state(b: StreamPeerBuffer) -> Dictionary:
	if b.get_available_bytes() < STATE_SIZE:
		return {}
	var s := {}
	s["t"] = b.get_u32() / 1000.0
	s["pos"] = Vector3(get_i24(b), get_i24(b), get_i24(b)) / 1000.0
	s["rot"] = unpack_quat(b.get_u32())
	s["vel"] = Vector3(b.get_16(), b.get_16(), b.get_16()) / 100.0
	s["angvel"] = Vector3(b.get_16(), b.get_16(), b.get_16()) / 1000.0
	s["steer"] = b.get_8() / 127.0
	s["throttle"] = b.get_u8() / 255.0
	s["brake"] = b.get_u8() / 255.0
	var flags := b.get_u8()
	s["boosting"] = flags & 1 != 0
	s["reverse"] = flags & 2 != 0
	s["held"] = flags & 4 != 0
	s["airborne"] = flags & 8 != 0
	s["chute"] = flags & 128 != 0
	s["state"] = RACE_STATES[mini((flags >> 4) & 7, RACE_STATES.size() - 1)]
	s["boost"] = b.get_u8()
	s["crack"] = b.get_u8() / 255.0
	s["holes"] = b.get_u8()
	return s


## States of several cars in one packet: {place: state}.
static func encode_states(states: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	for k in states:
		out.append(k)
		out.append_array(encode_state(states[k]))
	return out


static func decode_states(b: StreamPeerBuffer) -> Dictionary:
	var out := {}
	while b.get_available_bytes() > STATE_SIZE:
		var k := b.get_u8()
		out[k] = decode_state(b)
	return out


# --- client -> server payloads -----------------------------------------------------

static func encode_hello(player_name: String, color: Color) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(VERSION)
	put_color(b, color)
	put_str(b, player_name)
	return b.data_array


static func encode_ping(client_ms: int) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u32(client_ms & 0xFFFFFFFF)
	return b.data_array


## Event payload: u16 id, u8 kind, data.
static func encode_event(id: int, kind: int, data := PackedByteArray()) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u16(id & 0xFFFF)
	b.put_u8(kind)
	b.put_data(data)
	return b.data_array


static func ev_join(mode: int, code: String, track: String, super_league: bool, pitch_assist := true) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(mode)
	put_code(b, code)
	put_str(b, track)
	b.put_u8(rules(super_league, pitch_assist))
	return b.data_array


static func rules(super_league: bool, pitch_assist: bool) -> int:
	return (RULE_SUPER if super_league else 0) | (0 if pitch_assist else RULE_NO_PITCH_ASSIST)


## Adds super / pitch_assist to a dictionary decoded with a rules byte.
static func _put_rules(d: Dictionary, r: int) -> Dictionary:
	d["super"] = r & RULE_SUPER != 0
	d["pitch_assist"] = r & RULE_NO_PITCH_ASSIST == 0
	return d


static func ev_doing(doing: int, track: String) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(doing)
	put_str(b, track)
	return b.data_array


static func ev_watch(on: bool) -> PackedByteArray:
	return PackedByteArray([1 if on else 0])


## size: cars in the race; fill: computer drivers take the free places.
static func ev_offer(track: String, super_league: bool, pitch_assist := true, size := 2, fill := false) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	put_str(b, track)
	b.put_u8(rules(super_league, pitch_assist))
	b.put_u8(size)
	b.put_u8(1 if fill else 0)
	return b.data_array


## The host starts, with these computer drivers (Drivers) on offer.
static func ev_go(drivers: Array) -> PackedByteArray:
	var b := PackedByteArray([drivers.size()])
	for d in drivers:
		b.append(d)
	return b


static func ev_take(offer_id: int) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u16(offer_id & 0xFFFF)
	return b.data_array


## Part of a shared track (TrackLibrary.share_data).
static func ev_track(part: int, parts: int, data: PackedByteArray) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(part)
	b.put_u8(parts)
	b.put_u16(data.size())
	b.put_data(data)
	return b.data_array


# leaderboards: hash = LapRecords.track_hash, key = Leaderboard.key

static func _put_list(b: StreamPeerBuffer, track: String, super_league: bool, hash: String) -> void:
	put_str(b, track)
	b.put_u8(1 if super_league else 0)
	b.put_data(hash.hex_decode())


static func ev_ask_board(track: String, super_league: bool, hash: String, key: PackedByteArray) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	_put_list(b, track, super_league, hash)
	b.put_data(key)
	return b.data_array


static func ev_record(track: String, super_league: bool, hash: String, key: PackedByteArray, time: float, no_assist: bool, parts: int) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	_put_list(b, track, super_league, hash)
	b.put_data(key)
	b.put_u32(roundi(time * 1000.0))
	b.put_u8(1 if no_assist else 0)
	b.put_u16(parts)
	return b.data_array


static func drive_parts(size: int) -> int:
	return ceili(size / float(TRACK_PART))


static func ev_drive(part: int, parts: int, data: PackedByteArray) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u16(part)
	b.put_u16(parts)
	b.put_u16(data.size())
	b.put_data(data)
	return b.data_array


static func ev_ask_drive(track: String, super_league: bool, hash: String, entry_id: int) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	_put_list(b, track, super_league, hash)
	b.put_u32(entry_id)
	return b.data_array


static func ev_lap(slot: int, laps: int, race_s: float) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(slot)
	b.put_u8(laps)
	b.put_u32(maxi(roundi(race_s * 1000.0), 0))
	return b.data_array


static func ev_wrecked(slot: int) -> PackedByteArray:
	return PackedByteArray([slot])


static func ev_finish(slot: int, race_s: float, best_s: float) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u8(slot)
	b.put_u32(maxi(roundi(race_s * 1000.0), 0))
	b.put_u32(maxi(roundi(best_s * 1000.0), 0))
	return b.data_array


# --- server -> client payloads -----------------------------------------------------

## WELCOME / PONG / EVENT bodies as dictionaries ({} if malformed).
static func decode_welcome(b: StreamPeerBuffer) -> Dictionary:
	if b.get_available_bytes() < 8:
		return {}
	return {"token": b.get_u32(), "server_ms": b.get_u32()}


static func decode_pong(b: StreamPeerBuffer) -> Dictionary:
	if b.get_available_bytes() < 8:
		return {}
	return {"client_ms": b.get_u32(), "server_ms": b.get_u32()}


## Cars of a line-up or players of a room: [{driver (HUMAN or an index into
## Drivers), name, color}].
static func get_cars(b: StreamPeerBuffer) -> Array:
	var out := []
	for i in b.get_u8():
		if b.get_available_bytes() < 5:
			break
		out.append({"driver": b.get_u8(), "name": get_str(b), "color": get_color(b)})
	return out


static func decode_event(b: StreamPeerBuffer) -> Dictionary:
	if b.get_available_bytes() < 3:
		return {}
	var e := {"id": b.get_u16(), "kind": b.get_u8()}
	match e["kind"]:
		EV_ROOM:
			# a waiting room: who is there; host: we opened it
			e["code"] = get_code(b)
			e["track"] = get_str(b)
			_put_rules(e, b.get_u8())
			e["size"] = b.get_u8()
			e["fill"] = b.get_u8() != 0
			e["host"] = b.get_u8() != 0
			e["cars"] = get_cars(b)
		EV_MATCH:
			# the line-up; slot: our place, host: of the game that drives the computer cars
			e["slot"] = b.get_u8()
			e["host"] = b.get_u8()
			e["track"] = get_str(b)
			_put_rules(e, b.get_u8())
			e["cars"] = get_cars(b)
		EV_HOST:
			e["host"] = b.get_u8()
		EV_START:
			e["drop_ms"] = b.get_u32()
		EV_OPP:
			e["slot"] = b.get_u8()
			e["what"] = b.get_u8()
			e["laps"] = b.get_u8()
			e["ms"] = b.get_u32()
		EV_RESULT:
			# places in the order of the race, the first `settled` of them final
			e["settled"] = b.get_u8()
			var order := []
			for i in mini(b.get_u8(), b.get_available_bytes()):
				order.append(b.get_u8())
			e["order"] = order
		EV_ERROR:
			e["code"] = b.get_u8()
		EV_LOBBY:
			# open races: [{id, name, color, track, super, pitch_assist, players, size, fill}], oldest first
			e["online"] = b.get_u16()
			var offers := []
			for i in b.get_u8():
				if b.get_available_bytes() < 2:
					break
				var o := {"id": b.get_u16(), "name": get_str(b), "color": get_color(b), "track": get_str(b)}
				_put_rules(o, b.get_u8())
				o["players"] = b.get_u8()
				o["size"] = b.get_u8()
				o["fill"] = b.get_u8() != 0
				offers.append(o)
			e["offers"] = offers
		EV_PLAYERS:
			# the others online: [{name, color, doing, track, offer}]; name "":
			# an older game; offer: id of its open race, 0: none
			e["online"] = b.get_u16()
			var players := []
			for i in b.get_u8():
				if b.get_available_bytes() < 8:
					break
				players.append({"name": get_str(b), "color": get_color(b), "doing": b.get_u8(), "track": get_str(b), "offer": b.get_u16()})
			e["players"] = players
		EV_BOARD:
			# the first lines of a list; place, time: the player's own (0: none)
			e["track"] = get_str(b)
			e["super"] = b.get_u8() != 0
			e["count"] = b.get_u16()
			e["place"] = b.get_u16()
			e["time"] = b.get_u32() / 1000.0
			var lines := []
			for i in b.get_u8():
				if b.get_available_bytes() < 10:
					break
				var l := {"id": b.get_u32(), "name": get_str(b), "time": b.get_u32() / 1000.0}
				var flags := b.get_u8()
				l["no_assist"] = flags & 1 != 0
				l["own"] = flags & 2 != 0
				lines.append(l)
			e["lines"] = lines
		EV_PLACE:
			e["track"] = get_str(b)
			e["super"] = b.get_u8() != 0
			e["status"] = b.get_u8()
			e["place"] = b.get_u16()
			e["count"] = b.get_u16()
		EV_DRIVE:
			e["part"] = b.get_u16()
			e["parts"] = b.get_u16()
			var size := b.get_u16()
			var got: Array = b.get_data(mini(size, b.get_available_bytes()))
			e["data"] = got[1]
		EV_TRACK:
			e["part"] = b.get_u8()
			e["parts"] = b.get_u8()
			var n := b.get_u16()
			var r: Array = b.get_data(mini(n, b.get_available_bytes()))
			e["data"] = r[1] if r[1].size() == n else PackedByteArray()
	return e
