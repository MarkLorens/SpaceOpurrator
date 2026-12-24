extends Node
## Autoload GameState: owns the multiplayer SESSION.
##
## Holds the role (host/client), turns NetworkManager's raw transport events
## into game flow, and drives the scene transitions:
##   menu -> create/join -> host: name the room -> game room (wait for co-pilot)
##                       -> join: lobby -> tap a room -> game room
##   game room: both Ready, host presses Start  -> loading screen -> level 1
##   level won -> Next (either player)          -> next level
##   level lost -> Play Again (either player)   -> level 1
##   leave / drop                               -> main menu
## The UI calls host_game()/join_game()/set_ready()/start_game()/leave_game();
## everything else is reactions to NetworkManager signals.

const MAIN_MENU := "res://scenes/main_menu.tscn"
const CREATE_JOIN := "res://scenes/ui/create_join_room.tscn"
const LOBBY := "res://scenes/ui/lobby.tscn"
const GAME_ROOM := "res://scenes/ui/game_room.tscn"
## Shown between the game room and level 1; it calls enter_level() when done.
const LOADING := "res://scenes/ui/loading_screen.tscn"

## Every level shares this scene; what differs lives in LEVELS.
const LEVEL := "res://scenes/levels/level.tscn"
const LEVELS: Array[LevelConfig] = [
	preload("res://tres/level/level_1.tres"),
	preload("res://tres/level/level_2.tres"),
	preload("res://tres/level/level_3.tres"),
	preload("res://tres/level/level_4.tres"),
	preload("res://tres/level/level_5.tres"),
	preload("res://tres/level/level_6.tres"),
	preload("res://tres/level/level_7.tres"),
	preload("res://tres/level/level_8.tres"),
]
## All panel buttons and threats available to procedurally generated endless levels (L9+).
const ALL_COMPONENTS: Array[ButtonDef] = [
	preload("res://tres/tiles/component/battery.tres"),
	preload("res://tres/tiles/component/bomb.tres"),
	preload("res://tres/tiles/component/catnip.tres"),
	preload("res://tres/tiles/component/fish.tres"),
	preload("res://tres/tiles/component/milk.tres"),
	preload("res://tres/tiles/component/mouse.tres"),
	preload("res://tres/tiles/component/nuclear.tres"),
	preload("res://tres/tiles/component/pedal.tres"),
	preload("res://tres/tiles/component/rocket.tres"),
	preload("res://tres/tiles/component/switch.tres"),
	preload("res://tres/tiles/component/tnt.tres"),
]
const ALL_TOOLS: Array[ButtonDef] = [
	preload("res://tres/tiles/tools/engine.tres"),
	preload("res://tres/tiles/tools/swaft.tres"),
	preload("res://tres/tiles/tools/yarn.tres"),
]
const ALL_THREATS: Array[ThreatDef] = [
	preload("res://tres/enemies/cat.tres"),
	preload("res://tres/enemies/dog.tres"),
	preload("res://tres/enemies/planet.tres"),
]
const SETTINGS_PATH := "user://settings.cfg"

## How long the host waits for the client to disconnect before closing anyway.
const CLIENT_LEAVE_TIMEOUT := 2.0

## Fires on both peers each time a level loads.
signal level_started
## Fires on both peers whenever the room name, players or ready flags change.
signal room_changed
## Fires on both peers when play begins after the level's tutorial: once both
## players have closed it. Levels without a tutorial start running straight away.
signal play_started

var role: Role.Type = Role.Type.NONE
## True once both players are connected (and have closed the level's
## tutorial, if it has one). Gameplay waits on this.
var game_running := false
## Host-picked seed for any randomness both players must agree on (e.g. button
## layout). Re-rolled every level. 0 = not received yet.
var session_seed := 0
var level_index := 0
## Host only: totals for the whole run (every level and retry since Start),
## shown on the final win screen. Counted by the hud, reset when a run starts.
var run_solved := 0
var run_time := 0.0
## True if the player set a new local highest_level during the current run.
var new_record := false
## Result of the level that just ended; decides whether Continue restarts or advances.
var last_won := false
## Debug menu cheats, set on both peers by DebugMenu and cleared when the session ends.
var infinite_time := false  # the bar doesn't drain and puzzles don't time out
var cheats_used := false  # this session's scores aren't submitted to Game Center or kept as a record
var _current_level: LevelConfig
var level: LevelConfig:
	get: return _current_level if _current_level != null else LEVELS[0]
