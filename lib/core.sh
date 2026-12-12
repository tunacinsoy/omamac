# shellcheck shell=bash
# The core tools every omamac Mac gets. Sourced after lib/paths.sh and lib/ui.sh.

# jq: herdr's key bindings need it.
CORE_FORMULAS=(starship neovim btop mise herdr eza bat zoxide fzf ripgrep fd lazygit tree-sitter-cli jq)

CORE_CASKS=(ghostty)
# The casks omamac installs, core or not, and the app each puts in Applications.
declare -gA CASK_APP=([ghostty]=Ghostty.app [docker-desktop]=Docker.app)

# Session caches for Homebrew's installed lists.
# - Casks are cached automatically on first read and cleared after any cask
#   install/reinstall/uninstall, eliminating O(N) `brew list --cask` calls.
# - Formulas use an explicit read-only snapshot (core_formula_snapshot_start /
#   core_formula_snapshot_clear) so read-only commands like doctor share one
#   `brew list --formula --full-name -1` across all checks without changing
#   step-level formula refreshes in install/update.
_CORE_CASKS_LOADED=0
declare -gA _CORE_CASKS=()
_CORE_FORMULAS_SNAPSHOT=0
declare -gA _CORE_FORMULAS_SHORT=() _CORE_FORMULAS_FULL=()

# core_cask_cache_clear: drop the cached cask list after any cask mutation.
core_cask_cache_clear() {
  _CORE_CASKS_LOADED=0
  _CORE_CASKS=()
}

# core_casks_load: populate _CORE_CASKS once per read phase.
core_casks_load() {
  [ "$_CORE_CASKS_LOADED" -eq 0 ] || return 0
  local list line
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --cask -1) || return
  _CORE_CASKS=()
  while IFS= read -r line; do
    [ -z "$line" ] || _CORE_CASKS[$line]=1
  done <<< "$list"
  _CORE_CASKS_LOADED=1
}

# core_casks_load_versions <assoc_name>: populate _CORE_CASKS and the named
# associative array (<cask> -> latest version) from a single
# `brew list --cask --versions` call.
core_casks_load_versions() {
  local -n _versions=$1
  local list name versions
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --cask --versions) || return
  _CORE_CASKS=()
  while read -r name versions; do
    # shellcheck disable=SC2004 # _versions is a nameref to an associative array
    [ -z "$name" ] || { _CORE_CASKS[$name]=1; _versions[$name]=${versions##* }; }
  done <<< "$list"
  _CORE_CASKS_LOADED=1
}

# core_formula_snapshot_load: capture every installed formula (short and full
# name) in one brew call for a read-only pass such as omamac doctor.
core_formula_snapshot_load() {
  local list line
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --formula --full-name -1) || return
  _CORE_FORMULAS_SHORT=()
  _CORE_FORMULAS_FULL=()
  while IFS= read -r line; do
    [ -z "$line" ] || { _CORE_FORMULAS_FULL[$line]=1; _CORE_FORMULAS_SHORT[${line##*/}]=1; }
  done <<< "$list"
  _CORE_FORMULAS_SNAPSHOT=1
}

# core_formula_snapshot_clear: exit read-only formula snapshot mode.
core_formula_snapshot_clear() {
  _CORE_FORMULAS_SNAPSHOT=0
  _CORE_FORMULAS_SHORT=()
  _CORE_FORMULAS_FULL=()
}

# core_where <installed|missing> <formula>…: the given formulas in that state,
# one per line, in the given order. One brew list for all of them: each call
# takes about a second. Returns non-zero if Homebrew can't list.
core_where() {
  local want=$1 list formula
  local -A have=()
  shift
  if [ "$_CORE_FORMULAS_SNAPSHOT" -eq 1 ]; then
    for formula in "$@"; do
      if [ -n "${_CORE_FORMULAS_SHORT[$formula]:-}" ]; then
        [ "$want" != installed ] || echo "$formula"
      else
        [ "$want" != missing ] || echo "$formula"
      fi
    done
    return 0
  fi
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --formula -1) || return
  while IFS= read -r formula; do
    [ -z "$formula" ] || have[$formula]=1
  done <<< "$list"
  for formula in "$@"; do
    if [ -n "${have[$formula]:-}" ]; then
      [ "$want" != installed ] || echo "$formula"
    else
      [ "$want" != missing ] || echo "$formula"
    fi
  done
}

# core_missing: the core formulas Homebrew doesn't have, one per line.
core_missing() { core_where missing "${CORE_FORMULAS[@]}"; }

# _core_cask_state <cask>: sets REPLY to brew, hand, or missing (using the cask
# cache, no subshell). Returns non-zero if Homebrew can't list.
_core_cask_state() {
  local cask=$1 app=$OMAMAC_APPLICATIONS/${CASK_APP[$1]}
  core_casks_load || return
  if [ ! -e "$app" ]; then REPLY=missing
  elif [ -n "${_CORE_CASKS[$cask]:-}" ]; then REPLY=brew
  else REPLY=hand; fi
}

# core_cask_state <cask>: brew (Homebrew has it and the app is there), hand
# (the app is in Applications but Homebrew doesn't know it) or missing (no app;
# Homebrew may still list the cask). Returns non-zero if Homebrew can't list.
core_cask_state() {
  _core_cask_state "$1" || return
  printf '%s\n' "$REPLY"
}

# core_cask_listed <cask>: succeeds when Homebrew lists the cask.
core_cask_listed() {
  if [ "$_CORE_CASKS_LOADED" -eq 1 ]; then
    [ -n "${_CORE_CASKS[$1]:-}" ]
  else
    "$OMAMAC_BREW_PREFIX/bin/brew" list --cask "$1" > /dev/null 2>&1
  fi
}

# core_install: one brew install for what is missing. A formula already there is left alone.
# A cask already in Applications by hand is used as it is.
core_install() {
  local list missing=() cask state
  # Not mapfile < <(…): that would hide a failed brew list and install nothing.
  list=$(core_missing) || return
  [ -z "$list" ] || mapfile -t missing <<< "$list"
  if [ "${#missing[@]}" -gt 0 ]; then
    ui_run "Installing $(util_join "${missing[@]}")" "$OMAMAC_BREW_PREFIX/bin/brew" install "${missing[@]}" || return
  fi
  # Its own step: a cask can ask macOS for permission, so it is shown alone.
  for cask in "${CORE_CASKS[@]}"; do
    _core_cask_state "$cask" || return
    state=$REPLY
    case $state in
      missing)
        # A plain install of a cask Homebrew lists does nothing; reinstall puts the app back.
        if core_cask_listed "$cask"; then
          ui_run "Reinstalling Ghostty" "$OMAMAC_BREW_PREFIX/bin/brew" reinstall --cask "$cask" || return
        else
          ui_run "Installing Ghostty" "$OMAMAC_BREW_PREFIX/bin/brew" install --cask "$cask" || return
        fi
        core_cask_cache_clear
        ;;
      hand) ui_info "Ghostty is already installed, not through Homebrew. omamac won't update it." ;;
    esac
  done
  ui_ok "Core tools are installed"
}
