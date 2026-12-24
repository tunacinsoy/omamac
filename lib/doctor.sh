# shellcheck shell=bash
# shellcheck disable=SC2088 # the ~ in messages is shown to the user, not expanded
# omamac doctor. Sourced after the libraries it checks. It reports, then offers
# fixes as questions: only for a chosen language, cloud CLI, coding agent, colima, Docker Desktop or app that is gone.

# Every check's row is kept and the report is drawn at the end (doctor_draw),
# by area: omamac, Terminal, Theme, macOS. By default an area is one line,
# with only its problems and notes under it; --all (DOCTOR_ALL=1) shows every
# check and what it is. DOCTOR_AREA is the area a check's rows go to; the
# checks run in an order of their own, so herdr's row still lands in Terminal.
DOCTOR_AREA=omamac DOCTOR_ALL=0
DOCTOR_ROWS=()
DOCTOR_AREAS=(omamac terminal theme macos)
declare -gA DOCTOR_AREA_TITLE=([omamac]=omamac [terminal]=Terminal [theme]=Theme [macos]=macOS)

# Every check in one table: its id (what the checks report), the name doctor
# shows, and what it is in plain words, shown under a fine check's name by
# --all (a ✗ or ℹ says its own). An explanation is one line, at most 76
# columns, so it fits 80 under its name. A check about one pick (a gone
# language, a hand-installed app) goes by the pick's own name, not a row here.
declare -gA DOCTOR_NAME=() DOCTOR_ABOUT=()
DOCTOR_CHECKS=()
doctor_check() { DOCTOR_CHECKS+=("$1"); DOCTOR_NAME[$1]=$2 DOCTOR_ABOUT[$1]=$3; }
# omamac
doctor_check homebrew "Homebrew" "the app store for command-line tools; omamac installs everything with it"
doctor_check bash "bash for omamac" "omamac's own scripts run in bash; your shell stays zsh"
doctor_check gum "gum" "draws omamac's questions, boxes and colours"
doctor_check checkout "omamac's files" "omamac itself, in ~/.local/share/omamac; omamac update refreshes them"
doctor_check checkout_clean "omamac's files unchanged" "no edits there, so omamac update can refresh them"
doctor_check zprofile_line "Homebrew in your shell" "a line in ~/.zprofile so your shell finds Homebrew's tools"
doctor_check zshrc_line "omamac in your shell" "a line in ~/.zshrc that loads omamac's shell settings"
doctor_check zsh_file "omamac's shell settings" "the prompt, shortcuts and tools every new shell gets"
doctor_check core "Everyday tools" "neovim, starship, btop and the other tools omamac always installs"
doctor_check choices "Your answers" "what you picked when omamac asked, kept in ~/.local/state/omamac"
doctor_check mise_dropin "Languages list" "tells mise, the language manager, which languages you picked"
doctor_check your_tools "Your tools" "every language and command-line tool you picked is installed"
doctor_check your_apps "Your apps" "every app you picked is in Applications"
doctor_check docker_desktop "Docker Desktop" "runs Docker; you picked it"
doctor_check docker_compose "Docker Compose" "lets the docker command find its compose add-on"
doctor_check docker_buildx "Docker Buildx" "lets the docker command find its build add-on"
doctor_check colima_service "colima at login" "starts colima, which runs Docker, each time you log in"
# Terminal
doctor_check ghostty "Ghostty" "the terminal app omamac sets up"
doctor_check ghostty_line "omamac in Ghostty" "a line in Ghostty's settings that loads omamac's"
doctor_check ghostty_file "omamac's Ghostty settings" "opens herdr, and sets Ghostty's keys and colours"
doctor_check app_management "Permission to update apps" "App Management in System Settings, so omamac update can upgrade apps"
doctor_check herdr "herdr settings" "herdr splits the terminal into panes; omamac sets its keys and colours"
doctor_check herdr_agents "Agents after a restart" "herdr reopens your coding agents' conversations in their panes"
# Theme
doctor_check neovim "Code editor (neovim)" "its setup, LazyVim, follows your theme"
doctor_check theme_files "Theme colours" "your theme's colours for each tool"
doctor_check starship "Prompt colours (starship)" "the line before each command follows your theme"
doctor_check btop "System monitor colours (btop)" "btop follows your theme"
doctor_check vscode "VS Code colours" "VS Code follows your theme"
# macOS: the settings' ids are their questions' keys, the names their titles.
doctor_check macos_settings "macOS settings" "the macOS settings you picked"
doctor_check desktops "Desktops as workspaces" "desktops keep their order, and Ctrl 1–6 jump to desktops 1 to 6"
doctor_check window_margins "Window margins" "a gap between windows tiled side by side"
doctor_check desktop_widgets "Desktop widgets" "the Weather and other widgets stay off the desktop"
doctor_check dock "Dock cleanup" "Apple's apps leave the Dock; omamac pins nothing"
doctor_check dock_autohide "Dock auto-hide" "the Dock hides until you point at it"
doctor_check tap_to_click "Tap to click" "a tap on the trackpad clicks"
doctor_check tap_to_drag "Tap to drag" "a double tap on the trackpad, finger kept down, drags"
doctor_check stay_awake "Stay awake on charger" "the Mac doesn't sleep on its own while charging"

# Your Mac settings, after the checks: "name<TAB>state" for each of the eight,
# as macOS has it now, whatever the saved answer.
DOCTOR_SETTINGS=()

# Your tools and apps, after the checks: one row per tool or app omamac
# installed, "group<TAB>name<TAB>version<TAB>newer". newer is "latest", the
# newer version that is out, or empty when it can't be known or isn't asked
# (apps update themselves). DOCTOR_UPDATES counts the newer versions.
DOCTOR_HAVE=() DOCTOR_UPDATES=0 DOCTOR_LIST_TOOLS=0 DOCTOR_LIST_APPS=0
# How long doctor waits for brew outdated and mise outdated, in seconds,
# counted from when they start (after the saved answers are read).
DOCTOR_WAIT=${OMAMAC_TEST_DOCTOR_WAIT:-10}
DOCTOR_LOOKUP_DIR='' DOCTOR_LOOKUP_START=0 DOCTOR_BREW_FORMULAS_LISTED=0 DOCTOR_BREW_CASKS_LISTED=0
declare -gA DOCTOR_LOOKUP_PID=() DOCTOR_LOOKUP_OK=() DOCTOR_NEWER=() DOCTOR_BREW_VERSION=() DOCTOR_MISE_VERSION=()

# _doctor_load_snapshots: capture Homebrew's installed formulas and casks
# (with cask versions) once per doctor_run so every subsequent check and
# version lookup avoids repeated `brew list` startups.
_doctor_load_snapshots() {
  [ -x "$OMAMAC_BREW_PREFIX/bin/brew" ] || return 0
  core_formula_snapshot_load 2>/dev/null || true
  if core_casks_load_versions DOCTOR_BREW_VERSION 2>/dev/null; then
    DOCTOR_BREW_CASKS_LISTED=1
  fi
}

# doctor_report <ok|fail|info> <name> [<why>] [<fix>]: a check's row in
# DOCTOR_AREA, kept for doctor_draw. Returns 1 for fail so callers can count it.
doctor_report() {
  DOCTOR_ROWS+=("$DOCTOR_AREA"$'\x1f'"$1"$'\x1f'"$2"$'\x1f'"${3:-}"$'\x1f'"${4:-}")
  [ "$1" != fail ]
}

doctor_check_homebrew() {
  local what=homebrew
  if [ -e "$OMAMAC_USR_LOCAL_BREW" ]; then
    doctor_report fail "$what" "Homebrew is also at /usr/local, which mixes two installs" \
      "see https://docs.brew.sh/Installation"
  elif [ ! -x "$OMAMAC_BREW_PREFIX/bin/brew" ]; then
    doctor_report fail "$what" "Homebrew is missing, and omamac installs everything with it" \
      "Run the one-liner"
  else
    doctor_report ok "$what"
  fi
}

