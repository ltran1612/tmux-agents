# tmux-agents

See what every AI agent in tmux is doing, and get told when one needs you.

Needs tmux 3.4 or newer and bash 4 or newer; the installer also needs `jq`.

    ./install.sh              # safe to re-run
    ./install.sh --uninstall

| Badge | Meaning |
|-------|---------|
| ▲ | waiting for your input (permission prompt, question) |
| ✔ | finished and you have not looked yet |
| ● | working |
| ○ | idle |

- Each window in the status bar shows a badge per agent inside it; the right side shows totals across all sessions.
- `prefix a` opens a menu of all agents, most urgent first; press its number to jump there.
- `prefix A` jumps straight to the next agent that needs you.
- `prefix b` goes back to where you were before that jump, in any session; press it again to return to the agent.
- When an agent starts waiting or finishes and you are not looking at its pane, you get a desktop notification and a message in tmux.
- `tmux-agent list` prints the same table in a shell.

Any other tool can report itself: run `tmux-agent set <working|waiting|done|idle|off> <name>` from inside its pane, while the tool is the program in the foreground. A pane sitting at a shell prompt counts as "agent gone" and is cleared, so a tool started through a wrapper script must be `exec`ed by that script.

`install.sh` sets this up for Claude Code, Codex, opencode and GitHub Copilot CLI, whichever are installed. Codex only reports the end of a turn, so it shows ✔ and ○ but never ● or ▲.

## Floating terminal and saved layouts

- `prefix g` toggles a floating terminal over whatever you are doing. It keeps running while hidden, and each tmux session has its own.
- `prefix S` saves the current window's panes (sizes, directories, running programs) under a name.
- `prefix O` opens a saved layout as a new window.
- `tmux-layout save <name> --session` saves every window; `tmux-layout list` and `tmux-layout rm <name>` manage them.

Layouts are small text files in `~/.config/tmux-layouts`. Each `pane` line is `directory|command`; edit the command to change what starts there (only the program name is recorded, not its arguments).

## Easier keys

The prefix is `Ctrl-a`, and `Ctrl-b` works as a second one (press either twice to send the real key). Every shortcut is the prefix then one key:

| Key | Action |
|-----|--------|
| h / j / k / l | move between panes |
| Ctrl+h / j / k / l | the same without releasing Ctrl; repeatable |
| H / J / K / L | resize the pane (repeatable) |
| 1..9, n, p | go to a window, next, previous |
| \| , - , Enter | split right, split down, split whichever way leaves bigger panes |
| c, z, x | new window, zoom, close pane |
| a, A, b | all agents, next agent needing you, back to where you jumped from |
| t | show or hide a second status line: every tmux session as a tab, each followed by its agents |
| g | floating terminal |
| S, O | save layout, open layout |
| ? | key hints |
| R | reload the config |

Ctrl can stay held after the prefix for most lowercase letters and Enter (`keys.tmux.conf` lists them). Window numbers 1-9 work held too. It cannot for `a`, `b`, capitals or symbols.

Windows are numbered from 1. Every binding, and the `prefix ?` menu, is in `keys.tmux.conf`.
