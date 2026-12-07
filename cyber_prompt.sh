#!/bin/bash

# ══════════════════════════════════════════════════════════════════════
# CONFIGURATION
# Set these in ~/.bashrc before sourcing this file to override defaults.
# ══════════════════════════════════════════════════════════════════════

CYBER_SHOW_RIGHT=${CYBER_SHOW_RIGHT:-1}               # 1 = show right bar, 0 = hide
CYBER_COMPACT=${CYBER_COMPACT:-1}                     # 1 = auto-compact on narrow terminals
CYBER_BATTERY_THRESHOLD=${CYBER_BATTERY_THRESHOLD:-80} # show battery below this % (or when discharging)
CYBER_GLYPHS=${CYBER_GLYPHS:-auto}                    # auto | unicode | ascii

# Keep COLUMNS in step with the real terminal after a resize.
shopt -s checkwinsize 2>/dev/null

# Python version cache — must live at global scope.
# Subshells (used for command substitution) cannot write back to a parent
# shell's local variables, so caching must happen in the main shell.
_CYBER_CACHED_VENV=""
_CYBER_CACHED_PYVER=""

# ══════════════════════════════════════════════════════════════════════
# GLYPHS AND WIDTH ACCOUNTING
#
# Everything below depends on knowing the *display width* of the prompt, and
# on that number matching what readline believes. When they disagree readline
# puts the cursor in the wrong column and typed input lands on top of the
# prompt. Two rules keep them in agreement:
#
#   1. Locale. Outside a UTF-8 locale bash measures the prompt in bytes, so a
#      3-byte box-drawing character counts as 3 columns while the terminal
#      draws 1. No amount of arithmetic here can fix that — it is readline's
#      own counter that is wrong — so in that case we switch to an ASCII
#      glyph set, where one byte really is one column.
#
#   2. Wide glyphs. In a UTF-8 locale readline uses wcwidth(), so emoji count
#      as 2. bash's ${#var} counts characters, so every glyph we know to be
#      double-width carries an explicit width alongside it below.
#
# User-supplied text (path, branch, username) is measured with ${#var}, which
# counts characters in a UTF-8 locale and bytes in a C locale — the same thing
# bash itself counts in each case, which is exactly what we need.
# ══════════════════════════════════════════════════════════════════════

# Cache key: glyph selection only changes when the locale settings change.
_CYBER_LOCALE_KEY=""

