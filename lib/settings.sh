# shellcheck shell=bash disable=SC2034 # OMAMAC_STEP is read by the caller's ERR trap; SETTINGS_REFUSED by install_summary
# The macOS settings behind the yes/no answers `desktops`, `window_margins`,
# `desktop_widgets`, `dock`, `dock_autohide`, `tap_to_click`, `tap_to_drag`
# and `stay_awake`.
# Sourced after lib/ui.sh, lib/questions.sh and lib/choices.sh, before lib/dock.sh
# (settings_apply calls its dock_apply) and lib/apply.sh.
# Each key is "domain key type value"; the type is the word `defaults read-type`
# gives (boolean or integer). A domain written currentHost:<domain> is that
# domain for this Mac only (`defaults -currentHost`), where System Settings
# keeps part of Tap to click.
# The Ctrl 1–6 shortcuts are entries of one nested dictionary, so their key is
# a plutil key path, read and written through an exported copy as lib/dock.sh
# does the Dock. Type `hotkey` is the shortcut on, its value the key code (1 to
# 6 are 18, 19, 20, 21, 23, 22). Any other entry reads as `json` and its plutil
# JSON, so uninstall puts it back exactly.
# The domain pmset:ac is pmset's values for the charger (AC Power), read from
# `pmset -g custom` and written with `sudo pmset -c`, the one setting that
# needs the password. pmset has no delete, so putting back "absent" leaves it.

# The eight answers, in table order; omamac configure turns each on or off.
SETTINGS_ANSWERS=(desktops window_margins desktop_widgets dock dock_autohide tap_to_click tap_to_drag stay_awake)

SETTINGS_KEYS_desktops=(
  "com.apple.dock mru-spaces boolean false"
  "NSGlobalDomain AppleSpacesSwitchOnActivate boolean true"
  "com.apple.universalaccess reduceMotion boolean true"
  "com.apple.Accessibility ReduceMotionEnabled integer 1"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.118 hotkey 18"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.119 hotkey 19"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.120 hotkey 20"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.121 hotkey 21"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.122 hotkey 23"
  "com.apple.symbolichotkeys AppleSymbolicHotKeys.123 hotkey 22"
)
SETTINGS_KEYS_window_margins=(
  "com.apple.WindowManager EnableTiledWindowMargins boolean true"
)
SETTINGS_KEYS_desktop_widgets=(
  "com.apple.WindowManager StandardHideWidgets boolean true"
  "com.apple.WindowManager StageManagerHideWidgets boolean true"
)
SETTINGS_KEYS_dock=(
  "com.apple.dock show-recents boolean false"
)
SETTINGS_KEYS_dock_autohide=(
  "com.apple.dock autohide boolean true"
)
# The built-in trackpad, a Bluetooth one, and this Mac's mouse setting: the
# three keys System Settings writes.
SETTINGS_KEYS_tap_to_click=(
  "com.apple.AppleMultitouchTrackpad Clicking boolean true"
  "com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking boolean true"
  "currentHost:NSGlobalDomain com.apple.mouse.tapBehavior integer 1"
)
# What System Settings writes for dragging "Without Drag Lock", on both
# trackpads: tap to drag on, Drag Lock and three-finger drag off (dragging is
# one choice).
SETTINGS_KEYS_tap_to_drag=(
  "com.apple.AppleMultitouchTrackpad Dragging boolean true"
  "com.apple.AppleMultitouchTrackpad DragLock boolean false"
  "com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag boolean false"
  "com.apple.driver.AppleBluetoothMultitouch.trackpad Dragging boolean true"
  "com.apple.driver.AppleBluetoothMultitouch.trackpad DragLock boolean false"
  "com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadThreeFingerDrag boolean false"
)
# The Mac doesn't sleep on its own on the charger; the display still does.
SETTINGS_KEYS_stay_awake=(
  "pmset:ac sleep integer 0"
)
# The keys whose wanted value is macOS's own default: never set, they hold it.
SETTINGS_MACOS_DEFAULT=' EnableTiledWindowMargins AppleSpacesSwitchOnActivate DragLock TrackpadThreeFingerDrag '
SETTINGS_REFUSED=0
SETTINGS_STATE=off
SETTINGS_DOCK=0
SETTINGS_ACTIVATE=0
SETTINGS_UNMET=()
declare -gA _SETTINGS_PUT_BACK_SEEN=()

