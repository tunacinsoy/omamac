# Update picker Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `omamac update` upgrades only what the user ticks in one gum list of outdated items.

**Architecture:** A new `lib/upgrades.sh` finds what is outdated (two `brew outdated --json=v2` calls, one `mise outdated --json`) into a row table, then asks one `gum choose --no-limit` with nothing pre-selected and fills `UPGRADE_PICKED`. The four existing `update_upgrade*` functions in `update.sh` keep their logic but act only on picked names.

**Tech Stack:** bash 5, gum, jq, Homebrew, mise, bats.

**Spec:** `docs/superpowers/specs/2026-12-21-update-picker-design.md`

## Global Constraints

- Header line exactly: `N up to date. Pick what to update:` (N = candidates not outdated).
- Row label: `<name>  <current> → <latest>`; versions through `doctor_version`-style cleanup (no `,build`, no `_revision`).
- Nothing pre-selected. Empty pick = nothing upgraded, exit 0.
- Esc/Ctrl-C at the list: `ask_choose_stopped`; nothing upgraded.
- No terminal (`ask_has_tty` fails): no list, nothing upgraded, one `ui_info` line: `Updates waiting: <names>. Run omamac update in a terminal to pick them.`
- Still automatic and unchanged: the pull, `apply_all`, pinned-formula handling.
- Summary: `Upgraded` row as today; a `Left as is` row naming outdated items not picked (omitted when none). Plain look prints `Left as is: <names>.` before the box.
- Every brew lookup runs with `HOMEBREW_NO_AUTO_UPDATE=1`.

## Review Focus

- A lookup fails (offline, brew error, bad JSON): update must not stop; that group shows no rows and a `ui_info "Couldn't check <group> for updates."` line. Test in Task 1.
- An outdated item the user already removed by hand (not in `brew list`): never a row. Covered by building candidates from the existing installed checks (Task 1).
- Elixir: two mise tools; each is its own row; prune only ticked tools. Test in Task 2.
- Ghostty/app ticked but App Management off: still named in To fix, exit 1, as today. Existing test kept, now with a tick (Task 2).
- Pinned formula outdated: never a row (existing `Kept … pinned` line stays). Test in Task 1.

---

### Task 1: Find what is outdated

**Files:**
- Create: `lib/upgrades.sh`
- Modify: `update.sh` (source it), `test/helpers/fake-brew` (`outdated --json=v2` honors names and `--greedy`, builds JSON from `$prefix/outdated` lines `name [current latest]` when `outdated.json` is absent)
- Test: `test/upgrades.bats` (new, sources lib like `test/clis.bats` does)

**Interfaces:**
- Produces:
  - `upgrades_find <formulas…> -- <greedy-casks…> -- <app-casks…> -- <mise-tools…>`: fills globals `UPGRADE_ROWS` (array of keys, display order: formulas, greedy casks, apps, languages), `UPGRADE_LABEL[key]`, `UPGRADE_CURRENT[key]`, `UPGRADE_LATEST[key]`, and `UPGRADE_UP_TO_DATE` (count). Key form: `f:<formula full name>`, `c:<cask>`, `a:<cask>`, `l:<mise tool>`. Never fails.
  - `upgrades_label_set <key> <label>`: lets `update.sh` supply display names (apps/CLIs); default label is the short name.

- [ ] **Step 1: Write failing tests** in `test/upgrades.bats`:
  - `finds outdated formulas only among the named`: outdated has `lazygit 0.44.1 0.45.0` and `wget 1 2`; `upgrades_find lazygit starship -- -- --` → `UPGRADE_ROWS == (f:lazygit)`, `UPGRADE_UP_TO_DATE == 1`, current `0.44.1`, latest `0.45.0`.
  - `pinned formula is never a row`: `pinned` json field true → no row.
  - `cask build suffix is dropped`: current `1.2.0,abc` → `1.2.0`.
  - `apps lookup has no --greedy, CLI casks do`: STUB_LOG has `brew outdated --json=v2 --greedy <…>` and `brew outdated --json=v2 <apps…>`.
  - `languages from mise outdated`: mise-outdated.json `{"node":{"current":"24.1","latest":"24.2"}}`, tools `node python` → row `l:node`, up-to-date 1.
  - `a failing brew lookup: no rows, a note, status 0`: `T_BREW_OUTDATED_FAIL=1` → output has `Couldn't check your tools for updates.`
