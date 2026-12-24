# Keeping it up to date

How `omamac update` keeps your Mac current, how to add what you skipped, how to change a macOS setting, and how to check that everything is healthy. Which command does what: [Commands](commands.md).

[← Back to the README](../README.md)

## omamac update

```
omamac update
```

It updates omamac and what omamac installed, nothing else. It does it in two parts.

**On its own, every time:**

- pulls omamac (and stops if you edited its files) and rewrites the files omamac writes;
- puts back any core tool, app, language, cloud CLI or coding agent that is missing, and the macOS settings you chose if you changed them;
- names any question added since your first run, and the command that asks it, such as `omamac install apps` or `omamac configure desktop-widgets`.

**Only what you tick:** a new release can be a bad one, so omamac never upgrades anything unless you choose it. It checks what is outdated, then shows one list with only those, nothing ticked:

```
22 up to date. Pick what to update:
[ ] lazygit        0.44.1 → 0.45.0
[ ] Claude Code    2.1.3  → 2.2.0
[ ] Ghostty        1.2.0  → 1.2.1
[ ] node           24.1   → 24.2
```

- Space ticks a row, Enter upgrades what is ticked. Enter with nothing ticked upgrades nothing; Esc stops.
- When nothing is outdated, there is no list.
- The list covers the core tools, bash, gum, colima and its tools if you chose it, the cloud CLIs and coding agents you chose, Ghostty, Docker Desktop, your apps (only those Homebrew manages) and your languages.
- Homebrew installs only the newest version. Leaving a row unticked keeps the version you have.
- A pinned formula never shows up: it stays where you pinned it.
- Run without a terminal (from a script, say), it upgrades nothing and names what is waiting.
- The versions of everything omamac installed, current or not, are in `omamac doctor`.

What happens to what you tick:

- Ghostty, Docker Desktop and your apps upgrade only if your terminal has App Management; otherwise it says what to click and exits 1. Some upgrades need your password partway through (for example to stop an app's background helper). The row then says which app needs it and why, right above the `Password:` prompt.
- While Homebrew downloads an upgrade, its row says how much has come and how fast (`Upgrading Visual Studio Code · 142 MB · 3.1 MB/s`), so a big app from a slow server reads as slow, not stuck. Homebrew gives no total, so there is no percentage. After the download, an app's row says what Homebrew is doing (`removing the old version`, `installing the new version`).
- A ticked language is upgraded with mise, then `mise prune` deletes its versions that no mise config uses, such as one you installed with `mise install node@18`.
- The summary says what was upgraded and what you left as it is.

## omamac install

`omamac install` adds the apps, languages, cloud CLIs, coding agents or Docker you didn't pick before. It's for software only: macOS settings are `omamac configure`'s (below).

With no name, it asks what you want to install: Apps, Languages, Cloud CLIs, Coding agents or Docker, only the ones with something left (Docker only if you answered No Docker). For Apps it then asks which group. Then it asks only that question, shows what it adds, and asks "Install?".

If you know what you want:

- `omamac install languages` asks only that section's question. The sections are `apps` (every app group), `languages`, `cloud-clis`, `coding-agents` and `docker`.
- `omamac install go rust` asks nothing but "Install?". It takes the same names as `omamac uninstall`: `go`, `docker-desktop`, `vscode`, `wispr-flow` and the rest (see [Commands](commands.md)).
- A name you already picked is skipped.
- Docker takes one choice: to switch from Docker Desktop to colima, uninstall it first.
- Sections and names can be mixed: `omamac install cloud-clis go`.

## omamac configure

`omamac configure` turns one of the eight macOS settings on or off: desktops as workspaces, window margins, desktop widgets, Dock cleanup, Dock auto-hide, Tap to click, tap to drag and stay awake on charger. Stay awake on charger asks for your Mac password when it changes the setting.

- With no name, it lists them, each with whether it's on or off. Pick one, and it shows what changes and asks "Turn on …?" or "Turn off …?".
- `omamac configure dock-autohide` asks only about that one.
- `omamac configure dock-autohide on` (or `off`) asks nothing.
- On sets only that setting. Off puts back the values you had before omamac changed them; for Dock cleanup, your Dock goes back to how it was before the cleanup.

The names are `desktops`, `window-margins`, `desktop-widgets`, `dock`, `dock-autohide`, `tap-to-click` and `tap-to-drag`. What each one changes: [What it changes](what-it-changes.md#macos-settings).

## omamac doctor

`omamac doctor` checks that everything is healthy.

**Four lines, one per area:** omamac, Terminal, Theme (with your theme's name) and macOS, each `✓ working`.

- When a check in an area fails, its line is a ✗.
- Under it, each problem says what is wrong and how to fix it (`Fix: omamac update`).
- Notes show under their area too.

**Then your Mac settings:** the eight that `omamac configure` changes, each `on` or `off` as macOS has it right now, even if you changed it yourself in System Settings.

- `partly on` means only some of what the setting changes is in place.
- `can't read` means macOS doesn't let omamac see it.

**Then what omamac installed for you**, a group per kind:

- Languages, Cloud CLIs, Coding agents and Docker: each tool with its version and whether a newer one is out (`3.14.2 is out`, or `latest`).
- Apps: one per line, with the version the app reports. Apps update themselves, so there is no newer column.
- Finding newer versions never updates Homebrew and waits 10 seconds at most. If it can't tell, the version shows alone.

**A count ends it:** `1 problem · 1 note · 14 fine`, and `· 2 updates waiting: omamac update` when some are.

It offers to reinstall a pick that is gone.

**`omamac doctor --all`** shows every check under its area, each with:

- a plain name;
- a line on what it is (`bash for omamac`: omamac's own scripts run in bash; your shell stays zsh);
- where it lives on your Mac (`See: ~/.zprofile`).

It ends with a link to [What it changes](what-it-changes.md).
