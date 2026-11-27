extends Node
## Lobby / room state (item 40). Child "Lobby" of the Game autoload (Game.lobby).
## The room lives on the HOST machine (peer 1, the one that opened it); every change is made there by
## _host_apply() and the whole room is broadcast to everyone (Game.net). Everyone else only sends
## requests through Game.net.send_request(); the host checks who asked. Solo = the same room with the
## network stubbed out: this machine is its own host and requests are applied locally.
##
## Room: players {peer: {name, ready, ping}}, host (peer with control), slots [{team survivor|monster|spectator,
## kind human|ai|empty, peer}], requests {peer: slot}, free_pick, locked, settings {id: value},
## state room|countdown|match. Item 42: new rooms start with 5 slots (4 open survivor seats + 1 open
## monster seat, host seated in the first survivor slot). The host can still add / remove slots (no
## maximum) and the match is whatever the slots say (N survivors vs M monsters, any of them
## human or AI; "empty" = an open human slot, skipped at start). Spectators = players without a
## team slot (or in a "spectator" slot). The controlling host can be handed to another player
## ("transfer host"); the match itself always runs on the machine that opened the room.

const SettingsSheet := preload("res://scripts/lobby/settings_sheet.gd")
const COUNTDOWN := 3.0

signal room_changed
signal message(text: String)

var sheet: RefCounted = null      # SettingsSheet; null = no room open
var room := {}
var local_name := "Player"
var _countdown_left := -1.0


func is_open() -> bool:
	return sheet != null and not room.is_empty()


func my_id() -> int:
	return Game.net.local_id()


func is_host() -> bool:
	return is_open() and int(room.get("host", 1)) == my_id()


func is_server() -> bool:
	return Game.net.is_server()


# --------------------------------------------------------------------------- open / close
## New room at the defaults. online = hosting for other players (Net must already be hosting).
func open_room(online := false) -> void:
	sheet = SettingsSheet.new()
	sheet.restore()
	room = {
		"players": {1: {"name": local_name, "ready": false, "ping": 0}},
		"host": 1,
		"slots": [
			{"team": "survivor", "kind": "human", "peer": 1},
			{"team": "survivor", "kind": "empty", "peer": 0},
			{"team": "survivor", "kind": "empty", "peer": 0},
			{"team": "survivor", "kind": "empty", "peer": 0},
			{"team": "monster", "kind": "empty", "peer": 0},
		],
		"requests": {},
		"free_pick": false,
		"locked": false,
		"online": online,
		"settings": sheet.values.duplicate(),
		"state": "room",
		"countdown": 0.0,
	}
	room_changed.emit()  # item 42: 4 survivors + 1 monster; host is in the first survivor seat


## Joined someone else's room: the state arrives from the host.
func open_client_room() -> void:
	sheet = SettingsSheet.new()
	room = {}


func close_room() -> void:
	if sheet != null:
		sheet.restore()
	sheet = null
	room = {}
	_countdown_left = -1.0
	room_changed.emit()


func _slots() -> Array:
	return room.get("slots", [])


func _fill_ai(idx: int) -> void:
	var s: Dictionary = _slots()[idx]
	s["kind"] = "ai"
	s["peer"] = 0


const TEAMS := ["survivor", "monster", "spectator"]


## The dropdown entries of a slot: [label, team, kind]. Human = an open seat ("empty") until a
## player is put in it (move / drag / Take / request + approve).
static func slot_choices() -> Array:
	return [
		["Survivor (Human)", "survivor", "human"],
		["Survivor (AI)", "survivor", "ai"],
		["Monster (Human)", "monster", "human"],
		["Monster (AI)", "monster", "ai"],
		["Spectator", "spectator", "human"],
	]


func slot_of(peer: int) -> int:
	var sl := _slots()
	for i in sl.size():
		if sl[i]["kind"] == "human" and int(sl[i]["peer"]) == peer:
			return i
	return -1


func spectators() -> Array:
	var out: Array = []
	for p in room.get("players", {}):
		var i := slot_of(int(p))
		if i < 0 or str(_slots()[i]["team"]) == "spectator":
			out.append(int(p))
	return out


func player_name(peer: int) -> String:
	return str(room.get("players", {}).get(peer, {}).get("name", "Player %d" % peer))


func changed_count() -> int:
	if sheet == null:
		return 0
	sheet.values = room.get("settings", sheet.values)
	return sheet.changes().size()


# --------------------------------------------------------------------------- requests (everyone)
## Every room action goes through here: host actions and player requests alike.
func request(op: String, args: Array = []) -> void:
	Game.net.send_request(op, args)


