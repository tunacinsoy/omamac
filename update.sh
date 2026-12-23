#!/opt/homebrew/bin/bash
# omamac update, after bin/omamac pulled the new code: with the saved answers
# and no questions, put back what's missing, then upgrade what omamac installed.
# An older bin/omamac execs this file with no arguments after pulling, so it
# must keep working when started that way.
# shellcheck source-path=SCRIPTDIR
set -Eeuo pipefail

# Keep this check first and bash 3.2-safe: a Mac's /bin/bash must reach the message.
if [ "${BASH_VERSINFO[0]}" -lt 5 ]; then
  echo "omamac needs bash 5. Run the one-liner again; it installs bash for you." >&2
  exit 1
fi

OMAMAC_CHECKOUT=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib/paths.sh
source "$OMAMAC_CHECKOUT/lib/paths.sh"
# shellcheck source=lib/ui.sh
source "$OMAMAC_CHECKOUT/lib/ui.sh"
# shellcheck source=lib/log.sh
source "$OMAMAC_CHECKOUT/lib/log.sh"
# shellcheck source=lib/questions.sh
source "$OMAMAC_CHECKOUT/lib/questions.sh"
# shellcheck source=lib/choices.sh
source "$OMAMAC_CHECKOUT/lib/choices.sh"
# shellcheck source=lib/core.sh
source "$OMAMAC_CHECKOUT/lib/core.sh"
# shellcheck source=lib/apps.sh
source "$OMAMAC_CHECKOUT/lib/apps.sh"
# shellcheck source=lib/neovim.sh
source "$OMAMAC_CHECKOUT/lib/neovim.sh"
# shellcheck source=lib/herdr.sh
source "$OMAMAC_CHECKOUT/lib/herdr.sh"
# shellcheck source=lib/ghostty.sh
source "$OMAMAC_CHECKOUT/lib/ghostty.sh"
# shellcheck source=lib/theme.sh
source "$OMAMAC_CHECKOUT/lib/theme.sh"
# shellcheck source=lib/vscode.sh
source "$OMAMAC_CHECKOUT/lib/vscode.sh"
# shellcheck source=lib/languages.sh
source "$OMAMAC_CHECKOUT/lib/languages.sh"
# shellcheck source=lib/clis.sh
source "$OMAMAC_CHECKOUT/lib/clis.sh"
# shellcheck source=lib/docker.sh
source "$OMAMAC_CHECKOUT/lib/docker.sh"
# shellcheck source=lib/appmanagement.sh
source "$OMAMAC_CHECKOUT/lib/appmanagement.sh"
# shellcheck source=lib/settings.sh
source "$OMAMAC_CHECKOUT/lib/settings.sh"
# shellcheck source=lib/dock.sh
source "$OMAMAC_CHECKOUT/lib/dock.sh"
# shellcheck source=lib/apply.sh
source "$OMAMAC_CHECKOUT/lib/apply.sh"
# shellcheck source=lib/add.sh
source "$OMAMAC_CHECKOUT/lib/add.sh"
# shellcheck source=lib/ask.sh
source "$OMAMAC_CHECKOUT/lib/ask.sh"
# shellcheck source=lib/upgrades.sh
source "$OMAMAC_CHECKOUT/lib/upgrades.sh"

OMAMAC_STEP='starting'
# Labels of apps whose upgrade was skipped on purpose; update finishes, then exits 1.
UPDATE_NOT_UPGRADED=()
# What this run upgraded, for the terminal look's rows and Done box.
UPDATE_TOOLS=() UPDATE_APPS=() UPDATE_LANGS=()
# The apps update_find found, by cask: their catalog id, and whether
# Homebrew needs the password to upgrade them.
declare -A UPDATE_APP_ID=() UPDATE_APP_PASSWORD=()

