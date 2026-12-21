load helpers/common

bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  install_fake_brew
  export OMAMAC_LOG="$BATS_TEST_TMPDIR/omamac.log"
  P="$OMAMAC_TEST_BREW_PREFIX"
  "$P/bin/brew" install lazygit starship fzf mise
  "$P/bin/brew" install --cask ghostty gcloud-cli
  : > "$STUB_LOG"
}

# in_lib <code>: run bash 5 code with the upgrades step loaded.
in_lib() {
  run "$BASH5" -c "set -Eeuo pipefail
    for f in paths ui upgrades; do source '$REPO_ROOT/lib/'\$f.sh; done
    $1"
}

# rows: print each row as key|label|current|latest, then up=<count>.
ROWS='for k in "${UPGRADE_ROWS[@]}"; do echo "$k|${UPGRADE_LABEL[$k]}|${UPGRADE_CURRENT[$k]}|${UPGRADE_LATEST[$k]}"; done; echo "up=$UPGRADE_UP_TO_DATE"'

@test "finds outdated formulas only among the named" {
  printf '%s\n' 'lazygit 0.44.1 0.45.0' 'wget 1 2' > "$P/outdated"
  in_lib "upgrades_find lazygit starship -- -- -- ; $ROWS"
  [ "$status" -eq 0 ]
  [ "$output" = "f:lazygit|lazygit|0.44.1|0.45.0
up=1" ]
}

@test "a pinned formula is never a row" {
  printf '%s\n' 'lazygit 0.44.1 0.45.0' > "$P/outdated"
  echo lazygit > "$P/pinned"
  in_lib "upgrades_find lazygit -- -- -- ; $ROWS"
  [ "$status" -eq 0 ]
  [ "$output" = "up=1" ]
}

@test "the build and revision parts of a version are dropped" {
  printf '%s\n' 'ghostty 1.2.0,abc 1.2.1,def' 'fzf 0.60_1 0.61_2' > "$P/outdated"
  in_lib "upgrades_find fzf -- -- ghostty -- ; $ROWS"
  [ "$status" -eq 0 ]
  [ "$output" = "f:fzf|fzf|0.60|0.61
a:ghostty|ghostty|1.2.0|1.2.1
up=0" ]
}

@test "formulas, CLI casks (greedy) and apps are three lookups, so a cask named like a formula is found" {
  printf '%s\n' 'gcloud-cli 500 501' 'ghostty 1.2.0 1.2.1' > "$P/outdated"
  in_lib "upgrades_find lazygit -- gcloud-cli -- ghostty -- ; $ROWS"
  [ "$status" -eq 0 ]
  grep -qx 'brew outdated --json=v2 --formula lazygit' "$STUB_LOG"
  grep -qx 'brew outdated --json=v2 --cask --greedy gcloud-cli' "$STUB_LOG"
  grep -qx 'brew outdated --json=v2 --cask ghostty' "$STUB_LOG"
  grep -qx 'brew-env outdated HOMEBREW_NO_AUTO_UPDATE=1' "$STUB_LOG"
  [[ "$output" == *"c:gcloud-cli|gcloud-cli|500|501"* ]]
  [[ "$output" == *"a:ghostty|ghostty|1.2.0|1.2.1"* ]]
}

@test "nothing named: no brew or mise call" {
  in_lib "upgrades_find -- -- -- ; $ROWS"
  [ "$status" -eq 0 ]
  [ "$output" = "up=0" ]
  ! grep -q 'outdated' "$STUB_LOG"
}

@test "languages come from mise outdated, only the named tools" {
  echo '{"node":{"current":"24.1","latest":"24.2"},"go":{"current":"1.24","latest":"1.25"}}' > "$P/mise-outdated.json"
  in_lib "cd \"\$HOME\"; upgrades_find -- -- -- node python ; $ROWS"
  [ "$status" -eq 0 ]
  [ "$output" = "l:node|node|24.1|24.2
up=1" ]
}

@test "a label set by the caller is shown" {
  printf '%s\n' 'ghostty 1.2.0 1.2.1' > "$P/outdated"
  in_lib "upgrades_find -- -- ghostty -- ; upgrades_label_set a:ghostty Ghostty; $ROWS"
  [ "$status" -eq 0 ]
  [[ "$output" == *"a:ghostty|Ghostty|1.2.0|1.2.1"* ]]
}

@test "a failing brew lookup: no rows, a note, and it carries on" {
  printf '%s\n' 'lazygit 0.44.1 0.45.0' > "$P/outdated"
  T_BREW_OUTDATED_FAIL=1 in_lib "upgrades_find lazygit -- -- ghostty -- ; $ROWS"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Couldn't check your tools for updates."* ]]
  [[ "$output" == *"Couldn't check your apps for updates."* ]]
  [[ "$output" == *"up=0" ]]
}

@test "a failing mise lookup: a note, and it carries on" {
  T_MISE_OUTDATED_FAIL=1 in_lib "cd \"\$HOME\"; upgrades_find -- -- -- node ; $ROWS"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Couldn't check your languages for updates."* ]]
}

@test "a cask that shares a formula's name is looked up as a cask" {
  "$P/bin/brew" install --cask azure-cli
  printf '%s\n' 'azure-cli 2.0 2.1' > "$P/outdated"
  in_lib "upgrades_find -- azure-cli -- -- ; $ROWS"
  [ "$status" -eq 0 ]
  grep -qx 'brew outdated --json=v2 --cask --greedy azure-cli' "$STUB_LOG"
  [[ "$output" == *"c:azure-cli|azure-cli|2.0|2.1"* ]]
}
