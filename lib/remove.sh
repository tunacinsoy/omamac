# shellcheck shell=bash
# shellcheck disable=SC2034 # OMAMAC_STEP is read by bin/omamac's ERR trap
# shellcheck disable=SC2004 # CHOICES is associative (lib/choices.sh), so $key is needed
# omamac uninstall: remove one language, cloud CLI, coding agent, Docker or
# app. Software only: the macOS settings are omamac configure's. Sourced after
# lib/ask.sh, lib/log.sh, lib/core.sh, lib/apps.sh, lib/languages.sh,
# lib/clis.sh, lib/docker.sh, lib/appmanagement.sh, lib/dock.sh and lib/add.sh.

# The questions whose picks omamac uninstall can remove.
REMOVE_KEYS=(languages cloud_clis coding_agents)

# remove_box <plain line> <label<TAB>value>…: what uninstall removes, before
# its questions. Plain text keeps its one-line box; the terminal look draws a
# yellow Removes box with a row per part.
remove_box() {
  local plain=$1
  shift
  if ui_term; then ui_titled warn Removes "$@"; else ui_box "$plain"; fi
}

# remove_done <plain sentence> <label> <detail>: the result, one row.
remove_done() {
  if ui_term; then ui_row ok "$2" "$3"; else ui_ok "$1"; fi
}

FULL_DISK_ACCESS_URL='x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles'

# remove_data_access_ok <cask> <label> <name>: macOS keeps some app data (an
# app's group container) from a terminal without Full Disk Access, and
# Homebrew's zap then fails after the app is already gone. Each folder on the
# cask's zap list is listed first, so a refusal changes nothing; exits 1 with
# the fix. A zap list omamac can't read leaves it to Homebrew. jq from PATH,
# as lib/docker.sh says.
remove_data_access_ok() {
  local json p path err
  json=$("$OMAMAC_BREW_PREFIX/bin/brew" info --cask --json=v2 "$1" 2> /dev/null) || return 0
  while IFS= read -r p; do
    path=${p/#\~/$HOME}
    # A glob or a missing folder: nothing to list.
    [ -d "$path" ] || continue
    err=$(ls -A "$path" 2>&1 > /dev/null) && continue
    [[ "$err" == *"Operation not permitted"* ]] || continue
    ui_fail "macOS won't let your terminal delete $2's data in $p, so nothing was removed."
    ui_fail "Fix: System Settings → Privacy & Security → Full Disk Access, turn on your terminal, then run omamac uninstall $3 again. Or say no to the data question."
    open "$FULL_DISK_ACCESS_URL" || true
    exit 1
  done < <(jq -r '.casks[0].artifacts[] | .zap? // empty | .[]
    | (.trash // [], .delete // []) | if type == "array" then .[] else . end' <<< "$json" 2> /dev/null)
}

# remove_app_management_ok <app path> <name>: Homebrew replaces the app
# folder, which needs App Management. Checked before any question, so a
# refusal changes nothing; exits 1 with the fix.
remove_app_management_ok() {
  local status=0
  app_management_ok "$1" || status=$?
  case $status in
    0) ;;
    1)
      ui_fail "macOS won't let your terminal change apps, so nothing was removed."
      ui_fail "Fix: System Settings → Privacy & Security → App Management, turn on your terminal, then run omamac uninstall $2 again."
      open "$APP_MANAGEMENT_URL" || true
      exit 1
      ;;
    *) ui_fail "omamac couldn't test write access to $1, so nothing was removed."; exit 1 ;;
  esac
}

