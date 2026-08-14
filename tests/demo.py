#!/usr/bin/env python3
"""Render the prompt in every state, for looking at.

The test suite proves the prompt is correct; this shows you what correct looks
like. Same machinery underneath -- a real bash in a real pty -- so what you see
here is what the terminal would actually draw.

    python3 tests/demo.py             # everything
    python3 tests/demo.py widths      # just the width ladder
    python3 tests/demo.py layouts     # just the four layout states
    python3 tests/demo.py glyphs      # unicode vs ascii
"""

import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ptyterm  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(REPO, "cyber_prompt.sh")
MARK = "__CPMARK__"

UTF8 = {"LC_ALL": "C.utf8", "LANG": "C.utf8"}
ASCII = {"LC_ALL": "C", "LANG": "", "LC_CTYPE": ""}
LOCAL = {"SSH_CLIENT": "", "SSH_TTY": ""}   # pretend we are not over ssh

BOLD, DIM, CYAN, YELLOW, GREEN, RESET = (
    "\033[1m", "\033[2m", "\033[36m", "\033[33m", "\033[32m", "\033[0m")


def render(cols, cwd=None, env=None, fail=False):
    e = dict(UTF8)
    e.update(LOCAL)
    if env:
        e.update(env)
    cmds = [f"source {SCRIPT}\n", f"echo {MARK}\n"]
    if fail:
        cmds.append("false\n")
    s = ptyterm.run(cmds, cols=cols, env_extra=e, cwd=cwd or REPO)
    rows = [l for l in s.lines() if l.strip()]
    # Keep only the final prompt: everything after the marker echo, or after
    # the echoed `false` when we are demonstrating the failure styling.
    anchor = MARK if not fail else "false"
    idx = max((i for i, l in enumerate(rows) if anchor in l), default=-1)
    return rows[idx + 1:]


def ruler(width):
    """A column ruler, so wire alignment can be checked by eye."""
    tens = "".join(str((i // 10) % 10) if i % 10 == 0 else " "
                   for i in range(width))
    ones = "".join(str(i % 10) for i in range(width))
    return f"{DIM}{tens}\n{ones}{RESET}"


def block(title, lines, width=None, note=None):
    print(f"\n{BOLD}{CYAN}{title}{RESET}")
    if note:
        print(f"{DIM}{note}{RESET}")
    if width:
        print(ruler(width))
    for l in lines:
        print(l)


def make_fixtures(tmp):
    """Directories that trigger each layout: git, env, both, neither."""
    def sh(d, cmd):
        subprocess.run(["bash", "-c", cmd], cwd=d,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    out = {}
    for name, git, node in (("git only", True, False),
                            ("git + env", True, True),
                            ("env only", False, True),
                            ("plain", False, False)):
        d = os.path.join(tmp, name.replace(" ", "_").replace("+", "and"))
        os.makedirs(d, exist_ok=True)
        if node:
            open(os.path.join(d, "package.json"), "w").write("{}\n")
        if git:
            sh(d, "git init -q . && git checkout -q -b main; git add -A; "
                  "git -c user.email=a@b -c user.name=a commit -qm init")
        out[name] = d
    return out


def demo_layouts(tmp):
    print(f"\n{BOLD}{YELLOW}══ Layout states — the wire must join up ══{RESET}")
    print(f"{DIM}The circuit runs down column 0 and steps right only where it\n"
          f"branches, which is the ┮ tee on the env line. So the core corner\n"
          f"sits at column 0 without an env line, and column 2 with one.{RESET}")
    fx = make_fixtures(tmp)
    for name in ("git only", "git + env", "env only", "plain"):
        for fail, tag in ((False, ""), (True, "   (after a failed command)")):
            block(f"{name}{tag}", render(72, cwd=fx[name], fail=fail), width=72)


def demo_widths():
    print(f"\n{BOLD}{YELLOW}══ Width ladder — 120 down to 18 columns ══{RESET}")
    print(f"{DIM}Nothing may wrap. Watch the path shorten, then the identity\n"
          f"tighten, then the bar shed parts and finally disappear.{RESET}")
    for w in (120, 80, 57, 46, 38, 30, 24, 18):
        block(f"{w} columns", render(w), width=w)


def demo_glyphs():
    print(f"\n{BOLD}{YELLOW}══ Locale — unicode vs ascii fallback ══{RESET}")
    print(f"{DIM}Outside a UTF-8 locale bash measures the prompt in bytes, so\n"
          f"the glyphs would make readline miscount and overwrite the line.\n"
          f"The prompt detects that and switches to ASCII.{RESET}")
    block("UTF-8 locale", render(64, env=UTF8), width=64)
    block("C / POSIX locale  (this machine's default)",
          render(64, env=ASCII), width=64,
          note="export LANG=C.utf8 in ~/.bashrc to get the glyph version")


def main():
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    if not shutil.which("git"):
        print("git not found", file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        if which in ("all", "layouts"):
            demo_layouts(tmp)
        if which in ("all", "widths"):
            demo_widths()
        if which in ("all", "glyphs"):
            demo_glyphs()
    print(f"\n{GREEN}Run `python3 tests/test_prompt.py` to assert all of "
          f"this.{RESET}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
