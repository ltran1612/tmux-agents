#!/usr/bin/env bash
# Wire tmux-agents into tmux, Claude Code, Codex, opencode and GitHub Copilot CLI.
#   ./install.sh              install (safe to re-run)
#   ./install.sh --uninstall  remove everything it added
# Each file it changes is backed up once as <file>.pre-tmux-agents.
set -euo pipefail
DIR=$(cd "$(dirname "$0")" && pwd)
BIN="$DIR/tmux-agent"
TMUX_CONF=${TMUX_CONF:-$HOME/.tmux.conf}
CLAUDE_SETTINGS=${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}
CODEX_CONFIG=${CODEX_CONFIG:-$HOME/.codex/config.toml}
OPENCODE_DIR=${OPENCODE_DIR:-$HOME/.config/opencode}
COPILOT_DIR=${COPILOT_HOME:-$HOME/.copilot}
UNINSTALL=0; [ "${1:-}" = --uninstall ] && UNINSTALL=1

backup() { [ -f "$1" ] && [ ! -e "$1.pre-tmux-agents" ] && cp -p "$1" "$1.pre-tmux-agents"; return 0; }
# Put <file>.tmp in place of <file>, keeping the file's own permissions and links.
replace() { cat "$1.tmp" > "$1" && rm "$1.tmp"; }

# --- tmux ---------------------------------------------------------------
SOURCE_LINE="source-file $DIR/agents.tmux.conf"
OURS='^source-file .*/agents[.]tmux[.]conf$'   # our line, whatever path it was installed from
touch "$TMUX_CONF"; backup "$TMUX_CONF"
if [ $UNINSTALL = 1 ]; then
  grep -v "$OURS" "$TMUX_CONF" > "$TMUX_CONF.tmp" || true
  replace "$TMUX_CONF"
elif grep -q "$OURS" "$TMUX_CONF"; then
  # Already there: fix the path if the repo moved, but keep the line where it is,
  # so settings placed after it still win.
  awk -v ours="$OURS" -v line="$SOURCE_LINE" '$0 ~ ours { print line; next } { print }' "$TMUX_CONF" > "$TMUX_CONF.tmp"
  replace "$TMUX_CONF"
else
  [ -s "$TMUX_CONF" ] && [ -n "$(tail -c1 "$TMUX_CONF")" ] && echo >> "$TMUX_CONF"   # no final newline
  echo "$SOURCE_LINE" >> "$TMUX_CONF"
fi
if [ $UNINSTALL = 0 ]; then
  # Reload the whole file, not just ours, so settings placed after our line still win.
  tmux source-file "$TMUX_CONF" 2>/dev/null && echo "tmux:     loaded into the running server" || echo "tmux:     will load when tmux next starts"
else
  echo "tmux:     removed from $TMUX_CONF (restart tmux to drop the live settings)"
fi

