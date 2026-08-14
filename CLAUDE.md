# cyber-prompt — working notes

A Bash `PS1` prompt. One script (`cyber_prompt.sh`), one installer
(`install.sh`), one test suite (`tests/`).

## The rule that matters

**Reproduce before changing. Verify after changing. Never both in one step.**

Prompt bugs do not show up in the source — they show up once bash and readline
have painted into a terminal of a particular width. A change that looks right
and passes a quick eyeball can still corrupt the line on a 24-column pane, in a
different locale, or at the bottom of a scrolled screen. So:

1. Reproduce the reported behaviour first, and capture the evidence.
2. Only then change code.
3. Re-run the same reproduction and show it is gone.

If a bug cannot be reproduced, say so rather than fixing something plausible.

## How to reproduce and verify

### Automated (use this for anything repeatable)

```bash
python3 tests/test_prompt.py        # all checks
python3 tests/test_prompt.py -v     # also dump every rendered screen

python3 tests/demo.py               # look at every state, with a column ruler
python3 tests/demo.py widths        # widths | layouts | glyphs
```

`tests/ptyterm.py` runs a real interactive bash inside a real pty of a chosen
width and models the resulting screen, so tests can assert on what the user
would actually see. Two details there are load-bearing:

- Character widths come from **glibc's `wcwidth()` via ctypes** — deliberately
  the same function readline uses. Measuring with Python's `unicodedata`
  instead would let us disagree with readline and "verify" a bug away.
- The emulator always measures in a UTF-8 locale, even when the shell under
  test is in the C locale. The terminal decodes UTF-8 regardless of the shell;
  the mismatch between the two *is* the bug class, so it must show up as real
  corruption in the grid rather than being hidden.

Assertions must be falsifiable. Checking that each screen row is `<= width` is
worthless — the terminal already wrapped them, so it is true by construction.
Check the number of rows the prompt occupies instead.

### By hand, in herdr

Keep a dedicated tab (not a pane in the working tab), and clean it up after:

```bash
herdr pane split <pane> --direction right --ratio 0.75 --no-focus   # narrow pane
herdr pane run   <pane> 'bash --norc --noprofile -i'
herdr pane run   <pane> 'source ./cyber_prompt.sh'
herdr pane read  <pane> --source visible --lines 20
herdr pane resize --pane <pane> --direction left --amount 0.1       # change width
herdr pane close <pane>
```

`bash --norc --noprofile` keeps the user's own prompt out of the picture. Do
**not** use `env -i`: it strips the locale, which silently changes which bug
you are looking at.

## Invariants that are easy to break

- **Prompt width must match what readline thinks it is.** If they disagree,
  readline miscomputes the cursor column and typed input overwrites the
  prompt. Every glyph added to the prompt needs its display width recorded
  next to it in the glyph table.
- **Outside a UTF-8 locale, emit ASCII only.** bash measures the prompt in
  bytes there, so a 3-byte box-drawing character counts as 3 columns while the
  terminal draws 1. This cannot be corrected by arithmetic in this script —
  the wrong counter is readline's. Hence the ASCII glyph set. `install.sh`
  also offers a UTF-8 `LANG`, which is the better outcome; bash calls
  `setlocale()` on assignment, so setting it from `.bashrc` really does work.
- **Every ASCII glyph must be distinct from the one beside it,** and free of
  shell metacharacters. The prompt is expanded as if double-quoted, so a
  backtick corner produced `bad substitution` on every render; and using `!`
  for both the failure separator and the failure pulse rendered `--! !`,
  where the two halves of the circuit could not be told apart.
- **install.sh must stay idempotent.** It edits `~/.bashrc`. Every step
  guards itself, the `LANG` line carries a marker comment so re-runs cannot
  add a second one, an existing `LANG` of the user's is left alone, and the
  file is backed up before any edit. Test changes against a fake `$HOME`
  before running them against a real one.
- **User text is hostile.** bash expands the finished prompt as if it were
  double-quoted, so a directory or branch containing `` ` `` or `$` would be
  executed or expanded on every redraw. Anything interpolated into `PS1` goes
  through `_cyber_esc` first.
- **No `tput sc`/`rc` for positioning.** Save/restore cursor plus a trailing
  newline breaks whenever the newline scrolls the screen: the saved position
  then names a row whose contents have moved. Compose the bar into a real
  `PS1` line with computed padding instead.
- **Never emit a bare newline to place the bar.** Use `\r` when the bar must
  share a row with the prompt — a carriage return cannot scroll.
- **A SIGWINCH trap cannot re-lay-out the current prompt.** bash does run the
  trap, but readline keeps displaying the prompt string it expanded when the
  line began. `shopt -s checkwinsize` is what makes the *next* prompt correct.
  Don't re-add a trap that appears to help but doesn't.
- **The wire has to join up.** The circuit runs straight down column 0 and
  steps right only where it *branches* — that branch is the `┮` tee on the env
  line, at column 2. So the core line's corner sits at column 0 when there is
  no env line and at column 2 when there is. Indenting it unconditionally
  leaves the git-only prompt's corner hanging in mid-air. This is geometry,
  not styling: it must hold in the failure state too, where the glyphs change
  colour but not position. `test_wire_alignment` checks the actual columns.
- **Watch the fork count.** This runs before every prompt. Prefer bash string
  operations, `printf -v`, and returning through a global over `$(...)`.
  Benchmark with:
  ```bash
  time bash -c 'COLUMNS=80; source cyber_prompt.sh; for i in $(seq 200); do build_cyber_prompt; done'
  ```

## Git workflow

Small, single-purpose commits. Never commit without the suite passing.

```bash
python3 tests/test_prompt.py        # must be 0 failures
git add -A
git commit                          # subject in the imperative, body = why
git push origin main
```

- Remote is `git@github.com:no-tably/cyber-prompt.git` over SSH. The `gh` CLI
  token on this machine is expired; plain `git push` works and `gh` is not
  needed for it.
- Commit messages: say what changed and *why it was wrong*, not just what the
  new code does. These bugs are subtle enough that the reasoning is the
  valuable part.
- Ask before pushing unless the user has already said to push.
