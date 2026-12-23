load helpers/common

bats_require_minimum_version 1.5.0

TEMPLATE="$BATS_TEST_DIRNAME/../config/herdr.toml"

setup() {
  setup_sandbox
  export OMAMAC_LOG="$BATS_TEST_TMPDIR/omamac.log"
  FILE="$HOME/.config/omamac/herdr.toml"
  # A test points this at a copy of the checkout to change the template.
  CHECKOUT=$REPO_ROOT
}

# in_lib <code>: run bash 5 code with herdr's config steps loaded.
in_lib() {
  run "$BASH5" -c "set -Eeuo pipefail
    OMAMAC_CHECKOUT='$CHECKOUT'
    source '$REPO_ROOT/lib/paths.sh'
    source '$REPO_ROOT/lib/ui.sh'
    source '$REPO_ROOT/lib/questions.sh'
    source '$REPO_ROOT/lib/choices.sh'
    source '$REPO_ROOT/lib/herdr.sh'
    source '$REPO_ROOT/lib/ghostty.sh'
    source '$REPO_ROOT/lib/neovim.sh'
    source '$REPO_ROOT/lib/theme.sh'
    source '$REPO_ROOT/lib/vscode.sh'
    source '$REPO_ROOT/lib/clis.sh'
    source '$REPO_ROOT/lib/apply.sh'
    CHOICES[theme]=tokyo-night
    $1"
}

# says <line>: the output closes with the theme step's line; the herdr ℹ line
# is there only when the user's own config is kept.
says() {
  [[ "$output" == *"✓ Theme: "* ]]
  if [[ "$1" == ℹ* ]]; then
    [[ "$output" == *"$1"* ]]
  else
    [[ "$output" != *"Your own herdr config is kept."* ]]
  fi
}

