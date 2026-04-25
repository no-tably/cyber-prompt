#!/bin/bash

# ══════════════════════════════════════════════════════════════════════
# CONFIGURATION
# Set these in ~/.bashrc before sourcing this file to override defaults.
# ══════════════════════════════════════════════════════════════════════

CYBER_SHOW_RIGHT=${CYBER_SHOW_RIGHT:-1}               # 1 = show right bar, 0 = hide
CYBER_COMPACT=${CYBER_COMPACT:-1}                     # 1 = auto-compact on narrow terminals
CYBER_BATTERY_THRESHOLD=${CYBER_BATTERY_THRESHOLD:-80} # show battery below this % (or when discharging)

# Python version cache — must live at global scope.
# Subshells (used for command substitution) cannot write back to a parent
# shell's local variables, so caching must happen in the main shell.
_CYBER_CACHED_VENV=""
_CYBER_CACHED_PYVER=""

# ══════════════════════════════════════════════════════════════════════
# HELPER FUNCTIONS
# ══════════════════════════════════════════════════════════════════════

# Returns the current working directory with ~ substitution, with all but
# the last path component shortened to their first character: ~/p/s/project
_compress_path() {
    local p="${PWD/#$HOME/\~}"
    if [ "$p" = "/" ] || [ "$p" = "~" ]; then
        echo "$p"
    else
        # Shrink intermediate dirs to one char, preserve final segment
        echo "$p" | sed "s:\([^/]\)[^/]*/:\1/:g" | sed 's:\([^/]*\)$:\1:'
    fi
}

# Returns a battery string (e.g. "󰁹 72%") or empty string.
# Silent no-op on systems without /sys/class/power_supply/BAT* (WSL2, servers).
# Only emits output when discharging OR below CYBER_BATTERY_THRESHOLD.
# Nerd Font icons (nf-md-battery-*) are 1 display column — no emoji compensation needed.
_get_battery_info() {
    local bat_dir
    for bat_dir in /sys/class/power_supply/BAT*; do
        # Guard: glob may expand to a literal string when no battery is present
        [ -d "$bat_dir" ] || continue
        [ -r "$bat_dir/capacity" ] && [ -r "$bat_dir/status" ] || continue

        local capacity status
        capacity=$(< "$bat_dir/capacity" 2>/dev/null) || continue
        status=$(< "$bat_dir/status"   2>/dev/null) || continue

        # Reject non-numeric capacity (malformed sysfs)
        [[ "$capacity" =~ ^[0-9]+$ ]] || continue

        if [[ "$status" == "Discharging" || "$capacity" -lt "${CYBER_BATTERY_THRESHOLD:-80}" ]]; then
            # Multi-level nerd font battery icon based on charge level
            local icon
            if   (( capacity >= 90 )); then icon="󰁹"   # full
            elif (( capacity >= 70 )); then icon="󰂁"   # 3/4
            elif (( capacity >= 50 )); then icon="󰁿"   # half
            elif (( capacity >= 20 )); then icon="󰁻"   # low
            else                           icon="󰁺"   # critical
            fi
            echo "${icon} ${capacity}%"
        fi
        return  # only check the first battery found
    done
}