## Runs on the server only. from = the peer that asked.
func _host_apply(op: String, args: Array, from: int) -> void:
	if not is_open() or not is_server():
		return
	var host := int(room["host"])
	var is_ctl := from == host
	var players: Dictionary = room["players"]
	if not players.has(from):
		return
	var sl := _slots()
	match op:
		# ---- any player
		"ready":
			players[from]["ready"] = bool(args[0])
		"request_slot":
			var i := int(args[0])
			if i < 0:
				_vacate(from)
				room["requests"].erase(from)
			elif i < sl.size() and (bool(room["free_pick"]) or is_ctl) and sl[i]["kind"] != "human":
				_put(from, i)
			elif i < sl.size():
				room["requests"][from] = i
				message.emit("%s asks for the %s slot" % [player_name(from), sl[i]["team"]])
		"rename":
			players[from]["name"] = str(args[0]).left(24)
		"leave":
			_remove_player(from)
		_:
			if not is_ctl:
				return  # everything below is host-only
			_host_only(op, args)
	room["settings"] = sheet.values.duplicate()
	_broadcast()


func _host_only(op: String, args: Array) -> void:
	var sl := _slots()
	var players: Dictionary = room["players"]
	match op:
		"approve":
			var p := int(args[0])
			if room["requests"].has(p):
				_put(p, int(room["requests"][p]))
		"deny":
			room["requests"].erase(int(args[0]))
		"move":  # move player -> slot (-1 = spectators)
			var p := int(args[0])
			var i := int(args[1])
			if i < 0:
				_vacate(p)
			elif i < sl.size():
				_put(p, i)
		"slot_kind":  # slot, kind ai|empty
			var i := int(args[0])
			if i >= 0 and i < sl.size():
				if sl[i]["kind"] == "human":
					players[int(sl[i]["peer"])]["ready"] = false
				sl[i]["kind"] = str(args[1])
				sl[i]["peer"] = 0
		"add_slot":  # item 42: one more slot (default: an open survivor seat for a human)
			var team := str(args[0]) if args.size() > 0 else "survivor"
			sl.append({"team": team if team in TEAMS else "survivor", "kind": str(args[1]) if args.size() > 1 else "empty",
				"peer": 0})
		"remove_slot":
			var i := int(args[0])
			if i >= 0 and i < sl.size():
				if sl[i]["kind"] == "human" and players.has(int(sl[i]["peer"])):
					players[int(sl[i]["peer"])]["ready"] = false
				sl.remove_at(i)
				var reqs: Dictionary = room["requests"]
				for p in reqs.keys():
					if int(reqs[p]) == i:
						reqs.erase(p)
					elif int(reqs[p]) > i:
						reqs[p] = int(reqs[p]) - 1
		"slot_set":  # slot, team, kind human|ai  (the slot dropdown)
			var i := int(args[0])
			if i >= 0 and i < sl.size():
				var team := str(args[1])
				var kind := str(args[2])
				sl[i]["team"] = team if team in TEAMS else "survivor"
				if kind == "ai" and sl[i]["team"] != "spectator":
					if sl[i]["kind"] == "human" and players.has(int(sl[i]["peer"])):
						players[int(sl[i]["peer"])]["ready"] = false
					sl[i]["kind"] = "ai"
					sl[i]["peer"] = 0
				elif sl[i]["kind"] != "human":
					sl[i]["kind"] = "empty"  # open seat, waits for a player
					sl[i]["peer"] = 0
		"swap":
			_swap_teams()
		"randomize":
			_randomize_teams()
		"kick":
			var p := int(args[0])
			if p != 1:
				_remove_player(p)
				Game.net.kick(p)
		"lock":
			room["locked"] = bool(args[0])
		"free_pick":
			room["free_pick"] = bool(args[0])
		"transfer_host":
			var p := int(args[0])
			if players.has(p):
				room["host"] = p
		"set":
			sheet.values = room["settings"]
			sheet.set_value(str(args[0]), args[1])
		"reset":
			sheet.values = room["settings"]
			sheet.reset(str(args[0]))
		"reset_tab":
			sheet.values = room["settings"]
			sheet.reset_tab(str(args[0]))
		"reset_all":
			sheet.reset_all()
		"start":
			_start(bool(args[0]) if args.size() > 0 else false)
		"cancel_start":
			_countdown_left = -1.0
			room["state"] = "room"


## Swap sides: every survivor slot becomes a monster slot and the other way round (occupants stay).
func _swap_teams() -> void:
	for s in _slots():
		if s["team"] == "survivor":
			s["team"] = "monster"
		elif s["team"] == "monster":
			s["team"] = "survivor"


## Randomize sides: shuffle the occupants (humans, AIs, open seats) across the survivor / monster
## slots; the slot teams themselves stay, so the N-vs-M shape is kept.
func _randomize_teams() -> void:
	var idx: Array = []
	var occ: Array = []
	for i in _slots().size():
		var s: Dictionary = _slots()[i]
		if s["team"] != "spectator":
			idx.append(i)
			occ.append({"kind": s["kind"], "peer": s["peer"]})
	occ.shuffle()
	for j in idx.size():
		_slots()[idx[j]].merge(occ[j], true)


func _put(peer: int, i: int) -> void:
	var sl := _slots()
	_vacate(peer)
	if sl[i]["kind"] == "human":
		room["players"][int(sl[i]["peer"])]["ready"] = false  # bumped to spectators
	sl[i]["kind"] = "human"
	sl[i]["peer"] = peer
	room["requests"].erase(peer)
	room["players"][peer]["ready"] = false


