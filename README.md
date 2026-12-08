# tmux-agents

See what every AI agent in tmux is doing, and get told when one needs you.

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
- When an agent starts waiting or finishes and you are not looking at its pane, you get a desktop notification and a message in tmux.
- `tmux-agent list` prints the same table in a shell.

Any other tool can report itself: run `tmux-agent set <working|waiting|done|idle|off> <name>` from inside its pane.

Codex only reports the end of a turn, so it shows ✔ and ○ but never ● or ▲.

## Floating terminal and saved layouts

- `prefix g` toggles a floating terminal over whatever you are doing. It keeps running while hidden, and each tmux session has its own.
- `prefix S` saves the current window's panes (sizes, directories, running programs) under a name.
- `prefix O` opens a saved layout as a new window.
- `tmux-layout save <name> --session` saves every window; `tmux-layout list` and `tmux-layout rm <name>` manage them.

Layouts are small text files in `~/.config/tmux-layouts`. Each `pane` line is `directory|command`; edit the command to change what starts there (only the program name is recorded, not its arguments).

## Easier keys

Hold Alt, no prefix needed:

| Key | Action |
|-----|--------|
| Alt+h/j/k/l | move between panes |
| Alt+Shift+h/j/k/l | resize the pane |
| Alt+1..9, Alt+, Alt+. | go to a window, previous, next |
| Alt+n | new pane (splits whichever way leaves bigger panes) |
| Alt+c, Alt+z | new window, zoom |
| Alt+a, Alt+u | all agents, next agent needing you |
| Alt+g | floating terminal |
| Alt+/ | key hints |

The prefix is `Ctrl-a` (press it twice to send a real Ctrl-a). After the prefix: `|` and `-` split, `R` reloads the config. Windows are numbered from 1.
All of it is in `keys.tmux.conf`; delete any line you do not want.
