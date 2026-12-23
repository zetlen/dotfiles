#!/usr/bin/env bash
# Tests for agent-mv against a made-up home directory. lsof and codex are
# stubbed, so no running agent on this machine reaches the result.

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
for cmd in jq perl sqlite3 zstd; do
    command -v "$cmd" >/dev/null || { echo "install $cmd to run this test"; exit 1; }
done
work="$(cd "$(mktemp -d)" && pwd -P)" || exit 1
trap 'rm -rf "$work"' EXIT
unset CLAUDE_CONFIG_DIR CODEX_HOME PI_CODING_AGENT_DIR XDG_STATE_HOME
export HOME="$work/home" TMPDIR="$work/tmp" PATH="$work/bin:$PATH"
fail=0

is() { # is <name> <got> <want>
    if [ "$2" = "$3" ]; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s\n       want: %s\n       got:  %s\n' "$1" "$3" "$2"
        fail=1
    fi
}
exists() { if [ -e "$2" ]; then is "$1" yes yes; else is "$1" "missing $2" yes; fi; }

mkdir -p "$work/bin" "$TMPDIR" "$HOME" "$work/disk/repos/app/sub" "$work/disk/repos/app-two"
printf '#!/bin/sh\nprintf "%%s" "$LSOF_OUT"\n' >"$work/bin/lsof"
printf '#!/bin/sh\n' >"$work/bin/codex"
chmod +x "$work/bin/"*
ln -s "$work/disk/repos" "$HOME/repos"

R=$work/disk/repos
old=$R/app
new=$R/renamed-application
slug() { printf '%s' "$1" | sed 's/[^a-zA-Z0-9]/-/g'; }
omp_name() { printf -- '--%s--' "$(printf '%s' "${1#/}" | tr / -)"; }

# Claude Code. $R/app/two and $R/app-two share one folder name.
P=$HOME/.claude/projects
mkdir -p "$P/$(slug "$old")/memory" "$P/$(slug "$old")/s1" "$P/$(slug "$old/sub")" "$P/$(slug "$old/two")" "$P/$(slug "$new")/memory"
echo '# mem' >"$P/$(slug "$old")/memory/topic.md"
echo 'old index' >"$P/$(slug "$old")/memory/MEMORY.md"
echo 'new index' >"$P/$(slug "$new")/memory/MEMORY.md"
echo x >"$P/$(slug "$old")/s1/out"
printf '%s\n' "{\"cwd\":\"$old\",\"text\":\"in $old and \\\"cwd\\\":\\\"$old\\\"\"}" "{\"cwd\":\"$old-other\"}" >"$P/$(slug "$old")/s1.jsonl"
touch -t 202601020304 "$P/$(slug "$old")/s1.jsonl"
echo "{\"cwd\":\"$old/sub\"}" >"$P/$(slug "$old/sub")/s2.jsonl"
echo "{\"cwd\":\"$old/two\"}" >"$P/$(slug "$old/two")/inside.jsonl"
echo "{\"cwd\":\"$R/app-two\"}" >"$P/$(slug "$old/two")/outside.jsonl"
echo "{\"display\":\"hi\",\"project\":\"$HOME/repos/app\"}" >"$HOME/.claude/history.jsonl"
jq -n --arg o "$old" --arg r "$R" --arg n "$new" '{projects: {($o): {a: 1, b: 1}, ($o + "/sub"): {c: 1},
    ($r + "/app-two"): {d: 1}, ($n): {b: 2}}, githubRepoPaths: {"me/app": [$o, $n, $r]}, big: 12345678901234567}' >"$HOME/.claude.json"

ln -s -- "$(slug "$old")" "$P/$(slug "$old/tree")"
ln -s "../$(slug "$old")/memory" "$P/$(slug "$old/sub")/memory"
jq '.projects[$t] = {e: 1}' --arg t "$old/tree" "$HOME/.claude.json" >"$work/json" && mv "$work/json" "$HOME/.claude.json"