update_failed() {
  # With set -E the trap also runs inside ( … ) and $( … ); let only the main shell speak.
  [ "$BASHPID" -eq "$$" ] || exit 1
  if ui_term; then
    ui_stopped "run omamac update again"
    exit 1
  fi
  ui_fail "omamac stopped while $OMAMAC_STEP."
  ui_fail "Fix the problem and run omamac update again."
  exit 1
}
trap update_failed ERR

update_choices() {
  OMAMAC_STEP='reading your saved answers'
  # choices_load reads a missing file as no answers; update has no questions to ask.
  if [ ! -e "$OMAMAC_CHOICES_FILE" ]; then
    ui_fail "omamac doesn't know your answers. Fix: run the one-liner."
    exit 1
  fi
  # choices_load has said what's wrong and how to fix it.
  choices_load "$OMAMAC_CHOICES_FILE" || exit 1
  settings_retire_drag
}

# update_find: what omamac installed and could upgrade, looked up in one go:
# the installed core formulas, bash, gum, the chosen cloud CLIs and coding
# agents, the answer's Docker formulas, Ghostty, Docker Desktop, the chosen
# apps Homebrew manages, and the chosen languages' mise tools. Pinned formulas
# stay where they are. Then upgrades_pick asks which to upgrade.
update_find() {
  local list name id cask ids=() chosen=() pinned=() formulas=() all=() kept=() clis=() apps=() tools=() t
  local -A have_short=() have_full=() is_pinned=() label=()
  OMAMAC_STEP='checking for updates'
  # Refresh Homebrew once, here, so the list shows the newest releases and
  # the upgrades below (which don't refresh it again) install what it showed.
  if ! HOMEBREW_NO_ENV_HINTS=1 "$OMAMAC_BREW_PREFIX/bin/brew" update >>"$OMAMAC_LOG" 2>&1 < /dev/null; then
    ui_info "Couldn't refresh Homebrew, so the list may miss the newest releases."
  fi
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --formula --full-name -1) || return
  while IFS= read -r name; do
    [ -z "$name" ] || { have_full[$name]=1; have_short[${name##*/}]=1; }
  done <<< "$list"
  for name in "${CORE_FORMULAS[@]}" bash gum; do
    [ -z "${have_short[$name]:-}" ] || formulas+=("$name")
  done
  mapfile -t ids < <(clis_chosen)
  for id in "${ids[@]}"; do
    name=${CLI_FORMULA[$id]:-}
    [ -n "$name" ] && [ -n "${have_full[$name]:-}" ] || continue
    formulas+=("$name")
    label[f:$name]=$(clis_label "$id")
  done
  # Only the answer's own Docker formulas: with none, a user's own docker is theirs.
  list=$(docker_formulas "${CHOICES[docker]:-none}")
  if [ -n "$list" ]; then
    mapfile -t chosen <<< "$list"
    for name in "${chosen[@]}"; do
      [ -z "${have_short[$name]:-}" ] || formulas+=("$name")
    done
  fi
  # brew list --pinned prints short names, so compare the last / part.
  list=$("$OMAMAC_BREW_PREFIX/bin/brew" list --pinned)
  [ -z "$list" ] || mapfile -t pinned <<< "$list"
  for name in "${pinned[@]}"; do is_pinned[$name]=1; done
  all=("${formulas[@]}")
  formulas=()
  for name in "${all[@]}"; do
    if [ -n "${is_pinned[${name##*/}]:-}" ]; then kept+=("$name"); else formulas+=("$name"); fi
  done
  [ "${#kept[@]}" -eq 0 ] || ui_info "Kept ${kept[*]} at the pinned version."
  # The CLIs that are casks, when installed.
  chosen=()
  for id in "${ids[@]}"; do
    [ -z "${CLI_CASK[$id]:-}" ] || chosen+=("$id")
  done
  if [ "${#chosen[@]}" -gt 0 ]; then
    core_casks_load || return
    list=$(clis_where installed "${chosen[@]}") || return
    if [ -n "$list" ]; then
      mapfile -t chosen <<< "$list"
      for id in "${chosen[@]}"; do
        clis+=("${CLI_CASK[$id]}")
        label[c:${CLI_CASK[$id]}]=$(clis_label "$id")
      done
    fi
  fi
  # The apps Homebrew manages: an app put in by hand is the user's.
  UPDATE_APP_ID=() UPDATE_APP_PASSWORD=()
  label[a:ghostty]=Ghostty
  chosen=(ghostty)
  if [ "${CHOICES[docker]:-}" = docker-desktop ]; then
    label[a:docker-desktop]=$(question_label docker docker-desktop)
    UPDATE_APP_PASSWORD[docker-desktop]=yes
    UPDATE_APP_ID[docker-desktop]=docker-desktop
    chosen+=(docker-desktop)
  fi
  while IFS= read -r id; do
    cask=${APP_CASK[$id]}
    chosen+=("$cask")
    UPDATE_APP_ID[$cask]=$id
    label[a:$cask]=$(apps_label "$id")
    UPDATE_APP_PASSWORD[$cask]=${APP_PASSWORD[$id]}
  done < <(apps_chosen)
  for cask in "${chosen[@]}"; do
    _core_cask_state "$cask" || return
    [ "$REPLY" != brew ] || apps+=("$cask")
  done
  read -ra ids <<< "${CHOICES[languages]:-}"
  for id in "${ids[@]}"; do
    read -ra t <<< "${LANGUAGE_TOOLS[$id]}"
    tools+=("${t[@]}")
  done
  upgrades_find ${formulas[@]+"${formulas[@]}"} -- ${clis[@]+"${clis[@]}"} -- ${apps[@]+"${apps[@]}"} -- ${tools[@]+"${tools[@]}"}
  for name in "${!label[@]}"; do upgrades_label_set "$name" "${label[$name]}"; done
}

# update_upgrade: the ticked formulas, by name, in one call.
update_upgrade() {
  local picked=()
  mapfile -t picked < <(upgrades_picked f)
  [ "${#picked[@]}" -gt 0 ] || return 0
  OMAMAC_STEP='upgrading your tools'
  UPDATE_TOOLS+=("${picked[@]##*/}")
  HOMEBREW_NO_AUTO_UPDATE=1 ui_run_download closed "Upgrading $(clis_join "${picked[@]##*/}")" "$OMAMAC_BREW_PREFIX/bin/brew" upgrade "${picked[@]}"
}

# update_upgrade_casks: the ticked CLIs that are casks, in one greedy call,
# as casks update themselves and brew would otherwise skip them.
update_upgrade_casks() {
  local picked=()
  mapfile -t picked < <(upgrades_picked c)
  [ "${#picked[@]}" -gt 0 ] || return 0
  OMAMAC_STEP='upgrading the CLI casks'
  UPDATE_TOOLS+=("${picked[@]}")
  HOMEBREW_NO_AUTO_UPDATE=1 ui_run_download closed "Upgrading $(clis_join "${picked[@]}")" "$OMAMAC_BREW_PREFIX/bin/brew" upgrade --cask --greedy "${picked[@]}"
}

# update_upgrade_apps: the ticked apps. Homebrew replaces the app, which needs
# App Management; without it, skip only that app, say how to fix it, and let
# update_main finish and exit 1. The password apps share one call, so Homebrew
# asks once. Every upgrade runs in the open: it runs the old version's
# uninstall steps, which ask for the password for some casks (Discord, Dropbox).
update_upgrade_apps() {
  local id cask label app status picked=() pids=() pcasks=()
  mapfile -t picked < <(upgrades_picked a)
  [ "${#picked[@]}" -gt 0 ] || return 0
  OMAMAC_STEP='upgrading your apps'
  for cask in "${picked[@]}"; do
    label=${UPGRADE_LABEL[a:$cask]}
    app="$OMAMAC_APPLICATIONS/${CASK_APP[$cask]}"
    id=${UPDATE_APP_ID[$cask]:-} status=0
    # An installer-package app (password=yes) is root-owned, so the write test
    # can't reach it; Homebrew upgrades it with sudo. Docker.app is the user's.
    if [ -z "$id" ] || [ "${APP_PASSWORD[$id]:-}" != yes ]; then
      app_management_ok "$app" || status=$?
    fi
    case $status in
      0)
        if [ "${UPDATE_APP_PASSWORD[$cask]:-}" = yes ]; then
          pids+=("$id") pcasks+=("$cask")
        else
          OMAMAC_STEP="upgrading $label"
          HOMEBREW_NO_AUTO_UPDATE=1 ui_run_download open "Upgrading $label" "$OMAMAC_BREW_PREFIX/bin/brew" upgrade --cask "$cask"
          UPDATE_APPS+=("$label")
        fi
        ;;
      1)
        ui_fail "$label has an update, but macOS won't let your terminal change apps."
        ui_fail "Fix: System Settings → Privacy & Security → App Management, turn on your terminal, then run omamac update again."
        open "$APP_MANAGEMENT_URL" || true
        UPDATE_NOT_UPGRADED+=("$label")
        ;;
      *)
        ui_fail "$label has an update, but omamac couldn't test write access to $app."
        UPDATE_NOT_UPGRADED+=("$label")
        ;;
    esac
  done
  [ "${#pids[@]}" -gt 0 ] || return 0
  label=$(apps_step_labels "${pids[@]}")
  OMAMAC_STEP="upgrading $label"
  HOMEBREW_NO_AUTO_UPDATE=1 ui_run_download open "Upgrading $label" "$OMAMAC_BREW_PREFIX/bin/brew" upgrade --cask "${pcasks[@]}"
  UPDATE_APPS+=("$label")
}

