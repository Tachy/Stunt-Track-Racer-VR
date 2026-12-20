class_name UpdateCheck
extends Node
## Asks the race server at the start which game version is needed at least.
## An older game only shows that it has to be updated (Menu, "update") and
## ends; a race under way is finished first. No answer: it can be played.

signal outdated

const URL := "https://github.com/Tachy/Stunt-Track-Racer-VR/releases/latest"
const INTERVAL := 1.0
const TRIES := 8

## The version needed; "" while this one is new enough (or nobody knows).
static var needed := ""

var _udp: PacketPeerUDP
var _lookup := -1
var _port := 0
var _left := 0
var _wait := 0.0


func _init() -> void:
	name = "UpdateCheck"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	# refused for its protocol: the server may have been updated meanwhile
	Net.failed.connect(func(code: int):
		if code == NetCodec.ERR_VERSION:
			ask())
	ask()


func _exit_tree() -> void:
	_stop()


func ask() -> void:
	if needed != "":
		return
	_stop()
	var hp := NetCodec.parse_address(Settings.server_address)
	var host: String = hp[0]
	_port = hp[1]
	if host == "":
		return
	_left = TRIES
	_wait = 0.0
	if host.is_valid_ip_address():
		_open(host)
	else:
		_lookup = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)


func _open(ip: String) -> void:
	_udp = PacketPeerUDP.new()
	if _udp.connect_to_host(ip, _port) != OK:
		_udp = null


func _stop() -> void:
	if _lookup >= 0:
		IP.erase_resolve_item(_lookup)
		_lookup = -1
	if _udp:
		_udp.close()
		_udp = null


func _process(delta: float) -> void:
	if _lookup >= 0:
		var st := IP.get_resolve_item_status(_lookup)
		if st == IP.RESOLVER_STATUS_WAITING:
			return
		var ip := IP.get_resolve_item_address(_lookup) if st == IP.RESOLVER_STATUS_DONE else ""
		_stop()
		if ip != "":
			_open(ip)
	if _udp == null:
		return
	while _udp.get_available_packet_count() > 0:
		var h := NetCodec.parse(_udp.get_packet())
		if h.get("type", 0) == NetCodec.VERSION_NEEDED:
			_stop()
			_on_answer(NetCodec.get_str(h["body"]))
			return
	_wait -= delta
	if _wait <= 0.0:
		_wait = INTERVAL
		_left -= 1
		if _left < 0:
			_stop()
			return
		_udp.put_packet(NetCodec.packet(NetCodec.ASK_VERSION, 0, 0, 0))


func _on_answer(version: String) -> void:
	if GameVersion.is_older(GameVersion.VERSION, version):
		needed = version
		print("[Update] version %s is needed, this is %s" % [needed, GameVersion.VERSION])
		outdated.emit()