@test "the template's commands all name the helper" {
  [ "$(grep -c '^command = "@OMAMAC_HELPER@ ' "$TEMPLATE")" -eq 11 ]
  grep -qx 'name = "@OMAMAC_HERDR_THEME@"' "$TEMPLATE"
  run ! grep -niE 'omawsl|zellij' "$TEMPLATE"
}

@test "the template sets onboarding = false before any table" {
  [ "$(grep -vE '^[[:space:]]*(#|$)' "$TEMPLATE" | head -n 1)" = "onboarding = false" ]
}

@test "each Ctrl g mode letter opens its popup" {
  local pair
  in_lib "herdr_render '$BATS_TEST_TMPDIR/rendered.toml'"
  [ "$status" -eq 0 ]
  for pair in p:pane t:tab r:resize m:move o:session; do
    grep -A2 "^key = \"prefix+${pair%%:*}\"" "$BATS_TEST_TMPDIR/rendered.toml" | grep -qF "omamac-herdr-mode ${pair#*:}\""
  done
}

# rendered: omamac's file as omamac would write it now, at $BATS_TEST_TMPDIR/rendered.toml.
# It replaces $output, so check the output first.
rendered() { in_lib "herdr_render '$BATS_TEST_TMPDIR/rendered.toml'"; [ "$status" -eq 0 ]; }

@test "fresh: writes the file" {
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "✓ Theme: "
  rendered
  cmp "$FILE" "$BATS_TEST_TMPDIR/rendered.toml"
  grep -qF "command = \"$HOME/.local/share/omamac/bin/omamac-herdr-mode pane\"" "$FILE"
  run ! grep -q '@OMAMAC_HELPER@' "$FILE"
}

@test "a helper path with & or / is written as is" {
  export HOME="$BATS_TEST_TMPDIR/a&b"
  mkdir -p "$HOME"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  grep -qF "command = \"$HOME/.local/share/omamac/bin/omamac-herdr-mode pane\"" "$HOME/.config/omamac/herdr.toml"
}

@test "a second run leaves the file alone" {
  in_lib theme_apply
  before=$(stat -f %m "$FILE")
  sleep 1.1
  in_lib theme_apply
  [ "$status" -eq 0 ]
  [ "$(stat -f %m "$FILE")" = "$before" ]
  [ -z "$(find "$HOME/.config/omamac" -name 'herdr.toml.*')" ]
}

@test "a new template replaces omamac's unchanged file" {
  in_lib theme_apply
  CHECKOUT="$BATS_TEST_TMPDIR/checkout"
  mkdir -p "$CHECKOUT"
  cp -R "$REPO_ROOT/themes" "$REPO_ROOT/config" "$CHECKOUT/"
  { cat "$TEMPLATE"; echo '# a new line'; } > "$CHECKOUT/config/herdr.toml"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  grep -qx '# a new line' "$FILE"
}

@test "changed in herdr: the next run writes omamac's file again" {
  in_lib theme_apply
  awk '{ print } /^\[ui\]$/ { print "sound = false" }' "$FILE" > "$FILE.new"
  mv "$FILE.new" "$FILE"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "✓ Theme: "
  rendered
  cmp "$FILE" "$BATS_TEST_TMPDIR/rendered.toml"
}

@test "the user's own config: ℹ and never written" {
  mkdir -p "$HOME/.config/herdr"
  echo 'mine' > "$HOME/.config/herdr/config.toml"
  before="$(shasum < "$HOME/.config/herdr/config.toml") $(stat -f %m "$HOME/.config/herdr/config.toml")"
  sleep 1.1
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "ℹ Your own herdr config is kept."
  # The theme line doesn't name herdr.
  [[ "$output" == *"✓ Theme: Tokyo Night, in Ghostty, btop, the prompt and neovim"* ]]
  [ "$(shasum < "$HOME/.config/herdr/config.toml") $(stat -f %m "$HOME/.config/herdr/config.toml")" = "$before" ]
  # omamac's file is still kept up to date.
  rendered
  cmp "$FILE" "$BATS_TEST_TMPDIR/rendered.toml"
}

@test "the user's own config and omamac's file changed: omamac's rewritten, only ℹ kept" {
  in_lib theme_apply
  echo '# changed' >> "$FILE"
  mkdir -p "$HOME/.config/herdr"
  echo 'mine' > "$HOME/.config/herdr/config.toml"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "ℹ Your own herdr config is kept."
  run ! grep -qx '# changed' "$FILE"
}

@test "herdr's own onboarding file is not the user's" {
  mkdir -p "$HOME/.config/herdr"
  printf 'onboarding = false\n' > "$HOME/.config/herdr/config.toml"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "✓ Theme: "
  [ "$(<"$HOME/.config/herdr/config.toml")" = 'onboarding = false' ]
}

@test "the user's own HERDR_CONFIG_PATH: ℹ" {
  export HERDR_CONFIG_PATH="$HOME/mine.toml"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "ℹ Your own herdr config is kept."
  [ ! -e "$HOME/mine.toml" ]
}

@test "omamac's own HERDR_CONFIG_PATH counts as omamac's" {
  export HERDR_CONFIG_PATH="$HOME/.config/omamac/herdr.toml"
  in_lib theme_apply
  [ "$status" -eq 0 ]
  says "✓ Theme: "
}

@test "herdr config check accepts the rendered file" {
  command -v herdr >/dev/null || skip "herdr is not installed"
  in_lib "herdr_render '$BATS_TEST_TMPDIR/rendered.toml'"
  [ "$status" -eq 0 ]
  HERDR_CONFIG_PATH="$BATS_TEST_TMPDIR/rendered.toml" run herdr config check
  [ "$status" -eq 0 ]
  [[ "$output" == "config: ok"* ]]
}

@test "no key spelling herdr's client rejects" {
  # "alt+plus" passes `herdr config check` but the client rewrites it to
  # "alt++" and disables it; "+" can't be bound at all.
  [ -z "$(grep -vE '^[[:space:]]*#' "$TEMPLATE" | grep -E '"[^"]*\+plus"|"[^"]*\+\+"' || true)" ]
}

@test "every agent's sidebar entry shows its name, note and title, one per line" {
  rendered
  grep -qxF 'rows = [["state_icon", "workspace", "tab"], ["agent"], ["pane"], ["terminal_title_stripped"]]' "$BATS_TEST_TMPDIR/rendered.toml"
  grep -B3 '^rows = ' "$BATS_TEST_TMPDIR/rendered.toml" | grep -qx '\[ui.sidebar.agents\]'
  run ! grep -q 'rows_by_agent' "$BATS_TEST_TMPDIR/rendered.toml"
}

# agy_cache: a stand-in for the agy rules herdr fetched.
agy_cache() {
  REMOTE="$HOME/.local/state/herdr/agent-detection/remote/agy.toml"
  AGY="$HOME/.config/herdr/agent-detection/agy.toml"
  mkdir -p "${REMOTE%/*}"
  printf '%s\n' 'id = "agy"' 'version = "2026.10.05.1"' 'min_engine_version = 1' \
    'updated_at = "2026-10-05T00:00:00Z"' '' '[[rules]]' 'id = "permission_prompt"' \
    'state = "blocked"' 'priority = 300' 'region = "bottom_non_empty_lines(2)"' \
    'visible_blocker = true' 'contains = ["navigate", "tab amend"]' > "$REMOTE"
}

@test "agy: herdr's rules plus subagents_running, which keeps agy working" {
  agy_cache
  in_lib herdr_agy_write
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$AGY")" = "# Written by omamac on every update: herdr's agy rules, plus subagents_running." ]
  grep -qx 'id = "permission_prompt"' "$AGY"
  grep -A5 '^id = "subagents_running"' "$AGY" | grep -qx 'state = "working"'
  grep -qxF "regex = ['·\\s*\\d+\\s+tasks?\\b']" "$AGY"
}

