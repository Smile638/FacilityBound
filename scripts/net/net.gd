extends Node
## Network layer (item 40). Child "Net" of the Game autoload (Game.net). Peer-to-peer, no servers:
## the machine that opens the room is the host/server (peer 1) and runs the real match.
##
## Transport: everything here talks to a generic MultiplayerPeer from transport_factory.gd
## (ENet direct IP / invite code = LAN/backup; "eos" = Epic Online Services P2P + relay, item 41).
##
## Room:   the lobby state lives on the host (Game.lobby) and is broadcast to everyone (_cl_room).
##         Clients only send requests (_srv_request); the host checks who asked. Pings ride along.
## Start:  host -> _cl_begin(settings sheet + map + seed + slot roles) -> every machine builds the map
##         from the seed -> _srv_loaded -> when every player has loaded the host sends _cl_go.
## Match:  host authoritative (AI, detection, catches, doors / keycards / panels / breakers, win/lose).
##         Clients send their InputCommand every physics tick (_srv_input, unreliable ordered); the host
##         sends snapshots at SNAP_HZ (_cl_snap: actors every time, props every 4th) plus reliable
##         one-off events (_cl_event: announce / power / end, _cl_sound: every gameplay noise).
##         The local player is predicted (moves at once) and corrected toward the host's position for
##         the input the host last applied; the other player is interpolated INTERP_DELAY behind.
## Solo:   no peer at all (Godot's offline peer): this machine is peer 1 and its own host.

const TransportFactory := preload("res://scripts/net/transport_factory.gd")
const LanDiscovery := preload("res://scripts/net/lan_discovery.gd")
const InputCommand := preload("res://scripts/net/input_command.gd")
const SNAP_HZ := 20.0
const INTERP_DELAY := 0.1
const MAX_CLIENTS := 7

signal status(text: String)

var online := false
var transport: RefCounted = null
var transport_kind := "enet"
var port := TransportFactory.DEFAULT_PORT
var player_name := "Player"
## UPnP result on the host: {} = not tried / running, else {ok, external_ip, message}.
var upnp_result := {}
var use_upnp := true
var join_target := ""
var _discovery: RefCounted = null  # LanDiscovery; LAN announce / search for Play Online
## Why the last host/join failed (shown by the main menu).
var last_error := ""
var _upnp_thread: Thread = null
var _connected := false

# match state
var _in_match := false
var _match_roles := {}       # actor key ("survivor", "survivor2", "hunter"...) -> {kind, peer, diff}
var _match_peers: Array = [] # peers that must load (host side)
var _loaded := {}
var _snap_acc := 0.0
var _snap_n := 0
var _ack := {}               # host: actor key -> last input seq received
var _last_seq := {}
var _seq := 0                # client: command sequence
var _hist := {}              # client: seq -> predicted position after that command
var _snaps: Array = []       # client: [{rt, d}]
var snaps_received := 0
var last_correction := 0.0   # client: size of the last prediction error (m)
var _ping_acc := 0.0
var _puppet_scent := {}      # client: actor key -> time since its last scent drop
## Host: what to do when a player drops mid-match ("ask" = prompt, "ai", "end").
var on_disconnect := "ask"
var _dc_layer: CanvasLayer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	Game.events.event.connect(_on_game_event)
	SoundBus.sound_emitted.connect(_on_sound)
	for a in OS.get_cmdline_user_args():
		if a == "--no-upnp":
			use_upnp = false
		elif a.begins_with("--net-dc="):
			on_disconnect = a.get_slice("=", 1)
		elif a.begins_with("--name="):
			player_name = a.get_slice("=", 1)


func local_id() -> int:
	return multiplayer.get_unique_id() if online else 1


func is_server() -> bool:
	return not online or multiplayer.is_server()


func is_client_match() -> bool:
	return online and not multiplayer.is_server() and Game.lobby_match


func is_host_match() -> bool:
	return online and multiplayer.is_server() and Game.lobby_match