doctor_check_bash() {
  local what=bash major
  # shellcheck disable=SC2016 # the inner bash expands it
  major=$("$OMAMAC_BREW_PREFIX/bin/bash" -c 'echo ${BASH_VERSINFO[0]}' 2>/dev/null) || major=0
  if [ "${major:-0}" -ge 5 ]; then
    doctor_report ok "$what"
  else
    doctor_report fail "$what" "omamac's scripts need bash 5, and macOS ships 3.2" "brew install bash"
  fi
}

doctor_check_gum() {
  if [ "${_CORE_FORMULAS_SNAPSHOT:-0}" -eq 1 ]; then
    if [ -n "${_CORE_FORMULAS_SHORT[gum]:-}" ]; then
      doctor_report ok gum
    else
      doctor_report fail gum "omamac draws its output with gum" "brew install gum"
    fi
    return
  fi
  if "$OMAMAC_BREW_PREFIX/bin/brew" list --formula gum >/dev/null 2>&1; then
    doctor_report ok gum
  else
    doctor_report fail gum "omamac draws its output with gum" "brew install gum"
  fi
}

# Sets DOCTOR_HAS_CHECKOUT so the clean check knows whether it can run.
doctor_check_checkout() {
  local what=checkout origin=""
  DOCTOR_HAS_CHECKOUT=0
  if [ -e "$OMAMAC_HOME/.git" ]; then
    origin=$(git -C "$OMAMAC_HOME" remote get-url origin 2>/dev/null) || origin=""
  fi
  if [ "$origin" = "$OMAMAC_REPO_URL" ]; then
    DOCTOR_HAS_CHECKOUT=1
    doctor_report ok "$what"
  else
    doctor_report fail "$what" "~/.local/share/omamac is not a checkout of omamac" "Run the one-liner"
  fi
}

doctor_check_clean() {
  local what=checkout_clean changes
  if [ "$DOCTOR_HAS_CHECKOUT" -ne 1 ]; then
    doctor_report info "$what" "skipped, there is no checkout"
    return 0
  fi
  # No optional locks: a read-only check must not take git's index lock.
  # Untracked files (a .DS_Store) don't block update, so they don't count here either.
  changes=$(GIT_OPTIONAL_LOCKS=0 git -C "$OMAMAC_HOME" status --porcelain --untracked-files=no 2>/dev/null) || changes=unknown
  if [ -z "$changes" ]; then
    doctor_report ok "$what"
  else
    doctor_report fail "$what" "local edits would block omamac update" \
      "git -C ~/.local/share/omamac status, to see them"
  fi
}

# doctor_check_line <what> <file> <fixed string> <why>
doctor_check_line() {
  if lines_has "$2" "$3"; then
    doctor_report ok "$1"
  else
    doctor_report fail "$1" "$4" "Run the one-liner again"
  fi
}

doctor_check_zsh_file() {
  if [ -e "$OMAMAC_ZSH_FILE" ]; then
    doctor_report ok zsh_file
  else
    doctor_report fail zsh_file "~/.config/omamac/zshrc is missing" "Run the one-liner again"
  fi
}

doctor_check_core() {
  local what=core missing names
  # Homebrew's own ✗ is reported above; here a failed list only skips the check.
  if ! missing=$(core_missing 2>/dev/null); then
    doctor_report info "$what" "skipped, Homebrew can't list its formulas"
  elif [ -z "$missing" ]; then
    doctor_report ok "$what"
  else
    names=${missing//$'\n'/ }
    doctor_report fail "$what" "$names missing, and omamac's shell and editor need them" \
      "brew install $names"
  fi
}

doctor_check_neovim() {
  local what=neovim
  if [ -e "$OMAMAC_NVIM_MARKER" ]; then
    doctor_report ok "$what"
  elif [ -e "$OMAMAC_NVIM_DIR" ] || [ -L "$OMAMAC_NVIM_DIR" ]; then
    doctor_report info "$what" "your own neovim config is kept, so themes don't reach neovim"
  else
    doctor_report fail "$what" "~/.config/nvim is missing" "Run the one-liner again"
  fi
}

doctor_check_herdr() {
  local what=herdr
  if herdr_user_config; then
    doctor_report info "$what" "your own herdr config is kept, so omamac's key bindings and themes don't reach herdr"
  elif [ ! -e "$OMAMAC_HERDR_FILE" ]; then
    doctor_report fail "$what" "~/.config/omamac/herdr.toml is missing" "omamac update"
  else
    doctor_report ok "$what"
  fi
}

# doctor_check_herdr_agents: herdr's integration for each picked coding agent
# that's installed (doctor_check_chosen names the gone ones). Says nothing
# with no agent picked, or no herdr, which the core check names.
doctor_check_herdr_agents() {
  local id ids=() out stale=() labels=()
  [ "$DOCTOR_HAS_CHOICES" -eq 1 ] && [ -x "$OMAMAC_BREW_PREFIX/bin/herdr" ] || return 0
  read -ra ids <<< "${CHOICES[coding_agents]:-}"
  for id in ${ids[@]+"${ids[@]}"}; do
    if [ -n "${HERDR_AGENT[$id]:-}" ] && ! doctor_gone "$id"; then stale+=("$id"); fi
  done
  [ "${#stale[@]}" -gt 0 ] || return 0
  if ! out=$(herdr_agents_stale "${stale[@]}"); then
    doctor_report info herdr_agents "skipped, herdr can't list its integrations"
    return 0
  fi
  if [ -z "$out" ]; then doctor_report ok herdr_agents; return; fi
  while IFS= read -r id; do labels+=("$(question_label coding_agents "$id")"); done <<< "$out"
  doctor_report fail herdr_agents "herdr can't reopen $(util_join_and "${labels[@]}")'s conversations" "omamac update"
}

# doctor_check_theme_files: the files omamac theme writes, except the ones other checks name.
doctor_check_theme_files() {
  local f missing=()
  for f in "$OMAMAC_STARSHIP_FILE" "$OMAMAC_BTOP_FILE" "$OMAMAC_NEOVIM_THEME_FILE"; do
    [ -e "$f" ] || missing+=("${f#"$HOME"/}")
  done
  compgen -G "$OMAMAC_BTOP_THEMES/*.theme" >/dev/null || missing+=(".config/omamac/btop-themes")
  if [ "${#missing[@]}" -eq 0 ]; then
    doctor_report ok theme_files
  else
    doctor_report fail theme_files "${missing[*]} missing" "omamac update"
  fi
}

# doctor_check_vscode: a line only when VS Code is installed: the user's own
# theme (ℹ), omamac's theme missing (✗), or ✓.
doctor_check_vscode() {
  [ -x "$(vscode_code)" ] || return 0
  if vscode_user_theme; then
    doctor_report info vscode "your own VS Code theme is kept, so themes don't reach VS Code"
  elif ! vscode_has_theme; then
    doctor_report fail vscode "VS Code doesn't have omamac's theme" "omamac update"
  else
    doctor_report ok vscode
  fi
}

doctor_check_starship() {
  if theme_starship_user_config; then
    doctor_report info starship "your own starship config is kept, so themes don't reach the prompt"
  else
    doctor_report ok starship
  fi
}

doctor_check_btop() {
  if theme_btop_user_config; then
    doctor_report info btop "your own btop config is kept, so themes don't reach btop"
  else
    doctor_report ok btop
  fi
}

# Ghostty: the app, the include line in the user's files, omamac's own file,
# and App Management (only for a Ghostty Homebrew upgrades).
doctor_check_ghostty() {
  local what=ghostty state fix app="$OMAMAC_APPLICATIONS/${CASK_APP[ghostty]}" status=0
  if ! state=$(core_cask_state ghostty 2>/dev/null); then
    doctor_report info "$what" "skipped, Homebrew can't list its casks"
    state=skipped
  else
    case $state in
      brew) doctor_report ok "$what" ;;
      hand) doctor_report info "$what" "installed by hand, so omamac won't update it. To let Homebrew take it over: brew install --cask --adopt ghostty" ;;
      missing)
        # Homebrew's install does nothing for a cask it already lists.
        if core_cask_listed ghostty; then fix="brew reinstall --cask ghostty"; else fix="brew install --cask ghostty"; fi
        doctor_report fail "$what" "omamac's terminal is Ghostty" "$fix" || status=1
        ;;
    esac
  fi
  if lines_has "$(ghostty_line_file)" "$OMAMAC_GHOSTTY_LINE"; then
    doctor_report ok ghostty_line
  else
    doctor_report fail ghostty_line "Ghostty's config doesn't load omamac's file" "Run the one-liner again" || status=1
  fi
  if [ -e "$OMAMAC_GHOSTTY_FILE" ]; then
    doctor_report ok ghostty_file
  else
    doctor_report fail ghostty_file "~/.config/omamac/ghostty.conf is missing" "omamac update" || status=1
  fi
  if [ "$state" = brew ]; then
    # Status 1 is a refusal, 2 is some other failure; only a refusal is known to be App Management.
    local am=0
    app_management_ok "$app" 2>/dev/null || am=$?
    case $am in
      0) doctor_report ok app_management ;;
      1) doctor_report info app_management "off, so omamac update can't upgrade Ghostty. Fix: System Settings → Privacy & Security → App Management, turn on your terminal" ;;
      *) doctor_report info app_management "skipped, omamac couldn't test it" ;;
    esac
  fi
  return "$status"
}