# update_upgrade_languages: the ticked languages' tools to their newest
# versions, their old versions pruned, then the rails gem when ruby was ticked.
update_upgrade_languages() {
  local tools=()
  mapfile -t tools < <(upgrades_picked l)
  [ "${#tools[@]}" -gt 0 ] || return 0
  OMAMAC_STEP='upgrading your languages'
  UPDATE_LANGS+=("${tools[@]}")
  (cd "$HOME" && ui_run "Upgrading $(clis_join "${tools[@]}")" "$OMAMAC_BREW_PREFIX/bin/mise" upgrade "${tools[@]}")
  # Prune may ask before removing each old version; ticking it is the yes.
  (cd "$HOME" && MISE_YES=1 ui_run "Removing old language versions" "$OMAMAC_BREW_PREFIX/bin/mise" prune --tools "${tools[@]}")
  if [[ " ${tools[*]} " == *" ruby "* ]]; then languages_rails; fi
}

# update_new_questions: name each question with no answer yet. Update asks
# nothing, so a question added after the first run would wait unseen.
update_new_questions() {
  local key command
  while IFS= read -r key; do
    command=$(add_command "$key") || command="run the one-liner"
    ui_info "New question: ${QUESTION_TITLE[$key]}. To answer it: $command."
  done < <(choices_missing)
}