_cyber_set_glyphs() {
    local key="${CYBER_GLYPHS}|${LC_ALL-}|${LC_CTYPE-}|${LANG-}"
    [[ "$key" == "$_CYBER_LOCALE_KEY" ]] && return
    _CYBER_LOCALE_KEY="$key"

    local unicode=0
    case "$CYBER_GLYPHS" in
        unicode) unicode=1 ;;
        ascii)   unicode=0 ;;
        *)
            # Trust the environment first (no subprocess); fall back to asking
            # locale(1) only when the variables say nothing useful.
            local enc="${LC_ALL:-${LC_CTYPE:-$LANG}}"
            if [[ -z "$enc" ]]; then
                enc=$(locale charmap 2>/dev/null)
            fi
            case "$enc" in
                *[Uu][Tt][Ff]*) unicode=1 ;;
                *)              unicode=0 ;;
            esac
            ;;
    esac

    _CG_UNICODE=$unicode

    if (( unicode )); then
        _CG_TL="┌";  _CG_H="─";  _CG_BL="┕";  _CG_TEE="┮"
        _CG_ICON="💻";     _CG_ICON_W=2
        _CG_ICON_SSH="🌍"; _CG_ICON_SSH_W=2
        _CG_ARROW="⇠"
        _CG_MARK="⌗";  _CG_BRANCH="⎇";  _CG_DIRTY="✘"
        _CG_CAP="╼"
        _CG_SEP="⁝";       _CG_SEP_ERR="❘"
        _CG_PULSE="⌁";     _CG_PULSE_W=1
        _CG_PULSE_ERR="⚡"; _CG_PULSE_ERR_W=2
        _CG_CLOCK="🕑";    _CG_CLOCK_W=2
        _CG_VBAR="│"
        _CG_ELL="…"
        _CG_JOBS="⚙";      _CG_JOBS_W=1
        _CG_PY="🐍";       _CG_PY_W=2
        # Environment toolchain icons, each with its display width.
        # Note ❄ is used without variation selector U+FE0F: with it, wcwidth
        # still reports 1 while most terminals draw 2, and that mismatch is
        # precisely what corrupts the line.
        _CG_E_DIRENV="✦"; _CG_E_DIRENV_W=1
        _CG_E_UV="❄";     _CG_E_UV_W=1
        _CG_E_PY="🐍";    _CG_E_PY_W=2
        _CG_E_BUN="🍔";   _CG_E_BUN_W=2
        _CG_E_RUST="🦀";  _CG_E_RUST_W=2
        _CG_E_GO="🐹";    _CG_E_GO_W=2
        _CG_E_NODE="📦";  _CG_E_NODE_W=2
    else
        # No backtick or $ here: bash expands the finished prompt as if it were
        # inside double quotes, so either would start a command substitution.
        _CG_TL="+";  _CG_H="-";  _CG_BL="+";  _CG_TEE="+"
        _CG_ICON="#";     _CG_ICON_W=1
        _CG_ICON_SSH="@"; _CG_ICON_SSH_W=1
        _CG_ARROW="<"
        _CG_MARK="#";  _CG_BRANCH="*";  _CG_DIRTY="!"
        _CG_CAP="-"
        # Separator and pulse must stay distinguishable from each other: the
        # failure line reads "-| !" against "-: >" for success. Using "!" for
        # both made the two halves of the circuit indistinguishable.
        _CG_SEP=":";       _CG_SEP_ERR="|"
        _CG_PULSE=">";     _CG_PULSE_W=1
        _CG_PULSE_ERR="!"; _CG_PULSE_ERR_W=1
        _CG_CLOCK="";     _CG_CLOCK_W=0
        _CG_VBAR="|"
        _CG_ELL="~"
        _CG_JOBS="&";     _CG_JOBS_W=1
        _CG_PY="py";      _CG_PY_W=2
        _CG_E_DIRENV="*"; _CG_E_DIRENV_W=1
        _CG_E_UV="*";     _CG_E_UV_W=1
        _CG_E_PY="*";     _CG_E_PY_W=1
        _CG_E_BUN="*";    _CG_E_BUN_W=1
        _CG_E_RUST="*";   _CG_E_RUST_W=1
        _CG_E_GO="*";     _CG_E_GO_W=1
        _CG_E_NODE="*";   _CG_E_NODE_W=1
    fi
}

# Make arbitrary text safe to interpolate into PS1.
#
# bash renders a prompt in two passes: first backslash escapes (\u, \n, \[),
# then a word expansion performed as if the whole string were double-quoted.
# That second pass still does parameter expansion and command substitution, so
# a directory or branch named  $HOME  or  `id`  would otherwise be expanded --
# or executed -- every time the prompt is drawn.
#
# Doubling the backslash survives pass one and leaves pass two an escaped
# metacharacter, which it renders literally.
#
# Returns via $_CE rather than stdout: this runs several times per prompt and
# command substitution would fork a subshell for each call.
_CE=""
_cyber_esc() {
    local s="$1"
    s="${s//\\/\\\\\\\\}"   # \  -> \\\\  -> \\ -> literal backslash
    s="${s//\$/\\\\\$}"     # $  -> \\$   -> \$ -> literal dollar
    s="${s//\`/\\\\\`}"     # `  -> \\`   -> \` -> literal backtick
    _CE="$s"
}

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
# Nerd Font icons (nf-md-battery-*) are 1 display column.
_get_battery_info() {
    # Nerd Font glyphs are unavailable in an ASCII fallback; use a word.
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
            local icon
            if (( _CG_UNICODE )); then
                # Multi-level nerd font battery icon based on charge level
                if   (( capacity >= 90 )); then icon="󰁹"   # full
                elif (( capacity >= 70 )); then icon="󰂁"   # 3/4
                elif (( capacity >= 50 )); then icon="󰁿"   # half
                elif (( capacity >= 20 )); then icon="󰁻"   # low
                else                           icon="󰁺"   # critical
                fi
            else
                icon="bat"
            fi
            echo "${icon} ${capacity}%"
        fi
        return  # only check the first battery found
    done
}