# settings_keys <answer-key>: that answer's lines.
settings_keys() {
  local -n _keys="SETTINGS_KEYS_$1"
  printf '%s\n' "${_keys[@]}"
}

# settings_defaults <command> <domain> <arg>…: defaults, with -currentHost
# for a currentHost: domain.
settings_defaults() {
  local cmd=$1 d=$2
  shift 2
  case $d in
    currentHost:*) defaults -currentHost "$cmd" "${d#currentHost:}" "$@" ;;
    *) defaults "$cmd" "$d" "$@" ;;
  esac
}

# _settings_defaults_err <output>: classify a failed defaults call:
# 3 = protected domain, 2 = key/domain absent, 1 = unexpected error (printed).
_settings_defaults_err() {
  case $1 in
    *'Could not write domain'*) return 3 ;;
    *'does not exist'* | *'Could not find key'* | *'not found'*) return 2 ;;
    *) printf '%s\n' "$1" >&2; return 1 ;;
  esac
}

# settings_read <domain> <key>: "<type> <value>" or "absent". Returns 3 when
# the domain refuses to be read, 1 on any other error.
settings_read() {
  local out type rc=0
  [ "$1" != com.apple.symbolichotkeys ] || { settings_hotkey_read "$1" "$2"; return; }
  [ "$1" != pmset:ac ] || { settings_pmset_read "$2"; return; }
  if ! out=$(settings_defaults read "$1" "$2" 2>&1); then
    _settings_defaults_err "$out" || rc=$?
    [ "$rc" -eq 2 ] && { echo absent; return 0; }
    return "$rc"
  fi
  type=$(settings_defaults read-type "$1" "$2") || return 1
  case $type in
    *boolean) [ "$out" = 1 ] && echo "boolean true" || echo "boolean false" ;;
    *integer) echo "integer $out" ;;
    *) echo "settings: $1 $2 has type '$type'" >&2; return 1 ;;
  esac
}

# settings_same <current> <type> <value>: the current value is the wanted
# one. macOS keeps some trackpad switches as integers on one Mac and booleans
# on another (Dragging), and a -bool write can leave an integer, so 0 and 1
# count as false and true.
settings_same() {
  [ "$1" != "$2 $3" ] || return 0
  [ "$2" = boolean ] || return 1
  case "$1 $3" in
    'integer 1 true' | 'integer 0 false') return 0 ;;
  esac
  return 1
}

# settings_write <domain> <key> <type> <value>: returns 3 when the domain is
# protected, 1 on any other error.
settings_write() {
  local out flag=-int
  case $3 in
    hotkey) _settings_hotkey_json "$4"; settings_hotkey_put "$1" "$2" "$REPLY"; return ;;
    json) settings_hotkey_put "$1" "$2" "$4"; return ;;
  esac
  if [ "$1" = pmset:ac ]; then
    # sudo asks on the terminal itself; the live row says who and why.
    UI_PASSWORD_WHO=omamac UI_PASSWORD_WHY='to change a power setting' \
      ui_run_open "Stay awake on charger" sudo pmset -c "$2" "$4"
    return
  fi
  [ "$3" != boolean ] || flag=-bool
  if ! out=$(settings_defaults write "$1" "$2" "$flag" "$4" 2>&1); then
    case $out in
      *'Could not write domain'*) return 3 ;;
      *) echo "$out" >&2; return 1 ;;
    esac
  fi
}

# settings_pmset_read <key>: "integer <n>" from the AC Power section of
# `pmset -g custom`, or "absent". No sudo: reading is open to everyone.
settings_pmset_read() {
  local out
  out=$(pmset -g custom) || return 1
  awk -v k="$1" '
    /^[^ \t]/ { ac = ($0 ~ /^AC Power/) ; next }
    ac && $1 == k { v = $2 }
    END { if (v ~ /^[0-9]+$/) print "integer " v; else print "absent" }
  ' <<< "$out"
}

