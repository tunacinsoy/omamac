# Sidebar shows every agent's name and note (issue #73)

## Intent

The note set with Ctrl g p c shows under Claude and Copilot agents in herdr's
sidebar, but not under Antigravity CLI (`agy`), Codex or opencode. The user runs
several agents from different vendors side by side and wants each sidebar entry
to say which agent it is (the agent name shows the vendor) and what it's for (the note).

## Cause

`config/herdr.toml` sets the note layout only in `[ui.sidebar.agents.rows_by_agent]`
for `claude` and `copilot`. Every other agent falls back to herdr's default `rows`,
which have no `pane` (note) row.

## Goals

- Every agent, including ones omamac adds later, shows its name and note.
- Each piece sits on its own line: the sidebar is narrow and can't be widened,
  so nothing is added to the end of an existing line.

## Non-goals

- The model inside an agent (Opus vs Sonnet). The vendor is enough; the model
  shows inside the agent. No per-agent hooks and no `$model` token.

## Approaches

1. **One default layout for all agents, with an agent-name line (chosen).**
   Set `[ui.sidebar.agents] rows` and drop both `rows_by_agent` overrides.
   This covers every agent, now and later. Each entry is one line taller.
2. Same, without the agent-name line. Rejected: the user loses which vendor runs where.
3. Add `agy` to `rows_by_agent`. Rejected: Codex, opencode and future agents
   stay broken.

## Design

```toml
[ui.sidebar.agents]
rows = [["state_icon", "workspace", "tab"], ["agent"], ["pane"], ["terminal_title_stripped"]]
```

What the sidebar shows:

```
◐ omamac · t7
claude                  ← agent name
fix sidebar notes       ← Ctrl g p c note
Brainstorming #73       ← terminal title, only if the agent sets one
```

herdr hides empty lines, so an agent with no note or no title doesn't leave a gap.

- Rewrite the comment above the sidebar section to describe the new layout
  for all agents. Drop the Claude/Copilot-only wording.
- `docs/herdr.md`: one line saying the sidebar shows each agent's name, its
  Ctrl g p c note, and its title.
- The file is rewritten on every update (omamac owns it), so existing installs
  pick this up on `omamac update` with no migration step.

## Left to the builder

- Check the new config with `herdr config check`. Look at it in a live sidebar
  with an `agy` pane and a `claude` pane.
- Whether `agent` shows `agy` or a longer display name is up to herdr. Either is fine.
- Add a bats check that the rendered herdr file has the `rows` line and no
  `rows_by_agent`, if an existing test file fits.
