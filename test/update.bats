load helpers/common

bats_require_minimum_version 1.5.0

# The formulas update may upgrade: the core, then bash and gum.
OMAMAC_FORMULAS='starship neovim btop mise herdr eza bat zoxide fzf ripgrep fd lazygit tree-sitter-cli jq bash gum'

setup() {
  setup_sandbox
  install_fake_brew
  # A failed pull keeps its log in TMPDIR; keep that in the sandbox too.
  export TMPDIR="$BATS_TEST_TMPDIR"
  # shellcheck disable=SC2086 # one formula per word
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install $OMAMAC_FORMULAS
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask ghostty
  CHOICES_FILE="$HOME/.local/state/omamac/choices.env"
  mkdir -p "$(dirname "$CHOICES_FILE")"
  cp "$REPO_ROOT/test/fixtures/bare.env" "$CHOICES_FILE"
  # The user's checkout is a clone of a local origin. Origin holds this tree's
  # update.sh, lib/ and config/ as they are now, so uncommitted work is tested.
  ORIGIN="$BATS_TEST_TMPDIR/origin"
  CHECKOUT="$HOME/.local/share/omamac"
  mkdir -p "$ORIGIN"
  cp -R "$REPO_ROOT/update.sh" "$REPO_ROOT/lib" "$REPO_ROOT/apps" "$REPO_ROOT/config" "$REPO_ROOT/themes" "$ORIGIN/"
  git -C "$ORIGIN" init -q -b main
  commit_all "$ORIGIN" origin
  git clone -q "$ORIGIN" "$CHECKOUT"
  # Only the update's own brew calls.
  : > "$STUB_LOG"
}

commit_all() {
  git -C "${1:?commit_all needs a folder}" add -A
  git -C "$1" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m "$2"
}

# formulas_outdated [<extra>…]: every installed formula is outdated (1.0 → 2.0),
# plus the extra names; the update list then ticks everything.
formulas_outdated() {
  { ls "$OMAMAC_TEST_BREW_PREFIX/Cellar"; printf '%s\n' "$@"; } >> "$OMAMAC_TEST_BREW_PREFIX/outdated"
  gum_answers all
}

