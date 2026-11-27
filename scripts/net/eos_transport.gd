extends RefCounted
## Epic Online Services transport (item 41). Same interface as transport_factory's EnetTransport,
## plus async host/join (EOS needs a login and a lobby lookup first) and a per-peer link kind.
##
## Uses ONLY the GDExtension of 3ddelano's free MIT plugin "epic-online-services-godot" (EOSG 2.3.1):
## the IEOS engine singleton and the EOSGMultiplayerPeer class. The plugin's GDScript layer (eos.gd,
## HAuth/HLobbies autoloads) is not used, so project.godot stays untouched; IEOS only reads option
## properties by name, so the small Opts objects below stand in for the plugin's option classes.
## Nothing here compile-depends on the extension: without the binaries the EOS option just says so.
##
## Flow: platform init -> device-id Connect login (no Epic account needed, gives a Product User ID)
## -> host: EOSGMultiplayerPeer.create_server + an EOS lobby carrying a 6-letter "code" attribute;
## join: lobby search by code -> lobby owner's PUID -> create_client. EOS P2P does NAT punch-through
## and falls back to Epic's relay automatically; peer_connection_established says which one.

const SOCKET := "fbound"
const KEYS_PATHS := ["user://eos_keys.cfg", "res://eos_keys.cfg"]
const KEY_NAMES := ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
const NO_KEYS_MSG := "Epic Online Services needs your free Epic keys: copy eos_keys.template.cfg to eos_keys.cfg in the game folder and paste them in (see docs/EOS_SETUP.md). Direct IP / LAN still works."
const NO_PLUGIN_MSG := "The Epic Online Services plugin is not loaded (missing addons/epic-online-services-godot/bin files for this OS - see docs/EOS_SETUP.md). Direct IP / LAN still works."
const CODE_ALPHA := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const TIMEOUT := 15.0
# EOS result codes / enums (EOS SDK values, same as the plugin's eos.gd)
const R_SUCCESS := 0
const R_ALREADY_CONFIGURED := 15
const R_DUPLICATE := 24
const CRED_DEVICEID := 10
const CMP_EQUAL := 0
const VIS_PUBLIC := 0
const PERM_PUBLIC := 0
const FLAG_DISABLE_OVERLAY := 0x2 | 0x4
const NET_DIRECT := 1
const NET_RELAYED := 2

## Note: IEOS turns a missing (null) string option into "<null>", so every string it reads is set.
## Process-wide EOS state (the SDK platform can only be created once per run).
static var _platform_ok := false
static var _puid := ""

var name := "Epic Online Services"
var last_error := ""
var code := ""          # host: the invite code; client: the code that was joined
var lobby_id := ""
var keys_path_override := ""   # tests: read keys from this file instead
var _peer: MultiplayerPeer = null
var _links := {}        # remote PUID -> NET_DIRECT / NET_RELAYED


class Opts extends RefCounted:
	var d := {}
	func _init(p := {}) -> void:
		d = p
	func _get(prop: StringName) -> Variant:
		return d.get(String(prop))


static func plugin_loaded() -> bool:
	return Engine.has_singleton("IEOS") and ClassDB.class_exists("EOSGMultiplayerPeer")


func _ieos() -> Object:
	return Engine.get_singleton("IEOS")


## {ok, keys, path, message}. Placeholder / empty values count as missing.
func load_keys() -> Dictionary:
	var paths: Array = [keys_path_override] if keys_path_override != "" else KEYS_PATHS
	for p in paths:
		if not FileAccess.file_exists(p):
			continue
		var cf := ConfigFile.new()
		if cf.load(p) != OK:
			return {"ok": false, "message": "Could not read %s" % p}
		var k := {}
		for n in KEY_NAMES:
			var v := str(cf.get_value("eos", n, "")).strip_edges()
			if v == "" or v.begins_with("PASTE"):
				return {"ok": false, "message": NO_KEYS_MSG + "  (%s is not filled in, in %s)" % [n, p]}
			k[n] = v
		k["encryption_key"] = str(cf.get_value("eos", "encryption_key", "")).strip_edges()
		if k["encryption_key"].length() != 64:
			k["encryption_key"] = "1111111111111111111111111111111111111111111111111111111111111111"
		return {"ok": true, "keys": k, "path": p}
	return {"ok": false, "message": NO_KEYS_MSG}


## Call every frame while EOS is in use (Net._process does).
func tick() -> void:
	if _platform_ok:
		_ieos().tick()


