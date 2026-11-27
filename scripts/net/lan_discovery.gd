extends RefCounted
## LAN session discovery for one-click Play Online. Hosts listen on DISCOVERY_PORT and reply
## to UDP queries with the ENet game port; a searching client broadcasts a query and joins the
## first reply. This only works on the same local network (or a VPN like Tailscale if broadcast
## is not blocked). It is not Steam matchmaking and cannot find a host on a different internet
## network by itself.

const DISCOVERY_PORT := 24681
const MAGIC := "FBOUND1"
const TYPE_QUERY := 0x51  # 'Q'
const TYPE_ANNOUNCE := 0x41  # 'A'


var _udp: PacketPeerUDP = null
var advertising := false
var game_port := 24680
var found: Array[Dictionary] = []  # {address, port}


func start_search() -> bool:
	stop()
	advertising = false
	found.clear()
	return _bind(0)


func start_host(p_game_port: int) -> bool:
	stop()
	game_port = p_game_port
	advertising = true
	return _bind(DISCOVERY_PORT)


func stop() -> void:
	advertising = false
	found.clear()
	if _udp != null:
		_udp.close()
		_udp = null


func _bind(port: int) -> bool:
	_udp = PacketPeerUDP.new()
	var err := _udp.bind(port)
	if err != OK:
		_udp = null
		advertising = false
		return false
	_udp.set_broadcast_enabled(true)
	return true


func send_query() -> void:
	if _udp == null:
		return
	var buf := MAGIC.to_ascii_buffer()
	buf.append(TYPE_QUERY)
	_udp.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_udp.put_packet(buf)


func poll() -> void:
	if _udp == null:
		return
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var src_port := _udp.get_packet_port()
		_handle(pkt, ip, src_port)


func first_found() -> Dictionary:
	return found[0] if not found.is_empty() else {}


func _handle(pkt: PackedByteArray, ip: String, src_port: int) -> void:
	if ip == "" or pkt.size() < MAGIC.length() + 1:
		return
	if pkt.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		return
	var typ := int(pkt[MAGIC.length()])
	if typ == TYPE_QUERY:
		if advertising and src_port > 0:
			_udp.set_dest_address(ip, src_port)
			_udp.put_packet(_announce_bytes())
		return
	if typ != TYPE_ANNOUNCE or advertising:
		return
	if pkt.size() < MAGIC.length() + 3 or _is_local_ip(ip):
		return
	var p := int(pkt[MAGIC.length() + 1]) | (int(pkt[MAGIC.length() + 2]) << 8)
	if p < 1024 or p > 65535:
		return
	for f in found:
		if str(f.get("address", "")) == ip and int(f.get("port", 0)) == p:
			return
	found.append({"address": ip, "port": p})


func _announce_bytes() -> PackedByteArray:
	var buf := MAGIC.to_ascii_buffer()
	buf.append(TYPE_ANNOUNCE)
	buf.append(game_port & 0xFF)
	buf.append((game_port >> 8) & 0xFF)
	return buf


func _is_local_ip(ip: String) -> bool:
	if ip == "127.0.0.1" or ip.begins_with("127.") or ip == "::1":
		return true
	for a in IP.get_local_addresses():
		if str(a) == ip:
			return true
	return false
