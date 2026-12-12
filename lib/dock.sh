# shellcheck shell=bash disable=SC2034 # OMAMAC_STEP is read by the caller's ERR trap; SETTINGS_DOCK by settings_dock_restart
# The Dock cleanup behind the `dock` answer: Apple's apps and Downloads leave
# the Dock once, and omamac pins nothing (apps open from Spotlight). Sourced
# after lib/core.sh, lib/apps.sh and lib/settings.sh.
# One export to a copy, plutil edits, one import: the Dock is written once.
# The copy is read with `plutil -extract … raw`, never as JSON: the Dock's
# plist holds data and dates.

# The apps Apple puts in /Applications on a new Mac.
DOCK_APPLE_IDS=' com.apple.iWork.Keynote com.apple.iWork.Numbers com.apple.iWork.Pages com.apple.iMovieApp com.apple.garageband10 '

# _dock_url <path>: sets REPLY to the URL the Dock keeps for a file.
_dock_url() { REPLY="file://${1// /%20}/"; }

# dock_url <path>: the URL the Dock keeps for a file.
dock_url() { _dock_url "$1"; printf '%s\n' "$REPLY"; }

# dock_get <file> <keypath>: the value; an array gives its count. Returns 1
# when the key is missing.
dock_get() { plutil -extract "$2" raw "$1" 2> /dev/null; }

# _dock_with_copy <fn> [args…]: run <fn> <temp-file> [args…] and always clean up
# the temp file afterwards.
_dock_with_copy() {
  local fn=$1 copy rc=0
  shift
  copy=$(mktemp) || return 1
  "$fn" "$copy" "$@" || rc=$?
  rm -f -- "$copy"
  return "$rc"
}

