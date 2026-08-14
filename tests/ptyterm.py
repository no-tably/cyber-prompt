#!/usr/bin/env python3
"""Minimal PTY + terminal-screen model for testing cyber-prompt rendering.

Why this exists
---------------
The prompt bugs we care about (overflow, overwriting the prompt line, a bar
that lands in the wrong place) are only visible once bash + readline have
actually painted into a terminal of a *specific* width. Eyeballing a real
terminal is neither repeatable nor scriptable, so we drive bash inside a pty
of a chosen size and model the resulting screen.

Character widths come from glibc's wcwidth() via ctypes -- deliberately the
same function readline itself uses to measure the prompt. If we used Python's
unicodedata instead we could disagree with readline and "verify" a bug away.
"""

import ctypes
import ctypes.util
import fcntl
import os
import pty
import re
import select
import signal
import struct
import termios
import time

LC_ALL = 6  # glibc <locale.h>

_libc = ctypes.CDLL(ctypes.util.find_library("c"))
_libc.wcwidth.restype = ctypes.c_int
_libc.wcwidth.argtypes = [ctypes.c_wchar]


def set_locale(loc: str) -> None:
    """Point libc's wcwidth at `loc` so our widths match readline's."""
    _libc.setlocale(LC_ALL, loc.encode())


def char_width(ch: str) -> int:
    """Display columns `ch` occupies on screen.

    Always measured in a UTF-8 locale: the terminal emulator decodes UTF-8 no
    matter what locale the shell inside it is running under. When bash is in a
    C locale it miscounts the prompt *internally* and emits misplaced cursor
    moves -- we want those to show up here as real corruption in the grid, not
    to be hidden by measuring the output the same wrong way bash did.
    """
    w = _libc.wcwidth(ch)
    return 0 if w < 0 else w


def str_width(s: str) -> int:
    return sum(char_width(c) for c in s)


