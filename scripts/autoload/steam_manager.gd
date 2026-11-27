extends Node
## Steamworks bootstrap (GodotSteam GDExtension). Autoload name: SteamManager.
## Initializes Steam when the official addons/godotsteam plugin is present and a Steam client
## is running; otherwise the game runs as usual (warning log only). Existing ENet / EOS
## multiplayer in scripts/net/ is unchanged. Optional lobby helpers below are unused unless
## something calls them -- a SteamMultiplayerPeer transport would be the next step.
##
## App ID: change APP_ID below and keep steam_appid.txt in the project root in sync. 480 is
## Valve's public Spacewar test ID. A real App ID needs a Steamworks partner account and the
## $100 USD Steam Direct fee. When a match is launched through Steam itself, steam_appid.txt
## is not required; keep it for editor / exported-exe testing outside Steam.

## Valve Spacewar test App ID. Swap this one constant (and steam_appid.txt) for a real App ID.
const APP_ID := 480
## Host + Net.MAX_CLIENTS (7).
const DEFAULT_LOBBY_MAX := 8
const LOBBY_TYPE_PRIVATE := 0
const LOBBY_TYPE_FRIENDS_ONLY := 1
const LOBBY_TYPE_PUBLIC := 2
const RESULT_OK := 1
const CHAT_ROOM_ENTER_RESPONSE_SUCCESS := 1
const INIT_OK := 0  # Steam.STEAM_API_INIT_RESULT_OK

signal lobby_created(ok: bool, lobby_id: int, message: String)
signal lobby_joined(ok: bool, lobby_id: int, message: String)
signal lobby_left()

var is_steam_running := false
var steam_id := 0
var persona_name := ""
var lobby_id := 0
var _api: Object = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _should_skip():
		return
	if not Engine.has_singleton("Steam") or not ClassDB.class_exists("Steam"):
		push_warning("SteamManager: GodotSteam is not loaded; running without Steam.")
		return
	_api = Engine.get_singleton("Steam")
	if _api == null:
		push_warning("SteamManager: Steam singleton missing; running without Steam.")
		return
	# steamInitEx(app_id, embed_callbacks). Callbacks are pumped in _process instead.
	var result: Variant = _api.call("steamInitEx", APP_ID, false)
	var status := INIT_OK + 1
	var verbal := "steamInitEx returned no result"
	if result is Dictionary:
		status = int(result.get("status", status))
		verbal = str(result.get("verbal", ""))
	if status != INIT_OK:
		push_warning("SteamManager: Steam init failed (status %d): %s. Running without Steam." % [status, verbal])
		_api = null
		return
	is_steam_running = true
	steam_id = int(_api.call("getSteamID"))
	persona_name = str(_api.call("getPersonaName"))
	if not _api.is_connected("lobby_created", Callable(self, "_on_lobby_created")):
		_api.connect("lobby_created", Callable(self, "_on_lobby_created"))
		_api.connect("lobby_joined", Callable(self, "_on_lobby_joined"))
		_api.connect("lobby_kicked", Callable(self, "_on_lobby_kicked"))
	print("SteamManager: Steam initialized as %s (%d), app %d." % [persona_name, steam_id, APP_ID])


func _process(_delta: float) -> void:
	if is_steam_running and _api != null:
		_api.call("run_callbacks")


func _exit_tree() -> void:
	if not is_steam_running or _api == null:
		return
	if lobby_id != 0:
		_api.call("leaveLobby", lobby_id)
		lobby_id = 0
	_api.call("steamShutdown")
	is_steam_running = false
	_api = null


func _should_skip() -> bool:
	# Same gate as Sfx / audio: headless runs and training workers stay offline.
	# Game.worker_id is filled in a deferred cmdline handler, so also read --worker= here.
	if DisplayServer.get_name() == "headless":
		return true
	if Game != null and int(Game.get("worker_id")) >= 0:
		return true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--worker="):
			return true
	return false


## Optional helper: create a Steam matchmaking lobby. Does not touch Net / ENet.
func create_lobby(max_members: int = DEFAULT_LOBBY_MAX, lobby_type: int = LOBBY_TYPE_PUBLIC) -> bool:
	if not is_steam_running or _api == null:
		push_warning("SteamManager.create_lobby: Steam is not running.")
		return false
	_api.call("createLobby", lobby_type, max_members)
	return true


## Optional helper: join a Steam lobby by its 64-bit ID. Does not touch Net / ENet.
func join_lobby(p_lobby_id: int) -> bool:
	if not is_steam_running or _api == null:
		push_warning("SteamManager.join_lobby: Steam is not running.")
		return false
	if p_lobby_id == 0:
		push_warning("SteamManager.join_lobby: lobby id is empty.")
		return false
	_api.call("joinLobby", p_lobby_id)
	return true


## Optional helper: leave the current Steam lobby, if any.
func leave_current_lobby() -> void:
	if not is_steam_running or _api == null or lobby_id == 0:
		return
	var leaving := lobby_id
	_api.call("leaveLobby", leaving)
	lobby_id = 0
	lobby_left.emit()


func _on_lobby_created(result: int, p_lobby: int) -> void:
	if result != RESULT_OK or p_lobby == 0:
		lobby_id = 0
		lobby_created.emit(false, 0, "Steam createLobby failed (result %d)." % result)
		return
	lobby_id = p_lobby
	lobby_created.emit(true, lobby_id, "")


func _on_lobby_joined(p_lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != CHAT_ROOM_ENTER_RESPONSE_SUCCESS or p_lobby == 0:
		lobby_id = 0
		lobby_joined.emit(false, 0, "Steam joinLobby failed (response %d)." % response)
		return
	lobby_id = p_lobby
	lobby_joined.emit(true, lobby_id, "")


func _on_lobby_kicked(_p_lobby: int, _admin_id: int, _due_to_disconnect: bool) -> void:
	lobby_id = 0
	lobby_left.emit()
