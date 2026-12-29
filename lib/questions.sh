# shellcheck shell=bash
# shellcheck disable=SC2034 # read by the scripts that source this file
# The first-run questions, in the order they are asked: most visible first.
# Each key is one line in choices.env. Options are "Label:value"; the values
# are stable ids that later phases map to formulas, casks and mise names.

QUESTION_KEYS=()
declare -gA QUESTION_KIND=() QUESTION_TITLE=() QUESTION_TEXT=() QUESTION_OPTIONS=() QUESTION_HELP=()
# Precomputed O(1) lookup tables populated by question():
#   QUESTION_HAS["$key:$value"]=1
#   QUESTION_LABEL["$key:$value"]=$label
#   QUESTION_VALUES[$key]="v1 v2 ..." (space-separated allowed values in table order)
declare -gA QUESTION_HAS=() QUESTION_LABEL=() QUESTION_VALUES=()

# question <key> <single|multi|yesno> <title for the summary> <text> [<Label:value>…]
question() {
  local key=$1 kind=$2 opt val
  local vals=()
  QUESTION_KEYS+=("$key")
  QUESTION_KIND[$key]=$kind
  QUESTION_TITLE[$key]=$3
  QUESTION_TEXT[$key]=$4
  shift 4
  if [ "$kind" = yesno ]; then
    QUESTION_OPTIONS[$key]=''
    QUESTION_HAS["$key:yes"]=1
    QUESTION_HAS["$key:no"]=1
    QUESTION_LABEL["$key:yes"]=yes
    QUESTION_LABEL["$key:no"]=no
    QUESTION_VALUES[$key]='yes no'
    return 0
  fi
  if [ "$#" -gt 0 ]; then
    printf -v "QUESTION_OPTIONS[$key]" '%s\n' "$@"
    QUESTION_OPTIONS[$key]=${QUESTION_OPTIONS[$key]%$'\n'}
  else
    QUESTION_OPTIONS[$key]=''
  fi
  for opt in "$@"; do
    val=${opt##*:}
    vals+=("$val")
    QUESTION_HAS["$key:$val"]=1
    QUESTION_LABEL["$key:$val"]=${opt%:*}
  done
  QUESTION_VALUES[$key]=${vals[*]}
}

# question_help <key> <text>: a line printed before the question. gum cuts a prompt off
# at the terminal's edge, so prompts stay short and the explanation goes here,
# where the terminal wraps it.
question_help() { QUESTION_HELP[$1]=$2; }

question theme single Theme "Pick a theme for the terminal, editor and prompt." \
  Catppuccin:catppuccin Dracula:dracula Everforest:everforest Gruvbox:gruvbox \
  Kanagawa:kanagawa "Matte Black:matte-black" Nord:nord "One Dark:one-dark" \
  "Osaka Jade:osaka-jade" Ristretto:ristretto "Rosé Pine:rose-pine" \
  Solarized:solarized "Tokyo Night:tokyo-night"
question_help theme "You can change it later with omamac theme."
question apps_browsers multi Browsers Browsers Brave:brave Chrome:chrome Firefox:firefox
question apps_communication multi Communication Communication \
  WhatsApp:whatsapp Telegram:telegram Signal:signal Discord:discord Slack:slack Zoom:zoom
question apps_media multi Media Media Spotify:spotify Tidal:tidal Deezer:deezer VLC:vlc
question apps_screen_recording multi "Screen recording" "Screen recording" Cap:cap
question apps_storage multi "Storage and sync" "Storage and sync" Dropbox:dropbox "Google Drive:google-drive"
question apps_developer multi Developer Developer "VS Code:vscode"
question apps_ai multi "AI apps" "AI desktop apps" \
  Claude:claude "ChatGPT and Codex:chatgpt" "GitHub Copilot:copilot" Antigravity:antigravity
question_help apps_ai "These are desktop apps. ChatGPT's includes Codex. The terminal tools come later, under Coding agents."
question apps_productivity multi Productivity Productivity Raycast:raycast Obsidian:obsidian AltTab:alt-tab
question apps_remote_access multi "Remote access" "Remote access" Tailscale:tailscale
question_help apps_remote_access "Reach this Mac's terminal from your phone or another computer over Tailscale, then run herdr there to pick up your agents. Signing in and turning on Remote Login are yours to do; omamac lists them at the end."
question wispr_flow yesno "Wispr Flow" "Install Wispr Flow for voice dictation?"
question_help wispr_flow "Wispr Flow turns your speech into text in the cloud."
question desktops yesno "Desktops as workspaces" "Make desktops behave like workspaces?"
question_help desktops "Desktops keep their order, switching to an app goes to its desktop, Ctrl 1–6 jump to desktops 1 to 6, and Reduce motion turns on, which shortens animations everywhere."
question window_margins yesno "Window margins" "Add margins between tiled windows?"
question desktop_widgets yesno "Desktop widgets" "Hide widgets on the desktop?"
question_help desktop_widgets "The Weather and other widgets a new Mac shows leave the desktop and Stage Manager."
question dock yesno "Dock cleanup" "Clean up the Dock?"
question_help dock "Apple's apps and Downloads leave the Dock (not your Mac). omamac pins nothing; apps open from Spotlight."
question dock_autohide yesno "Dock auto-hide" "Hide the Dock when you're not using it?"
question tap_to_click yesno "Tap to click" "Click with a tap on the trackpad?"
question_help tap_to_click "A light tap clicks, as on a phone, so you don't have to press the trackpad down."
question tap_to_drag yesno "Tap to drag" "Drag with a double tap on the trackpad?"
question_help tap_to_drag "Tap twice and keep your finger down on the second tap, then move it to drag a window or select text; lift it to drop. It's macOS's dragging without Drag Lock."
question stay_awake yesno "Stay awake on charger" "Keep the Mac awake while it's charging?"
question_help stay_awake "With the charger plugged in, the Mac doesn't sleep on its own, so agents keep running while you're away. The screen still turns off, and closing the lid still puts it to sleep."
question languages multi Languages "Programming languages" \
  "Ruby on Rails:ruby" Node.js:node Go:go Python:python Elixir:elixir Rust:rust Java:java
question cloud_clis multi "Cloud CLIs" "Cloud command-line tools" \
  "Azure CLI:azure" "AWS CLI:aws" "Google Cloud CLI:gcloud" "GitHub CLI:gh" Terraform:terraform
question coding_agents multi "Coding agents" "Coding agents for the terminal" \
  "Claude Code CLI:claude-code" "Codex CLI:codex" "Copilot CLI:copilot-cli" \
  "Antigravity CLI:antigravity-cli" "opencode CLI:opencode"
question_help coding_agents "They run in the terminal, in herdr. Each asks you to sign in the first time."
# "No Docker" comes first: Enter picks the option under the cursor, and Enter
# alone must never opt in to anything.
question docker single Docker "How should Docker run?" \
  "No Docker:none" colima:colima "Docker Desktop:docker-desktop"
question_help docker "colima runs Docker in the background from the command line. Docker Desktop is an app; larger companies need a paid plan for it."

# question_values <key>: the allowed answers, one per line.
question_values() {
  local vals=()
  read -ra vals <<< "${QUESTION_VALUES[$1]:-}"
  [ "${#vals[@]}" -eq 0 ] || printf '%s\n' "${vals[@]}"
}

# question_has <key> <value>: 0 if value is an allowed answer. O(1), no subshell.
question_has() {
  [ -n "${QUESTION_HAS[$1:$2]:-}" ]
}

# _question_label <key> <value>: sets REPLY to the label shown for a value.
_question_label() {
  if [ "${QUESTION_KIND[$1]:-}" = yesno ]; then
    REPLY=$2
  else
    REPLY=${QUESTION_LABEL[$1:$2]:-}
  fi
}

# question_label <key> <value>: the label shown for a value.
question_label() {
  _question_label "$1" "$2"
  printf '%s\n' "$REPLY"
}