## Plugin + keys + platform + login. False with last_error set (the "add your keys" message etc.).
func ensure_ready(display_name: String) -> bool:
	if not plugin_loaded():
		last_error = NO_PLUGIN_MSG
		return false
	var lk := load_keys()
	if not bool(lk.get("ok", false)):
		last_error = str(lk["message"])
		return false
	var ieos := _ieos()
	if not _platform_ok:
		var r := int(ieos.platform_interface_initialize(Opts.new({"product_name": "FacilityBound", "product_version": "1.0"})))
		if r != R_SUCCESS and r != R_ALREADY_CONFIGURED:
			last_error = "EOS initialize failed (result %d)" % r
			return false
		var k: Dictionary = lk["keys"]
		var co := Opts.new({
			"product_id": k["product_id"], "sandbox_id": k["sandbox_id"], "deployment_id": k["deployment_id"],
			"client_id": k["client_id"], "client_secret": k["client_secret"], "encryption_key": k["encryption_key"],
			"cache_directory": ProjectSettings.globalize_path("user://eos_cache"), "flags": FLAG_DISABLE_OVERLAY,
			"is_server": false, "tick_budget_in_milliseconds": 0, "rtc_options": Opts.new(),
			"override_country_code": "", "override_locale_code": ""})
		DirAccess.make_dir_recursive_absolute("user://eos_cache")
		if not bool(ieos.platform_interface_create(co)):
			last_error = "EOS platform create failed - check the keys in %s" % lk["path"]
			return false
		_platform_ok = true
	if _puid != "":
		return true
	ieos.connect_interface_create_device_id(Opts.new({"device_model": "%s %s" % [OS.get_name(), OS.get_model_name()]}))
	var cr: Dictionary = await _wait(Signal(ieos, "connect_interface_create_device_id_callback"))
	var crc := int(cr.get("result_code", -1))
	if crc != R_SUCCESS and crc != R_DUPLICATE:
		last_error = "EOS device login failed (create device id: %s)" % _rc(cr)
		return false
	ieos.connect_interface_login(Opts.new({
		"credentials": Opts.new({"type": CRED_DEVICEID, "token": null}),
		"user_login_info": Opts.new({"display_name": display_name.substr(0, 32)})}))
	var lr: Dictionary = await _wait(Signal(ieos, "connect_interface_login_callback"))
	if int(lr.get("result_code", -1)) != R_SUCCESS or str(lr.get("local_user_id", "")) == "":
		last_error = "EOS login failed (%s) - check the client id/secret and that the client policy allows Connect login, Lobbies and P2P" % _rc(lr)
		return false
	_puid = str(lr["local_user_id"])
	return true


## Host: login, P2P server socket, then an EOS lobby holding the invite code. Null on failure.
func host_async(display_name: String, max_clients: int) -> MultiplayerPeer:
	if not await ensure_ready(display_name):
		return null
	var p: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer")
	var err := int(p.call("create_server", SOCKET))
	if err != OK:
		last_error = "EOS P2P server failed (%s)" % error_string(err)
		return null
	_watch(p)
	var ieos := _ieos()
	code = ""
	for i in 6:
		code += CODE_ALPHA[randi() % CODE_ALPHA.length()]
	ieos.lobby_interface_create_lobby(Opts.new({
		"local_user_id": _puid, "max_lobby_members": max_clients + 1, "permission_level": PERM_PUBLIC,
		"bucket_id": "fbound", "presence_enabled": false, "allow_invites": true, "enable_join_by_id": true,
		"disable_host_migration": true, "enable_rtc_room": false, "lobby_id": "", "allowed_platform_ids": [],
		"crossplay_opt_out": false, "rejoin_after_kick_requires_invite": false, "rtc_room_join_action_type": 0}))
	var cl: Dictionary = await _wait(Signal(ieos, "lobby_interface_create_lobby_callback"))
	if int(cl.get("result_code", -1)) != R_SUCCESS:
		last_error = "EOS lobby create failed (%s)" % _rc(cl)
		p.close()
		return null
	lobby_id = str(cl.get("lobby_id", ""))
	var mr: Dictionary = ieos.lobby_interface_update_lobby_modification(Opts.new({"local_user_id": _puid, "lobby_id": lobby_id}))
	var mod: Object = mr.get("lobby_modification")
	if int(mr.get("result_code", -1)) != R_SUCCESS or mod == null:
		last_error = "EOS lobby update failed (%s)" % _rc(mr)
		return _fail_host(p)
	mod.call("add_attribute", "code", code, VIS_PUBLIC)
	ieos.lobby_interface_update_lobby(Opts.new({"lobby_modification": mod}))
	var ur: Dictionary = await _wait(Signal(ieos, "lobby_interface_update_lobby_callback"))
	if int(ur.get("result_code", -1)) != R_SUCCESS:
		last_error = "EOS lobby code publish failed (%s)" % _rc(ur)
		return _fail_host(p)
	_peer = p
	return p


