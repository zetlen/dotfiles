#!/usr/bin/env bash
# Antigravity CLI statusline: renders vim mode, directory/git state, model and
# reasoning effort, context %, cost, quota ramp, execution mode, sandbox, and
# active items using the [palettes.z] 24-bit colors from starship.toml.

# Always exit 0: Antigravity disables the statusline after 30 consecutive failures.
trap 'exit 0' EXIT

humanize_time() {
    local total_secs="${1:-0}" days hours final_str
    case "$total_secs" in ''|*[!0-9]*) total_secs=0 ;; esac
    ((total_secs < 0)) && total_secs=0
    days=$((total_secs / 86400))
    hours=$(((total_secs % 86400) / 3600))
    final_str=""
    [ "$days" -gt 0 ] && final_str="${days}d"
    [ "$hours" -gt 0 ] && final_str="${final_str}${hours}h"
    [ "$days" -eq 0 ] && final_str="${final_str}$(((total_secs % 3600) / 60))m"
    REPLY="$final_str"
}

# Linearly interpolates two "r;g;b" strings at $3/100 (integer 0-100) into REPLY.
lerp_rgb() {
    local pct="$3" r1 rest1 g1 b1 r2 rest2 g2 b2
    r1="${1%%;*}"
    rest1="${1#*;}"
    g1="${rest1%%;*}"
    b1="${rest1#*;}"
    r2="${2%%;*}"
    rest2="${2#*;}"
    g2="${rest2%%;*}"
    b2="${rest2#*;}"
    REPLY="$(( r1 + (r2 - r1) * pct / 100 ));$(( g1 + (g2 - g1) * pct / 100 ));$(( b1 + (b2 - b1) * pct / 100 ))"
}

# Maps 0-100 usage % along green -> gold -> red into REPLY so 50% lands on pure gold.
usage_rgb() {
    local pct="${1%%.*}"
    case "$pct" in ''|*[!0-9]*) pct=0 ;; esac
    ((pct < 0)) && pct=0
    ((pct > 100)) && pct=100
    if ((pct <= 50)); then
        lerp_rgb "$green" "$gold" $((pct * 2))
    else
        lerp_rgb "$gold" "$red" $(((pct - 50) * 2))
    fi
}