# --------------------------------------------------------------------------- host / join / leave
## Async (EOS logs in + creates its lobby first): callers `await` it.
func host_room(p_port: int = TransportFactory.DEFAULT_PORT) -> bool:
	leave()
	last_error = ""
	var t: RefCounted = TransportFactory.create(transport_kind)
	transport = t
	var mp: MultiplayerPeer = null
	if t.has_method("host_async"):
		status.emit("Signing in to Epic Online Services...")
		mp = await t.host_async(player_name, MAX_CLIENTS)
	else:
		mp = t.host(p_port, MAX_CLIENTS)
	if mp == null or transport != t:
		last_error = str(t.last_error) if mp == null else "Cancelled"
		status.emit(last_error)
		return false
	multiplayer.multiplayer_peer = mp
	online = true
	port = p_port
	upnp_result = {}
	Game.lobby.local_name = player_name
	Game.lobby.open_room(true)
	if t.has_method("host_async"):
		upnp_result = {"ok": false, "external_ip": "", "message": "EOS: no port forwarding needed"}
		status.emit("Hosting on Epic Online Services - invite code %s" % t.code)
		return true
	if use_upnp:
		_upnp_thread = Thread.new()
		_upnp_thread.start(_upnp_work.bind(transport, p_port))
	else:
		upnp_result = {"ok": false, "external_ip": "", "message": "UPnP skipped"}
	_start_lan_advertise(p_port)
	status.emit("Hosting on UDP port %d" % p_port)
	return true


func _upnp_work(t: RefCounted, p: int) -> void:
	var r: Dictionary = t.open_port(p)
	_upnp_done.call_deferred(r)


func _upnp_done(r: Dictionary) -> void:
	if _upnp_thread:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if not online:
		return
	upnp_result = r
	status.emit(str(r.get("message", "")))
	if not bool(r.get("ok", false)):
		status.emit("Players outside your network: forward UDP port %d to this PC on your router, or both install Tailscale and use the 100.x address." % port)
	Game.lobby.room_changed.emit()


## Async like host_room (EOS looks the code up first).
func join_room(target: String) -> bool:
	leave()
	last_error = ""
	var tr: RefCounted = TransportFactory.create(transport_kind)
	transport = tr
	var mp: MultiplayerPeer = null
	var label := ""
	if tr.has_method("join_async"):
		status.emit("Looking up Epic invite code...")
		mp = await tr.join_async(player_name, target)
		label = "Epic room %s" % tr.code
	else:
		var t: Dictionary = TransportFactory.decode_target(target)
		if not bool(t.get("ok", false)):
			last_error = "Not a valid invite code or address: %s" % target
			status.emit(last_error)
			return false
		mp = tr.join(str(t["address"]), int(t["port"]))
		label = "%s:%d" % [t["address"], t["port"]]
	if mp == null or transport != tr:
		last_error = str(tr.last_error) if mp == null else "Cancelled"
		status.emit(last_error)
		return false
	multiplayer.multiplayer_peer = mp
	online = true
	join_target = label
	Game.lobby.open_client_room()
	status.emit("Connecting to %s..." % join_target)
	return true


func leave() -> void:
	_in_match = false
	_stop_lan_advertise()
	if online:
		if bool(upnp_result.get("ok", false)) and transport:
			transport.close_port(port)
		var mp := multiplayer.multiplayer_peer
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		if mp:
			mp.close()
	online = false
	_connected = false
	upnp_result = {}
	_close_dc_prompt()


func invite_code() -> String:
	if transport and "code" in transport:
		return str(transport.code)
	var ip := str(upnp_result.get("external_ip", ""))
	if ip == "" and transport:
		var h: Dictionary = transport.address_hint()
		ip = str((h["tailscale"] + h["lan"] + [""])[0])
	return TransportFactory.encode_invite(ip, port) if ip != "" else ""


