#!/usr/bin/env bash
# Tests for the rate-limit gauges and vim mode in the Claude Code statusline.
# starship and date are stubbed, so neither the prompt config nor the clock
# reaches the result.

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

mkdir "$work/bin"
printf '#!/bin/sh\ncat >/dev/null\necho "${STARSHIP_LINE:-LINE }"\n' >"$work/bin/starship"
printf '#!/bin/sh\necho 1000000\n' >"$work/bin/date"
chmod +x "$work/bin/"*

clock=$'\xef\x80\x97'
calendar=$'\xee\xbc\xb8'
reset=$'\xef\x80\x9e'
fail=0

# check <name> <payload json> <expected line without colours>
check() {
    local got
    got="$(printf '%s' "$2" |
        XDG_RUNTIME_DIR="$work" PATH="$work/bin:$PATH" "$repo/skel/.claude/statusline.sh" |
        sed $'s/\033\\[[0-9;]*m//g')"
    if [ "$got" = "$3" ]; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s\n       want: %s\n       got:  %s\n' "$1" "$3" "$got"
        fail=1
    fi
}

five='"five_hour":{"used_percentage":39,"resets_at":1007260}'
week='"seven_day":{"used_percentage":37,"resets_at":1270000}'

check "5-hour limit shows a clock ahead of the weekly calendar" "{\"rate_limits\":{$five,$week}}" \
    "LINE $clock 39% $reset 2h1m $calendar 37% $reset 3d3h"
check "plan without a 5-hour limit shows only the weekly one" "{\"rate_limits\":{$week}}" \
    "LINE $calendar 37% $reset 3d3h"

# session <vim mode> <cwd>
session() {
    printf '{"session_id":"s","cwd":"%s","vim":{"mode":"%s"}}' "$2" "$1"
}

export STARSHIP_LINE='first '
check "first update shows the mode and the prompt" "$(session NORMAL /a)" "n | first "
STARSHIP_LINE='second '
check "mode change shows the new mode with the previous prompt" "$(session INSERT /a)" "i | first "
check "update without a mode change refreshes the prompt" "$(session INSERT /a)" "i | second "
STARSHIP_LINE='third '
check "mode change in a different directory refreshes the prompt" "$(session NORMAL /b)" "n | third "

exit "$fail"
