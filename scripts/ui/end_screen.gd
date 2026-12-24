extends Control
## Shown on both players when a level ends (bar full = win, bar empty = loss).
## Win: CenterContainer with Next Level / Exit (endless progression). Loss:
## FinalPanel as GAME OVER with levels cleared, personal best, Play Again, and
## Back to Menu. Either player can press Next Level or Play Again; the host decides.
## Its process_mode is ALWAYS (set in the scene) so the buttons work while the
## tree is paused.

const BG_LEVEL_COMPLETE := preload("res://assets/ui/backgrounds/level_complete.png")
const BG_GAME_WIN := preload("res://assets/ui/backgrounds/game_win.png")

@onready var background: TextureRect = $Background
@onready var level_panel: Control = $CenterContainer
@onready var title_label: Label = $CenterContainer/VBoxContainer/TitleLabel
@onready var subtitle_label: Label = $CenterContainer/VBoxContainer/SubtitleLabel
@onready var score_label: RichTextLabel = $CenterContainer/VBoxContainer/ScoreLabel
@onready var continue_button: TextureButton = $CenterContainer/VBoxContainer/Buttons/ContinueButton
@onready var continue_label: Label = $CenterContainer/VBoxContainer/Buttons/ContinueButton/Label
@onready var exit_button: TextureButton = $CenterContainer/VBoxContainer/Buttons/ExitButton
@onready var final_panel: Control = $FinalPanel
@onready var stats_label: RichTextLabel = $FinalPanel/Stats/StatsLabel
@onready var play_again_button: TextureButton = $FinalPanel/Stats/PlayAgainButton
@onready var menu_button: TextureButton = $FinalPanel/Stats/MenuButton
@onready var planet_label: Label = $FinalPanel/PlanetLabel

func _ready() -> void:
	hide()
	continue_button.pressed.connect(GameState.request_continue)
	play_again_button.pressed.connect(GameState.request_continue)
	exit_button.pressed.connect(_leave)
	menu_button.pressed.connect(_leave)

func _leave() -> void:
	get_tree().paused = false
	GameState.leave_game()

## solved: this level. run_solved / run_time: kept in the RPC signature for whole-run stats.
func show_result(won: bool, solved: int, _run_solved: int, _run_time: float) -> void:
	level_panel.visible = won
	final_panel.visible = not won
	subtitle_label.visible = false
	if won:
		GameState.record_level_cleared(GameState.level_index + 1)
		_submit_scores(true)
		background.texture = BG_LEVEL_COMPLETE
		# level_index is 0-based and only advances when Next Level starts the next one.
		title_label.text = "LEVEL %d COMPLETED" % (GameState.level_index + 1)
		continue_label.text = "NEXT LEVEL"
		score_label.text = "[b]%d[/b] targets were destroyed" % solved
	else:
		background.texture = BG_GAME_WIN
		# A run starts at level 1, so 0-based level_index is also how many came before this one.
		var cleared := GameState.level_index
		var progress := "You cleared up to level [b]%d[/b]" % cleared if cleared > 0 \
				else "No levels cleared yet"
		stats_label.text = "%s\nHighest record :  [b]%d[/b]" % [progress, GameState.load_highest_level()]
		planet_label.text = "NEW RECORD!"
		planet_label.visible = GameState.new_record
	show()
	get_tree().paused = true

## Both players submit levels cleared to their own Game Center account on each
## level win (Game Center keeps the best). Not once debug cheats were used.
func _submit_scores(won: bool) -> void:
	if not won or GameState.cheats_used or not Engine.has_singleton("GameCenterKit"):
		return
	var game_center := Engine.get_singleton("GameCenterKit")
	if not game_center.is_authenticated():
		return
	game_center.submit_score("levels_cleared", GameState.level_index + 1)