@test "agy: herdr reads the rule: a footer counting tasks is working, without one idle" {
  command -v herdr >/dev/null || skip "herdr is not installed"
  agy_cache
  in_lib herdr_agy_write
  [ "$status" -eq 0 ]
  printf '%s\n' '  Waiting for the remaining subagents.' '' '────────' '>' '────────' '? for shortcuts     auto · Gemini Neon · high · 1 task(s) · /tasks' > "$BATS_TEST_TMPDIR/waiting.txt"
  printf '%s\n' '  Done.' '' '────────' '>' '────────' '? for shortcuts     auto · Gemini Neon · high' > "$BATS_TEST_TMPDIR/idle.txt"
  run herdr agent explain --file "$BATS_TEST_TMPDIR/waiting.txt" --agent agy
  [[ "$output" == *"state: working"* && "$output" == *"rule: subagents_running"* ]]
  run herdr agent explain --file "$BATS_TEST_TMPDIR/idle.txt" --agent agy
  [[ "$output" == *"state: idle"* ]]
}

@test "agy: no file until herdr has fetched its rules" {
  in_lib herdr_agy_write
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.config/herdr/agent-detection/agy.toml" ]
}

@test "agy: the user's own override is kept" {
  agy_cache
  mkdir -p "${AGY%/*}"
  echo 'id = "agy" # mine' > "$AGY"
  in_lib herdr_agy_write
  [ "$status" -eq 0 ]
  [ "$(<"$AGY")" = 'id = "agy" # mine' ]
}

@test "agy: omamac's earlier file follows herdr's newer rules" {
  agy_cache
  in_lib herdr_agy_write
  sed -i.bak 's/2026.10.05.1/2027.01.01.1/' "$REMOTE"
  in_lib herdr_agy_write
  [ "$status" -eq 0 ]
  grep -qx 'version = "2027.01.01.1"' "$AGY"
  [ "$(grep -c '^id = "subagents_running"' "$AGY")" -eq 1 ]
}

# herdr's integrations: what lets herdr reopen an agent's conversation after a restart (#97).

@test "integrations: one per picked coding agent, its folder made first" {
  fake_herdr
  in_lib 'CHOICES[coding_agents]="claude-code codex copilot-cli antigravity-cli opencode"; herdr_agents_install'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(grep '^herdr integration install' "$STUB_LOG")" = "herdr integration install claude
herdr integration install codex
herdr integration install copilot
herdr integration install antigravity-cli
herdr integration install opencode" ]
  [ -e "$HOME/.claude/hooks/herdr-agent-state.sh" ]
  [ -e "$HOME/.gemini/config/hooks/herdr-agent-state.sh" ]
}

@test "integrations: no agent picked, or no herdr: nothing happens" {
  fake_herdr
  in_lib 'CHOICES[coding_agents]=""; herdr_agents_install'
  [ "$status" -eq 0 ]
  run ! grep -q '^herdr' "$STUB_LOG"
  rm "$OMAMAC_TEST_BREW_PREFIX/bin/herdr"
  in_lib 'CHOICES[coding_agents]=claude-code; herdr_agents_install'
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude" ]
}

@test "integrations: they follow CLAUDE_CONFIG_DIR and CODEX_HOME" {
  fake_herdr
  export CLAUDE_CONFIG_DIR="$HOME/my claude" CODEX_HOME="$HOME/my-codex"
  in_lib 'CHOICES[coding_agents]="claude-code codex"; herdr_agents_install'
  [ "$status" -eq 0 ]
  [ -e "$HOME/my claude/hooks/herdr-agent-state.sh" ]
  [ -e "$HOME/my-codex/herdr-agent-state.sh" ]
  [ ! -e "$HOME/.claude" ]
}

@test "integrations: one that fails is named, and the rest still go in" {
  fake_herdr
  export T_HERDR_FAIL=claude
  in_lib 'CHOICES[coding_agents]="claude-code opencode"; herdr_agents_install'
  [ "$status" -eq 0 ]
  [[ "$output" == *"herdr can't reopen Claude Code CLI after a restart yet"* ]]
  [ -e "$HOME/.config/opencode/plugins/herdr-agent-state.js" ]
  grep -q "isn't valid JSON" "$OMAMAC_LOG"
}

@test "integrations: removing one agent's leaves the others" {
  fake_herdr
  in_lib 'CHOICES[coding_agents]="claude-code opencode"; herdr_agents_install; herdr_agent_remove opencode'
  [ "$status" -eq 0 ]
  [ -e "$HOME/.claude/hooks/herdr-agent-state.sh" ]
  [ ! -e "$HOME/.config/opencode/plugins/herdr-agent-state.js" ]
}
