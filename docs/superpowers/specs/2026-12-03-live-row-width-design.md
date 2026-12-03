# Live row width — design

Small change. Approved by Tuna on 2026-12-03 from the draft page.

## Why

In a terminal narrower than 80 columns, `omamac update`'s live row ("Tool upgrades  Upgrading the CLIs that are casks · 361 MB · 38.4 MB/s") wrapped onto two lines. Each redraw (`\r\e[K`) cleared only the lower line, so every frame, five a second, left a copy of the upper one: a screen full of identical rows. The row trimmed itself to a fixed 80 columns, whatever the window. Its words were also Homebrew's ("the CLIs that are casks"), not the user's.

## Goals

- A live row is one line at any terminal width. It never stacks, even when the window is resized mid-run.
- Rows are sized to the terminal's real width, at most 80 (at least 40). Finished ✓ rows wrap under their own column at that width.
- When the row doesn't fit, the speed goes first, then the size, then the end of the title is cut with "…".
- The live row names what is upgrading: "Upgrading lazygit, mise, zoxide", "Upgrading claude-code". With nothing outdated: "Checking your tools", "Checking claude-code".

## Non-goals

- No change to plain text (a pipe, the log, bats without the terminal look): same titles, same output.
- Boxes (Done, Stopped, To fix) keep their fixed 76-column inside. They print once, so a narrow window wraps them but never stacks them.
- gum's own spinner (`ui_run`) is unchanged; gum redraws itself.

## Anti-goals

- Line wrap must never stay off after omamac exits, Ctrl-C included.

## Approaches

- **A. Turn line wrap off while the row is live, and fit it to the real width (picked).** Cutting at the edge makes stacking impossible, and fitting keeps the important part visible.
- B. Fit to the real width only. Breaks again when the window shrinks mid-run.
- C. Count the wrapped lines and move the cursor up to clear them. More escape bookkeeping, and the open row's sudo layout depends on fixed line offsets.

## Decided

- A, the wording above, and the drop order: speed, size, then the title's end.
- Draft: https://claude.ai/artifact/NymFm3oF5xjTC4X31dSqJT

## Builder's calls (Claude)

- **Width.** `_ui_width` sets `UI_WIDTH` from `COLUMNS` when it is a number, else `stty size </dev/tty`, else 80. Capped at 80 and floored at 40, so `_ui_wrap` never gets a width below the name column. It runs once when lib/ui.sh loads in the terminal look, and again at the start of each live row, so a window resized between steps is picked up.
- **Wrap off.** `\e[?7l` before a live row's first frame, `\e[?7h` before its final clear, so the row's last bytes stay `\r\e[K` (or `\e[2A\r\e[K`). While wrap is off, an EXIT trap turns it back on; bash runs EXIT traps on SIGINT and SIGTERM too. The trap is removed when the row ends. omamac sets no other EXIT trap.
- The password label (`_ui_password_label`) draws while wrap is off, so a long app name is cut at the edge instead of spilling onto sudo's line.
- **Titles** come from the `brew outdated` lists update.sh already makes for the ✓ row, joined with `clis_join`. Plain text keeps "Upgrading your tools" and "Upgrading the CLIs that are casks".
- **Tests:** bats sets `COLUMNS` so runs don't depend on the developer's pane. New tests: at 60 columns the row drops the speed and every frame fits 60; at 44 a long title ends in "…"; wrap is turned off and back on; the update titles name the outdated tools; nothing outdated says "Checking". The `full` VM fixture runs a real update.
