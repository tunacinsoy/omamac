# shellcheck shell=bash disable=SC2034 # OMAMAC_STEP is read by the caller's ERR trap
# The theme files in ~/.config/omamac. Sourced after lib/herdr.sh, lib/ghostty.sh
# and lib/neovim.sh, before lib/apply.sh (it uses apply_put). Needs lib/vscode.sh, lib/clis.sh and lib/choices.sh:
# the theme is CHOICES[theme]. Every file is omamac's, written compare-then-move.

# theme_herdr_name <id>: the theme name herdr knows. herdr follows Ghostty's colours with "terminal".
theme_herdr_name() {
  case $1 in
    rose-pine) echo rose-pine-dawn ;;
    everforest | matte-black | osaka-jade | ristretto) echo terminal ;;
    *) echo "$1" ;;
  esac
}

# theme_put <dest> <cmd> [args...]: run cmd args <tmp>, then move tmp to dest if it differs.
# OMAMAC_STEP names dest, so a failure names the file.
theme_put() {
  local dest=$1 tmp
  shift
  OMAMAC_STEP="writing $dest"
  mkdir -p "${dest%/*}"
  tmp=$(mktemp "$dest.XXXXXX")
  "$@" "$tmp" || { rm -f "$tmp"; return 1; }
  util_put "$tmp" "$dest"
}

# theme_starship_user_config / theme_btop_user_config: starship or btop reads the
# user's own config, not omamac's. Used by theme_apply and doctor.
theme_starship_user_config() {
  [ -e "$OMAMAC_STARSHIP_USER_FILE" ] || [ -L "$OMAMAC_STARSHIP_USER_FILE" ] ||
    { [ -n "${STARSHIP_CONFIG+set}" ] && [ "$STARSHIP_CONFIG" != "$OMAMAC_STARSHIP_FILE" ]; }
}
theme_btop_user_config() {
  [ -e "$OMAMAC_BTOP_USER_FILE" ] || [ -L "$OMAMAC_BTOP_USER_FILE" ]
}

# theme_btop_conf <id> <out>
theme_btop_conf() { printf 'color_theme = "%s"\n' "$1" > "$2"; }

# _theme_reaches_neovim: 0 when omamac's theme reaches neovim.
_theme_reaches_neovim() {
  [ -e "$OMAMAC_NVIM_MARKER" ] || { [ ! -e "$OMAMAC_NVIM_DIR" ] && [ ! -L "$OMAMAC_NVIM_DIR" ]; }
}

# _theme_now_tools <out_array>: tools that pick up a theme change immediately.
_theme_now_tools() {
  local -n _out=$1
  _out=(Ghostty)
  herdr_user_config || _out+=(herdr)
  theme_btop_user_config || _out+=(btop)
  theme_starship_user_config || _out+=("the prompt")
  if [ -x "$(vscode_code)" ] && ! vscode_user_theme; then _out+=("VS Code"); fi
}

# theme_reaches: what the theme reaches, joined with commas and "and": every
# tool whose own config the user didn't keep instead. VS Code counts once it is
# installed; on a first run it is said later, by its own step.
theme_reaches() {
  local to=()
  _theme_now_tools to
  if _theme_reaches_neovim; then
    # Keep neovim before VS Code to preserve the existing sentence order.
    if [ "${to[-1]}" = "VS Code" ]; then
      to[-1]=neovim
      to+=("VS Code")
    else
      to+=(neovim)
    fi
  fi
  util_join_and "${to[@]}"
}

# theme_now / theme_next: the same tools as theme_reaches, split by when they
# show the theme, joined with commas, for omamac theme's rows. Now: what reads
# its file again on a signal or by itself (Ghostty, herdr, btop, the prompt,
# VS Code). Next open: neovim. Empty when the theme reaches none of them.
theme_now() {
  local to=()
  _theme_now_tools to
  util_join "${to[@]}"
}
theme_next() {
  ! _theme_reaches_neovim || echo neovim
}

