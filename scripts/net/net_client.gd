extends Node
## Online connection (autoload "Net"): UDP session with the race server,
## clock sync, reliable events and the car state stream. Idle until
## connect_to(). Protocol: docs/net-protocol.md, encoding: NetCodec.

signal welcomed
signal room_changed                       # room
signal room_closed                        # the host gave up, or we were too slow
signal lobby_changed                      # players_online / offers
signal players_changed                    # players
signal matched(info: Dictionary)          # {slot, host, track, pitch_assist, cars}
                                          # (a shared track: track = TrackLibrary.SHARED_ID)
signal start_at(server_s: float)          # drop time on the server clock
signal opponent_event(slot: int, what: int, laps: int, race_s: float)
signal host_changed(slot: int)
signal result_received(order: Array, settled: int)
signal failed(code: int)                  # NetCodec ERROR codes
signal disconnected(reason: String)

const RESEND := 0.1
const HELLO_RESEND := 0.5
const PING_INTERVAL := 0.5
const TIMEOUT := 5.0
const CLOCK_SAMPLES := 8

## offline, connecting, online
var status := "offline"
var token := 0
var slot := -1
var match_info := {}
## The waiting room we are in (NetCodec EV_ROOM), {} outside.
var room := {}
## Round trip time (s), from the PING/PONG with the shortest time.
var rtt := 0.0
## Latest states of the others' cars by their place: {state
## (NetCodec.decode_state), ms, server_s (server clock when it came)}.
var states := {}
var states_received := 0
## LOBBY (while watching): players on the server and the open races
## [{id, name, color, track, players, size, fill}], oldest first.
var players_online := 0
var offers: Array = []
## PLAYERS (while list_players is on): the others online, the first 20
## [{name, color, doing, track, offer}] of players_count.
var players: Array = []
var players_count := 0

var board: Leaderboard

var _udp: PacketPeerUDP
var _seq := 0
var _in_ack := 0          # last reliable event handled in order
var _out_id := 0
var _out: Array = []      # [{id, payload, sent}]
var _state_seq := {}      # place -> its newest packet
var _player_name := ""
var _color := Color.WHITE
var _hello_t := 0.0
var _ping_t := 0.0
var _last_rx := 0
var _clock: Array = []    # [{rtt, offset}] newest last
var _offset_ms := 0.0     # server_ms - local ms
var _watching := false
var _listing := false
var _doing := [NetCodec.Doing.UNKNOWN, ""]     # what we are doing, track
var _lookup := IP.RESOLVER_INVALID_ID     # host name being looked up
var _lookup_port := 0
var _wants_room := false  # else a ROOM or MATCH is from one we have left
var _track_in: Array = [] # TRACK parts received for the next MATCH


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	board = Leaderboard.new(self)
	add_child(board)


func _exit_tree() -> void:
	disconnect_from()   # game closed: BYE, so the opponent hears it at once


func is_online() -> bool:
	return status == "online"


func local_ms() -> int:
	return Time.get_ticks_msec()


## Server clock in seconds (same on both clients up to the clock sync error).
func server_time() -> float:
	return (local_ms() + _offset_ms) / 1000.0


## address: "host" or "host:port" (NetCodec.parse_address).
func connect_to(address: String, player_name: String, color: Color) -> bool:
	disconnect_from()
	var hp := NetCodec.parse_address(address)
	var host: String = hp[0]
	var port: int = hp[1]
	if host == "":
		return false
	_player_name = player_name
	_color = color
	_last_rx = local_ms()
	if host.is_valid_ip_address():
		return _open(host, port)
	# looked up in the background: without a network this can take seconds
	_lookup = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)
	if _lookup == IP.RESOLVER_INVALID_ID:
		return false
	_lookup_port = port
	status = "connecting"
	return true


## Starts the session with the server at ip (HELLO goes out from now on).
func _open(ip: String, port: int) -> bool:
	_udp = PacketPeerUDP.new()
	if _udp.connect_to_host(ip, port) != OK:
		_udp = null
		return false
	status = "connecting"
	_hello_t = HELLO_RESEND
	_last_rx = local_ms()
	_event(NetCodec.EV_DOING, NetCodec.ev_doing(_doing[0], _doing[1]))
	if _watching:
		_event(NetCodec.EV_WATCH, NetCodec.ev_watch(true))
	if _listing:
		_event(NetCodec.EV_ASK_PLAYERS, NetCodec.ev_watch(true))
	print("[Net] connecting to %s:%d as %s" % [ip, port, _player_name])
	return true