# --- Claude Code --------------------------------------------------------
if command -v claude >/dev/null 2>&1 || [ -f "$CLAUDE_SETTINGS" ]; then
  if ! command -v jq >/dev/null 2>&1; then
    echo "claude:   skipped, jq is not installed"
  else
    mkdir -p "$(dirname "$CLAUDE_SETTINGS")"; [ -f "$CLAUDE_SETTINGS" ] || echo '{}' > "$CLAUDE_SETTINGS"
    backup "$CLAUDE_SETTINGS"
    # event:matcher:state
    HOOKS='SessionStart::idle UserPromptSubmit::working PostToolUse::working Notification:permission_prompt|elicitation_dialog:waiting Stop::done SessionEnd::off'
    jq --arg bin "$BIN" --arg spec "$HOOKS" --argjson remove "$UNINSTALL" '
      def ours: any(.hooks[]?; (.command // "") | contains("tmux-agent set "));
      reduce ($spec | split(" ")[] | split(":")) as [$ev, $m, $state] (.;
        .hooks[$ev] = ((.hooks[$ev] // []) | map(select(ours | not)))
        | if $remove == 0 then
            .hooks[$ev] += [ (if $m == "" then {} else {matcher: $m} end)
              + {hooks: [{type: "command", command: "\($bin) set \($state) claude >/dev/null 2>&1"}]} ]
          else . end
        | if .hooks[$ev] == [] then del(.hooks[$ev]) else . end)
      | if .hooks == {} then del(.hooks) else . end
    ' "$CLAUDE_SETTINGS" > "$CLAUDE_SETTINGS.tmp"
    replace "$CLAUDE_SETTINGS"
    [ $UNINSTALL = 0 ] && echo "claude:   hooks added to $CLAUDE_SETTINGS (restart running sessions)" || echo "claude:   hooks removed"
  fi
fi

# --- Codex (only reports end of turn) -----------------------------------
if [ -f "$CODEX_CONFIG" ]; then
  backup "$CODEX_CONFIG"
  grep -v 'tmux-agent' "$CODEX_CONFIG" > "$CODEX_CONFIG.tmp" || true
  if [ $UNINSTALL = 1 ]; then
    replace "$CODEX_CONFIG"; echo "codex:    notify removed"
  elif grep -qE '^[[:space:]]*notify[[:space:]]*=' "$CODEX_CONFIG.tmp"; then
    rm "$CODEX_CONFIG.tmp"
    echo "codex:    skipped, $CODEX_CONFIG already has a notify command"
  else
    { echo "notify = [\"$BIN\", \"set\", \"done\", \"codex\"]"; cat "$CODEX_CONFIG.tmp"; } > "$CODEX_CONFIG"
    rm "$CODEX_CONFIG.tmp"
    echo "codex:    notify added to $CODEX_CONFIG"
  fi
fi

# --- opencode -----------------------------------------------------------
if [ -d "$OPENCODE_DIR" ]; then
  PLUGIN="$OPENCODE_DIR/plugins/tmux-agent.js"
  if [ $UNINSTALL = 1 ]; then
    rm -f "$PLUGIN"; echo "opencode: plugin removed"
  else
    mkdir -p "$OPENCODE_DIR/plugins"
    cat > "$PLUGIN" <<JS
// Installed by tmux-agents. Reports opencode's state to tmux.
export const TmuxAgent = async ({ \$ }) => {
  const set = (state) => \$\`$BIN set \${state} opencode\`.quiet().nothrow()
  return {
    event: async ({ event }) => {
      const t = event.type
      if (t === "session.idle") await set("done")
      else if (t === "permission.asked" || t === "permission.updated") await set("waiting")
      else if (t === "permission.replied") await set("working")
      else if (t === "session.status" && event.properties?.status?.type === "busy") await set("working")
    },
  }
}
JS
    echo "opencode: plugin written to $PLUGIN"
  fi
fi

# --- GitHub Copilot CLI -------------------------------------------------
if command -v copilot >/dev/null 2>&1 || [ -d "$COPILOT_DIR" ]; then
  HOOKS_FILE="$COPILOT_DIR/hooks/tmux-agent.json"
  if [ $UNINSTALL = 1 ]; then
    rm -f "$HOOKS_FILE"; echo "copilot:  hooks removed"
  else
    mkdir -p "$COPILOT_DIR/hooks"
    hook() { printf '"%s": [{"type": "command", "bash": "%s %s copilot >/dev/null 2>&1", "timeoutSec": 5}]' "$1" "$BIN" "$2"; }
    cat > "$HOOKS_FILE" <<JSON
{
  "version": 1,
  "hooks": {
    $(hook sessionStart "set idle"),
    $(hook userPromptSubmitted "set working"),
    $(hook postToolUse "set working"),
    $(hook notification notification),
    $(hook agentStop "set done"),
    $(hook sessionEnd "set off")
  }
}
JSON
    echo "copilot:  hooks written to $HOOKS_FILE (restart running sessions)"
  fi
else
  echo "copilot:  not installed, skipped (re-run this after installing it)"
fi
