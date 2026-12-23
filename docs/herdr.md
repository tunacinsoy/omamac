# herdr

herdr is the multiplexer: panes, tabs and sessions inside Ghostty.

[← Back to the README](../README.md)

## Starting it

Ghostty starts it for you; or run `herdr`. herdr's first-run screen is skipped.

## Quitting Ghostty and shutting down

| | What comes back |
| --- | --- |
| You quit Ghostty | Everything, still running: herdr goes on in the background |
| You shut down or restart the Mac | Your workspaces, tabs, panes and folders, and each coding agent's conversation |

After a restart, open Ghostty. herdr puts your panes back and runs each agent's own resume command in its pane, such as `claude --resume <id>`. An agent that was in the middle of something may need a "continue". Other programs, such as a dev server or neovim, don't start again; their pane is a shell in the same folder.

omamac sets this up for the coding agents you picked, with herdr's integration for each ([what that adds](what-it-changes.md#herdr)). A conversation counts from the first time its agent starts with the integration there, so after the update that brings it, restart the agents you have open.

**If quitting Ghostty loses everything,** macOS isn't letting Ghostty run in the background. Open System Settings → General → Login Items & Extensions, go to the **Background App Activity** tab and turn Ghostty on. It's on by default; turning it off there is what makes macOS stop herdr. It doesn't matter for a shutdown: your conversations reopen either way.

What was on the screen isn't kept, because herdr would save it to a file, passwords and tokens included. To keep it anyway you need [your own herdr config](#omamac-handles-herdrs-settings), with `pane_history = true` under `[experimental]`.

## Keys

| Keys | Does |
| --- | --- |
| Ctrl g | the prefix, then one of the keys below |
| Ctrl g, `p` | pane |
| Ctrl g, `t` | tab |
| Ctrl g, `r` | resize |
| Ctrl g, `m` | move |
| Ctrl g, `o` | session |
| Ctrl g, `s` | scroll |
| Alt h/j/k/l | move between panes |
| Alt n | open a new pane |

## Sidebar

Each agent in the sidebar shows its name (agy, claude, codex), the note you set with Ctrl g p c, and its title, each on its own line.

## The done sound and Antigravity's subagents

herdr plays its done sound when an agent finishes. While Antigravity CLI (agy) waits for its subagents or background tasks, it counts as working, so the sound plays once, when all of them are done, not each time one reports back. A question or permission prompt from agy still plays herdr's sound for input at once.

omamac writes this in `~/.config/herdr/agent-detection/agy.toml`: herdr's own rules for agy, plus one more. It's written again on every update, from the rules herdr last fetched, so herdr's own changes still reach agy. If you write that file yourself, omamac keeps yours.

## omamac handles herdr's settings

- omamac writes `~/.config/omamac/herdr.toml` again on every update and every theme switch, so herdr always follows omamac's theme and key bindings.
- Changes made in herdr's own settings screen (Ctrl g `,`), or by hand to that file, don't last.
- To use your own herdr config instead, write `~/.config/herdr/config.toml`. omamac never touches it, but then omamac's themes and key bindings don't reach herdr, and `omamac doctor` says so.
