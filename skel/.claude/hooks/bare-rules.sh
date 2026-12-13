#!/bin/sh
# SessionStart hook that wt_bare_pointer installs at the top of a bare-repo
# layout. A session started there loads no project instructions, so this
# prints the default branch's AGENTS.md. The branch name comes from the
# repository, which may be someone else's, so it is only ever data here, and
# an AGENTS.md that links outside the layout is not read. Claude Code cuts
# hook output past 10,000 characters to a preview, so a longer file gets a
# pointer instead.

top=$(realpath "$CLAUDE_PROJECT_DIR") || {
    echo "bare-rules: cannot resolve CLAUDE_PROJECT_DIR ($CLAUDE_PROJECT_DIR)" >&2
    exit 1
}
branch=$(git --git-dir="$top/.git" symbolic-ref --short HEAD) || {
    echo "bare-rules: $top/.git has no default branch" >&2
    exit 1
}
# worktrunk names worktree folders after the branch, with / and \ as -.
dir=$(printf '%s' "$branch" | tr '/\\' '--')
file="$top/$dir/AGENTS.md"
real=$(realpath "$file" 2>/dev/null)

echo 'This folder holds a bare repository and one folder per worktree. Make changes in a worktree, created with wt switch -c <branch>.'
if [ ! -f "$file" ]; then
    printf 'The default branch, %s, has no %s/AGENTS.md.\n' "$branch" "$dir"
    exit 0
fi
case $real in
"$top"/*) ;;
*)
    printf '%s/AGENTS.md links outside this folder, so it is not included.\n' "$dir"
    exit 0
    ;;
esac
if [ "$(wc -c <"$file")" -gt 9500 ]; then
    printf 'Read %s/AGENTS.md, the rules of the default branch, before starting work. Paths in it are relative to %s/.\n' "$dir" "$dir"
else
    printf 'These are the rules from %s/AGENTS.md, the default branch; their paths are relative to %s/.\n\n' "$dir" "$dir"
    cat "$file"
fi