func room_label() -> String:
	if not online:
		return "Solo (offline) - you are the host"
	if multiplayer.is_server() and transport and "code" in transport:
		return "Hosting on Epic Online Services  ·  invite code %s  ·  P2P, Epic relay if direct fails" % transport.code
	if multiplayer.is_server():
		var h: Dictionary = transport.address_hint() if transport else {"lan": [], "tailscale": []}
		var t := "Hosting  ·  UDP %d" % port
		var pub := str(upnp_result.get("external_ip", ""))
		if upnp_result.is_empty():
			t += "  ·  UPnP: trying..."
		elif bool(upnp_result.get("ok", false)):
			t += "  ·  UPnP OK  ·  internet code %s  (%s:%d)" % [TransportFactory.encode_invite(pub, port), pub, port]
		else:
			t += "  ·  UPnP failed: forward UDP %d or use Tailscale" % port
		for ip in h["lan"]:
			t += "\nLAN: %s:%d  (code %s)" % [ip, port, TransportFactory.encode_invite(ip, port)]
		for ip in h["tailscale"]:
			t += "\nTailscale: %s:%d  (code %s)" % [ip, port, TransportFactory.encode_invite(ip, port)]
		return t
	var me: Dictionary = Game.lobby.room.get("players", {}).get(local_id(), {})
	var link := str(me.get("link", ""))
	return "Joined %s  ·  ping %d ms%s" % [join_target, int(me.get("ping", 0)), "  ·  " + link if link != "" else ""] if _connected else "Connecting to %s..." % join_target



## Look for a LAN host advertising on DISCOVERY_PORT. Returns {address, port} or {}.
## Broadcast-only: cannot find a host on a different internet network.
func find_lan_game(timeout := 2.0) -> Dictionary:
	_stop_lan_advertise()
	var d: RefCounted = LanDiscovery.new()
	_discovery = d
	if not d.start_search():
		_discovery = null
		return {}
	d.send_query()
	var elapsed := 0.0
	var query_acc := 0.0
	while elapsed < timeout:
		d.poll()
		var hit: Dictionary = d.first_found()
		if not hit.is_empty():
			d.stop()
			_discovery = null
			return hit
		await get_tree().process_frame
		if _discovery != d:
			return {}
		var dt := get_process_delta_time()
		elapsed += dt
		query_acc += dt
		if query_acc >= 0.35:
			query_acc = 0.0
			d.send_query()
	d.stop()
	if _discovery == d:
		_discovery = null
	return {}


func _start_lan_advertise(p_port: int) -> void:
	if _discovery == null:
		_discovery = LanDiscovery.new()
	_discovery.start_host(p_port)


func _stop_lan_advertise() -> void:
	if _discovery != null:
		_discovery.stop()
		_discovery = null


# --------------------------------------------------------------------------- connection events
func _on_connected() -> void:
	_connected = true
	status.emit("Connected - joining the room")
	_srv_hello.rpc_id(1, player_name)


func _on_connection_failed() -> void:
	status.emit("Could not reach the host (%s)" % join_target)
	_back_to_menu_later("Could not reach the host")


func _on_server_disconnected() -> void:
	_back_to_menu_later("The host closed the room")


func _back_to_menu_later(why: String) -> void:
	leave()
	print("[net] ", why)
	Game.go_to_menu()


func _on_peer_connected(_id: int) -> void:
	pass  # the peer introduces itself with _srv_hello


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	var was_player := false
	for side in _match_roles:
		if str(_match_roles[side].get("kind", "")) == "human" and int(_match_roles[side].get("peer", 0)) == id:
			was_player = true
	Game.lobby.peer_left(id)
	if _match_peers.has(id):
		_match_peers.erase(id)
		_check_all_loaded()
	if Game.lobby_match and was_player and Game.world != null:
		_on_match_dropout(id)


@rpc("any_peer", "call_remote", "reliable")
func _srv_hello(pname: String) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	if not Game.lobby.peer_joined(from, pname):
		_cl_refused.rpc_id(from, "The room is locked or a match is running")
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			if online and multiplayer.multiplayer_peer:
				multiplayer.multiplayer_peer.disconnect_peer(from))


@rpc("authority", "call_remote", "reliable")
func _cl_ping(t: int) -> void:
	_srv_pong.rpc_id(1, t)


@rpc("any_peer", "call_remote", "reliable")
func _srv_pong(t: int) -> void:
	var p := multiplayer.get_remote_sender_id()
	var players: Dictionary = Game.lobby.room.get("players", {})
	if players.has(p):
		players[p]["ping"] = Time.get_ticks_msec() - t


@rpc("authority", "call_remote", "reliable")
func _cl_refused(why: String) -> void:
	status.emit(why)
	_back_to_menu_later(why)


# --------------------------------------------------------------------------- room
func send_request(op: String, args: Array) -> void:
	if is_server():
		Game.lobby._host_apply(op, args, local_id())
	elif _connected:
		_srv_request.rpc_id(1, op, args)


