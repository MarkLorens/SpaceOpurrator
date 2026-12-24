# Endless Levels Transition Plan (Finalized)

Transition *SpaceOpurrator* from an 8-level campaign into a purely endless-levels game (L1–L8 handcrafted onboarding, L9+ procedurally generated) built around the existing `levels_cleared` Game Center leaderboard—using **capped speed + mistake-driven pressure + cognitive load** so no level ever becomes mathematically unwinnable.

> [!NOTE]
> Not implemented yet. Ready to build whenever the team wants to start.

---

## 1. Agreed Design Decisions

| Topic | Final Decision |
| :--- | :--- |
| **Core loop** | Keep the tug-of-war satisfaction bar (`start_progress` → `120` win / `0` loss) with a **capped drain ceiling (`1.05`)** + mistake pressure. No new in-game HUD elements. |
| **Wrong-answer penalty** | Add `fail_penalty` **only in L9+ endless** (`-4` ramping to `-10` progress per wrong claw press); L1–L8 remain `0.0`. |
| **Post-cap scaling (L17+)** | Hold steady at max cap (`14` buttons, `1.05` drain, `34s` `puzzle_time`, `60` `start_progress`, `55%` `combo_chance`, `-10` `fail_penalty`) with fresh seeded layouts & codebooks every round. |
| **Win screen (every level)** | No campaign win screen. Every win uses `CenterContainer` (`level_complete.png`) showing `"LEVEL X COMPLETED"`, targets destroyed this level, `NEXT LEVEL`, and `EXIT`. |
| **Loss / Run-Over screen** | Repurpose `FinalPanel` (`game_win.png` layout) as **`GAME OVER`**, showing **`Levels cleared`** and **`Highest record`**, with **`PLAY AGAIN`** and **`BACK TO MENU`** buttons. *(Default: show on any loss including L1; show `"NEW RECORD!"` in `PlanetLabel` when beaten, hidden otherwise.)* |
| **Leaderboard & personal best** | Keep existing Game Center `"levels_cleared"` submission in [end_screen.gd](../scripts/ui/end_screen.gd). Save local personal best per device in `user://settings.cfg` (works offline & in editor, no native xcframework rebuild). |
| **Tutorials on `PLAY AGAIN`** | Keep current behavior—always show L1/L2/L4/L6/L8 tutorials on every run. |
| **Level number visibility** | End screens only (`"LEVEL X COMPLETED"` on win, `"Levels cleared"` on `GAME OVER`); keep in-game [level_ui.tscn](../scenes/levels/level_ui.tscn) clean. |

```mermaid
flowchart LR
    L1["L1–L8\nHandcrafted .tres\n(Tutorials + tool ramp)"] --> L9["L9+\nProcedural LevelConfig\n(Capped speed + fail_penalty)"]
    L9 -->|Bar hits 120| Win["CenterContainer\nLEVEL X COMPLETED\nSave local best + submit levels_cleared"]
    Win -->|NEXT LEVEL| L9
    L9 -->|Bar hits 0| Loss["FinalPanel\nGAME OVER\nLevels cleared + Highest record"]
    Loss -->|PLAY AGAIN| L1
```

---

## 2. Procedural Difficulty Curve (Level 9+)

All **14 panel markers** in [control_panel_grid.tscn](../scenes/tile_grid/control_panel_grid.tscn) pass the phone-edge clearance check (`viewport_width = 2622`, `button_radius = 160`), fitting all **11 components + 3 tools = 14 buttons** at max density.

For `n = (level_index + 1) - 8` (`n = 1` on Level 9):