# _settings_hotkey_json <key code>: sets REPLY to the shortcut JSON (Ctrl + key).
_settings_hotkey_json() {
  REPLY='{"enabled":true,"value":{"parameters":[65535,'"$1"',262144],"type":"standard"}}'
}

# settings_hotkey_json <key code>: prints the shortcut JSON.
settings_hotkey_json() {
  _settings_hotkey_json "$1"
  printf '%s\n' "$REPLY"
}

# _settings_hotkey_inspect <copy> <key path>: sets REPLY to "absent",
# "hotkey <code>" (only when the entry matches omamac's exact standard Ctrl
# shortcut), or "json <json>", without mutating <copy>.
_settings_hotkey_inspect() {
  local f=$1 path=$2 json code
  if ! json=$(plutil -extract "$path" json -o - "$f" 2> /dev/null); then
    REPLY=absent
    return 0
  fi
  if code=$(jq -r '
    if type == "object" and (keys | sort) == ["enabled","value"]
       and .enabled == true
       and (.value | type == "object" and (keys | sort) == ["parameters","type"]
            and .type == "standard"
            and (.parameters | type == "array" and length == 3
                 and .[0] == 65535 and (.[1] | type == "number") and .[2] == 262144))
    then .value.parameters[1] else empty end
  ' <<< "$json" 2> /dev/null) && [ -n "$code" ]; then
    REPLY="hotkey $code"
  else
    REPLY="json $json"
  fi
}

# settings_hotkey_get <copy> <domain> <key path>: settings_read for one
# entry, on a temp file the caller removes.
settings_hotkey_get() {
  defaults export "$2" "$1" || return 1
  _settings_hotkey_inspect "$1" "$3" || return 1
  printf '%s\n' "$REPLY"
}

settings_hotkey_read() {
  local copy rc=0
  copy=$(mktemp) || return 1
  settings_hotkey_get "$copy" "$1" "$2" || rc=$?
  rm -f -- "$copy"
  return "$rc"
}

# _settings_hotkey_stage <copy> <key path> <json>: mutate <copy> in place
# (no export/import). An empty JSON removes the entry.
_settings_hotkey_stage() {
  local f=$1 path=$2 json=$3 parent=${2%.*}
  if [ -z "$json" ]; then
    plutil -extract "$path" raw "$f" > /dev/null 2>&1 || return 0
    plutil -remove "$path" "$f" || return 1
  else
    plutil -extract "$parent" raw "$f" > /dev/null 2>&1 || plutil -insert "$parent" -dictionary "$f" || return 1
    plutil -replace "$path" -json "$json" "$f" || return 1
  fi
}

# settings_hotkey_set <copy> <domain> <key path> <json>: one import. An
# empty JSON removes the entry; one already gone counts as done.
settings_hotkey_set() {
  defaults export "$2" "$1" || return 1
  _settings_hotkey_stage "$1" "$3" "$4" || return 1
  defaults import "$2" "$1"
}

settings_hotkey_put() {
  local copy rc=0
  copy=$(mktemp) || return 1
  settings_hotkey_set "$copy" "$@" || rc=$?
  rm -f -- "$copy"
  return "$rc"
}

# _settings_label <key>: sets REPLY to the name shown to the user.
_settings_label() {
  case $1 in
    reduceMotion | ReduceMotionEnabled) REPLY="Reduce motion" ;;
    AppleSymbolicHotKeys.*) REPLY="Ctrl 1–6" ;;
    mru-spaces) REPLY="Spaces order" ;;
    AppleSpacesSwitchOnActivate) REPLY="Switching to an app's desktop" ;;
    EnableTiledWindowMargins) REPLY="Window margins" ;;
    StandardHideWidgets | StageManagerHideWidgets) REPLY="Desktop widgets" ;;
    show-recents) REPLY="Suggested and recent apps" ;;
    autohide) REPLY="Dock auto-hide" ;;
    Clicking | com.apple.mouse.tapBehavior) REPLY="Tap to click" ;;
    Dragging | DragLock | TrackpadThreeFingerDrag) REPLY="Tap to drag" ;;
    sleep) REPLY="Stay awake on charger" ;;
    *) REPLY=$1 ;;
  esac
}

