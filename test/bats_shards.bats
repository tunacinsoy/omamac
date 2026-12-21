load helpers/common

# shard <index> <count>: run bats_shard from .github/scripts/bats-shard.sh.
shard() {
  run "$BASH5" -c "set -Eeuo pipefail
    cd '$REPO_ROOT'
    source .github/scripts/bats-shard.sh
    bats_shard $1 $2"
}

@test "every test file is in exactly one of the 4 shards" {
  local i all=''
  for i in 0 1 2 3; do
    shard "$i" 4
    [ "$status" -eq 0 ]
    all+="$output"$'\n'
  done
  [ "$(printf '%s' "$all" | grep -c .)" -eq "$(ls "$REPO_ROOT"/test/*.bats | wc -l)" ]
  [ -z "$(printf '%s' "$all" | grep . | sort | uniq -d)" ]
}

@test "the shards hold about the same number of tests" {
  local i n min=99999 max=0 biggest
  biggest=$(grep -c '^@test' "$REPO_ROOT"/test/*.bats | cut -d: -f2 | sort -n | tail -1)
  for i in 0 1 2 3; do
    shard "$i" 4
    # shellcheck disable=SC2086 # one path per word
    n=$(cd "$REPO_ROOT" && cat $output | grep -c '^@test')
    [ "$n" -lt "$min" ] && min=$n
    [ "$n" -gt "$max" ] && max=$n
  done
  [ $((max - min)) -le "$biggest" ]
}

@test "a shard number out of range is refused" {
  shard 4 4
  [ "$status" -ne 0 ]
}
