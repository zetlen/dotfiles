#!/usr/bin/env bash
# Unit tests for Antigravity configuration: settings fragments, settings merge,
# shared skills manifest, plugin setup, and the CLI statusline script.

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

# A git hook exports the committing repository's index and directory. The
# scratch repositories below must never read or write them.
unset $(git rev-parse --local-env-vars)

# Avoid mise shim tty trust prompts when tests override HOME.
strip_mise_shims() {
    local out="" dir
    local -a dirs
    local IFS=':'
    read -ra dirs <<<"$PATH"
    for dir in "${dirs[@]}"; do
        [ -n "$dir" ] || continue
        case "$dir" in
            */mise/shims) continue ;;
        esac
        out="${out:+${out}:}${dir}"
    done
    printf '%s' "$out"
}
no_shims_path="$(strip_mise_shims)"
if PATH="$no_shims_path" command -v jq >/dev/null 2>&1; then
    PATH="$no_shims_path"
    export PATH
fi
export MISE_TRUSTED_CONFIG_PATHS="${HOME}${MISE_TRUSTED_CONFIG_PATHS:+:${MISE_TRUSTED_CONFIG_PATHS}}"

if ! command -v jq >/dev/null 2>&1; then
    printf 'FAIL jq is required on PATH to run test/antigravity.test.sh\n' >&2
    exit 1
fi

DOTFILE_PATH="$repo"
export DOTFILE_PATH
# shellcheck source=../lib/common.sh
. "$repo/lib/common.sh"
# shellcheck source=../lib/installing.sh
. "$repo/lib/installing.sh"
# shellcheck source=../lib/agents.sh
. "$repo/lib/agents.sh"

fail=0

pass() {
    printf 'ok   %s\n' "$1"
}

fail_case() {
    printf 'FAIL %s\n' "$1"
    [ -n "${2:-}" ] && printf '       %s\n' "$2"
    fail=1
}

strip_ansi() {
    sed $'s/\x1b\\[[0-9;]*[a-zA-Z]//g'
}

file_mode() {
    if stat -f '%Lp' "$1" >/dev/null 2>&1; then
        stat -f '%Lp' "$1"
    else
        stat -c '%a' "$1"
    fi
}