func _vacate(peer: int) -> void:
	var i := slot_of(peer)
	if i >= 0:
		_slots()[i]["kind"] = "empty"
		_slots()[i]["peer"] = 0


func _remove_player(peer: int) -> void:
	if peer == 1:
		return
	_vacate(peer)
	room["requests"].erase(peer)
	room["players"].erase(peer)
	if int(room["host"]) == peer:
		room["host"] = 1


## Server: a new peer connected (Net). Locked rooms refuse.
func peer_joined(peer: int, pname: String) -> bool:
	if not is_open() or bool(room["locked"]) or room["state"] != "room":
		return false
	room["players"][peer] = {"name": pname.left(24) if pname != "" else "Player %d" % peer, "ready": false, "ping": 0}
	message.emit("%s joined" % player_name(peer))
	_broadcast()
	return true


func peer_left(peer: int) -> void:
	if not is_open() or not room["players"].has(peer):
		return
	var n := player_name(peer)
	_remove_player(peer)
	message.emit("%s left" % n)
	_broadcast()


func _broadcast() -> void:
	Game.net.broadcast_room(room)
	room_changed.emit()


## Client: the host sent the room.
func receive_room(state: Dictionary) -> void:
	room = state
	if sheet != null:
		sheet.values = room.get("settings", {}).duplicate()
	room_changed.emit()


# --------------------------------------------------------------------------- start
## Who still blocks a normal start (force start ignores it).
func not_ready() -> Array:
	var out: Array = []
	for s in _slots():
		if s["kind"] == "human" and int(s["peer"]) != int(room["host"]) and not bool(room["players"].get(int(s["peer"]), {}).get("ready", false)):
			out.append(int(s["peer"]))
	return out


func _start(force: bool) -> void:
	if room["state"] != "room":
		return
	if not force and not not_ready().is_empty():
		message.emit("Not everyone is ready (Force start to go anyway)")
		return
	var open := 0  # item 42: no minimum; open human seats are simply left out of the match
	for s in _slots():
		if s["kind"] == "empty" and s["team"] != "spectator":
			open += 1
	if open > 0:
		message.emit("%d open slot(s) nobody took are left out" % open)
	room["state"] = "countdown"
	_countdown_left = COUNTDOWN
	room["countdown"] = COUNTDOWN


func _process(delta: float) -> void:
	if _countdown_left < 0.0 or not is_server():
		return
	var before := ceili(_countdown_left)
	_countdown_left -= delta
	if ceili(_countdown_left) != before:
		room["countdown"] = maxf(0.0, _countdown_left)
		_broadcast()
	if _countdown_left <= 0.0:
		_countdown_left = -1.0
		_launch()


## Resolve random map / seed, then everyone loads the same match.
func _launch() -> void:
	sheet.values = room["settings"]
	var map := str(sheet.get_value("map"))
	if map == "random":
		var ids: Array = Game.MAPS.keys().filter(func(id: String) -> bool: return not Game.NON_RANDOM_MAPS.has(id))
		map = ids[randi() % ids.size()]
	var match_seed := int(sheet.get_value("seed"))
	if match_seed == 0:
		match_seed = randi_range(1, 2147483646)
	var r := match_roles(_slots())
	var roles: Dictionary = r["roles"]
	room["state"] = "match"
	for p in room["players"]:
		room["players"][p]["ready"] = false
	var info := {"settings": room["settings"].duplicate(), "map": map, "seed": match_seed, "roles": roles, "roster": r["roster"],
		"changes": Array(sheet.change_lines())}
	_broadcast()
	Game.net.begin_match(info)


## Slots -> actors of the match. Keys: "survivor", "survivor2", ... / "hunter", "hunter2", ... in slot
## order (the first of each side is the scene's own Survivor / Hunter node). Open seats and spectator
## slots are left out. {roles: {key: {kind, peer}}, roster: [keys]}
static func match_roles(slots: Array) -> Dictionary:
	var roles := {}
	var roster: Array = []
	var n := {"survivor": 0, "hunter": 0}
	for s in slots:
		if s["team"] == "spectator" or s["kind"] == "empty" or (s["kind"] == "human" and int(s["peer"]) <= 0):
			continue
		var side := "hunter" if s["team"] == "monster" else "survivor"
		n[side] += 1
		var key: String = side if n[side] == 1 else "%s%d" % [side, n[side]]
		roles[key] = {"kind": s["kind"], "peer": int(s["peer"])}
		roster.append(key)
	return {"roles": roles, "roster": roster}


## Everyone (host + clients) when the match info arrives.
func start_match_local(info: Dictionary) -> void:
	sheet.values = info["settings"].duplicate()
	Game.begin_lobby_match(info)


## After a match: back to the same room with the same settings (server resets the state).
func back_to_room() -> void:
	if is_server() and is_open():
		room["state"] = "room"
		_broadcast()
		Game.net.send_all_to_room()
	Game.go_to_room()
