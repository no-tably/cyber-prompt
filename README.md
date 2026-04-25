# cyber-prompt

A cyberdeck-styled Bash PS1 prompt with a fused-circuit aesthetic. Displays context-aware modules for identity, git status, environment toolchains, and a right-aligned clock — all in a compact, readable layout.

```
[ 14:32 🕑 ]
┌──⌗ [ ⎇ main ]
┕─┮─📦 ( node )
┕─ 💻⇠[ ian ]─{ ~/p/cyber-prompt }─╼⁝ ⌁
```

---

## Requirements

- **Bash** 4+
- **[Nerd Fonts](https://www.nerdfonts.com/)** — required for box-drawing characters and some icons to render correctly (e.g. `⎇`, `⌗`, `╼`, `┕`, `┮`)
- `tput` — for terminal width detection and cursor save/restore (standard on most Linux/macOS systems)
- `git` — for git module (gracefully skipped if not present)

---

## Install

```bash
git clone <repo-url> ~/projects/cyber-prompt
cd ~/projects/cyber-prompt
./install.sh
source ~/.bashrc
```

The install script will:
1. Create `~/.config/cyber-prompt/`
2. Symlink `cyber_prompt.sh` into that directory
3. Append a `source` block to your `~/.bashrc`

---

## Features

### Right-aligned clock
Displays the current time (`HH:MM`) with a clock emoji, right-aligned to the terminal width. Updates on every prompt render.

### Identity module
Shows your username with a computer icon. On SSH sessions, automatically switches to `user@host` format with a globe icon.

| Context | Display |
|---------|---------|
| Local   | `💻⇠[ user ]` |
| SSH     | `🌍⇠[ user@host ]` |

### Path compression
Long paths are compressed to single-character directory prefixes, keeping the prompt tight:

```
~/projects/some/deep/directory  →  ~/p/s/d/directory
```

### Git module
Detects git repos and shows the current branch. The icon changes when there are uncommitted changes.

| State | Icon |
|-------|------|
| Clean | `⎇` |
| Dirty | `✘` |

### Environment toolchain detection
Detects the active development environment and shows it inline. Detection priority:

| Environment | Icon | Detection |
|-------------|------|-----------|
| direnv      | `✦`  | `$DIRENV_DIR` |
| uv (Python) | `❄️` | `$VIRTUAL_ENV` + `uv.lock` |
| virtualenv  | `🐍` | `$VIRTUAL_ENV` |
| Bun         | `🍔` | `bun.lockb` |
| Rust        | `🦀` | `Cargo.toml` |
| Go          | `🐹` | `go.mod` |
| Node        | `📦` | `package.json` |

### Exit code indicator
When the last command exits with a non-zero code, the prompt circuit switches to red — the joint, tether, separator, and pulse all change color.

| State   | Pulse | Color |
|---------|-------|-------|
| Success | `⌁`   | Cyan  |
| Failure | `⚡`   | Red   |

### Right bar indicators
The right-aligned bar shows live status indicators alongside the clock. Each appears only when relevant:

| Indicator | Icon | Condition |
|-----------|------|-----------|
| Battery   | `󰁹 󰂁 󰁿 󰁻 󰁺` (level-based) | Discharging or below `CYBER_BATTERY_THRESHOLD` |
| Background jobs | `⚙ N` | When suspended/background jobs exist |
| Python version  | `🐍 3.12` | When inside a virtualenv (`$VIRTUAL_ENV` set) |
| Clock     | `HH:MM 🕑` | Always shown (rightmost) |

Normal: `[ 󰁹 72% │ ⚙ 2 │ 🐍 3.12 │ 14:32 🕑 ]`
Compact: `[󰁹72|⚙2|🐍3.12|14:32🕑]`

### Auto-compact mode
When `CYBER_COMPACT=1` (default), the prompt measures its own display width and progressively shrinks to fit the terminal. Stages:

| Level | Change |
|-------|--------|
| 1 | `[ ian ]` → `[i]` (first letter, tight brackets) |
| 2 | Branch name → first 8 chars + `…` |
| 3 | Env name → first 3 chars |
| 5 | Right bar: pipe separator, icon+value squished |

### Multi-line layout
- With git or env info: three-line prompt with branch/env headers
- Plain shell: single-line compact prompt

---

## Configuration

Set these in your `.bashrc` before sourcing the script.

| Variable | Default | Description |
|----------|---------|-------------|
| `CYBER_SHOW_RIGHT` | `1` | Show (`1`) or hide (`0`) the entire right bar (clock + all indicators) |
| `CYBER_COMPACT` | `1` | Enable (`1`) auto-compact mode; prompt shrinks progressively on narrow terminals |
| `CYBER_BATTERY_THRESHOLD` | `80` | Show battery indicator when below this `%` or when discharging |

Example — disable right bar and compact mode:
```bash
export CYBER_SHOW_RIGHT=0
export CYBER_COMPACT=0
source ~/.config/cyber-prompt/cyber_prompt.sh
```

---

## How it works

The prompt is driven by `PROMPT_COMMAND=build_cyber_prompt`, which runs before each prompt render. The right-aligned clock uses `tput sc`/`tput rc` (save/restore cursor) so it doesn't consume a prompt line.