@rpc("any_peer", "call_remote", "reliable")
func _srv_request(op: String, args: Array) -> void:
	if multiplayer.is_server():
		Game.lobby._host_apply(op, args, multiplayer.get_remote_sender_id())


func broadcast_room(room: Dictionary) -> void:
	if online and multiplayer.is_server():
		_cl_room.rpc(room)


@rpc("authority", "call_remote", "reliable")
func _cl_room(room: Dictionary) -> void:
	Game.lobby.receive_room(room)


func kick(peer: int) -> void:
	if not online or not multiplayer.is_server():
		return
	_cl_refused.rpc_id(peer, "You were removed from the room by the host")
	get_tree().create_timer(0.5).timeout.connect(func() -> void:
		if online and multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.disconnect_peer(peer))


func _process(delta: float) -> void:
	if _discovery != null:
		_discovery.poll()
	if transport and transport.has_method("tick"):
		transport.tick()  # EOS SDK pump (no-op until the EOS platform exists)
	if online and multiplayer.is_server() and Game.lobby.is_open():
		_ping_acc += delta
		if _ping_acc >= 1.0:
			_ping_acc = 0.0
			var players: Dictionary = Game.lobby.room["players"]
			var mp := multiplayer.multiplayer_peer
			for p in players:
				if int(p) != 1 and transport:
					var ms: int = transport.ping_ms(mp, int(p))
					if ms < 0:
						_cl_ping.rpc_id(int(p), Time.get_ticks_msec())  # app-level ping (EOS)
					else:
						players[p]["ping"] = ms
					players[p]["link"] = transport.link_kind(mp, int(p))
			if not Game.lobby_match:
				Game.lobby._broadcast()
	if is_client_match():
		_interpolate_puppets(delta)


# --------------------------------------------------------------------------- match start / loading
func begin_match(info: Dictionary) -> void:
	_stop_lan_advertise()
	_match_roles = info.get("roles", {})
	_loaded = {}
	_ack = {}
	_last_seq = {}
	_match_peers = [1]
	if online:
		for p in Game.lobby.room["players"]:
			if not _match_peers.has(int(p)):
				_match_peers.append(int(p))
		_cl_begin.rpc(info)
	Game.lobby.start_match_local(info)


@rpc("authority", "call_remote", "reliable")
func _cl_begin(info: Dictionary) -> void:
	_match_roles = info.get("roles", {})
	_seq = 0
	_hist = {}
	_snaps = []
	snaps_received = 0
	_in_match = false
	Game.lobby.start_match_local(info)


func report_loaded(world: Node) -> void:
	if not online:
		world.net_go()
		_in_match = true
		return
	if multiplayer.is_server():
		_loaded[1] = true
		_check_all_loaded()
	else:
		_srv_loaded.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _srv_loaded() -> void:
	if multiplayer.is_server():
		_loaded[multiplayer.get_remote_sender_id()] = true
		_check_all_loaded()


func _check_all_loaded() -> void:
	if _in_match or not multiplayer.is_server() or not Game.lobby_match:
		return
	for p in _match_peers:
		if not _loaded.has(p):
			return
	_in_match = true
	_cl_go.rpc()
	if Game.world:
		Game.world.net_go()


@rpc("authority", "call_remote", "reliable")
func _cl_go() -> void:
	_in_match = true
	if Game.world:
		Game.world.net_go()


func match_ready() -> bool:
	return _in_match


func send_all_to_room() -> void:
	_in_match = false
	_close_dc_prompt()
	if online and multiplayer.is_server():
		_cl_to_room.rpc()
		if transport_kind == "enet":
			_start_lan_advertise(port)


@rpc("authority", "call_remote", "reliable")
func _cl_to_room() -> void:
	_in_match = false
	if Game.lobby_match or get_tree().current_scene == null or get_tree().current_scene.name != "LobbyRoom":
		Game.go_to_room()


