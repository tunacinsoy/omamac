# Stay awake on charger — design

Small change. Issue #76. Approach A picked by Tuna on 2026-12-12.

## Why

Coding agents should keep running while the user is away from the Mac (out for groceries, say). macOS puts a Mac on the charger to sleep once it's idle, and that stops them.

## What

An eighth yes/no macOS setting, **Stay awake on charger**: `pmset -c sleep 0`. The same switch as System Settings → Battery → Options → "Prevent automatic sleeping on power adapter when the display is off".

- The display still dims and turns off (`displaysleep` is left alone).
- Closing the lid still puts the Mac to sleep.
- On battery, nothing changes.
- Off puts back the AC `sleep` value from before omamac changed it, not a fixed default.

## Goals

- A first-run question after `tap_to_drag`:
  - Title: "Stay awake on charger"
  - Prompt: "Keep the Mac awake while it's charging?"
  - Help: "With the charger plugged in, the Mac doesn't sleep on its own, so agents keep running while you're away. The screen still turns off, and closing the lid still puts it to sleep."
- `omamac configure stay-awake on|off`, plus a row in its menu.
- An `omamac doctor` check pointing to System Settings → Battery.
- The "seven settings" wording changes to eight (`SETTINGS_ANSWERS`, code comments, `docs/commands.md`, `docs/install.md`, `docs/updating.md`, `vision.md`), and `docs/what-it-changes.md` gets a row.

## Non-goals

- No change to `displaysleep`, battery settings, lid behavior or other `pmset` keys.
- No separate wording or hiding for Macs with no battery (Mac mini, Mac Studio). On those, yes means the Mac never sleeps on its own. Tuna: same wording everywhere, for simplicity.

## Anti-goals

- omamac never touches the password: no `SUDO_ASKPASS`, no stored password (the hygiene test stays). sudo asks on the terminal itself.
- No password prompt when nothing needs to change. Reading the value needs no sudo.

## Approaches

- **A. A `pmset` line in the settings table (picked).** `SETTINGS_KEYS_stay_awake=("pmset:ac sleep integer 0")`. `settings_read`, `settings_write` and `settings_restore` send a `pmset:` domain to `pmset -g custom` (the `AC Power:` section's `sleep`) and `sudo pmset -c sleep <n>`. The record file, "Put back", `settings_check`, configure's on/off flow and the menu all come from what's already there.
- B. A separate `lib/power.sh` with its own read, write, record and check. Every loop over the settings list (configure, doctor, the install summary) would need its own branch for it. More code, and more places to drift apart.

## Decided

- A, with the wording above, on every Mac.
- **When the password is asked.** On first install, `boot.sh`'s `sudo -v` is still cached at the start of `apply_all`, but Homebrew clears it during the password-apps step. So the `pmset` write runs first in `apply_all`, before the password apps, and boot's password covers it. On update and configure, sudo asks only when the value has to change.

## Builder's calls (Claude)

- The sudo prompt goes through the live row (`ui_run_open`), so the terminal look says "omamac needs your Mac password" with the reason "to change a power setting". Plain text keeps sudo's own `Password:` line, one per prompt, so `test/vm.exp` still counts them.
- `apply_all` runs `stay_awake` early. The macOS stage skips it, but its ✓ row and the stage summary still name it.
- Missing `AC Power:` section or `sleep` line in `pmset -g custom`: read as `absent`. Restoring `absent` leaves the value as it is (pmset has no "delete").
- Labels: `_settings_label sleep` → "Stay awake on charger". `settings_what stay_awake` → "your earlier sleep-on-charger setting". `configure_does` → "the Mac doesn't sleep on its own while charging; the screen still turns off and closing the lid still sleeps it".
- Doctor's fix hint: `System Settings → Battery → Options`.
- Tests: bats with a fake `pmset` (like `test/helpers/fake-defaults`) and a fake `sudo` that runs its command. They cover apply, the record, put back, off restoring the earlier value, no write (so no sudo) when it's already 0, and the doctor check. No new VM fixture: the `full` fixture gets a yes for it, which proves the real `sudo pmset` call and the password count.