# dock_apple <file> <index>: succeeds when that persistent-apps tile is Apple's.
# Short-circuits on file:///System/* to avoid a second plutil call per tile.
# A tile with neither key (a spacer) is the user's.
dock_apple() {
  local url id
  url=$(dock_get "$1" "persistent-apps.$2.tile-data.file-data._CFURLString") || url=''
  [[ $url != file:///System/* ]] || return 0
  id=$(dock_get "$1" "persistent-apps.$2.tile-data.bundle-identifier") || id=''
  [[ -n $id && $DOCK_APPLE_IDS == *" $id "* ]]
}

# dock_clean <file>: remove Apple's tiles and the Downloads tile, highest
# index first so the others keep theirs.
dock_clean() {
  local f=$1 n i downloads
  _dock_url "$HOME/Downloads"
  downloads=$REPLY
  n=$(dock_get "$f" persistent-apps) || n=0
  for ((i = n - 1; i >= 0; i--)); do
    if dock_apple "$f" "$i"; then plutil -remove "persistent-apps.$i" "$f" || return 1; fi
  done
  n=$(dock_get "$f" persistent-others) || n=0
  for ((i = n - 1; i >= 0; i--)); do
    if [ "$(dock_get "$f" "persistent-others.$i.tile-data.file-data._CFURLString")" = "$downloads" ]; then
      plutil -remove "persistent-others.$i" "$f" || return 1
    fi
  done
}

# _dock_remove_urls <file> <url>…: remove every persistent-apps tile matching
# any of <url>… in a single reverse pass (O(N) instead of O(A * N)). Sets REPLY
# to how many tiles were removed.
_dock_remove_urls() {
  local f=$1 n i u tile_url removed=0
  local -A drop=()
  shift
  for u in "$@"; do drop[$u]=1; done
  n=$(dock_get "$f" persistent-apps) || n=0
  for ((i = n - 1; i >= 0; i--)); do
    tile_url=$(dock_get "$f" "persistent-apps.$i.tile-data.file-data._CFURLString") || continue
    if [ -n "${drop[$tile_url]:-}" ]; then
      plutil -remove "persistent-apps.$i" "$f" || return 1
      removed=$((removed + 1))
    fi
  done
  REPLY=$removed
}

# dock_remove_url <file> <url>: remove every persistent-apps tile with that URL,
# highest index first. Prints how many went.
dock_remove_url() {
  _dock_remove_urls "$1" "$2" || return 1
  printf '%s\n' "$REPLY"
}

# dock_retire_added <copy>: dock-added lists the apps an earlier omamac pinned
# or found pinned. Each one not in the record's Dock was omamac's: its tiles
# go in one reverse pass. Import only when one went, then forget the list.
dock_retire_added() {
  local copy=$1 app url n i drop_urls=()
  local -A mine=()
  n=$(dock_get "$OMAMAC_DOCK_RECORD" persistent-apps) || n=0
  for ((i = 0; i < n; i++)); do
    url=$(dock_get "$OMAMAC_DOCK_RECORD" "persistent-apps.$i.tile-data.file-data._CFURLString") || continue
    mine[$url]=1
  done
  while IFS= read -r app; do
    [ -n "$app" ] || continue
    _dock_url "$OMAMAC_APPLICATIONS/$app"
    [ -z "${mine[$REPLY]:-}" ] || continue
    drop_urls+=("$REPLY")
  done < "$OMAMAC_DOCK_ADDED"
  if [ "${#drop_urls[@]}" -gt 0 ]; then
    defaults export com.apple.dock "$copy" || return 1
    _dock_remove_urls "$copy" "${drop_urls[@]}" || return 1
    if [ "$REPLY" -gt 0 ]; then
      defaults import com.apple.dock "$copy" || return 1
      SETTINGS_DOCK=1
    fi
  fi
  rm -f -- "$OMAMAC_DOCK_ADDED"
}

# dock_first_clean <copy>: save the Dock as the record, clean the copy and
# import it. Each command is checked: errexit is off in a function called with ||.
dock_first_clean() {
  local copy=$1 tmp
  defaults export com.apple.dock "$copy" || return 1
  mkdir -p "$OMAMAC_STATE_DIR" || return 1
  # Written once, before any change, so uninstall can put this Dock back.
  # Temp file then mv, so the record is never half-written; the mv stays
  # before the import, or a cleaned Dock could be saved as the "before" Dock.
  tmp=$(mktemp "$OMAMAC_DOCK_RECORD.XXXXXX") || return 1
  if ! { cp -- "$copy" "$tmp" && mv -- "$tmp" "$OMAMAC_DOCK_RECORD"; }; then
    rm -f -- "$tmp"
    return 1
  fi
  if ! { dock_clean "$copy" && defaults import com.apple.dock "$copy"; }; then
    # No change made: the next run starts over.
    rm -f -- "$OMAMAC_DOCK_RECORD"
    return 1
  fi
  SETTINGS_DOCK=1
  # A list from an earlier cleanup that was put back would mean nothing now.
  rm -f -- "$OMAMAC_DOCK_ADDED"
}

# dock_edit <copy>: the Dock step, on a temp file the caller removes. The first
# run cleans; a later one only retires an old dock-added.
dock_edit() {
  if [ ! -f "$OMAMAC_DOCK_RECORD" ]; then
    dock_first_clean "$1"
  elif [ -f "$OMAMAC_DOCK_ADDED" ]; then
    dock_retire_added "$1"
  fi
}

# dock_apply: clean the Dock on the first run with dock=yes. Sets
# SETTINGS_DOCK=1 when it imports.
dock_apply() {
  [ "${CHOICES[dock]:-}" = yes ] || return 0
  OMAMAC_STEP='cleaning up the Dock'
  _dock_with_copy dock_edit
}

# dock_put_back <copy>: the Dock with the record's two arrays, imported. A key
# the record lacks is removed.
dock_put_back() {
  local f=$1 key xml
  # A damaged record reads as no arrays, which would empty the Dock.
  if ! plutil -lint -s "$OMAMAC_DOCK_RECORD" > /dev/null 2>&1; then
    ui_fail "omamac's saved Dock (~/.local/state/omamac/dock-before.plist) is damaged, so your Dock was left as it is."
    ui_fail "Fix: delete that file, then run omamac configure dock off again."
    return 1
  fi
  defaults export com.apple.dock "$f" || return 1
  for key in persistent-apps persistent-others; do
    if dock_get "$f" "$key" > /dev/null; then plutil -remove "$key" "$f" || return 1; fi
    xml=$(plutil -extract "$key" xml1 -o - "$OMAMAC_DOCK_RECORD" 2> /dev/null) || continue
    plutil -insert "$key" -xml "$xml" "$f" || return 1
  done
  defaults import com.apple.dock "$f"
}

# dock_restore: put the Dock back as the record has it and restart it, then
# forget the record and any old dock-added. No record: only a stale dock-added goes.
dock_restore() {
  # A stale list would make a later fresh cleanup skip apps.
  [ -f "$OMAMAC_DOCK_RECORD" ] || { rm -f -- "$OMAMAC_DOCK_ADDED"; return 0; }
  OMAMAC_STEP='putting the Dock back'
  _dock_with_copy dock_put_back || return
  SETTINGS_DOCK=1
  # Here, not later: settings_uninstall starts with SETTINGS_DOCK=0.
  settings_dock_restart
  rm -f -- "$OMAMAC_DOCK_RECORD" "$OMAMAC_DOCK_ADDED"
}

# dock_take_out <copy> <app>: remove every tile of the app, import when one went.
dock_take_out() {
  local f=$1
  defaults export com.apple.dock "$f" || return 1
  _dock_url "$OMAMAC_APPLICATIONS/$2"
  _dock_remove_urls "$f" "$REPLY" || return 1
  [ "$REPLY" -gt 0 ] || return 0
  defaults import com.apple.dock "$f" || return 1
  SETTINGS_DOCK=1
  settings_dock_restart
}

# dock_remove_app <file name> <label>: take an uninstalled app's tile out of
# the Dock when omamac cleans it, so no dead tile is left.
dock_remove_app() {
  [ "${CHOICES[dock]:-}" = yes ] || return 0
  OMAMAC_STEP="taking $2 out of the Dock"
  _dock_with_copy dock_take_out "$1"
}
