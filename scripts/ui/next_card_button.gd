extends TapArea
## The code cards' Next button: flips the puzzle interface to the next card on
## both phones. ControlPanelGrid spawns it on a dedicated panel beside the
## puzzle interface, so the other player can flip while the reader reads.
## Drawn with the flip item's panel art, like the item buttons.

const FLIP: ButtonDef = preload("res://tres/tiles/flip.tres")

## On-screen scale for the panel art. Set by ControlPanelGrid to its own stretch.
var art_scale := Vector2.ONE
## Tapped here, and the card hasn't flipped yet.
var _awaiting_flip := false

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	sprite.texture = FLIP.unclick
	sprite.scale = art_scale / scale  # undo this node's scale so the art matches the panel
	pressed.connect(func() -> void:
		sprite.texture = FLIP.click
		AudioManager.play_sfx(FLIP.sfx))
	released.connect(func(_was_tap: bool) -> void: sprite.texture = FLIP.unclick)
	pressed.connect(Haptics.impact_light)
	tapped.connect(func() -> void:
		_awaiting_flip = true
		PuzzleSolver.next_card())
	PuzzleSolver.card_changed.connect(_on_card_changed)
	# Tap area covers the whole item.
	var rect := RectangleShape2D.new()
	rect.size = FLIP.unclick.get_size() * sprite.scale
	collision.shape = rect

## The card is usually off this player's screen, so a strong buzz tells them the
## flip went through (the press itself only ticks).
func _on_card_changed(_code: int) -> void:
	if _awaiting_flip:
		_awaiting_flip = false
		Haptics.impact_heavy()
