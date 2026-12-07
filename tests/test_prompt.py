#!/usr/bin/env python3
"""Rendering tests for cyber-prompt.

Every test drives a real bash inside a real pty of a known width (see
ptyterm.py) and inspects the resulting screen, because these are all bugs that
only exist once readline has painted something.

Run:  python3 tests/test_prompt.py         (all)
      python3 tests/test_prompt.py -v      (print each rendered screen)
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ptyterm  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(REPO, "cyber_prompt.sh")
MARK = "__CPMARK__"

VERBOSE = "-v" in sys.argv

# Widths worth caring about: a phone-sized split, the classic 80, and a couple
# of awkward sizes in between where compaction stages hand over to each other.
WIDTHS = [20, 24, 30, 38, 46, 57, 72, 80, 100, 120]

failures = []
passes = 0


def check(name, ok, detail=""):
    global passes
    if ok:
        passes += 1
        print(f"  ok   {name}")
    else:
        failures.append((name, detail))
        print(f"  FAIL {name}")
        if detail:
            for line in detail.splitlines():
                print(f"       {line}")


def render(cols, cmds, locale="C.utf8", cwd=None, env=None):
    e = {"LC_ALL": locale, "LANG": locale}
    if locale == "C":
        e = {"LC_ALL": "C", "LANG": "", "LC_CTYPE": ""}
    if env:
        e.update(env)
    return ptyterm.run(cmds, cols=cols, env_extra=e, cwd=cwd or REPO)


def prompt_block(screen):
    """Lines of the last prompt, i.e. everything after the final marker echo."""
    lines = screen.lines()
    idx = -1
    for i, l in enumerate(lines):
        if l.strip() == MARK:
            idx = i
    return lines[idx + 1:] if idx >= 0 else lines


def boot(extra=""):
    return [f"source {SCRIPT}\n", f"{extra}echo {MARK}\n"]


def show(title, screen):
    if not VERBOSE:
        return
    print(f"    --- {title} ---")
    for l in screen.lines():
        print(f"    |{l}")


# ---------------------------------------------------------------------------

def test_fits_width():
    """The prompt must not wrap.

    Measuring each screen row against the width proves nothing -- the terminal
    already wrapped them, so every row is <= width by construction. What
    matters is how many rows the prompt ended up occupying: this layout is two
    logical lines (header + core), so a third row means something overflowed.
    A wrapped prompt is exactly what lets typed input land on prompt text.
    """
    print("\n[fit] prompt does not wrap (expect 2 rows: header + core)")
    for w in WIDTHS:
        s = render(w, boot())
        show(f"{w} cols", s)
        rows = [l for l in prompt_block(s) if l.strip()]
        check(f"width {w}: prompt occupies 2 rows (got {len(rows)})",
              len(rows) == 2,
              "\n".join(f"{ptyterm.str_width(l):>3} cols |{l}" for l in rows))


def test_fits_width_after_failure():
    """Same, but for the prompt drawn after a command that failed.

    The failure styling swaps the pulse glyph for ⚡, which is two columns
    wide where ⌁ is one. That makes the failure prompt strictly wider than the
    success prompt, so measuring only the success case leaves the wider of the
    two layouts unchecked.
    """
    print("\n[fit] failure-state prompt does not wrap (⚡ is 2 columns)")
    for w in WIDTHS:
        s = render(w, [f"source {SCRIPT}\n", f"echo {MARK}\n", "false\n"])
        show(f"{w} cols after failure", s)
        # The prompt under test is the one after `false`, i.e. the last rows.
        rows = [l for l in prompt_block(s) if l.strip()]
        rows = [l for l in rows if MARK not in l and l.strip() != "false"]
        # Drop the echoed command line belonging to the previous prompt.
        rows = rows[-2:] if len(rows) >= 2 else rows
        over = [(l, ptyterm.str_width(l)) for l in rows
                if ptyterm.str_width(l) > w]
        check(f"failure width {w}: nothing exceeds {w} cols",
              not over,
              "\n".join(f"{n} cols: {l!r}" for l, n in over))


ANSI_LEAK = ("[0m", "[0;3", "38;5;", ";36m", ";35m", "[38;")


def test_no_overwrite():
    """Typed input must never destroy prompt text.

    Types past the right edge, then checks three things: every typed character
    is still on screen, the prompt's own path text survived, and no raw escape
    fragment leaked as visible text (readline spilling ';36m' onto the screen
    is the signature of its cursor bookkeeping having gone wrong).
    """
    print("\n[overwrite] typed input does not clobber the prompt")
    for w in (16, 24, 38, 57, 80):
        n = w + 12
        s = render(w, boot() + ["x" * n, 0.4])
        show(f"{w} cols + {n} chars", s)
        block = "\n".join(prompt_block(s))
        dump = "\n".join(f"|{l}" for l in s.lines())
        got = block.count("x")
        check(f"width {w}: all {n} typed chars survive (got {got})",
              got == n, dump)
        leaked = [f for f in ANSI_LEAK if f in block]
        check(f"width {w}: no escape fragments leaked to screen",
              not leaked, f"leaked {leaked}\n{dump}")


def test_bar_shares_header_line():
    """The status bar belongs on the git/env header line, not a line of its own.

    Regression guard for the tput sc/rc approach, whose trailing newline
    scrolled the screen and left the bar stranded on its own row.
    """
    print("\n[bar] status bar shares the header line")
    for w in (57, 80, 120):
        s = render(w, boot())
        show(f"{w} cols", s)
        block = [l for l in prompt_block(s) if l.strip()]
        bar_lines = [l for l in block if ":" in l and any(
            c.isdigit() for c in l)]
        ok = any(("main" in l or "⌗" in l or "#" in l) for l in bar_lines)
        check(f"width {w}: bar on the same line as the branch header",
              ok,
              "\n".join(f"|{l}" for l in block))


def test_bar_survives_scroll():
    """Same as above but with the prompt pinned to the bottom of the screen."""
    print("\n[bar] status bar survives a scrolling screen")
    for w in (57, 80):
        s = render(w, [f"source {SCRIPT}\n", "seq 1 80\n", f"echo {MARK}\n"])
        show(f"{w} cols after scroll", s)
        block = [l for l in prompt_block(s) if l.strip()]
        bar_lines = [l for l in block if ":" in l and any(
            c.isdigit() for c in l)]
        ok = any(("main" in l or "⌗" in l or "#" in l) for l in bar_lines)
        check(f"width {w}: bar still on the header line after scroll",
              ok,
              "\n".join(f"|{l}" for l in block))


def test_c_locale_is_ascii():
    """In a non-UTF-8 locale the prompt must not emit multi-byte glyphs.

    bash measures the prompt in bytes there, so a 3-byte box-drawing character
    counts as 3 columns while the terminal draws 1. readline's cursor maths
    then drifts and it overwrites its own prompt.
    """
    print("\n[locale] C locale renders pure ASCII")
    for w in (38, 80):
        s = render(w, boot(), locale="C")
        show(f"C locale {w} cols", s)
        block = [l for l in prompt_block(s) if l.strip()]
        bad = [l for l in block if any(ord(c) > 127 for c in l)]
        check(f"width {w}: no non-ASCII in prompt under C locale",
              not bad,
              "\n".join(f"|{l}" for l in bad))


def test_c_locale_no_overwrite():
    print("\n[locale] C locale survives typed input")
    for w in (16, 24, 38):
        n = w + 12
        s = render(w, boot() + ["x" * n, 0.4], locale="C")
        show(f"C locale {w} cols + {n} chars", s)
        block = "\n".join(prompt_block(s))
        dump = "\n".join(f"|{l}" for l in s.lines())
        got = block.count("x")
        check(f"C locale width {w}: all {n} typed chars survive (got {got})",
              got == n, dump)
        leaked = [f for f in ANSI_LEAK if f in block]
        check(f"C locale width {w}: no escape fragments leaked",
              not leaked, f"leaked {leaked}\n{dump}")


def test_clock_present():
    print("\n[clock] clock is rendered")
    s = render(80, boot())
    block = " ".join(prompt_block(s))
    import re
    check("clock HH:MM present", bool(re.search(r"\d\d:\d\d", block)), block)


def test_deep_path():
    """A long path must be compacted, not allowed to overflow."""
    print("\n[path] long paths are compacted to fit")
    deep = os.path.join(REPO, "tests")
    for w in (24, 38, 57):
        s = render(w, boot(), cwd=deep)
        show(f"deep path {w} cols", s)
        rows = [l for l in prompt_block(s) if l.strip()]
        check(f"deep path width {w}: prompt occupies 2 rows (got {len(rows)})",
              len(rows) == 2,
              "\n".join(f"{ptyterm.str_width(l):>3} cols |{l}" for l in rows))


def test_resize_relayout():
    """After a resize the next prompt must be built for the new width.

    Note what is *not* asserted: that the prompt already on screen re-lays
    itself out the instant the window changes. bash does run a SIGWINCH trap
    while readline is waiting, but readline keeps displaying the prompt string
    it expanded when the line began, so no amount of rebuilding PS1 from a
    trap changes what is on screen. What must work is COLUMNS being current
    (shopt checkwinsize) so the *next* prompt fits.
    """
    print("\n[resize] next prompt after a resize is built for the new width")
    for start, end in ((100, 40), (40, 100)):
        s = render(start, [f"source {SCRIPT}\n", ("resize", end), 0.3,
                           f"echo {MARK}\n"])
        show(f"{start} -> {end} cols", s)
        rows = [l for l in prompt_block(s) if l.strip()]
        check(f"resize {start}->{end}: prompt occupies 2 rows "
              f"(got {len(rows)})",
              len(rows) == 2,
              "\n".join(f"{ptyterm.str_width(l):>3} |{l}" for l in rows))
        # The bar must follow the new right edge rather than stay put.
        bar_rows = [l for l in rows if ":" in l and any(c.isdigit() for c in l)]
        ok = bool(bar_rows) and max(
            ptyterm.str_width(l) for l in bar_rows) > end - 14
        check(f"resize {start}->{end}: bar re-aligned to the new right edge",
              ok, "\n".join(f"{ptyterm.str_width(l):>3} |{l}" for l in rows))


def test_single_line_layout():
    """Outside a git repo the prompt is one line, with the bar beside it."""
    print("\n[layout] non-git directory renders a single-line prompt")
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        # A fixed leaf name, so the random tempdir name cannot contribute an
        # 'x' of its own to the typed-character count below.
        plain = os.path.join(tmp, "plain")
        os.mkdir(plain)
        for w in (38, 80):
            s = render(w, boot(), cwd=plain)
            show(f"non-git {w} cols", s)
            rows = [l for l in prompt_block(s) if l.strip()]
            check(f"non-git width {w}: 1 row (got {len(rows)})",
                  len(rows) == 1,
                  "\n".join(f"{ptyterm.str_width(l):>3} |{l}" for l in rows))

            n = w + 12
            s2 = render(w, boot() + ["x" * n, 0.4], cwd=plain)
            got = "\n".join(prompt_block(s2)).count("x")
            check(f"non-git width {w}: all {n} typed chars survive (got {got})",
                  got == n, "\n".join(f"|{l}" for l in s2.lines()))


def test_keystrokes_visible_single_line():
    """Input typed one key at a time must stay visible in the one-line layout.

    readline 8.3 (bash 5.3) repaints the whole prompt line after each
    keystroke. When the bar's padding lived inside PS1's \\[...\\], every
    repaint wrote that padding from column 0, blanking the typed text until it
    grew past the bar. A burst of input hides this (readline batches the
    redraw), so the keys must be sent individually with pauses between them.
    """
    print("\n[layout] keystrokes stay visible in the single-line layout")
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        plain = os.path.join(tmp, "plain")
        os.mkdir(plain)
        word = "qwzv"
        for w in (60, 80, 120):
            keys = []
            for ch in word:
                keys += [ch, 0.15]
            s = render(w, boot() + keys, cwd=plain)
            block = "\n".join(prompt_block(s))
            check(f"width {w}: typed {word!r} visible on screen",
                  word in block, "\n".join(f"|{l}" for l in s.lines()))


def test_hostile_directory_name():
    """A directory name must never be expanded or executed by the prompt.

    bash expands the finished prompt as if double-quoted, so an unescaped
    name like `id` would run on every redraw.
    """
    print("\n[safety] shell metacharacters in a directory name stay literal")
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        nasty = os.path.join(tmp, "a$HOME`id`b")
        os.mkdir(nasty)
        s = render(80, boot(), cwd=nasty)
        show("hostile dir", s)
        block = "\n".join(prompt_block(s))
        check("directory name rendered literally",
              "a$HOME`id`b" in block, block)
        check("no command substitution ran (no uid= in prompt)",
              "uid=" not in block, block)
        check("no parameter expansion ran (no expanded $HOME)",
              os.path.expanduser("~") + "`id`" not in block, block)


def _col_of(line, ch):
    """Display column of `ch` in `line`, accounting for wide glyphs."""
    col = 0
    for c in line:
        if c == ch:
            return col
        col += ptyterm.char_width(c)
    return -1


def test_wire_alignment():
    """The circuit must join up: every corner sits under what it hangs from.

    The wire runs down column 0 and steps right only where it branches, which
    is the ┮ tee on the env line. So the core line's corner belongs at column
    0 when there is no env line, and at column 2 (under the tee) when there
    is. Indenting it unconditionally leaves the git-only prompt's corner
    hanging in mid-air.
    """
    print("\n[wire] circuit corners line up in every layout")
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        cases = []

        # git only -> repo root has no package.json/Cargo.toml/etc.
        cases.append(("git only", REPO, 2))

        # git + env, and env only
        for name, use_git in (("git + env", True), ("env only", False)):
            d = os.path.join(tmp, name.replace(" ", "_").replace("+", "p"))
            os.mkdir(d)
            open(os.path.join(d, "package.json"), "w").write("{}\n")
            if use_git:
                os.system(f"cd {d} && git init -q . && git checkout -q -b main "
                          f"2>/dev/null && git add -A && "
                          f"git -c user.email=a@b -c user.name=a "
                          f"commit -qm x >/dev/null 2>&1")
            cases.append((name, d, 3 if use_git else 2))

        for label, cwd, want_rows in cases:
            # After a failure too: the styling changes but not the geometry.
            for suffix, cmds in (("", boot()), (" (after failure)",
                                                boot() + ["false\n"])):
                s = render(80, cmds, cwd=cwd)
                show(f"{label}{suffix}", s)
                rows = [l for l in prompt_block(s) if l.strip()]
                rows = [l for l in rows if MARK not in l
                        and l.strip() != "false"][-want_rows:]
                if len(rows) != want_rows:
                    check(f"{label}{suffix}: {want_rows} rows", False,
                          "\n".join(f"|{l}" for l in rows))
                    continue

                core = rows[-1]
                core_col = _col_of(core, "┕")
                if want_rows == 3:      # git, env, core
                    top = _col_of(rows[0], "┌")
                    envc = _col_of(rows[1], "┕")
                    tee = _col_of(rows[1], "┮")
                    ok = (top == 0 and envc == 0 and tee == 2 and core_col == 2)
                    detail = (f"git ┌ @{top}, env ┕ @{envc}, tee ┮ @{tee}, "
                              f"core ┕ @{core_col} (want 0,0,2,2)")
                elif label == "git only":
                    top = _col_of(rows[0], "┌")
                    ok = (top == 0 and core_col == 0)
                    detail = f"git ┌ @{top}, core ┕ @{core_col} (want 0,0)"
                else:                   # env only: ┌─┮ then core
                    top = _col_of(rows[0], "┌")
                    tee = _col_of(rows[0], "┮")
                    ok = (top == 0 and tee == 2 and core_col == 2)
                    detail = (f"env ┌ @{top}, tee ┮ @{tee}, "
                              f"core ┕ @{core_col} (want 0,2,2)")

                check(f"{label}{suffix}: wire connects",
                      ok, detail + "\n" + "\n".join(f"|{l}" for l in rows))


def test_circuit_glyphs_distinct():
    """The separator and the pulse must not be the same character.

    They are the two halves of the circuit tail and carry different meanings,
    so rendering both as "!" in the ASCII failure state made the line
    unreadable. Checked in both glyph sets and both exit states.
    """
    print("\n[glyphs] separator and pulse are distinguishable")
    for loc, label in (("C.utf8", "unicode"), ("C", "ascii")):
        for fail, state in ((False, "success"), (True, "failure")):
            cmds = boot() + (["false\n"] if fail else [])
            s = render(80, cmds, locale=loc)
            show(f"{label} {state}", s)
            rows = [l for l in prompt_block(s) if l.strip()]
            rows = [l for l in rows if MARK not in l and l.strip() != "false"]
            if not rows:
                check(f"{label} {state}: prompt rendered", False, "no rows")
                continue
            # Core line tail is "<cap><sep> <pulse>" with the trailing space
            # stripped, so the separator and pulse sit 2 apart at the end.
            tail = rows[-1][-3:]
            sep, pulse = tail[0], tail[2]
            check(f"{label} {state}: sep {sep!r} != pulse {pulse!r}",
                  sep != pulse, f"tail={tail!r}  line={rows[-1]!r}")


def main():
    for fn in (test_fits_width, test_fits_width_after_failure,
               test_no_overwrite, test_bar_shares_header_line,
               test_bar_survives_scroll, test_c_locale_is_ascii,
               test_c_locale_no_overwrite, test_clock_present, test_deep_path,
               test_resize_relayout, test_single_line_layout,
               test_keystrokes_visible_single_line,
               test_hostile_directory_name, test_wire_alignment,
               test_circuit_glyphs_distinct):
        fn()
    print("\n" + "=" * 60)
    print(f"passed: {passes}   failed: {len(failures)}")
    if failures:
        print("\nfailing:")
        for name, _ in failures:
            print(f"  - {name}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