# ─── Fragment validation ─────────────────────────────────────────────────────
for frag in "$repo"/lib/antigravity/settings/*.json; do
    if [ "$(jq -r 'type' "$frag" 2>/dev/null)" = "object" ]; then
        pass "fragment $(basename "$frag") is a valid JSON object"
    else
        fail_case "fragment $(basename "$frag") is valid JSON" "got invalid JSON"
    fi
done

for frag in "$repo"/lib/antigravity/settings/tool.*.json; do
    [ -e "$frag" ] || continue
    tool="$(basename "$frag")"
    tool="${tool#tool.}"
    tool="${tool%.json}"
    if [ -n "$tool" ] && [ "$tool" = "${tool%%.*}" ]; then
        pass "$(basename "$frag") gates on command $tool"
    else
        fail_case "$(basename "$frag") gates on command" "unusable command name ($tool)"
    fi
done

# ─── Settings merge ──────────────────────────────────────────────────────────
test_settings_fresh_host() {
    local home="$work/home-settings-fresh"
    local live="$home/.gemini/antigravity-cli/settings.json"
    mkdir -p "$home"
    local stub="$work/stub-signed-out" log="$work/agy-signed-out.log" setup
    make_agy_stub "$stub" "$log" '[]' 1
    if ! setup="$(cd "$home" && ln -s "$repo" .dotfiles &&
        HOME="$home" PATH="$stub:$PATH" __DOTFILES_PROFILE_LOADED=1 \
        "$repo/install_dotfiles.sh" --antigravity 2>&1)" || [ -e "$log" ]; then
        fail_case "configuration succeeds without contacting agy" "$setup"
        return
    fi
    if ! cmp -s "$repo/skel/AGENTS.md" "$home/.gemini/AGENTS.md"; then
        fail_case "fresh setup installs readable shared instructions" "$setup"
        return
    fi
    local got expected
    got="$(jq -c '{editorMode, vimInsertFirst, agentMode, enableTerminalSandbox, sl: .statusLine.command, ask: .permissions.ask}' "$live")"
    expected='{"editorMode":"default","vimInsertFirst":false,"agentMode":"auto","enableTerminalSandbox":true,"sl":"~/.gemini/antigravity-cli/statusline.sh","ask":["command(aws)","mcp(aws-mcp/*)"]}'
    if [ "$got" != "$expected" ]; then
        fail_case "settings merge seeds a fresh host" "want $expected, got $got"
        return
    fi
    local mode
    mode="$(file_mode "$live")"
    if [ "$mode" != "600" ]; then
        fail_case "settings merge sets 0600 permissions" "got mode $mode"
        return
    fi
    local command rendered
    command="$(jq -r '.statusLine.command' "$live")"
    if ! rendered="$(HOME="$home" sh -c "$command" <<<'{"model":{"display_name":"Test model"}}')" ||
        [[ "$(printf '%s' "$rendered" | strip_ansi)" != *"Test model"* ]]; then
        fail_case "fresh setup runs the configured statusline" "got: $rendered"
        return
    fi
    pass "fresh setup installs shared instructions and a working statusline"
}

test_settings_reject_unusable_statusline() {
    local home="$work/home-unusable-statusline" setup
    local live="$home/.gemini/antigravity-cli/settings.json"
    mkdir -p "${live%/*}"
    printf '%s\n' '{}' >"$live"
    touch "${live%/*}/statusline.sh"
    if setup="$(HOME="$home" install_antigravity 2>&1)" ||
        [[ "$setup" != *'statusline.sh is not an executable file'* ]] ||
        [ "$(<"$live")" != '{}' ]; then
        fail_case "setup cannot enable a non-executable statusline" "$setup"
    else
        pass "setup cannot enable a non-executable statusline"
    fi
}

test_settings_preserves_unmanaged_and_backs_up() {
    local home="$work/home-settings-merge"
    local live="$home/.gemini/antigravity-cli/settings.json"
    mkdir -p "${live%/*}"
    cat >"$live" <<'EOF'
{
  "model": "Gemini 4 Argon (High)",
  "trustedWorkspaces": ["/tmp/proj"],
  "editorMode": "vim",
  "permissions": {
    "allow": ["command(git)"],
    "ask": ["command(git push)", "command(aws)"]
  }
}
EOF
    if ! HOME="$home" install_antigravity_settings >/dev/null 2>&1; then
        fail_case "settings merge preserves unmanaged keys" "install_antigravity_settings failed"
        return
    fi
    if [ ! -s "${live}.bak" ] || [ "$(jq -r '.editorMode' "${live}.bak")" != "vim" ]; then
        fail_case "settings merge writes backup before overwriting" "missing or wrong settings.json.bak"
        return
    fi
    if ! HOME="$home" install_antigravity_settings >/dev/null 2>&1; then
        fail_case "settings merge preserves approval rules on reinstall" "second merge failed"
        return
    fi
    local got expected
    got="$(jq -c '{model, trustedWorkspaces, editorMode, allow: .permissions.allow, ask: .permissions.ask}' "$live")"
    expected='{"model":"Gemini 4 Argon (High)","trustedWorkspaces":["/tmp/proj"],"editorMode":"default","allow":["command(git)"],"ask":["command(git push)","command(aws)","mcp(aws-mcp/*)"]}'
    if [ "$got" != "$expected" ]; then
        fail_case "settings merge preserves unmanaged keys" "want $expected, got $got"
        return
    fi
    pass "settings merge preserves local approval rules without duplicates and writes a backup"
}

# ─── Shared skills manifest ──────────────────────────────────────────────────
test_skills_manifest_create_and_idempotent() {
    local home="$work/home-skills-fresh"
    local manifest="$home/.gemini/config/skills.json"
    mkdir -p "$home"
    if ! HOME="$home" install_antigravity_skills_manifest >/dev/null 2>&1; then
        fail_case "skills manifest creates entries on fresh host" "install_antigravity_skills_manifest failed"
        return
    fi
    if ! HOME="$home" install_antigravity_skills_manifest >/dev/null 2>&1; then
        fail_case "skills manifest is idempotent on repeat runs" "second run failed"
        return
    fi
    local got expected
    got="$(jq -c '.entries' "$manifest")"
    expected="[{\"path\":\"$home/.agents/skills\"}]"
    if [ "$got" != "$expected" ]; then
        fail_case "skills manifest creates entries idempotently" "want $expected, got $got"
        return
    fi
    pass "skills manifest creates and keeps single entry across repeat runs"
}

test_skills_manifest_preserves_existing_keys() {
    local home="$work/home-skills-merge"
    local manifest="$home/.gemini/config/skills.json"
    mkdir -p "${manifest%/*}"
    cat >"$manifest" <<'EOF'
{
  "inherits": [{"path": "/tmp/team/skills.json"}],
  "exclude": ["deprecated-skill"],
  "entries": [{"path": "/tmp/extra-skills"}]
}
EOF
    if ! HOME="$home" install_antigravity_skills_manifest >/dev/null 2>&1; then
        fail_case "skills manifest preserves existing fields" "install_antigravity_skills_manifest failed"
        return
    fi
    local got expected
    got="$(jq -c '{inherits, exclude, paths: [.entries[].path]}' "$manifest")"
    expected="{\"inherits\":[{\"path\":\"/tmp/team/skills.json\"}],\"exclude\":[\"deprecated-skill\"],\"paths\":[\"/tmp/extra-skills\",\"$home/.agents/skills\"]}"
    if [ "$got" != "$expected" ]; then
        fail_case "skills manifest preserves existing fields" "want $expected, got $got"
        return
    fi
    pass "skills manifest preserves inherits, exclude, and prior entries"
}

test_skills_manifest_create_and_idempotent
test_skills_manifest_preserves_existing_keys

# ─── Plugin installation & Claude import ─────────────────────────────────────
make_agy_stub() {
    local stub_dir="$1" log_file="$2" list_json="$3" change_status="${4:-0}"
    mkdir -p "$stub_dir"
    cat >"$stub_dir/agy" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$log_file"
if [ "\$1" = "plugin" ] && [ "\$2" = "list" ] && [ "\$3" = "--json" ]; then
    printf '%s\n' '$list_json'
    exit 0
fi
exit $change_status
EOF
    chmod +x "$stub_dir/agy"
}

test_plugins_without_agy() {
    local out
    if out="$(PATH="$work/no-tools" install_antigravity_plugins 2>&1)" ||
        [[ "$out" != *"Install and sign in to agy"* ]]; then
        fail_case "explicit plugin setup requires agy" "unexpected result: $out"
    else
        pass "explicit plugin setup requires agy"
    fi
}

test_plugins_install_context7_and_skip_import() {
    local home="$work/home-plugins-install"
    local stub="$work/stub-install"
    local log="$work/agy-install.log"
    mkdir -p "$home"
    make_agy_stub "$stub" "$log" '[]'
    ln -s "$repo" "$home/.dotfiles"
    if ! (
        cd "$home" || exit 1
        HOME="$home" PATH="$stub:$PATH" __DOTFILES_PROFILE_LOADED=1 FLOG_CONFIRM_ALL='' \
            "$repo/install_dotfiles.sh" --antigravity-plugins
    ) </dev/null >/dev/null 2>&1; then
        fail_case "explicit plugin setup installs Context7 when missing" "plugin command failed"
        return
    fi
    if ! grep -qxF "plugin install context7@antigravity-plugins-partners" "$log"; then
        fail_case "plugin setup installs context7 when missing" "did not invoke plugin install: $(cat "$log")"
        return
    fi
    if grep -q "plugin import" "$log"; then
        fail_case "plugin setup skips claude import when ~/.claude/plugins absent" "unexpected import call"
        return
    fi
    pass "plugin setup installs native context7 and skips absent claude plugins"
}

test_plugins_skip_existing_and_import_claude() {
    local home="$work/home-plugins-import"
    local stub="$work/stub-import"
    local log="$work/agy-import.log"
    mkdir -p "$home/.claude/plugins"
    printf '{"version":2,"plugins":{}}' >"$home/.claude/plugins/installed_plugins.json"
    make_agy_stub "$stub" "$log" '[{"name":"context7","enabled":true}]'
    if ! HOME="$home" PATH="$stub:$PATH" install_antigravity_plugins >/dev/null 2>&1; then
        fail_case "plugin setup imports claude plugins" "install_antigravity_plugins failed"
        return
    fi
    if grep -q "plugin install" "$log"; then
        fail_case "plugin setup skips already installed context7" "unexpected install: $(cat "$log")"
        return
    fi
    if ! grep -qxF "plugin import claude" "$log"; then
        fail_case "plugin setup imports claude plugins without --force" "log was: $(cat "$log")"
        return
    fi
    pass "plugin setup skips installed context7 and imports claude plugins without --force"
}

test_plugins_skip_when_mcp_configured() {
    local home="$work/home-plugins-mcp"
    local stub="$work/stub-mcp"
    local log="$work/agy-mcp.log"
    mkdir -p "$home/.gemini/config"
    printf '{"mcpServers":{"context7":{"url":"https://mcp.context7.com/mcp"}}}' >"$home/.gemini/config/mcp_config.json"
    make_agy_stub "$stub" "$log" '[]'
    if ! HOME="$home" PATH="$stub:$PATH" install_antigravity_plugins >/dev/null 2>&1; then
        fail_case "plugin setup respects existing context7 in mcp_config.json" "install_antigravity_plugins failed"
        return
    fi
    if grep -q "plugin install" "$log"; then
        fail_case "plugin setup respects existing context7 in mcp_config.json" "unexpected install: $(cat "$log")"
        return
    fi
    pass "plugin setup skips context7 install when mcp_config.json already defines it"
}

test_plugins_without_agy
test_plugins_install_context7_and_skip_import
test_plugins_skip_existing_and_import_claude
test_plugins_skip_when_mcp_configured

test_settings_fresh_host
test_settings_reject_unusable_statusline
test_settings_preserves_unmanaged_and_backs_up

# ─── Statusline script ───────────────────────────────────────────────────────
statusline="$repo/skel/.gemini/antigravity-cli/statusline.sh"
model_prefix='󰫢 '
clock=''
calendar=''
reset=''
brain='󰧑'
branch_icon=''

run_statusline() {
    local payload="$1" home="${2:-$work}"
    sl_raw="$(printf '%s' "$payload" | HOME="$home" "$statusline")" || return 1
    sl_plain="$(printf '%s' "$sl_raw" | strip_ansi)"
}

check_statusline_exact() {
    local name="$1" payload="$2" want="$3"
    if ! run_statusline "$payload"; then
        fail_case "$name" "exited nonzero"
        return 1
    fi
    if [ "$sl_plain" != "$want" ]; then
        fail_case "$name" "want '$want', got '$sl_plain'"
        return 1
    fi
}

test_statusline_empty_and_malformed() {
    local payload
    for payload in '{}' 'not-json'; do
        if ! run_statusline "$payload" || [ -n "$sl_raw" ]; then
            fail_case "statusline exits 0 with empty output for $payload" "out=$sl_raw"
            return
        fi
    done
    pass "statusline handles empty and malformed JSON gracefully"
}

test_statusline_full_wide_and_git() {
    local proj="$work/git-proj"
    mkdir -p "$proj"
    git -C "$proj" init -q -b main
    printf 'hello\n' >"$proj/README.md"
    git -C "$proj" add README.md
    local payload
    payload=$(cat <<EOF
{
  "cwd": "$proj",
  "workspace": {"current_dir": "$proj", "project_dir": "$proj"},
  "vim": {"mode": "INSERT"},
  "model": {"id": "Gemini 4 Argon (Medium)", "display_name": "Gemini 4 Argon (Medium)", "effort": "medium"},
  "context_window": {"used_percentage": 42.6},
  "cost": {"total_usd": 1.25, "estimated": true},
  "quota": {
    "3p-5h": {"remaining_fraction": 0.25, "reset_in_seconds": 5400},
    "3p-weekly": {"remaining_fraction": 0.1, "reset_in_seconds": 180000},
    "gemini-5h": {"remaining_fraction": 0.9, "reset_in_seconds": 3660},
    "gemini-weekly": {"remaining_fraction": 0.5, "reset_in_seconds": 90000}
  },
  "vcs": {"type": "git"},
  "cycle_mode": "plan",
  "sandbox": {"enabled": true},
  "subagents": [{"name": "a", "role": "r", "status": "running"}, {"name": "b", "role": "r", "status": "completed"}],
  "task_count": 2,
  "artifact_count": 3,
  "pending_input_count": 1,
  "agent_state": "working",
  "terminal_width": 140
}
EOF
)
    run_statusline "$payload" || {
        fail_case "statusline renders full wide payload" "exited nonzero"
        return
    }
    local token forbidden
    for token in "i |" "git-proj" "main*" "${model_prefix}Gemini 4 Argon" "$brain M" "43%" "~\$1.25" " $clock 10%" "1h1m" " $calendar 50%" "1d1h" "plan" "sub:1" "bg:2" "art:3" "q:1" "working"; do
        if [[ "$sl_plain" != *"$token"* ]]; then
            fail_case "statusline renders full wide payload" "missing '$token' in: $sl_plain"
            return
        fi
    done
    if [[ "$sl_raw" != *$'\033[38;2;115;136;136m'"$reset 1h1m"$'\033[0m'* ]]; then
        fail_case "statusline dims quota reset timers" "missing dimmed reset timer in raw output"
        return
    fi
    if [[ "$sl_plain" == *"(Medium)"* ]]; then
        fail_case "statusline strips redundant effort suffix from model name" "still had (Medium) in: $sl_plain"
        return
    fi
    for forbidden in "3p-" "75%" "90%"; do
        if [[ "$sl_plain" == *"$forbidden"* ]]; then
            fail_case "statusline omits 3p quota buckets for Gemini model" "unexpected '$forbidden' in: $sl_plain"
            return
        fi
    done
    pass "statusline renders vim, git, model/effort, context, cost, multi-quota, mode, sandbox, counters, and state"
}

test_statusline_narrow_and_modes() {
    local long_dir="$work/home-narrow/projects/team/service/api"
    mkdir -p "$long_dir"
    local home="$work/home-narrow"
    local payload token
    payload=$(cat <<EOF
{
  "cwd": "$long_dir",
  "vim": {"mode": "VISUAL LINE"},
  "model": {"display_name": "Gemini 4 Neon"},
  "context_window": {"used_percentage": 85},
  "quota": {"gemini-weekly": {"remaining_fraction": 0.8, "reset_in_seconds": 7200}},
  "cycle_mode": "auto",
  "sandbox": {"enabled": false},
  "artifact_count": 4,
  "agent_state": "idle",
  "tool_confirmation_pending": true,
  "terminal_width": 80
}
EOF
)
    run_statusline "$payload" "$home" || {
        fail_case "statusline renders narrow payload" "exited nonzero"
        return
    }
    # shellcheck disable=SC2088
    for token in "V |" "~/…/service/api" "Gemini 4 Neon" "85%" "20%" "2h0m" "auto" "confirm"; do
        if [[ "$sl_plain" != *"$token"* ]]; then
            fail_case "statusline renders narrow payload" "missing '$token' in: $sl_plain"
            return
        fi
    done
    if [[ "$sl_plain" == *"art:4"* ]] || [[ "$sl_plain" == *"idle"* ]]; then
        fail_case "statusline hides artifacts on narrow width and omits idle" "got: $sl_plain"
        return
    fi
    pass "statusline truncates path and hides artifacts on narrow width while keeping confirm"
}

test_statusline_preserves_backslashes() {
    check_statusline_exact "statusline prints backslashes in display text literally" \
        '{"cwd":"/project\\notes","vcs":{"type":"hg"},"model":{"display_name":"Model\\name"}}' \
        "/project\\notes | ${model_prefix}Model\\name" || return
    pass "statusline prints backslashes in display text literally"
}

test_statusline_quota_filtering_by_model() {
    local all_quotas gem_out tp_out
    all_quotas='{"3p-5h":{"remaining_fraction":0.75,"reset_in_seconds":5400},"3p-weekly":{"remaining_fraction":0.14,"reset_in_seconds":176400},"gemini-5h":{"remaining_fraction":0.92,"reset_in_seconds":12060},"gemini-weekly":{"remaining_fraction":0.34,"reset_in_seconds":104460}}'
    gem_out="$clock 8% $reset 3h21m $calendar 66% $reset 1d5h"
    tp_out="$clock 25% $reset 1h30m $calendar 86% $reset 2d1h"

    check_statusline_exact "statusline renders Gemini quotas for Orchestrator (Neon)" \
        "{\"model\":{\"id\":\"Orchestrator (Neon)\",\"display_name\":\"Orchestrator (Neon)\"},\"quota\":$all_quotas}" \
        "${model_prefix}Orchestrator (Neon) $gem_out" || return
    check_statusline_exact "statusline renders 3p quotas for Claude Sonnet 5.5" \
        "{\"model\":{\"id\":\"claude-sonnet-5-5\",\"display_name\":\"Claude Sonnet 5.5\"},\"quota\":$all_quotas}" \
        "${model_prefix}Claude Sonnet 5.5 $tp_out" || return
    check_statusline_exact "statusline renders 3p quotas for Orchestrator (Claude Opus 5.5)" \
        "{\"model\":{\"id\":\"Orchestrator (Claude Opus 5.5)\",\"display_name\":\"Orchestrator (Claude Opus 5.5)\"},\"quota\":$all_quotas}" \
        "${model_prefix}Orchestrator (Claude Opus 5.5) $tp_out" || return
    check_statusline_exact "statusline omits Gemini fallback for 3p model" \
        '{"model":{"id":"claude-sonnet-5-5","display_name":"Claude Sonnet 5.5"},"quota":{"gemini-5h":{"remaining_fraction":0.92,"reset_in_seconds":12060},"gemini-weekly":{"remaining_fraction":0.34,"reset_in_seconds":104460}}}' \
        "${model_prefix}Claude Sonnet 5.5" || return

    pass "statusline filters quotas strictly to active model family"
}

test_statusline_effort_indicator() {
    local name="statusline extracts and normalizes L/M/H/X effort indicator"
    check_statusline_exact "$name" '{"model":{"id":"Gemini Neon (Low)","display_name":"Gemini Neon (Low)"}}' "${model_prefix}Gemini Neon $brain L" || return
    check_statusline_exact "$name" '{"model":{"id":"Gemini Carbon (Medium)","display_name":"Gemini Carbon (Medium)","effort":"medium"}}' "${model_prefix}Gemini Carbon $brain M" || return
    check_statusline_exact "$name" '{"model":{"id":"Gemini Neon (High)","display_name":"Gemini Neon (High)"}}' "${model_prefix}Gemini Neon $brain H" || return
    check_statusline_exact "$name" '{"model":{"id":"Gemini Neon (XHigh)","display_name":"Gemini Neon (XHigh)"}}' "${model_prefix}Gemini Neon $brain X" || return
    check_statusline_exact "$name" '{"model":{"id":"Gemini 4 Neon (Extra)","display_name":"Gemini 4 Neon (Extra)"}}' "${model_prefix}Gemini 4 Neon $brain X" || return
    check_statusline_exact "$name" '{"model":{"id":"gemini-4-neon-xhigh","display_name":"Gemini 4 Neon"}}' "${model_prefix}Gemini 4 Neon $brain X" || return
    check_statusline_exact "$name" '{"model":{"id":"claude-opus-5-5","display_name":"Claude Opus 5.5"},"effort":{"level":"max"}}' "${model_prefix}Claude Opus 5.5 $brain X" || return
    check_statusline_exact "$name" '{"model":{"id":"Orchestrator (Neon)","display_name":"Orchestrator (Neon)"}}' "${model_prefix}Orchestrator (Neon)" || return
    pass "$name"
}

test_statusline_git_subdir_clean_and_detached() {
    local proj="$work/git-clean" sha
    mkdir -p "$proj/sub"
    git -C "$proj" init -q -b main
    git -C "$proj" config user.name "Test"
    git -C "$proj" config user.email "test@example.com"
    printf 'hello\n' >"$proj/README.md"
    git -C "$proj" add README.md
    git -C "$proj" commit -q --no-gpg-sign -m "init"
    printf 'ignored\n' >"$proj/untracked.txt"

    # Clean root ignores untracked files (-uno) and colors directory green.
    run_statusline "{\"cwd\":\"$proj\",\"vcs\":{\"type\":\"git\"}}" || {
        fail_case "statusline renders clean git root" "exited nonzero"
        return
    }
    if [[ "$sl_raw" != *$'\033[38;2;0;170;48m'* ]] || [[ "$sl_plain" != *"main" ]] || [[ "$sl_plain" == *"main*"* ]]; then
        fail_case "statusline renders clean git root in green without dirty marker" "got: $sl_plain"
        return
    fi

    # Subdirectory renders blue while still showing branch name.
    run_statusline "{\"cwd\":\"$proj/sub\",\"vcs\":{\"type\":\"git\"}}" || {
        fail_case "statusline renders git subdir" "exited nonzero"
        return
    }
    if [[ "$sl_raw" != *$'\033[34m'* ]] || [[ "$sl_plain" != *"main" ]]; then
        fail_case "statusline renders git subdir in blue with branch" "got: $sl_plain"
        return
    fi

    # Detached HEAD renders the 7-char short commit SHA.
    git -C "$proj" checkout -q --detach HEAD
    sha="$(git -C "$proj" rev-parse --short=7 HEAD)"
    run_statusline "{\"cwd\":\"$proj\",\"vcs\":{\"type\":\"git\"}}" || {
        fail_case "statusline renders detached HEAD" "exited nonzero"
        return
    }
    if [[ "$sl_plain" != *"$branch_icon ${sha}" ]]; then
        fail_case "statusline renders detached HEAD short SHA" "want '*$branch_icon $sha', got: $sl_plain"
        return
    fi

    pass "statusline handles clean git root, subdir coloring, and detached HEAD"
}

test_statusline_orchestrator_planner_override() {
    local orch_home="$work/orch-home" settings all_quotas gem_out tp_out payload want
    settings="$orch_home/.gemini/antigravity-cli/settings.json"
    mkdir -p "$orch_home/.gemini/antigravity-cli"
    all_quotas='{"3p-5h":{"remaining_fraction":0.75,"reset_in_seconds":5400},"3p-weekly":{"remaining_fraction":0.14,"reset_in_seconds":176400},"gemini-5h":{"remaining_fraction":0.92,"reset_in_seconds":12060},"gemini-weekly":{"remaining_fraction":0.34,"reset_in_seconds":104460}}'
    gem_out="$clock 8% $reset 3h21m $calendar 66% $reset 1d5h"
    tp_out="$clock 25% $reset 1h30m $calendar 86% $reset 2d1h"
    payload="{\"model\":{\"id\":\"gemini-pro-orchestrator-neon\",\"display_name\":\"Orchestrator (Neon)\"},\"quota\":$all_quotas}"

    printf '{"model":"Orchestrator (Neon)","orchestrator":{"planner":"Claude Opus 5.5 (High)","executor":"Gemini Helium (High)"}}\n' >"$settings"
    want="${model_prefix}Orchestrator (Claude Opus 5.5) $brain H $tp_out"
    run_statusline "$payload" "$orch_home" || {
        fail_case "statusline overrides Orchestrator (Neon) with 3p planner from settings.json" "exited nonzero"
        return
    }
    if [ "$sl_plain" != "$want" ]; then
        fail_case "statusline overrides Orchestrator (Neon) with 3p planner from settings.json" "want '$want', got '$sl_plain'"
        return
    fi

    printf '{"model":"Orchestrator (Neon)","orchestrator":{"planner":"Gemini Carbon (High)","executor":"Gemini Helium (High)"}}\n' >"$settings"
    want="${model_prefix}Orchestrator (Gemini Carbon) $brain H $gem_out"
    run_statusline "$payload" "$orch_home" || {
        fail_case "statusline overrides Orchestrator (Neon) with Gemini planner from settings.json" "exited nonzero"
        return
    }
    if [ "$sl_plain" != "$want" ]; then
        fail_case "statusline overrides Orchestrator (Neon) with Gemini planner from settings.json" "want '$want', got '$sl_plain'"
        return
    fi

    pass "statusline resolves Orchestrator (Neon) planner and quota family from settings.json"
}

test_statusline_empty_and_malformed
test_statusline_full_wide_and_git
test_statusline_narrow_and_modes
test_statusline_preserves_backslashes
test_statusline_quota_filtering_by_model
test_statusline_effort_indicator
test_statusline_orchestrator_planner_override
test_statusline_git_subdir_clean_and_detached

exit "$fail"
