load helpers/common
load helpers/dock

setup() {
  setup_sandbox
  RECORD="$HOME/.local/state/omamac/dock-before.plist"
  ADDED="$HOME/.local/state/omamac/dock-added"
  PLIST="$T_DEFAULTS_DIR/com.apple.dock.plist"
  APPS="$OMAMAC_TEST_APPLICATIONS"
  mkdir -p "$APPS/Ghostty.app" "$APPS/VLC.app"
  CHOOSE='CHOICES[dock]=yes; CHOICES[apps_media]=vlc'
}

# in_lib <code>: run bash 5 code with the settings and Dock steps loaded.
in_lib() {
  run "$BASH5" -c "set -Eeuo pipefail
    export OMAMAC_CHECKOUT='$REPO_ROOT'
    for f in paths ui questions choices core apps settings dock; do source '$REPO_ROOT/lib/'\$f.sh; done
    trap 'echo \"FAILED: \$OMAMAC_STEP\"' ERR
    $1"
}

# url <app>: the URL of an app in the fake Applications.
url() { echo "file://${APPS// /%20}/${1// /%20}/"; }

count() { grep -c "^$1" "$STUB_LOG" || true; }

@test "a first run cleans the Dock and adds nothing" {
  dock_seed file:///System/Applications/Mail.app/ \
    file:///System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/ \
    'file:///Applications/Keynote.app/|com.apple.iWork.Keynote' \
    file:///Applications/Things.app/ spacer \
    -- "file://$HOME/Downloads/" file:///Users/x/Projects/
  cp "$PLIST" "$BATS_TEST_TMPDIR/seeded.plist"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = "file:///Applications/Things.app/
spacer" ]
  [ "$(dock_urls persistent-others)" = file:///Users/x/Projects/ ]
  cmp "$RECORD" "$BATS_TEST_TMPDIR/seeded.plist"
  [ ! -e "$ADDED" ]
  [ "$(count 'defaults import com.apple.dock')" -eq 1 ]
  [ "$(count 'killall Dock')" -eq 1 ]
}

@test "a second run changes nothing" {
  dock_seed file:///Applications/Things.app/
  in_lib "$CHOOSE; settings_apply"
  cp "$PLIST" "$BATS_TEST_TMPDIR/after.plist"
  : > "$STUB_LOG"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ "$(count 'defaults import')" -eq 0 ]
  [ "$(count killall)" -eq 0 ]
  cmp "$PLIST" "$BATS_TEST_TMPDIR/after.plist"
}

@test "a pin made after the cleanup stays" {
  in_lib "$CHOOSE; settings_apply"
  user_tile persistent-apps "$(url VLC.app)"
  : > "$STUB_LOG"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = "$(url VLC.app)" ]
  [ "$(count 'defaults import')" -eq 0 ]
}

@test "a Dock without either array" {
  dock_seed
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ -z "$(dock_urls persistent-apps)" ]
  [ -z "$(dock_urls persistent-others)" ]
}

@test "a failed import removes the record; the next run cleans up" {
  dock_seed file:///System/Applications/Mail.app/
  T_DEFAULTS_FAIL=com.apple.dock:import in_lib "$CHOOSE; settings_apply"
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED: cleaning up the Dock"* ]]
  [ ! -e "$RECORD" ]
  [ "$(dock_urls persistent-apps)" = file:///System/Applications/Mail.app/ ]
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ -f "$RECORD" ]
  [ -z "$(dock_urls persistent-apps)" ]
}