truncate_dir() {
    local path="$1" width="$2" tilde='~' slashes n rest last prev p3
    case "$path" in
        "$HOME") path="$tilde" ;;
        "$HOME"/*) path="${tilde}/${path#"$HOME"/}" ;;
    esac
    if ((width < 100)) && ((${#path} > 24)); then
        slashes="${path//[^\/]/}"
        n=$((${#slashes} + 1))
        if ((n > 3)); then
            last="${path##*/}"
            rest="${path%/*}"
            prev="${rest##*/}"
            case "$path" in
                "${tilde}/"*) path="${tilde}/…/${prev}/${last}" ;;
                *) path="/…/${prev}/${last}" ;;
            esac
        fi
    elif ((width >= 100)) && ((${#path} > 40)); then
        slashes="${path//[^\/]/}"
        n=$((${#slashes} + 1))
        if ((n > 4)); then
            last="${path##*/}"
            rest="${path%/*}"
            prev="${rest##*/}"
            rest="${rest%/*}"
            p3="${rest##*/}"
            case "$path" in
                "${tilde}/"*) path="${tilde}/…/${p3}/${prev}/${last}" ;;
                *) path="/…/${p3}/${prev}/${last}" ;;
            esac
        fi
    fi
    REPLY="$path"
}

IFS= read -r -d '' payload || true

# Uncomment to debug
# echo "$payload" >> ~/.agy-statusline-snapshot.json

[ -n "$payload" ] || exit 0

# agy 1.6.4 reports "Orchestrator (Neon)" in the statusline payload even when another
# planner is configured, while writing the chosen planner/executor to settings.json.
orch_planner=""
settings_file="$HOME/.gemini/antigravity-cli/settings.json"
case "$payload" in
    *Orchestrator*|*orchestrator*)
        if [ -r "$settings_file" ]; then
            orch_planner="$(jq -r '.orchestrator.planner // "" | if type == "string" then . else "" end' "$settings_file" 2>/dev/null)" || orch_planner=""
        fi
        ;;
esac

# Parse scalar fields and filtered quota buckets in one jq pass; exit silently on malformed JSON.
parsed="$(jq -r --arg orch_planner "$orch_planner" '
    (
      if ($orch_planner | length) > 0 and ((.model.id // "") == "gemini-pro-orchestrator-neon" or (.model.display_name // "") == "Orchestrator (Neon)") then
        {
          id: "",
          display_name: ("Orchestrator (" + ($orch_planner | sub(" \\((low|medium|high|xhigh|extra|max)\\)$"; ""; "i")) + ")"),
          effort: ([try ($orch_planner | capture(" \\((?<e>low|medium|high|xhigh|extra|max)\\)$"; "i").e)] | first)
        }
      else
        {
          id: (.model.id // ""),
          display_name: (.model.display_name // ""),
          effort: null
        }
      end
    ) as $model
    # Orchestrator names omit "Gemini" (e.g. "Orchestrator (Neon)") while drawing Gemini quotas unless a 3p planner is named.
    | (
      [$model.id, $model.display_name]
      | map(select(type == "string" and length > 0))
      | join(" ")
      | ascii_downcase
      | if length == 0 then ""
        elif test("gemini") or (test("orchestrator") and (test("claude|opus|sonnet|haiku|gpt|openai|anthropic") | not)) then "gemini-"
        else "3p-"
        end
    ) as $prefix
    | (.vim.mode // ""),
    (.workspace.current_dir // .cwd // ""),
    (.vcs.type // ""),
    (.vcs.branch // ""),
    (if (.vcs.dirty | type) == "boolean" then (.vcs.dirty | tostring) else "" end),
    (($model.display_name | if length > 0 then . else $model.id end) | sub(" \\((low|medium|high|xhigh|extra|max)\\)$"; ""; "i")),
    # Fall back to model name/id suffixes because agy can encode effort there without setting model.effort.
    (
      (
        (if (.model.effort | type) == "string" and (.model.effort | length) > 0 then .model.effort else null end)
        // (if (.effort | type) == "object" and (.effort.level | type) == "string" and (.effort.level | length) > 0 then .effort.level else null end)
        // (if (.effort | type) == "string" and (.effort | length) > 0 then .effort else null end)
        // $model.effort
        // ([try (($model.display_name | if length > 0 then . else $model.id end) | capture(" \\((?<e>low|medium|high|xhigh|extra|max)\\)$"; "i").e)] | first)
        // ([try ($model.id | capture("-(?<e>low|medium|high|xhigh|extra|max)$"; "i").e)] | first)
        // ""
      ) | ascii_upcase
    ),
    $prefix,
    (if (.context_window.used_percentage | type) == "number" then (.context_window.used_percentage | tostring) else "" end),
    (if (.cost.total_usd | type) == "number" and .cost.total_usd > 0 then (.cost.total_usd | tostring) else "" end),
    (if (.cost.total_usd | type) == "number" and .cost.total_usd > 0 then (if .cost.total_usd >= 5 then "2" elif .cost.total_usd >= 1 then "1" else "0" end) else "" end),
    (if .cost.estimated == true then "true" else "false" end),
    (.cycle_mode // ""),
    (if has("sandbox") and (.sandbox | type == "object") then (.sandbox.enabled | tostring) else "" end),
    ([(.subagents // [])[] | select(.status == "running")] | length | tostring),
    (.task_count // 0 | tostring),
    (.artifact_count // 0 | tostring),
    (.pending_input_count // 0 | tostring),
    (.agent_state // ""),
    (if .tool_confirmation_pending == true then "true" else "false" end),
    (.terminal_width // 120 | tostring),
    (
      (.quota // {})
      | if type == "object" then to_entries[] else empty end
      | select($prefix == "" or (.key | startswith($prefix)))
      | select(.value | type == "object" and (.disabled != true) and (.remaining_fraction | type == "number"))
      | [
          .key,
          (((1 - .value.remaining_fraction) * 100) | if . < 0 then 0 elif . > 100 then 100 else round end | tostring),
          (if (.value.reset_in_seconds | type) == "number" then (.value.reset_in_seconds | floor | tostring) else "" end)
        ]
      | @tsv
    )
' <<<"$payload" 2>/dev/null)" || exit 0
[ -n "$parsed" ] || exit 0

quota_lines=()
{
    read -r vim_mode
    read -r dir
    read -r vcs_type
    read -r vcs_branch
    read -r vcs_dirty
    read -r model_name
    read -r effort
    read -r quota_prefix
    read -r ctx_pct
    read -r cost_usd
    read -r cost_tier
    read -r cost_est
    read -r cycle_mode
    read -r sandbox_enabled
    read -r subagents_running
    read -r task_count
    read -r artifact_count
    read -r pending_input_count
    read -r agent_state
    read -r tool_confirm
    read -r term_width
    while IFS= read -r q_line; do
        [ -n "$q_line" ] && quota_lines+=("$q_line")
    done
} <<<"$parsed"

case "$term_width" in ''|*[!0-9]*) term_width=120 ;; esac

# [palettes.z] from ~/.config/starship.toml
green='0;170;48'    # #00AA30
yellow='215;215;43' # #d7d72b
purple='148;0;182'  # #9400b6
cyan='0;178;177'    # #00B2B1
gold='223;173;0'    # #dfad00
red='204;36;29'     # #cc241d
pink='232;85;135'   # #e85587
gray='115;136;136'  # #738888
# shellcheck disable=SC2034
orange='218;119;86' # #DA7756

rst=$'\033[0m'
printf -v sep '\033[38;2;%sm|%s' "$gray" "$rst"

# ─── Vim mode ────────────────────────────────────────────────────────────────
case "$vim_mode" in
    NORMAL) vim_letter=n vim_rgb="$green" ;;
    INSERT) vim_letter=i vim_rgb="$yellow" ;;
    VISUAL) vim_letter=v vim_rgb="$purple" ;;
    "VISUAL LINE") vim_letter=V vim_rgb="$cyan" ;;
    "") vim_letter='' ;;
    *) vim_letter="$vim_mode" vim_rgb="$gray" ;;
esac

prefix=""
if [ -n "$vim_letter" ]; then
    printf -v prefix '\033[38;2;%sm%s%b %b ' "$vim_rgb" "$vim_letter" "$rst" "$sep"
fi

# ─── Directory and Git ───────────────────────────────────────────────────────
is_git_root=0
if [ -n "$dir" ] && [ -d "$dir" ] && { [ -z "$vcs_type" ] || [ "$vcs_type" = "git" ]; }; then
    if [ -z "$vcs_branch" ] || [ -z "$vcs_dirty" ]; then
        # --no-optional-locks avoids lock contention; -uno skips untracked scans to match diff --quiet.
        if git_status="$(git -C "$dir" --no-optional-locks status --porcelain=v2 --branch -uno --ignore-submodules 2>/dev/null)"; then
            [ -e "$dir/.git" ] && is_git_root=1
            git_oid=""
            git_head=""
            git_dirty="false"
            while IFS= read -r g_line; do
                case "$g_line" in
                    "# branch.oid "*) git_oid="${g_line#"# branch.oid "}" ;;
                    "# branch.head "*) git_head="${g_line#"# branch.head "}" ;;
                    "# "*|"") ;;
                    *) git_dirty="true" ;;
                esac
            done <<<"$git_status"
            if [ -z "$vcs_branch" ]; then
                if [ "$git_head" = "(detached)" ]; then
                    vcs_branch="${git_oid:0:7}"
                else
                    vcs_branch="$git_head"
                fi
            fi
            [ -z "$vcs_dirty" ] && vcs_dirty="$git_dirty"
        fi
    else
        [ -e "$dir/.git" ] && is_git_root=1
    fi
fi

left=""
if [ -n "$dir" ]; then
    truncate_dir "$dir" "$term_width"
    short_dir="$REPLY"
    if [ "$is_git_root" = "1" ]; then
        printf -v left '\033[38;2;%sm%s%b' "$green" "$short_dir" "$rst"
    else
        printf -v left '\033[34m%s%b' "$short_dir" "$rst"
    fi
fi

if [ -n "$vcs_branch" ]; then
    [ -n "$left" ] && left="${left} "
    printf -v branch_seg '\033[1;38;2;%sm %s%b' "$green" "$vcs_branch" "$rst"
    if [ "$vcs_dirty" = "true" ]; then
        printf -v branch_seg '%s\033[38;2;%sm*%b' "$branch_seg" "$yellow" "$rst"
    fi
    left="${left}${branch_seg}"
fi

# ─── Model, effort, context, cost ────────────────────────────────────────────
right_parts=()

if [ -n "$model_name" ]; then
    printf -v m_seg '\033[1;38;2;%sm󰫢 %s%b' "$cyan" "$model_name" "$rst"
    if [ -n "$effort" ]; then
        case "$effort" in
            LOW) effort_letter=L ;;
            MEDIUM) effort_letter=M ;;
            HIGH) effort_letter=H ;;
            XHIGH|EXTRA|EXTRA_HIGH|EXTRA-HIGH|MAX) effort_letter=X ;;
            *) effort_letter="${effort:0:1}" ;;
        esac
        printf -v m_seg '%s \033[38;2;%sm󰧑 %s%b' "$m_seg" "$pink" "$effort_letter" "$rst"
    fi
    right_parts+=("$m_seg")
fi

if [ -n "$ctx_pct" ]; then
    LC_NUMERIC=C printf -v ctx_fmt '%.0f%%' "$ctx_pct"
    ctx_int="${ctx_pct%.*}"
    case "$ctx_int" in ''|*[!0-9]*) ctx_int=0 ;; esac
    if ((ctx_int >= 80)); then
        printf -v ctx_seg '\033[1;38;2;%sm%s%b' "$red" "$ctx_fmt" "$rst"
    elif ((ctx_int >= 60)); then
        printf -v ctx_seg '\033[38;2;%sm%s%b' "$gold" "$ctx_fmt" "$rst"
    else
        printf -v ctx_seg '\033[38;2;%sm%s%b' "$green" "$ctx_fmt" "$rst"
    fi
    right_parts+=("$ctx_seg")
fi

if [ -n "$cost_usd" ]; then
    LC_NUMERIC=C printf -v cost_fmt '$%.2f' "$cost_usd"
    [ "$cost_est" = "true" ] && cost_fmt="~${cost_fmt}"
    case "$cost_tier" in
        2) printf -v cost_seg '\033[1;38;2;%sm%s%b' "$red" "$cost_fmt" "$rst" ;;
        1) printf -v cost_seg '\033[38;2;%sm%s%b' "$gold" "$cost_fmt" "$rst" ;;
        *) printf -v cost_seg '\033[38;2;%sm%s%b' "$gray" "$cost_fmt" "$rst" ;;
    esac
    right_parts+=("$cost_seg")
