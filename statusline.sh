#!/bin/bash
input=$(cat)

MODEL=$(echo "$input" | jq -r '.model.display_name')
DIR=$(echo "$input" | jq -r '.workspace.current_dir')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
DURATION_MS=$(echo "$input" | jq -r '.cost.total_duration_ms // 0')
IN_TOKENS=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
OUT_TOKENS=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')

# ── Model name mapping ──
map_model() {
    case "$1" in
        *v4-pro*)   echo "DeepSeek V4 Pro" ;;
        *v4-flash*) echo "DeepSeek V4 Flash" ;;
        *gpt-oss-120b*) echo "GPT OSS 120B" ;;
        *)          echo "$1" ;;
    esac
}
MODEL=$(map_model "[$MODEL]")

# Dracula theme truecolor
PURPLE='\033[38;2;189;147;249m'; CYAN='\033[38;2;139;233;253m'; GREEN='\033[38;2;80;250;123m'
PINK='\033[38;2;255;121;198m'; YELLOW='\033[38;2;241;250;140m'; ORANGE='\033[38;2;255;184;108m'
RED='\033[38;2;255;85;85m'; COMMENT='\033[38;2;98;114;164m'
BOLD='\033[1m'; DIM='\033[2m'; RESET='\033[0m'

# ── Context bar ──
if [ "$PCT" -ge 90 ]; then BAR_COLOR="$RED"
elif [ "$PCT" -ge 70 ]; then BAR_COLOR="$ORANGE"
else BAR_COLOR="$RESET"; fi

FILLED=$((PCT / 10)); EMPTY=$((10 - FILLED))
printf -v FILL "%${FILLED}s"; printf -v PAD "%${EMPTY}s"
BAR="${FILL// /█}${PAD// /░}"


# ── Duration ──
MINS=$((DURATION_MS / 60000)); SECS=$(((DURATION_MS % 60000) / 1000))

# ── Current context usage ──
CONTEXT_WINDOW_SIZE=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
CURRENT_USAGE=$(echo "$input" | jq -r '.context_window.current_usage // empty')

if [ "$CURRENT_USAGE" != "null" ] && [ -n "$CURRENT_USAGE" ]; then
    CURRENT_INPUT_TOKENS=$(echo "$CURRENT_USAGE" | jq -r '.input_tokens // 0')
    CURRENT_CACHE_CREATION=$(echo "$CURRENT_USAGE" | jq -r '.cache_creation_input_tokens // 0')
    CURRENT_CACHE_READ=$(echo "$CURRENT_USAGE" | jq -r '.cache_read_input_tokens // 0')
    # Calculate total current usage based on input tokens formula
    CURRENT_TOTAL=$((CURRENT_INPUT_TOKENS + CURRENT_CACHE_CREATION + CURRENT_CACHE_READ))
    # Format current usage
    format_token_num() {
        local n=$1
        if [ "$n" -ge 1000000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000000 }")M"
        elif [ "$n" -ge 1000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000 }")k"
        else echo "$n"; fi
    }
    CURRENT_FMT=$(format_token_num "$CURRENT_TOTAL")
else
    # Fallback to percentage-based calculation if current_usage is not available
    CURRENT_TOTAL=$((CONTEXT_WINDOW_SIZE * PCT / 100))
    format_token_num() {
        local n=$1
        if [ "$n" -ge 1000000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000000 }")M"
        elif [ "$n" -ge 1000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000 }")k"
        else echo "$n"; fi
    }
    CURRENT_FMT=$(format_token_num "$CURRENT_TOTAL")
fi

# Format window size
if [ "$CONTEXT_WINDOW_SIZE" -ge 1000000 ]; then
    WINDOW_SIZE_FMT=$(awk "BEGIN { printf \"%.1f\", $CONTEXT_WINDOW_SIZE/1000000 }")"M"
elif [ "$CONTEXT_WINDOW_SIZE" -ge 1000 ]; then
    WINDOW_SIZE_FMT=$(awk "BEGIN { printf \"%.1f\", $CONTEXT_WINDOW_SIZE/1000 }")"k"
else
    WINDOW_SIZE_FMT="$CONTEXT_WINDOW_SIZE"
fi

# ── Token formatting ──
format_num() {
    local n=$1
    if [ "$n" -ge 1000000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000000 }")M"
    elif [ "$n" -ge 1000 ]; then echo "$(awk "BEGIN { printf \"%.1f\", $n/1000 }")k"
    else echo "$n"; fi
}
IN_FMT=$(format_num "$IN_TOKENS")
OUT_FMT=$(format_num "$OUT_TOKENS")

# ── Git ──
BRANCH=""; STAGED=0; MODIFIED=0
if git rev-parse --git-dir > /dev/null 2>&1; then
    BRANCH=$(git branch --show-current 2>/dev/null)
    STAGED=$(git diff --cached --numstat 2>/dev/null | wc -l | tr -d ' ')
    MODIFIED=$(git diff --numstat 2>/dev/null | wc -l | tr -d ' ')
fi

# ── Rate limits ──
FIVE_H=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
WEEK=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')

# ═══════════════════════════════════════
#  SINGLE LINE
# ═══════════════════════════════════════

LINE="${PURPLE}${BOLD}${MODEL}${RESET} ${ORANGE} ${RESET}${DIR##*/}"

if [ -n "$BRANCH" ]; then
    LINE="${LINE} ${GREEN}${RESET} ${BRANCH}"
    GIT_DOTS=""
    [ "$STAGED" -gt 0 ] && GIT_DOTS="${GIT_DOTS}${GREEN}+${STAGED}${RESET}"
    [ "$MODIFIED" -gt 0 ] && GIT_DOTS="${GIT_DOTS}${YELLOW}~${MODIFIED}${RESET}"
    [ -n "$GIT_DOTS" ] && LINE="${LINE} ${GIT_DOTS}"
fi

LINE="${LINE} ${BAR_COLOR}${BAR}${RESET} ${BOLD}${PCT}%${RESET} ${COMMENT}(${CURRENT_FMT}/${WINDOW_SIZE_FMT})${RESET}"
LINE="${LINE} ${PINK} ${RESET}${IN_FMT} ${CYAN} ${RESET}${OUT_FMT}"
LINE="${LINE} ${PINK} ${RESET}${COMMENT}${MINS}m${SECS}s${RESET}"

# Rate limits
RL=""
[ -n "$FIVE_H" ] && RL="5h:$(printf '%.0f' "$FIVE_H")%"
[ -n "$WEEK" ] && RL="${RL:+$RL }7d:$(printf '%.0f' "$WEEK")%"
[ -n "$RL" ] && LINE="${LINE} ${COMMENT}|${RESET} ${RL}"

# ── Output ──
echo -e "$LINE"