@test "the copy is removed" {
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  T_DEFAULTS_FAIL=com.apple.dock:import in_lib "rm -f '$RECORD'; $CHOOSE; settings_apply"
  [ "$status" -ne 0 ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "dock=no: the Dock is not read" {
  in_lib 'CHOICES[dock]=no; CHOICES[apps_media]=vlc; settings_apply'
  [ "$status" -eq 0 ]
  [ "$(count 'defaults export')" -eq 0 ]
  [ ! -e "$RECORD" ]
}

# user_tile <array> <url>: a tile the user adds after the cleanup.
user_tile() {
  plutil -extract "$1" raw "$PLIST" > /dev/null 2>&1 || plutil -insert "$1" -array "$PLIST"
  plutil -insert "$1" -xml "$(dock_tile file-tile "$2")" -append "$PLIST"
}

# old_omamac <before-url>… -- <pinned-url>… -- <dock-added line>…: the state an
# omamac from before 2026-11-29 left: the record holds the first URLs, the
# Dock holds them and the pinned ones, and dock-added lists the lines.
old_omamac() {
  local -a before=() pinned=() lines=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do before+=("$1"); shift; done
  shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do pinned+=("$1"); shift; done
  shift
  lines=("$@")
  dock_seed "${before[@]}"
  mkdir -p "$(dirname "$RECORD")"
  cp "$PLIST" "$RECORD"
  local u
  for u in "${pinned[@]}"; do user_tile persistent-apps "$u"; done
  printf '%s\n' "${lines[@]}" > "$ADDED"
}

@test "retire removes omamac's tiles and keeps the user's" {
  mkdir -p "$APPS/Visual Studio Code.app"
  old_omamac file:///Applications/Things.app/ "$(url VLC.app)" \
    -- "$(url Ghostty.app)" "$(url 'Visual Studio Code.app')" "$(url Ghostty.app)" \
    -- VLC.app Ghostty.app 'Visual Studio Code.app'
  : > "$STUB_LOG"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = "file:///Applications/Things.app/
$(url VLC.app)" ]
  [ ! -e "$ADDED" ]
  [ "$(count 'defaults import com.apple.dock')" -eq 1 ]
  [ "$(count 'killall Dock')" -eq 1 ]
}

@test "retire with nothing to remove imports nothing" {
  old_omamac file:///Applications/Things.app/ -- -- Spotify.app
  : > "$STUB_LOG"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ ! -e "$ADDED" ]
  [ "$(count 'defaults import')" -eq 0 ]
}

@test "retire: a failed import keeps dock-added" {
  old_omamac file:///Applications/Things.app/ -- "$(url Ghostty.app)" -- Ghostty.app
  T_DEFAULTS_FAIL=com.apple.dock:import in_lib "$CHOOSE; settings_apply"
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED: cleaning up the Dock"* ]]
  [ "$(cat "$ADDED")" = Ghostty.app ]
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = file:///Applications/Things.app/ ]
  [ ! -e "$ADDED" ]
}

@test "a fresh run with a stale dock-added deletes it" {
  dock_seed file:///System/Applications/Mail.app/
  mkdir -p "$(dirname "$ADDED")"
  echo VLC.app > "$ADDED"
  in_lib "$CHOOSE; settings_apply"
  [ "$status" -eq 0 ]
  [ -z "$(dock_urls persistent-apps)" ]
  [ ! -e "$ADDED" ]
  [ "$(count 'defaults import com.apple.dock')" -eq 1 ]
}

@test "dock_restore puts both arrays back; a tile added since goes" {
  dock_seed file:///System/Applications/Mail.app/ file:///Applications/Things.app/ \
    -- "file://$HOME/Downloads/" file:///Users/x/Projects/
  apps=$(dock_urls persistent-apps)
  others=$(dock_urls persistent-others)
  in_lib "$CHOOSE; settings_apply"
  user_tile persistent-apps file:///Applications/New.app/
  : > "$STUB_LOG"
  in_lib "$CHOOSE; dock_restore"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = "$apps" ]
  [ "$(dock_urls persistent-others)" = "$others" ]
  [ ! -e "$RECORD" ]
  [ ! -e "$ADDED" ]
  [ "$(count 'defaults import com.apple.dock')" -eq 1 ]
  [ "$(count 'killall Dock')" -eq 1 ]
}

@test "dock_restore removes an array the record lacks" {
  dock_seed file:///Applications/Things.app/
  in_lib "$CHOOSE; settings_apply"
  user_tile persistent-others file:///Users/x/Projects/
  in_lib "$CHOOSE; dock_restore"
  [ "$status" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = file:///Applications/Things.app/ ]
  ! plutil -extract persistent-others raw "$PLIST"
}

@test "dock_restore with no record does nothing" {
  in_lib "$CHOOSE; dock_restore"
  [ "$status" -eq 0 ]
  [ "$(count 'defaults export')" -eq 0 ]
}

@test "dock_restore with no record drops a stale dock-added" {
  mkdir -p "$(dirname "$ADDED")"
  echo VLC.app > "$ADDED"
  in_lib "$CHOOSE; dock_restore"
  [ "$status" -eq 0 ]
  [ ! -e "$ADDED" ]
}

@test "dock_restore: a failed import keeps the record" {
  dock_seed file:///Applications/Things.app/
  in_lib "$CHOOSE; settings_apply"
  T_DEFAULTS_FAIL=com.apple.dock:import in_lib "$CHOOSE; dock_restore"
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED: putting the Dock back"* ]]
  [ -f "$RECORD" ]
}

@test "dock_restore: a damaged record leaves the Dock alone" {
  in_lib "$CHOOSE; settings_apply"
  # Cut off halfway.
  printf '<?xml version="1.0"?>\n<plist version="1.0">\n<dict>\n<key>persistent-apps</key>\n<arr' > "$RECORD"
  : > "$STUB_LOG"
  in_lib "$CHOOSE; dock_restore"
  [ "$status" -ne 0 ]
  [[ "$output" == *"✗ omamac's saved Dock (~/.local/state/omamac/dock-before.plist) is damaged, so your Dock was left as it is."* ]]
  [[ "$output" == *"✗ Fix: delete that file, then run omamac configure dock off again."* ]]
  [ "$(count 'defaults import')" -eq 0 ]
  [ -f "$RECORD" ]
}

@test "dock_remove_app takes the app's tile out" {
  in_lib "$CHOOSE; settings_apply"
  user_tile persistent-apps "$(url VLC.app)"
  : > "$STUB_LOG"
  in_lib "$CHOOSE; dock_remove_app VLC.app VLC"
  [ "$status" -eq 0 ]
  [ -z "$(dock_urls persistent-apps)" ]
  [ "$(count 'defaults import com.apple.dock')" -eq 1 ]
  [ "$(count 'killall Dock')" -eq 1 ]
}

@test "dock_remove_app: an app not in the Dock imports nothing" {
  in_lib "$CHOOSE; settings_apply"
  user_tile persistent-apps "$(url Ghostty.app)"
  : > "$STUB_LOG"
  in_lib "$CHOOSE; dock_remove_app VLC.app VLC"
  [ "$status" -eq 0 ]
  [ "$(count 'defaults import')" -eq 0 ]
  [ "$(count killall)" -eq 0 ]
  [ "$(dock_urls persistent-apps)" = "$(url Ghostty.app)" ]
}

@test "dock_remove_app with dock=no does not read the Dock" {
  in_lib 'CHOICES[dock]=no; dock_remove_app VLC.app VLC'
  [ "$status" -eq 0 ]
  [ "$(count 'defaults export')" -eq 0 ]
}
