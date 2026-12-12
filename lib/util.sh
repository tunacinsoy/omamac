# shellcheck shell=bash
# Shared pure-bash utilities with no external dependencies. Auto-sourced by
# lib/paths.sh so every library and unit test has them available without
# forward dependencies.

# util_put <tmp> <dest>: move tmp into place only when its bytes differ from
# dest, so a re-run leaves dest (and its mtime) untouched. Removes tmp either way.
util_put() {
  local tmp=$1 dest=$2
  [[ $dest != */* ]] || mkdir -p -- "${dest%/*}" || { rm -f -- "$tmp"; return 1; }
  if cmp -s -- "$tmp" "$dest"; then
    rm -f -- "$tmp"
  else
    mv -- "$tmp" "$dest" || { rm -f -- "$tmp"; return 1; }
  fi
}

# util_join <item>…: prints items separated by ", ".
util_join() {
  local IFS=,
  local out="$*"
  printf '%s\n' "${out//,/, }"
}

# util_join_and <item>…: prints "a", "a and b", or "a, b and c".
util_join_and() {
  case $# in
    0) ;;
    1) printf '%s\n' "$1" ;;
    *)
      local last=${!#}
      local head=("${@:1:$#-1}")
      local IFS=,
      local joined="${head[*]}"
      printf '%s and %s\n' "${joined//,/, }" "$last"
      ;;
  esac
}