func _poll_lookup() -> void:
	var state := IP.get_resolve_item_status(_lookup)
	if state == IP.RESOLVER_STATUS_WAITING and local_ms() - _last_rx <= TIMEOUT * 1000.0:
		return
	var ip := IP.get_resolve_item_address(_lookup) if state == IP.RESOLVER_STATUS_DONE else ""
	_end_lookup()
	if ip == "" or not _open(ip, _lookup_port):
		print("[Net] server not found")
		disconnect_from()
		disconnected.emit("unresolved")


func _end_lookup() -> void:
	if _lookup != IP.RESOLVER_INVALID_ID:
		IP.erase_resolve_item(_lookup)
		_lookup = IP.RESOLVER_INVALID_ID


func disconnect_from() -> void:
	_end_lookup()
	if _udp:
		if token != 0:
			_send(NetCodec.BYE)
		_udp.close()
	_udp = null
	status = "offline"
	token = 0
	slot = -1
	match_info = {}
	room = {}
	_seq = 0
	_in_ack = 0
	_out_id = 0
	_out.clear()
	_clock.clear()
	players_online = 0
	offers = []
	players = []
	players_count = 0
	_reset_race()


func _reset_race() -> void:
	_track_in = []
	states = {}
	states_received = 0
	_state_seq = {}


# --- requests ------------------------------------------------------------------------

func join(mode: int, code: String, track: String, pitch_assist := true) -> void:
	slot = -1
	match_info = {}
	room = {}
	_wants_room = true
	_reset_race()
	if mode != NetCodec.JOIN_CODE:
		_send_track(track)
	_event(NetCodec.EV_JOIN, NetCodec.ev_join(mode, code, track, false, pitch_assist))


func is_watching() -> bool:
	return _watching


## Receive the LOBBY list (kept across reconnects until switched off).
func watch(on: bool) -> void:
	_watching = on
	if not on:
		players_online = 0
		offers = []
	_event(NetCodec.EV_WATCH, NetCodec.ev_watch(on))


## Players online without us (known while watching).
func others_online() -> int:
	return maxi(players_online - 1, 0)


## Receive the list of who is online (kept across reconnects).
func list_players(on: bool) -> void:
	if on == _listing:
		return
	_listing = on
	players = []
	players_count = 0
	_event(NetCodec.EV_ASK_PLAYERS, NetCodec.ev_watch(on))


## Tells the server what the player is doing (NetCodec.Doing), for the list
## of who is online. Of an own track only that it is one, not its name.
func set_doing(doing: int, track := "") -> void:
	if TrackLibrary.is_custom(track):
		track = TrackLibrary.CUSTOM_PREFIX
	if _doing == [doing, track]:
		return
	_doing = [doing, track]
	_event(NetCodec.EV_DOING, NetCodec.ev_doing(doing, track))


## Puts an open race on the track into the LOBBY list (replaces one of our own).
## A track from the editor goes along: the one who takes the race gets it.
## Its rule (pitch assist) is ours: it holds for all.
## size: cars in the race; fill: computer drivers take the free places.
func offer(track: String, pitch_assist := true, size := 2, fill := false) -> void:
	slot = -1
	match_info = {}
	room = {}
	_wants_room = true
	_reset_race()
	_send_track(track)
	_event(NetCodec.EV_OFFER, NetCodec.ev_offer(track, false, pitch_assist, size, fill))


## Joins the open race offer_id of another player: ROOM follows (or ERROR).
func take(offer_id: int) -> void:
	slot = -1
	match_info = {}
	room = {}
	_wants_room = true
	_reset_race()
	_event(NetCodec.EV_TAKE, NetCodec.ev_take(offer_id))


## Starts our race (with at least one other player in the room).
func go(drivers: Array) -> void:
	_event(NetCodec.EV_GO, NetCodec.ev_go(drivers))


func send_ready() -> void:
	_event(NetCodec.EV_READY)


func send_lap(car: int, laps: int, race_s: float) -> void:
	_event(NetCodec.EV_LAP, NetCodec.ev_lap(car, laps, race_s))


