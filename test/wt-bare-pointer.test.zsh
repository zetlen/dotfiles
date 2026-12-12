#!/usr/bin/env zsh
# wtgi and wtgc leave AGENTS.md and a CLAUDE.md symlink at the top of the
# bare-repo layout, naming the default branch, and never overwrite either file.
# Runs in a scratch HOME so the user's worktrunk and git config stay out.

if ! command -v wt >/dev/null; then
    print "FAIL worktrunk (wt) is not installed; install it from https://github.com/max-sixty/worktrunk"
    exit 1
fi

repo=${0:A:h:h}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME=$scratch/home XDG_CONFIG_HOME=$scratch/home/.config
unset GIT_DIR GIT_WORK_TREE
for v in ${(k)parameters[(I)WORKTRUNK_*]}; do unset $v; done
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=trunk
mkdir -p $HOME
source $repo/lib/common/10-aliases.sh
source $repo/lib/common/40-helpers-git.zsh

fail=0
check() {
    if eval "$2"; then print "ok   $1"; else print "FAIL $1"; fail=1; fi
}

cd $scratch
git init --quiet origin/proj
git -C origin/proj commit --quiet --allow-empty -m init

(wtgi new >/dev/null 2>&1)
check "wtgi names its default branch in AGENTS.md" \
    "grep -q '\`trunk/AGENTS.md\`' new/AGENTS.md"
check "wtgi links CLAUDE.md to AGENTS.md" '[[ $(readlink new/CLAUDE.md) == AGENTS.md ]]'

(wtgc $scratch/origin/proj >/dev/null 2>&1)
check "wtgc names the remote's default branch in AGENTS.md" "grep -q '\`trunk/AGENTS.md\`' proj/AGENTS.md"
check "wtgc links CLAUDE.md to AGENTS.md" '[[ $(readlink proj/CLAUDE.md) == AGENTS.md ]]'

mkdir kept && print own >kept/AGENTS.md && print mine >kept/CLAUDE.md
(cd kept && wt_bare_pointer main 2>/dev/null)
check "existing AGENTS.md and CLAUDE.md are left unchanged" \
    '[[ $(<kept/AGENTS.md) == own && $(<kept/CLAUDE.md) == mine && ! -L kept/CLAUDE.md ]]'

exit $fail
