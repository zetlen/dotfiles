#!/usr/bin/env bash
# Tests for the rate-limit gauges in the Claude Code statusline.
# starship and date are stubbed, so neither the prompt config nor the clock
# reaches the result.

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

mkdir "$work/bin"
printf '#!/bin/sh\ncat >/dev/null\necho "LINE "\n' >"$work/bin/starship"
printf '#!/bin/sh\necho 1000000\n' >"$work/bin/date"
chmod +x "$work/bin/"*

clock=$'\xef\x80\x97'
calendar=$'\xee\xbc\xb8'
reset=$'\xef\x80\x9e'
fail=0

# check <name> <rate_limits json> <expected line without colours>
check() {
    local got
    got="$(printf '{"rate_limits":%s}' "$2" |
        PATH="$work/bin:$PATH" "$repo/skel/.claude/statusline.sh" |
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

check "5-hour limit shows a clock ahead of the weekly calendar" "{$five,$week}" \
    "LINE $clock 39% $reset 2h1m $calendar 37% $reset 3d3h"
check "plan without a 5-hour limit shows only the weekly one" "{$week}" \
    "LINE $calendar 37% $reset 3d3h"

exit "$fail"