# theme_apply: the six theme files, from CHOICES[theme].
theme_apply() {
  local id=${CHOICES[theme]:-} f
  OMAMAC_STEP="checking the theme"
  ui_step "Theme files"
  [ -d "$OMAMAC_CHECKOUT/themes/${id:?no theme is chosen}" ] || { ui_fail "Unknown theme: $id"; return 1; }
  theme_put "$OMAMAC_GHOSTTY_FILE" ghostty_render
  theme_put "$OMAMAC_HERDR_FILE" herdr_render
  theme_put "$OMAMAC_STARSHIP_FILE" cp "$OMAMAC_CHECKOUT/themes/$id/starship.toml"
  theme_put "$OMAMAC_BTOP_FILE" theme_btop_conf "$id"
  theme_put "$OMAMAC_BTOP_THEMES/$id.theme" cp "$OMAMAC_CHECKOUT/themes/$id/btop.theme"
  OMAMAC_STEP="removing the old btop themes in $OMAMAC_BTOP_THEMES"
  for f in "$OMAMAC_BTOP_THEMES"/*.theme; do
    [ "$f" = "$OMAMAC_BTOP_THEMES/$id.theme" ] || rm -f "$f"
  done
  theme_put "$OMAMAC_NEOVIM_THEME_FILE" cp "$OMAMAC_CHECKOUT/themes/$id/neovim.lua"
  # The marker is only omamac's to write when omamac made the folder (it also upgrades Phase 3's).
  if [ -e "$OMAMAC_NVIM_MARKER" ]; then
    OMAMAC_STEP="writing $OMAMAC_NVIM_MARKER"
    neovim_marker_write
  fi
  herdr_user_config && ui_info "Your own herdr config is kept."
  theme_starship_user_config && ui_info "Your own starship config is kept, so the theme doesn't reach the prompt."
  theme_btop_user_config && ui_info "Your own btop config is kept, so the theme doesn't reach btop."
  if [ ! -e "$OMAMAC_NVIM_MARKER" ] && { [ -e "$OMAMAC_NVIM_DIR" ] || [ -L "$OMAMAC_NVIM_DIR" ]; }; then
    ui_info "Your own neovim config is kept, so the theme doesn't reach neovim."
  fi
  ui_ok "Theme: $(question_label theme "$id"), in $(theme_reaches)"
}

# theme_signal <name>…: send SIGUSR2 (reload your config) to every process whose
# program is called one of <name>…. One ps pass for all names. Not pkill: on
# macOS 27, pgrep and pkill don't see Ghostty or herdr, though ps does.
theme_signal() {
  local pid comm name
  local -A want=()
  for name in "$@"; do want[$name]=1; done
  while read -r pid comm; do
    [ -z "${want[${comm##*/}]:-}" ] || kill -USR2 "$pid" >> "$OMAMAC_LOG" 2>&1 || true
  done < <(ps -axo pid=,comm= 2>> "$OMAMAC_LOG")
}

# theme_reload: tell what is running to read its new files. Each is a no-op when
# it isn't running, so a failure is ignored; any output goes to the log.
theme_reload() {
  OMAMAC_STEP="reloading what is running"
  theme_signal ghostty btop
  herdr server reload-config >> "$OMAMAC_LOG" 2>&1 || true
}

# theme_run [<id>]: CHOICES is loaded. Save the theme first, then always apply it,
# even when it is the current one: that finishes a switch that failed halfway.
theme_run() {
  local id=${1:-} options
  OMAMAC_STEP='choosing the theme'
  if [ "$#" -eq 0 ]; then
    ask_need_tty
    mapfile -t options <<< "${QUESTION_OPTIONS[theme]}"
    ask_choose "Which theme?" "${options[@]}"
    id=$ASK_PICKED
  elif ! question_has theme "$id"; then
    ui_fail "omamac doesn't know the theme '$id'. It knows: ${QUESTION_VALUES[theme]}."
    exit 2
  fi
  log_start
  CHOICES[theme]=$id
  OMAMAC_STEP='saving your answers'
  choices_save "$OMAMAC_CHOICES_FILE"
  # The terminal look is three rows: Theme, Now and Next open, each naming
  # only what the theme reaches, so the steps' own lines stay unsaid.
  if ui_term; then UI_QUIET=1; fi
  theme_apply
  theme_reload
  vscode_theme_install
  if ui_term; then
    UI_QUIET=0
    local next
    ui_row ok Theme "$(question_label theme "$id")"
    ui_row ok Now "$(theme_now)"
    next=$(theme_next)
    [ -z "$next" ] || ui_row info "Next open" "$next"
    return 0
  fi
  # VS Code reloads the theme file itself (lib/vscode.sh), so an open window is
  # named with what is running; one with the user's own theme isn't reached.
  local now="What's running shows it now"
  if [ -x "$(vscode_code)" ] && ! vscode_user_theme; then now+=", an open VS Code too"; fi
  ui_ok "$now; neovim the next time it opens."
}
