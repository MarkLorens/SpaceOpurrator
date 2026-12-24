extends Node2D
## Shows a puzzle sequence as a row of steps: a component's icon, or for a
## tool + component step, the component's icon and then the tool's, wrapped in
## brackets: [ component tool ].
## Follows the entered sequence by default; set source to TARGET to show the
## sequence players must match, or MANUAL to only show what show_sequence() is
## given (e.g. a code card row).
##
## The row starts at this node's position (left edge, vertical middle) and fills
## to the right, so place the node at the left of wherever symbols should appear.

enum Source { SUBMITTED, TARGET, MANUAL }

const BRACKET_LEFT: Texture2D = preload("res://assets/icon/BracketLeft.png")
const BRACKET_RIGHT: Texture2D = preload("res://assets/icon/BracketRight.png")
## Bracket width relative to symbol_size (the art is half as wide as an icon).
const BRACKET_WIDTH := 0.5

@export var source: Source = Source.SUBMITTED
## Icon size, or the biggest one when max_width is set.
@export var symbol_size := Vector2(128, 128)
## Room for the row, in pixels: icons shrink until the sequence fits. 0 = no limit.
@export var max_width := 0.0
## Tool icons in a tool + component step, relative to symbol_size.
@export var tool_scale := 1.0

## How far the row jolts sideways when a step doesn't fit (see _on_sequence_full).
const SHAKE_DISTANCE := 24.0

@onready var row: HBoxContainer = $Symbols
@onready var _rest_x := position.x
var _shake: Tween

func _ready() -> void:
	if source == Source.TARGET:
		PuzzleSolver.sequence_changed.connect(show_sequence)
		show_sequence(PuzzleSolver.correctSeq)
	elif source == Source.SUBMITTED:
		PuzzleSolver.submitted_changed.connect(show_sequence)
		show_sequence(PuzzleSolver.submittedSeq)
		PuzzleSolver.sequence_full.connect(_on_sequence_full)

## The entered sequence is full: shake it on both phones (it may only be on the
## other player's screen) and buzz the phone that tapped.
func _on_sequence_full(mine: bool) -> void:
	if mine:
		Haptics.error()
	if _shake:
		_shake.kill()
	position.x = _rest_x
	_shake = create_tween()
	for offset: float in [SHAKE_DISTANCE, -SHAKE_DISTANCE, SHAKE_DISTANCE / 2, -SHAKE_DISTANCE / 2, 0.0]:
		_shake.tween_property(self, "position:x", _rest_x + offset, 0.05)

func show_sequence(seq: Array[Vector2i]) -> void:
	var icon_size := _fit(seq)
	for child in row.get_children():
		row.remove_child(child)  # out now, so the row doesn't size around old icons this frame
		child.queue_free()
	# Keep the row centred on this node's y (after emptying it: old icons hold it open).
	row.size.y = icon_size.y
	row.position.y = -icon_size.y / 2.0

	var defs := GameState.level.button_pool
	for step in seq:  # bounded by the target's length
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		var combo := step.y != PuzzleSolver.NO_TOOL
		var bracket_size := Vector2(icon_size.x * BRACKET_WIDTH, icon_size.y)
		if combo:
			box.add_child(_image(BRACKET_LEFT, bracket_size))
		box.add_child(_icon(defs, step.x, icon_size))
		if combo:  # in playing order: hold the component, then use the tool
			box.add_child(_icon(defs, step.y, icon_size * tool_scale))
			box.add_child(_image(BRACKET_RIGHT, bracket_size))
		row.add_child(box)

## symbol_size, shrunk if needed so seq fits in max_width (combo steps are wider:
## tool + brackets).
func _fit(seq: Array[Vector2i]) -> Vector2:
	if max_width <= 0.0 or seq.is_empty():
		return symbol_size
	var units := 0.0
	for step in seq:
		units += _step_width(step)
	var room := max_width - row.get_theme_constant("separation") * (seq.size() - 1)
	return symbol_size * minf(1.0, floorf(room / units) / symbol_size.x)

## Width of one step, in icon widths.
func _step_width(step: Vector2i) -> float:
	if step.y == PuzzleSolver.NO_TOOL:
		return 1.0
	return 1.0 + tool_scale + 2.0 * BRACKET_WIDTH

func _icon(defs: Array[ButtonDef], value: int, size: Vector2) -> TextureRect:
	return _image(defs[value].icon if value >= 0 and value < defs.size() else null, size)

func _image(texture: Texture2D, size: Vector2) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = size
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return icon