## Game room state, owned by the host and mirrored to the client.
var room_name := ""
var ready_by_peer := {}  # peer id -> bool; one entry per connected player
var in_room := false  # true from hosting/connecting until the first level loads
## Host only: the client's level scene is in the tree, so level-node RPCs to it
## will resolve. Reset on every level load.
var client_level_ready := false
var _pending_host_close := false  # host is waiting for the client to leave first
var _tutorials_closed := {}  # host only: peer id -> true once they closed this level's tutorial

func _ready() -> void:
	# Session RPCs (next level, leave) must land while the end/pause screen has the tree paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	NetworkManager.peer_joined.connect(_on_peer_joined)
	NetworkManager.peer_left.connect(_on_peer_left)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.connected_to_host.connect(_on_connected_to_host)
	NetworkManager.host_left.connect(_on_host_left)


# --- Session actions (called by the UI) ---

func host_game(new_room_name: String) -> void:
	if not NetworkManager.host(new_room_name):
		return

	_pending_host_close = false
	role = Role.Type.HOST
	room_name = new_room_name
	ready_by_peer = {1: false}
	in_room = true
	_change_scene(GAME_ROOM)


func join_game(address: String) -> void:
	if not NetworkManager.join(address):
		return

	_pending_host_close = false
	role = Role.Type.CLIENT


func leave_game() -> void:
	if role == Role.Type.HOST and _has_peers():
		_pending_host_close = true
		_request_client_leave.rpc()
		get_tree().create_timer(CLIENT_LEAVE_TIMEOUT).timeout.connect(_force_close_if_pending)
	else:
		_reset_to_menu()


## RPC the host sends to the client: "leave on your own". The client tears down
## its own connection, so the host later sees a clean, ordinary disconnect.
@rpc("authority", "call_remote", "reliable")
func _request_client_leave() -> void:
	_reset_to_menu()


# --- Game room ---

## Either player toggles their own ready flag; the host records it.
func set_ready(on: bool) -> void:
	_request_ready.rpc_id(1, on)