| Parameter | Level 8 | Level 9+ Formula | Cap / Floor |
| :--- | :---: | :--- | :---: |
| `button_pool` components | 6 | `min(11, 6 + (n + 1) / 2)` via seeded shuffle of all 11 components | **11** (14 total w/ tools) |
| `button_pool` tools | 3 | All 3 (`engine`, `swaft`, `yarn`) | **3** |
| `threats` / `code_count` | 3 / 3 | All 3 (`cat`, `dog`, `planet`), `code_count = 3` | **3 / 3** |
| `sequence_length` | 4 | `4` | **4** |
| `drain_per_second` | `0.92` | `min(1.05, 0.92 + 0.025 * n)` | **`1.05`** (hit at L14) |
| `puzzle_time` | `35.0s` | `34.0` (fixed at L9) | **`34.0s`** |
| `start_progress` | `60.0` | `60.0` (fixed at L9) | **`60.0`** |
| `combo_chance` | `0.50` | `0.55` (fixed at L9) | **`0.55`** |
| `fail_penalty` *(new)* | `0.0` | `min(10.0, 3.0 + 1.0 * n)` | **`10.0`** (hit at L15) |
| `end_target` / `solve_reward` / `timeout_penalty` | `120 / 30 / 15` | Unchanged | — |
| `has_tutorial` | `true` | `false` | — |

### Simulated Endless Pacing (L9–L17+)

| Level | Buttons | Start | Drain/s | Puzzle Time | Combo | Fail Pen | Clean @ 20s | Clean @ 22s | Clean @ 25s | 20–28s w/ 10% Error* |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| L9 | 10 | 60 | `0.945` | 34s | 55% | `-4` | 6 (2m 00s) | 7 (2m 34s) | 10 (4m 10s) | 100% win (~9.2) |
| L10 | 10 | 60 | `0.970` | 34s | 55% | `-5` | 6 (2m 00s) | 7 (2m 34s) | 11 (4m 35s) | 100% win (~10.2) |
| L11 | 11 | 60 | `0.995` | 34s | 55% | `-6` | 6 (2m 00s) | 8 (2m 56s) | 12 (5m 00s) | 100% win (~11.5) |
| L12 | 11 | 60 | `1.020` | 34s | 55% | `-7` | 7 (2m 20s) | 8 (2m 56s) | 14 (5m 50s) | 100% win (~13.1) |
| L13 | 12 | 60 | `1.045` | 34s | 55% | `-8` | 7 (2m 20s) | 9 (3m 18s) | 16 (6m 40s) | 100% win (~15.3) |
| L14 | 12 | 60 | `1.050` | 34s | 55% | `-9` | 7 (2m 20s) | 9 (3m 18s) | 16 (6m 40s) | 100% win (~16.1) |
| L15 | 13 | 60 | `1.050` | 34s | 55% | `-10` | 7 (2m 20s) | 9 (3m 18s) | 16 (6m 40s) | 100% win (~16.6) |
| L16 | 13 | 60 | `1.050` | 34s | 55% | `-10` | 7 (2m 20s) | 9 (3m 18s) | 16 (6m 40s) | 100% win (~16.6) |
| L17+ | 14 | 60 | `1.050` | 34s | 55% | `-10` | **7 (2m 20s)** | **9 (3m 18s)** | **16 (6m 40s)** | 100% win (~16.6) |

*\*Monte Carlo (3,000 runs): solve time uniform in `20–28s`, 10% chance of one wrong claw submit per puzzle.*

---

## 3. Exact File Changes

1. **[level_config.gd](../scripts/level/level_config.gd)**
   - Add `@export var fail_penalty := 0.0` under `@export_group("Progress bar")` (L1–L8 stay `0.0`).

2. **[hud.gd](../scripts/ui/hud.gd)**
   - In `_request_solve()`, add an `else` branch when `PuzzleSolver.solve_puzzle()` is `false`: if `cfg.fail_penalty > 0.0`, subtract `cfg.fail_penalty` from `progress_bar.value` and trigger `_end_game.rpc(false, ...)` if `progress_bar.value <= 0.0`.