# remove_app <id>: a catalog app. Homebrew deletes its settings and data only
# on a yes. The pick is dropped and saved last, so a failure leaves it for
# doctor to report.
remove_app() {
  local id=$1 label cask state listed=0 zap=() what='the app' chosen=()
  label=$(apps_label "$id")
  cask=${APP_CASK[$id]}
  mapfile -t chosen < <(apps_chosen)
  if [[ " ${chosen[*]} " != *" $id "* ]]; then
    ui_info "$label isn't installed by omamac."
    exit 0
  fi
  _core_cask_state "$cask" || return
  state=$REPLY
  if [ "$state" = hand ]; then
    remove_box "$label: installed by hand, so the app stays. omamac only forgets your pick." \
      "App"$'\t'"${APP_BUNDLE[$id]} stays: it was installed by hand" "omamac"$'\t'"forgets your pick"
    ask_yes "Remove $label?" || { ui_info "Nothing was removed."; exit 0; }
    log_start
  else
    # A trashed app has nothing to write to. An installer-package app is
    # root-owned, so the write test can't reach it; Homebrew removes it with sudo.
    [ "$state" != brew ] || [ "${APP_PASSWORD[$id]}" = yes ] \
      || remove_app_management_ok "$OMAMAC_APPLICATIONS/${APP_BUNDLE[$id]}" "$id"
    # Without the cask Homebrew has no data list to delete, so nothing to ask.
    core_cask_listed "$cask" && listed=1
    # The terminal look says it all before the first question, in one box.
    if ui_term; then
      local parts=("App"$'\t'"${APP_BUNDLE[$id]}")
      [ "$listed" -eq 0 ] || parts+=("Homebrew"$'\t'"the $cask cask" "Data"$'\t'"what $label keeps in ~/Library, only if you say yes below")
      ui_titled warn Removes "${parts[@]}"
    fi
    if [ "$listed" -eq 1 ]; then
      ui_term || ui_info "On yes, Homebrew also deletes what $label keeps in ~/Library."
      if ask_yes "Also remove $label's settings and data?"; then
        zap=(--zap) what='the app, with its settings and data'
        remove_data_access_ok "$cask" "$label" "$id"
      fi
    fi
    ui_term || ui_box "$label: $what."
    ask_yes "Remove $label?" || { ui_info "Nothing was removed."; exit 0; }
    log_start
    if [ "$listed" -eq 1 ]; then
      OMAMAC_STEP="removing $label"
      # In the open: a cask may need sudo, and Homebrew asks for it itself.
      ui_run_open "Removing $label" "$OMAMAC_BREW_PREFIX/bin/brew" uninstall --cask "${zap[@]}" "$cask" || return
      core_cask_cache_clear
    fi
    # A hand-installed app stays, and so does its tile.
    dock_remove_app "${APP_BUNDLE[$id]}" "$label" || return
  fi
  apps_drop "$id"
  OMAMAC_STEP='saving your answers'
  choices_save "$OMAMAC_CHOICES_FILE"
  if [ "$state" = hand ]; then remove_done "$label is removed from your answers" "$label" "removed from your answers"
  elif [ "${#zap[@]}" -gt 0 ]; then remove_done "$label is removed" "$label" "removed, with its settings and data"
  else remove_done "$label is removed" "$label" "removed; its settings stay"; fi
}