fi

# ─── Quota buckets ───────────────────────────────────────────────────────────
q_count="${#quota_lines[@]}"
if ((q_count > 0)); then
    q_rendered=""
    for entry in "${quota_lines[@]}"; do
        q_key="${entry%%$'\t'*}"
        q_rest="${entry#*$'\t'}"
        q_pct="${q_rest%%$'\t'*}"
        q_reset="${q_rest#*$'\t'}"
        usage_rgb "$q_pct"
        q_rgb="$REPLY"
        case "$q_key" in
            5h|*-5h) q_icon='' ;;
            *) q_icon='' ;;
        esac
        label=""
        if ((q_count > 1)); then
            label="${q_key#"$quota_prefix"}"
            case "$label" in
                5h|weekly) label="" ;;
                *) label="${label}:" ;;
            esac
        fi
        printf -v q_item '%s\033[38;2;%sm%s %s%%%b' "$label" "$q_rgb" "$q_icon" "$q_pct" "$rst"
        if [ -n "$q_reset" ]; then
            humanize_time "$q_reset"
            printf -v q_reset_seg '\033[38;2;%sm %s%b' "$gray" "$REPLY" "$rst"
            q_item="${q_item} ${q_reset_seg}"
        fi
        if [ -n "$q_rendered" ]; then
            q_rendered="${q_rendered} ${q_item}"
        else
            q_rendered="$q_item"
        fi
    done
    right_parts+=("$q_rendered")
