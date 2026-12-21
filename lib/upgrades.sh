# shellcheck shell=bash
# What omamac update could upgrade, and the list the user picks from. Nothing
# upgrades unless it is ticked: a new release can be a bad one, so each
# upgrade is the user's own choice. Sourced after lib/paths.sh and lib/ui.sh.

# The rows, in display order: keys f:<formula>, c:<CLI cask>, a:<app cask>,
# l:<mise tool>.
# shellcheck disable=SC2034 # read by update.sh and upgrades_pick
UPGRADE_ROWS=()
# shellcheck disable=SC2034
declare -gA UPGRADE_LABEL=() UPGRADE_CURRENT=() UPGRADE_LATEST=()
# The groups whose lookup failed this run, so each is noted once.
declare -gA _UPGRADES_NOTED=()
# How many of the named items are current (or were never checked as outdated).
UPGRADE_UP_TO_DATE=0

# _upgrades_version <version>: sets REPLY to the display version, without
# Homebrew's ",<build>" (casks) and "_<revision>" (formulas).
_upgrades_version() {
  local v=${1%%,*}
  [[ ! $v =~ ^(.+)_[0-9]+$ ]] || v=${BASH_REMATCH[1]}
  REPLY=$v
}

# _upgrades_add <key> <current> <latest>: one row, unless the versions match.
# Returns 1 when no row was added.
_upgrades_add() {
  local key=$1 current latest
  _upgrades_version "$2"; current=$REPLY
  _upgrades_version "$3"; latest=$REPLY
  [ -n "$latest" ] && [ "$current" != "$latest" ] || return 1
  [ -z "${UPGRADE_LATEST[$key]:-}" ] || return 1
  UPGRADE_ROWS+=("$key")
  UPGRADE_LABEL[$key]=${key#*:}
  UPGRADE_LABEL[$key]=${UPGRADE_LABEL[$key]##*/}
  UPGRADE_CURRENT[$key]=$current
  UPGRADE_LATEST[$key]=$latest
}

# _upgrades_brew <what> <prefix:name>… [-- <brew flags>…]: one brew outdated
# lookup for the named items. <what> names the group in the note when it fails.
# Each item is "<key prefix>:<name>"; brew's answer is matched by short name.
_upgrades_brew() {
  local what=$1 item out name current latest found=0
  local -A key_of=()
  local names=() flags=()
  shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    item=$1; shift
    names+=("${item#*:}")
    key_of[${item##*/}]=$item
    key_of[${item#*:}]=$item
  done
  [ "$#" -eq 0 ] || { shift; flags=("$@"); }
  [ "${#names[@]}" -gt 0 ] || return 0
  # brew outdated exits 1 when any named item is outdated, so its status says
  # nothing; the JSON's shape decides whether the lookup worked.
  out=$(HOMEBREW_NO_AUTO_UPDATE=1 "$OMAMAC_BREW_PREFIX/bin/brew" outdated --json=v2 "${flags[@]}" "${names[@]}" 2>>"${OMAMAC_LOG:-/dev/null}" < /dev/null) || true
  # jq reads no input as success, so an empty answer is a failure too.
  if [ -z "$out" ] || ! out=$(jq -r 'if has("formulae") then . else error end
      | (.formulae[] | select(.pinned | not)), .casks[]
      | "\(.name)\t\(.installed_versions[-1] // "")\t\(.current_version // "")"' <<< "$out" 2>/dev/null); then
    [ -n "${_UPGRADES_NOTED[$what]:-}" ] || ui_info "Couldn't check your $what for updates."
    _UPGRADES_NOTED[$what]=1
    return 0
  fi
  # Rows in the order they were named. A pinned formula is left out of the
  # JSON above, so it counts as current.
  local -A seen=()
  while IFS=$'\t' read -r name current latest; do
    [ -n "$name" ] || continue
    item=${key_of[$name]:-${key_of[${name##*/}]:-}}
    [ -n "$item" ] || continue
    seen[$item]=$current$'\t'$latest
  done <<< "$out"
  for name in "${names[@]}"; do
    item=${key_of[$name]}
    [ -n "${seen[$item]:-}" ] || continue
    ! _upgrades_add "$item" "${seen[$item]%%$'\t'*}" "${seen[$item]#*$'\t'}" || found=$((found + 1))
  done
  UPGRADE_UP_TO_DATE=$((UPGRADE_UP_TO_DATE + ${#names[@]} - found))
}

# _upgrades_mise <tool>…: one mise outdated lookup, from HOME so no project
# config is read; rows for the named tools only.
_upgrades_mise() {
  local out name current latest found=0
  local -A named=()
  [ "$#" -gt 0 ] || return 0
  for name in "$@"; do named[$name]=1; done
  # An object by tool name; a list in older mise versions.
  if ! out=$(cd "$HOME" && "$OMAMAC_BREW_PREFIX/bin/mise" outdated --json 2>>"${OMAMAC_LOG:-/dev/null}" < /dev/null) ||
    [ -z "$out" ] || ! out=$(jq -r 'if type == "object" then to_entries | map(.value + {key}) elif type == "array" then . else error end
      | .[] | "\(.name // .key)\t\(.current // "")\t\(.latest // "")"' <<< "$out" 2>/dev/null); then
    ui_info "Couldn't check your languages for updates."
    return 0
  fi
  while IFS=$'\t' read -r name current latest; do
    [ -n "$name" ] && [ -n "${named[$name]:-}" ] || continue
    ! _upgrades_add "l:$name" "$current" "$latest" || found=$((found + 1))
  done <<< "$out"
  UPGRADE_UP_TO_DATE=$((UPGRADE_UP_TO_DATE + $# - found))
}

# upgrades_find <formulas…> -- <CLI casks…> -- <app casks…> -- <mise tools…>:
# fill UPGRADE_ROWS and the rest with what is outdated. CLI casks are looked up
# with --greedy (they would be skipped without it); apps without it, as they update themselves and --greedy would call them
# outdated forever. A lookup that fails gives a note, no rows. Never fails.
upgrades_find() {
  local group=0 arg formulas=() clis=() apps=() langs=()
  for arg in "$@"; do
    if [ "$arg" = -- ]; then group=$((group + 1)); continue; fi
    case $group in
      0) formulas+=("f:$arg") ;;
      1) clis+=("c:$arg") ;;
      2) apps+=("a:$arg") ;;
      *) langs+=("$arg") ;;
    esac
  done
  UPGRADE_ROWS=() UPGRADE_LABEL=() UPGRADE_CURRENT=() UPGRADE_LATEST=() UPGRADE_UP_TO_DATE=0
  _UPGRADES_NOTED=()
  # Three lookups: with neither --formula nor --cask, Homebrew reads a name
  # that is both (azure-cli) as the formula, even when only the cask is in.
  _upgrades_brew tools ${formulas[@]+"${formulas[@]}"} -- --formula
  _upgrades_brew tools ${clis[@]+"${clis[@]}"} -- --cask --greedy
  _upgrades_brew apps ${apps[@]+"${apps[@]}"} -- --cask
  _upgrades_mise ${langs[@]+"${langs[@]}"}
  # Display order: formulas, CLI casks, apps, languages.
  local sorted=() p key
  for p in f c a l; do
    for key in ${UPGRADE_ROWS[@]+"${UPGRADE_ROWS[@]}"}; do [ "${key%%:*}" != "$p" ] || sorted+=("$key"); done
  done
  UPGRADE_ROWS=(${sorted[@]+"${sorted[@]}"})
  return 0
}

# upgrades_label_set <key> <label>: the name shown for a row, when it isn't
# the formula's or cask's own.
upgrades_label_set() {
  [ -z "${UPGRADE_LATEST[$1]:-}" ] || UPGRADE_LABEL[$1]=$2
}

# The keys the user ticked, the labels of the rows left as they are, and, with
# no terminal to ask on, the labels of every outdated row.
declare -gA UPGRADE_PICKED=()
UPGRADE_LEFT=() UPGRADE_WAITING=()

# _upgrades_join <item>…: the items, comma-separated.
_upgrades_join() { local IFS=,; local s="$*"; printf '%s\n' "${s//,/, }"; }

# upgrades_pick: one list of the outdated rows, nothing ticked, read from the
# terminal; fills UPGRADE_PICKED and UPGRADE_LEFT. No rows: no list. Esc or
# Ctrl-C stops the run (lib/ask.sh), before anything is upgraded.
upgrades_pick() {
  local key width=0 header='Pick what to update:' out status=0 options=()
  UPGRADE_PICKED=() UPGRADE_LEFT=() UPGRADE_WAITING=()
  [ "${#UPGRADE_ROWS[@]}" -gt 0 ] || return 0
  # No terminal to ask on (a script, a pipe): nothing is upgraded.
  if ! ask_has_tty; then
    for key in "${UPGRADE_ROWS[@]}"; do UPGRADE_WAITING+=("${UPGRADE_LABEL[$key]}"); done
    ui_info "Updates waiting: $(_upgrades_join "${UPGRADE_WAITING[@]}"). Run omamac update in a terminal to pick them."
    return 0
  fi
  for key in "${UPGRADE_ROWS[@]}"; do
    [ "${#UPGRADE_LABEL[$key]}" -le "$width" ] || width=${#UPGRADE_LABEL[$key]}
  done
  for key in "${UPGRADE_ROWS[@]}"; do
    options+=("$(printf '%-*s  %s → %s' "$width" "${UPGRADE_LABEL[$key]}" "${UPGRADE_CURRENT[$key]}" "${UPGRADE_LATEST[$key]}"):$key")
  done
  [ "$UPGRADE_UP_TO_DATE" -eq 0 ] || header="$UPGRADE_UP_TO_DATE up to date. $header"
  out=$("$UI_GUM" choose --no-limit --header "$header" --label-delimiter=: "${options[@]}" < "$OMAMAC_TTY") || status=$?
  ask_choose_stopped "$status"
  [ "$status" -eq 0 ] || ask_broken "what to update"
  while IFS= read -r key; do
    [ -z "$key" ] || UPGRADE_PICKED[$key]=1
  done <<< "$out"
  for key in "${UPGRADE_ROWS[@]}"; do
    [ -n "${UPGRADE_PICKED[$key]:-}" ] || UPGRADE_LEFT+=("${UPGRADE_LABEL[$key]}")
  done
}

# upgrades_picked <f|c|a|l>: the ticked names of one kind, one per line, in
# list order.
upgrades_picked() {
  local key
  for key in ${UPGRADE_ROWS[@]+"${UPGRADE_ROWS[@]}"}; do
    [ "${key%%:*}" = "$1" ] && [ -n "${UPGRADE_PICKED[$key]:-}" ] || continue
    printf '%s\n' "${key#*:}"
  done
}