# --------------------------------------------------------------------------- inputs (client -> host)
func on_local_command(actor: Node, cmd: RefCounted) -> void:
	if not is_client_match() or not _in_match:
		return
	_hist[_seq] = actor.global_position  # where the previous command left us (compared with the host's)
	_seq += 1
	cmd.seq = _seq
	if _hist.size() > 240:
		_hist.erase(_hist.keys().min())
	_srv_input.rpc_id(1, cmd.to_dict())


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _srv_input(d: Dictionary) -> void:
	if not multiplayer.is_server() or Game.world == null:
		return
	var from := multiplayer.get_remote_sender_id()
	for side in _match_roles:
		var r: Dictionary = _match_roles[side]
		if str(r.get("kind", "")) == "human" and int(r.get("peer", 0)) == from:
			var seq := int(d.get("q", 0))
			if seq <= int(_last_seq.get(side, -1)):
				return
			_last_seq[side] = seq
			var a: Node = Game.world.actor_by_key(side)
			if a and a.net_driven:
				a.net_cmd = InputCommand.from_dict(d)
				_ack[side] = seq


# --------------------------------------------------------------------------- snapshots (host -> clients)
func _physics_process(delta: float) -> void:
	if not is_host_match() or not _in_match:
		return
	var w: Node = Game.world
	if w == null or not is_instance_valid(w) or w.net_waiting:
		return
	_snap_acc += delta
	if _snap_acc < 1.0 / SNAP_HZ:
		return
	_snap_acc = 0.0
	_snap_n += 1
	var acts := {}  # item 42: every actor of the match, by key
	for a in w.all_actors():
		acts[a.net_key] = _survivor_state(a) if a is Survivor else _hunter_state(a)
	var d := {"t": w.time, "a": acts, "ack": _ack.duplicate(), "bm": w.blood_moon}
	if _snap_n % 4 == 0:
		d["p"] = _props_state(w)
	_cl_snap.rpc(d)


func _survivor_state(s: Node) -> Dictionary:
	return {"p": s.global_position, "f": s.aim_dir, "v": s.velocity, "c": s.crouching, "r": s.running,
		"l": s.flashlight_on, "i": s.interacting, "k": s.has_keycard, "e": s.exposed, "x": s.caught, "hp": s.health}


func _hunter_state(h: Node) -> Dictionary:
	return {"p": h.global_position, "f": h.facing, "sp": h.current_speed, "ds": h.dash_state, "st": h.stun_left,
		"sr": h.sprinting, "sm": h.stamina, "vg": h.vent_grab_left,
		"ak": h.attack_kind, "ap": h.attack_phase, "du": h.duct_state, "hpw": h.attack_ready_at}


func _props_state(w: Node) -> Dictionary:
	var doors: Array = []
	for dr in w._doors:
		doors.append([dr.sealed, dr.is_open, dr.broken, dr.busted])
	var objs: Array = []
	for o in w.objectives:
		objs.append([o.active, o.done, o.discovered])
	return {"pw": w.power_on, "hk": w.hacks_done, "d": doors, "o": objs}


@rpc("authority", "call_remote", "unreliable_ordered")
func _cl_snap(d: Dictionary) -> void:
	var w: Node = Game.world
	if w == null or not is_instance_valid(w) or w.net_waiting:
		return
	snaps_received += 1
	_snaps.append({"rt": Time.get_ticks_msec() / 1000.0, "d": d})
	if _snaps.size() > 40:
		_snaps.pop_front()
	w.time = float(d["t"])
	if bool(d.get("bm", false)) and not w.blood_moon:
		w.blood_moon = true
		if w.has_method("_apply_lighting"):
			w._apply_lighting()
	# own character: prediction + correction (compare with where we were after the input the host applied)
	var acts: Dictionary = d.get("a", {})
	for key in acts:  # caught survivors leave play on every machine
		var ca: Node = w.actor_by_key(str(key))
		if ca is Survivor and bool(acts[key].get("x", false)) and not ca.caught:
			w.mark_caught(ca)
	for side in acts:
		if str(Game.net_roles.get(side, "")) != "local":
			continue
		var a: Node = w.actor_by_key(str(side))
		if a == null or a.caught:
			continue
		var st: Dictionary = acts[side]
		var ack := int(d.get("ack", {}).get(side, -1))
		if _hist.has(ack):
			var err: Vector3 = (st["p"] as Vector3) - (_hist[ack] as Vector3)
			err.y = 0.0
			last_correction = err.length()
			if err.length() > 3.0:
				a.global_position += err  # far off (blocked door, stun on the host...): snap
			elif err.length() > 0.05:
				a.global_position += err * 0.2  # small drift: ease back
			for k in _hist.keys():
				if int(k) <= ack:
					_hist.erase(k)
		if a is Survivor:
			a.has_keycard = bool(st["k"])
			if st.has("hp"):
				a.health = float(st["hp"])
	if d.has("p"):
		_apply_props(w, d["p"])