# Renders the right-aligned status bar to stdout:
#   Normal:  [ 󰁹 72% │ ⚙ 2 │ 🐍 3.12 │ 14:32 🕑 ]
#   Compact: [󰁹72|⚙2|🐍3.12|14:32🕑]
#
# This function is called inside \[$(tput sc; ...; tput rc)\] in PS1.
# tput sc saves the cursor, the bar is printed right-aligned, tput rc
# restores the cursor to where the prompt will begin — so the bar appears
# on the same terminal line without consuming a prompt line.
# The \[...\] wrapper tells bash to treat this block as zero display width.
#
# Args: $1=job_count  $2=compact_level  $3=battery_str  $4=python_str
_get_right_info() {
    [[ "${CYBER_SHOW_RIGHT}" -ne 1 ]] && return

    local job_count="${1:-0}"
    local compact_level="${2:-0}"
    local bat_info="${3:-}"
    local py_str="${4:-}"
    local COL="${COLUMNS:-$(tput cols)}"

    # Separator style: full uses a box-drawing vertical bar with spaces,
    # compact uses a bare pipe with no surrounding spaces.
    local SEP L R
    if [[ $compact_level -ge 1 ]]; then
        SEP="|"; L="["; R="]"
    else
        SEP=" │ "; L="[ "; R=" ]"
    fi

    local parts=()

    # Count of true Unicode emoji in the bar string.
    # Each emoji occupies 2 terminal columns but bash's ${#var} counts it as
    # 1 character — we compensate by adding emoji_count to the display width.
    local emoji_count=0

    # ── Battery ───────────────────────────────────────────────────────
    if [[ -n "$bat_info" ]]; then
        local bat="$bat_info"
        if [[ $compact_level -ge 1 ]]; then
            # "󰁹 72%" → "󰁹72"  (drop space and % sign)
            bat=$(echo "$bat" | tr -d ' %')
        fi
        # Battery icon is a Nerd Font glyph (1 display col) — no correction needed
        parts+=("$bat")
    fi

    # ── Background Jobs ───────────────────────────────────────────────
    if [[ "$job_count" -gt 0 ]]; then
        if [[ $compact_level -ge 1 ]]; then
            parts+=("⚙${job_count}")        # "⚙2"
        else
            parts+=("⚙ ${job_count}")       # "⚙ 2"
        fi
        # ⚙ is a 1-col symbol — no correction needed
    fi

    # ── Python Version ────────────────────────────────────────────────
    if [[ -n "$py_str" ]]; then
        if [[ $compact_level -ge 1 ]]; then
            py_str=$(echo "$py_str" | tr -d ' ')  # "🐍 3.12" → "🐍3.12"
        fi
        parts+=("$py_str")
        (( emoji_count++ ))  # 🐍 is double-width (2 display cols, 1 bash char)
    fi

    # ── Clock (always present, always rightmost) ───────────────────────
    local clock
    if [[ $compact_level -ge 1 ]]; then
        clock="$(date +'%H:%M')🕑"
    else
        clock="$(date +'%H:%M') 🕑"
    fi
    (( emoji_count++ ))  # 🕑 is double-width

    # ── Assemble bar string ───────────────────────────────────────────
    local bar="" part
    for part in "${parts[@]}"; do
        bar+="${part}${SEP}"
    done
    bar+="${clock}"

    local INFO="${L}${bar}${R}"

    # Right-align: compensate for double-width emoji in the display width.
    # ${#INFO} counts each emoji as 1 char; terminals render them as 2 cols.
    local display_w=$(( ${#INFO} + emoji_count ))
    local padding=$(( COL - display_w - 1 ))
    [[ $padding -lt 0 ]] && padding=0

    printf "%*s%s\n" "$padding" "" "$INFO"
}

# ══════════════════════════════════════════════════════════════════════
# PROMPT BUILDER  (entry point: PROMPT_COMMAND=build_cyber_prompt)
# ══════════════════════════════════════════════════════════════════════

build_cyber_prompt() {
    local EXIT="$?"

    # ── Colors ──────────────────────────────────────────────────────────
    local CYAN="\[\e[0;36m\]"
    local PURP="\[\e[0;35m\]"
    local BLUE="\[\e[0;34m\]"
    local ORANGE="\[\e[38;5;208m\]"
    local GREY="\[\e[38;5;244m\]"
    local RED="\[\e[0;31m\]"
    local NC="\[\e[0m\]"

    # ── Data Gathering ───────────────────────────────────────────────────
    # All data is collected here, in the main shell, before any $(...) subshell.
    # The jobs builtin reads the current shell's job table; inside a subshell
    # (created by command substitution) it would report 0 or stale values.

    # Background job count
    local JOB_COUNT
    JOB_COUNT=$(jobs 2>/dev/null | wc -l)

    # Battery string ("󰁹 72%" or empty) — sysfs reads are fast, no subprocess
    local BAT_INFO
    BAT_INFO=$(_get_battery_info)

    # Python version — cached to avoid spawning python on every prompt render.
    # Cache is keyed on $VIRTUAL_ENV path; refreshes automatically on venv switch.
    local PY_STR=""
    if [[ -n "$VIRTUAL_ENV" ]]; then
        if [[ "$VIRTUAL_ENV" != "$_CYBER_CACHED_VENV" ]]; then
            _CYBER_CACHED_VENV="$VIRTUAL_ENV"
            local pybin="$VIRTUAL_ENV/bin/python"
            if [[ -x "$pybin" ]]; then
                # Extract major.minor: "Python 3.12.1" → "3.12"
                _CYBER_CACHED_PYVER=$("$pybin" --version 2>/dev/null \
                    | sed 's/Python \([0-9]*\.[0-9]*\).*/\1/')
            else
                _CYBER_CACHED_PYVER=""
            fi
        fi
        [[ -n "$_CYBER_CACHED_PYVER" ]] && PY_STR="🐍 ${_CYBER_CACHED_PYVER}"
    fi

    # Compressed working directory path
    local C_PATH
    C_PATH=$(_compress_path)

    # Git state
    local HAS_GIT=0 BRANCH="" GIT_DIRTY=0
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        HAS_GIT=1
        BRANCH=$(git branch --show-current)
        [[ -n $(git status -s) ]] && GIT_DIRTY=1
    fi

    # Environment toolchain detection (first match wins)
    local E_ICON="" E_NAME=""
    if   [[ -n "$DIRENV_DIR" ]];  then E_ICON="✦";  E_NAME="direnv"
    elif [[ -n "$VIRTUAL_ENV" ]]; then
        [[ -f "uv.lock" ]] && E_ICON="❄️" || E_ICON="🐍"
        E_NAME=$(basename "$VIRTUAL_ENV")
    elif [[ -f "bun.lockb" ]];    then E_ICON="🍔"; E_NAME="bun"
    elif [[ -f "Cargo.toml" ]];   then E_ICON="🦀"; E_NAME="rust"
    elif [[ -f "go.mod" ]];       then E_ICON="🐹"; E_NAME="go"
    elif [[ -f "package.json" ]]; then E_ICON="📦"; E_NAME="node"
    fi

    # SSH detection
    local IS_SSH=0
    [[ -n "$SSH_CLIENT" || -n "$SSH_TTY" ]] && IS_SSH=1

    # ── Compact Mode: Progressive Width Compaction ───────────────────────
    # Estimates the visible display width of the CORE (bottom) prompt line
    # using arithmetic on known component lengths. No ANSI parsing needed —
    # all display widths are derived from raw string lengths plus known
    # corrections for double-width emoji characters.
    #
    # Compaction stages (applied cumulatively until the line fits or we run out):
    #   1: username → first letter, tight brackets    "[ ian ]" → "[i]"
    #   2: branch name → first 8 chars + "…"
    #   3: env name → first 3 chars
    #   5: right bar squishes (pipe separator, no spaces between icon+value)
    local COMPACT_LEVEL=0
    local D_USER="$USER"      # display username (may be shortened by compaction)
    local D_BRANCH="$BRANCH"  # display branch   (may be truncated)
    local D_ENV="$E_NAME"     # display env name  (may be truncated)
    local TIGHT_ID=0           # bracket style: 0 = "[ user ]", 1 = "[u]"

    if [[ "${CYBER_COMPACT:-1}" -eq 1 ]]; then
        local COLS="${COLUMNS:-$(tput cols)}"
        local MAX_W=$(( COLS - 5 ))  # 5-col buffer to avoid right-edge wrap

        # Core line display width broken into named components (all in display cols):
        #
        #   joint   = "┕─ "                = 3   (only when git or env header present)
        #   icon    = 💻 or 🌍             = 2   (emoji, always double-width)
        #   ⇠                              = 1
        #   id      = "[ user ]"           = 2 + len(user) + 2   (or "[u]" = 1+1+1 tight)
        #   @host   = "@hostname"          = 1 + len(host)        (SSH only, full mode)
        #                                  = 2                    (SSH only, compact: "@h")
        #   tether  = "─"                  = 1
        #   path    = "{ C_PATH }"         = 2 + len(path) + 2
        #   tether  = "─"                  = 1
        #   chrome  = "╼⁝ ⌁ "             = 5

        local joint_w id_w ssh_w path_w chrome_w est_w
        # "  ┕─" = 4 display cols (2 spaces + ┕ + ─) for all multi-line layouts
        joint_w=0; [[ $HAS_GIT -eq 1 || -n "$E_NAME" ]] && joint_w=4
        id_w=$(( 2 + 1 + 2 + ${#D_USER} + 2 ))   # full: icon+⇠+"[ "+user+" ]"
        local _hn="${HOSTNAME%%.*}"
        ssh_w=0; [[ $IS_SSH -eq 1 ]] && ssh_w=$(( 1 + ${#_hn} ))
        path_w=$(( 1 + 2 + ${#C_PATH} + 2 + 1 ))  # ─+"{ "+path+" }"+─
        chrome_w=5
        est_w=$(( joint_w + id_w + ssh_w + path_w + chrome_w ))

        # Stage 1: compact username + SSH hostname  (typical saving: ~4+ cols)
        if (( est_w > MAX_W )); then
            COMPACT_LEVEL=1
            TIGHT_ID=1
            D_USER="${USER:0:1}"
            id_w=$(( 2 + 1 + 1 + 1 + 1 ))  # icon+⇠+"["+char+"]" = 6
            # SSH: shrink "@hostname" → "@h" (2 cols) to match the compact identity
            [[ $IS_SSH -eq 1 ]] && ssh_w=2
            est_w=$(( joint_w + id_w + ssh_w + path_w + chrome_w ))
        fi

        # Stage 2: compact branch name (affects git header line, not core width)
        if (( est_w > MAX_W )); then
            COMPACT_LEVEL=2
            [[ ${#BRANCH} -gt 8 ]] && D_BRANCH="${BRANCH:0:8}…"
        fi

        # Stage 3: compact env name (affects env header line, not core width)
        if (( est_w > MAX_W )); then
            COMPACT_LEVEL=3
            [[ ${#E_NAME} -gt 3 ]] && D_ENV="${E_NAME:0:3}"
        fi

        # Stage 5: right bar squish — can't reduce core width further at this point
        if (( est_w > MAX_W )); then
            COMPACT_LEVEL=5
        fi

        # Independently compact the git header line if it overflows on its own
        if [[ $HAS_GIT -eq 1 ]]; then
            # "┌──⌗ [ ⎇ BRANCH ]" — fixed chrome = 9 chars
            local git_line_w=$(( 9 + ${#D_BRANCH} + 2 ))
            if (( git_line_w > MAX_W && ${#BRANCH} > 8 )); then
                [[ $COMPACT_LEVEL -lt 2 ]] && COMPACT_LEVEL=2
                D_BRANCH="${BRANCH:0:8}…"
            fi
        fi
    fi

    # ── Right-side Status Bar ────────────────────────────────────────────
    # How the bar is placed depends on the prompt layout (see Final Assembly).
    # The helper is called here to keep the identity/git/env sections clean.

    # ── Identity Module ──────────────────────────────────────────────────
    local ID_ICON="💻" IDENTITY
    if [[ $TIGHT_ID -eq 1 ]]; then
        # Compact: use literal $USER string (first char), tight brackets — no \u escape
        local ID_STR="${ORANGE}${D_USER}${NC}"
        if [[ $IS_SSH -eq 1 ]]; then
            # Compact SSH: first char of user @ first char of hostname  e.g. "i@l"
            ID_STR="${ORANGE}${D_USER}${NC}@${GREY}${_hn:0:1}${NC}"
        fi
        IDENTITY="${BLUE}${ID_ICON}${CYAN}⇠${NC}[${ID_STR}]"
    else
        # Full: \u and \h are PS1 escapes expanded by bash at render time
        local ID_STR="${ORANGE}\u${NC}"
        if [[ $IS_SSH -eq 1 ]]; then
            ID_ICON="🌍"
            ID_STR="${ORANGE}\u${NC}@${GREY}\h${NC}"
        fi
        IDENTITY="${BLUE}${ID_ICON}${CYAN}⇠${NC}[ ${ID_STR} ]"
    fi

    # ── Git Module ───────────────────────────────────────────────────────
    local GIT_INFO=""
    if [[ $HAS_GIT -eq 1 ]]; then
        local G_ICON="⎇"
        [[ $GIT_DIRTY -eq 1 ]] && G_ICON="✘"
        GIT_INFO="${PURP}┌──⌗ ${NC}[ ${PURP}${G_ICON} ${D_BRANCH}${NC} ]\n"
    fi

    # ── Environment Module ───────────────────────────────────────────────
    local ENV_INFO=""
    if [[ -n "$E_NAME" ]]; then
        local ENV_PIPE="┕─┮"
        [[ $HAS_GIT -eq 0 ]] && ENV_PIPE="┌─┮"
        ENV_INFO="${CYAN}${ENV_PIPE}─${E_ICON} ${NC}( ${D_ENV} )\n"
    fi

    # ── Circuit & Pulse: exit-code styling ───────────────────────────────
    # All four circuit elements flip to red when the previous command failed.
    # JOINT: two leading spaces push ┕ to col 2 in all multi-line layouts.
    # When env is present ┮ is at col 2 — ┕ connects directly below it.
    # When git-only ┌ is at col 0, so ┕ at col 2 doesn't perfectly box-connect,
    # but the consistent indent is more readable than a case-by-case offset.
    # No trailing space — circuit flows directly into the identity icon.
    local JOINT="  ${CYAN}┕─${NC}"
    local TETHER="${CYAN}─${NC}"
    local CSEP="${CYAN}⁝${NC}"
    local PULSE="${CYAN}⌁${NC}"

    if [[ $EXIT != 0 ]]; then
        JOINT="  ${RED}┕─${NC}"
        TETHER="${RED}─${NC}"
        CSEP="${RED}❘${NC}"
        PULSE="${RED}⚡${NC}"
    fi

    # ── Core Line ────────────────────────────────────────────────────────
    local CORE="${IDENTITY}${TETHER}{ ${BLUE}${C_PATH}${NC} }${TETHER}${CYAN}╼${CSEP} ${PULSE}${NC} "

    # ── Final PS1 Assembly ───────────────────────────────────────────────
    # Three different strategies for placing the right bar, depending on layout:
    #
    # 1. Multi-line (git/env headers present):
    #    tput sc/rc puts the bar on the header line. The input cursor lands on
    #    the CORE line (a separate terminal line), so readline is unaffected.
    #
    # 2. Single-line + compact:
    #    tput sc/rc would put the bar on the *same* line as the input cursor.
    #    Readline doesn't know the bar is there (it's in \[...\]), so it thinks
    #    there's more input space than there actually is — the user's typing
    #    collides with the bar and wraps back over the prompt.
    #    Fix: print the bar as a genuine first line in PS1 (via \n), giving the
    #    input cursor its own unobstructed line with nearly the full width.
    #
    # 3. Single-line + full width:
    #    tput sc/rc is safe — terminal is wide, bar and prompt don't collide.

    if [[ -n "$GIT_INFO" || -n "$ENV_INFO" ]]; then
        local RSIDE="\[$(tput sc; _get_right_info "$JOB_COUNT" "$COMPACT_LEVEL" "$BAT_INFO" "$PY_STR"; tput rc)\]"
        PS1="${RSIDE}${GIT_INFO}${ENV_INFO}${JOINT}${CORE}"
    elif [[ $COMPACT_LEVEL -ge 1 ]]; then
        local BAR_LINE
        BAR_LINE="$(_get_right_info "$JOB_COUNT" "$COMPACT_LEVEL" "$BAT_INFO" "$PY_STR")"
        PS1="${BAR_LINE}\n${CORE}"
    else
        local RSIDE="\[$(tput sc; _get_right_info "$JOB_COUNT" "$COMPACT_LEVEL" "$BAT_INFO" "$PY_STR"; tput rc)\]"
        PS1="${RSIDE}${CORE}"
    fi
}

# ══════════════════════════════════════════════════════════════════════
# APPLY TO BASH
# ══════════════════════════════════════════════════════════════════════
PROMPT_COMMAND=build_cyber_prompt