# remove_docker <colima|docker-desktop>: take that away. The user's Docker
# data stays unless they say yes to Docker Desktop's data question. The
# answer is saved none last, so a failure leaves it as it was for doctor to report.
remove_docker() {
  local name=$1 state='' zap=() app="$OMAMAC_APPLICATIONS/${CASK_APP[docker-desktop]}"
  local box="Docker Desktop: the app and lazydocker. Your images, containers and volumes stay."
  if [ "${CHOICES[docker]:-none}" != "$name" ]; then
    if [ "$name" = colima ]; then ui_info "colima isn't installed by omamac."
    else ui_info "Docker Desktop isn't installed by omamac."; fi
    exit 0
  fi
  if [ "$name" = colima ]; then
    remove_box "colima: colima, docker, docker-compose, docker-buildx and lazydocker. Your images, containers and volumes stay in ~/.colima." \
      "Homebrew"$'\t'"colima, docker, docker-compose, docker-buildx and lazydocker" \
      "Data"$'\t'"your images, containers and volumes stay in ~/.colima"
    ask_yes "Remove colima?" || { ui_info "Nothing was removed."; exit 0; }
    log_start
    docker_uninstall_colima || return
    CHOICES[docker]=none
    OMAMAC_STEP='saving your answers'
    choices_save "$OMAMAC_CHOICES_FILE"
    remove_done "colima is removed" colima removed
    return
  fi
  _core_cask_state docker-desktop || return
  state=$REPLY
  # A trashed app has nothing to write to.
  [ "$state" != brew ] || remove_app_management_ok "$app" docker-desktop
  # A hand-installed app has no cask, so Homebrew has no data list to delete.
  local listed=0
  core_cask_listed docker-desktop && listed=1
  # The terminal look says it all before the first question, in one box.
  if ui_term; then
    local parts=()
    if [ "$state" = hand ]; then parts+=("App"$'\t'"Docker Desktop stays: omamac didn't install it")
    else parts+=("App"$'\t'"Docker Desktop"); fi
    if [ "$listed" -eq 1 ]; then
      parts+=("Homebrew"$'\t'"the docker-desktop cask and lazydocker")
      parts+=("Data"$'\t'"Docker Desktop's images, containers and volumes, and ~/.docker (Docker's settings and saved logins), only if you say yes below")
    else
      parts+=("Homebrew"$'\t'"lazydocker" "Data"$'\t'"your images, containers and volumes stay")
    fi
    ui_titled warn Removes "${parts[@]}"
  fi
  if [ "$listed" -eq 1 ]; then
    ui_term || ui_info "On yes, Homebrew also deletes Docker Desktop's images, containers and volumes, and ~/.docker (Docker's settings and saved logins)."
    if ask_yes "Also remove Docker Desktop's settings and data?"; then
      zap=(--zap)
      remove_data_access_ok docker-desktop "Docker Desktop" docker-desktop
      box="Docker Desktop: the app and lazydocker, with Docker Desktop's images, containers, volumes and ~/.docker."
    fi
  fi
  if ! ui_term; then
    ui_box "$box"
    [ "$state" != hand ] || ui_info "Docker Desktop wasn't installed by omamac, so it stays."
  fi
  ask_yes "Remove Docker Desktop?" || { ui_info "Nothing was removed."; exit 0; }
  log_start
  docker_uninstall_desktop "${zap[@]}" || return
  if [ "$state" != hand ]; then dock_remove_app "${CASK_APP[docker-desktop]}" "Docker Desktop" || return; fi
  CHOICES[docker]=none
  OMAMAC_STEP='saving your answers'
  choices_save "$OMAMAC_CHOICES_FILE"
  if [ "${#zap[@]}" -gt 0 ]; then remove_done "Docker Desktop is removed" "Docker Desktop" "removed, with its data"
  else remove_done "Docker Desktop is removed" "Docker Desktop" removed; fi
}

# remove_section_options <section>: what omamac installed in that section of
# install's menu, as "Label:id" lines.
remove_section_options() {
  local key v ids=()
  case $1 in
    apps) while IFS= read -r v; do echo "$(apps_label "$v"):$v"; done < <(apps_chosen) ;;
    docker)
      case ${CHOICES[docker]:-none} in
        colima) echo "colima:colima" ;;
        docker-desktop) echo "$(question_label docker docker-desktop):docker-desktop" ;;
      esac
      ;;
    *)
      key=$(add_section "$1")
      read -ra ids <<< "${CHOICES[$key]:-}"
      for v in "${ids[@]}"; do echo "$(question_label "$key" "$v"):$v"; done
      ;;
  esac
}

# remove_menu: omamac uninstall with nothing named asks which section, then
# what in it, with Nothing first so Enter alone removes nothing. Only sections
# with something omamac installed are offered; one is not asked. Sets
# ASK_PICKED to the id; exits 0 on Nothing or when there is nothing.
remove_menu() {
  local section sections=() options=()
  for section in "${ADD_SECTIONS[@]}"; do
    mapfile -t options < <(remove_section_options "$section")
    [ "${#options[@]}" -eq 0 ] || sections+=("$(add_section_label "$section"):$section")
  done
  if [ "${#sections[@]}" -eq 0 ]; then
    ui_info "omamac installed nothing you can remove."
    exit 0
  fi
  ask_choose_one "What do you want to remove?" "${sections[@]}"
  mapfile -t options < <(remove_section_options "$ASK_PICKED")
  ask_choose "What should omamac remove?" "Nothing:none" "${options[@]}"
  [ "$ASK_PICKED" != none ] || exit 0
}