mkdir "$P/$(slug "$old.topic")"
echo "{\"cwd\":\"$old.topic/lib\"}" >"$P/$(slug "$old.topic")/s3.jsonl"
jq '.projects[$t] = {f: 1}' --arg t "$old.topic" "$HOME/.claude.json" >"$work/json" && mv "$work/json" "$HOME/.claude.json"

# Codex: one plain and one compressed rollout, with an index into the plain one
X=$HOME/.codex
id1=01a00000-0000-7000-8000-000000000001
id2=01a00000-0000-7000-8000-000000000002
mkdir -p "$X/sessions" "$X/sqlite"
r1=$X/sessions/rollout-2026-01-01T00-00-00-$id1.jsonl
r2=$X/sessions/rollout-2026-01-01T00-00-00-$id2.jsonl
printf '%s\n' "{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"$old\",\"runtime_workspace_roots\":[\"$HOME/repos/app\"]}}" \
    '{"type":"event_msg","n":1}' "{\"type\":\"turn_context\",\"payload\":{\"cwd\":\"$old/sub\"}}" '{"type":"event_msg","n":2}' | tee "$r1" >"$r2"
at() { grep -b "$1" "$r1" | cut -d: -f1; }
end1=$(at '"n":2')
size1=$(($(wc -c <"$r1")))
zstd -q --rm "$r2"
sqlite3 "$X/thread_history_1.sqlite" "
    CREATE TABLE thread_turns(thread_id, rollout_byte_offset INTEGER, rollout_end_byte_offset INTEGER);
    CREATE TABLE thread_history_projection_state(thread_id, next_rollout_byte_offset INTEGER, items_revision_byte_offset INTEGER);
    INSERT INTO thread_turns VALUES ('$id1', 0, $end1), ('other', 0, 7);
    INSERT INTO thread_history_projection_state VALUES ('$id1', $size1, NULL);"
sqlite3 "$X/state_5.sqlite" "
    CREATE TABLE threads(id, cwd, sandbox_policy); CREATE TABLE project_roots(path);
    CREATE TABLE thread_attachments(identity_key, payload);
    INSERT INTO threads VALUES ('1', '$old', '{\"path\":\"$old/.git\"}'), ('2', '$R/app-two', '{}'), ('3', '$old.topic', '{\"path\":\"$old.topic\"}');
    INSERT INTO project_roots VALUES ('$old/sub');"
printf '[projects."%s"]\ntrust_level = "trusted"\n[projects."%s"]\ntrust_level = "no"\n' "$old/sub" "$R/app-two" >"$X/config.toml"

# oh-my-pi
O=$HOME/.omp/agent
S=$O/sessions
from=$S/$(omp_name "$old")
to=$S/$(omp_name "$new")
mkdir -p "$from/t1" "$O/memories/$(omp_name "$old/sub")" "$O/terminal-sessions"
printf '%s\n' '{"type":"title"}' "{\"type\":\"session\",\"cwd\":\"$HOME/repos/app\"}" >"$from/t1.jsonl"
echo "{\"type\":\"session\",\"cwd\":\"$old\"}" >"$from/t1/child.jsonl"
echo note >"$O/memories/$(omp_name "$old/sub")/MEMORY.md"
printf '%s\n' "$old" "$from/t1.jsonl" 'cwdstat 1 2' >"$O/terminal-sessions/tty1"
sqlite3 "$O/agent.db" "CREATE TABLE threads(rollout_path, cwd); CREATE TABLE jobs(kind, job_key, PRIMARY KEY(kind, job_key));
    INSERT INTO threads VALUES ('$from/t1.jsonl', '$old/sub'); INSERT INTO jobs VALUES ('m', 'global:$old'), ('m', 'global:$old-other');"