func _fail_host(p: MultiplayerPeer) -> MultiplayerPeer:
	_destroy_lobby()
	p.close()
	return null


## Join: login, find the lobby by code, connect P2P to its owner. Null on failure.
func join_async(display_name: String, p_code: String) -> MultiplayerPeer:
	code = p_code.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if code.length() != 6:
		last_error = "An Epic invite code has 6 letters/digits (got \"%s\")" % p_code
		return null
	if not await ensure_ready(display_name):
		return null
	var ieos := _ieos()
	var sr: Dictionary = ieos.lobby_interface_create_lobby_search(Opts.new({"max_results": 5}))
	var search: Object = sr.get("lobby_search")
	if int(sr.get("result_code", -1)) != R_SUCCESS or search == null:
		last_error = "EOS lobby search failed (%s)" % _rc(sr)
		return null
	search.call("set_parameter", "code", code, CMP_EQUAL)
	search.call("find", _puid)
	var fr: Dictionary = await _wait(Signal(ieos, "lobby_search_find_callback"))
	if int(fr.get("result_code", -1)) != R_SUCCESS or int(search.call("get_search_result_count")) < 1:
		last_error = "No room found for code %s (%s)" % [code, _rc(fr) if fr.has("result_code") else "no answer"]
		return null
	var cp: Dictionary = search.call("copy_search_result_by_index", 0)
	var details: Object = cp.get("lobby_details")
	var owner := str(details.call("get_lobby_owner")) if details else ""
	if owner == "":
		last_error = "Room %s found but its host is unknown" % code
		return null
	var p: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer")
	var err := int(p.call("create_client", SOCKET, owner))
	if err != OK:
		last_error = "EOS P2P connect failed (%s)" % error_string(err)
		return null
	_watch(p)
	_peer = p
	return p


func _watch(p: MultiplayerPeer) -> void:
	_links = {}
	p.connect("peer_connection_established", func(d: Dictionary) -> void:
		_links[str(d.get("remote_user_id", ""))] = int(d.get("network_type", 0)))


## "Direct" / "Relayed" / "" for a peer id of the current MultiplayerPeer.
func link_kind(mp: MultiplayerPeer, peer_id: int) -> String:
	if mp == null or not mp.has_method("get_peer_user_id"):
		return ""
	var t := int(_links.get(str(mp.call("get_peer_user_id", peer_id)), 0))
	return "Direct" if t == NET_DIRECT else ("Relayed" if t == NET_RELAYED else "")


func ping_ms(_mp: MultiplayerPeer, _peer_id: int) -> int:
	return -1  # EOS P2P has no RTT stat: Net measures an app-level ping instead


func open_port(_port: int) -> Dictionary:
	return {"ok": false, "external_ip": "", "message": "EOS: no port forwarding needed"}


func close_port(_port: int) -> void:
	_destroy_lobby()


func address_hint() -> Dictionary:
	return {"lan": [], "tailscale": []}


func _destroy_lobby() -> void:
	if lobby_id != "" and _platform_ok and _puid != "":
		_ieos().lobby_interface_destroy_lobby(Opts.new({"local_user_id": _puid, "lobby_id": lobby_id}))
	lobby_id = ""


## Await a callback signal with a timeout; {} on timeout.
func _wait(sig: Signal) -> Dictionary:
	var box := {"done": false, "v": {}}
	var on := func(v: Variant) -> void:
		if not box["done"]:
			box["done"] = true
			box["v"] = v if v is Dictionary else {}
	sig.connect(on, CONNECT_ONE_SHOT)
	var tree := Engine.get_main_loop() as SceneTree
	var t0 := Time.get_ticks_msec()
	while not box["done"] and Time.get_ticks_msec() - t0 < TIMEOUT * 1000.0:
		await tree.process_frame
		tick()  # also pumped by Net._process; an extra tick is harmless
	if not box["done"]:
		if sig.is_connected(on):
			sig.disconnect(on)
		return {"result_code": -1, "timeout": true}
	return box["v"]


func _rc(d: Dictionary) -> String:
	if d.get("timeout", false):
		return "no answer from Epic in %d s" % int(TIMEOUT)
	var names := {2: "InvalidCredentials: Epic doesn't know this client id/secret", 3: "InvalidUser", 10: "InvalidParameters",
		14: "NotConfigured", 1: "NoConnection: no internet?"}
	var c := int(d.get("result_code", -1))
	return "EOS result %d %s" % [c, names.get(c, "")]
