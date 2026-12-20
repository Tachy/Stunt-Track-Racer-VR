# Ghost Car and Medal Times Implementation Plan

**Goal:** Race the own best lap as a ghost and earn medals from laps the computer drove, on every track.

**Spec:** docs/superpowers/specs/2026-12-20-ghost-and-medals-design.md

## Review Focus
- A damaged or old record file: no record, no crash.
- A crane teleport inside the recorded lap: the ghost jumps, it does not fly across.
- Quitting right after a best lap: the file is complete.
- The second process must not touch the player's settings, log or wheel.
- What the screen shows (0.1 s) is what counts for a medal.

### Task 1: `LapRecords`, `LapDrive` (`scripts/race/`), with tests
`track_hash(def) -> String`, `load_best(id, def, super) -> {time, assist, drive}` ({}: none),
`save_best(...)`, `rename(old, new)`, `erase(id)`, `limits(gold) -> [g, s, b]`,
`medal(time, gold) -> 0..3`, `gold_time(id, def, super)` (-1 unknown, 0 none), `save_gold(...)`.
`LapDrive`: `add(state)`, `pose(t) -> [transform, state]`, `to_bytes()`, `from_bytes()`.

### Task 2: `GhostCar` and the race
Recording at 30 Hz, saving in a worker thread, banner, gap field, result.

### Task 3: `MedalRun` and `--medal-run`
Practice menu, GHOST setting, records follow a renamed / deleted track, texts.

### Task 4: `tools/medal_times.gd` writes `scripts/race/medal_times.gd`
README in both languages; check in the exported game.
