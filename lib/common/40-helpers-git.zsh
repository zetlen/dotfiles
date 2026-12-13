git_worktree_swap() {
    local _left_branch="$(git branch --show-current)"
    local _left_dir="$(pwd)"
    local _right_branch="$1"
    local _right_dir="$(git_worktree_get_dir "$_right_branch")"
    [[ $? -eq 0 ]] || return 1
    echo "Detaching HEAD of $_left_dir" >&2
    git checkout --detach
    [[ $? -eq 0 ]] || return 1
    cd "$_right_dir"
    echo "Swapping $_left_branch into $_right_dir" >&2
    git checkout "$_left_branch"
    echo "Completing checkout of $_right_branch into $_left_dir" >&2
    cd "$_left_dir"
    git checkout "$_right_branch"
}

git_worktree_get_dir() {
    local _desired_branch="$1"
    local _found="$(git worktree list --porcelain | grep -B 2 "branch refs/heads/${_desired_branch}" | grep "worktree" | cut -d' ' -f2)"
    if [ -d "$_found" ]; then
        echo "$_found"
    else
        echo "Worktree directory for '$_desired_branch' not found." >&2
        return 1
    fi
}

# Clone into the bare-repo layout that the worktrunk config expects: the bare
# repo lives at <name>/.git and worktrees sit beside it as <name>/<branch>.
# Arguments go to `git clone --bare`; the repository URL must come last. A bare
# `owner/repo` that is not a local path is cloned from GitHub with `gh`.
wtgc() {
    if i_dont_have wt; then
        echo "wtgc: worktrunk (wt) is not installed; see https://github.com/max-sixty/worktrunk" >&2
        return 1
    fi
    local _url="${@[-1]}"
    local _name="${${${_url%/}%.git}%/}"
    _name="${${_name##*/}##*:}"
    if [[ -z "$_name" || -e "$_name" ]]; then
        echo "wtgc: cannot clone into '$_name'" >&2
        return 1
    fi
    local -a _clone=(git clone --bare "$@" "$_name/.git")
    if [[ "$_url" =~ '^[^/:.][^/:]*/[^/:]+$' && ! -e "$_url" ]]; then
        if i_dont_have gh; then
            echo "wtgc: '$_url' looks like a GitHub repo, but gh is not installed" >&2
            return 1
        fi
        _clone=(gh repo clone "$_url" "$_name/.git" -- --bare "${@[1,-2]}")
    fi
    mkdir "$_name" || return 1
    if ! "${_clone[@]}"; then
        rmdir "$_name" 2>/dev/null
        return 1
    fi
    cd "$_name" &&
        git config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*' &&
        git fetch origin &&
        git remote set-head origin --auto || return 1
    local _default="$(git rev-parse --abbrev-ref origin/HEAD)"
    _default="${_default#origin/}"
    # `git clone --bare` copies every remote branch to a local branch with no
    # upstream. Those local branches never move on fetch, so new worktrees would
    # branch from a stale default. Keep only the default, tracking origin.
    local _branch
    for _branch in ${(f)"$(git for-each-ref --format='%(refname:short)' refs/heads)"}; do
        [[ "$_branch" == "$_default" ]] || git branch --quiet -D "$_branch"
    done
    git branch --quiet --set-upstream-to="origin/$_default" "$_default" &&
        wt_bare_pointer "$_default" &&
        wt switch "$_default"
}

# Write AGENTS.md and .claude/settings.json into the current folder, the top
# of a bare-repo layout. Agents started here find no project instructions,
# because those are tracked inside each worktree. AGENTS.md points other
# harnesses at the default branch's rules. Claude gets a SessionStart hook
# that prints those rules instead, because a CLAUDE.md here would also load
# in every worktree session below it, and project settings do not. Claude
# Code cuts hook output past 10,000 characters to a preview, so a longer
# AGENTS.md gets a pointer instead. An existing file is left alone. $1 is the
# default branch.
wt_bare_pointer() {
    local _default="$1"
    if [[ -e AGENTS.md || -L AGENTS.md ]]; then
        echo "wt_bare_pointer: $PWD/AGENTS.md exists; left unchanged" >&2
    else
        cat >AGENTS.md <<EOF || return 1
# Bare repository layout

This folder is not a working tree. It holds \`.git/\` (a bare repository) and one folder per worktree. \`$_default/\` is the default branch.

- If your working directory is this folder (not one of the worktree folders under it), read \`$_default/AGENTS.md\` before starting work. Paths in that file are relative to \`$_default/\`.
- Make changes in a worktree. To create one, run \`wt switch -c <branch>\`. Do not edit \`$_default/\` directly.
EOF
    fi
    if [[ -e .claude/settings.json || -L .claude/settings.json ]]; then
        echo "wt_bare_pointer: $PWD/.claude/settings.json exists; left unchanged" >&2
    else
        mkdir -p .claude && cat >.claude/settings.json <<EOF
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|clear|compact",
        "hooks": [
          {
            "type": "command",
            "command": "f=\"\$CLAUDE_PROJECT_DIR/$_default/AGENTS.md\"; echo 'This folder holds a bare repository and one folder per worktree. Make changes in a worktree, created with wt switch -c <branch>.'; if [ ! -f \"\$f\" ]; then echo 'The default branch, $_default/, has no AGENTS.md.'; elif [ \$(wc -c <\"\$f\") -gt 9500 ]; then echo 'Read $_default/AGENTS.md, the rules of the default branch, before starting work. Paths in it are relative to $_default/.'; else echo 'These are the rules from $_default/AGENTS.md, the default branch; their paths are relative to $_default/.'; echo; cat \"\$f\"; fi"
          }
        ]
      }
    ]
  }
}
EOF
    fi
}

# Create a new repository in the same layout as wtgc: a bare repo at <name>/.git
# and the default branch's worktree at <name>/<branch>.
wtgi() {
    if i_dont_have wt; then
        echo "wtgi: worktrunk (wt) is not installed; see https://github.com/max-sixty/worktrunk" >&2
        return 1
    fi
    local _name="$1"
    if [[ -z "$_name" || -e "$_name" ]]; then
        echo "usage: wtgi <new-directory>" >&2
        return 1
    fi
    mkdir "$_name" &&
        git init --quiet --bare "$_name/.git" &&
        cd "$_name" &&
        wt_bare_pointer "$(git symbolic-ref --short HEAD)" &&
        wt switch -c "$(git symbolic-ref --short HEAD)"
}

git_worktree_cd() {
    git_worktree_get_dir "$1" && pushd "$(git_worktree_get_dir "$1")"
}

# The below is to make the worktree functions above tab complete with branches.

_git_branch_complete() {
    local -a branches
    branches=(${(f)"$(git branch --format='%(refname:short)' 2>/dev/null)"})
    _describe 'branches' branches
}
# This file is sourced before compinit runs, and compinit must only run once
# (after all fpath changes) or the zcompdump cache rebuilds on every startup.
# skel/.zshrc calls this after its compinit; the guard covers any other entry
# point where the completion system never comes up.
__git_worktree_register_completions() {
    (( $+functions[compdef] )) || return 0
    compdef _git_branch_complete git_worktree_get_dir git_worktree_cd git_worktree_swap
}