# doctor_unanswered_fix [<missing lines>]: the commands that ask the unanswered
# questions, the same ones update names. omamac install takes several names in one run.
doctor_unanswered_fix() {
  local key command names=() commands=() unanswered=${1-}
  [ "$#" -gt 0 ] || unanswered=$(choices_missing)
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    command=$(add_command "$key") || { echo "Run the one-liner; it asks only those"; return 0; }
    case $command in
      "omamac install "*) [[ " ${names[*]} " == *" ${command#omamac install } "* ]] || names+=("${command#omamac install }") ;;
      *) commands+=("$command") ;;
    esac
  done <<< "$unanswered"
  [ "${#names[@]}" -eq 0 ] || commands+=("omamac install ${names[*]}")
  local IFS=,
  command="${commands[*]}"
  echo "Run ${command//,/, then }"
}

# Sets DOCTOR_HAS_CHOICES so the checks after it know CHOICES is loaded.
doctor_check_choices() {
  local what=choices message unanswered
  DOCTOR_HAS_CHOICES=0
  if [ ! -e "$OMAMAC_CHOICES_FILE" ]; then
    doctor_report fail "$what" "omamac doesn't know your answers" "Run the one-liner"
  elif ! choices_load "$OMAMAC_CHOICES_FILE" 2>/dev/null; then
    # Load again for the message, "<problem>. Fix: <fix>", split into doctor's why and fix.
    message=$(choices_load "$OMAMAC_CHOICES_FILE" 2>&1) || true
    doctor_report fail "$what" "${message%%. Fix: *}" "${message#*. Fix: }"
  elif unanswered=$(choices_missing) && [ -n "$unanswered" ]; then
    doctor_report fail "$what" "some questions have no answer yet" "$(doctor_unanswered_fix "$unanswered")"
  else
    DOCTOR_HAS_CHOICES=1
    doctor_report ok "$what"
  fi
}

doctor_check_mise_dropin() {
  local what=mise_dropin
  if [ "$DOCTOR_HAS_CHOICES" -ne 1 ]; then
    doctor_report info "$what" "skipped, your saved answers can't be read"
  elif [ -f "$OMAMAC_MISE_DROPIN" ] && cmp -s "$OMAMAC_MISE_DROPIN" <(languages_render); then
    doctor_report ok "$what"
  else
    doctor_report fail "$what" "~/.config/mise/conf.d/omamac.toml doesn't match your answers" "omamac update"
  fi
}

# One line per yes answer of the macOS settings: the values omamac set are still
# there. Every setting, yes or no, also gets its row in DOCTOR_SETTINGS.
doctor_check_settings() {
  local what=macos_settings answer unmet status=0
  [ "$DOCTOR_HAS_CHOICES" -eq 1 ] || doctor_report info "$what" "skipped, your saved answers can't be read"
  for answer in "${SETTINGS_ANSWERS[@]}"; do
    settings_check "$answer"
    doctor_setting_row "$answer"
    [ "$DOCTOR_HAS_CHOICES" -eq 1 ] && [ "${CHOICES[$answer]:-}" = yes ] || continue
    # Without the record, update never cleaned the Dock, so there is nothing to check.
    if [ "$answer" = dock ] && [ ! -f "$OMAMAC_DOCK_RECORD" ]; then
      doctor_report fail "$answer" "omamac hasn't cleaned the Dock" "omamac update" || status=1
      continue
    fi
    if [ "${#SETTINGS_UNMET[@]}" -gt 0 ]; then
      # Names joined with ", ".
      unmet=$(IFS=,; echo "${SETTINGS_UNMET[*]}")
      doctor_report fail "$answer" "${unmet//,/, } was changed since omamac set it" "omamac update" || status=1
    elif [ "$SETTINGS_REFUSED" -eq 1 ]; then
      doctor_report info "$answer" "macOS doesn't let omamac read Reduce motion; to check it, search for Reduce motion in System Settings"
    else
      doctor_report ok "$answer"
    fi
  done
  return "$status"
}

# doctor_setting_row <answer-key>: its row in DOCTOR_SETTINGS, from the
# SETTINGS_STATE settings_check just set.
doctor_setting_row() {
  local name=${DOCTOR_NAME[$1]} state=$SETTINGS_STATE
  case $1 in
    # "on" beside "Desktop widgets" would read as widgets showing.
    desktop_widgets) name+=' hidden' ;;
    # The Dock is cleaned once omamac has its record; Recents is only a part.
    dock)
      if [ ! -f "$OMAMAC_DOCK_RECORD" ]; then state=off
      elif [ "$state" = off ]; then state='partly on'
      fi
      ;;
  esac
  DOCTOR_SETTINGS+=("$name"$'\t'"$state")
}

# doctor_key <id>: the question a gone id answers.
doctor_key() {
  if [ "$1" = colima ] || [ "$1" = docker-desktop ]; then
    echo docker
  elif [ -n "${LANGUAGE_TOOLS[$1]:-}" ]; then
    echo languages
  elif apps_key "$1" 2>/dev/null; then
    :
  else
    clis_key "$1"
  fi
}

# doctor_label <id>: the name shown for a gone id, app or not.
doctor_label() {
  local key
  key=$(doctor_key "$1")
  case $key in
    apps_* | wispr_flow) apps_label "$1" ;;
    *) question_label "$key" "$1" ;;
  esac
}

# _doctor_check_languages: check each chosen language via mise, caching each
# tool's installed version in DOCTOR_MISE_VERSION so doctor_have never runs
# mise ls a second time. Appends missing language ids to DOCTOR_GONE; returns
# 1 if mise itself failed.
_doctor_check_languages() {
  local id tool status langs=() tools=()
  read -ra langs <<< "${CHOICES[languages]:-}"
  for id in "${langs[@]}"; do
    read -ra tools <<< "${LANGUAGE_TOOLS[$id]}"
    status=0
    for tool in "${tools[@]}"; do
      status=0
      languages_version "$tool" 2>/dev/null || status=$?
      if [ "$status" -eq 0 ]; then
        DOCTOR_MISE_VERSION[$tool]=$REPLY
      else
        break
      fi
    done
    case $status in
      1) DOCTOR_GONE+=("$id") ;;
      2) DOCTOR_GONE=(); return 1 ;;
    esac
  done
  return 0
}

