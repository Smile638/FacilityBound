extends RefCounted
## Transport factory (item 40). The lobby and the match only ever see a generic MultiplayerPeer
## (Godot's high-level multiplayer API) plus this small interface; the concrete transport is picked
## here. Shipped: "enet" (direct IP:port / invite code, UPnP attempt; the LAN / backup option) and
## "eos" (Epic Online Services P2P with relay fallback, scripts/net/eos_transport.gd, item 41).
## Steam is initialized by the SteamManager autoload (GodotSteam GDExtension) but is not a
## transport yet. A later "steam" class would wrap SteamMultiplayerPeer with the same methods
## and a line in create(); do not replace ENet / EOS until that is wired up.
##
## Transport interface:
##   host(port: int, max_clients: int) -> MultiplayerPeer   (null on failure; last_error says why)
##   join(address: String, port: int) -> MultiplayerPeer
##   ping_ms(mp: MultiplayerPeer, peer_id: int) -> int       (-1 unknown)
##   open_port(port: int) -> Dictionary  {ok, external_ip, message}  (blocking; call from a thread)
##   close_port(port: int) -> void
##   address_hint() -> Dictionary {lan: [...], tailscale: [...]}
##   link_kind(mp, peer_id) -> String   ("Direct" / "Relayed" / "LAN"...; shown per player in the room)
## Optional (async transports such as EOS): host_async(name, max_clients), join_async(name, code),
##   tick() every frame, and a `code` property = the invite code to show.

const EosTransport := preload("res://scripts/net/eos_transport.gd")

const DEFAULT_PORT := 24680


static func create(kind := "enet") -> RefCounted:
	match kind:
		"enet":
			return EnetTransport.new()
		"eos":
			return EosTransport.new()
	push_warning("unknown transport %s, using enet" % kind)
	return EnetTransport.new()


class EnetTransport extends RefCounted:
	var name := "ENet (direct)"
	var last_error := ""
	var _upnp: UPNP = null

	func host(port: int, max_clients: int) -> MultiplayerPeer:
		var p := ENetMultiplayerPeer.new()
		var err := p.create_server(port, max_clients)
		if err != OK:
			last_error = "Could not open port %d (%s)" % [port, error_string(err)]
			return null
		return p

	func join(address: String, port: int) -> MultiplayerPeer:
		var p := ENetMultiplayerPeer.new()
		var err := p.create_client(address, port)
		if err != OK:
			last_error = "Could not connect to %s:%d (%s)" % [address, port, error_string(err)]
			return null
		return p

	func link_kind(_mp: MultiplayerPeer, _peer_id: int) -> String:
		return "Direct"

	func ping_ms(mp: MultiplayerPeer, peer_id: int) -> int:
		var e := mp as ENetMultiplayerPeer
		if e == null:
			return -1
		var pp := e.get_peer(peer_id)
		if pp == null:
			return -1
		return int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))

	## UPnP: ask the router to forward the UDP port. Blocking (discover takes ~2 s): run on a thread.
	func open_port(port: int) -> Dictionary:
		_upnp = UPNP.new()
		var err := _upnp.discover(2000, 2, "InternetGatewayDevice")
		if err != UPNP.UPNP_RESULT_SUCCESS:
			return {"ok": false, "external_ip": "", "message": "UPnP: no router answered (%d)" % err}
		var gw := _upnp.get_gateway()
		if gw == null or not gw.is_valid_gateway():
			return {"ok": false, "external_ip": "", "message": "UPnP: no valid gateway"}
		var r := _upnp.add_port_mapping(port, port, "FacilityBound", "UDP", 0)
		if r != UPNP.UPNP_RESULT_SUCCESS:
			return {"ok": false, "external_ip": "", "message": "UPnP: router refused the port mapping (%d)" % r}
		return {"ok": true, "external_ip": _upnp.query_external_address(), "message": "UPnP: port %d opened on the router" % port}

	func close_port(port: int) -> void:
		if _upnp != null:
			_upnp.delete_port_mapping(port, "UDP")
			_upnp = null

	func address_hint() -> Dictionary:
		var lan: Array = []
		var ts: Array = []
		for a in IP.get_local_addresses():
			if a.contains(":") or a.begins_with("127."):
				continue
			if a.begins_with("100."):
				var second := int(a.get_slice(".", 1))
				if second >= 64 and second <= 127:
					ts.append(a)  # CGNAT range = Tailscale
					continue
			if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
				lan.append(a)
		return {"lan": lan, "tailscale": ts}


## Invite code = IPv4 + port packed into 6 bytes, base32 (no servers involved). "ABCDE-FGHJK".
const ALPHA := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


static func encode_invite(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	var n := 0
	for p in parts:
		n = (n << 8) | (int(p) & 255)
	n = (n << 16) | (port & 0xFFFF)
	var s := ""
	for i in 10:  # 48 bits -> 10 x 5 bits (50)
		s = ALPHA[n & 31] + s
		n >>= 5
	return s.substr(0, 5) + "-" + s.substr(5)


## Accepts an invite code or "host:port" / "host" (default port). Returns {ok, address, port}.
static func decode_target(text: String) -> Dictionary:
	var t := text.strip_edges()
	var clean := t.replace("-", "").to_upper()
	if clean.length() == 10 and not t.contains(".") and not t.contains(":"):
		var n := 0
		for ch in clean:
			var v := ALPHA.find(ch)
			if v < 0:
				return {"ok": false}
			n = (n << 5) | v
		var port := n & 0xFFFF
		n >>= 16
		var ip := "%d.%d.%d.%d" % [(n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255]
		return {"ok": true, "address": ip, "port": port}
	if t == "":
		return {"ok": false}
	var host := t
	var port := DEFAULT_PORT
	if t.count(":") == 1:
		host = t.get_slice(":", 0)
		port = int(t.get_slice(":", 1))
	return {"ok": port > 0 and port < 65536, "address": host, "port": port}