# settings_label <key>: the name shown to the user.
settings_label() {
  _settings_label "$1"
  printf '%s\n' "$REPLY"
}

settings_recorded() {
  settings_before "$1" "$2" > /dev/null
}

# settings_note <domain> <key> <before>: after a successful write, tell the
# user it was put back, or record the value from before omamac. The record
# gets a line only after the first successful write and is never rewritten,
# so uninstall can put that first value back.
settings_note() {
  local label
  if settings_recorded "$1" "$2"; then
    # Once per label per run (Reduce motion is two keys, Tap to click three).
    _settings_label "$2"
    label=$REPLY
    [ -z "${_SETTINGS_PUT_BACK_SEEN[$label]:-}" ] || return 0
    _SETTINGS_PUT_BACK_SEEN[$label]=1
    ui_info "Put back: $label"
  else
    mkdir -p "$OMAMAC_STATE_DIR"
    printf '%s\t%s\t%s\n' "$1" "$2" "${3// /$'\t'}" >> "$OMAMAC_SETTINGS_RECORD"
  fi
}

# _settings_apply_hotkeys <line>…: batch all com.apple.symbolichotkeys writes
# into ONE defaults export and at most ONE defaults import.
_settings_apply_hotkeys() {
  local copy line d k t v i j rc=0
  local p_keys=() p_cur=()
  copy=$(mktemp) || return 1
  if ! defaults export com.apple.symbolichotkeys "$copy"; then
    rm -f -- "$copy"
    return 1
  fi
  for line in "$@"; do
    read -r d k t v <<< "$line"
    OMAMAC_STEP="setting $k in $d"
    if ! _settings_hotkey_inspect "$copy" "$k"; then
      rm -f -- "$copy"; return 1
    fi
    ! settings_same "$REPLY" "$t" "$v" || continue
    p_keys+=("$k")
    p_cur+=("$REPLY")
    _settings_hotkey_json "$v"
    if ! _settings_hotkey_stage "$copy" "$k" "$REPLY"; then
      rm -f -- "$copy"; return 1
    fi
  done
  if [ "${#p_keys[@]}" -eq 0 ]; then
    rm -f -- "$copy"
    return 0
  fi
  OMAMAC_STEP="setting ${p_keys[0]} in com.apple.symbolichotkeys"
  defaults import com.apple.symbolichotkeys "$copy" || rc=$?
  rm -f -- "$copy"
  [ "$rc" -eq 0 ] || return "$rc"
  settings_changed com.apple.symbolichotkeys
  for i in "${!p_keys[@]}"; do
    if ! settings_note com.apple.symbolichotkeys "${p_keys[$i]}" "${p_cur[$i]}"; then
      # No record line, no change: put the changed hotkeys back.
      for ((j = 0; j < ${#p_keys[@]}; j++)); do
        settings_restore com.apple.symbolichotkeys "${p_keys[$j]}" "${p_cur[$j]}" || true
      done
      return 1
    fi
  done
}

# settings_one <domain> <key> <type> <value>: make the key the wanted value.
# Returns 3 when the domain is protected.
settings_one() {
  local d=$1 k=$2 t=$3 v=$4 cur rc=0
  OMAMAC_STEP="setting $k in $d"
  if [ "$d" = pmset:ac ]; then _settings_label "$k"; OMAMAC_STEP="setting $REPLY"; fi
  cur=$(settings_read "$d" "$k") || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  ! settings_same "$cur" "$t" "$v" || return 0
  settings_write "$d" "$k" "$t" "$v" || return $?
  settings_changed "$d"
  # No record line, no change: uninstall could not put the value back.
  settings_note "$d" "$k" "$cur" || { settings_restore "$d" "$k" "$cur"; return 1; }
}

# settings_changed <domain>: note what reloads once the keys are written.
settings_changed() {
  case $1 in
    com.apple.dock | NSGlobalDomain) SETTINGS_DOCK=1 ;;
    # The shortcuts and the trackpad: read again through activateSettings.
    com.apple.symbolichotkeys | com.apple.AppleMultitouchTrackpad | com.apple.driver.AppleBluetoothMultitouch.trackpad | currentHost:NSGlobalDomain) SETTINGS_ACTIVATE=1 ;;
  esac
}

# settings_restore <domain> <key> <before>: undo one write. A key that is
# already gone counts as done. Returns 3 when the domain is protected, 1 on
# any other error.
settings_restore() {
  local t v out
  if [ "$1" = pmset:ac ]; then
    # Nothing to put back, or already back: no password asked.
    [ "$3" != absent ] || return 0
    [ "$(settings_pmset_read "$2")" != "$3" ] || return 0
    read -r t v <<< "$3"
    settings_write "$1" "$2" "$t" "$v"
  elif [ "$3" = absent ] && [ "$1" = com.apple.symbolichotkeys ]; then
    settings_hotkey_put "$1" "$2" ''
  elif [ "$3" = absent ]; then
    if ! out=$(settings_defaults delete "$1" "$2" 2>&1); then
      case $out in
        *'Could not write domain'*) return 3 ;;
        *'does not exist'* | *'Could not find key'* | *'not found'*) ;;
        *) echo "$out" >&2; return 1 ;;
      esac
    fi
  else
    read -r t v <<< "$3"
    settings_write "$1" "$2" "$t" "$v"
  fi
}

