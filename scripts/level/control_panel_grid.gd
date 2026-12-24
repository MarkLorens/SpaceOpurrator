extends Node2D
## Button spawn points: one Marker2D child per panel in the control panel art,
## placed at the panel's centre in texture pixels. The two next slot markers are
## kept free of random buttons: they hold the code cards' Next button. Tools get
## first pick of tool_slots. This node's scale matches the board's texture
## stretch (display size / texture size), so if that stretch changes, update the
## scale here, not the markers.
##
## Buttons are split evenly between the board's left and right halves (see
## LevelConfig.button_sides), one half per player. Both players shuffle the
## markers with GameState.session_seed, so they get the same layout without
## sending positions.

## Shared by every button; the level's ButtonDefs supply what differs.
@export var button_scene: PackedScene = preload("res://scenes/buttons/button.tscn")
## Half the button's on-screen size (64px sprite * scale 5 / 2). Markers whose
## button would cross a phone edge (every base viewport width) are skipped.
@export var button_radius := 160.0
## Dedicated panels for the Next button, one beside each place the puzzle
## interface can be. Never used for random buttons, even when the level has no
## code cards.
@export var next_slot_left: Marker2D
@export var next_slot_right: Marker2D
@export var next_button_scene: PackedScene = preload("res://scenes/buttons/next_card_button.tscn")
## Panels within reach of every other panel with both phones side by side (the
## innermost ones), so any tool + component pair fits on screen together. Tools
## spawn here first; components get whatever's left, plus every other panel.
@export var tool_slots: Array[Marker2D] = []
## World X between the two players' halves: both phones start centred on it.
@export var board_middle_x := 5244.0
## Furthest (world pixels) a component should be from a tool it can pair with:
## one panel short of the widest gap on the board.
@export var max_combo_distance := 3861.0

func _ready() -> void:
	# GameState sets the seed before loading the level on both peers.
	if GameState.session_seed == 0:
		GameState.session_seed = randi() | 1  # solo / editor run
	_spawn_buttons(GameState.session_seed, GameState.level)

func _spawn_buttons(seed_value: int, cfg: LevelConfig) -> void:
	# Project base width, NOT get_viewport_rect(): with stretch aspect "expand" a
	# wider phone reports a wider viewport, which would filter different markers
	# and desync the layout between players.
	var screen_w: float = ProjectSettings.get_setting("display/window/size/viewport_width")
	
	# Free panels per side (0 = left, 1 = right). Child order comes from the
	# scene file, so it's the same on both peers.
	var tool_spots: Array[Array] = [[], []]
	var spots: Array[Array] = [[], []]
	for marker in get_children():
		if marker == next_slot_left or marker == next_slot_right:
			continue
		var pos: Vector2 = marker.global_position
		if absf(pos.x - roundf(pos.x / screen_w) * screen_w) >= button_radius:
			var side := 0 if pos.x < board_middle_x else 1
			(tool_spots if tool_slots.has(marker) else spots)[side].append(pos)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for side in 2:
		_shuffle(tool_spots[side], rng)
		_shuffle(spots[side], rng)

	var pool := cfg.button_pool
	var sides := cfg.button_sides(seed_value)
	var tools: Array[int] = []
	var components: Array[int] = []
	for i in pool.size():
		if pool[i]:
			(tools if pool[i].is_tool() else components).append(i)

	# Tools first so they claim the tool spots.
	var tool_positions: Array[Array] = [[], []]
	for i in tools:
		var side := sides[i]
		if tool_spots[side].is_empty():
			push_warning("ControlPanelGrid: more tools than tool slots on side %d; the rest spawn anywhere on it" % side)
		var from: Array = spots[side] if tool_spots[side].is_empty() else tool_spots[side]
		if from.is_empty():
			push_error("ControlPanelGrid: no panel left on side %d; add markers" % side)
			continue
		var pos: Vector2 = from.pop_back()
		tool_positions[side].append(pos)
		_place_button(i, pool[i], pos)

	# Components get any panel left on their side that's in reach of every tool
	# across the board. Failing that, one that's too far. Ones less than a phone's
	# width from a tool are a last resort: a player could pan until both are on
	# their own phone and do the pair alone.
	for side in 2:
		var near: Array = []
		var far: Array = []
		var in_reach: Array = []
		for pos: Vector2 in spots[side] + tool_spots[side]:
			var gaps := tool_positions[1 - side].map(func(tool_pos: Vector2) -> float:
				return absf(pos.x - tool_pos.x))
			if gaps.any(func(gap: float) -> bool: return gap < screen_w):
				near.append(pos)
			elif gaps.any(func(gap: float) -> bool: return gap > max_combo_distance):
				far.append(pos)
			else:
				in_reach.append(pos)
		_shuffle(near, rng)
		_shuffle(far, rng)
		_shuffle(in_reach, rng)
		var free := near + far + in_reach  # taken from the back
		for i in components:
			if sides[i] != side:
				continue
			# The puzzle already assumes every pool button is on the panel.
			if free.is_empty():
				push_error("ControlPanelGrid: no panel left on side %d; add markers" % side)
				break
			_place_button(i, pool[i], free.pop_back())

func _place_button(value: int, def: ButtonDef, pos: Vector2) -> void:
	var button := button_scene.instantiate()
	button.btnValue = value
	button.def = def
	button.art_scale = scale  # item art is drawn at the panel texture's resolution
	button.position = pos
	get_parent().add_child.call_deferred(button)

## Fisher-Yates with the shared rng (Array.shuffle() isn't seedable).
func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = values[i]
		values[i] = values[j]
		values[j] = tmp

## Puts the Next button on the dedicated panel nearest near_x (the puzzle
## interface), so the player beside it can flip cards for the one reading them.
func place_next_button(near_x: float) -> void:
	if not next_slot_left or not next_slot_right:
		push_error("ControlPanelGrid: next_slot_left/right not set; no Next button")
		return
	var left_gap := absf(next_slot_left.global_position.x - near_x)
	var right_gap := absf(next_slot_right.global_position.x - near_x)
	var best := next_slot_left if left_gap < right_gap else next_slot_right
	var button := next_button_scene.instantiate()
	button.art_scale = scale  # same panel art resolution as the item buttons
	button.position = best.global_position
	get_parent().add_child.call_deferred(button)
