extends CanvasLayer
## Autoload DebugMenu: cheats for playtesting on two phones. Jump to any level,
## freeze the clock, solve the puzzle, or go straight to an end screen.
##
## Only exists in debug builds: running from the editor, or exported with
## "Export With Debug" on. In a release build it removes itself on startup.
## Either player can use it. The host carries everything out, so both phones
## stay in step (both need a debug build).
##
## Using it blocks Game Center scores and the saved record until the session ends
## (GameState.cheats_used).

## Endless levels to offer after the handmade ones: the first, and the first at
## full difficulty (see GameState._build_endless_level).
const ENDLESS_LEVELS: Array[int] = [9, 17]
const BUTTON_SIZE := Vector2(220, 150)
const FONT_SIZE := 48
const BUTTON_COLORS := {
	"normal": Color("51308f"),
	"hover": Color("51308f"),
	"pressed": Color("c83c9c"),
	"disabled": Color("2a2a3a"),
}

var _open_button: Button
var _panel: Control
var _info: Label
var _time_button: Button
var _solve_button: Button
var _session_buttons: Array[Button] = []  # need a room or a level
var _level_buttons: Array[Button] = []  # need a level


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	layer = 100  # over the end screen too
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	GameState.level_started.connect(_panel.hide)  # loading a level already unpaused the tree
	# Someone joining a room where cheats are already on has to know about them.
	NetworkManager.peer_joined.connect(func(_id: int) -> void:
		if GameState.role == Role.Type.HOST:
			_sync.rpc(GameState.infinite_time, GameState.cheats_used))


# --- Requests, from either player. The host carries them out. ---

@rpc("any_peer", "call_local", "reliable")
func _request_level(index: int) -> void:
	if not _in_session() or index < 0:
		return
	_mark_used()
	_go_to_level(index)


@rpc("any_peer", "call_local", "reliable")
func _request_infinite_time(on: bool) -> void:
	_sync.rpc(on, true)


@rpc("any_peer", "call_local", "reliable")
func _request_solve() -> void:
	if not _hud() or not GameState.game_running:
		return
	_mark_used()
	PuzzleSolver.submittedSeq = PuzzleSolver.correctSeq.duplicate()
	_hud()._request_solve()  # as if the claw was pressed


@rpc("any_peer", "call_local", "reliable")
func _request_end(won: bool) -> void:
	if not _in_session() or not _hud():
		return
	_mark_used()
	_hud().end_level(won)


## Host only.
func _go_to_level(index: int) -> void:
	if GameState.in_room:  # a new run, like pressing Start
		GameState.run_solved = 0
		GameState.run_time = 0.0
	GameState.start_level(index)


## Host only.
func _mark_used() -> void:
	_sync.rpc(GameState.infinite_time, true)


@rpc("authority", "call_local", "reliable")
func _sync(infinite_time: bool, cheats_used: bool) -> void:
	GameState.infinite_time = infinite_time
	GameState.cheats_used = cheats_used
	_refresh()


# --- Menu ---

## Pauses this phone while open: board buttons and the camera read touches
## before the UI does, so they'd react to presses on the menu.
func _open() -> void:
	_refresh()
	_panel.show()
	get_tree().paused = _hud() != null


func _close() -> void:
	_panel.hide()
	# The end screen and the pause menu want it to stay paused.
	var hud := _hud()
	get_tree().paused = hud != null \
			and (hud.end_screen.visible or get_tree().current_scene.pause_menu.visible)


## The level's hud; null outside a level.
func _hud() -> Control:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("UI/hud") if scene else null


func _in_session() -> bool:
	return GameState.role != Role.Type.NONE and (GameState.in_room or _hud() != null)


func _refresh() -> void:
	var in_session := _in_session()
	var in_level := in_session and _hud() != null
	for button in _session_buttons:
		button.disabled = not in_session
	for button in _level_buttons:
		button.disabled = not in_level
	_solve_button.disabled = not (in_level and GameState.game_running)
	_time_button.text = "INFINITE TIME: %s" % ("ON" if GameState.infinite_time else "OFF")
	if in_level:
		_info.text = "Level %d   |   Answer: %s" % [GameState.level_index + 1, _answer()]
	elif in_session:
		_info.text = "Pick a level to start it (works without a co-pilot too)"
	else:
		_info.text = "Create or join a room first"


## The current puzzle's sequence, e.g. "Fish, Catnip + Swaft".
func _answer() -> String:
	var steps: Array[String] = []
	for step in PuzzleSolver.correctSeq:
		var text := _button_name(step.x)
		if step.y != PuzzleSolver.NO_TOOL:
			text += " + " + _button_name(step.y)
		steps.append(text)
	return ", ".join(steps)


func _button_name(value: int) -> String:
	return GameState.level.button_pool[value].resource_path.get_file().get_basename().capitalize()


func _build_ui() -> void:
	var ui_theme := Theme.new()
	ui_theme.default_font_size = FONT_SIZE
	for state: String in BUTTON_COLORS:
		var box := StyleBoxFlat.new()
		box.bg_color = BUTTON_COLORS[state]
		box.set_corner_radius_all(20)
		box.set_content_margin_all(30)
		ui_theme.set_stylebox(state, "Button", box)

	# Left of the level's pause button. Opens on press, not release: opening
	# pauses the board, which cancels the press on any board button underneath.
	_open_button = Button.new()
	_open_button.text = "DEBUG"
	_open_button.theme = ui_theme
	_open_button.modulate.a = 0.6
	_open_button.focus_mode = Control.FOCUS_NONE
	_open_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_open_button.custom_minimum_size = Vector2(BUTTON_SIZE.x, 110)
	_open_button.pressed.connect(_open)
	add_child(_open_button)
	_open_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE)
	_open_button.position += Vector2(-310, 75)

	_panel = ColorRect.new()
	_panel.color = Color(0, 0, 0, 0.85)
	_panel.theme = ui_theme
	_panel.hide()
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_panel.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 40)
	center.add_child(rows)

	_info = Label.new()
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_info)

	var levels := _add_row(rows)
	for i in GameState.LEVELS.size():
		_add_level_button(levels, i + 1)
	var endless := _add_row(rows)
	for number in ENDLESS_LEVELS:
		_add_level_button(endless, number)

	var cheats := _add_row(rows)
	_time_button = _add_button(cheats, "", func() -> void:
		_request_infinite_time.rpc_id(1, not GameState.infinite_time))
	_session_buttons.append(_time_button)
	_solve_button = _add_button(cheats, "SOLVE PUZZLE", func() -> void:
		_close()
		_request_solve.rpc_id(1))

	var ends := _add_row(rows)
	_add_end_button(ends, "LEVEL COMPLETED", true)
	_add_end_button(ends, "GAME OVER", false)
	_add_button(ends, "CLOSE", _close)


func _add_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	parent.add_child(row)
	return row


func _add_button(parent: Control, text: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = BUTTON_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(on_pressed)
	parent.add_child(button)
	return button


func _add_level_button(parent: Control, number: int) -> void:
	_session_buttons.append(_add_button(parent, "LEVEL %d" % number, func() -> void:
		_close()
		_request_level.rpc_id(1, number - 1)))


func _add_end_button(parent: Control, text: String, won: bool) -> void:
	_level_buttons.append(_add_button(parent, text, func() -> void:
		_close()
		_request_end.rpc_id(1, won)))
