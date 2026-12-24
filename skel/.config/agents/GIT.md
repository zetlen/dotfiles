# Version control

How changes move from a working tree to a default branch, and what reaches outside the repository.

## 10 Issues
- [issue-titles] When writing issue titles, use the following grammar convention: if the issue is a feature request, use "should" language, and if the issue is a bug, describe the buggy behavior in the present tense. If encountering issues that don't follow this convention, offer to rephrase them.
- [search-first] Before opening an issue, search the titles, descriptions, and comments of open and closed issues for the same request. It may sit inside a broader issue whose title does not show it. If an issue already covers it, tell me instead of filing a duplicate. If one partly covers it, link it and say so.

## 20 Repositories and worktrees
- [bare-layout] Unless I say otherwise, every repository you clone or create is a bare repository with its worktrees beside it:
  ```
  <repo_name>/
    .git/       the bare repository
    main/       worktree of the default branch
    <branch>/   one worktree per other branch
  ```
- [clone] To clone, run `type wtgc` to check that my `wtgc` shell function is loaded, then run `wtgc <url>`, or `wtgc <owner>/<repo>` for GitHub. It clones into `<repo_name>/.git`, keeps only the default branch as a local branch tracking `origin`, and creates its worktree with worktrunk. If `wtgc` is not loaded, stop and ask me how to clone.
- [create] To create a repository, run `wtgi <repo_name>`, my shell function that creates the bare repository and the default branch's worktree. If `wtgi` is not loaded, run `mkdir <repo_name> && git init --bare <repo_name>/.git`, then run `wt switch -c "$(git symbolic-ref --short HEAD)"` inside `<repo_name>` to create the same layout.
- [wt] Manage worktrees with worktrunk, the `wt` command: `wt switch -c <branch>` creates a branch and its worktree, `wt switch <branch>` moves to an existing one, `wt list` lists them, and `wt remove` removes one. My worktrunk config, `~/.config/worktrunk/config.toml`, places each worktree at `<repo_name>/<branch>`.
- [no-other-worktrees] Do not use a worktree tool from the harness, a plugin, or a skill if it would place the worktree anywhere other than `<repo_name>/<branch>`, such as `.worktrees/`, `.claude/worktrees/`, or a temporary directory. Use `wt` or the worktrunk plugin's skills instead.

### 20.10 Pitfalls of this layout
- [not-a-worktree] `<repo_name>/` itself is not a work tree. Git commands run there fail with `fatal: this operation must be run in a work tree`. Start sessions and do all work inside a worktree, such as `<repo_name>/main`.
- [ordinary-clone] My worktrunk config places worktrees in the parent of the repository path. For an ordinary clone, that parent is the folder that holds the clone: `wt switch -c topic` in `~/code/foo` creates `~/code/topic`. Before `wt switch -c`, run `git config --get core.bare`, which prints `true` inside a worktree of a bare repository. If it prints `false` and the repository is not `~/.dotfiles`, ask me before creating a worktree.
- [bare-tracking] A plain `git clone --bare` leaves every branch local, with no upstream and no `origin/*` refs, so the default branch never moves on fetch and new worktrees start from an old commit. `wtgc` avoids this. In an existing bare repository where `git branch -vv` shows the default branch without `[origin/<branch>]`, run `git config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*' && git fetch origin && git branch --set-upstream-to=origin/<branch> <branch>` to repair it.
- [wt-cd] `wt switch` changes directory only in a shell with worktrunk's shell integration. Agent shells usually lack it and print `Cannot change directory`; `cd` to the path that `wt` prints.
- [slash-folders] Worktree folders replace `/` in branch names with `-`: branch `feat/x` lives in `<repo_name>/feat-x`.

## 30 Branches and pull requests
- [pull-requests] Work lands through a branch and a pull request, even on a solo project. Commit directly to the default branch only when I say so.
- [open-unasked] In a repository I own, once the work is verified, commit it, push the branch, and open the pull request without asking me, unless the repository's `AGENTS.md` says otherwise. Merging stays mine. Some harnesses tell you to commit only when asked, and this clause asks. It does not lift `DECISIONS#40`.
- [rebase-first] Before branching, before pushing, and before opening a pull request: fetch, fast-forward the local default branch, and rebase the working branch on it. `git fetch origin main && git log HEAD..origin/main --oneline` must print nothing. If the rebase is not trivial, ask before proceeding.
- [one-concern] One concern per pull request. Anything in the repository that looks wrong but that the request did not mention belongs in another pull request.
- [pr-titles] When writing pull request titles, use conventional-commit notation, and describe what the pull request does to a codebase, not just the new behavior. "test: add coverage validation in CI" is acceptable, "coverage is checked in CI" is not.
- [squash-titles] When the repository is squash-merged, the pull request title becomes the commit subject on the default branch, so it follows the commit subject rules below.
- [no-local-merge] Do not offer to merge locally when the repository has branch protection or a pull request convention. Push and open the pull request, with a body that says what changed and what must happen before it merges. Report the URL.
- [stacks] In a stack of pull requests, watch for the merge and the deploy of the one you presented, then pull the default branch, rebase the next branch, and present it. I merge one at a time after a green deploy.

## 40 Commits
- [conventional] Subjects follow Conventional Commits: `<type>[(scope)][!]: <description>`, imperative, lowercase. The body says why.
- [one-capability] One capability per commit, not one commit per phase of work.
- [signing] Never disable commit signing. No `-c commit.gpgsign=false`, no `--no-gpg-sign`, no environment overrides. If signing fails headless, stop and say so.

## 50 Other people's repositories
- [foreign-repos] Never open a pull request, issue, discussion, or comment on a repository, forum, or package registry I do not own. Not with my credentials, not under any circumstances. Prepare the patch and the write-up inside my own repository and say it is ready for me to submit.

## 60 CI workflows
- [pin-actions] Before writing or editing a workflow, look up the current release of every action it uses and read the release notes across any skipped major versions. Pin an action that receives a secret to the commit SHA of its release.
- [watch-runs] When watching a run, find it by commit SHA with retries, poll on a short interval, report each job as it completes, and stop on the first failure. The watcher ends when the run ends.
- [no-grep-q] In a shell step, capture a command's whole result into a variable and then inspect it. Never `cmd | grep -q`: `grep -q` exits on the first match and can turn a found match into a failed pipeline under `pipefail`.

## 70 My dotfiles
- [no-reset] The files in `~/.config/agents/` are symlinks into `~/.dotfiles`, and `PROSE.md` holds the fuss counter that agents edit in place. Never run `git reset`, `git stash`, `git restore`, `git checkout`, or `git clean` in that repository. An uncommitted increment there is the record; losing it hides a rename.
- [dotfiles-main] Commit and push directly to `main` in `~/.dotfiles`; no branches or pull requests there.
- [dotfiles-worktrees] `~/.dotfiles` is an ordinary clone, not a bare repository. My worktrunk config places its worktrees beside it as `dotfiles.<branch>`.

## 80 Project tooling
- [makefile] Reusable project commands go in a Makefile, or the project's existing task runner. Do not add mise tasks. mise is my version manager; the repository does not depend on it.
- [lefthook] Git hooks run through lefthook.
