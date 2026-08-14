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

# ── 3. Locale ──────────────────────────────────────────────────────────────────
# Outside a UTF-8 locale bash measures the prompt in bytes rather than columns,
# so a 3-byte box-drawing character counts as 3 while the terminal draws 1.
# readline's cursor arithmetic then drifts and typed input overwrites the
# prompt. cyber_prompt.sh detects this and falls back to ASCII, which is
# correct but plain -- a UTF-8 locale is the better answer, so offer to set one.
#
# bash calls setlocale() when LANG is assigned, so exporting it from .bashrc
# does take effect for the prompts drawn afterwards.
LANG_MARKER='# cyber-prompt: bash measures prompts in bytes outside a UTF-8 locale'

CHARMAP=$(locale charmap 2>/dev/null || true)
case "$CHARMAP" in
    *[Uu][Tt][Ff]*)
        echo "  Locale is UTF-8 (${CHARMAP}) — nothing to do."
        ;;
    *)
        SUGGEST=$(locale -a 2>/dev/null | grep -ixE 'C\.utf-?8' | head -n1)
        [ -n "$SUGGEST" ] || SUGGEST=$(locale -a 2>/dev/null | grep -iE 'utf-?8' | head -n1)

        if [ -z "$SUGGEST" ]; then
            echo ""
            echo "  Note: no UTF-8 locale is installed (charmap: ${CHARMAP:-unknown})."
            echo "  cyber-prompt will render in ASCII, which is the correct choice here."
        elif grep -qF "$LANG_MARKER" "$BASHRC" 2>/dev/null; then
            echo "  .bashrc already sets LANG for cyber-prompt — skipping."
        elif grep -qE '^[[:space:]]*export[[:space:]]+LANG=' "$BASHRC" 2>/dev/null; then
            # Respect a LANG the user set themselves rather than fighting it.
            echo "  .bashrc already exports LANG — leaving it alone."
        else
            cp "$BASHRC" "${BASHRC}.cyber-prompt.bak" 2>/dev/null || true
            printf '\n%s\nexport LANG=%s\n' "$LANG_MARKER" "$SUGGEST" >> "$BASHRC"
            echo "  Set 'export LANG=$SUGGEST' in $BASHRC (backup: ${BASHRC}.cyber-prompt.bak)"
            echo "  so the prompt can use its full glyph set."
        fi
        ;;
esac

# ── 4. Patch .bashrc ───────────────────────────────────────────────────────────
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