fi

# ─── Execution mode, sandbox, active counters, state ─────────────────────────
case "$cycle_mode" in
    auto)
        printf -v mode_seg '\033[38;2;%smauto%b' "$green" "$rst"
        right_parts+=("$mode_seg")
        ;;
    plan)
        printf -v mode_seg '\033[38;2;%smplan%b' "$purple" "$rst"
        right_parts+=("$mode_seg")
        ;;
    accept-edits)
        printf -v mode_seg '\033[38;2;%smedits%b' "$gold" "$rst"
        right_parts+=("$mode_seg")
        ;;
esac

case "$sandbox_enabled" in
    true)
        printf -v sb_seg '\033[38;2;%sm󰒃%b' "$green" "$rst"
        right_parts+=("$sb_seg")
        ;;
    false)
        printf -v sb_seg '\033[38;2;%sm󰦞%b' "$gray" "$rst"
        right_parts+=("$sb_seg")
        ;;
esac

case "$subagents_running" in ''|*[!0-9]*) subagents_running=0 ;; esac
case "$task_count" in ''|*[!0-9]*) task_count=0 ;; esac
case "$artifact_count" in ''|*[!0-9]*) artifact_count=0 ;; esac
case "$pending_input_count" in ''|*[!0-9]*) pending_input_count=0 ;; esac

