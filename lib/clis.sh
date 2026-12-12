# shellcheck shell=bash
# The cloud CLIs and coding agents, through Homebrew. Sourced after lib/paths.sh,
# lib/ui.sh and lib/questions.sh, before lib/apply.sh.

# The questions whose picks are CLIs. Their ids never repeat across them.
CLI_KEYS=(cloud_clis coding_agents)

# Each CLI id's Homebrew formula (full name) or cask.
declare -gA CLI_FORMULA=([aws]=awscli [gh]=gh [terraform]=hashicorp/tap/terraform
  [opencode]=opencode)
declare -gA CLI_CASK=([azure]=azure-cli [gcloud]=gcloud-cli
  [claude-code]=claude-code [codex]=codex [copilot-cli]=copilot-cli [antigravity-cli]=antigravity-cli)

# clis_chosen: the picked CLI ids of every CLI question, in question order, one per line.
clis_chosen() {
  local key id
  local -a ids
  for key in "${CLI_KEYS[@]}"; do
    read -ra ids <<< "${CHOICES[$key]:-}"
    for id in "${ids[@]}"; do echo "$id"; done
  done
}

# clis_key <id>: the question that offers the id. Returns 1 for an unknown id.
clis_key() {
  local key
  for key in "${CLI_KEYS[@]}"; do
    if question_has "$key" "$1"; then echo "$key"; return; fi
  done
  return 1
}

# clis_label <id>: the name shown to the user.
clis_label() {
  local key
  key=$(clis_key "$1") || return
  question_label "$key" "$1"
}

# clis_where <installed|missing> <id>…: the ids in that state, one per line, in
# the given order. Queries Homebrew only for the kinds (formulas / casks)
# actually requested, reusing lib/core.sh's caches when active.
# Full names, so homebrew/core's old terraform isn't hashicorp/tap/terraform.
# Returns non-zero if Homebrew can't list.
clis_where() {
  local want=$1 formulas id name need_f=0 need_c=0
  local -A have_f=() have_c=()
  shift
  for id in "$@"; do
    if [ -n "${CLI_FORMULA[$id]:-}" ]; then need_f=1; else need_c=1; fi
  done
  if [ "$need_f" -eq 1 ]; then
    if [ "${_CORE_FORMULAS_SNAPSHOT:-0}" -eq 1 ]; then
      for id in "$@"; do
        name=${CLI_FORMULA[$id]:-}
        [ -z "$name" ] || [ -z "${_CORE_FORMULAS_FULL[$name]:-}" ] || have_f[$name]=1
      done
    else
      formulas=$("$OMAMAC_BREW_PREFIX/bin/brew" list --formula --full-name -1) || return
      while IFS= read -r name; do
        [ -z "$name" ] || have_f[$name]=1
      done <<< "$formulas"
    fi
  fi
  if [ "$need_c" -eq 1 ]; then
    if declare -F core_casks_load > /dev/null 2>&1; then
      core_casks_load || return
      for id in "$@"; do
        name=${CLI_CASK[$id]:-}
        [ -z "$name" ] || [ -z "${_CORE_CASKS[$name]:-}" ] || have_c[$name]=1
      done
    else
      local casks
      casks=$("$OMAMAC_BREW_PREFIX/bin/brew" list --cask -1) || return
      while IFS= read -r name; do
        [ -z "$name" ] || have_c[$name]=1
      done <<< "$casks"
    fi
  fi
  for id in "$@"; do
    if [ -n "${CLI_FORMULA[$id]:-}" ]; then
      if [ -n "${have_f[${CLI_FORMULA[$id]}]:-}" ]; then
        [ "$want" != installed ] || echo "$id"
      else
        [ "$want" != missing ] || echo "$id"
      fi
    else
      if [ -n "${have_c[${CLI_CASK[$id]}]:-}" ]; then
        [ "$want" != installed ] || echo "$id"
      else
        [ "$want" != missing ] || echo "$id"
      fi
    fi
  done
}

# clis_what <id>: what Homebrew calls it, for messages.
clis_what() {
  if [ -n "${CLI_FORMULA[$1]:-}" ]; then echo "${CLI_FORMULA[$1]}"; else echo "the ${CLI_CASK[$1]} cask"; fi
}

# clis_join <label>…: "A, B".
clis_join() { util_join "$@"; }

# clis_install [<id>…]: the given CLIs, or the chosen ones of every CLI question. Only what's missing
# is installed: formulas in one brew call, casks in another.
clis_install() {
  local ids=("$@") list taps id missing=() formulas=() casks=() flabels=() clabels=() brew
  brew="$OMAMAC_BREW_PREFIX/bin/brew"
  [ "$#" -gt 0 ] || mapfile -t ids < <(clis_chosen)
  [ "${#ids[@]}" -gt 0 ] || return 0
  # Prefetch casks in the parent shell when any requested id is a cask.
  for id in "${ids[@]}"; do
    if [ -n "${CLI_CASK[$id]:-}" ] && declare -F core_casks_load > /dev/null 2>&1; then
      core_casks_load || return
      break
    fi
  done
  # Not mapfile < <(…): that would hide a failed brew list and install nothing.
  list=$(clis_where missing "${ids[@]}") || return
  [ -z "$list" ] || mapfile -t missing <<< "$list"
  for id in "${missing[@]}"; do
    if [ -n "${CLI_FORMULA[$id]:-}" ]; then
      formulas+=("${CLI_FORMULA[$id]}"); flabels+=("$(clis_label "$id")")
    else
      casks+=("${CLI_CASK[$id]}"); clabels+=("$(clis_label "$id")")
    fi
  done
  # Homebrew refuses a formula whose name another tap's formula already has.
  if [[ " ${missing[*]} " == *" terraform "* ]] && "$brew" list --formula terraform > /dev/null 2>&1; then
    ui_fail "Terraform from homebrew/core is installed, and omamac installs HashiCorp's. Fix: brew uninstall terraform, then run omamac update."
    return 1
  fi
  if [[ " ${missing[*]} " == *" terraform "* ]]; then
    # Read the list first: in a pipe a failing brew, or grep -q closing early, reads as "not tapped".
    taps=$("$brew" tap) || return
  fi
  if [[ " ${missing[*]} " == *" terraform "* && $'\n'$taps$'\n' != *$'\nhashicorp/tap\n'* ]]; then
    ui_run "Adding the HashiCorp tap" "$brew" tap hashicorp/tap || return
  fi
  if [ "${#formulas[@]}" -gt 0 ]; then
    ui_run "Installing $(clis_join "${flabels[@]}")" "$brew" install "${formulas[@]}" || return
  fi
  if [ "${#casks[@]}" -gt 0 ]; then
    ui_run "Installing $(clis_join "${clabels[@]}")" "$brew" install --cask "${casks[@]}" || return
    ! declare -F core_cask_cache_clear > /dev/null 2>&1 || core_cask_cache_clear
  fi
  ui_ok "Your CLIs are installed"
}
