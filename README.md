# cyber-prompt

A cyberdeck-styled Bash PS1 prompt with a fused-circuit aesthetic. Displays context-aware modules for identity, git status, environment toolchains, and a right-aligned clock — all in a compact, readable layout.

```
┌──⌗ [ ⎇ main ]                                   [ 14:32 🕑 ]
┕─┮─📦 ( node )
  ┕─💻⇠[ ian ]─{ ~/p/cyber-prompt }─╼⁝ ⌁
```

It measures itself against the terminal width and shrinks to fit, down to
about 20 columns — see [Auto-compact mode](#auto-compact-mode).

---

## Requirements

- **Bash** 4+
- **A UTF-8 locale** — for the full glyph prompt. Without one the prompt
  automatically falls back to ASCII; see [Locale and glyphs](#locale-and-glyphs).
- **[Nerd Fonts](https://www.nerdfonts.com/)** — required for box-drawing characters and some icons to render correctly (e.g. `⎇`, `⌗`, `╼`, `┕`, `┮`)
- `git` — for git module (gracefully skipped if not present)
- `tput` — only as a fallback when `$COLUMNS` is unset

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
2. Symlink `cyber_prompt.sh` into that directory (an existing regular file is
   moved aside to `.bak` first)
3. Set `export LANG=<a UTF-8 locale>` in `~/.bashrc` **if** the shell is not
   already using one — see [Locale and glyphs](#locale-and-glyphs)
4. Append a `source` block to your `~/.bashrc`

Every step is idempotent and skips itself if already done, so re-running the
installer to pick up changes is safe. It will not overwrite a `LANG` you set
yourself, and it backs `~/.bashrc` up to `~/.bashrc.cyber-prompt.bak` before
editing it.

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

| State | Icon | ASCII |
|-------|------|-------|
| Clean | `⎇` | `*` |
| Dirty | `✘` | `!` |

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

| State   | Separator | Pulse | ASCII   | Color |
|---------|-----------|-------|---------|-------|
| Success | `⁝`       | `⌁`   | `: >`   | Cyan  |
| Failure | `❘`       | `⚡`   | `\| !`  | Red   |

The separator and the pulse are always different characters, in both glyph
sets — they are the two halves of the circuit tail and mean different things.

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

The bar is fitted to the space left over on the header line. If it doesn't fit
it tightens its separators, then drops the clock face, then sheds indicators
from the left (battery, then jobs, then python). The time itself is the last
thing to go, and the bar is omitted entirely rather than allowed to overflow.

### Auto-compact mode
When `CYBER_COMPACT=1` (default), the prompt computes its own display width and
progressively shrinks to fit the terminal. Every component's width is known
exactly, so the room left for the path is arithmetic rather than guesswork.

| Stage | Change |
|-------|--------|
| 1 | `[ ian ]` → `[i]` (first letter, tight brackets); `@hostname` → `@h` |
| 2 | Branch name → first 8 chars + `…` |
| 3 | Env name → first 3 chars |
| 4 | Path → final component only, then truncated to fit, then dropped |
| 5 | Right bar tightens, sheds indicators, or is omitted |

At 100 columns down to about 20, the result looks like this:

```
120  ┌──⌗ [ ✘ main ]                                        [ 14:32 🕑 ]
     ┕─💻⇠[ ian ]─{ ~/w/p/cyber-prompt }─╼⁝ ⌁

 57  ┌──⌗ [ ✘ main ]                              [ 14:32 🕑 ]
     ┕─💻⇠[ ian ]─{ ~/w/p/cyber-prompt }─╼⁝ ⌁

 38  ┌──⌗ [ ✘ main ]           [ 14:32 🕑 ]
     ┕─💻⇠[i]─{ ~/w/p/cyber-prompt }─╼⁝ ⌁

 30  ┌──⌗ [ ✘ main ]   [ 14:32 🕑 ]
     ┕─💻⇠[i]─{ cyber-pro… }─╼⁝ ⌁

 20  ┌──⌗ [ ✘ main ]
     ┕─💻⇠[i]─╼⁝ ⌁
```

### Circuit alignment
The wire runs down column 0 and steps right only where it branches — that
branch is the `┮` tee on the env line. So the core line's corner sits under
whatever it hangs from, in every layout and in the failure state too:

```
git only          git + env          env only
┌──⌗ [ ⎇ main ]   ┌──⌗ [ ⎇ main ]    ┌─┮─📦 ( node )
┕─💻⇠[ ian ]…     ┕─┮─📦 ( node )      ┕─💻⇠[ ian ]…
                    ┕─💻⇠[ ian ]…
```

### Locale and glyphs
Outside a UTF-8 locale bash measures a prompt in **bytes rather than display
columns**, so a 3-byte box-drawing character counts as 3 while the terminal
draws 1. readline's cursor arithmetic then drifts, and typed input starts
overwriting the prompt. No arithmetic in this script can correct that — the
counter that is wrong belongs to readline.

So the prompt detects the locale and switches to an ASCII glyph set where one
byte really is one column:

```
+--# [ * main ]                                      [ 10:21 ]
+-#<[ ian ]-{ ~/w/p/cyber-prompt }--: >
```

and after a failed command, where `:` becomes `|` and `>` becomes `!`:

```
+--# [ * main ]                                      [ 10:21 ]
+-#<[ ian ]-{ ~/w/p/cyber-prompt }--| !
```

`install.sh` sets `export LANG=<a UTF-8 locale>` in `~/.bashrc` when it finds
the shell isn't using one, preferring `C.utf8` — the conservative choice, since
it keeps C collation semantics and changes only the encoding. It leaves an
existing `LANG` of your own alone, and won't add a second copy on re-runs.

bash calls `setlocale()` when `LANG` is assigned, so exporting it from
`~/.bashrc` does take effect for the prompts drawn afterwards.

`CYBER_GLYPHS` forces the choice. Note that `unicode` in a non-UTF-8 locale
reintroduces exactly the corruption described above — it exists for terminals
whose locale name doesn't contain "UTF-8" but which handle it correctly anyway.

### Multi-line layout
- With git or env info: header lines for branch/env, then the core line. The
  status bar rides on the first header line, so it costs no extra row.
- Plain shell: a single line, with the bar right-aligned beside it.

---

## Configuration

Set these in your `.bashrc` before sourcing the script.

| Variable | Default | Description |
|----------|---------|-------------|
| `CYBER_SHOW_RIGHT` | `1` | Show (`1`) or hide (`0`) the entire right bar (clock + all indicators) |
| `CYBER_COMPACT` | `1` | Enable (`1`) auto-compact mode; prompt shrinks progressively on narrow terminals |
| `CYBER_BATTERY_THRESHOLD` | `80` | Show battery indicator when below this `%` or when discharging |
| `CYBER_GLYPHS` | `auto` | `auto` picks unicode or ascii from the locale; `unicode` and `ascii` force it |

Example — disable right bar and compact mode:
```bash
export CYBER_SHOW_RIGHT=0
export CYBER_COMPACT=0
source ~/.config/cyber-prompt/cyber_prompt.sh
```

---

## How it works

The prompt is driven by `PROMPT_COMMAND=build_cyber_prompt`, which runs before
each prompt render. An existing `PROMPT_COMMAND` set by another tool is
appended to rather than replaced.

Everything hinges on the prompt's display width matching what readline believes
it is. When those disagree, readline computes the wrong cursor column and typed
input lands on top of the prompt. So each glyph carries its display width
alongside it, and text that comes from outside (paths, branch names) is
measured with `${#var}` — which counts characters in a UTF-8 locale and bytes
in a C locale, exactly matching what bash itself counts in each case.

The status bar is built as ordinary text with a known width and placed with
computed padding. It is *not* positioned with `tput sc`/`tput rc`: that
approach ends the bar with a newline, and a newline on the bottom row scrolls
the screen, after which the saved cursor position names a row whose contents
have moved — leaving the bar stranded on a line of its own showing a time that
never updates. Where the bar has to share a row with the prompt, a carriage
return brings the cursor back to column 0, because a carriage return cannot
scroll.

The clock uses bash's own `\D{%H:%M}` escape rather than `$(date)`: one fewer
process per prompt, substituted when bash expands `PS1`.

`shopt -s checkwinsize` keeps `$COLUMNS` current so the next prompt after a
resize is built for the new width. There is deliberately no `SIGWINCH` trap:
bash does run one, but readline goes on displaying the prompt string it
expanded when the line began, so rebuilding `PS1` from a trap changes nothing
on screen while costing a `git status` per resize event.

---

## Tests

```bash
python3 tests/test_prompt.py        # all checks
python3 tests/test_prompt.py -v     # also dump every rendered screen

python3 tests/demo.py               # see every state, with a column ruler
python3 tests/demo.py widths        # widths | layouts | glyphs
```

The suite drives a real interactive bash inside a real pty of a chosen width
and models the resulting screen, so it can assert on what you would actually
see: that the prompt does not wrap, that typed input never destroys it, that
the bar stays on the header line even when the screen scrolls, and that a
directory named `` `id` `` is rendered rather than executed. Character widths
come from glibc's `wcwidth()` — the same function readline uses.