if ((subagents_running > 0)); then
    printf -v sub_seg '\033[38;2;%smsub:%s%b' "$cyan" "$subagents_running" "$rst"
    right_parts+=("$sub_seg")
fi
if ((task_count > 0)); then
    printf -v bg_seg '\033[38;2;%smbg:%s%b' "$gold" "$task_count" "$rst"
    right_parts+=("$bg_seg")
fi
if ((artifact_count > 0)) && ((term_width >= 100)); then
    printf -v art_seg '\033[38;2;%smart:%s%b' "$gray" "$artifact_count" "$rst"
    right_parts+=("$art_seg")
fi
if ((pending_input_count > 0)); then
    printf -v q_seg '\033[38;2;%smq:%s%b' "$yellow" "$pending_input_count" "$rst"
    right_parts+=("$q_seg")
fi

if [ "$tool_confirm" = "true" ]; then
    printf -v state_seg '\033[1;38;2;%smconfirm%b' "$yellow" "$rst"
    right_parts+=("$state_seg")
else
    case "$agent_state" in
        error)
            printf -v state_seg '\033[1;38;2;%smerror%b' "$red" "$rst"
            right_parts+=("$state_seg")
            ;;
        working)
            printf -v state_seg '\033[38;2;%smworking%b' "$cyan" "$rst"
            right_parts+=("$state_seg")
            ;;
        tool_use)
            printf -v state_seg '\033[38;2;%smtool%b' "$gold" "$rst"
            right_parts+=("$state_seg")
            ;;
        reviewing)
            printf -v state_seg '\033[38;2;%smreview%b' "$gold" "$rst"
            right_parts+=("$state_seg")
            ;;
        authenticating)
            printf -v state_seg '\033[38;2;%smauth%b' "$yellow" "$rst"
            right_parts+=("$state_seg")
            ;;
    esac
fi

right=""
for part in "${right_parts[@]}"; do
    if [ -n "$right" ]; then
        right="${right} ${part}"
    else
        right="$part"
    fi
done

body=""
if [ -n "$left" ] && [ -n "$right" ]; then
    body="${left} ${sep} ${right}"
elif [ -n "$left" ]; then
    body="$left"
elif [ -n "$right" ]; then
    body="$right"
fi

if [ -n "$prefix" ] || [ -n "$body" ]; then
    printf '%s%s\n' "$prefix" "$body"
fi