# _doctor_check_docker_tools: check colima or docker-desktop parts. Sets
# DOCTOR_DOCKER_GONE and appends to DOCTOR_GONE if any part is missing;
# returns 1 if Homebrew can't list.
_doctor_check_docker_tools() {
  local out state tools=() formulas=()
  DOCTOR_DOCKER_GONE=''
  case ${CHOICES[docker]:-none} in
    colima)
      mapfile -t tools < <(docker_formulas colima)
      out=$(core_where missing "${tools[@]}" 2>/dev/null) || return 1
      if [ -n "$out" ]; then
        mapfile -t tools <<< "$out"
        DOCTOR_DOCKER_GONE=$(clis_join "${tools[@]}")
        DOCTOR_GONE+=(colima)
      fi
      ;;
    docker-desktop)
      mapfile -t formulas < <(docker_formulas docker-desktop)
      state=$(core_cask_state docker-desktop 2>/dev/null) || return 1
      out=$(core_where missing "${formulas[@]}" 2>/dev/null) || return 1
      [ "$state" != missing ] || tools+=("Docker Desktop")
      [ -z "$out" ] || { mapfile -t formulas <<< "$out"; tools+=("${formulas[@]}"); }
      if [ "${#tools[@]}" -gt 0 ]; then
        DOCTOR_DOCKER_GONE=$(clis_join "${tools[@]}")
        DOCTOR_GONE+=(docker-desktop)
      fi
      ;;
  esac
  return 0
}

# Sets DOCTOR_GONE to the chosen language and CLI ids that are gone, and
# colima or docker-desktop when any of its parts is, for doctor_offer.
doctor_check_chosen() {
  local what=your_tools id tool out key why result=0 clis=() skipped=()
  DOCTOR_GONE=()
  DOCTOR_DOCKER_GONE=''
  if [ "$DOCTOR_HAS_CHOICES" -ne 1 ]; then
    doctor_report info "$what" "skipped, your saved answers can't be read"
    return 0
  fi
  _doctor_check_languages || skipped+=(mise)
  mapfile -t clis < <(clis_chosen)
  if [ "${#clis[@]}" -gt 0 ]; then
    if out=$(clis_where missing "${clis[@]}" 2>/dev/null); then
      [ -z "$out" ] || mapfile -t -O "${#DOCTOR_GONE[@]}" DOCTOR_GONE <<< "$out"
    else
      skipped+=(Homebrew)
    fi
  fi
  if ! _doctor_check_docker_tools; then
    [[ " ${skipped[*]} " == *" Homebrew "* ]] || skipped+=(Homebrew)
  fi
  for tool in "${skipped[@]}"; do
    doctor_report info "$what" "skipped, $tool can't list what's installed"
  done
  for id in "${DOCTOR_GONE[@]}"; do
    key=$(doctor_key "$id") tool=Homebrew why=it
    [ "$key" != languages ] || tool=mise
    [ "$key" != docker ] || why=$DOCTOR_DOCKER_GONE
    doctor_report fail "$(question_label "$key" "$id")" "you chose it, but $tool no longer has $why" \
      "omamac update puts it back; omamac uninstall $id drops it" || result=1
  done
  if [ "${#skipped[@]}" -eq 0 ] && [ "$result" -eq 0 ]; then doctor_report ok "$what"; fi
  [ "${#skipped[@]}" -gt 0 ] || DOCTOR_LIST_TOOLS=1
  return "$result"
}

# doctor_check_apps: "Your apps". Appends the chosen apps that are gone to DOCTOR_GONE,
# after the tools'. Says nothing when no app is chosen.
doctor_check_apps() {
  local what=your_apps id label state result=0 ids=()
  if [ "$DOCTOR_HAS_CHOICES" -ne 1 ]; then
    doctor_report info "$what" "skipped, your saved answers can't be read"
    return 0
  fi
  mapfile -t ids < <(apps_chosen)
  [ "${#ids[@]}" -gt 0 ] || return 0
  for id in "${ids[@]}"; do
    if ! state=$(core_cask_state "${APP_CASK[$id]}" 2>/dev/null); then
      doctor_report info "$what" "skipped, Homebrew can't list what's installed"
      return "$result"
    fi
    label=$(apps_label "$id")
    case $state in
      missing)
        DOCTOR_GONE+=("$id")
        doctor_report fail "$label" "you chose it, but it's gone from Applications" \
          "omamac update puts it back; omamac uninstall $id drops it" || result=1
        ;;
      hand)
        # Password apps can't be adopted, so they get no command.
        if [ "${APP_PASSWORD[$id]}" = yes ]; then
          doctor_report info "$label" "installed by hand, so omamac won't update it"
        else
          doctor_report info "$label" "installed by hand, so omamac won't update it. To let Homebrew take it over: brew install --cask --adopt ${APP_CASK[$id]}"
        fi
        ;;
    esac
  done
  if [ "$result" -eq 0 ]; then doctor_report ok "$what"; fi
  DOCTOR_LIST_APPS=1
  return "$result"
}

# doctor_offer: for each gone choice, ask what to do, when a terminal is there.
# A failed reinstall is said and the next one is asked; the report's status stays doctor's.
doctor_offer() {
  local id key label logged=0
  if [ "${#DOCTOR_GONE[@]}" -eq 0 ] || ! ask_has_tty; then return 0; fi
  for id in "${DOCTOR_GONE[@]}"; do
    key=$(doctor_key "$id")
    label=$(doctor_label "$id")
    if [ "$key" = docker ]; then
      # No drop here: dropping colima also removes it, which is omamac uninstall colima.
      ask_choose "$label is gone. What should omamac do?" "Leave it:leave" "Reinstall it:reinstall"
    else
      ask_choose "$label is gone. What should omamac do?" \
        "Leave it:leave" "Reinstall it:reinstall" "Remove it from my answers:drop"
    fi
    case $ASK_PICKED in
      reinstall)
        [ "$logged" -eq 1 ] || { log_start; logged=1; }
        case $key in
          languages) languages_install "$id" || doctor_reinstall_failed "$label" ;;
          # Docker Desktop's cask is the password step's.
          docker)
            if [ "$id" = docker-desktop ]; then
              apps_install_password docker-desktop && docker_install
            else
              docker_install
            fi || doctor_reinstall_failed "$label"
            ;;
          apps_* | wispr_flow)
            # A password app's cask is the password step's, run in the open.
            if [ "${APP_PASSWORD[$id]}" = yes ]; then
              apps_install_password "$id"
            else
              apps_install "$id"
            fi || doctor_reinstall_failed "$label"
            ;;
          *)
            if clis_install "$id"; then herdr_agents_install "$id"; else doctor_reinstall_failed "$label"; fi
            ;;
        esac
        ;;
      drop)
        case $key in
          apps_* | wispr_flow) apps_drop "$id" ;;
          *) choices_drop "$key" "$id"; herdr_agent_remove "$id" ;;
        esac
        choices_save "$OMAMAC_CHOICES_FILE"
        [ "$key" != languages ] || languages_write_dropin
        ui_ok "$label is dropped from your answers"
        ;;
    esac
  done
}

