# Live row width Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `omamac update`'s live row stays one line at any terminal width and names what it upgrades.

**Architecture:** `lib/ui.sh` learns the real width (`_ui_width`) and turns line wrap off while a live row draws; the row's fit loop drops speed, size, then cuts the title. `update.sh` builds titles from the `brew outdated` lists it already has.

**Tech Stack:** bash 5, bats.

**Spec:** `docs/superpowers/specs/2026-12-03-live-row-width-design.md`

## Global Constraints

- `UI_WIDTH` = terminal width, at most 80, at least 40; plain text keeps 80.
- Drop order: speed, then size, then the title's end with "…".
- Line wrap is never left off after exit, Ctrl-C included.
- Plain text output and titles are unchanged.

## Review Focus

- A window narrower than the stage name column (under 40): the row is cut at the edge, `_ui_wrap` still terminates. Pinned by the 44-column test plus the 40 floor.
- `COLUMNS` set to junk (`abc`, `0`): falls back to the tty, then 80. Pinned in Task 1.
- A failing command under the live row: wrap is back on before the Stopped box. Pinned in Task 1.
- The open row's sudo label at a narrow width: wrap is off while it draws. Covered by the existing sudo tests running at `COLUMNS=80` and the wrap-off test.
- Many outdated tools: the title is long and gets cut, never wraps. Pinned by the 44-column test.

---

### Task 1: Width and no-wrap live row (`lib/ui.sh`)

**Files:** Modify `lib/ui.sh` (UI_WIDTH, `ui_run_download`), `test/helpers/common.bash` (`export COLUMNS=80`); Test `test/ui.bats`.

**Interfaces:** Produces `_ui_width` (sets `UI_WIDTH`, no output).

- [ ] Tests in `test/ui.bats`:
  - `width: COLUMNS under 80 narrows rows, junk falls back to 80, below 40 is 40` (kit `echo $UI_WIDTH` with `COLUMNS=60` → 60, `abc` → 80 when no tty, `20` → 40, `120` → 80).
  - `download progress: at 60 columns the speed goes and every frame fits` (`COLUMNS=60`, FAKE_DOWNLOAD under stage "Tool upgrades", title "Upgrading claude-code"; each `\r`-separated frame, escapes stripped, ≤ 60 chars; drawn contains `· 6.0 MB` and no `MB/s`).
  - `download progress: a title too long is cut with …` (`COLUMNS=44`, title "Upgrading lazygit, mise, zoxide, ripgrep"; frames ≤ 44 and end in `…`).
  - `download progress: line wrap is off while the row draws, on again before it clears` (output contains `\e[?7l`, ends with `\e[?7h\r\e[K`; open mode ends with `\e[?7h\e[2A\r\e[K`; failing command: `\e[?7h` comes before the ✗ row).
- [ ] Run `bats test/ui.bats` → new tests fail.
- [ ] Implement `_ui_width`; call it when the terminal look loads and at the start of `ui_run_download`. Replace the two fixed-width trims with a loop dropping ` · *` from the end of `detail`, then cut `title` to `room - 1` chars plus `…`. Print `\e[?7l` with the first frame and set `trap 'printf "\e[?7h"' EXIT`; before the final clear print `\e[?7h` and `trap - EXIT`.
- [ ] Run `bats test/ui.bats` → pass. Commit `fix: the live row fits the terminal and never wraps`.

### Task 2: Titles that name the tools (`update.sh`)

**Files:** Modify `update.sh` (`update_upgrade`, `update_upgrade_casks`); Test `test/update.bats`.

**Interfaces:** Consumes `clis_join`.

- [ ] Tests in `test/update.bats` (terminal look, fake brew with outdated `lazygit mise` and cask `claude-code`): drawn contains `Upgrading lazygit, mise` and `Upgrading claude-code`; with nothing outdated: `Checking your tools` and `Checking claude-code`; plain text still logs `--title Upgrading your tools`.
- [ ] Run → fail. Implement: `title` defaults to the old text; in the terminal look it is `Upgrading $(clis_join outdated…)` or the Checking text.
- [ ] Run → pass. Commit `feat: the update row names the tools it upgrades`.

### Task 3: Ship

- [ ] shellcheck as CI runs it; touched bats files only.
- [ ] Push, PR titled `fix: the update progress row fits narrow terminals`, update with main, `test/vm.sh <branch> full`, squash-merge when bats + vm + pr-title are green.
