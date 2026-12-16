#!/usr/bin/env zsh
# wtgi and wtgc leave AGENTS.md and a Claude SessionStart hook at the top of
# the bare-repo layout, naming the default branch, and never overwrite either.
# Runs in a scratch HOME so the user's worktrunk and git config stay out.

if ! command -v wt >/dev/null; then
    print "FAIL worktrunk (wt) is not installed; install it from https://github.com/max-sixty/worktrunk"
    exit 1
fi
if ! command -v jq >/dev/null; then
    print "FAIL jq is not installed; install it from https://jqlang.org"
    exit 1
fi

repo=${0:A:h:h}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME=$scratch/home XDG_CONFIG_HOME=$scratch/home/.config
unset $(git rev-parse --local-env-vars)
for v in ${(k)parameters[(I)WORKTRUNK_*]}; do unset $v; done
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=trunk
mkdir -p $HOME/.claude/hooks
ln -s $repo/skel/.claude/hooks/bare-rules.sh $HOME/.claude/hooks/
source $repo/lib/common/10-aliases.sh
source $repo/lib/common/40-helpers-git.zsh

fail=0
check() {
    if eval "$2"; then print "ok   $1"; else print "FAIL $1"; fail=1; fi
}
# Runs the SessionStart hook a layout's settings declare, as Claude would there.
hook_output() {
    CLAUDE_PROJECT_DIR=$scratch/$1 sh -c "$(jq -r '.hooks.SessionStart[0].hooks[0].command' $1/.claude/settings.json)"
}

cd $scratch
git init --quiet origin/proj
git -C origin/proj commit --quiet --allow-empty -m init

(wtgi new >/dev/null 2>&1)
check "wtgi names its default branch in AGENTS.md" \
    "grep -q '\`trunk/AGENTS.md\`' new/AGENTS.md"
check "wtgi's hook says when the default branch has no AGENTS.md" \
    '[[ $(hook_output new 2>&1) == *"has no trunk/AGENTS.md." ]]'
mkdir -p new/trunk && printf '%.0sxxxxxxxxxx' {1..1000} >new/trunk/AGENTS.md
check "wtgi's hook points at an AGENTS.md too long to include" \
    '[[ $(hook_output new) == *"Read trunk/AGENTS.md"* && $(hook_output new) != *xxxxxxxxxx* ]]'
print secret >outside && ln -sf $scratch/outside new/trunk/AGENTS.md
check "wtgi's hook does not read an AGENTS.md linked outside the layout" \
    '[[ $(hook_output new) == *"links outside this folder"* && $(hook_output new) != *secret* ]]'
rm new/trunk/AGENTS.md && print 'default rules' >new/trunk/AGENTS.md
check "wtgi's hook names the default branch and prints its AGENTS.md" \
    '[[ $(hook_output new) == *"from trunk/AGENTS.md"*"default rules" ]]'

(wtgc $scratch/origin/proj >/dev/null 2>&1)
check "wtgc names the remote's default branch in AGENTS.md" "grep -q '\`trunk/AGENTS.md\`' proj/AGENTS.md"
mkdir -p proj/trunk && print 'cloned rules' >proj/trunk/AGENTS.md
check "wtgc's hook prints the default branch's AGENTS.md" '[[ $(hook_output proj) == *"cloned rules" ]]'

# A cloned repository chooses its default branch name, and git allows quotes,
# semicolons and braces in one.
hostile="x';touch\${IFS}pwned;'"
git init --quiet --bare hostile/.git
git --git-dir=hostile/.git symbolic-ref HEAD "refs/heads/$hostile"
(cd hostile && wt_bare_pointer "$hostile" 2>/dev/null)
check "a hostile default branch name is printed, not run" \
    '[[ $(hook_output hostile) == *"$hostile, has no"* && ! -e pwned ]]'

mkdir -p kept/.claude && print own >kept/AGENTS.md && print mine >kept/.claude/settings.json
(cd kept && wt_bare_pointer main 2>/dev/null)
check "existing AGENTS.md and Claude settings are left unchanged" \
    '[[ $(<kept/AGENTS.md) == own && $(<kept/.claude/settings.json) == mine ]]'

exit $fail
