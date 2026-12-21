# shellcheck shell=bash
# Splits the bats suite across CI machines. Sourced by the bats workflow and
# test/bats_shards.bats; run from the repo root.

# bats_shard <index> <count>: the test files for shard <index> (0-based) of
# <count>, one per line. Files go largest first to the shard with the fewest
# tests so far, so every shard runs about the same number of tests and the
# same file always lands in the same shard.
bats_shard() {
  local want=$1 count=$2 file n i best
  [[ $want =~ ^[0-9]+$ && $count =~ ^[0-9]+$ ]] && [ "$want" -lt "$count" ] || {
    echo "bats_shard: want 0 to $(( ${count:-1} - 1 )), got $want" >&2
    return 1
  }
  local -a load=()
  for ((i = 0; i < count; i++)); do load[i]=0; done
  while read -r n file; do
    best=0
    for ((i = 1; i < count; i++)); do
      if [ "${load[i]}" -lt "${load[best]}" ]; then best=$i; fi
    done
    load[best]=$((load[best] + n))
    if [ "$best" -eq "$want" ]; then echo "$file"; fi
  done < <(for file in test/*.bats; do
             printf '%s %s\n' "$(grep -c '^@test' "$file" || true)" "$file"
           done | sort -k1,1nr -k2,2)
}
