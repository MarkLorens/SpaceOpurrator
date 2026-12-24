extends Node
## One shared puzzle, owned by the host. Clients send their button input to the
## host and receive the current sequence back; only the host checks answers.
##
## A sequence is a list of steps, each Vector2i(component, tool): values are
## indices into GameState.level.button_pool, and tool is NO_TOOL for a plain
## tap. A tool + component step goes in when a tool's gesture completes while a
## component is held — on either phone, so one player can hold while the other
## works the tool.

const NO_TOOL := -1
const NONE := -1
## Tries to give a code card row a sequence no other row has.
const CODEBOOK_REROLLS := 20
## Most tool + component steps in one sequence, in any level.
const MAX_COMBOS := 2
## About 1 in 15 shuffles of a full bag works, so this practically never runs out.
const BAG_RESHUFFLES := 500

## Fires on host and client whenever a new sequence is set.
signal sequence_changed(seq: Array[Vector2i])
## Fires on host and client whenever the entered sequence changes (press, reset).
signal submitted_changed(seq: Array[Vector2i])
## Fires on host and client when a step is refused because the entered sequence
## is already full. mine: this phone's player entered it.
signal sequence_full(mine: bool)
## Fires on host and client with each new puzzle's threat (null if the level has none).
signal threat_changed(threat: ThreatDef)
## Fires on host and client when the players enter the right sequence, just
## before the next puzzle arrives.
signal puzzle_solved
## Fires on host and client when the claw is pressed with the wrong sequence.
signal solve_failed
## Fires on host and client when a puzzle's time runs out unsolved, just
## before the next puzzle arrives.
signal puzzle_timed_out
## Fires on host and client when the held component changes (NONE = nothing held).
signal held_component_changed(value: int)
## Fires on host and client when the puzzle interface flips to another code card.
signal card_changed(code: int)

var correctSeq: Array[Vector2i]
var submittedSeq: Array[Vector2i]
var current_threat: ThreatDef
## Code the current threat carries (index into X, Y, Z); NONE when the level has no code cards.
var current_code := NONE
## Code cards: codebook[code][threat] is that card row's sequence. Both peers
## build it from the level seed, so it's never sent.
var codebook: Array = []
## Order the Next button flips through the codes (shuffled per level).
var card_order: Array[int] = []
## Position in card_order of the card on show.
var card_index := 0
var _codebook_key := []  # [level_index, seed] the codebook was built for
## The component tools act on: the most recently pressed one still held.
var held_component := NONE
# Host only.
var _round_bag: Array[Vector2i] = []  # (threat, code) pairs not shown yet, next one first
var _recent_rounds: Array[Vector2i] = []  # the last three shown, oldest first
var _held: Array[int] = []  # held components, oldest first
var _used_in_combo: Array[int] = []  # held components a tool was started on; their release isn't a tap

func _ready() -> void:
	GameState.level_started.connect(func():
		_held.clear()
		_used_in_combo.clear()
		_round_bag.clear()
		_recent_rounds.clear()
		current_code = NONE
		card_index = 0
		_set_held(NONE)
		ensure_codebook()
		if multiplayer.is_server(): new_puzzle())

## Host only.
func new_puzzle() -> void:
	_set_submitted.rpc([] as Array[Vector2i])
	var cfg := GameState.level
	var seq: Array[Vector2i]
	var threat := NONE
	var code := NONE
	if cfg.uses_codes():
		ensure_codebook()
		var next := _next_round(cfg)
		threat = next.x
		code = next.y
		seq.assign(codebook[code][threat])
	else:
		seq = generate_sequence(cfg)
	_set_sequence.rpc(seq, threat, code)
	if code != NONE:
		_set_card.rpc(0)  # every round starts from the first card

## The next (threat, code) pair, from a marble bag: every pair in the level comes
## up once before any comes back.
func _next_round(cfg: LevelConfig) -> Vector2i:
	if _round_bag.is_empty():
		for threat in cfg.code_threats():
			for code in cfg.code_count:
				_round_bag.append(Vector2i(threat, code))
		# Reshuffle until the order works. Capped, as a level with a single
		# threat can't avoid showing it twice in a row.
		for attempt in BAG_RESHUFFLES:
			_round_bag.shuffle()
			if _is_varied(_recent_rounds + _round_bag):
				break
	var next: Vector2i = _round_bag.pop_front()
	_recent_rounds.append(next)
	if _recent_rounds.size() > 3:
		_recent_rounds.pop_front()
	return next