# ══════════════════════════════════════════════════════════════════════
# RIGHT-SIDE STATUS BAR
#
# Built as ordinary text with its width known exactly, then placed by the
# caller. Earlier versions positioned it with tput sc/rc (save/restore
# cursor); that is unsound because the bar ends in a newline, and a newline
# on the bottom row scrolls the screen — after which the saved position
# refers to a row whose contents have moved, and the bar is left stranded on
# a line of its own showing a time that never updates.
#
# The clock uses bash's own \D{} escape rather than $(date): one less fork
# per prompt, and bash substitutes it when it expands PS1. It occupies 9
# characters in the string but renders 5, so widths are counted explicitly.
# ══════════════════════════════════════════════════════════════════════

# Assemble the bar in a given style, omitting the first `drop` optional parts.
# style 0 = roomy "[ a │ b │ 14:32 🕑 ]", style 1 = tight "[a|b|14:32🕑]".
# Sets _CB_TEXT / _CB_W.
_cyber_assemble_bar() {
    local style=$1 drop=$2
    local sep sepw lw rw l r
    if (( style == 1 )); then
        sep="$_CG_VBAR"; sepw=1; l="["; lw=1; r="]"; rw=1
    else
        sep=" $_CG_VBAR "; sepw=3; l="[ "; lw=2; r=" ]"; rw=2
    fi

    local txt="" w=0 first=1 i
    for (( i = drop; i < ${#_CB_PART[@]}; i++ )); do
        if (( first )); then first=0; else txt+="$sep"; (( w += sepw )); fi
        if (( style == 1 )); then
            txt+="${_CB_PART_C[i]}"; (( w += _CB_PARTW_C[i] ))
        else
            txt+="${_CB_PART[i]}";   (( w += _CB_PARTW[i] ))
        fi
    done

    # Clock is always last and never dropped while the bar exists at all.
    if (( first )); then first=0; else txt+="$sep"; (( w += sepw )); fi
    txt+='\D{%H:%M}'; (( w += 5 ))
    # Style 2 drops the clock face. The time is the information; the glyph is
    # decoration, and giving it up buys two columns that keep the time visible
    # on terminals narrow enough that it would otherwise vanish altogether.
    if [[ -n "$_CG_CLOCK" ]] && (( style < 2 )); then
        if (( style == 1 )); then
            txt+="$_CG_CLOCK"
        else
            txt+=" $_CG_CLOCK"; (( w += 1 ))
        fi
        (( w += _CG_CLOCK_W ))
    fi

    _CB_TEXT="${l}${txt}${r}"
    _CB_W=$(( lw + w + rw ))
}

# Build the widest bar that fits in $1 columns.
# Tries roomy then tight, then sheds optional parts from the left
# (battery, then jobs, then python) until it fits. Sets _CB_TEXT / _CB_W;
# both are empty/0 when even the bare clock will not fit.
#
# Args: $1=budget  $2=job_count  $3=battery_str  $4=python_str
_cyber_bar() {
    _CB_TEXT=""; _CB_W=0
    [[ "${CYBER_SHOW_RIGHT}" -ne 1 ]] && return

    local budget="$1" job_count="${2:-0}" bat_info="${3:-}" py_str="${4:-}"
    (( budget < 5 )) && return

    _CB_PART=();  _CB_PARTW=()     # roomy forms
    _CB_PART_C=(); _CB_PARTW_C=()  # tight forms

    # ── Battery ───────────────────────────────────────────────────────
    if [[ -n "$bat_info" ]]; then
        # Icon is 1 display column (Nerd Font glyph, or "bat" in ASCII mode);
        # ${#} already counts it correctly in both cases.
        _CB_PART+=("$bat_info");            _CB_PARTW+=( ${#bat_info} )
        local tight="${bat_info//[ %]/}"
        _CB_PART_C+=("$tight");             _CB_PARTW_C+=( ${#tight} )
    fi

    # ── Background Jobs ───────────────────────────────────────────────
    if [[ "$job_count" -gt 0 ]]; then
        _CB_PART+=("${_CG_JOBS} ${job_count}")
        _CB_PARTW+=( $(( _CG_JOBS_W + 1 + ${#job_count} )) )
        _CB_PART_C+=("${_CG_JOBS}${job_count}")
        _CB_PARTW_C+=( $(( _CG_JOBS_W + ${#job_count} )) )
    fi

    # ── Python Version ────────────────────────────────────────────────
    if [[ -n "$py_str" ]]; then
        _CB_PART+=("${_CG_PY} ${py_str}")
        _CB_PARTW+=( $(( _CG_PY_W + 1 + ${#py_str} )) )
        _CB_PART_C+=("${_CG_PY}${py_str}")
        _CB_PARTW_C+=( $(( _CG_PY_W + ${#py_str} )) )
    fi

    local n=${#_CB_PART[@]} style drop
    for style in 0 1 2; do
        for (( drop = 0; drop <= n; drop++ )); do
            _cyber_assemble_bar "$style" "$drop"
            (( _CB_W <= budget )) && return
        done
    done

    _CB_TEXT=""; _CB_W=0
}

# ══════════════════════════════════════════════════════════════════════
# PROMPT BUILDER  (entry point: PROMPT_COMMAND=build_cyber_prompt)
# ══════════════════════════════════════════════════════════════════════

build_cyber_prompt() {
    local EXIT="$?"

    _cyber_set_glyphs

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
        PY_STR="$_CYBER_CACHED_PYVER"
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
    local E_ICON="" E_ICON_W=0 E_NAME=""
    if   [[ -n "$DIRENV_DIR" ]];  then E_ICON="$_CG_E_DIRENV"; E_ICON_W=$_CG_E_DIRENV_W; E_NAME="direnv"
    elif [[ -n "$VIRTUAL_ENV" ]]; then
        if [[ -f "uv.lock" ]]; then E_ICON="$_CG_E_UV"; E_ICON_W=$_CG_E_UV_W
        else                        E_ICON="$_CG_E_PY"; E_ICON_W=$_CG_E_PY_W
        fi
        E_NAME=$(basename "$VIRTUAL_ENV")
    elif [[ -f "bun.lockb" ]];    then E_ICON="$_CG_E_BUN";  E_ICON_W=$_CG_E_BUN_W;  E_NAME="bun"
    elif [[ -f "Cargo.toml" ]];   then E_ICON="$_CG_E_RUST"; E_ICON_W=$_CG_E_RUST_W; E_NAME="rust"
    elif [[ -f "go.mod" ]];       then E_ICON="$_CG_E_GO";   E_ICON_W=$_CG_E_GO_W;   E_NAME="go"
    elif [[ -f "package.json" ]]; then E_ICON="$_CG_E_NODE"; E_ICON_W=$_CG_E_NODE_W; E_NAME="node"
    fi

    # SSH detection
    local IS_SSH=0
    [[ -n "$SSH_CLIENT" || -n "$SSH_TTY" ]] && IS_SSH=1

    local COLS="${COLUMNS:-0}"
    if (( COLS <= 0 )); then
        COLS=$(tput cols 2>/dev/null) || COLS=80
        [[ "$COLS" =~ ^[0-9]+$ ]] || COLS=80
    fi

    # ── Progressive Width Compaction ─────────────────────────────────────
    # The core (bottom) line must fit the terminal. Every component's display
    # width is known exactly, so the budget left for the path is simple
    # arithmetic rather than guesswork; the path is then shortened to match.
    #
    # Order of sacrifice, least useful information first:
    #   1: username → first letter, tight brackets    "[ ian ]" → "[i]"
    #   2: branch name → first 8 chars + ellipsis     (header line)
    #   3: env name → first 3 chars                   (header line)
    #   4: path → drop leading components, then truncate, then drop entirely
    #   5: right bar → tighter separators, then shed indicators
    local COMPACT_LEVEL=0
    local D_USER="$USER"      # display username (may be shortened by compaction)
    local D_BRANCH="$BRANCH"  # display branch   (may be truncated)
    local D_ENV="$E_NAME"     # display env name  (may be truncated)
    local D_PATH="$C_PATH"    # display path     (may be truncated)
    local TIGHT_ID=0          # bracket style: 0 = "[ user ]", 1 = "[u]"
    local SHOW_PATH=1
    local _hn="${HOSTNAME%%.*}"

    # Core width, in named pieces (all display columns):
    #   joint  = "  ┕─"                = 4   (only in a multi-line layout)
    #   icon   = 💻 or 🌍              = _CG_ICON_W
    #   arrow  = ⇠                     = 1
    #   id     = "[ user ]"            = 4 + len(user)   ("[u]" = 2 + 1 tight)
    #   @host  = "@hostname"           = 1 + len(host)   (SSH, full)
    #                                  = 2               (SSH, tight)
    #   path   = "─{ " + path + " }"   = 3 + len(path) + 2
    #   chrome = "─╼⁝ ⌁ "              = 5 + pulse width
    local pulse_w=$_CG_PULSE_W
    (( EXIT != 0 )) && pulse_w=$_CG_PULSE_ERR_W

    # Where the core line's corner sits, so the circuit actually joins up.
    # The wire runs straight down column 0 and steps right only where it
    # branches — that branch is the ┮ tee on the env line, at column 2:
    #
    #   git only          git + env         env only
    #   ┌──⌗ [ main ]     ┌──⌗ [ main ]     ┌─┮─📦 ( node )
    #   ┕─💻⇠[ ian ]…     ┕─┮─📦 ( node )     ┕─💻⇠[ ian ]…
    #                       ┕─💻⇠[ ian ]…
    #
    # so the two-column indent belongs to the env layouts only. Indenting it
    # unconditionally left the git-only prompt's corner hanging in mid-air.
    local joint_indent=""
    local joint_w=0
    if [[ -n "$E_NAME" ]]; then
        joint_indent="  "; joint_w=4
    elif [[ $HAS_GIT -eq 1 ]]; then
        joint_w=2
    fi

    local icon_w=$_CG_ICON_W
    (( IS_SSH )) && icon_w=$_CG_ICON_SSH_W

    local chrome_w=$(( 5 + pulse_w ))

    # Reserve one column so the cursor parked after the trailing space cannot
    # itself push the line over the edge.
    local MAX_W=$(( COLS - 1 ))

    if [[ "${CYBER_COMPACT:-1}" -eq 1 ]]; then
        local id_w ssh_w fixed_w path_budget
        id_w=$(( 4 + ${#D_USER} ))
        ssh_w=0; (( IS_SSH )) && ssh_w=$(( 1 + ${#_hn} ))

        # Everything except the path text itself.
        fixed_w=$(( joint_w + icon_w + 1 + id_w + ssh_w + 5 + chrome_w ))

        # Stage 1: compact username and SSH hostname
        if (( fixed_w + ${#D_PATH} > MAX_W )); then
            COMPACT_LEVEL=1
            TIGHT_ID=1
            D_USER="${USER:0:1}"
            id_w=$(( 2 + ${#D_USER} ))
            (( IS_SSH )) && ssh_w=2
            fixed_w=$(( joint_w + icon_w + 1 + id_w + ssh_w + 5 + chrome_w ))
        fi

        # Stages 2 and 3 shrink the header lines, which are measured
        # independently further down; they are recorded here so the level
        # reported to the rest of the prompt stays meaningful.
        if (( fixed_w + ${#D_PATH} > MAX_W )); then
            COMPACT_LEVEL=2
            [[ ${#BRANCH} -gt 8 ]] && D_BRANCH="${BRANCH:0:8}${_CG_ELL}"
            COMPACT_LEVEL=3
            [[ ${#E_NAME} -gt 3 ]] && D_ENV="${E_NAME:0:3}"
        fi

        # Stage 4: fit the path to whatever room is left. This is the stage
        # the old implementation lacked entirely — the path is usually the
        # single widest component, so without it a narrow terminal had no way
        # to converge and the prompt simply wrapped.
        path_budget=$(( MAX_W - fixed_w ))
        if (( ${#D_PATH} > path_budget )); then
            COMPACT_LEVEL=4
            # First try just the final component, which carries the most
            # information: "~/w/p/cyber-prompt" → "cyber-prompt".
            local leaf="${C_PATH##*/}"
            if (( ${#leaf} <= path_budget )); then
                D_PATH="$leaf"
            elif (( path_budget >= 4 )); then
                # Keep the head: directory names are usually distinguished by
                # how they start, so "cyber…" identifies the project where
                # "…rompt" does not.
                local keep=$(( path_budget - 1 ))
                D_PATH="${leaf:0:keep}${_CG_ELL}"
            else
                # No room for a meaningful path at all.
                SHOW_PATH=0
                D_PATH=""
                COMPACT_LEVEL=5
            fi
        fi
    fi

    local path_w=0
    (( SHOW_PATH )) && path_w=$(( 5 + ${#D_PATH} ))

    # ── Identity Module ──────────────────────────────────────────────────
    local ID_ICON="$_CG_ICON" IDENTITY _u _gap
    (( IS_SSH )) && ID_ICON="$_CG_ICON_SSH"
    if [[ $TIGHT_ID -eq 1 ]]; then
        # Compact: use the literal first character — no \u escape, since we
        # need the exact width and \u would expand to the full name.
        _cyber_esc "$D_USER"
        local ID_STR="${ORANGE}${_CE}${NC}"
        if [[ $IS_SSH -eq 1 ]]; then
            # Compact SSH: first char of user @ first char of hostname  e.g. "i@l"
            _u="$_CE"
            _cyber_esc "${_hn:0:1}"
            ID_STR="${ORANGE}${_u}${NC}@${GREY}${_CE}${NC}"
        fi
        IDENTITY="${BLUE}${ID_ICON}${CYAN}${_CG_ARROW}${NC}[${ID_STR}]"
    else
        # Full: \u and \h are PS1 escapes expanded by bash at render time
        local ID_STR="${ORANGE}\u${NC}"
        if [[ $IS_SSH -eq 1 ]]; then
            ID_STR="${ORANGE}\u${NC}@${GREY}\h${NC}"
        fi
        IDENTITY="${BLUE}${ID_ICON}${CYAN}${_CG_ARROW}${NC}[ ${ID_STR} ]"
    fi

    # ── Circuit & Pulse: exit-code styling ───────────────────────────────
    # All four circuit elements flip to red when the previous command failed.
    # The indent is set above so the corner lands under whatever it hangs from.
    local JOINT="${joint_indent}${CYAN}${_CG_BL}${_CG_H}${NC}"
    local TETHER="${CYAN}${_CG_H}${NC}"
    local CSEP="${CYAN}${_CG_SEP}${NC}"
    local PULSE="${CYAN}${_CG_PULSE}${NC}"

    if [[ $EXIT != 0 ]]; then
        JOINT="${joint_indent}${RED}${_CG_BL}${_CG_H}${NC}"
        TETHER="${RED}${_CG_H}${NC}"
        CSEP="${RED}${_CG_SEP_ERR}${NC}"
        PULSE="${RED}${_CG_PULSE_ERR}${NC}"
    fi

    # ── Core Line ────────────────────────────────────────────────────────
    local PATH_SEG=""
    if (( SHOW_PATH )); then
        _cyber_esc "$D_PATH"
        PATH_SEG="${TETHER}{ ${BLUE}${_CE}${NC} }"
    fi
    local CORE="${IDENTITY}${PATH_SEG}${TETHER}${CYAN}${_CG_CAP}${CSEP} ${PULSE}${NC} "

    local core_w=$(( joint_w + icon_w + 1 + path_w + chrome_w ))
    if [[ $TIGHT_ID -eq 1 ]]; then
        core_w=$(( core_w + 2 + ${#D_USER} ))
        (( IS_SSH )) && core_w=$(( core_w + 2 ))
    else
        core_w=$(( core_w + 4 + ${#USER} ))
        (( IS_SSH )) && core_w=$(( core_w + 1 + ${#_hn} ))
    fi

    # ── Git Module ───────────────────────────────────────────────────────
    # "┌──⌗ [ ⎇ branch ]" — fixed chrome is 11 columns.
    local GIT_TEXT="" git_w=0
    if [[ $HAS_GIT -eq 1 ]]; then
        local G_ICON="$_CG_BRANCH"
        [[ $GIT_DIRTY -eq 1 ]] && G_ICON="$_CG_DIRTY"
        if (( 11 + ${#D_BRANCH} > MAX_W && ${#D_BRANCH} > 4 )); then
            local keep=$(( MAX_W - 12 ))
            (( keep < 3 )) && keep=3
            D_BRANCH="${BRANCH:0:keep}${_CG_ELL}"
        fi
        _cyber_esc "$D_BRANCH"
        GIT_TEXT="${PURP}${_CG_TL}${_CG_H}${_CG_H}${_CG_MARK} ${NC}[ ${PURP}${G_ICON} ${_CE}${NC} ]"
        git_w=$(( 11 + ${#D_BRANCH} ))
    fi

    # ── Environment Module ───────────────────────────────────────────────
    # "┕─┮─🐍 ( name )" — fixed chrome is 9 columns plus the icon.
    local ENV_TEXT="" env_w=0
    if [[ -n "$E_NAME" ]]; then
        local ENV_PIPE="${_CG_BL}${_CG_H}${_CG_TEE}"
        [[ $HAS_GIT -eq 0 ]] && ENV_PIPE="${_CG_TL}${_CG_H}${_CG_TEE}"
        _cyber_esc "$D_ENV"
        ENV_TEXT="${CYAN}${ENV_PIPE}${_CG_H}${E_ICON} ${NC}( ${_CE} )"
        env_w=$(( 9 + E_ICON_W + ${#D_ENV} ))
    fi

    # ── Final Assembly ───────────────────────────────────────────────────
    # The bar rides on the first header line when there is one, so it costs no
    # extra row. With no header, it is printed to the right of the core line
    # before the prompt is drawn, and a carriage return (not a newline) brings
    # the cursor back to column 0 for the prompt proper — no newline means no
    # scroll, and no scroll means the bar cannot be left behind on a row of
    # its own.
    local PS_LINES=""

    if [[ -n "$GIT_TEXT" ]]; then
        _cyber_bar $(( COLS - git_w - 1 )) "$JOB_COUNT" "$BAT_INFO" "$PY_STR"
        if [[ -n "$_CB_TEXT" ]]; then
            local pad=$(( COLS - git_w - _CB_W ))
            (( pad < 1 )) && pad=1
            printf -v _gap '%*s' "$pad" ''
            PS_LINES="${GIT_TEXT}${_gap}${_CB_TEXT}\n"
        else
            PS_LINES="${GIT_TEXT}\n"
        fi
        [[ -n "$ENV_TEXT" ]] && PS_LINES+="${ENV_TEXT}\n"
        PS1="${PS_LINES}${JOINT}${CORE}"

    elif [[ -n "$ENV_TEXT" ]]; then
        _cyber_bar $(( COLS - env_w - 1 )) "$JOB_COUNT" "$BAT_INFO" "$PY_STR"
        if [[ -n "$_CB_TEXT" ]]; then
            local pad=$(( COLS - env_w - _CB_W ))
            (( pad < 1 )) && pad=1
            printf -v _gap '%*s' "$pad" ''
            PS_LINES="${ENV_TEXT}${_gap}${_CB_TEXT}\n"
        else
            PS_LINES="${ENV_TEXT}\n"
        fi
        PS1="${PS_LINES}${JOINT}${CORE}"

    else
        _cyber_bar $(( COLS - core_w - 1 )) "$JOB_COUNT" "$BAT_INFO" "$PY_STR"
        if [[ -n "$_CB_TEXT" ]]; then
            local pad=$(( COLS - _CB_W ))
            (( pad < 0 )) && pad=0
            # Bar first, then \r, written straight to the terminal here rather
            # than carried in PS1. readline 8.3 (bash 5.3) repaints the whole
            # prompt after every keystroke; with the padded bar inside PS1's
            # \[...\], each repaint sprayed that padding from column 0 over the
            # input, which stayed blank until it grew past the bar. Printed
            # once here, it is drawn before readline starts and never again.
            # ${@P} gives the bar the same expansion PS1 would (\D{} clock,
            # escaped user text). stderr, because that is where readline draws.
            printf -v _gap '%*s' "$pad" ''
            printf '%s%s\r' "$_gap" "${_CB_TEXT@P}" >&2
            PS1="${CORE}"
        else
            PS1="${CORE}"
        fi
    fi
}

# ══════════════════════════════════════════════════════════════════════
# APPLY TO BASH
# ══════════════════════════════════════════════════════════════════════

# Don't clobber a PROMPT_COMMAND another tool already installed.
if [[ -z "${PROMPT_COMMAND[*]}" ]]; then
    PROMPT_COMMAND=build_cyber_prompt
elif [[ "${PROMPT_COMMAND[*]}" != *build_cyber_prompt* ]]; then
    if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]]; then
        PROMPT_COMMAND+=(build_cyber_prompt)
    else
        PROMPT_COMMAND="${PROMPT_COMMAND%;};build_cyber_prompt"
    fi
fi

# Deliberately no SIGWINCH trap. bash does run one while readline is waiting,
# but readline goes on displaying the prompt string it expanded when the line
# began, so rebuilding PS1 there changes nothing on screen -- while costing a
# git status per resize event, and dragging a window emits a stream of them.
# `shopt -s checkwinsize` above is what actually matters: it refreshes COLUMNS
# so the next prompt is built for the new width.
