# Dock: Finder and Trash only — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Dock cleanup stops pinning omamac's apps; a Dock omamac already filled loses the tiles omamac pinned, once.

**Architecture:** `lib/dock.sh` loses `dock_apps`/`dock_add`; `dock_edit` only cleans on a fresh run. A new `dock_retire_added` runs inside `dock_apply` when `dock-added` exists, compares it against the record, and deletes the file. Docs and the VM fixture follow.

**Tech Stack:** bash 5, plutil, `defaults` (faked in bats by `test/helpers/fake-defaults`).

**Spec:** `docs/superpowers/specs/2026-11-29-dock-finder-trash-design.md`

## Global Constraints

- omamac never pins an app. Tiles the user pinned stay.
- One `defaults import` and one Dock restart per run at most (`SETTINGS_DOCK=1`, restarted by `settings_dock_restart`).
- Question help, exact: "Apple's apps and Downloads leave the Dock (not your Mac). omamac pins nothing; apps open from Spotlight."
- No output line for the retire step (output shows the result only).
- `omamac configure dock off` behaviour unchanged.

## Review Focus

- Fresh run and retire in the same run (record missing but `dock-added` stale): fresh run wins, `dock-added` is just deleted, one import.
- A `dock-added` app present in the record (user pinned it before cleanup): its tile stays.
- An app name with spaces in `dock-added`: matched by its `%20` URL.
- Retire with no tile to remove: no import, no restart, file still deleted.
- A failed import during retire: `dock-added` is kept so the next run tries again.

---

### Task 1: dock.sh stops pinning and retires dock-added

**Files:**
- Modify: `lib/dock.sh`, `lib/paths.sh:44` (comment: "Written by omamac before 2026-11-29: the apps it pinned. Read once by dock_retire_added, then deleted.")
- Test: `test/dock.bats`, `test/remove.bats`

**Interfaces:**
- Produces: `dock_retire_added <copy>` (returns 1 on a failed step), called from `dock_apply`. `dock_remove_app <file> <label>` keeps its signature; `dock_take_out` no longer touches `dock-added`.
- Removed: `dock_apps`, `dock_add`; `dock_change` becomes clean + import.

- [ ] **Step 1: Rewrite `test/dock.bats`.** Drop the tests about adding (new tile shape, spaces when adding, installed later, failed run before the Dock step, Docker Desktop last, not in Applications). Change the rest:
  - `"a first run cleans the Dock and adds nothing"`: same seed; apps are `file:///Applications/Things.app/` then `spacer`; others `file:///Users/x/Projects/`; record = seed; `[ ! -e "$ADDED" ]`; one import, one killall.
  - `"a second run changes nothing"`, `"a Dock without either array"` (both arrays empty after), `"a failed import removes the record; the next run cleans up"` (after the second run, apps empty), `"the copy is removed"`, `"dock=no"`: as today, without omamac tiles.
  - `"a pin made after the cleanup stays"`: run, `user_tile persistent-apps "$(url VLC.app)"`, run again → VLC still there, no import.
  - New `"retire removes omamac's tiles and keeps the user's"`: seed `file:///Applications/Things.app/` `"$(url VLC.app)"`; first run with today's state faked: write the record from the seed, then append `$(url Ghostty.app)` and `$(url Visual%20Studio%20Code.app)`-style tile for `Visual Studio Code.app`, `dock-added` = `Ghostty.app`, `VLC.app`, `Visual Studio Code.app`. Run → apps = Things, VLC; `[ ! -e "$ADDED" ]`; one import, one killall.
  - New `"retire with nothing to remove imports nothing"`: record present, `dock-added` lists an app not in the Dock → no import, no killall, file gone.
  - New `"retire: a failed import keeps dock-added"`: as the retire test with `T_DEFAULTS_FAIL=com.apple.dock:import` → status ≠ 0, `FAILED: cleaning up the Dock`, `$ADDED` still there.
  - New `"a fresh run with a stale dock-added deletes it"`: no record, `dock-added` exists → cleaned as a fresh run, one import, file gone.
  - `dock_restore` tests: unchanged except they no longer expect `$ADDED` to exist after `settings_apply` (`"a failed import keeps the record"` checks only `$RECORD`).
  - `dock_remove_app` tests: seed the app as a user tile first; the first one checks the tile goes, one import, one killall; the second checks nothing is imported; neither checks `$ADDED`.
- [ ] **Step 2: Update `test/remove.bats` `"uninstall vlc with dock=yes takes its tile out"`:** `dock_seed "$(app_url VLC.app)"` before `dock_on`; drop the `dock-added` line.
- [ ] **Step 3: Run** `bats test/dock.bats test/remove.bats` → the new and changed tests fail.
- [ ] **Step 4: Implement in `lib/dock.sh`.** `dock_edit`: fresh → record + `dock_clean` + import (today's rollback on failure) and `rm -f "$OMAMAC_DOCK_ADDED"`; not fresh and `dock-added` exists → `dock_retire_added "$copy"`; else return 0. `dock_retire_added`: read the record's `persistent-apps` URLs; export the Dock; for each line in `dock-added` whose `dock_url "$OMAMAC_APPLICATIONS/$app"` isn't among them, remove its tiles (highest index first); import and set `SETTINGS_DOCK=1` only if one went; then `rm -f` the file (after a successful import). Header comments describe the new behaviour.
- [ ] **Step 5: Run** `bats test/dock.bats test/remove.bats test/configure.bats test/doctor.bats` → all pass; then shellcheck as CI runs it.
- [ ] **Step 6: Commit** `feat: the Dock cleanup pins nothing, Finder and Trash only`.

### Task 2: Text and the VM fixture

**Files:**
- Modify: `lib/questions.sh:51`, `vision.md:71` (and the "Dock" mentions near it), `docs/commands.md:53`, `docs/what-it-changes.md:50-51,146-151`, `test/fixtures/dock.steps.sh`, and any bats asserting the old help line (`git grep "take their place" test`).

- [ ] **Step 1:** Help line → the exact text in Global Constraints. vision: the Dock paragraph says the Dock ends as Finder, the user's own pins, Trash, and running apps; apps open from Spotlight; omamac pins nothing. commands.md `dock`: "Apple's apps and Downloads leave the Dock (not your Mac); omamac pins nothing, and suggested and recent apps turn off. Off puts your Dock back as it was." what-it-changes: drop the `dock-added` state line; the cleanup section says omamac pins nothing and, once, takes out the apps an earlier omamac pinned, keeping any that were in your Dock before.
- [ ] **Step 2:** `dock.steps.sh`: first check becomes `[[ -z $(dock_urls persistent-apps) ]]`; the uninstall block checks `[[ -z $(dock_urls persistent-apps) ]]` and that `~/.local/state/omamac/dock-added` doesn't exist.
- [ ] **Step 3: Run** `bats test/ask.bats test/configure.bats` (any touched) → pass; shellcheck.
- [ ] **Step 4: Commit** `docs: the Dock pins nothing`.