func send_finish(car: int, race_s: float, best_s: float) -> void:
	_event(NetCodec.EV_FINISH, NetCodec.ev_finish(car, race_s, best_s))


func send_wrecked(car: int) -> void:
	_event(NetCodec.EV_WRECKED, NetCodec.ev_wrecked(car))


## Leaves the current room (retire / back to the menu); stays connected.
func leave() -> void:
	if is_online():
		_event(NetCodec.EV_LEAVE)
	slot = -1
	match_info = {}
	room = {}
	_wants_room = false
	_reset_race()


## The states of the cars we drive: {place: RemoteDriver.capture()}.
func send_states(s: Dictionary) -> void:
	if is_online():
		_send(NetCodec.STATE, NetCodec.encode_states(s))


## A track from the editor goes to the server in TRACK parts before the
## OFFER / JOIN that names it (the reliable events arrive in order).
func _send_track(track: String) -> void:
	if not TrackLibrary.is_custom(track):
		return
	var data := TrackLibrary.share_data(track)
	var parts := ceili(data.size() / float(NetCodec.TRACK_PART))
	if parts == 0 or parts > NetCodec.TRACK_PARTS:
		push_warning("[Net] track %s cannot be shared (%d bytes)" % [track, data.size()])
		return
	for i in parts:
		_event(NetCodec.EV_TRACK, NetCodec.ev_track(i, parts, data.slice(i * NetCodec.TRACK_PART, (i + 1) * NetCodec.TRACK_PART)))


## The shared track of a MATCH, kept for this race: TrackLibrary.SHARED_ID,
## or "" if it did not arrive whole or is broken.
func _install_track() -> String:
	var data := PackedByteArray()
	for p in _track_in:
		data.append_array(p["data"])
	if _track_in.is_empty() or _track_in.size() != int(_track_in[0]["parts"]):
		return ""
	return TrackLibrary.install_shared(data)


# --- transport -----------------------------------------------------------------------

func _send(type: int, payload := PackedByteArray()) -> void:
	_seq = (_seq + 1) & 0xFFFF
	_udp.put_packet(NetCodec.packet(type, _seq, _in_ack, token, payload))


## For Leaderboard.
func send_event(kind: int, data := PackedByteArray()) -> void:
	_event(kind, data)


func events_under_way() -> int:
	return _out.size()


func _event(kind: int, data := PackedByteArray()) -> void:
	if _udp == null:
		return
	_out_id = (_out_id + 1) & 0xFFFF
	var payload := NetCodec.encode_event(_out_id, kind, data)
	_out.append({"id": _out_id, "payload": payload, "sent": local_ms()})
	if is_online():
		_send(NetCodec.EVENT, payload)


func _process(delta: float) -> void:
	if _lookup != IP.RESOLVER_INVALID_ID:
		_poll_lookup()
	if _udp == null:
		return
	while _udp.get_available_packet_count() > 0:
		_receive(_udp.get_packet())
		if _udp == null:
			return
	if local_ms() - _last_rx > TIMEOUT * 1000.0:
		print("[Net] server timeout")
		disconnect_from()
		disconnected.emit("timeout")
		return
	if status == "connecting":
		_hello_t += delta
		if _hello_t >= HELLO_RESEND:
			_hello_t = 0.0
			_send(NetCodec.HELLO, NetCodec.encode_hello(_player_name, _color))
		return
	_ping_t += delta
	if _ping_t >= PING_INTERVAL:
		_ping_t = 0.0
		_send(NetCodec.PING, NetCodec.encode_ping(local_ms()))
	var now := local_ms()
	for o in _out:
		if now - int(o["sent"]) >= RESEND * 1000.0:
			o["sent"] = now
			_send(NetCodec.EVENT, o["payload"])


