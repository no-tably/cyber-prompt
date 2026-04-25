#!/bin/bash

# cyber-prompt installer
# Symlinks cyber_prompt.sh into ~/.config/cyber-prompt/ and sources it from ~/.bashrc

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config/cyber-prompt"
SYMLINK_TARGET="$CONFIG_DIR/cyber_prompt.sh"
BASHRC="$HOME/.bashrc"

BASHRC_BLOCK='
# Cyber Prompt
if [ -f ~/.config/cyber-prompt/cyber_prompt.sh ]; then
  export CYBER_SHOW_RIGHT=1          # 1=show right bar, 0=hide
  export CYBER_COMPACT=1             # 1=auto-compact on narrow terminals
  export CYBER_BATTERY_THRESHOLD=80  # show battery below this %
  source ~/.config/cyber-prompt/cyber_prompt.sh
fi'

# ── 1. Create config dir ───────────────────────────────────────────────────────
mkdir -p "$CONFIG_DIR"

# ── 2. Symlink ─────────────────────────────────────────────────────────────────
if [ -L "$SYMLINK_TARGET" ]; then
    echo "  Updating symlink: $SYMLINK_TARGET"
    ln -sf "$SCRIPT_DIR/cyber_prompt.sh" "$SYMLINK_TARGET"
elif [ -f "$SYMLINK_TARGET" ]; then
    echo "  Warning: $SYMLINK_TARGET exists as a regular file — backing up to ${SYMLINK_TARGET}.bak"
    mv "$SYMLINK_TARGET" "${SYMLINK_TARGET}.bak"
    ln -s "$SCRIPT_DIR/cyber_prompt.sh" "$SYMLINK_TARGET"
else
    echo "  Creating symlink: $SYMLINK_TARGET"
    ln -s "$SCRIPT_DIR/cyber_prompt.sh" "$SYMLINK_TARGET"
fi

# ── 3. Patch .bashrc ───────────────────────────────────────────────────────────
if grep -q 'cyber-prompt/cyber_prompt.sh' "$BASHRC" 2>/dev/null; then
    echo "  .bashrc already sources cyber_prompt — skipping."
else
    echo "  Appending source block to $BASHRC"
    printf '%s\n' "$BASHRC_BLOCK" >> "$BASHRC"
fi

echo ""
echo "  Done. Reload your shell or run:  source ~/.bashrc"
echo ""
echo "  Optional: set CYBER_SHOW_RIGHT=0 in your .bashrc to hide the clock."