# settings_unit <line>...: keys that only work together (Reduce motion). If
# any is refused, none stays changed and none is recorded. Returns 3 then.
settings_unit() {
  local lines=("$@") i j rc=0 d k t v
  local cur=() written=()
  OMAMAC_STEP='setting Reduce motion'
  for i in "${!lines[@]}"; do
    read -r d k t v <<< "${lines[$i]}"
    cur[i]=$(settings_read "$d" "$k") || return $?
  done
  for i in "${!lines[@]}"; do
    read -r d k t v <<< "${lines[$i]}"
    ! settings_same "${cur[$i]}" "$t" "$v" || continue
    rc=0
    settings_write "$d" "$k" "$t" "$v" || rc=$?
    if [ "$rc" -ne 0 ]; then
      for j in "${!written[@]}"; do
        read -r d k _ <<< "${lines[$j]}"
        settings_restore "$d" "$k" "${cur[$j]}" || return 1
      done
      return "$rc"
    fi
    written[i]=1
  done
  for i in "${!written[@]}"; do
    read -r d k _ <<< "${lines[$i]}"
    if ! settings_note "$d" "$k" "${cur[$i]}"; then
      # No record line, no change: put every key of the unit back.
      for j in "${!written[@]}"; do
        read -r d k _ <<< "${lines[$j]}"
        settings_restore "$d" "$k" "${cur[$j]}" || true
      done
      return 1
    fi
  done
}

# settings_apply [<answer>…]: set the answers that are yes; with none named,
# all eight. A full run says a ✓ row per answer; omamac configure, which names
# one, says its own.
settings_apply() {
  local answer line d k t v rc unit=() hotkeys=() answers=("$@")
  SETTINGS_REFUSED=0
  SETTINGS_DOCK=0
  SETTINGS_ACTIVATE=0
  _SETTINGS_PUT_BACK_SEEN=()
  [ "${#answers[@]}" -gt 0 ] || answers=("${SETTINGS_ANSWERS[@]}")
  for answer in "${answers[@]}"; do
    [ "${CHOICES[$answer]:-}" = yes ] || continue
    unit=() hotkeys=()
    local -n _answer_keys="SETTINGS_KEYS_$answer"
    for line in "${_answer_keys[@]}"; do
      read -r d k t v <<< "$line"
      case $d in
        com.apple.universalaccess | com.apple.Accessibility) unit+=("$line"); continue ;;
        com.apple.symbolichotkeys) hotkeys+=("$line"); continue ;;
      esac
      settings_one "$d" "$k" "$t" "$v" || { settings_reload; return 1; }
    done
    if [ "${#hotkeys[@]}" -gt 0 ]; then
      _settings_apply_hotkeys "${hotkeys[@]}" || { settings_reload; return 1; }
    fi
    if [ "${#unit[@]}" -gt 0 ]; then
      rc=0
      settings_unit "${unit[@]}" || rc=$?
      if [ "$rc" -eq 3 ]; then
        # A protected domain is not a failure.
        SETTINGS_REFUSED=1
        ui_info "Turn on Reduce motion: search for Reduce motion in System Settings."
      elif [ "$rc" -ne 0 ]; then
        settings_reload
        return 1
      fi
    fi
    if [ "$answer" = dock ]; then dock_apply || { settings_reload; return 1; }; fi
    [ "$#" -gt 0 ] || ui_ok "${QUESTION_TITLE[$answer]}"
  done
  settings_reload
}

