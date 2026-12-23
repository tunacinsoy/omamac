# shellcheck shell=bash
# herdr's config. Sourced after lib/paths.sh and lib/ui.sh, before lib/apply.sh.
# lib/theme.sh writes the file (theme_apply).
# The file is omamac's: each run writes it again, so herdr always follows
# omamac's theme and keys, even after a change in herdr's settings screen.

# herdr_render <out>: the template with the helper's absolute path and the theme filled in.
# Needs lib/theme.sh and CHOICES[theme].
herdr_render() {
  local s
  s=$(<"$OMAMAC_CHECKOUT/config/herdr.toml")
  s=${s//@OMAMAC_HERDR_THEME@/"$(theme_herdr_name "${CHOICES[theme]}")"}
  # Not sed: a path may hold & or /. The quoted replacement keeps bash 5.2 from reading & too.
  printf '%s\n' "${s//@OMAMAC_HELPER@/"$OMAMAC_HERDR_HELPER"}" > "$1"
}

# herdr_user_config: herdr reads the user's own config, not omamac's.
# A file holding only "onboarding = false" is one herdr wrote itself, not the user's.
herdr_user_config() {
  local f=$OMAMAC_HERDR_USER_FILE
  [ -L "$f" ] || { [ -e "$f" ] && [ "$(<"$f")" != 'onboarding = false' ]; } ||
    { [ -n "${HERDR_CONFIG_PATH+set}" ] && [ "$HERDR_CONFIG_PATH" != "$OMAMAC_HERDR_FILE" ]; }
}

# herdr_reload: tell a running herdr server to read its config again. A no-op
# when herdr isn't installed or no server runs; any output goes to the log.
# Homebrew's herdr by its path: install may run before PATH has it.
herdr_reload() {
  local herdr=$OMAMAC_BREW_PREFIX/bin/herdr
  [ -x "$herdr" ] || return 0
  "$herdr" server reload-config >> "$OMAMAC_LOG" 2>&1 || true
  "$herdr" server reload-agent-manifests >> "$OMAMAC_LOG" 2>&1 || true
}

# The first line of omamac's agy override: a file without it is the user's own.
HERDR_AGY_MARK='# Written by omamac on every update: herdr'"'"'s agy rules, plus subagents_running.'

# herdr_agy_write: herdr's agy rules plus one more, at herdr's local override
# path. herdr reads agy's state from its screen. While subagents run, agy's
# main agent waits at its prompt and the footer ends "· 1 task(s) ·
# /tasks"; herdr's own rules call that done and play the done sound, once for
# each subagent that reports back. The extra rule keeps agy working while the
# footer counts tasks, so the sound plays once, when all of them are finished.
# A local override replaces all of herdr's agy rules, so the file starts from
# herdr's latest copy, which herdr fetches when it runs: with none yet, it
# waits for the next run. A file the user wrote there is kept.
herdr_agy_write() {
  local f=$OMAMAC_HERDR_AGY_FILE remote=$OMAMAC_HERDR_AGY_REMOTE tmp line=''
  [ -r "$remote" ] || return 0
  if [ -e "$f" ] || [ -L "$f" ]; then
    [ ! -L "$f" ] && [ -r "$f" ] && IFS= read -r line < "$f" || true
    [ "$line" = "$HERDR_AGY_MARK" ] || return 0
  fi
  mkdir -p "${f%/*}"
  tmp=$(mktemp "$f.XXXXXX")
  {
    printf '%s\n\n' "$HERDR_AGY_MARK"
    cat "$remote"
    printf '%s\n' '' \
      '# omamac: subagents or background tasks still run while agy waits at its' \
      "# prompt; the footer counts them (\"· 1 task(s)\"). A blocked prompt still wins." \
      '[[rules]]' \
      'id = "subagents_running"' \
      'state = "working"' \
      'priority = 105' \
      'region = "bottom_non_empty_lines(2)"' \
      "regex = ['·\\s*\\d+\\s+tasks?\\b']"
  } > "$tmp" || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$f"
}

# herdr's integrations. After a restart herdr brings back its panes as empty
# shells; it reopens an agent's conversation (claude --resume <id>) only when
# its integration told it which one ran there. herdr writes the integration
# into the agent's own folder: a script, and a hook in the agent's settings.
# herdr keeps what else is there, and its uninstall takes the hook out again.

# herdr's name for each coding agent.
declare -gA HERDR_AGENT=([claude-code]=claude [codex]=codex [copilot-cli]=copilot
  [antigravity-cli]=antigravity-cli [opencode]=opencode)

# herdr_agent_dir <id>: sets REPLY to the agent's own settings folder.
herdr_agent_dir() {
  case $1 in
    claude-code) REPLY=${CLAUDE_CONFIG_DIR:-$HOME/.claude} ;;
    codex) REPLY=${CODEX_HOME:-$HOME/.codex} ;;
    copilot-cli) REPLY=$HOME/.copilot ;;
    antigravity-cli) REPLY=$HOME/.gemini/config ;;
    opencode) REPLY=$HOME/.config/opencode ;;
  esac
}

# herdr_agents_install [<id>…]: herdr's integration for those coding agents,
# or the picked ones. A second run changes nothing. herdr refuses while the
# agent's folder is missing, as it is until the agent first runs, so it's made
# here. One that fails (settings.json with a typo) doesn't stop the run.
herdr_agents_install() {
  local herdr=$OMAMAC_BREW_PREFIX/bin/herdr id ids=("$@")
  [ -x "$herdr" ] || return 0
  [ "$#" -gt 0 ] || read -ra ids <<< "${CHOICES[coding_agents]:-}"
  for id in ${ids[@]+"${ids[@]}"}; do
    [ -n "${HERDR_AGENT[$id]:-}" ] || continue
    herdr_agent_dir "$id"
    if ! { mkdir -p "$REPLY" && "$herdr" integration install "${HERDR_AGENT[$id]}"; } >> "$OMAMAC_LOG" 2>&1; then
      ui_info "herdr can't reopen $(question_label coding_agents "$id") after a restart yet: its settings in ${REPLY/#"$HOME"/\~} couldn't be changed. The log says why."
    fi
  done
}

# herdr_agent_remove <id>: take herdr's integration for that agent out again.
# doctor calls it with no log started.
herdr_agent_remove() {
  local herdr=$OMAMAC_BREW_PREFIX/bin/herdr
  [ -x "$herdr" ] && [ -n "${HERDR_AGENT[$1]:-}" ] || return 0
  "$herdr" integration uninstall "${HERDR_AGENT[$1]}" >> "${OMAMAC_LOG:-/dev/null}" 2>&1 || true
}

# herdr_agents_stale <id>…: those whose integration is missing or older than
# herdr needs, one per line. Returns non-zero when herdr can't say.
herdr_agents_stale() {
  local out id
  out=$("$OMAMAC_BREW_PREFIX/bin/herdr" integration status 2> /dev/null) || return
  for id in "$@"; do
    [[ $'\n'$out == *$'\n'"${HERDR_AGENT[$id]}: current"* ]] || echo "$id"
  done
}