- [ ] **Step 2:** `bats test/upgrades.bats` → FAIL (file missing).
- [ ] **Step 3:** Implement `lib/upgrades.sh` and the fake-brew change. Parse with the jq filters in `lib/doctor.sh:656-662`; skip calls whose name list is empty.
- [ ] **Step 4:** `bats test/upgrades.bats test/doctor.bats` → PASS (doctor fixtures unchanged).
- [ ] **Step 5:** `shellcheck` as CI runs it; commit `feat: find what update could upgrade`.

### Task 2: The list, and upgrading only the picks

**Files:**
- Modify: `lib/upgrades.sh` (add `upgrades_pick`), `update.sh` (`update_upgrade`, `update_upgrade_casks`, `update_upgrade_apps`, `update_upgrade_languages`, `update_main`)
- Test: `test/upgrades.bats`, `test/update.bats` (existing tests that expect upgrades now mark items outdated and tick them via `gum_answers`)

**Interfaces:**
- Consumes: Task 1's `upgrades_find`, `UPGRADE_*`.
- Produces: `upgrades_pick`: shows `gum choose --no-limit --label-delimiter=: --header "<N> up to date. Pick what to update:"` with `<label>:<key>` options from `$OMAMAC_TTY`; fills assoc `UPGRADE_PICKED[key]=1`; nothing shown when `UPGRADE_ROWS` is empty; `UPGRADE_LEFT` = labels of rows not picked. `upgrades_picked <prefix>` prints picked names of one kind, one per line.

- [ ] **Step 1: Write failing tests** in `test/update.bats`:
  - `nothing outdated: no list, no upgrade`: no `gum choose` in STUB_LOG, no `brew upgrade`.
  - `nothing ticked: nothing upgraded`: lazygit outdated, `gum_answers ''` → no `brew upgrade`, output has `Left as is` and `lazygit`.
  - `only the ticked formula upgrades`: lazygit + fzf outdated, `gum_answers 'f:lazygit'` → STUB_LOG `brew upgrade lazygit` exactly.
  - `the list starts with nothing selected`: STUB_LOG `gum choose` line has no `--selected`.
  - `ticked CLI cask upgrades greedy; unticked one doesn't`.
  - `ticked app upgrades in the open; App Management off still exits 1` (adapt existing Ghostty tests).
  - `languages: only ticked tools upgrade and prune; rails only when ruby ticked`; `elixir: erlang and elixir are separate rows`.
  - `Esc at the list stops, nothing upgraded`: `gum_answers 'exit 1'` → status 130, no `brew upgrade`.
- [ ] **Step 2:** `bats test/update.bats` → new tests FAIL.
- [ ] **Step 3:** In `update_main`, after `apply_all`: build candidates with the existing installed/pinned logic (move the candidate-building parts of the four functions into `update_candidates`, which calls `upgrades_find`), call `upgrades_pick`, then run the four upgrade steps on `upgrades_picked f|c|a|l`. The stage rows and Done box keep working off `UPDATE_TOOLS`/`UPDATE_APPS`; the per-step `brew outdated --quiet` calls go away (Task 1 already knows).
- [ ] **Step 4:** Rewrite the existing `test/update.bats` cases that assumed an automatic upgrade (mark outdated, tick). `bats test/update.bats test/upgrades.bats` → PASS.
- [ ] **Step 5:** shellcheck; commit `feat: update upgrades only what you tick`.

### Task 3: No terminal, summary, docs, VM

**Files:**
- Modify: `lib/upgrades.sh`, `update.sh` (`update_summary_box`, plain summary), `test/vm.exp`, `docs/updating.md`, `docs/commands.md` if it describes update
- Test: `test/update.bats`, `test/vm_exp.bats`

- [ ] **Step 1: Write failing tests:**
  - `no terminal: no list, nothing upgraded, names what waits`: `unopenable_tty` → output `Updates waiting: lazygit. Run omamac update in a terminal to pick them.`, status 0.
  - `terminal look: Left as is row in the Done box`.
  - `vm.exp answers the update list with Enter` (in `test/vm_exp.bats`, same style as its other prompt tests): on `Pick what to update:` send `\r`.
- [ ] **Step 2:** run → FAIL.
- [ ] **Step 3:** Implement; rewrite `docs/updating.md`'s update section: the automatic part, then the list (example block from the spec), unticked by default, no-terminal behavior, versions in `omamac doctor`.
- [ ] **Step 4:** `bats test/update.bats test/upgrades.bats test/vm_exp.bats` → PASS; shellcheck.
- [ ] **Step 5:** commit `feat: update without a terminal names what waits`; push; PR `feat: update asks which upgrades to run`; full VM run under `caffeinate -i`.
