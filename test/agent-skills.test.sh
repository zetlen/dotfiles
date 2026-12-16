#!/usr/bin/env bash
# Tests for install_shared_agent_skills in lib/agents.sh: linking skills from
# the skulls checkout into ~/.agents/skills and ~/.claude/skills, and pruning
# links to skills the checkout no longer has.

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

# shellcheck source=../lib/common.sh
. "$repo/lib/common.sh"
# shellcheck source=../lib/installing.sh
. "$repo/lib/installing.sh"
# shellcheck source=../lib/agents.sh
. "$repo/lib/agents.sh"

fail=0
pass() { printf 'ok   %s\n' "$1"; }
fail_case() {
    printf 'FAIL %s\n' "$1"
    [ -n "${2:-}" ] && printf '       %s\n' "$2"
    fail=1
}

# A home with a skulls checkout beside .dotfiles holding the skill "kept",
# a link to the removed skill "gone" in each skills folder, a broken link
# that points outside skulls, and a real skill folder.
home="$work/home"
skulls="$home/skulls"
mkdir -p "$skulls/.git" "$skulls/skills/kept" "$home/.dotfiles" "$home/.agents/skills" "$home/.claude/skills/own"
printf -- '---\nname: kept\n---\n' > "$skulls/skills/kept/SKILL.md"
ln -s "$skulls/skills/gone" "$home/.agents/skills/gone"
ln -s "$skulls/skills/gone" "$home/.claude/skills/gone"
ln -s "$work/elsewhere/missing" "$home/.agents/skills/foreign"

output="$(HOME="$home" DOTFILE_PATH="$home/.dotfiles" install_shared_agent_skills 2>&1)"
code=$?

if [ "$code" -eq 0 ]; then
    pass "the step succeeds"
else
    fail_case "the step succeeds" "exit $code: $output"
fi

for dir in .agents/skills .claude/skills; do
    if [ "$(readlink "$home/$dir/kept")" = "$skulls/skills/kept" ]; then
        pass "links the kept skill into ~/$dir"
    else
        fail_case "links the kept skill into ~/$dir" "$output"
    fi
    if [ ! -e "$home/$dir/gone" ] && [ ! -L "$home/$dir/gone" ]; then
        pass "removes the link to the removed skill from ~/$dir"
    else
        fail_case "removes the link to the removed skill from ~/$dir" "$output"
    fi
done

case "$output" in
    *"Removed $home/.agents/skills/gone because $skulls/skills/gone no longer exists"*)
        pass "reports each removed link" ;;
    *) fail_case "reports each removed link" "$output" ;;
esac

if [ -L "$home/.agents/skills/foreign" ]; then
    pass "keeps a broken link that points outside skulls"
else
    fail_case "keeps a broken link that points outside skulls"
fi

if [ -d "$home/.claude/skills/own" ] && [ ! -L "$home/.claude/skills/own" ]; then
    pass "keeps a real skill folder"
else
    fail_case "keeps a real skill folder"
fi

exit "$fail"