## No threat twice in a row, and no two rounds straight back again (A, B, A, B).
func _is_varied(rounds: Array[Vector2i]) -> bool:
	for i in range(1, rounds.size()):
		if rounds[i].x == rounds[i - 1].x:
			return false
		if i >= 3 and rounds[i] == rounds[i - 2] and rounds[i - 1] == rounds[i - 3]:
			return false
	return true

## Random steps from this level's button_pool: any component on its own, or a
## tool that has a gesture paired with a component on the other player's side, so
## a pair always takes both players (MAX_COMBOS pairs at most). Repeats are fine. Pass an rng to get the
## same steps on both peers; without one the steps are random.
func generate_sequence(cfg: LevelConfig, rng: RandomNumberGenerator = null) -> Array[Vector2i]:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var defs := cfg.button_pool
	var components: Array[int] = []
	var tools: Array[int] = []
	var sides := cfg.button_sides(GameState.session_seed)
	for value in defs.size():
		if not defs[value]:
			continue
		if not defs[value].is_tool():
			components.append(value)
		elif defs[value].gesture:
			tools.append(value)
	# Tool -> components across the board from it. A tool without any sits out.
	var partners := {}
	for tool in tools:
		var across := components.filter(func(c: int) -> bool: return sides[c] != sides[tool])
		if not across.is_empty():
			partners[tool] = across
	tools.assign(partners.keys())
	var seq: Array[Vector2i] = []
	if components.is_empty():
		push_error("PuzzleSolver: level's button_pool has no components to build a sequence from")
		return seq
	var combo_steps: Array[int] = []
	for i in cfg.sequence_length:
		if not tools.is_empty() and rng.randf() < cfg.combo_chance:
			combo_steps.append(i)
	while combo_steps.size() > MAX_COMBOS:  # drop random ones, so combos aren't always early on
		combo_steps.remove_at(rng.randi_range(0, combo_steps.size() - 1))
	for i in cfg.sequence_length:
		var paired := combo_steps.has(i)
		var tool := tools[rng.randi_range(0, tools.size() - 1)] if paired else NO_TOOL
		var choices: Array = partners[tool] if paired else components
		var component: int = choices[rng.randi_range(0, choices.size() - 1)]
		seq.append(Vector2i(component, tool))
	return seq

## Builds this level's code cards if they aren't built yet. Safe to call from
## anywhere (the level_started handler, or the level's own nodes in a solo run).
func ensure_codebook() -> void:
	var key := [GameState.level_index, GameState.session_seed]
	if key != _codebook_key:
		_codebook_key = key
		_build_codebook(GameState.level, GameState.session_seed)

## One random sequence per (code, threat), all different where possible, and a
## shuffled card order. Seeded, so both peers build the same cards.
func _build_codebook(cfg: LevelConfig, seed_value: int) -> void:
	codebook = []
	card_order = []
	if not cfg.uses_codes():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "codebook"])  # not the button layout's stream
	var used: Array = []
	for code in cfg.code_count:
		var card: Array = []
		for threat in cfg.code_threats():
			var seq := generate_sequence(cfg, rng)
			for attempt in CODEBOOK_REROLLS:  # small button pools may run out of new ones
				if not used.has(seq):
					break
				seq = generate_sequence(cfg, rng)
			used.append(seq)
			card.append(seq)
		codebook.append(card)
	card_order.assign(range(cfg.code_count))
	_shuffle(card_order, rng)