# settings_reload: make what was written take effect, once per run.
settings_reload() {
  settings_activate
  settings_dock_restart
}

settings_activate() {
  [ "$SETTINGS_ACTIVATE" -eq 1 ] || return 0
  # Without this, macOS reads the shortcuts and Tap to click only at the next
  # login. It is a private tool, so its absence or failure is only logged.
  if [ -x "$OMAMAC_ACTIVATE_SETTINGS" ]; then
    "$OMAMAC_ACTIVATE_SETTINGS" -u >> "${OMAMAC_LOG:-/dev/null}" 2>&1 || echo "settings: activateSettings -u failed" >> "${OMAMAC_LOG:-/dev/null}"
  else
    echo "settings: no $OMAMAC_ACTIVATE_SETTINGS; the shortcuts and Tap to click work after the next login" >> "${OMAMAC_LOG:-/dev/null}"
  fi
}

settings_dock_restart() {
  [ "$SETTINGS_DOCK" -eq 1 ] || return 0
  local step=$OMAMAC_STEP
  OMAMAC_STEP='restarting the Dock'
  # The Dock is not running in a session without a desktop; nothing to restart.
  killall Dock 2>> "${OMAMAC_LOG:-/dev/null}" || true
  # Keep the failed step's name for the caller's ERR trap.
  OMAMAC_STEP=$step
}

# settings_retire_drag: after choices_load, undo what three-finger drag alone
# changed (the swipes it moved to four fingers), turn a yes into tap to drag,
# and save the answers without the old line. Dragging and three-finger drag's
# own switch keep their record lines: tap to drag sets the same keys, so
# turning it off still puts back the values from before omamac.
settings_retire_drag() {
  local d k before rc=0
  [ -n "$CHOICES_RETIRED_DRAG" ] || return 0
  OMAMAC_STEP='putting back the three-finger swipes'
  SETTINGS_ACTIVATE=0
  SETTINGS_DOCK=0
  for d in com.apple.AppleMultitouchTrackpad com.apple.driver.AppleBluetoothMultitouch.trackpad; do
    for k in TrackpadThreeFingerHorizSwipeGesture TrackpadThreeFingerVertSwipeGesture \
      TrackpadFourFingerHorizSwipeGesture TrackpadFourFingerVertSwipeGesture; do
      before=$(settings_before "$d" "$k") || continue
      settings_restore "$d" "$k" "$before" || return 1
      settings_changed "$d"
      settings_drop "$d" "$k"
    done
  done
  settings_reload
  if [ "$CHOICES_RETIRED_DRAG" = yes ] && [ -z "${CHOICES[tap_to_drag]+set}" ]; then
    CHOICES[tap_to_drag]=yes
    ui_info "Three-finger drag is now tap to drag; your three-finger swipes are back. Turn it off: omamac configure tap-to-drag off"
  fi
  OMAMAC_STEP='saving your answers'
  choices_save "$OMAMAC_CHOICES_FILE" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  CHOICES_RETIRED_DRAG=''
}

# settings_what <answer-key>: what uninstall puts back, for its box.
settings_what() {
  case $1 in
    desktops) echo "your earlier Spaces, app-switching, Ctrl 1–6 and Reduce motion settings" ;;
    desktop_widgets) echo "your earlier desktop-widget settings" ;;
    dock_autohide) echo "your earlier Dock auto-hide setting" ;;
    tap_to_click) echo "your earlier Tap to click setting" ;;
    tap_to_drag) echo "your earlier dragging setting" ;;
    stay_awake) echo "your earlier sleep-on-charger setting" ;;
    *) echo "your earlier window-margin setting" ;;
  esac
}

