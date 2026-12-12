# Stay awake on charger Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An eighth yes/no macOS setting, `stay_awake`, that sets `pmset -c sleep 0` and puts the earlier value back when it's turned off.

**Architecture:** One `pmset:ac sleep integer 0` line in the existing settings table. `settings_read`, `settings_write` and `settings_restore` send a `pmset:` domain to `pmset -g custom` and `sudo pmset -c`. Everything else (record file, Put back, check, configure, doctor loop) is reused. `apply_all` runs `settings_apply stay_awake` first, while boot's `sudo -v` is still cached.

**Tech Stack:** bash 5, bats, shellcheck, `pmset`, the existing `ui_run_open` password row.

**Spec:** `docs/superpowers/specs/2026-12-12-stay-awake-design.md`

## Global Constraints

- Answer key `stay_awake`; configure name `stay-awake`; it goes after `tap_to_drag` everywhere (table order).
- Title "Stay awake on charger". Prompt "Keep the Mac awake while it's charging?". Help: "With the charger plugged in, the Mac doesn't sleep on its own, so agents keep running while you're away. The screen still turns off, and closing the lid still puts it to sleep."
- Same wording on every Mac. No battery detection.
- Only the AC `sleep` key. `displaysleep`, battery values and other keys are never written.
- omamac never touches the password: no `SUDO_ASKPASS`, no `-S`, nothing stored (`test/hygiene.bats` stays green).
- Reading needs no sudo. sudo runs only when the value must change.
- `settings_what stay_awake` → "your earlier sleep-on-charger setting".
- `configure_does stay_awake` → "the Mac doesn't sleep on its own while charging; the screen still turns off and closing the lid still sleeps it".
- Doctor fix hint: `System Settings → Battery → Options`.
- Run `shellcheck` as CI does, plus the touched bats files only (memory: no local full suite). Conventional Commits.

## Review Focus

1. **AC sleep already 0 before omamac:** no `sudo` call and no record line. Off later calls no sudo and changes nothing. (Task 1)
2. **sudo refused or Ctrl-C at the password:** the write fails, no record line is left, and the step reads "setting Stay awake on charger", not "setting sleep in pmset:ac". (Task 1)
3. **The battery `sleep` line must never be read as the AC one:** battery `sleep 1` with AC `sleep 10` reads `integer 10`. (Task 1)
4. **`pmset -g custom` with no `AC Power:` section or no `sleep` line:** reads `absent`. Apply writes 0 and records `absent`. Off leaves the value and calls no sudo. (Task 1)
5. **The user turns sleep back on in System Settings later:** doctor shows ✗ "Stay awake on charger was changed since omamac set it" with the fix. (Task 3)

---

### Task 1: The setting, read and written through pmset