# doctor_offer_neovim: a neovim config that isn't omamac's can be moved aside, so omamac sets up its own.
# One mv, so nothing is lost; the marker is only ever written by neovim_setup into a new folder.
doctor_offer_neovim() {
  local backup
  if [ -e "$OMAMAC_NVIM_MARKER" ] || { [ ! -e "$OMAMAC_NVIM_DIR" ] && [ ! -L "$OMAMAC_NVIM_DIR" ]; } || ! ask_has_tty; then
    return 0
  fi
  ask_choose "Move your neovim config aside so omamac can set up its own?" "Leave it:leave" "Move it aside:move"
  [ "$ASK_PICKED" = move ] || return 0
  backup=$OMAMAC_NVIM_DIR.bak-$(date +%Y%m%d)
  [ ! -e "$backup" ] && [ ! -L "$backup" ] || backup=$backup-$(date +%H%M%S)
  if ! mv "$OMAMAC_NVIM_DIR" "$backup"; then
    ui_fail "omamac couldn't move ~/.config/nvim aside. Nothing was changed."
    return 0
  fi
  ui_ok "Your neovim config is now ${backup/#"$HOME"/\~}"
  log_start
  if ! neovim_setup; then
    ui_fail "omamac couldn't fetch LazyVim. Your config is safe at ${backup/#"$HOME"/\~}. Run the one-liner again to set up omamac's."
    return 1
  fi
}

# --- Your tools and apps: versions, and whether a newer one is out.

# doctor_lookups_start: brew outdated and mise outdated, in the background
# while the other checks run, each into a file of its own, once per run. Not
# into a pipe: a lookup cut short must not hold doctor's output open.
# HOMEBREW_NO_AUTO_UPDATE: doctor never updates Homebrew.
doctor_lookups_start() {
  local dir brew=$OMAMAC_BREW_PREFIX/bin/brew mise=$OMAMAC_BREW_PREFIX/bin/mise
  dir=$(mktemp -d "${TMPDIR:-/tmp}/omamac-doctor.XXXXXX" 2>/dev/null) || return 0
  DOCTOR_LOOKUP_DIR=$dir DOCTOR_LOOKUP_START=$SECONDS
  if [ -n "${CHOICES[languages]:-}" ] && [ -x "$mise" ]; then
    (cd "$HOME" && exec "$mise" outdated --json) > "$dir/mise" 2>/dev/null < /dev/null &
    DOCTOR_LOOKUP_PID[mise]=$!
  fi
  if [ -x "$brew" ] && { [ -n "${CHOICES[cloud_clis]:-}${CHOICES[coding_agents]:-}" ] || [ "${CHOICES[docker]:-none}" != none ]; }; then
    HOMEBREW_NO_AUTO_UPDATE=1 "$brew" outdated --greedy --json=v2 > "$dir/brew" 2>/dev/null < /dev/null &
    DOCTOR_LOOKUP_PID[brew]=$!
  fi
}