# settings_before <domain> <key>: the recorded value, "absent" or "<type> <value>".
# Returns 1 when the key is not recorded.
settings_before() {
  local d k rest
  [ -f "$OMAMAC_SETTINGS_RECORD" ] || return 1
  while IFS=$'\t' read -r d k rest; do
    if [ "$d $k" = "$1 $2" ]; then
      echo "${rest//$'\t'/ }"
      return 0
    fi
  done < "$OMAMAC_SETTINGS_RECORD"
  return 1
}

# settings_drop <domain> <key>: take the key's line out of the record; the
# record goes with its last line.
settings_drop() {
  local d k rest tmp
  tmp=$(mktemp "$OMAMAC_SETTINGS_RECORD.XXXXXX")
  while IFS=$'\t' read -r d k rest; do
    [ "$d $k" = "$1 $2" ] || printf '%s\t%s\t%s\n' "$d" "$k" "$rest"
  done < "$OMAMAC_SETTINGS_RECORD" > "$tmp"
  if [ -s "$tmp" ]; then mv -- "$tmp" "$OMAMAC_SETTINGS_RECORD"; else rm -f -- "$tmp" "$OMAMAC_SETTINGS_RECORD"; fi
}

# _settings_drop_many <domain:key>…: remove several keys from the record in one rewrite.
_settings_drop_many() {
  local d k rest tmp key
  local -A drop=()
  [ -f "$OMAMAC_SETTINGS_RECORD" ] || return 0
  for key in "$@"; do drop[$key]=1; done
  tmp=$(mktemp "$OMAMAC_SETTINGS_RECORD.XXXXXX")
  while IFS=$'\t' read -r d k rest; do
    [ -n "${drop[$d:$k]:-}" ] || printf '%s\t%s\t%s\n' "$d" "$k" "$rest"
  done < "$OMAMAC_SETTINGS_RECORD" > "$tmp"
  if [ -s "$tmp" ]; then mv -- "$tmp" "$OMAMAC_SETTINGS_RECORD"; else rm -f -- "$tmp" "$OMAMAC_SETTINGS_RECORD"; fi
}

# _settings_uninstall_hotkeys <key>…: batch all recorded hotkey restores into
# ONE defaults export and ONE defaults import, then drop their record lines.
_settings_uninstall_hotkeys() {
  local copy k before t v rc=0 staged=() drop_keys=()
  for k in "$@"; do
    before=$(settings_before com.apple.symbolichotkeys "$k") || continue
    staged+=("$k"$'\x1f'"$before")
    drop_keys+=("com.apple.symbolichotkeys:$k")
  done
  [ "${#staged[@]}" -gt 0 ] || return 0
  OMAMAC_STEP="putting back Ctrl 1–6"
  copy=$(mktemp) || return 1
  if ! defaults export com.apple.symbolichotkeys "$copy"; then
    rm -f -- "$copy"; return 1
  fi
  local entry
  for entry in "${staged[@]}"; do
    k=${entry%%$'\x1f'*} before=${entry#*$'\x1f'}
    if [ "$before" = absent ]; then
      _settings_hotkey_stage "$copy" "$k" '' || { rm -f -- "$copy"; return 1; }
    else
      read -r t v <<< "$before"
      if [ "$t" = hotkey ]; then _settings_hotkey_json "$v"; v=$REPLY; fi
      _settings_hotkey_stage "$copy" "$k" "$v" || { rm -f -- "$copy"; return 1; }
    fi
  done
  defaults import com.apple.symbolichotkeys "$copy" || rc=$?
  rm -f -- "$copy"
  [ "$rc" -eq 0 ] || return "$rc"
  settings_changed com.apple.symbolichotkeys
  _settings_drop_many "${drop_keys[@]}"
}

# settings_uninstall <answer-key>: put each recorded key of that answer back,
# dropping its line right after, so a failure halfway leaves the rest recorded
# and a rerun finishes. A protected domain is not a failure: its lines are
# dropped and the user is told to do it by hand.
settings_uninstall() {
  local line d k t v before rc refused=0 unit_recorded=0 hotkey_keys=()
  local -n _answer_keys="SETTINGS_KEYS_$1"
  SETTINGS_DOCK=0
  SETTINGS_ACTIVATE=0
  for line in "${_answer_keys[@]}"; do
    read -r d k t v <<< "$line"
    if [ "$d" = com.apple.symbolichotkeys ]; then hotkey_keys+=("$k"); continue; fi
    before=$(settings_before "$d" "$k") || continue
    case $d in com.apple.universalaccess | com.apple.Accessibility) unit_recorded=1 ;; esac
    _settings_label "$k"
    OMAMAC_STEP="putting back $REPLY"
    case $d in
      com.apple.universalaccess | com.apple.Accessibility)
        # One unit: once one key is refused, the other is left alone too.
        if [ "$refused" -eq 1 ]; then settings_drop "$d" "$k"; continue; fi ;;
    esac
    rc=0
    settings_restore "$d" "$k" "$before" || rc=$?
    if [ "$rc" -eq 3 ]; then
      refused=1
      ui_info "Turn off Reduce motion: search for Reduce motion in System Settings."
    elif [ "$rc" -ne 0 ]; then
      settings_reload
      return 1
    else
      settings_changed "$d"
    fi
    settings_drop "$d" "$k"
  done
  if [ "${#hotkey_keys[@]}" -gt 0 ]; then
    _settings_uninstall_hotkeys "${hotkey_keys[@]}" || { settings_reload; return 1; }
  fi
  settings_reload
  if [ "$1" = desktops ] && [ "$unit_recorded" -eq 0 ]; then
    ui_info "omamac didn't change Reduce motion; if you turned it on yourself, search for Reduce motion in System Settings."
  fi
}