# update_done_or <list…>: the list joined, or "nothing outdated".
# "nothing" when the user left everything outdated as it is.
update_done_or() {
  if [ "$#" -gt 0 ]; then clis_join "$@"
  elif [ "${#UPGRADE_LEFT[@]}" -gt 0 ]; then echo nothing
  else echo "nothing outdated"; fi
}

# update_summary_box: the terminal look's end. A green Done box with what was
# upgraded; when an app couldn't be, a yellow To fix box naming it. Exits 1 then.
update_summary_box() {
  local rows=() all=("${UPDATE_TOOLS[@]}" "${UPDATE_APPS[@]}" "${UPDATE_LANGS[@]}")
  [ "${#DOCKER_NOTES[@]}" -eq 0 ] || rows+=("Docker"$'\t'"${DOCKER_NOTES[*]}")
  [ "${#UPGRADE_LEFT[@]}" -eq 0 ] || rows+=("Left as is"$'\t'"$(clis_join "${UPGRADE_LEFT[@]}")")
  rows+=("Log"$'\t'"${OMAMAC_LOG/#"$HOME"/\~}")
  if [ "${#UPDATE_NOT_UPGRADED[@]}" -gt 0 ]; then
    ui_titled warn "To fix" "Not upgraded"$'\t'"$(clis_join "${UPDATE_NOT_UPGRADED[@]}")" \
      "Upgraded"$'\t'"$(update_done_or ${all[@]+"${all[@]}"})" "${rows[@]}" >&2
    exit 1
  fi
  ui_titled ok Done "Upgraded"$'\t'"$(update_done_or ${all[@]+"${all[@]}"})" "${rows[@]}"
}

