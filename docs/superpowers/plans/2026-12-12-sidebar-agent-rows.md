# Sidebar Agent Rows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every agent in herdr's sidebar shows its name, its Ctrl g p c note and its title, each on its own line.

**Architecture:** One `[ui.sidebar.agents] rows` layout in omamac's herdr template replaces the Claude/Copilot-only `rows_by_agent` overrides. omamac rewrites the file on every update, so no migration is needed.

**Tech Stack:** TOML template, bash, bats.

**Spec:** `docs/superpowers/specs/2026-12-12-sidebar-agent-rows-design.md`

## Global Constraints

- Layout, exactly: `rows = [["state_icon", "workspace", "tab"], ["agent"], ["pane"], ["terminal_title_stripped"]]`
- No `rows_by_agent` table remains.
- Nothing is appended to an existing line: the sidebar is narrow.

## Review Focus

- An agent with no note and no title (agy today) shows two lines (state, agent) and no blank lines. herdr hides empty rows; check this in a live sidebar.
- `herdr config check` accepts the rendered file (herdr 0.9.5).

---

### Task 1: One sidebar layout for all agents

**Files:**
- Modify: `config/herdr.toml` (the `[ui.sidebar.agents.rows_by_agent]` block and its comment)
- Modify: `docs/herdr.md` (one line under "Keys" or a short "Sidebar" note)
- Test: `test/herdr.bats`

**Interfaces:** none. The template is rendered by the existing `herdr_render`.

- [ ] **Step 1: Write the failing test** in `test/herdr.bats`

```bash
@test "every agent's sidebar entry shows its name, note and title, one per line" {
  rendered
  grep -qxF 'rows = [["state_icon", "workspace", "tab"], ["agent"], ["pane"], ["terminal_title_stripped"]]' "$BATS_TEST_TMPDIR/rendered.toml"
  grep -B3 '^rows = ' "$BATS_TEST_TMPDIR/rendered.toml" | grep -qx '\[ui.sidebar.agents\]'
  run ! grep -q 'rows_by_agent' "$BATS_TEST_TMPDIR/rendered.toml"
}
```

- [ ] **Step 2: Run it, expect FAIL**

Run: `bats -f "every agent's sidebar" test/herdr.bats`. Expected: 1 test, 1 failure.

- [ ] **Step 3: Edit `config/herdr.toml`**

Replace the `rows_by_agent` table and its comment with a `[ui.sidebar.agents]` table holding the exact `rows` line. Rewrite the comment so it says: each agent shows its state, workspace and tab, then its name (agy, claude, codex: the vendor), then the note set with Ctrl g p c (the pane's name), then its terminal title. herdr hides empty rows. Each piece has its own line because the sidebar is narrow.

- [ ] **Step 4: Run the test and the file's other tests, expect PASS**

Run: `bats test/herdr.bats`. Expected: all pass.

- [ ] **Step 5: Check the config with herdr**

Run: `herdr config check --help` to find the flag for a given file. Then check the rendered file (`HERDR_CONFIG_PATH=<rendered> herdr config check` if there's no flag). Expected: no errors.

- [ ] **Step 6: Docs**

Add to `docs/herdr.md`: "The sidebar shows each agent's name, the note you set with Ctrl g p c, and its title, each on its own line."

- [ ] **Step 7: Lint and commit**

Run CI's shellcheck on `test/herdr.bats` if CI lints bats (see `.github/workflows`). Then:

```bash
git add config/herdr.toml docs/herdr.md test/herdr.bats
git commit -m "fix: every agent's sidebar entry shows its name and note (#73)"
```