func _receive(data: PackedByteArray) -> void:
	var h := NetCodec.parse(data)
	if h.is_empty():
		return
	var b: StreamPeerBuffer = h["body"]
	if h["type"] == NetCodec.WELCOME:
		var w := NetCodec.decode_welcome(b)
		if w.is_empty() or status != "connecting":
			return
		token = w["token"]
		status = "online"
		_last_rx = local_ms()
		_offset_ms = float(w["server_ms"]) - local_ms()
		print("[Net] online (token %08x)" % token)
		_ping_t = PING_INTERVAL
		for o in _out:
			o["sent"] = 0
		board.restart()
		welcomed.emit()
		return
	if h["token"] != token or token == 0:
		return
	_last_rx = local_ms()
	# cumulative ack of our events
	while not _out.is_empty():
		var id: int = _out[0]["id"]
		if id == h["ack"] or NetCodec.seq_newer(h["ack"], id):
			_out.pop_front()
		else:
			break
	match h["type"]:
		NetCodec.PONG:
			_clock_sample(NetCodec.decode_pong(b))
		NetCodec.STATE:
			# (the sequence number is the server's: one for all senders)
			var got := NetCodec.decode_states(b)
			for k in got:
				if not _state_seq.has(k) or NetCodec.seq_newer(h["seq"], _state_seq[k]):
					_state_seq[k] = h["seq"]
					states[k] = {"state": got[k], "ms": local_ms(), "server_s": server_time()}
			states_received += 1
		NetCodec.EVENT:
			var e := NetCodec.decode_event(b)
			if not e.is_empty() and e["id"] == ((_in_ack + 1) & 0xFFFF):
				_in_ack = e["id"]
				_handle_event(e)
			if _udp:
				_send(NetCodec.ACK)


func _clock_sample(p: Dictionary) -> void:
	if p.is_empty():
		return
	var now := local_ms()
	var r := now - int(p["client_ms"])
	if r < 0 or r > 5000:
		return
	_clock.append({"rtt": r, "offset": float(p["server_ms"]) + r * 0.5 - now})
	if _clock.size() > CLOCK_SAMPLES:
		_clock.pop_front()
	var best: Dictionary = _clock[0]
	for c in _clock:
		if c["rtt"] < best["rtt"]:
			best = c
	rtt = best["rtt"] / 1000.0
	# never jump the clock by much at once (race_time follows it)
	var target: float = best["offset"]
	_offset_ms = target if absf(target - _offset_ms) > 500.0 else lerpf(_offset_ms, target, 0.3)


func _handle_event(e: Dictionary) -> void:
	match e["kind"]:
		NetCodec.EV_ROOM:
			if not _wants_room:
				return
			print("[Net] room %s: %d of %d" % [e["code"], e["cars"].size(), e["size"]])
			room = e
			room_changed.emit()
		NetCodec.EV_TRACK:
			if e["part"] == 0:
				_track_in = []
			if e["part"] == _track_in.size():
				_track_in.append(e)
		NetCodec.EV_MATCH:
			if not _wants_room:
				return
			if not room.get("host", false) and TrackLibrary.is_custom(e["track"]):
				var id := _install_track()
				_track_in = []
				if id == "":
					room = {}
					push_warning("[Net] the shared track %s did not arrive" % e["track"])
					_event(NetCodec.EV_LEAVE)
					failed.emit(NetCodec.ERR_NO_TRACK)
					return
				print("[Net] shared track %s received (%s)" % [e["track"], TrackLibrary.display_name(id)])
				e["track"] = id
			slot = e["slot"]
			match_info = e
			room = {}
			print("[Net] match: place %d of %d on %s" % [slot, e["cars"].size(), e["track"]])
			matched.emit(e)
		NetCodec.EV_LOBBY:
			players_online = e["online"]
			offers = e["offers"]
			lobby_changed.emit()
		NetCodec.EV_PLAYERS:
			players = e["players"]
			players_count = e["online"]
			players_changed.emit()
		NetCodec.EV_START:
			start_at.emit(e["drop_ms"] / 1000.0)
		NetCodec.EV_OPP:
			opponent_event.emit(e["slot"], e["what"], e["laps"], e["ms"] / 1000.0)
		NetCodec.EV_RESULT:
			result_received.emit(e["order"], e["settled"])
		NetCodec.EV_HOST:
			host_changed.emit(e["host"])
		NetCodec.EV_BOARD, NetCodec.EV_PLACE, NetCodec.EV_DRIVE:
			board.handle(e)
		NetCodec.EV_ERROR:
			print("[Net] error %d" % e["code"])
			if e["code"] == NetCodec.ERR_ROOM_CLOSED:
				room = {}
				room_closed.emit()
			failed.emit(e["code"])