## Fisher-Yates with the shared rng.
func _shuffle(values: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := values[i]
		values[i] = values[j]
		values[j] = tmp

## Code of the card on show; NONE when the level has no code cards.
func current_card() -> int:
	return card_order[card_index] if card_index < card_order.size() else NONE

## Called by component buttons on either player when a finger goes down on them.
func hold_component(value: int) -> void:
	_hold.rpc_id(1, value)
	if not multiplayer.is_server():
		_set_held(value)  # show it locally right away; the host confirms

## Called by component buttons on either player when the finger lifts (or
## drags off). was_tap: the finger stayed put, so it counts as a plain step,
## however long it was held, unless a tool was started meanwhile (start_tool).
func release_component(value: int, was_tap: bool) -> void:
	_release.rpc_id(1, value, was_tap)

## Called by tool buttons on either player when a finger is on them while a
## component is held. That makes the hold a combo attempt: letting go of the
## component no longer enters it as a plain step, even if the gesture fails.
func start_tool() -> void:
	_start_tool.rpc_id(1)

## Called by tool buttons on either player when their gesture completes.
func complete_tool(value: int) -> void:
	_complete_tool.rpc_id(1, value)

## Called by the backspace button on either player; removes the last step.
func remove_last_press() -> void:
	_backspace.rpc_id(1)

## Called by the Next button on either player; flips to the next code card.
func next_card() -> void:
	_next_card.rpc_id(1)

## Host only: the current puzzle ran out of time. Tells both phones, then
## moves on to a new puzzle.
func time_out() -> void:
	_announce_timed_out.rpc()  # same reliable channel, so it lands before the new puzzle
	new_puzzle()

## Host only.
func solve_puzzle() -> bool:
	var solved := correctSeq == submittedSeq
	print("expected: ", correctSeq, " submitted: ", submittedSeq)
	_set_submitted.rpc([] as Array[Vector2i])

	if solved:
		# Same reliable channel as _set_sequence, so peers hear this before the next threat.
		_announce_solved.rpc()
		new_puzzle()
	else:
		_announce_failed.rpc()

	return solved

@rpc("any_peer", "call_local", "reliable")
func _hold(value: int) -> void:
	_held.erase(value)
	_held.append(value)
	_used_in_combo.erase(value)
	_sync_held()

@rpc("any_peer", "call_local", "reliable")
func _release(value: int, was_tap: bool) -> void:
	_held.erase(value)
	if was_tap and not _used_in_combo.has(value):
		_submit_step(Vector2i(value, NO_TOOL))
	_used_in_combo.erase(value)
	_sync_held()

@rpc("any_peer", "call_local", "reliable")
func _start_tool() -> void:
	# Empty: the component was let go while this was in flight.
	if not _held.is_empty():
		_mark_combo(_held.back())

@rpc("any_peer", "call_local", "reliable")
func _complete_tool(value: int) -> void:
	# The component may have been let go while this was in flight: then the
	# step just resets, like releasing early.
	if _held.is_empty():
		return
	var component: int = _held.back()
	_mark_combo(component)
	_submit_step(Vector2i(component, value))

func _mark_combo(component: int) -> void:
	if not _used_in_combo.has(component):
		_used_in_combo.append(component)

func _sync_held() -> void:
	_set_held.rpc(NONE if _held.is_empty() else _held.back())

## Host only, from inside the player's RPC (it reads who sent it).
func _submit_step(step: Vector2i) -> void:
	if not GameState.game_running:
		return
	# Can't enter more steps than the target has; backspace to change one.
	if submittedSeq.size() >= correctSeq.size():
		var sender := multiplayer.get_remote_sender_id()
		_announce_full.rpc(sender if sender != 0 else multiplayer.get_unique_id())  # 0 = the host's own call
		return
	submittedSeq.append(step)
	_set_submitted.rpc(submittedSeq)

@rpc("any_peer", "call_local", "reliable")
func _backspace() -> void:
	if GameState.game_running and not submittedSeq.is_empty():
		submittedSeq.pop_back()
		_set_submitted.rpc(submittedSeq)

@rpc("any_peer", "call_local", "reliable")
func _next_card() -> void:
	if not card_order.is_empty():
		_set_card.rpc((card_index + 1) % card_order.size())

@rpc("authority", "call_local", "reliable")
func _set_card(index: int) -> void:
	card_index = index
	card_changed.emit(current_card())

@rpc("authority", "call_local", "reliable")
func _set_sequence(seq: Array[Vector2i], threat_index: int, code: int) -> void:
	correctSeq = seq
	current_code = code  # before threat_changed: the threat reads it to show its badge
	var threats := GameState.level.threats
	current_threat = threats[threat_index] if threat_index >= 0 and threat_index < threats.size() else null
	threat_changed.emit(current_threat)
	sequence_changed.emit(correctSeq)

@rpc("authority", "call_local", "reliable")
func _announce_full(player_id: int) -> void:
	sequence_full.emit(player_id == multiplayer.get_unique_id())

@rpc("authority", "call_local", "reliable")
func _announce_solved() -> void:
	puzzle_solved.emit()

@rpc("authority", "call_local", "reliable")
func _announce_failed() -> void:
	solve_failed.emit()

@rpc("authority", "call_local", "reliable")
func _announce_timed_out() -> void:
	puzzle_timed_out.emit()

@rpc("authority", "call_local", "reliable")
func _set_submitted(seq: Array[Vector2i]) -> void:
	submittedSeq = seq.duplicate()
	submitted_changed.emit(submittedSeq)

@rpc("authority", "call_local", "reliable")
func _set_held(value: int) -> void:
	if value != held_component:
		held_component = value
		held_component_changed.emit(value)
