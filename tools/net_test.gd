extends Node
## Local peer-to-peer test (item 40). Two headless instances on 127.0.0.1 (started by Game):
##   godot --headless --path . -- --net-test=host --no-upnp --net-dc=ai     (log /tmp/net_host.log)
##   godot --headless --path . -- --net-test=join                           (log /tmp/net_join.log)
## join: connects, the room arrives, a host-only edit is refused, requests the monster slot, readies.
## host: approves the request, changes settings + seed, starts (normal start = everyone ready).
## Both: settings + seed + map arrive, loading barrier, the client holds W for 3 s as the monster ->
## host sees its monster move (remote input), client counts snapshots, checks its prediction error,
## the survivor puppet is placed from snapshots; then the client leaves -> host: AI takes over.
## AI learning is off in the sheet (no memory written). No full match.

const PORT := 24690
var role := "host"
var _lines: PackedStringArray = []
var _pass := 0
var _fail := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	(_host if role == "host" else _join).call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await _wait(0.1)
		t += 0.1
	return cond.call()


func _log(s: String) -> void:
	print("[net-%s] %s" % [role, s])
	_lines.append(s)


func _check(name: String, ok: bool, detail := "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	_log("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _spots(w: Node) -> String:
	var a: Array = []
	for o in w.objectives:
		if o.active and o.kind != Objective.Kind.BREAKER:
			a.append(str(o.name))
	a.sort()
	return ",".join(a)


func _world_live() -> bool:
	return Game.world != null and is_instance_valid(Game.world) and Game.world.is_inside_tree() and not Game.world.net_waiting


func _host() -> void:
	var lb: Node = Game.lobby
	Game.net.player_name = "Host"
	Game.net.use_upnp = false
	Game.host_online_room(PORT)
	await _wait(0.3)
	_check("hosting", Game.net.online and lb.is_open() and lb.room["online"])
	# item 42: rooms start empty -> host takes a survivor seat, opens a monster seat for the client
	lb.request("add_slot", ["survivor", "empty"])
	lb.request("add_slot", ["monster", "empty"])
	lb.request("move", [1, 0])
	var joined := await _until(func() -> bool: return lb.room["players"].size() >= 2, 40.0)
	_check("client joined the room", joined, str(lb.room["players"].keys()))
	if not joined:
		return _finish()
	var cid := 0
	for p in lb.room["players"]:
		if int(p) != 1:
			cid = int(p)
	_check("client starts as a spectator", lb.spectators().has(cid))
	var asked := await _until(func() -> bool: return lb.room["requests"].has(cid), 20.0)
	_check("client asked for a slot", asked, str(lb.room["requests"]))
	lb.request("approve", [cid])
	await _wait(0.2)
	_check("approved into the monster slot", lb.slot_of(cid) == 1)
	for kv in [["m_speed", 130], ["seed", 777], ["map", "airport"], ["ai_learning", false]]:
		lb.request("set", kv)
	var rdy := await _until(func() -> bool: return lb.not_ready().is_empty(), 20.0)
	_check("client ready", rdy)
	await _wait(1.2)
	var ping := int(lb.room["players"][cid].get("ping", -1))
	_check("ping measured for the client", ping >= 0, "%d ms" % ping)
	lb.request("start", [false])
	var live := await _until(_world_live, 40.0)
	_check("match live after every player loaded", live and Game.net._loaded.has(cid))
	if not live:
		return _finish()
	var w: Node = Game.world
	_check("monster driven by the client's inputs", w.hunter.net_driven and w.hunter.brain == null)
	_check("host plays the survivor", w.survivor.is_player)
	_log("layout %s seed %d" % [_spots(w), Game.match_seed])
	var p0: Vector3 = w.hunter.global_position
	await _wait(4.0)
	var moved: float = w.hunter.global_position.distance_to(p0)
	_check("remote monster moved on the host", moved > 1.0, "%.1f m" % moved)
	var left := await _until(func() -> bool: return lb.room["players"].size() == 1, 25.0)
	_check("client disconnect noticed", left)
	await _wait(0.3)
	_check("AI took over the monster", w.hunter.brain != null and not w.hunter.net_driven and Game.net_roles.get("hunter") == "ai")
	await _wait(1.0)
	_finish()


func _join() -> void:
	var lb: Node = Game.lobby
	var hs: HunterStats = load("res://balance/hunter_stats.tres")
	var base := hs.base_speed
	Game.net.player_name = "Client"
	await _wait(1.0)
	Game.join_online_room("127.0.0.1:%d" % PORT)
	var got := await _until(func() -> bool: return lb.is_open(), 30.0)
	_check("room received from the host", got)
	if not got:
		return _finish()
	_check("not the host", not lb.is_host())
	lb.request("set", ["m_speed", 50])
	await _wait(0.6)
	_check("host-only edit refused", int(lb.sheet.get_value("m_speed")) == 100)
	var code: String = Game.net.TransportFactory.encode_invite("127.0.0.1", PORT)
	var dec: Dictionary = Game.net.TransportFactory.decode_target(code)
	_check("invite code round trip", dec.get("address") == "127.0.0.1" and int(dec.get("port")) == PORT, code)
	lb.request("request_slot", [1])
	var me: int = lb.my_id()
	var in_slot := await _until(func() -> bool: return lb.slot_of(me) == 1, 20.0)
	_check("got the monster slot", in_slot)
	lb.request("ready", [true])
	var live := await _until(func() -> bool: return Game.lobby_match and _world_live(), 60.0)
	_check("match live on the client", live)
	if not live:
		return _finish()
	var w: Node = Game.world
	_check("settings arrived (monster speed 130%)", is_equal_approx(hs.base_speed, base * 1.3), "%.2f" % hs.base_speed)
	_check("seed + map arrived", Game.match_seed == 777 and Game.map_id == "airport")
	_check("you play the monster, survivor is a puppet", w.hunter.is_player and w.survivor.net_puppet)
	_log("layout %s seed %d" % [_spots(w), Game.match_seed])
	var n0: int = Game.net.snaps_received
	var p0: Vector3 = w.hunter.global_position
	Input.action_press("move_up")
	await _wait(3.0)
	Input.action_release("move_up")
	var n: int = Game.net.snaps_received - n0
	_check("snapshots streaming (~20 Hz)", n >= 40, "%d in 3 s" % n)
	var moved: float = w.hunter.global_position.distance_to(p0)
	_check("own monster moves at once (prediction)", moved > 1.0, "%.1f m" % moved)
	await _wait(0.5)
	_check("prediction error small", Game.net.last_correction < 1.5, "%.2f m" % Game.net.last_correction)
	_check("survivor puppet placed from snapshots", w.survivor.global_position.length() > 0.5)
	_finish_soon()


func _finish_soon() -> void:
	_log("RESULT %d passed, %d failed" % [_pass, _fail])
	_write()
	Game.go_to_menu()  # disconnect -> host test checks the AI takeover
	await _wait(1.0)
	get_tree().quit(0 if _fail == 0 else 1)


func _finish() -> void:
	_log("RESULT %d passed, %d failed" % [_pass, _fail])
	_write()
	get_tree().quit(0 if _fail == 0 else 1)


func _write() -> void:
	var f := FileAccess.open("/tmp/net_%s.log" % role if OS.get_name() != "Windows" else "user://net_%s.log" % role, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines) + "\n")
