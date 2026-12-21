# Update picker — design

Medium change. Approach A picked by Tuna on 2026-12-21. Sister issue: tunacinsoy/omawsl#64.

## Why

New releases get compromised (supply-chain attacks). Today `omamac update` upgrades everything it installed with no pause. Upgrading must become a choice the user makes, item by item, the way `omawsl update` offers its orphan tools in a gum checklist.

## What

After the automatic steps, `omamac update` shows one gum checklist of what is outdated, and upgrades only what the user ticks.

```
22 up to date. Pick what to update:
[ ] lazygit        0.44.1 → 0.45.0
[ ] Claude Code    2.1.3  → 2.2.0
[ ] Ghostty        1.2.0  → 1.2.1
[ ] node           24.1   → 24.2
```

## Goals

- **Still automatic:** pulling omamac's code, rewriting its files, putting back what is missing, settings (`apply_all`). These aren't upgrades.
- **One list, only outdated rows**, each `name current → latest`. It covers the core formulas, bash, gum, chosen cloud CLIs and coding agents (formulas and casks), the answer's Docker formulas, Ghostty, Docker Desktop, chosen apps, and chosen languages.
- Everything current folds into one `N up to date` line. Nothing outdated: no list.
- **Rows start unticked.** Enter with nothing ticked upgrades nothing.
- **Only ticked items upgrade:** brew upgrades only ticked formulas/casks; the App Management check runs only for ticked apps; `mise upgrade` and `mise prune` run only for ticked languages (then `languages_rails` if ruby was ticked).
- **No terminal** (`ask_has_tty` fails): no list, nothing upgraded; print what is waiting and how to update it (`run omamac update in a terminal`).
- **Esc / Ctrl-C at the list:** stop, as other pick lists do (`ask_choose_stopped`); nothing is upgraded.
- **Done box:** `Upgraded …` and `Left as is …` rows. Plain look: the same two lines.
- `docs/updating.md` describes the list; `docs/commands.md` if it describes update.

## Non-goals

- No older versions: Homebrew and omamac only install latest. Unticked means keep.
- No release-age cooldown (discussed, not picked).
- Pinned formulas keep today's behavior (left out, "Kept … at the pinned version").
- `omamac doctor` unchanged: versions of everything live there.

## Anti-goals

- Upgrading anything the user didn't tick.
- A long list of current items: the list must stay short on a normal run.

## Approaches

- **A. One list, only outdated rows (picked).** Short on a normal run; one question.
- B. One list per group (tools, apps, languages). Up to three questions a run.
- C. Pick groups, then items. Two steps every time.

## Left to the builder

- Finding versions: `brew outdated --json=v2` (formulas, casks with `--greedy` for CLI casks, without for apps), `mise outdated --json` for languages; one call each where possible.
- Row labels: reuse existing labels (`apps_label`, `question_label`, CLI labels) where they exist.
- The VM fixtures run `omamac update` under `test/vm.exp`; it must answer the list (Enter) when one shows.
- Tests in `test/update.bats` for: no list when current, unticked default upgrades nothing, ticked subset upgrades only that subset, no-tty prints waiting list, languages skipped when unticked.