# doctor_lookups_wait: wait for the lookups, DOCTOR_WAIT seconds at most from
# their start, then read what each found into DOCTOR_NEWER ("mise:<tool>" or
# "brew:<name>" → the newer version). A lookup that failed, timed out or
# printed something unreadable stays out of DOCTOR_LOOKUP_OK, and its rows
# show only the version. Never fails.
doctor_lookups_wait() {
  local dir=$DOCTOR_LOOKUP_DIR source pid running name current latest out
  [ -n "$dir" ] || return 0
  DOCTOR_LOOKUP_DIR=''
  while :; do
    running=0
    for pid in "${DOCTOR_LOOKUP_PID[@]}"; do ! kill -0 "$pid" 2>/dev/null || running=1; done
    [ "$running" -eq 1 ] && [ $((SECONDS - DOCTOR_LOOKUP_START)) -lt "$DOCTOR_WAIT" ] || break
    sleep 0.1
  done
  for source in "${!DOCTOR_LOOKUP_PID[@]}"; do
    pid=${DOCTOR_LOOKUP_PID[$source]}
    if kill -0 "$pid" 2>/dev/null; then
      # Too slow: stopped, and its rows show only the version.
      kill -KILL "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      continue
    fi
    wait "$pid" 2>/dev/null || true
    [ -s "$dir/$source" ] || continue
    if [ "$source" = mise ]; then
      # An object by tool name; a list in older mise versions.
      out=$(jq -r 'if type == "object" then to_entries | map(.value + {key}) elif type == "array" then . else error end
        | .[] | "\(.name // .key)\t\(.current // "")\t\(.latest // "")"' "$dir/mise" 2>/dev/null) || continue
    else
      # Pinned formulas stay where they are, as omamac update leaves them.
      out=$(jq -r 'if has("formulae") then . else error end
        | (.formulae[] | select(.pinned | not)), .casks[]
        | "\(.name)\t\(.installed_versions[-1] // "")\t\(.current_version // "")"' "$dir/brew" 2>/dev/null) || continue
    fi
    DOCTOR_LOOKUP_OK[$source]=1
    while IFS=$'\t' read -r name current latest; do
      [ -n "$name" ] && [ -n "$latest" ] || continue
      _doctor_version "$latest"; latest=$REPLY
      _doctor_version "$current"; current=$REPLY
      [ "$latest" = "$current" ] || DOCTOR_NEWER[$source:${name##*/}]=$latest
    done <<< "$out"
  done
  rm -rf "$dir"
}

# _doctor_version <version>: sets REPLY to the display version. Homebrew's
# ",<build>" (casks) and "_<revision>" (formulas) are left out.
_doctor_version() {
  local v=${1%%,*}
  [[ ! $v =~ ^(.+)_[0-9]+$ ]] || v=${BASH_REMATCH[1]}
  REPLY=$v
}

# doctor_version <version>: prints the display version.
doctor_version() {
  _doctor_version "$1"
  printf '%s\n' "$REPLY"
}

# _doctor_brew_versions_load: populate DOCTOR_BREW_VERSION in the parent shell,
# querying Homebrew formulas (and casks if not already populated by
# _doctor_load_snapshots) at most once per run.
_doctor_brew_versions_load() {
  local name versions
  if [ "$DOCTOR_BREW_FORMULAS_LISTED" -eq 0 ]; then
    DOCTOR_BREW_FORMULAS_LISTED=1
    while read -r name versions; do
      [ -z "$name" ] || DOCTOR_BREW_VERSION[$name]=${versions##* }
    done < <("$OMAMAC_BREW_PREFIX/bin/brew" list --formula --versions 2>/dev/null)
  fi
  if [ "$DOCTOR_BREW_CASKS_LISTED" -eq 0 ]; then
    DOCTOR_BREW_CASKS_LISTED=1
    while read -r name versions; do
      [ -z "$name" ] || DOCTOR_BREW_VERSION[$name]=${versions##* }
    done < <("$OMAMAC_BREW_PREFIX/bin/brew" list --cask --versions 2>/dev/null)
  fi
}

# _doctor_brew_version <name>: sets REPLY to the installed Homebrew version
# (no subshell; caches in the parent shell).
_doctor_brew_version() {
  local name=${1##*/}
  _doctor_brew_versions_load
  REPLY=''
  [ -z "${DOCTOR_BREW_VERSION[$name]:-}" ] || _doctor_version "${DOCTOR_BREW_VERSION[$name]}"
}

# doctor_brew_version <name>: the version Homebrew has of a formula (any tap)
# or cask; empty when it can't say.
doctor_brew_version() {
  _doctor_brew_version "$1"
  [ -z "$REPLY" ] || printf '%s\n' "$REPLY"
}

# doctor_mise_version <tool>: the newest version mise has installed; empty
# when it can't say. Reuses DOCTOR_MISE_VERSION captured during doctor_check_chosen.
doctor_mise_version() {
  if [ -n "${DOCTOR_MISE_VERSION[$1]+set}" ]; then
    printf '%s\n' "${DOCTOR_MISE_VERSION[$1]}"
    return 0
  fi
  languages_version "$1" 2>/dev/null || true
  printf '%s\n' "$REPLY"
}

# doctor_app_version <bundle>: the version the app itself reports, from its
# Info.plist in Applications; empty when it has none.
doctor_app_version() {
  plutil -extract CFBundleShortVersionString raw -o - \
    "$OMAMAC_APPLICATIONS/$1/Contents/Info.plist" 2>/dev/null || true
}

# doctor_have_row <group> <name> <version> [<mise|brew> <name>]: a row of Your
# tools and apps. With a lookup that worked, its newer column: latest, or
# the version that is out.
doctor_have_row() {
  local newer=''
  if [ -n "${4:-}" ] && [ -n "$3" ] && [ -n "${DOCTOR_LOOKUP_OK[$4]:-}" ]; then
    newer=${DOCTOR_NEWER[$4:${5##*/}]:-latest}
    [ "$newer" = latest ] || DOCTOR_UPDATES=$((DOCTOR_UPDATES + 1))
  fi
  DOCTOR_HAVE+=("$1"$'\t'"$2"$'\t'"$3"$'\t'"$newer")
}

# doctor_gone <id>: a pick doctor found gone; its ✗ names it, so it isn't listed.
doctor_gone() { [[ " ${DOCTOR_GONE[*]} " == *" $1 "* ]]; }

# doctor_have: DOCTOR_HAVE, by kind: Languages (mise), Cloud CLIs, Coding
# agents and Docker (Homebrew), then Apps in the catalog's order.
doctor_have() {
  local id key tool name ver ids=() tools=()
  doctor_lookups_wait
  if [ "$DOCTOR_LIST_TOOLS" -eq 1 ]; then
    read -ra ids <<< "${CHOICES[languages]:-}"
    for id in "${ids[@]}"; do
      ! doctor_gone "$id" || continue
      # A language's version is its last tool's: Elixir's, not Erlang's.
      read -ra tools <<< "${LANGUAGE_TOOLS[$id]}"
      tool=${tools[${#tools[@]} - 1]}
      if [ -n "${DOCTOR_MISE_VERSION[$tool]+set}" ]; then
        ver=${DOCTOR_MISE_VERSION[$tool]}
      else
        languages_version "$tool" 2>/dev/null || true
        ver=$REPLY
      fi
      doctor_have_row "${QUESTION_TITLE[languages]}" "${QUESTION_LABEL[languages:$id]}" "$ver" mise "$tool"
    done
    for key in "${CLI_KEYS[@]}"; do
      read -ra ids <<< "${CHOICES[$key]:-}"
      for id in "${ids[@]}"; do
        ! doctor_gone "$id" || continue
        name=${CLI_FORMULA[$id]:-${CLI_CASK[$id]:-}}
        _doctor_brew_version "$name"
        doctor_have_row "${QUESTION_TITLE[$key]}" "${QUESTION_LABEL[$key:$id]}" "$REPLY" brew "$name"
      done
    done
    id=${CHOICES[docker]:-none}
    if [ "$id" != none ] && ! doctor_gone "$id"; then
      # Docker Desktop is an app, and updates itself.
      if [ "$id" = docker-desktop ]; then
        doctor_have_row "${QUESTION_TITLE[docker]}" "${QUESTION_LABEL[docker:$id]}" \
          "$(doctor_app_version "${CASK_APP[docker-desktop]}")"
      fi
      while IFS= read -r name; do
        _doctor_brew_version "$name"
        doctor_have_row "${QUESTION_TITLE[docker]}" "$name" "$REPLY" brew "$name"
      done < <(docker_formulas "$id")
    fi
  fi
  if [ "$DOCTOR_LIST_APPS" -eq 1 ]; then
    while IFS= read -r id; do
      ! doctor_gone "$id" || continue
      doctor_have_row Apps "${APP_LABEL[$id]}" "$(doctor_app_version "${APP_BUNDLE[$id]}")"
    done < <(apps_chosen)
  fi
}

# doctor_settings_plain: Your Mac settings in plain text, a line per setting
# ("    Dock auto-hide off").
doctor_settings_plain() {
  echo "Your Mac settings"
  printf '    %s\n' "${DOCTOR_SETTINGS[@]//$'\t'/ }"
}

# doctor_settings_draw: Your Mac settings in the terminal look: one sheet, each
# setting and its state, "off" dim.
doctor_settings_draw() {
  ui_heading "Your Mac settings"
  ui_sheet '' "${DOCTOR_SETTINGS[@]/%$'\t'off/$'\t'{dim\}off}"
}

# doctor_have_plain: Your tools and apps in plain text, after the checks: a
# line per group, then one per tool or app ("    Go 1.25.0 (latest)"), and
# how many updates wait.
doctor_have_plain() {
  local row group name version newer last='' line s=s
  for row in "${DOCTOR_HAVE[@]}"; do
    IFS=$'\t' read -r group name version newer <<< "$row"
    [ "$group" = "$last" ] || { printf '%s\n' "$group"; last=$group; }
    line="    $name${version:+ $version}"
    case $newer in
      '') ;;
      latest) line+=" (latest)" ;;
      *) line+=" ($newer is out)" ;;
    esac
    printf '%s\n' "$line"
  done
  [ "$DOCTOR_UPDATES" -ne 1 ] || s=''
  [ "$DOCTOR_UPDATES" -eq 0 ] || ui_info "$DOCTOR_UPDATES update$s waiting: omamac update"
}

# doctor_have_draw: Your tools and apps in the terminal look: one sheet, a
# bold row per group, then each name, its version, and a dim "latest" or a
# yellow "<version> is out". No newer column when no row has one.
doctor_have_draw() {
  local row group name version newer last='' rows=() wide=0
  [ "${#DOCTOR_HAVE[@]}" -gt 0 ] || return 0
  for row in "${DOCTOR_HAVE[@]}"; do [ -z "${row##*$'\t'}" ] || wide=1; done
  for row in "${DOCTOR_HAVE[@]}"; do
    IFS=$'\t' read -r group name version newer <<< "$row"
    if [ "$group" != "$last" ]; then
      rows+=("{bold}$group"$'\t')
      last=$group
    fi
    [ -n "$version" ] || version='{dim}—'
    row="$name"$'\t'"$version"
    if [ "$wide" -eq 1 ]; then
      case $newer in
        '') row+=$'\t' ;;
        latest) row+=$'\t'"{dim}latest" ;;
        *) row+=$'\t'"{yellow}$newer is out" ;;
      esac
    fi
    rows+=("$row")
  done
  ui_heading "Your tools and apps"
  ui_sheet '' "${rows[@]}"
}


# --- The report, by area.

# doctor_see <id> <kind>: REPLY is where a check lives on this Mac, the path
# or command that shows it, for --all's "See:" line; ~ for home. Empty for a
# check with no one place (a pick's own row, the skipped macOS settings). A
# note about the user's own config sees their file.
doctor_see() {
  local mac='System Settings → Desktop & Dock'
  REPLY=''
  case $1 in
    homebrew) REPLY=$OMAMAC_BREW_PREFIX/bin/brew ;;
    bash) REPLY=$OMAMAC_BREW_PREFIX/bin/bash ;;
    gum) REPLY=$OMAMAC_BREW_PREFIX/bin/gum ;;
    checkout) REPLY=$OMAMAC_HOME ;;
    checkout_clean) REPLY="git -C ${OMAMAC_HOME/#"$HOME"/\~} status" ;;
    zprofile_line) REPLY=$HOME/.zprofile ;;
    zshrc_line) REPLY=$HOME/.zshrc ;;
    zsh_file) REPLY=$OMAMAC_ZSH_FILE ;;
    core) REPLY='brew list' ;;
    choices) REPLY=$OMAMAC_CHOICES_FILE ;;
    mise_dropin) REPLY=$OMAMAC_MISE_DROPIN ;;
    your_tools) REPLY='mise ls, and brew list' ;;
    your_apps) REPLY=$OMAMAC_APPLICATIONS ;;
    docker_compose) REPLY=$(docker_link_path docker-compose) ;;
    docker_buildx) REPLY=$(docker_link_path docker-buildx) ;;
    colima_service) REPLY='brew services info colima' ;;
    ghostty) REPLY=$OMAMAC_APPLICATIONS/${CASK_APP[ghostty]} ;;
    ghostty_line) REPLY=$(ghostty_line_file) ;;
    ghostty_file) REPLY=$OMAMAC_GHOSTTY_FILE ;;
    app_management) REPLY='System Settings → Privacy & Security → App Management' ;;
    herdr) if [ "$2" = info ]; then REPLY=${HERDR_CONFIG_PATH:-$OMAMAC_HERDR_USER_FILE}; else REPLY=$OMAMAC_HERDR_FILE; fi ;;
    herdr_agents) REPLY='herdr integration status' ;;
    neovim) REPLY=$OMAMAC_NVIM_DIR ;;
    theme_files) REPLY=$OMAMAC_CONFIG_DIR ;;
    starship) if [ "$2" = info ]; then REPLY=${STARSHIP_CONFIG:-$OMAMAC_STARSHIP_USER_FILE}; else REPLY=$OMAMAC_STARSHIP_FILE; fi ;;
    btop) if [ "$2" = info ]; then REPLY=$OMAMAC_BTOP_USER_FILE; else REPLY=$OMAMAC_BTOP_FILE; fi ;;
    vscode)
      # The extension omamac wrote, or the user's settings that pick their own theme.
      if [ "$2" = info ]; then REPLY=$OMAMAC_VSCODE_SETTINGS; else REPLY=$(vscode_installed_theme); REPLY=${REPLY%/themes/*}; fi
      ;;
    desktops) REPLY="$mac, and Keyboard → Keyboard Shortcuts" ;;
    window_margins | desktop_widgets | dock | dock_autohide) REPLY=$mac ;;
    tap_to_click) REPLY='System Settings → Trackpad' ;;
    tap_to_drag) REPLY='System Settings → Accessibility → Pointer Control → Trackpad Options' ;;
    stay_awake) REPLY='System Settings → Battery → Options' ;;
  esac
  REPLY=${REPLY/#"$HOME"/\~}
}

# _doctor_split <row>: DOCTOR_R_KIND, _ID, _NAME (the check's name, or the
# pick's own), _ABOUT, _WHY and _FIX of a row.
_doctor_split() {
  IFS=$'\x1f' read -r _ DOCTOR_R_KIND DOCTOR_R_ID DOCTOR_R_WHY DOCTOR_R_FIX <<< "$1"
  DOCTOR_R_ABOUT=${DOCTOR_ABOUT[$DOCTOR_R_ID]:-}
  DOCTOR_R_NAME=${DOCTOR_NAME[$DOCTOR_R_ID]:-$DOCTOR_R_ID}
}

# _doctor_plural <count> <singular>: sets REPLY to "<count> <word>[s]".
_doctor_plural() {
  if [ "$1" -eq 1 ]; then REPLY="$1 $2"; else REPLY="$1 ${2}s"; fi
}

# _doctor_theme_title: succeeds with REPLY set to the chosen theme's display
# name once the saved answers are readable.
_doctor_theme_title() {
  [ "${DOCTOR_HAS_CHOICES:-0}" -eq 1 ] && [ -n "${CHOICES[theme]:-}" ] || return 1
  _question_label theme "${CHOICES[theme]}"
}

# doctor_area_detail <area>: REPLY is what an area with no problem says:
# Theme its theme's name, once the answers can be read; an area with no
# check (no macOS setting picked) "nothing picked"; the others "working".
doctor_area_detail() {
  local row
  REPLY=working
  if [ "$1" = theme ] && _doctor_theme_title; then return 0; fi
  for row in "${DOCTOR_ROWS[@]}"; do [ "${row%%$'\x1f'*}" != "$1" ] || return 0; done
  REPLY='nothing picked'
}

# doctor_area_problems <area>: REPLY is how many ✗ the area has.
doctor_area_problems() {
  local row
  REPLY=0
  for row in "${DOCTOR_ROWS[@]}"; do
    [[ $row != "$1"$'\x1f'fail$'\x1f'* ]] || REPLY=$((REPLY + 1))
  done
}

# _doctor_lines <indent> <colour> <text>: the text wrapped to fit 80 columns
# at that indent, each line in the colour.
_doctor_lines() {
  local pad line
  printf -v pad '%*s' "$1" ''
  _ui_wrap $((UI_WIDTH - $1)) "$3"
  for line in "${UI_LINES[@]}"; do printf '%s%s%s%s\n' "$pad" "$2" "$line" "${2:+$UI_OFF}"; done
}

# _doctor_marked <indent> <ok|fail|info> <colour> <text>: a mark, then the
# text in the colour, wrapped under itself.
_doctor_marked() {
  local pad sym col i
  case $2 in
    ok) sym=✓ col=$UI_GREEN ;;
    fail) sym=✗ col=$UI_RED ;;
    *) sym=ℹ col=$UI_BLUE ;;
  esac
  printf -v pad '%*s' "$1" ''
  _ui_wrap $((UI_WIDTH - $1 - 2)) "$4"
  for i in "${!UI_LINES[@]}"; do
    if [ "$i" -eq 0 ]; then printf '%s%s%s%s %s%s%s\n' "$pad" "$col" "$sym" "$UI_OFF" "$3" "${UI_LINES[0]}" "${3:+$UI_OFF}"
    else printf '%s  %s%s%s\n' "$pad" "$3" "${UI_LINES[$i]}" "${3:+$UI_OFF}"; fi
  done
}

# doctor_draw_short: the terminal look's default. One row per area, ✓ and
# what it says (doctor_area_detail), or ✗ and how many problems; under it,
# each problem with its fix, and each note.
doctor_draw_short() {
  local area row
  for area in "${DOCTOR_AREAS[@]}"; do
    doctor_area_problems "$area"
    if [ "$REPLY" -gt 0 ]; then
      _doctor_plural "$REPLY" problem
      ui_row fail "${DOCTOR_AREA_TITLE[$area]}" "$REPLY"
    else
      doctor_area_detail "$area"
      ui_row ok "${DOCTOR_AREA_TITLE[$area]}" "$REPLY"
    fi
    for row in "${DOCTOR_ROWS[@]}"; do
      [[ $row == "$area"$'\x1f'* ]] || continue
      _doctor_split "$row"
      case $DOCTOR_R_KIND in
        fail)
          _doctor_marked 4 fail "$UI_RED" "$DOCTOR_R_NAME — $DOCTOR_R_WHY"
          _doctor_lines 6 '' "Fix: $DOCTOR_R_FIX"
          ;;
        info) _doctor_marked 4 info '' "$DOCTOR_R_NAME — $DOCTOR_R_WHY" ;;
      esac
    done
  done
}

# doctor_draw_all: the terminal look's --all. Each area a heading (Theme's
# with its theme), then every check: its name, and under it, dim, what it is;
# a ✗'s problem in red and its fix; a note's text.
doctor_draw_all() {
  local area row
  for area in "${DOCTOR_AREAS[@]}"; do
    if [ "$area" = theme ] && _doctor_theme_title; then
      ui_heading Theme "$REPLY"
    else
      ui_heading "${DOCTOR_AREA_TITLE[$area]}"
    fi
    for row in "${DOCTOR_ROWS[@]}"; do
      [[ $row == "$area"$'\x1f'* ]] || continue
      _doctor_split "$row"
      _doctor_marked 2 "$DOCTOR_R_KIND" '' "$DOCTOR_R_NAME"
      case $DOCTOR_R_KIND in
        ok) _doctor_lines 4 "$UI_DIM" "$DOCTOR_R_ABOUT" ;;
        fail)
          _doctor_lines 4 "$UI_RED" "$DOCTOR_R_WHY"
          _doctor_lines 4 '' "Fix: $DOCTOR_R_FIX"
          ;;
        *) _doctor_lines 4 '' "$DOCTOR_R_WHY" ;;
      esac
      doctor_see "$DOCTOR_R_ID" "$DOCTOR_R_KIND"
      [ -z "$REPLY" ] || _doctor_lines 4 "$UI_DIM" "See: $REPLY"
    done
  done
}

# doctor_how: --all's last lines, where the docs say how omamac does each.
doctor_how() {
  printf 'How omamac does each of these:\n%s/blob/main/docs/what-it-changes.md\n' "${OMAMAC_REPO_URL#https://}"
}

# doctor_draw: the terminal look's report. The areas (short, or --all), then
# Your Mac settings, Your tools and apps, then the count line.
doctor_draw() {
  local row problems=0 notes=0 fine=0
  for row in "${DOCTOR_ROWS[@]}"; do
    _doctor_split "$row"
    case $DOCTOR_R_KIND in
      ok) fine=$((fine + 1)) ;;
      fail) problems=$((problems + 1)) ;;
      *) notes=$((notes + 1)) ;;
    esac
  done
  if [ "$DOCTOR_ALL" -eq 1 ]; then doctor_draw_all; else doctor_draw_short; fi
  doctor_settings_draw
  doctor_have_draw
  ui_count "$problems" "$notes" "$fine" "$DOCTOR_UPDATES"
  [ "$DOCTOR_ALL" -eq 0 ] || doctor_how
}

# doctor_print: the report in plain text, the same structure. By default a
# line per area ("✓ omamac — working", "✗ Terminal — 1 problem") with its
# problems and notes indented under it; with --all, each area's name, then a
# line per check: "✓ <name> — <what it is>", "✗ <name> — <problem>. Fix:
# <fix>", "ℹ <name> — <note>", each with "    See: <where>" under it. Then
# Your Mac settings and Your tools and apps (and, with --all, where the docs say how).
doctor_print() {
  local area row pad line
  pad='  '
  [ "$DOCTOR_ALL" -eq 0 ] || pad=''
  for area in "${DOCTOR_AREAS[@]}"; do
    if [ "$DOCTOR_ALL" -eq 1 ]; then
      line=${DOCTOR_AREA_TITLE[$area]}
      if [ "$area" = theme ] && _doctor_theme_title; then line+=" · $REPLY"; fi
      printf '%s\n' "$line"
    else
      doctor_area_problems "$area"
      if [ "$REPLY" -gt 0 ]; then
        _doctor_plural "$REPLY" problem
        printf '✗ %s — %s\n' "${DOCTOR_AREA_TITLE[$area]}" "$REPLY"
      else
        doctor_area_detail "$area"
        printf '✓ %s — %s\n' "${DOCTOR_AREA_TITLE[$area]}" "$REPLY"
      fi
    fi
    for row in "${DOCTOR_ROWS[@]}"; do
      [[ $row == "$area"$'\x1f'* ]] || continue
      _doctor_split "$row"
      case $DOCTOR_R_KIND in
        ok) [ "$DOCTOR_ALL" -eq 0 ] || printf '✓ %s — %s\n' "$DOCTOR_R_NAME" "$DOCTOR_R_ABOUT" ;;
        fail) printf '%s✗ %s — %s. Fix: %s\n' "$pad" "$DOCTOR_R_NAME" "$DOCTOR_R_WHY" "$DOCTOR_R_FIX" ;;
        *) printf '%sℹ %s — %s\n' "$pad" "$DOCTOR_R_NAME" "$DOCTOR_R_WHY" ;;
      esac
      [ "$DOCTOR_ALL" -eq 1 ] || continue
      doctor_see "$DOCTOR_R_ID" "$DOCTOR_R_KIND"
      [ -z "$REPLY" ] || printf '    See: %s\n' "$REPLY"
    done
  done
  doctor_settings_plain
  doctor_have_plain
  [ "$DOCTOR_ALL" -eq 0 ] || doctor_how
}

# doctor_reinstall_failed <label>: a Reinstall offer failed. The terminal look
# has no Stopped box here (doctor goes on), so the log is named on a row.
doctor_reinstall_failed() {
  ui_fail "omamac couldn't reinstall $1."
  ! ui_term || ui_row info Log "${OMAMAC_LOG/#"$HOME"/\~}"
}

# doctor_run [--all]: every check, then the report; returns 1 if any is a ✗.
doctor_run() {
  local status=0 choices_rc=0 choices_rows=() saved_rows=()
  [ "${1:-}" != --all ] || DOCTOR_ALL=1
  DOCTOR_AREA=omamac
  doctor_check_homebrew || status=1
  # Read saved answers early so brew/mise outdated lookups start at once and
  # overlap every local check; emit the choices row in its original slot below.
  saved_rows=("${DOCTOR_ROWS[@]}")
  DOCTOR_ROWS=()
  doctor_check_choices || choices_rc=$?
  choices_rows=("${DOCTOR_ROWS[@]}")
  DOCTOR_ROWS=("${saved_rows[@]}")
  [ "$DOCTOR_HAS_CHOICES" -ne 1 ] || doctor_lookups_start
  # Capture Homebrew's installed formulas and casks once for all checks below.
  _doctor_load_snapshots
  doctor_check_bash || status=1
  doctor_check_gum || status=1
  doctor_check_checkout || status=1
  doctor_check_clean || status=1
  doctor_check_line zprofile_line "$HOME/.zprofile" "brew shellenv" \
    "~/.zprofile does not put Homebrew on PATH" || status=1
  doctor_check_line zshrc_line "$HOME/.zshrc" "$OMAMAC_ZSHRC_LINE" \
    "~/.zshrc does not load omamac's settings" || status=1
  doctor_check_zsh_file || status=1
  doctor_check_core || status=1
  DOCTOR_AREA=terminal
  doctor_check_ghostty || status=1
  DOCTOR_AREA=theme
  doctor_check_neovim || status=1
  doctor_check_theme_files || status=1
  doctor_check_starship || status=1
  doctor_check_btop || status=1
  DOCTOR_AREA=terminal
  doctor_check_herdr || status=1
  DOCTOR_AREA=omamac
  DOCTOR_ROWS+=("${choices_rows[@]}")
  [ "$choices_rc" -eq 0 ] || status=1
  doctor_check_mise_dropin || status=1
  doctor_check_chosen || status=1
  DOCTOR_AREA=terminal
  doctor_check_herdr_agents || status=1
  DOCTOR_AREA=omamac
  doctor_check_apps || status=1
  if [ "$DOCTOR_HAS_CHOICES" -eq 1 ]; then docker_check || status=1; fi
  DOCTOR_AREA=theme
  if [ "$DOCTOR_HAS_CHOICES" -eq 1 ]; then doctor_check_vscode || status=1; fi
  DOCTOR_AREA=macos
  doctor_check_settings || status=1
  # Never a ✗: a lookup that fails only leaves its column out.
  [ "$DOCTOR_HAS_CHOICES" -ne 1 ] || doctor_have || true
  if ui_term; then doctor_draw; else doctor_print; fi
  # Drop read-only snapshots before interactive reinstall offers may mutate Homebrew.
  core_formula_snapshot_clear
  core_cask_cache_clear
  doctor_offer
  doctor_offer_neovim || status=1
  return "$status"
}