update_main() {
  log_start
  update_choices
  # The terminal look's stages: bin/omamac's pull, when it says so, apply_all's,
  # then the upgrades: tools, apps and, when chosen, languages.
  if ui_term; then
    local n
    n=$(($(apply_stage_count) + 2))
    [ -z "${OMAMAC_PULLED:-}" ] || n=$((n + 1))
    [ -z "${CHOICES[languages]:-}" ] || n=$((n + 1))
    ui_stages "$n"
    if [ -n "${OMAMAC_PULLED:-}" ]; then ui_stage omamac; ui_stage_done "$OMAMAC_PULLED"; fi
  fi
  apply_all
  # Nothing upgrades unless the user ticks it: a new release can be a bad one.
  update_find
  upgrades_pick
  ui_stage "Tool upgrades"
  update_upgrade
  update_upgrade_casks
  # A new herdr may bring newer integrations than apply_all's.
  # shellcheck disable=SC2119 # no ids: the picked agents
  if [[ " ${UPDATE_TOOLS[*]} " == *" herdr "* ]]; then herdr_agents_install; fi
  ui_stage_done "$(update_done_or ${UPDATE_TOOLS[@]+"${UPDATE_TOOLS[@]}"})"
  ui_stage "App upgrades"
  update_upgrade_apps
  ui_stage_done "$(update_done_or ${UPDATE_APPS[@]+"${UPDATE_APPS[@]}"})"
  [ -z "${CHOICES[languages]:-}" ] || ui_stage "Language upgrades"
  update_upgrade_languages
  [ -z "${CHOICES[languages]:-}" ] || ui_stage_done "$(update_done_or ${UPDATE_LANGS[@]+"${UPDATE_LANGS[@]}"})"
  OMAMAC_STEP='printing the summary'
  # Its ℹ rows come before the summary box, in either look.
  update_new_questions
  if ui_term; then update_summary_box; return; fi
  [ "${#UPGRADE_LEFT[@]}" -eq 0 ] || ui_info "Left as is: $(clis_join "${UPGRADE_LEFT[@]}")."
  # This run may be the one that started colima's service, as install would have.
  local notes=()
  [ "${#DOCKER_NOTES[@]}" -eq 0 ] || notes=("" "${DOCKER_NOTES[@]}" "")
  if [ "${#UPDATE_NOT_UPGRADED[@]}" -gt 0 ]; then
    local names verb=is
    names=$(clis_join "${UPDATE_NOT_UPGRADED[@]}")
    [ "${#UPDATE_NOT_UPGRADED[@]}" -eq 1 ] || verb=are
    ui_box "✗ Everything else is up to date. $names $verb not." "${notes[@]}" "Log: $OMAMAC_LOG" >&2
    exit 1
  fi
  if [ "${#UPGRADE_LEFT[@]}" -gt 0 ] || [ "${#UPGRADE_WAITING[@]}" -gt 0 ]; then
    ui_box "omamac is up to date. Some updates are waiting." "${notes[@]}" "Log: $OMAMAC_LOG"
    return
  fi
  ui_box "omamac and your tools are up to date." "${notes[@]}" "Log: $OMAMAC_LOG"
}

update_main