# remove_refuse_core <name>: stop when name is a core tool. bin/omamac calls it
# before loading the answers, so it works without them too.
remove_refuse_core() {
  local v
  # bash and gum are omamac's own, so they count as core.
  for v in "${CORE_FORMULAS[@]}" "${CORE_CASKS[@]}" bash gum zsh; do
    if [ "$1" = "$v" ]; then
      ui_fail "$1 is part of omamac's core and can't be removed on its own."
      exit 1
    fi
  done
}

# remove_run [<name>]: CHOICES is loaded (bin/omamac did that). Nothing is
# changed before "Remove?" is yes, and the choice is saved last, so a failure
# leaves it saved for doctor to report.
remove_run() {
  local name=${1:-} key='' k label status tool joined list ids=() tools=() all=() apps=()
  OMAMAC_STEP='checking what to remove'
  if [ "$#" -eq 0 ]; then
    remove_menu
    name=$ASK_PICKED
  fi
  case $name in
    colima | docker-desktop) remove_docker "$name"; return ;;
  esac
  if [ -n "${APP_KEY[$name]:-}" ]; then
    remove_app "$name"
    return
  fi
  for k in "${REMOVE_KEYS[@]}"; do
    if question_has "$k" "$name"; then key=$k; fi
    mapfile -t ids < <(question_values "$k")
    all+=("${ids[@]}")
  done
  if [ -z "$key" ]; then
    mapfile -t apps < <(apps_ids)
    ui_fail "omamac can't remove '$name'. It can remove: $(clis_join "${all[@]}" "${apps[@]}" colima docker-desktop)."
    exit 2
  fi
  label=$(question_label "$key" "$name")
  if [[ " ${CHOICES[$key]:-} " != *" $name "* ]]; then
    ui_info "$label isn't installed by omamac."
    exit 0
  fi
  if [ "$key" = languages ]; then
    read -ra tools <<< "${LANGUAGE_TOOLS[$name]}"
    printf -v joined '%s and ' "${tools[@]}"
    remove_box "$label: mise's ${joined% and }" "mise"$'\t'"${joined% and }"
  else
    remove_box "$label: $(clis_what "$name")" "Homebrew"$'\t'"$(clis_what "$name")"
  fi
  if ! ask_yes "Remove $label?"; then
    ui_info "Nothing was removed."
    exit 0
  fi
  log_start
  choices_drop "$key" "$name"
  if [ "$key" = languages ]; then
    OMAMAC_STEP='writing ~/.config/mise/conf.d/omamac.toml'
    languages_write_dropin
    OMAMAC_STEP="removing $label"
    # MISE_YES: prune asks before it deletes; "Remove?" was the question.
    (cd "$HOME" && MISE_YES=1 ui_run "Removing $label" "$OMAMAC_BREW_PREFIX/bin/mise" prune --tools "${tools[@]}") || return
    OMAMAC_STEP='checking what mise kept'
    for tool in "${tools[@]}"; do
      status=0
      languages_has "$tool" || status=$?
      [ "$status" -ne 2 ] || return 2
      [ "$status" -ne 0 ] || ui_info "mise kept $tool: another of your mise configs uses it."
    done
  else
    OMAMAC_STEP="removing $label"
    # A CLI removed by hand needs no brew call.
    list=$(clis_where installed "$name") || return
    if [ -n "$list" ]; then
      if [ -n "${CLI_FORMULA[$name]:-}" ]; then
        ui_run "Removing $label" "$OMAMAC_BREW_PREFIX/bin/brew" uninstall "${CLI_FORMULA[$name]}"
      else
        ui_run "Removing $label" "$OMAMAC_BREW_PREFIX/bin/brew" uninstall --cask "${CLI_CASK[$name]}"
        core_cask_cache_clear
      fi
    fi
    herdr_agent_remove "$name"
  fi
  OMAMAC_STEP='saving your answers'
  choices_save "$OMAMAC_CHOICES_FILE"
  remove_done "$label is removed" "$label" removed
}