sqlite3 "$O/../stats.db" "CREATE TABLE messages(session_file, folder); CREATE TABLE message_rollup(folder);
    CREATE TABLE file_offsets(session_file, parser_state); CREATE TABLE spotlight_sessions(session_file, folder, cwd);
    INSERT INTO messages VALUES ('$from/t1/child.jsonl', '$(basename "$from")');
    INSERT INTO message_rollup VALUES ('$(basename "$from")');"

# A repository with a worktree inside it, one named after it beside it, and one
# with a name of its own
git() { command git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
{
    git init -q "$old" && git -C "$old" commit -q --allow-empty -m one
    git -C "$old" worktree add -q -b in "$old/tree" && git -C "$old" worktree add -q -b out "$R/beside" &&
        git -C "$old" worktree add -q -b topic "$old.topic"
} || { echo 'could not make the test repository'; exit 1; }

fingerprint() { (cd "$HOME" && find . -type f ! -name '*-shm' ! -name '*-wal' -exec cksum {} + | sort); }
before=$(fingerprint)
LSOF_OUT=$'p42\nn'"$old/sub"$'\n' "$repo/skel/bin/agent-mv" "$old" "$new" >/dev/null 2>&1
is "refuses to run while an agent is in the directory" "$?" 1
"$repo/skel/bin/agent-mv" "$old" "$old/inner" >/dev/null 2>&1
is "refuses a destination inside the source" "$?" 1
"$repo/skel/bin/agent-mv" -n "$old" "$new" >"$work/dry" 2>&1
is "dry run succeeds" "$?" 0
mkdir "$new"
"$repo/skel/bin/agent-mv" "$old" "$new" >/dev/null 2>&1
is "refuses when both directories exist" "$?" 1
rmdir "$new"
"$repo/skel/bin/agent-mv" "$R/typo" "$new" >/dev/null 2>&1
is "refuses when neither directory exists" "$?" 1
exists "refusals and the dry run leave the directory in place" "$old/sub"
is "refusals and the dry run change nothing" "$(fingerprint)" "$before"

"$repo/skel/bin/agent-mv" "$old" "$new" >"$work/out" 2>&1
is "run succeeds" "$?" 0
is "each step reports that it is done" "$(grep ' done\.$' "$work/out")" \
    "$(printf '%s done.\n' Directory 'Claude Code' Codex oh-my-pi)"
is "the dry run does not claim that anything is done" "$(grep -c ' done\.$' "$work/dry")" 0
exists "the directory moves" "$new/sub"
exists "a worktree named after the repository moves with it" "$new.topic/.git"
for tree in "$new" "$new/tree" "$new.topic" "$R/beside"; do
    is "git worktree ${tree#"$R/"} lists every worktree at its place" \
        "$(git -C "$tree" worktree list --porcelain 2>&1 | sed -n 's/^worktree //p' | sort)" "$(printf '%s\n' "$R/beside" "$new" "$new.topic" "$new/tree" | sort)"
done

N=$P/$(slug "$new")
want="{\"cwd\":\"$new\",\"text\":\"in $old and \\\"cwd\\\":\\\"$old\\\"\"}"$'\n'"{\"cwd\":\"$old-other\"}"
is "Claude transcript names the new directory, and its text and siblings do not change" "$(cat "$N/s1.jsonl")" "$want"
is "Claude transcript keeps its modification time" "$(perl -e 'print((stat shift)[9])' "$N/s1.jsonl")" \
    "$(perl -MTime::Local -e 'print timelocal(0, 4, 3, 2, 0, 2026)')"
exists "Claude session files move with the transcript" "$N/s1/out"
exists "Claude memory merges into an existing folder" "$N/memory/topic.md"
is "Claude memory at the destination is not overwritten" "$(cat "$N/memory/MEMORY.md")" "new index"
is "Claude memory that conflicts is kept" "$(cat "$P/$(slug "$old")/memory/MEMORY.md")" "old index"
is "Claude sessions of the moved worktree move" "$(cat "$P/$(slug "$new.topic")/s3.jsonl")" "{\"cwd\":\"$new.topic/lib\"}"
exists "Claude subdirectory moves" "$P/$(slug "$new/sub")/s2.jsonl"
exists "Claude folder that links to another worktree's folder still resolves" "$P/$(slug "$new/tree")/s1.jsonl"
exists "Claude memory folder that links to another worktree's still resolves" "$P/$(slug "$new/sub")/memory/topic.md"
exists "Claude session in a shared folder moves" "$P/$(slug "$new/two")/inside.jsonl"
exists "Claude session of the other directory stays" "$P/$(slug "$R/app-two")/outside.jsonl"
is "Claude history follows a symlinked spelling" "$(jq -r .project "$HOME/.claude/history.jsonl")" "$new"
is "Claude project settings move and merge" "$(jq -cS .projects "$HOME/.claude.json")" \
    "$(jq -ncS --arg r "$R" --arg n "$new" '{($r + "/app-two"): {d: 1}, ($n): {a: 1, b: 2}, ($n + "/sub"): {c: 1}, ($n + "/tree"): {e: 1}, ($n + ".topic"): {f: 1}}')"
is "Claude repository paths move without duplicates" "$(jq -c '.githubRepoPaths[]' "$HOME/.claude.json")" "[\"$new\",\"$R\"]"

is "Codex rollout names the new directory" "$(head -1 "$r1" | jq -c .payload)" "{\"cwd\":\"$new\",\"runtime_workspace_roots\":[\"$new\"]}"
is "Codex compressed rollout is rewritten the same way" "$(zstd -dcq "$r2.zst")" "$(cat "$r1")"
is "Codex index points at the same lines" \
    "$(sqlite3 "$X/thread_history_1.sqlite" 'SELECT * FROM thread_turns; SELECT * FROM thread_history_projection_state')" \
    "$(printf '%s\n' "$id1|0|$(at '"n":2')" 'other|0|7' "$id1|$(($(wc -c <"$r1")))|")"
is "Codex threads move" "$(sqlite3 "$X/state_5.sqlite" 'SELECT * FROM threads; SELECT * FROM project_roots')" \
    "$(printf '%s\n' "1|$new|{\"path\":\"$new/.git\"}" "2|$R/app-two|{}" "3|$new.topic|{\"path\":\"$new.topic\"}" "$new/sub")"
is "Codex trust settings move" "$(grep '^\[' "$X/config.toml")" "$(printf '[projects."%s"]\n' "$new/sub" "$R/app-two")"

is "omp session header names the new directory" "$(sed -n 2p "$to/t1.jsonl")" "{\"type\":\"session\",\"cwd\":\"$new\"}"
exists "omp nested session moves" "$to/t1/child.jsonl"
exists "omp memory moves" "$O/memories/$(omp_name "$new/sub")/MEMORY.md"
is "omp terminal resumes the moved session" "$(cat "$O/terminal-sessions/tty1")" "$(printf '%s\n' "$new" "$to/t1.jsonl" 'cwdstat 1 2')"
is "omp databases move" "$(sqlite3 "$O/agent.db" 'SELECT * FROM threads; SELECT job_key FROM jobs ORDER BY 1')" \
    "$(printf '%s\n' "$to/t1.jsonl|$new/sub" "global:$old-other" "global:$new")"
is "omp statistics move" "$(sqlite3 "$O/../stats.db" 'SELECT * FROM messages; SELECT * FROM message_rollup')" \
    "$(printf '%s\n' "$to/t1/child.jsonl|$(basename "$to")" "$(basename "$to")")"

after=$(fingerprint)
"$repo/skel/bin/agent-mv" "$old" "$new" >/dev/null 2>&1
is "running again after the directory has moved changes nothing" "$(fingerprint)" "$after"

[ "$fail" = 0 ] || { echo '--- output of the run'; cat "$work/out"; }
exit "$fail"