# update: omamac update, only ever in the sandbox, never on the real Mac.
update() {
  if [ -z "${BATS_TEST_TMPDIR:-}" ] || [[ $HOME != "$BATS_TEST_TMPDIR"/* ]]; then
    echo "update.bats: HOME isn't the sandbox; not running omamac update" >&2
    return 1
  fi
  "$BASH5" "$REPO_ROOT/bin/omamac" update
}

# Every file under HOME with its checksum and mtime, except the logs and
# git's own files (a pull rewrites FETCH_HEAD); the checkout's HEAD is checked apart.
snapshot() {
  (cd "$HOME" && find . -type f -not -path './.local/state/omamac/logs/*' -not -path './.local/share/omamac/.git/*' | sort |
    while read -r f; do echo "$f $(shasum < "$f") $(stat -f %m "$f")"; done)
}

@test "pulls, then runs the new update.sh" {
  echo 'echo "new code"' > "$ORIGIN/update.sh"
  commit_all "$ORIGIN" 'new code'
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"new code"* ]]
  [ "$(git -C "$CHECKOUT" rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse HEAD)" ]
}

@test "local edits stop it before any change" {
  echo '# mine' >> "$CHECKOUT/config/zshrc"
  run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ omamac's code has local edits, so update stopped. Fix: git -C ~/.local/share/omamac status, to see them."* ]]
  run ! grep -q '^brew' "$STUB_LOG"
  [ ! -e "$HOME/.config/omamac" ]
  [ ! -e "$HOME/.local/state/omamac/logs" ]
}

@test "an untracked file doesn't block it" {
  : > "$CHECKOUT/.DS_Store"
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"omamac and your tools are up to date."* ]]
}

@test "a diverged branch stops it before any change" {
  echo '# theirs' >> "$ORIGIN/config/zshrc"
  commit_all "$ORIGIN" theirs
  echo '# mine' >> "$CHECKOUT/config/zshrc"
  commit_all "$CHECKOUT" mine
  # macOS's TMPDIR ends in a slash; the log path must not show "//".
  TMPDIR="$BATS_TEST_TMPDIR/" run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ omamac couldn't update its code. Fix: check your internet connection, or run git -C ~/.local/share/omamac status to see why."* ]]
  [[ "$output" == *"✗ Log: $BATS_TEST_TMPDIR/omamac-pull."* ]]
  run ! grep -q '^brew' "$STUB_LOG"
  [ ! -e "$HOME/.config/omamac" ]
}

@test "upgrades only omamac's formulas, by name" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install wget  # the user's own
  : > "$STUB_LOG"
  formulas_outdated
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade $OMAMAC_FORMULAS" ]
}

@test "a pinned core formula is left out of the upgrade" {
  echo neovim > "$OMAMAC_TEST_BREW_PREFIX/pinned"
  formulas_outdated
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Kept neovim at the pinned version."* ]]
  run ! grep -E '^brew upgrade.*neovim' "$STUB_LOG"
  grep -q '^brew upgrade starship ' "$STUB_LOG"
}

@test "every formula pinned: no brew upgrade call" {
  printf '%s\n' $OMAMAC_FORMULAS > "$OMAMAC_TEST_BREW_PREFIX/pinned"
  run update
  [ "$status" -eq 0 ]
  ! grep -q '^brew upgrade' "$STUB_LOG"
}

@test "asks Homebrew for its list once per step, not per formula" {
  run update
  [ "$status" -eq 0 ]
  # One for the core install, one for the upgrade.
  [ "$(grep -c '^brew list --formula' "$STUB_LOG")" -eq 2 ]
}

@test "a removed core formula comes back first" {
  rm -rf "${OMAMAC_TEST_BREW_PREFIX:?}/Cellar/eza"
  formulas_outdated eza
  run update
  [ "$status" -eq 0 ]
  install_line=$(grep -n '^brew install eza$' "$STUB_LOG" | cut -d: -f1)
  upgrade_line=$(grep -n '^brew upgrade' "$STUB_LOG" | cut -d: -f1)
  [ -n "$install_line" ]
  [ "$install_line" -lt "$upgrade_line" ]
}

@test "writes no include line" {
  run update
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.zshrc" ]
  [ ! -e "$HOME/.zprofile" ]
}

@test "a second update changes no file" {
  run update
  [ "$status" -eq 0 ]
  first=$(snapshot)
  head=$(git -C "$CHECKOUT" rev-parse HEAD)
  sleep 1.1
  run update
  [ "$status" -eq 0 ]
  [ "$(snapshot)" = "$first" ]
  [ "$(git -C "$CHECKOUT" rev-parse HEAD)" = "$head" ]
}

# choose <key> <value>: set one saved answer.
choose() { sed -i '' "s/^$1=.*/$1=$2/" "$CHOICES_FILE"; }

@test "VS Code picked: its theme goes in after the app, written once" {
  choose apps_developer vscode
  run update
  [ "$status" -eq 0 ]
  # The step needs the app's code command, so it can only pass after the app.
  cmp "$HOME/.vscode/extensions/omamac.omamac-theme-1.0.0/themes/omamac.json" "$REPO_ROOT/themes/tokyo-night/vscode.json"
  before=$(stat -f %m "$HOME/.vscode/extensions/omamac.omamac-theme-1.0.0/themes/omamac.json")
  sleep 1.1
  run update
  [ "$status" -eq 0 ]
  [ "$(stat -f %m "$HOME/.vscode/extensions/omamac.omamac-theme-1.0.0/themes/omamac.json")" = "$before" ]
  ! grep -q '^code ' "$STUB_LOG"
}

@test "upgrades chosen cloud formulas by full name" {
  choose cloud_clis 'terraform gh'
  formulas_outdated gh terraform
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade $OMAMAC_FORMULAS gh hashicorp/tap/terraform" ]
}

@test "a pinned cloud formula is left out by its short name" {
  choose cloud_clis 'terraform gh'
  echo terraform > "$OMAMAC_TEST_BREW_PREFIX/pinned"
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Kept hashicorp/tap/terraform at the pinned version."* ]]
  run ! grep -E '^brew upgrade.*terraform' "$STUB_LOG"
}

@test "gcloud: one greedy cask upgrade" {
  choose cloud_clis 'gcloud'
  formulas_outdated gcloud-cli
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^brew upgrade --cask' "$STUB_LOG")" -eq 1 ]
  grep -qx 'brew upgrade --cask --greedy gcloud-cli' "$STUB_LOG"
}

@test "azure and gcloud: both casks in one greedy call" {
  choose cloud_clis 'azure gcloud'
  formulas_outdated azure-cli gcloud-cli
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^brew upgrade --cask' "$STUB_LOG")" -eq 1 ]
  grep -qx 'brew upgrade --cask --greedy azure-cli gcloud-cli' "$STUB_LOG"
}

@test "coding agents: formulas upgraded by name, casks in the greedy call" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install gh opencode
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask gcloud-cli claude-code antigravity-cli
  choose cloud_clis 'gcloud gh'
  choose coding_agents 'claude-code opencode antigravity-cli'
  : > "$STUB_LOG"
  formulas_outdated gcloud-cli claude-code antigravity-cli
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG" | grep -v -- --cask)" = "brew upgrade $OMAMAC_FORMULAS gh opencode" ]
  [ "$(grep -c '^brew upgrade --cask' "$STUB_LOG")" -eq 1 ]
  grep -qx 'brew upgrade --cask --greedy gcloud-cli claude-code antigravity-cli' "$STUB_LOG"
}

@test "no gcloud: no cask upgrade" {
  choose cloud_clis 'gh'
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

@test "languages: mise upgrade, prune, then rails" {
  choose languages 'ruby go'
  echo '{"ruby":{"current":"3.3","latest":"3.4"},"go":{"current":"1.24","latest":"1.25"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  up=$(grep -n '^mise upgrade ruby go$' "$STUB_LOG" | cut -d: -f1)
  pr=$(grep -n '^mise prune --tools ruby go$' "$STUB_LOG" | cut -d: -f1)
  rl=$(grep -n '^mise exec ruby -- gem list' "$STUB_LOG" | tail -1 | cut -d: -f1)
  [ -n "$up" ] && [ -n "$pr" ] && [ -n "$rl" ]
  [ "$up" -lt "$pr" ]
  [ "$pr" -lt "$rl" ]
}

@test "elixir upgrades both its tools" {
  choose languages 'elixir'
  echo '{"erlang":{"current":"27","latest":"28"},"elixir":{"current":"1.18","latest":"1.19"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  grep -qx 'mise upgrade erlang elixir' "$STUB_LOG"
  grep -qx 'mise prune --tools erlang elixir' "$STUB_LOG"
}

@test "no languages: no mise call at all" {
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^mise' "$STUB_LOG"
}

@test "a second update changes no file, with languages chosen" {
  choose languages 'ruby go'
  run update
  [ "$status" -eq 0 ]
  first=$(snapshot)
  sleep 1.1
  run update
  [ "$status" -eq 0 ]
  [ "$(snapshot)" = "$first" ]
}

@test "logs to a new file" {
  run update
  [ "$status" -eq 0 ]
  logs=("$HOME"/.local/state/omamac/logs/*.log)
  [ "${#logs[@]}" -eq 1 ]
  [ -f "${logs[0]}" ]
  [[ "$output" == *"Log: ${logs[0]}"* ]]
  [[ "$output" == *"omamac and your tools are up to date."* ]]
}

@test "keeps only the newest 10 logs" {
  local dir="$HOME/.local/state/omamac/logs" i
  mkdir -p "$dir"
  for i in $(seq 1 12); do : > "$dir/$(printf '20200101T0000%02dZ' "$i").log"; done
  run update
  [ "$status" -eq 0 ]
  [ "$(find "$dir" -type f | wc -l)" -eq 10 ]
  [ ! -e "$dir/20200101T000003Z.log" ]
  [ -e "$dir/20200101T000004Z.log" ]
}

@test "a question added since the first run is named with its command" {
  sed -i '' -e '/^desktop_widgets=/d' -e '/^apps_media=/d' -e '/^docker=/d' "$CHOICES_FILE"
  before=$(shasum < "$CHOICES_FILE")
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"New question: Media. To answer it: omamac install apps."* ]]
  [[ "$output" == *"New question: Desktop widgets. To answer it: omamac configure desktop-widgets."* ]]
  [[ "$output" == *"New question: Docker. To answer it: omamac install docker."* ]]
  [ "$(grep -c 'New question' <<< "$output")" -eq 3 ]
  [[ "$output" == *"omamac and your tools are up to date."* ]]
  # Update asks nothing and leaves the answers alone.
  run ! grep -qE '^gum (choose|confirm)' "$STUB_LOG"
  [ "$(shasum < "$CHOICES_FILE")" = "$before" ]
}

# The theme is asked first, so a first run always answered it: update can't
# apply the theme files without it.
@test "every other question has no answer: each is named" {
  grep -E '^(#|theme=)' "$CHOICES_FILE" > "$CHOICES_FILE.new"
  mv "$CHOICES_FILE.new" "$CHOICES_FILE"
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"New question: Wispr Flow. To answer it: omamac install wispr-flow."* ]]
  [[ "$output" == *"New question: Dock auto-hide. To answer it: omamac configure dock-autohide."* ]]
  [[ "$output" == *"New question: Coding agents. To answer it: omamac install coding-agents."* ]]
  [[ "$output" != *"one-liner"* ]]
  [ "$(grep -c 'New question' <<< "$output")" -eq 22 ]
}

@test "every answer saved: no new question named" {
  run update
  [ "$status" -eq 0 ]
  [[ "$output" != *"New question"* ]]
}

@test "no saved answers: stops with the fix" {
  rm "$CHOICES_FILE"
  run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ omamac doesn't know your answers. Fix: run the one-liner."* ]]
  run ! grep -q '^brew' "$STUB_LOG"
}

@test "a failure inside a subshell says omamac stopped once" {
  choose languages go
  echo '{"go":{"current":"1.24","latest":"1.25"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers all
  T_MISE_UPGRADE_FAIL=1 run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"omamac stopped while upgrading your languages."* ]]
  [ "$(grep -c 'omamac stopped' <<< "$output")" -eq 1 ]
}

@test "a failing step names itself and says to run update again" {
  rm -rf "${OMAMAC_TEST_BREW_PREFIX:?}/Cellar/eza"
  T_BREW_FAIL=1 run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"omamac stopped while installing the core tools."* ]]
  [[ "$output" == *"run omamac update again"* ]]
  run ! grep -q '^brew upgrade' "$STUB_LOG"
}

# Ghostty's own app folder, writable, like a Mac that allows App Management.
ghostty_app() { mkdir -p "$OMAMAC_TEST_APPLICATIONS/Ghostty.app"; }
# deny_app_management: touch fails inside the app folder only; bats and git need the real touch.
deny_app_management() {
  stub touch 'case "$1" in *.omamac-write-test) echo "touch: $1: Operation not permitted" >&2; exit 1 ;; esac; exec /usr/bin/touch "$@"'
}
# ghostty_outdated: Homebrew says Ghostty is outdated.
ghostty_outdated() { echo ghostty > "$OMAMAC_TEST_BREW_PREFIX/outdated"; }

@test "Ghostty current: no write test, no cask upgrade" {
  ghostty_app
  stub touch
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^touch' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

@test "Ghostty by hand: never checked or upgraded" {
  rm -rf "${OMAMAC_TEST_BREW_PREFIX:?}/Caskroom/ghostty"
  ghostty_app
  ghostty_outdated
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^brew outdated.*ghostty' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

@test "Ghostty outdated and allowed: upgraded, without --greedy" {
  ghostty_app
  ghostty_outdated
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  grep -qx 'brew upgrade --cask ghostty' "$STUB_LOG"
  grep -qx 'brew outdated --json=v2 --cask ghostty' "$STUB_LOG"
  run ! grep -q 'greedy.*ghostty' "$STUB_LOG"
  [ ! -e "$OMAMAC_TEST_APPLICATIONS/Ghostty.app/.omamac-write-test" ]
}

@test "Ghostty outdated, App Management missing" {
  ghostty_app
  ghostty_outdated
  deny_app_management
  stub open
  formulas_outdated
  run update
  [ "$status" -eq 1 ]
  # Check the output first: a later run replaces it.
  [[ "$output" == *"System Settings → Privacy & Security → App Management"* ]]
  [[ "$output" != *"omamac stopped while"* ]]
  grep -q '^brew upgrade ' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask.*ghostty' "$STUB_LOG"
  grep -qx 'open x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles' "$STUB_LOG"
}

@test "Ghostty outdated, App Management missing: everything else still upgrades" {
  choose cloud_clis 'gcloud'
  choose languages 'go'
  ghostty_app
  ghostty_outdated
  deny_app_management
  stub open
  formulas_outdated gcloud-cli
  echo '{"go":{"current":"1.24","latest":"1.25"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  run update
  [ "$status" -eq 1 ]
  grep -qx 'brew upgrade --cask --greedy gcloud-cli' "$STUB_LOG"
  grep -qx 'mise upgrade go' "$STUB_LOG"
}

# update's apply_all installs a missing lazydocker first, so all five are upgraded.
@test "update upgrades colima's installed formulas by name, and nothing restarts colima" {
  choose docker colima
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install colima docker docker-compose docker-buildx
  # colima as install left it: its service registered and the marker written.
  mkdir -p "$OMAMAC_TEST_BREW_PREFIX/services"
  : > "$OMAMAC_TEST_BREW_PREFIX/services/colima"
  : > "$HOME/.local/state/omamac/colima-service"
  : > "$STUB_LOG"
  formulas_outdated lazydocker
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade $OMAMAC_FORMULAS colima docker docker-compose docker-buildx lazydocker" ]
  [ -z "$(grep -E '^(brew services|colima )' "$STUB_LOG")" ]
  [[ "$output" != *"first start"* ]]
}

@test "update that starts colima's service says so before the log line" {
  # The one-liner failed before the start, so this update is the first.
  choose docker colima
  : > "$STUB_LOG"
  run update
  [ "$status" -eq 0 ]
  grep -qx 'brew services start colima' "$STUB_LOG"
  [[ "$output" == *"colima starts Docker in the background now and at each login."*"The first start downloads Linux and takes a few minutes."*"Log: "* ]]
}

@test "update leaves the user's own docker alone with none" {
  choose docker none
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install docker
  : > "$STUB_LOG"
  formulas_outdated
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade $OMAMAC_FORMULAS" ]
}

# Docker Desktop as install left it: the cask, its app and lazydocker.
desktop_installed() {
  choose docker docker-desktop
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install lazydocker
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask docker-desktop
  : > "$STUB_LOG"
}

@test "update upgrades lazydocker by name for Docker Desktop" {
  desktop_installed
  formulas_outdated
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade $OMAMAC_FORMULAS lazydocker" ]
}

@test "Docker Desktop outdated and allowed: upgraded in the open" {
  desktop_installed
  echo docker-desktop > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  grep -qx 'brew outdated --json=v2 --cask ghostty docker-desktop' "$STUB_LOG"
  grep -qx 'brew upgrade --cask docker-desktop' "$STUB_LOG"
  [[ "$output" == *"Upgrading Docker Desktop"* ]]
  [[ "$output" != *"Homebrew asks for your password"* ]]
  run ! grep '^gum spin.*docker-desktop' "$STUB_LOG"
  run ! grep -q 'greedy.*docker-desktop' "$STUB_LOG"
}

@test "Docker Desktop current: no cask upgrade" {
  desktop_installed
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

@test "Docker Desktop by hand: never upgraded" {
  desktop_installed
  rm -rf "${OMAMAC_TEST_BREW_PREFIX:?}/Caskroom/docker-desktop"
  echo docker-desktop > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^brew outdated.*docker-desktop' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

@test "Docker Desktop isn't upgraded unless it is the answer" {
  choose docker colima
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install colima docker docker-compose docker-buildx lazydocker
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask docker-desktop
  echo docker-desktop > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  : > "$STUB_LOG"
  run update
  [ "$status" -eq 0 ]
  run ! grep -q 'docker-desktop' "$STUB_LOG"
}

@test "Docker Desktop upgrade fails: update stops with the log" {
  desktop_installed
  echo docker-desktop > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  export T_BREW_UPGRADE_FAIL=1
  gum_answers all
  run update
  [ "$status" -ne 0 ]
  [[ "$output" == *"Log: $OMAMAC_LOG"* ]]
  [[ "$output" == *"omamac stopped while upgrading Docker Desktop."* ]]
}

@test "Ghostty and Docker Desktop not allowed: both named, exit 1" {
  desktop_installed
  ghostty_app
  printf 'ghostty\ndocker-desktop\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  deny_app_management
  stub open
  formulas_outdated
  run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"Ghostty, Docker Desktop are not"* ]]
  [[ "$output" == *"Docker Desktop has an update, but macOS won't let your terminal change apps."* ]]
  grep -q '^brew upgrade ' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask' "$STUB_LOG"
}

# app_installed vlc|zoom…: choose them and install their casks, as install leaves them.
app_installed() {
  local id cask
  for id in "$@"; do
    case $id in
      vlc) choose apps_media vlc ;;
      zoom) choose apps_communication zoom ;;
    esac
    cask=$(sed -n 's/^cask=//p' "$REPO_ROOT/apps/$id")
    "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask "$cask"
  done
  : > "$STUB_LOG"
}

@test "apps: one outdated call for Ghostty, VLC and Zoom; only the listed ones upgrade" {
  app_installed vlc
  choose apps_communication zoom
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask zoom
  : > "$STUB_LOG"
  echo vlc > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^brew outdated --json=v2 --cask ghostty' "$STUB_LOG")" -eq 1 ]
  grep -qx 'brew outdated --json=v2 --cask ghostty zoom vlc' "$STUB_LOG"
  grep -qx 'brew upgrade --cask vlc' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask.*\(zoom\|ghostty\)' "$STUB_LOG"
  run ! grep -q 'greedy.*vlc' "$STUB_LOG"
}

@test "apps: Ghostty and VLC outdated: upgraded in the open, no password line before" {
  app_installed vlc
  ghostty_app
  printf 'ghostty\nvlc\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  [[ "$output" != *"password"* ]]
  [[ "$output" == *"Upgrading Ghostty"$'\n'"Upgrading VLC"* ]]
  grep -qx 'brew upgrade --cask ghostty' "$STUB_LOG"
  grep -qx 'brew upgrade --cask vlc' "$STUB_LOG"
  run ! grep -q '^gum spin.*Upgrading \(Ghostty\|VLC\)' "$STUB_LOG"
}

@test "apps: VLC outdated, App Management off: Zoom is upgraded, VLC named, exit 1" {
  app_installed vlc
  choose apps_communication zoom
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask zoom
  printf 'vlc\nzoom\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  stub open
  # Only VLC's folder refuses.
  stub touch 'case "$1" in *VLC.app/.omamac-write-test) echo "touch: $1: Operation not permitted" >&2; exit 1 ;; esac; exec /usr/bin/touch "$@"'
  gum_answers all
  run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"VLC is not."* ]]
  [[ "$output" == *"VLC has an update, but macOS won't let your terminal change apps."* ]]
  grep -qx 'brew upgrade --cask zoom' "$STUB_LOG"
  run ! grep -q '^brew upgrade --cask vlc' "$STUB_LOG"
}

@test "apps: Ghostty and VLC refused: both named; Zoom isn't write-tested and upgrades" {
  app_installed vlc
  choose apps_communication zoom
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask zoom
  ghostty_app
  printf 'ghostty\nvlc\nzoom\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  deny_app_management
  stub open
  gum_answers all
  run update
  [ "$status" -eq 1 ]
  [[ "$output" == *"Ghostty, VLC are not."* ]]
  [ "$(grep '^brew upgrade --cask' "$STUB_LOG")" = "brew upgrade --cask zoom" ]
}

@test "apps: an outdated Zoom isn't write-tested; an outdated Docker Desktop still is" {
  desktop_installed
  choose apps_communication zoom
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask zoom
  printf 'zoom\ndocker-desktop\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  # Zoom's installer package leaves the app owned by root.
  stub touch 'case "$1" in *zoom.us.app/.omamac-write-test) echo "touch: $1: Permission denied" >&2; exit 1 ;; esac; exec /usr/bin/touch "$@"'
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^touch .*zoom.us.app' "$STUB_LOG"
  grep -q '^touch .*Docker.app/.omamac-write-test' "$STUB_LOG"
  grep -qx 'brew upgrade --cask docker-desktop zoom' "$STUB_LOG"
}

@test "apps: Zoom and Docker Desktop outdated: one open upgrade, no spinner" {
  desktop_installed
  choose apps_communication zoom
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask zoom
  printf 'zoom\ndocker-desktop\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^brew upgrade --cask' "$STUB_LOG")" -eq 1 ]
  grep -qx 'brew upgrade --cask docker-desktop zoom' "$STUB_LOG"
  [[ "$output" == *"Upgrading Docker Desktop, Zoom"* ]]
  run ! grep '^gum spin.*\(zoom\|Zoom\)' "$STUB_LOG"
}

@test "update asks nothing for a hand-installed app" {
  choose apps_media vlc
  mkdir -p "$OMAMAC_TEST_APPLICATIONS/VLC.app"
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"ℹ VLC is already installed, not through Homebrew. omamac won't update it. To let Homebrew take it over: brew install --cask --adopt vlc"* ]]
  run ! grep -q -- '--adopt' "$STUB_LOG"
  run ! grep -q '^gum confirm' "$STUB_LOG"
}

@test "apps: an app installed by hand gets no outdated query" {
  choose apps_media vlc
  mkdir -p "$OMAMAC_TEST_APPLICATIONS/VLC.app"
  echo vlc > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  run update
  [ "$status" -eq 0 ]
  run ! grep -q 'outdated.*vlc' "$STUB_LOG"
}

# The terminal look (#46): counted progress rows, omamac's pull first, then a
# green Done box with Upgraded and Log.

# shown: $output without its colour codes.
shown() { printf '%s\n' "$output" | uncoloured; }

@test "terminal look: the pull's row first, every stage counted, then Done" {
  echo '# new' >> "$ORIGIN/config/zshrc"
  commit_all "$ORIGIN" one
  echo '# newer' >> "$ORIGIN/config/zshrc"
  commit_all "$ORIGIN" two
  echo herdr > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  terminal_look
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  [ "$(shown | grep -E '^[0-9]/[0-9] ')" = "1/7 ✓ omamac          pulled 2 commits
2/7 ✓ Shell and theme Tokyo Night
3/7 ✓ Core tools      15 installed
4/7 ✓ neovim          LazyVim
5/7 ✓ macOS           nothing chosen
6/7 ✓ Tool upgrades   herdr
7/7 ✓ App upgrades    nothing outdated" ]
  [[ "$output" == *$'╭ \e[32mDone\e[0m'* ]]
  [[ "$(shown)" == *"│ Upgraded  herdr "*"│ Log       ~/.local/state/omamac/logs/"* ]]
  [ "$(shown | widest)" -le 80 ]
  # The upgrade itself is the same call.
  grep -qx 'brew upgrade herdr' "$STUB_LOG"
}

@test "terminal look: the tools row names the tools it upgrades" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask gcloud-cli claude-code
  choose cloud_clis gcloud
  choose coding_agents claude-code
  printf 'herdr\nclaude-code\n' > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  terminal_look
  gum_answers all
  T_BREW_UPGRADE_SLEEP=0.5 run update
  [ "$status" -eq 0 ]
  [[ "$(drawn)" == *"Tool upgrades    Upgrading herdr"* ]]
  [[ "$(drawn)" == *"Tool upgrades    Upgrading claude-code"* ]]
  [[ "$(drawn)" != *"your tools"* ]]
  [[ "$(drawn)" != *"that are casks"* ]]
}

@test "terminal look: nothing outdated, no list, and the tools row says so" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask gcloud-cli claude-code
  choose cloud_clis gcloud
  choose coding_agents claude-code
  terminal_look
  T_BREW_UPGRADE_SLEEP=0.5 run update
  [ "$status" -eq 0 ]
  shown | grep -qE '^[0-9]/[0-9] ✓ Tool upgrades   nothing outdated$'
  run ! grep -q '^gum choose' "$STUB_LOG"
}

@test "plain text: the tools steps keep their titles" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask gcloud-cli
  choose cloud_clis gcloud
  echo herdr > "$OMAMAC_TEST_BREW_PREFIX/outdated"
  formulas_outdated gcloud-cli
  run update
  [ "$status" -eq 0 ]
  grep -q -- '--title Upgrading starship, ' "$STUB_LOG"
  grep -q -- '--title Upgrading gcloud-cli -- ' "$STUB_LOG"
}

@test "terminal look: nothing new to pull, and the languages get their stage" {
  choose languages go
  terminal_look
  run update
  [ "$status" -eq 0 ]
  shown | grep -qxF '1/9 ✓ omamac          already up to date'
  shown | grep -qxF '9/9 ✓ Language upgrades nothing outdated'
  [[ "$(shown)" == *"│ Upgraded  nothing outdated "* ]]
}

@test "terminal look: an app macOS won't let update stays named in a To fix box, exit 1" {
  ghostty_app
  ghostty_outdated
  deny_app_management
  stub open
  terminal_look
  gum_answers all
  run update
  [ "$status" -eq 1 ]
  [[ "$(shown)" == *"✗ Ghostty has an update, but macOS won't let your terminal change apps."* ]]
  [[ "$(shown)" == *"╭ To fix"*"│ Not upgraded  Ghostty "*"│ Upgraded      nothing outdated "* ]]
  [[ "$output" != *"Done"* ]]
}

@test "terminal look: a failed pull stops in the Stopped box with its fix" {
  echo '# theirs' >> "$ORIGIN/config/zshrc"
  commit_all "$ORIGIN" theirs
  echo '# mine' >> "$CHECKOUT/config/zshrc"
  commit_all "$CHECKOUT" mine
  terminal_look
  run update
  [ "$status" -eq 1 ]
  [[ "$(shown)" == *"╭ Stopped"*"│ While  updating omamac's code "*"│ Fix    check your internet connection, or run git -C "*"├"* ]]
}

@test "terminal look: an app's upgrade shows its download on the stage's row, then the ✓ row" {
  ghostty_app
  ghostty_outdated
  terminal_look
  gum_answers all
  T_BREW_DOWNLOAD_MIB=4 run update
  [ "$status" -eq 0 ]
  [[ "$(drawn)" == *"App upgrades     Upgrading Ghostty · 4.0 MB"* ]]
  shown | grep -qxF "7/7 ✓ App upgrades    Ghostty"
  [ "$(shown | widest)" -le 80 ]
}

@test "update tells a running herdr to read its new file" {
  stub herdr
  ln -sf "$STUB_DIR/herdr" "$OMAMAC_TEST_BREW_PREFIX/bin/herdr"
  run update
  [ "$status" -eq 0 ]
  grep -qx 'herdr server reload-config' "$STUB_LOG"
  grep -qx 'herdr server reload-agent-manifests' "$STUB_LOG"
}

# --- The update list: only what the user ticks is upgraded.

# outdated <line>…: what Homebrew calls outdated, "name [current latest]" each.
outdated() { printf '%s\n' "$@" > "$OMAMAC_TEST_BREW_PREFIX/outdated"; }

@test "list: nothing outdated, no list and no upgrade" {
  run update
  [ "$status" -eq 0 ]
  run ! grep -q '^gum choose' "$STUB_LOG"
  run ! grep -q '^brew upgrade' "$STUB_LOG"
}

@test "list: nothing ticked, nothing upgraded, and it says what was left" {
  outdated 'lazygit 0.44.1 0.45.0'
  gum_answers ''
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Left as is: lazygit."* ]]
  run ! grep -q '^brew upgrade' "$STUB_LOG"
}

@test "list: only the ticked formula upgrades" {
  outdated 'lazygit 0.44.1 0.45.0' 'fzf 0.60 0.61'
  gum_answers 'f:lazygit'
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade lazygit" ]
  [[ "$output" == *"Left as is: fzf."* ]]
}

@test "list: rows show the versions, nothing starts ticked, current ones are counted" {
  outdated 'lazygit 0.44.1 0.45.0'
  gum_answers ''
  run update
  [ "$status" -eq 0 ]
  line=$(grep '^gum choose' "$STUB_LOG")
  [[ "$line" == *"--no-limit"* ]]
  [[ "$line" != *"--selected"* ]]
  [[ "$line" == *"--header 16 up to date. Pick what to update:"* ]]
  [[ "$line" == *"lazygit  0.44.1 → 0.45.0:f:lazygit"* ]]
}

@test "list: Esc stops the run and upgrades nothing" {
  outdated 'lazygit 0.44.1 0.45.0'
  gum_answers 'exit 1'
  run update
  [ "$status" -eq 130 ]
  run ! grep -q '^brew upgrade' "$STUB_LOG"
}

@test "list: a ticked CLI cask upgrades greedy, an unticked one doesn't" {
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask gcloud-cli azure-cli
  choose cloud_clis 'azure gcloud'
  outdated 'gcloud-cli 500 501' 'azure-cli 2.0 2.1'
  gum_answers 'c:gcloud-cli'
  : > "$STUB_LOG"
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade --cask --greedy gcloud-cli" ]
  [[ "$(grep '^gum choose' "$STUB_LOG")" == *"Google Cloud CLI  500 → 501:c:gcloud-cli"* ]]
}

@test "list: only the ticked languages upgrade and prune; no rails without ruby" {
  choose languages 'ruby go'
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install mise
  echo '{"ruby":{"current":"3.3","latest":"3.4"},"go":{"current":"1.24","latest":"1.25"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers 'l:go'
  run update
  [ "$status" -eq 0 ]
  grep -qx 'mise upgrade go' "$STUB_LOG"
  grep -qx 'mise prune --tools go' "$STUB_LOG"
  [[ "$output" == *"Left as is: ruby."* ]]
  # The rails step runs after an upgrade only when ruby was ticked.
  run ! sh -c "sed -n '/^mise upgrade go\$/,\$p' '$STUB_LOG' | grep -q 'gem'"
}

@test "list: elixir's two tools are rows of their own" {
  choose languages 'elixir'
  echo '{"erlang":{"current":"27","latest":"28"},"elixir":{"current":"1.18","latest":"1.19"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers 'l:elixir'
  run update
  [ "$status" -eq 0 ]
  grep -qx 'mise upgrade elixir' "$STUB_LOG"
  grep -qx 'mise prune --tools elixir' "$STUB_LOG"
}

@test "list: a ticked app upgrades; an unticked outdated app isn't even write-tested" {
  choose apps_media 'vlc'
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install --cask vlc
  outdated ghostty vlc
  gum_answers 'a:ghostty'
  : > "$STUB_LOG"
  run update
  [ "$status" -eq 0 ]
  [ "$(grep '^brew upgrade' "$STUB_LOG")" = "brew upgrade --cask ghostty" ]
  [[ "$output" == *"Left as is: VLC."* ]]
}

@test "list: no terminal, no list, nothing upgraded, and it names what waits" {
  outdated 'lazygit 0.44.1 0.45.0' 'fzf 0.60 0.61'
  unopenable_tty "$OMAMAC_TEST_TTY"
  run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Updates waiting: fzf, lazygit. Run omamac update in a terminal to pick them."* ]]
  [[ "$output" != *"Left as is"* ]]
  [[ "$output" == *"omamac is up to date. Some updates are waiting."* ]]
  run ! grep -q '^gum choose' "$STUB_LOG"
  run ! grep -q '^brew upgrade' "$STUB_LOG"
}

@test "terminal look: what was left shows in the Done box" {
  outdated 'herdr 0.5 0.6'
  gum_answers ''
  terminal_look
  run update
  [ "$status" -eq 0 ]
  [[ "$(shown)" == *"│ Upgraded    nothing "*"│ Left as is  herdr "* ]]
}

@test "list: Homebrew is refreshed once before the lookup, and the upgrades don't refresh it again" {
  outdated 'lazygit 0.44.1 0.45.0'
  gum_answers all
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^brew update$' "$STUB_LOG")" -eq 1 ]
  up=$(grep -n '^brew update$' "$STUB_LOG" | cut -d: -f1)
  out=$(grep -n '^brew outdated' "$STUB_LOG" | head -1 | cut -d: -f1)
  [ "$up" -lt "$out" ]
  grep -qx 'brew-env upgrade HOMEBREW_NO_AUTO_UPDATE=1' "$STUB_LOG"
  run ! grep -qx 'brew-env upgrade HOMEBREW_NO_AUTO_UPDATE=' "$STUB_LOG"
}

@test "list: a failed Homebrew refresh is noted, and the list still shows" {
  outdated 'lazygit 0.44.1 0.45.0'
  gum_answers ''
  T_BREW_UPDATE_FAIL=1 run update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Couldn't refresh Homebrew, so the list may miss the newest releases."* ]]
  grep -q '^gum choose' "$STUB_LOG"
}

@test "terminal look: a ticked language is in its stage row and the Done box; the others aren't" {
  choose languages 'ruby go'
  echo '{"ruby":{"current":"3.3","latest":"3.4"},"go":{"current":"1.24","latest":"1.25"}}' > "$OMAMAC_TEST_BREW_PREFIX/mise-outdated.json"
  gum_answers 'l:go'
  terminal_look
  run update
  [ "$status" -eq 0 ]
  shown | grep -qE '^[0-9]/[0-9] ✓ Language upgrades go$'
  [[ "$(shown)" == *"│ Upgraded    go "*"│ Left as is  ruby "* ]]
}

@test "update installs herdr's integrations, and again after upgrading herdr" {
  fake_herdr
  "$OMAMAC_TEST_BREW_PREFIX/bin/brew" install opencode
  choose coding_agents opencode
  : > "$STUB_LOG"
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^herdr integration install opencode' "$STUB_LOG")" -eq 1 ]
  : > "$STUB_LOG"
  formulas_outdated
  run update
  [ "$status" -eq 0 ]
  [ "$(grep -c '^herdr integration install opencode' "$STUB_LOG")" -eq 2 ]
}