@rpc("any_peer", "call_local", "reliable")
func _request_ready(on: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not in_room or not ready_by_peer.has(id):
		return
	ready_by_peer[id] = on
	_sync_room.rpc(room_name, ready_by_peer)


## Host only: both players are here and ready.
func can_start() -> bool:
	return role == Role.Type.HOST and ready_by_peer.size() == 2 \
			and not ready_by_peer.values().has(false)


## Host only: starts level 1 for both players.
func start_game() -> void:
	if can_start():
		run_solved = 0
		run_time = 0.0
		new_record = false
		start_level(0, true)  # via the loading screen


@rpc("authority", "call_local", "reliable")
func _sync_room(new_room_name: String, ready_flags: Dictionary) -> void:
	room_name = new_room_name
	ready_by_peer = ready_flags
	room_changed.emit()


# --- Reactions to transport events ---

func _on_peer_joined(id: int) -> void:
	# The client moves itself to the game room on connect; the host just
	# records the new player, hides the (now full) room and shares room state.
	if role == Role.Type.HOST:
		ready_by_peer = {1: false, id: false}
		NetworkManager.set_advertising(false)
		_sync_room.rpc(room_name, ready_by_peer)


func _on_connected_to_host() -> void:
	in_room = true
	_change_scene(GAME_ROOM)


func _on_peer_left(_id: int) -> void:
	if role == Role.Type.HOST and in_room and not _pending_host_close:
		# Co-pilot left the game room: keep the room open for someone else.
		ready_by_peer = {1: false}
		NetworkManager.set_advertising(true)
		_sync_room.rpc(room_name, ready_by_peer)
	elif _pending_host_close:
		# We asked the client to leave; once none remain the server can close
		# safely (no peer attached).
		if not _has_peers():
			_reset_to_menu()
	else:
		_reset_to_menu()


func _on_host_left() -> void:
	_reset_to_menu()


func _on_connection_failed() -> void:
	role = Role.Type.NONE


# --- Levels ---

## Host only: loads level `index` on both peers with a fresh layout seed.
func start_level(index: int, show_loading := false) -> void:
	_load_level.rpc(index, randi() | 1, show_loading)  # seed never 0


## True when this level's threat and puzzle interface trade their editor-placed
## slots: a coin flip from the shared seed, so both peers agree. Bit 0 is always
## 1, so use bit 1.
func slots_swapped() -> bool:
	return session_seed & 2 != 0


func has_next_level() -> bool:
	return true


## Either player, from the end screen: next level after a win, back to level 1
## after a loss. The host decides.
func request_continue() -> void:
	_request_continue.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _request_continue() -> void:
	# game_running flips back on in _load_level, so a double press is ignored.
	if game_running:
		return
	if not last_won:
		# A loss restarts the whole run from level 1, totals included.
		run_solved = 0
		run_time = 0.0
		new_record = false
		start_level(0)
	elif has_next_level():
		start_level(level_index + 1)


@rpc("authority", "call_local", "reliable")
func _load_level(index: int, seed_value: int, show_loading: bool) -> void:
	level_index = index
	session_seed = seed_value
	_current_level = LEVELS[index] if index < LEVELS.size() else _build_endless_level(index, seed_value)
	in_room = false
	client_level_ready = false
	_tutorials_closed = {}
	get_tree().paused = false  # the end screen paused the previous level
	if show_loading:
		_change_scene(LOADING)  # the loading screen calls enter_level() when it finishes
	else:
		enter_level()


## Builds a deterministic LevelConfig for Level 9+ (`index >= LEVELS.size()`).
## Both peers share `seed_value`, so they generate the exact same level without RPCs.
func _build_endless_level(index: int, seed_value: int) -> LevelConfig:
	var n := (index + 1) - LEVELS.size()  # 1 on Level 9
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "endless", index])

	var comps: Array[ButtonDef] = ALL_COMPONENTS.duplicate()
	for i in range(comps.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: ButtonDef = comps[i]
		comps[i] = comps[j]
		comps[j] = tmp

	var comp_count := mini(ALL_COMPONENTS.size(), 6 + (n + 1) / 2)
	var pool: Array[ButtonDef] = []
	for i in comp_count:
		pool.append(comps[i])
	for tool_def in ALL_TOOLS:
		pool.append(tool_def)

	var cfg := LevelConfig.new()
	cfg.sequence_length = 4
	cfg.button_pool = pool
	cfg.combo_chance = 0.55
	cfg.threats = ALL_THREATS.duplicate()
	cfg.code_count = 3
	cfg.has_tutorial = false
	cfg.end_target = 120.0
	cfg.start_progress = 60.0
	cfg.drain_per_second = minf(1.05, 0.92 + 0.025 * n)
	cfg.solve_reward = 30.0
	cfg.puzzle_time = 34.0
	cfg.timeout_penalty = 15.0
	cfg.fail_penalty = minf(10.0, 3.0 + 1.0 * n)
	return cfg


## Local personal best (levels cleared) stored in user://settings.cfg.
func load_highest_level() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	return int(cfg.get_value("records", "highest_level", 0))


## Records a cleared level count locally if it beats the stored personal best.
## Preserves other sections (e.g. [audio]) in user://settings.cfg. Not once debug
## cheats were used.
func record_level_cleared(cleared: int) -> bool:
	if cheats_used:
		return false
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var best := int(cfg.get_value("records", "highest_level", 0))
	if cleared > best:
		cfg.set_value("records", "highest_level", cleared)
		cfg.save(SETTINGS_PATH)
		new_record = true
		return true
	return false


## Switches to the level chosen by _load_level. Both peers run the same fixed-
## length loading screen, so they arrive within a frame or two of each other.
func enter_level() -> void:
	if role == Role.Type.NONE:
		return  # session ended while loading
	game_running = not level.shows_tutorial()  # else play waits for both tutorials to close
	_change_scene(LEVEL)
	level_started.emit()


## Either player, when they close the level's tutorial. The host starts play
## once every player has.
func finish_tutorial() -> void:
	_tutorial_closed.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _tutorial_closed() -> void:
	if game_running:
		return
	var sender := multiplayer.get_remote_sender_id()
	_tutorials_closed[1 if sender == 0 else sender] = true  # 0 = the host's own call
	if _tutorials_closed.size() >= 1 + multiplayer.get_peers().size():
		_start_play.rpc()


@rpc("authority", "call_local", "reliable")
func _start_play() -> void:
	game_running = true
	play_started.emit()


## Client, once its level scene is in the tree. Goes through this autoload
## because it always exists on the host, unlike the level's nodes.
func report_level_ready() -> void:
	_client_level_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _client_level_ready() -> void:
	client_level_ready = true


# --- Helpers ---


func _force_close_if_pending() -> void:
	# The client never disconnected (crashed/froze) — close anyway so the host
	# isn't stuck on the pause menu forever.
	if _pending_host_close:
		_reset_to_menu()


func _has_peers() -> bool:
	return multiplayer.multiplayer_peer != null and not multiplayer.get_peers().is_empty()


func _reset_to_menu() -> void:
	_pending_host_close = false
	game_running = false
	session_seed = 0
	level_index = 0
	_current_level = null
	new_record = false
	room_name = ""
	ready_by_peer = {}
	in_room = false
	infinite_time = false
	cheats_used = false

	NetworkManager.leave()
	role = Role.Type.NONE
	get_tree().paused = false  # in case we were paused when the session ended
	_change_scene(MAIN_MENU)


func _change_scene(uid: String) -> void:
	get_tree().change_scene_to_file(uid)
