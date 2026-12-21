load helpers/common

# skip_for <file>…: run vm_skip_safe on the given changed files, one per line.
skip_for() {
  local list
  list=$(printf '%s\n' "$@")
  run "$BASH5" -c "set -Eeuo pipefail
    source '$REPO_ROOT/.github/scripts/vm-skip.sh'
    vm_skip_safe \"\$1\"" _ "$list"
}

@test "docs, Markdown and bats files skip the VM run" {
  skip_for docs/product.md CONTRIBUTING.md README.md test/choices.bats docs/superpowers/plans/x.md
  [ "$status" -eq 0 ]
}

@test "any file that can change an install needs the VM run" {
  local f
  for f in lib/apps.sh bin/omamac install.sh update.sh boot.sh apps/slack config/zshrc \
    migrations/1.sh test/fixtures/full.env test/helpers/common.bash test/vm.sh \
    .github/workflows/vm-skip.yml .github/scripts/vm-skip.sh themes/x/README.md; do
    skip_for docs/product.md "$f"
    [ "$status" -eq 1 ] || { echo "skipped for $f"; return 1; }
  done
}

@test "no changed files needs the VM run" {
  skip_for ''
  [ "$status" -eq 1 ]
}