func _apply_props(w: Node, p: Dictionary) -> void:
	var doors: Array = p.get("d", [])
	for i in mini(doors.size(), w._doors.size()):
		var dr: Node = w._doors[i]
		var s: Array = doors[i]
		if dr.sealed != bool(s[0]) or dr.is_open != bool(s[1]) or dr.broken != bool(s[2]) or dr.busted != bool(s[3]):
			dr.sealed = bool(s[0])
			dr.is_open = bool(s[1])
			dr.broken = bool(s[2])
			dr.busted = bool(s[3])
			dr.refresh_visuals()
			w.update_survivor_nav()
	var objs: Array = p.get("o", [])
	for i in mini(objs.size(), w.objectives.size()):
		var o: Node = w.objectives[i]
		o.active = bool(objs[i][0])
		o.done = bool(objs[i][1])
		o.discovered = bool(objs[i][2])
	w.hacks_done = int(p.get("hk", w.hacks_done))
	if bool(p.get("pw", false)) and not w.power_on:
		w.restore_power(null)


## The other player (and AIs): drawn INTERP_DELAY in the past, between the two snapshots around it.
func _interpolate_puppets(delta: float) -> void:
	var w: Node = Game.world
	if w == null or not is_instance_valid(w) or _snaps.size() < 2:
		return
	var rt := Time.get_ticks_msec() / 1000.0 - INTERP_DELAY
	var a: Dictionary = _snaps[0]
	var b: Dictionary = _snaps[_snaps.size() - 1]
	for i in range(_snaps.size() - 1):
		if float(_snaps[i]["rt"]) <= rt and float(_snaps[i + 1]["rt"]) >= rt:
			a = _snaps[i]
			b = _snaps[i + 1]
			break
	var span := float(b["rt"]) - float(a["rt"])
	var k := clampf((rt - float(a["rt"])) / span, 0.0, 1.0) if span > 0.0001 else 1.0
	for key in b["d"].get("a", {}):
		if str(Game.net_roles.get(key, "")) != "puppet" or not a["d"].get("a", {}).has(key):
			continue
		var sa: Dictionary = a["d"]["a"][key]
		var sb: Dictionary = b["d"]["a"][key]
		var act: Node = w.actor_by_key(str(key))
		if act == null or act.caught:
			continue
		act.global_position = (sa["p"] as Vector3).lerp(sb["p"], k)
		var f: Vector3 = (sa["f"] as Vector3).slerp(sb["f"], k) if (sa["f"] as Vector3).length() > 0.01 and (sb["f"] as Vector3).length() > 0.01 else sb["f"]
		if act is Survivor:
			act.aim_dir = f
			act.facing = f
			act.velocity = (sa["v"] as Vector3).lerp(sb["v"], k)
			act.crouching = bool(sb["c"])
			act.running = bool(sb["r"])
			act.flashlight_on = bool(sb["l"])
			act.interacting = bool(sb["i"])
			act.has_keycard = bool(sb["k"])
			act.exposed = bool(sb["e"])
			if sb.has("hp"):
				act.health = float(sb["hp"])
			act.moving = act.velocity.length() > 0.2
			# the hunter's nose needs the trail on this machine too
			_puppet_scent[key] = float(_puppet_scent.get(key, 0.0)) + delta
			if _puppet_scent[key] >= (act.stats.scent_interval_moving if act.moving else act.stats.scent_interval_still):
				_puppet_scent[key] = 0.0
				w.scent.drop(act.global_position, act.now())
		else:
			act.facing = f
			act.current_speed = lerpf(float(sa["sp"]), float(sb["sp"]), k)
			act.dash_state = int(sb["ds"])
			act.stun_left = float(sb["st"])
			act.sprinting = bool(sb["sr"])
			act.stamina = float(sb["sm"])
			act.vent_grab_left = float(sb["vg"])
			if sb.has("ak"):
				act.attack_kind = int(sb["ak"])
				act.attack_phase = int(sb["ap"])
				act.duct_state = int(sb["du"])
		act._update_visuals(delta)