class Screen:
    """A dumb but honest character grid.

    Only the escapes bash, readline and tput actually emit are implemented.
    Anything else is swallowed rather than printed, so an unhandled sequence
    can never masquerade as visible text in a test assertion.
    """

    def __init__(self, cols: int, rows: int = 60):
        self.cols = cols
        self.rows = rows
        self.grid = [[" "] * cols for _ in range(rows)]
        self.x = 0
        self.y = 0
        self.saved = (0, 0)
        # Set when a wide glyph is written: its second cell is a continuation
        # and must not be reported as an independent character.
        self.cont = set()

    # -- grid helpers ---------------------------------------------------
    def _scroll(self):
        self.grid.pop(0)
        self.grid.append([" "] * self.cols)
        self.cont = {(yy - 1, xx) for (yy, xx) in self.cont if yy > 0}

    def _newline(self):
        self.y += 1
        if self.y >= self.rows:
            self.y = self.rows - 1
            self._scroll()

    def _put(self, ch, w):
        if self.x + w > self.cols:  # terminal wraps to the next row
            self.x = 0
            self._newline()
        self.grid[self.y][self.x] = ch
        self.cont.discard((self.y, self.x))
        for i in range(1, w):
            if self.x + i < self.cols:
                self.grid[self.y][self.x + i] = ""
                self.cont.add((self.y, self.x + i))
        self.x += w
        if self.x >= self.cols:  # deferred wrap, like xterm
            self.x = self.cols

    # -- byte stream ----------------------------------------------------
    def feed(self, data: str):
        i = 0
        n = len(data)
        while i < n:
            ch = data[i]
            if ch == "\x1b":
                i = self._escape(data, i)
                continue
            if ch == "\r":
                self.x = 0
            elif ch == "\n":
                self._newline()
            elif ch == "\b":
                self.x = max(0, self.x - 1)
            elif ch == "\t":
                self.x = min(self.cols - 1, (self.x // 8 + 1) * 8)
            elif ch == "\x07":
                pass
            elif ch >= " ":
                w = char_width(ch)
                if w > 0:
                    if self.x >= self.cols:
                        self.x = 0
                        self._newline()
                    self._put(ch, w)
            i += 1

    def _escape(self, data, i):
        rest = data[i:]
        if rest.startswith("\x1b7"):
            self.saved = (self.y, self.x)
            return i + 2
        if rest.startswith("\x1b8"):
            self.y, self.x = self.saved
            return i + 2
        if rest.startswith("\x1b]"):  # OSC ... BEL | ST
            m = re.match(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", rest)
            return i + (m.end() if m else 2)
        if rest.startswith("\x1b["):
            m = re.match(r"\x1b\[([0-9;?]*)([@-~])", rest)
            if not m:
                return i + 2
            params, cmd = m.group(1), m.group(2)
            nums = [int(p) for p in params.split(";") if p.isdigit()]
            a = nums[0] if nums else 1
            if cmd == "A":
                self.y = max(0, self.y - a)
            elif cmd == "B":
                self.y = min(self.rows - 1, self.y + a)
            elif cmd == "C":
                self.x = min(self.cols - 1, self.x + a)
            elif cmd == "D":
                self.x = max(0, self.x - a)
            elif cmd == "G":
                self.x = max(0, a - 1)
            elif cmd == "H" or cmd == "f":
                self.y = max(0, (nums[0] if nums else 1) - 1)
                self.x = max(0, (nums[1] if len(nums) > 1 else 1) - 1)
            elif cmd == "J":
                mode = nums[0] if nums else 0
                if mode == 2:
                    self.grid = [[" "] * self.cols for _ in range(self.rows)]
                    self.cont.clear()
                    self.x = self.y = 0
                elif mode == 0:
                    for xx in range(self.x, self.cols):
                        self.grid[self.y][xx] = " "
                    for yy in range(self.y + 1, self.rows):
                        self.grid[yy] = [" "] * self.cols
            elif cmd == "K":
                mode = nums[0] if nums else 0
                rng = range(self.x, self.cols) if mode == 0 else (
                    range(0, self.x + 1) if mode == 1 else range(self.cols))
                for xx in rng:
                    self.grid[self.y][xx] = " "
            elif cmd == "s":
                self.saved = (self.y, self.x)
            elif cmd == "u":
                self.y, self.x = self.saved
            return i + m.end()
        return i + 2

    # -- output ---------------------------------------------------------
    def resize(self, cols):
        """Adopt a new width and start from a blank grid.

        A real terminal reflows existing rows here. We deliberately clear
        instead: tests that resize go on to request a fresh prompt, and
        reflowed leftovers would only make the assertion ambiguous.
        """
        self.cols = cols
        self.grid = [[" "] * cols for _ in range(self.rows)]
        self.cont.clear()
        self.x = self.y = 0

    def lines(self, strip_trailing=True):
        out = []
        for y in range(self.rows):
            row = "".join(self.grid[y])
            out.append(row.rstrip() if strip_trailing else row)
        while out and out[-1] == "":
            out.pop()
        return out

    def text(self):
        return "\n".join(self.lines())


def run(cmds, cols=80, rows=60, env_extra=None, cwd=None, settle=0.45,
        rcfile=None, keep_open=False):
    """Run `cmds` in an interactive bash inside a pty `cols` wide.

    Returns the resulting Screen. Each entry in `cmds` is one of:
      str            sent verbatim, so you control the trailing newline
      int | float    a pause, to let readline finish a redraw first
      ("resize", n)  resize the pty to n columns and raise SIGWINCH, exactly
                     as dragging a terminal's edge would
    """
    env = dict(os.environ)
    env.pop("PROMPT_COMMAND", None)
    env["TERM"] = "xterm-256color"
    env["PS1"] = "$ "
    if env_extra:
        env.update(env_extra)
    # Measure like the terminal, not like the shell under test (see char_width).
    set_locale("C.utf8")

    pid, fd = pty.fork()
    if pid == 0:  # child
        if cwd:
            os.chdir(cwd)
        args = ["bash", "--norc", "--noprofile", "-i"]
        if rcfile:
            args = ["bash", "--rcfile", rcfile, "-i"]
        os.execvpe("bash", args, env)

    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

    screen = Screen(cols, rows)
    pending = b""  # bytes held back until they form a complete UTF-8 sequence

    def drain(timeout):
        """Read for `timeout` seconds, feeding the screen as output arrives.

        Feeding incrementally (rather than once at the end) is what lets a
        resize take effect at the right point in the stream.
        """
        nonlocal pending
        end = time.time() + timeout
        while True:
            remaining = end - time.time()
            if remaining <= 0:
                break
            r, _, _ = select.select([fd], [], [], remaining)
            if not r:
                break
            try:
                chunk = os.read(fd, 65536)
            except OSError:
                break
            if not chunk:
                break
            pending += chunk
            text = pending.decode("utf-8", "replace")
            # Hold back a trailing partial multi-byte character.
            if text and text[-1] == "�":
                keep = pending[-3:]
                text = pending[:-3].decode("utf-8", "replace")
                pending = keep
            else:
                pending = b""
            screen.feed(text)

    drain(settle)
    for c in cmds:
        if isinstance(c, tuple) and c and c[0] == "resize":
            new_cols = int(c[1])
            fcntl.ioctl(fd, termios.TIOCSWINSZ,
                        struct.pack("HHHH", rows, new_cols, 0, 0))
            screen.resize(new_cols)
            try:
                os.kill(pid, signal.SIGWINCH)
            except OSError:
                pass
            drain(settle)
            continue
        if isinstance(c, (int, float)):
            drain(float(c))
            continue
        os.write(fd, c.encode())
        drain(settle)
    drain(settle)

    # Deliberately no "exit": the screen must end on the prompt under test, so
    # tests can count exactly how many rows that prompt occupies.
    try:
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
    except (OSError, ChildProcessError):
        pass
    os.close(fd)
    return screen
