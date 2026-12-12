# shellcheck shell=bash
# The run's log file. Sourced after lib/paths.sh. boot.sh keeps its own copy
# (boot_log_start): it runs before the checkout, so it can't source lib/.

# log_start: a new log in $OMAMAC_STATE_DIR/logs; sets and exports OMAMAC_LOG.
log_start() {
  local dir="$OMAMAC_STATE_DIR/logs"
  local -a logs
  mkdir -p "$dir"
  OMAMAC_LOG="$dir/$(date -u +%Y%m%dT%H%M%SZ).log"
  : > "$OMAMAC_LOG"
  export OMAMAC_LOG
  # Names sort by time ascending, so everything before the newest 10 is old.
  logs=("$dir"/*)
  if [ -e "${logs[0]}" ] && [ "${#logs[@]}" -gt 10 ]; then
    rm -f -- "${logs[@]:0:${#logs[@]}-10}"
  fi
}