# --------------------------------------------------------------------------- events (host -> clients)
func _on_game_event(kind: String, data: Dictionary) -> void:
	if not is_host_match():
		return
	if kind == "announce" and str(data.get("text", "")) == "POWER RESTORED":
		return  # clients announce it themselves when the power state arrives
	if kind in ["announce", "end", "blood_moon", "blood_moon_warn", "heartbeat_pulse", "hurt", "attack", "monster_hit", "dummy_hit", "duct_land"]:
		_cl_event.rpc(kind, data)


@rpc("authority", "call_remote", "reliable")
func _cl_event(kind: String, data: Dictionary) -> void:
	var w: Node = Game.world
	if w == null or not is_instance_valid(w):
		return
	match kind:
		"announce", "blood_moon", "blood_moon_warn", "heartbeat_pulse", "hurt", "attack", "monster_hit", "dummy_hit", "duct_land":
			Game.events.emit_event(kind, data)
		"end":
			if w.run_over:
				return
			w.run_over = true
			w.result = str(data.get("result", ""))
			w.result_info = data.get("info", {})
			Game.use_menu_mouse()
			if w.hud.has_method("show_result"):
				w.hud.show_result(w.result, w.result_info)


func _on_sound(pos: Vector3, radius: float, kind: String, source: Node) -> void:
	if not is_host_match() or not _in_match:
		return
	var side := ""
	if source is Actor:
		side = (source as Actor).net_key
	_cl_sound.rpc(pos, radius, kind, side)


@rpc("authority", "call_remote", "reliable")
func _cl_sound(pos: Vector3, radius: float, kind: String, side: String) -> void:
	var w: Node = Game.world
	if w == null or not is_instance_valid(w) or w.net_waiting:
		return
	if side != "" and str(Game.net_roles.get(side, "")) == "local":
		return  # our own steps / noises are already played by the prediction
	var src: Node = w.actor_by_key(side) if side != "" else null
	SoundBus.emit_sound(pos, radius, kind, src)


# --------------------------------------------------------------------------- dropouts (host)
func _on_match_dropout(peer: int) -> void:
	var side := ""
	for s in _match_roles:
		if int(_match_roles[s].get("peer", 0)) == peer:
			side = s
	if side == "":
		return
	var pname := "A player"
	status.emit("%s (%s) disconnected" % [pname, side])
	print("[net] %s player disconnected (peer %d)" % [side, peer])
	match on_disconnect:
		"ai":
			ai_takeover(side)
		"end":
			Game.lobby.back_to_room()
		_:
			_show_dc_prompt(side)


## Host: the AI plays the dropped player's character from where it stands.
func ai_takeover(side: String) -> void:
	var w: Node = Game.world
	_close_dc_prompt()
	if w == null:
		return
	var a: Node = w.actor_by_key(side)
	if a == null:
		return
	a.net_driven = false
	a.net_cmd = null
	a.brain = a.brain_node
	if a.brain:
		a.brain.setup(a)
	Game.net_roles[side] = "ai"
	_match_roles[side] = {"kind": "ai", "peer": 0}
	Game.events.emit_event("announce", {"text": "%s disconnected - the AI takes over" % side.capitalize()})


func _show_dc_prompt(side: String) -> void:
	_close_dc_prompt()
	_dc_layer = CanvasLayer.new()
	_dc_layer.layer = 95
	_dc_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_dc_layer)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dc_layer.add_child(cc)
	var p := UiStyle.panel(UiStyle.MONSTER, 22)
	cc.add_child(p)
	var v := UiStyle.vbox(10)
	p.add_child(v)
	v.add_child(UiStyle.heading("The %s player disconnected" % side, 30))
	var h := UiStyle.hbox(10)
	v.add_child(h)
	var ai := UiStyle.button("AI takes over", true)
	ai.pressed.connect(func() -> void: ai_takeover(side))
	h.add_child(ai)
	var end := UiStyle.button("End match (back to room)")
	end.pressed.connect(func() -> void:
		_close_dc_prompt()
		Game.lobby.back_to_room())
	h.add_child(end)
	Game.use_menu_mouse()


func _close_dc_prompt() -> void:
	if _dc_layer and is_instance_valid(_dc_layer):
		_dc_layer.queue_free()
	_dc_layer = null