# settings_check <answer-key>: sets SETTINGS_UNMET to the names of the keys that
# no longer hold the wanted value, and SETTINGS_REFUSED to 1 when a protected
# domain can't be read (that key is left out). Not run in a subshell.
# Also sets SETTINGS_STATE, how the setting is on this Mac now: "on", "off",
# "partly on" (some of its keys) or "can't read". For the state, an unset key
# holds macOS's default, and a key at its default never makes a setting partly on.
# Batches all com.apple.symbolichotkeys checks into a single defaults export.
settings_check() {
  local line d k t v cur rc label hotkey_copy='' default some=0 unset=0 unread=0
  local -n _answer_keys="SETTINGS_KEYS_$1"
  local -A unmet_seen=()
  SETTINGS_UNMET=()
  SETTINGS_REFUSED=0
  for line in "${_answer_keys[@]}"; do
    read -r d k t v <<< "$line"
    rc=0
    if [ "$d" = com.apple.symbolichotkeys ]; then
      if [ -z "$hotkey_copy" ]; then
        hotkey_copy=$(mktemp) || rc=1
        [ "$rc" -ne 0 ] || defaults export com.apple.symbolichotkeys "$hotkey_copy" 2>/dev/null || rc=1
      fi
      if [ "$rc" -eq 0 ]; then
        _settings_hotkey_inspect "$hotkey_copy" "$k" || rc=$?
        cur=$REPLY
      fi
    else
      cur=$(settings_read "$d" "$k" 2>/dev/null) || rc=$?
    fi
    [ "$rc" -eq 0 ] || unread=1
    if [ "$rc" -eq 3 ]; then
      SETTINGS_REFUSED=1
      continue
    fi
    default=0
    [[ $SETTINGS_MACOS_DEFAULT != *" $k "* ]] || default=1
    if [ "$rc" -eq 0 ] && settings_same "$cur" "$t" "$v"; then
      [ "$default" -eq 1 ] || some=1
      continue
    fi
    [ "$default" -eq 1 ] && [ "$rc" -eq 0 ] && [ "$cur" = absent ] || unset=1
    _settings_label "$k"
    label=$REPLY
    [ -n "${unmet_seen[$label]:-}" ] || { unmet_seen[$label]=1; SETTINGS_UNMET+=("$label"); }
  done
  [ -z "$hotkey_copy" ] || rm -f -- "$hotkey_copy"
  if [ "$unread" -eq 1 ]; then SETTINGS_STATE="can't read"
  elif [ "$unset" -eq 0 ]; then SETTINGS_STATE=on
  elif [ "$some" -eq 1 ]; then SETTINGS_STATE='partly on'
  else SETTINGS_STATE=off
  fi
}
