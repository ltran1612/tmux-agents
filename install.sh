#!/usr/bin/env bash
# Wire tmux-agents into tmux, Claude Code, Codex, opencode and GitHub Copilot CLI.
#   ./install.sh              install (safe to re-run)
#   ./install.sh --uninstall  remove everything it added
# Each existing file it edits is backed up once as <file>.pre-tmux-agents.
set -euo pipefail
DIR=$(cd "$(dirname "$0")" && pwd)
BIN="$DIR/tmux-agent"
TMUX_CONF=${TMUX_CONF:-$HOME/.tmux.conf}
CLAUDE_SETTINGS=${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}
CODEX_CONFIG=${CODEX_CONFIG:-$HOME/.codex/config.toml}
OPENCODE_PLUGIN=${OPENCODE_DIR:-$HOME/.config/opencode}/plugins/tmux-agent.js
COPILOT_HOOKS=${COPILOT_HOME:-$HOME/.copilot}/hooks/tmux-agent.json
UNINSTALL=0; [ "${1:-}" = --uninstall ] && UNINSTALL=1
command -v jq >/dev/null 2>&1 || { echo "install.sh needs jq" >&2; exit 1; }

say() { printf '%-9s %s\n' "$1:" "$2"; }
# Is this tool here? True if its command is on PATH or its config directory exists.
found() { command -v "$1" >/dev/null 2>&1 || [ -d "$2" ]; }
backup() { [ -f "$1" ] && [ ! -e "$1.pre-tmux-agents" ] && cp -p "$1" "$1.pre-tmux-agents"; return 0; }
# Put <file>.tmp in place of <file>, keeping the file's own permissions and links.
replace() { cat "$1.tmp" > "$1" && rm "$1.tmp"; }

# --- tmux: one source-file line in ~/.tmux.conf ---------------------------
SOURCE_LINE="source-file $DIR/agents.tmux.conf"
OURS='^source-file .*/agents[.]tmux[.]conf$'   # our line, whatever path it was installed from
touch "$TMUX_CONF"; backup "$TMUX_CONF"
if [ $UNINSTALL = 1 ]; then
  grep -v "$OURS" "$TMUX_CONF" > "$TMUX_CONF.tmp" || true
  replace "$TMUX_CONF"
  say tmux "removed from $TMUX_CONF (restart tmux to drop the live settings)"
else
  if grep -q "$OURS" "$TMUX_CONF"; then
    # Already there: fix the path if the repo moved, but keep the line where it is,
    # so settings placed after it still win.
    awk -v ours="$OURS" -v line="$SOURCE_LINE" '$0 ~ ours { print line; next } { print }' "$TMUX_CONF" > "$TMUX_CONF.tmp"
    replace "$TMUX_CONF"
  else
    [ -s "$TMUX_CONF" ] && [ -n "$(tail -c1 "$TMUX_CONF")" ] && echo >> "$TMUX_CONF"   # no final newline
    echo "$SOURCE_LINE" >> "$TMUX_CONF"
  fi
  # Reload the whole file, not just ours, for the same reason.
  if tmux source-file "$TMUX_CONF" 2>/dev/null; then say tmux "loaded into the running server"
  else say tmux "will load when tmux next starts"
  fi
fi

# --- Claude Code: hooks merged into settings.json -------------------------
if ! found claude "$(dirname "$CLAUDE_SETTINGS")"; then
  say claude "not found, skipped"
else
  mkdir -p "$(dirname "$CLAUDE_SETTINGS")"; [ -f "$CLAUDE_SETTINGS" ] || echo '{}' > "$CLAUDE_SETTINGS"
  backup "$CLAUDE_SETTINGS"
  # event:matcher:state
  HOOKS='SessionStart::idle UserPromptSubmit::working PostToolUse::working Notification:permission_prompt|elicitation_dialog:waiting Stop::done SessionEnd::off'
  jq --arg bin "$BIN" --arg spec "$HOOKS" --argjson remove "$UNINSTALL" '
    def ours: any(.hooks[]?; (.command // "") | contains("tmux-agent set "));
    reduce ($spec | split(" ")[] | split(":")) as [$ev, $m, $state] (.;
      .hooks[$ev] = ((.hooks[$ev] // []) | map(select(ours | not)))   # drop ours, then re-add
      | if $remove == 0 then
          .hooks[$ev] += [ (if $m == "" then {} else {matcher: $m} end)
            + {hooks: [{type: "command", command: "\($bin) set \($state) claude >/dev/null 2>&1"}]} ]
        else . end
      | if .hooks[$ev] == [] then del(.hooks[$ev]) else . end)        # leave no empty keys behind
    | if .hooks == {} then del(.hooks) else . end
  ' "$CLAUDE_SETTINGS" > "$CLAUDE_SETTINGS.tmp"
  replace "$CLAUDE_SETTINGS"
  if [ $UNINSTALL = 1 ]; then say claude "hooks removed"
  else say claude "hooks added to $CLAUDE_SETTINGS (restart running sessions)"
  fi
fi

# --- Codex: a notify line in config.toml (it only reports end of turn) ----
if ! found codex "$(dirname "$CODEX_CONFIG")"; then
  say codex "not found, skipped"
else
  mkdir -p "$(dirname "$CODEX_CONFIG")"; touch "$CODEX_CONFIG"; backup "$CODEX_CONFIG"
  rest=$(grep -v 'tmux-agent' "$CODEX_CONFIG" || true)   # the file without our line
  if [ $UNINSTALL = 1 ]; then
    printf '%s\n' "$rest" > "$CODEX_CONFIG"; say codex "notify removed"
  elif grep -qE '^[[:space:]]*notify[[:space:]]*=' <<<"$rest"; then
    say codex "skipped, $CODEX_CONFIG already has a notify command"
  else
    printf 'notify = ["%s", "set", "done", "codex"]\n%s\n' "$BIN" "$rest" > "$CODEX_CONFIG"   # top-level keys go first in TOML
    say codex "notify added to $CODEX_CONFIG"
  fi
fi

# --- opencode: a plugin file ---------------------------------------------
if ! found opencode "$(dirname "$(dirname "$OPENCODE_PLUGIN")")"; then
  say opencode "not found, skipped"
elif [ $UNINSTALL = 1 ]; then
  rm -f "$OPENCODE_PLUGIN"; say opencode "plugin removed"
else
  mkdir -p "$(dirname "$OPENCODE_PLUGIN")"
  cat > "$OPENCODE_PLUGIN" <<JS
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
  say opencode "plugin written to $OPENCODE_PLUGIN"
fi

# --- GitHub Copilot CLI: a user-level hooks file --------------------------
if ! found copilot "$(dirname "$(dirname "$COPILOT_HOOKS")")"; then
  say copilot "not found, skipped"
elif [ $UNINSTALL = 1 ]; then
  rm -f "$COPILOT_HOOKS"; say copilot "hooks removed"
else
  mkdir -p "$(dirname "$COPILOT_HOOKS")"
  jq -n --arg bin "$BIN" '{version: 1, hooks: (
    {sessionStart: "set idle", userPromptSubmitted: "set working", postToolUse: "set working",
     notification: "notification", agentStop: "set done", sessionEnd: "set off"}
    | map_values([{type: "command", bash: "\($bin) \(.) copilot >/dev/null 2>&1", timeoutSec: 5}]))}' > "$COPILOT_HOOKS"
  say copilot "hooks written to $COPILOT_HOOKS (restart running sessions)"
fi