3. **[game_state.gd](../scripts/main/game_state.gd)**
   - Preload `ALL_COMPONENTS` (all 11 in `tres/tiles/component/`), `ALL_TOOLS` (`engine`, `swaft`, `yarn`), and `ALL_THREATS` (`cat`, `dog`, `planet`).
   - Cache `_current_level: LevelConfig` inside `_load_level(index, seed_value, show_loading)`:
     - `index < LEVELS.size()` → `LEVELS[index]`.
     - `index >= LEVELS.size()` → `_build_endless_level(index, seed_value)` using a seeded `RandomNumberGenerator` (`rng.seed = hash([seed_value, "endless", index])`) and Fisher-Yates shuffle so both phones build the exact same `LevelConfig` with **zero extra RPCs**.
   - Return `_current_level` from the `level` getter (with `LEVELS[0]` fallback for solo/editor launches).
   - Update `has_next_level()` to return `true` (so winning always advances to `level_index + 1`).
   - Add local record helper (`load_highest_level()` / `record_level_cleared(cleared: int)`) storing `[records] highest_level` in `user://settings.cfg` (same `ConfigFile` path already used by [audio_manager.gd](../scripts/main/audio_manager.gd), preserving existing audio sections).

4. **[end_screen.tscn](../scenes/ui/end_screen.tscn)** & **[end_screen.gd](../scripts/ui/end_screen.gd)**
   - Add a `PlayAgainButton` (`PLAY AGAIN`) above `MenuButton` (`BACK TO MENU`) inside `FinalPanel/Stats`, wired to `GameState.request_continue`.
   - Change `FinalPanel/TitleLabel` text to `"GAME OVER"`.
   - In `show_result(won, solved, run_solved, run_time)`:
     - **On win (`won == true`):**
       - Call `GameState.record_level_cleared(GameState.level_index + 1)` and `_submit_scores(true)` (`levels_cleared`).
       - Show `level_panel` (`BG_LEVEL_COMPLETE`), hide `final_panel`.
       - `title_label.text = "LEVEL %d COMPLETED" % (GameState.level_index + 1)`
       - `score_label.text = "[b]%d[/b] targets were destroyed" % solved`
       - `continue_label.text = "NEXT LEVEL"`, `subtitle_label.visible = false`.
     - **On loss (`won == false`):**
       - Show `final_panel` (`BG_GAME_WIN`), hide `level_panel`.
       - `var cleared := GameState.level_index`
       - `var best := GameState.load_highest_level()`
       - `stats_label.text = "Levels cleared :  [b]%d[/b]\nHighest record :  [b]%d[/b]" % [cleared, best]`
       - Show `planet_label` as `"NEW RECORD!"` if a new personal best was set during this run, otherwise hide `planet_label`.

---

## 4. Verification Plan (When Implemented)
1. **Determinism (2 instances / devices):** Start at `level_index = 8` (Level 9) and verify both host and client build identical `LevelConfig`, spawn identical buttons in identical slots, and show matching code cards.
2. **Endless transition:** Clear Level 8 → verify `"LEVEL 8 COMPLETED"` + `NEXT LEVEL` (no campaign win) and clean progression into L9, L10, L11… without tutorials or bounds errors.
3. **Cap & `fail_penalty` check:** Jump to L17+ (all 14 buttons, `drain = 1.05`, `puzzle_time = 34s`, `start = 60`, `combo = 0.55`, `fail_penalty = 10`) → verify zero `ControlPanelGrid` panel errors, wrong claw presses deduct `10` progress (and trigger `GAME OVER` if bar hits `0`), while L1–L8 wrong presses remain `0`.
4. **Game Over & local record check:** Clear several levels then lose → verify `FinalPanel` shows `"GAME OVER"`, accurate `Levels cleared` + `Highest record`, persists across app restarts in `user://settings.cfg`, submits `levels_cleared` to Game Center Sandbox, and `PLAY AGAIN` cleanly restarts from Level 1 with tutorials intact.
5. **Solo/editor run:** Launch [level.tscn](../scenes/levels/level.tscn) directly in Godot to verify the `GameState.level` fallback works.
