# Dock: Finder and Trash only (design)

Short design, 2026-11-29. Small change.

## Intent

omamac is keyboard first: apps open from Spotlight (and switch with AltTab, Ctrl 1–6), so a Dock full of launcher tiles has no job. The Dock cleanup should leave Finder and Trash, plus whatever is running. omamac never pins an app. An app the user pins on purpose stays.

## Goals

- `dock=yes` on a new Mac: Apple's apps and Downloads leave the Dock, as today; omamac adds nothing. The Dock is Finder, the user's own pins (if any), Trash.
- A Dock omamac already filled is brought to the same state once: the tiles omamac pinned leave; the user's own stay.
- Installing an app later never pins it.

## Non-goals

- Hiding pins with `com.apple.dock static-only` (dropped: the user's own pins must still show).
- Removing Finder or Trash (macOS doesn't allow it).
- Changing `dock-autohide`, `show-recents`, or `omamac configure dock off` (it still puts back `dock-before.plist`).

## Anti-goals

- Removing a tile the user pinned before omamac's first cleanup.

## Approaches (for Docks omamac already filled)

| Option | Trade-off |
| --- | --- |
| Leave them alone, delete `dock-added` | Simplest; current users keep omamac's tiles until they drag them out. |
| Remove every app in `dock-added` | Wrong: `dock-added` also lists apps the user pinned before the first cleanup. |
| **Remove `dock-added` apps not in `dock-before.plist` (picked by Tuna, 2026-11-29)** | Same clean Dock for old and new users, own pins kept. Rare miss: an app the user pinned by hand after the cleanup but before omamac's next run also goes; they pin it again. |

## Design

- `lib/dock.sh`: `dock_apps`, `dock_add` and the `dock-added` bookkeeping go. `dock_edit` on a fresh run: write the record, `dock_clean`, import. With the record: nothing, except the one-time retire below.
- **Retire step** (runs on `omamac update` / any run with `dock=yes` when `dock-added` exists): export the Dock; for each app in `dock-added` whose URL is not in the record's `persistent-apps`, remove its tiles; import if any went (Dock restarts once, via `SETTINGS_DOCK`); delete `dock-added`. Without a record, just delete `dock-added`.
- **Uninstall of an app** (`dock_remove_app`) stays: it removes the app's tile so no dead "?" icon remains; it no longer edits `dock-added`.
- `dock_restore` still deletes a stale `dock-added`; `OMAMAC_DOCK_ADDED` stays in `paths.sh` only for the retire step.
- Text: question help becomes "Apple's apps and Downloads leave the Dock (not your Mac). omamac pins nothing; apps open from Spotlight." Update `vision.md` ("A Dock that holds your apps" → Finder and Trash), `docs/commands.md`, `docs/what-it-changes.md` (drop the `dock-added` line, describe the retire step), README's "a clean Dock" stays.
- Tests: `test/dock.bats` and `test/remove.bats` updated (fresh run adds nothing; retire keeps record apps, removes the others, deletes `dock-added`). VM fixture `dock`: step 1 checks the Dock's `persistent-apps` is empty.

## Left to the builder

Function names and the exact retire output (one line at most, per "output shows the result only").