**Files:**
- Create: `test/helpers/fake-pmset`
- Modify: `test/helpers/common.bash` (setup_sandbox)
- Modify: `lib/questions.sh` (after the `tap_to_drag` lines)
- Modify: `lib/settings.sh` (header comment, `SETTINGS_ANSWERS`, new `SETTINGS_KEYS_stay_awake`, `settings_read`, `settings_write`, `settings_restore`, `settings_one`'s step name, `_settings_label`, `settings_what`)
- Modify: `lib/configure.sh` (`configure_does`, "seven" comment)
- Test: `test/settings.bats`, `test/choices.bats:36`, `test/configure.bats:74,371`

**Interfaces:**
- Produces: `SETTINGS_KEYS_stay_awake=("pmset:ac sleep integer 0")`. `settings_read pmset:ac sleep` → `integer <n>` or `absent`. `settings_write pmset:ac sleep integer <n>` runs `sudo pmset -c sleep <n>` through `ui_run_open "Stay awake on charger" …`. `settings_restore pmset:ac sleep absent` → returns 0 and calls nothing. Record lines look like `pmset:ac<TAB>sleep<TAB>integer<TAB>1`.
- Produces (test helper): `fake-pmset`, with state in `$T_PMSET_DIR/ac-sleep` (holds the number; a missing file means no AC `sleep` line), `$T_PMSET_DIR/no-ac` (present → no `AC Power:` section), `T_PMSET_FAIL=1` (writes exit 1). `pmset -g custom` prints a `Battery Power:` section with ` sleep 1` and ` displaysleep 2`, then an `AC Power:` section with ` displaysleep 10` and ` sleep <n>`, the same shape as real output. `pmset -c sleep <n>` writes the file. Every call is logged as `pmset $*` to `$STUB_LOG`.
- Produces (sandbox): `setup_sandbox` links `fake-pmset` as `pmset`, exports `T_PMSET_DIR`, and stubs sudo as `stub sudo '[ "${1:-}" != pmset ] || exec "$@"'`, so `sudo pmset` reaches the fake and every other sudo stays a no-op.

- [ ] **Step 1: Write the fake and the failing tests in `test/settings.bats`**

```bash
ac_sleep() { cat "$T_PMSET_DIR/ac-sleep" 2>/dev/null || echo absent; }

@test "stay awake: AC sleep 1 becomes 0, recorded, one sudo pmset" {
  echo 1 > "$T_PMSET_DIR/ac-sleep"
  in_lib 'CHOICES[stay_awake]=yes; settings_apply'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Stay awake on charger"* ]]
  [ "$(ac_sleep)" = 0 ]
  [ "$(cat "$REC")" = "pmset:ac${TAB}sleep${TAB}integer${TAB}1" ]
  [ "$(grep -c '^sudo pmset -c sleep 0$' "$STUB_LOG")" -eq 1 ]
}

@test "stay awake: already 0, no sudo and no record" {            # Review Focus 1
  echo 0 > "$T_PMSET_DIR/ac-sleep"
  in_lib 'CHOICES[stay_awake]=yes; settings_apply'
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" != *sudo* ]]
  [ ! -e "$REC" ]
  in_lib 'settings_uninstall stay_awake'
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" != *sudo* ]]
  [ "$(ac_sleep)" = 0 ]
}

@test "stay awake: off puts the earlier value back, record gone" {
  echo 5 > "$T_PMSET_DIR/ac-sleep"
  in_lib 'CHOICES[stay_awake]=yes; settings_apply'
  in_lib 'settings_uninstall stay_awake'
  [ "$status" -eq 0 ]
  [ "$(ac_sleep)" = 5 ]
  [ ! -e "$REC" ]
}

@test "stay awake: sudo fails, nothing recorded, step named" {     # Review Focus 2
  echo 1 > "$T_PMSET_DIR/ac-sleep"
  stub sudo 'exit 1'
  in_lib 'CHOICES[stay_awake]=yes; settings_apply'
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED: setting Stay awake on charger"* ]]
  [ "$(ac_sleep)" = 1 ]
  [ ! -e "$REC" ]
}

@test "stay awake: the battery sleep line is not the AC one" {      # Review Focus 3
  echo 10 > "$T_PMSET_DIR/ac-sleep"
  in_lib 'settings_read pmset:ac sleep'
  [ "$output" = "integer 10" ]
}

@test "stay awake: no AC section reads absent; off leaves it, no sudo" {   # Review Focus 4
  touch "$T_PMSET_DIR/no-ac"
  in_lib 'settings_read pmset:ac sleep'
  [ "$output" = absent ]
  rm "$T_PMSET_DIR/no-ac"
  in_lib 'CHOICES[stay_awake]=yes; settings_apply'
  [ "$(cat "$REC")" = "pmset:ac${TAB}sleep${TAB}absent" ]
  : > "$STUB_LOG"
  in_lib 'settings_uninstall stay_awake'
  [ "$status" -eq 0 ]
  [ "$(ac_sleep)" = 0 ]
  [[ "$(stub_calls)" != *sudo* ]]
}

@test "stay awake: settings_check names it when sleep is back on" {
  echo 1 > "$T_PMSET_DIR/ac-sleep"
  in_lib 'settings_check stay_awake; echo "UNMET ${SETTINGS_UNMET[*]:-}"'
  [[ "$output" == *"UNMET Stay awake on charger"* ]]
}
```

Also update the expected strings: `test/choices.bats:36` gets `stay_awake` after `tap_to_drag`. `test/configure.bats:74` gets ` Stay awake on charger (off):stay-awake` at the end of the menu. `test/configure.bats:371` gets `, tap-to-drag, stay-awake.`

- [ ] **Step 2: Run the tests and watch them fail**

Run: `bats test/settings.bats test/choices.bats test/configure.bats`
Expected: the new tests and the three updated strings FAIL (no `stay_awake` question, no `pmset:` branch).

- [ ] **Step 3: Implement**

- `lib/questions.sh`: `question stay_awake yesno …` and `question_help stay_awake …`, using the copy from Global Constraints.
- `lib/settings.sh`: add `stay_awake` to `SETTINGS_ANSWERS` and the header comment, which becomes eight answers and says a `pmset:ac` domain is `pmset`'s AC values.
- In `settings_read`, `settings_write` and `settings_restore`, an early `pmset:ac)` branch:
  - Read with `pmset -g custom`: the `sleep` line (first field exactly `sleep`) inside the `AC Power:` section, ending at the next line that doesn't start with a space.
  - Write with `UI_PASSWORD_WHO=omamac UI_PASSWORD_WHY='to change a power setting' ui_run_open "Stay awake on charger" sudo pmset -c "$2" "$4"`. Task 2 makes the two variables do something; here they are just passed.
  - Restore `absent` → `return 0`.
- In `settings_one`, use `_settings_label` for the step: `OMAMAC_STEP="setting $REPLY"` when the domain is `pmset:*`. Other domains keep their current wording.
- `_settings_label`: `sleep) REPLY="Stay awake on charger"`. `settings_what`: `stay_awake)` with the Global Constraints wording.
- `settings_changed` needs nothing: there is no reload for pmset.
- `lib/configure.sh`: add `stay_awake)` to `configure_does`, and change "seven" to "eight" in the top comment.

- [ ] **Step 4: Run the tests and see them pass**

Run: `bats test/settings.bats test/choices.bats test/configure.bats test/hygiene.bats && shellcheck lib/*.sh test/helpers/fake-pmset`
Expected: all pass, no shellcheck findings.

- [ ] **Step 5: Commit**

```bash
git add test/helpers/fake-pmset test/helpers/common.bash lib/questions.sh lib/settings.sh lib/configure.sh test/settings.bats test/choices.bats test/configure.bats
git commit -m "feat: stay awake on charger setting through pmset (#76)"
```

### Task 2: Ask early on install, and label the password row

**Files:**
- Modify: `lib/apply.sh` (`apply_all`)
- Modify: `lib/ui.sh` (`_ui_password_label`)
- Test: `test/ui.bats`, `test/install.bats` (or wherever `apply_all`'s order is already tested; `grep -n apply_all test/*.bats`)

**Interfaces:**
- Consumes: `settings_apply <answer>` (prints no ✓ row when given an answer) and the pmset write from Task 1, which sets `UI_PASSWORD_WHO` and `UI_PASSWORD_WHY`.
- Produces: `_ui_password_label` uses `$UI_PASSWORD_WHO` as who (verb "needs") and `$UI_PASSWORD_WHY` as the reason, with "." added, when they are set. Otherwise it behaves as today.

- [ ] **Step 1: Write the failing tests**
  - `ui.bats`, terminal look, using the existing stand-in-sudo pattern for the password label: with `UI_PASSWORD_WHO=omamac UI_PASSWORD_WHY='to change a power setting'`, the row reads `omamac needs your Mac password` and the line under it reads `to change a power setting.`, once.
  - An install/apply test: with `stay_awake=yes`, AC sleep 1, and a password app pending, the stub log shows `sudo pmset -c sleep 0` **before** the first `brew install --cask` line. With `stay_awake=no`, no `pmset -c` call at all.
- [ ] **Step 2: Run them and watch them fail.** `bats test/ui.bats test/install.bats` → the new tests FAIL.
- [ ] **Step 3: Implement**
  - `apply_all`: put `OMAMAC_STEP='turning on Stay awake on charger'; settings_apply stay_awake` at the very top, before the password stage. Its comment says why: boot's `sudo -v` is still cached here, and Homebrew's password step clears it.
  - The macOS stage's later `settings_apply` still includes `stay_awake`. The value is already 0 by then, so it just reads, and the ✓ row and the stage summary name it.
  - `_ui_password_label`: `local who=${UI_PASSWORD_WHO:-${1#* }}`, and the same for the reason after `_ui_reason`.
- [ ] **Step 4: Run them and see them pass.** `bats test/ui.bats test/install.bats test/update.bats test/hygiene.bats && shellcheck lib/*.sh` → all pass.
- [ ] **Step 5: Commit:** `git commit -m "feat: stay awake asks while boot's password is still cached (#76)"`

### Task 3: Doctor check

**Files:**
- Modify: `lib/doctor.sh:55-62` (a `doctor_check stay_awake` line after `tap_to_drag`) and `lib/doctor.sh:~897` (fix hint)
- Test: `test/doctor.bats` (next to "settings: a key changed since omamac set it", line ~509)

**Interfaces:**
- Consumes: `settings_check stay_awake` and the label "Stay awake on charger" from Task 1.

- [ ] **Step 1: Write the failing tests**
  - `settings: stay awake on and AC sleep 0: ✓`
  - `settings: stay awake on, AC sleep back to 1: ✗` (Review Focus 5). Output contains `Stay awake on charger was changed since omamac set it` and `System Settings → Battery → Options`.
  - Doctor never calls sudo: `[[ "$(stub_calls)" != *sudo* ]]` in both.
- [ ] **Step 2: Run them and watch them fail.** `bats test/doctor.bats` → FAIL (no `stay_awake` check id).
- [ ] **Step 3: Implement.** Add `doctor_check stay_awake "Stay awake on charger" "the Mac doesn't sleep on its own while charging"`, and the fix-hint case `stay_awake) REPLY='System Settings → Battery → Options' ;;`.
- [ ] **Step 4: Run them and see them pass.** `bats test/doctor.bats && shellcheck lib/doctor.sh` → pass.
- [ ] **Step 5: Commit:** `git commit -m "feat: doctor checks stay awake on charger (#76)"`

### Task 4: Docs, eight settings, VM fixtures

**Files:**
- Modify: `docs/what-it-changes.md` (a row after the Tap to drag paragraph, line ~139: `pmset -c sleep 0`, the AC value only, needs the password once, off puts back the earlier value)
- Modify: `docs/commands.md:46`, `docs/install.md:38`, `docs/updating.md:39`, `vision.md:296` (seven → eight, add "stay awake on charger"). Also `vision.md` decisions: `- 2026-12-12 — Stay awake on charger — eighth macOS setting, pmset -c sleep 0, same wording on every Mac; written first in apply_all so boot's password covers it — Tuna`
- Modify: every `test/fixtures/*.env` (add `stay_awake=no` after `tap_to_drag`; `full.env` gets `stay_awake=yes`)
- Modify: `test/fixtures/full.before.sh` and `full.steps.sh`. `dread` learns `pmset:ac sleep` (the same AC-section read as Task 1), and the key list gets `pmset:ac sleep`, so step 6's `diff ~/settings-before <(settings_now)` covers it. `full.steps.sh` gets `omamac configure stay-awake off` after `tap-to-drag off`, and `stay_awake=no` in its choices loop.
- Modify: `test/fixtures/full.steps-passwords` 9 → 10 (configure off may ask once; it's a maximum, so a VM already at 0 still passes)

- [ ] **Step 1: Check the wording.** `grep -rn "seven" docs README.md vision.md lib bin` → no hits left about the settings.
- [ ] **Step 2: Run** `bats test/release.bats test/vm_exp.bats test/hygiene.bats && shellcheck test/fixtures/*.sh` → pass.
- [ ] **Step 3: Commit:** `git commit -m "docs: stay awake on charger, eight macOS settings (#76)"`
- [ ] **Step 4: VM proof.** Push, then `caffeinate -i test/vm.sh full`. It must pass with no more passwords than the counts allow, and step 6's diff must include the `pmset:ac sleep` line.
