# shellcheck shell=bash

link_agent_path() {
    local source="$1" target="$2" parent
    parent="${target%/*}"
    if [ -L "$target" ] && [ "$source" -ef "$target" ]; then
        flog_log "$target already points to $source"
    elif [ -L "$target" ] || [ -e "$target" ]; then
        flog_warn "Keeping the existing $target"
    elif mkdir -p "$parent"; then
        # Both paths have the same basename. Linking into the parent prevents
        # ln from creating a nested link if the target appears as a directory.
        link_or_warn "$source" "$parent" "$target"
    else
        flog_error "Could not create the parent directory for $target"
        return 1
    fi
}

install_shared_agent_skills() {
    local checkout="${DOTFILE_PATH%/*}/skulls" skill name
    local status=0 found=0

    if [ ! -e "$checkout" ] && [ ! -L "$checkout" ]; then
        flog_log "Cloning skulls into $checkout"
        if ! git clone https://got.colonpipe.org/zetlen/skulls.git "$checkout"; then
            flog_error "Could not clone skulls into $checkout"
            return 1
        fi
    fi
    if [ ! -e "$checkout/.git" ] || [ ! -d "$checkout/skills" ]; then
        flog_error "Expected a skulls Git checkout with a skills directory at $checkout"
        return 1
    fi

    for skill in "$checkout"/skills/*; do
        [ -f "$skill/SKILL.md" ] || continue
        found=1
        name="${skill##*/}"
        link_agent_path "$skill" "$HOME/.agents/skills/$name" || status=1
        link_agent_path "$skill" "$HOME/.claude/skills/$name" || status=1
    done
    if [ "$found" -eq 0 ]; then
        flog_error "No skill directories found in $checkout/skills"
        return 1
    fi
    return "$status"
}

install_omp() {
    local live="$HOME/.omp/agent/config.yml" fragments="$DOTFILE_PATH/lib/omp/config"

    if i_dont_have yq; then
        flog_error "yq is not installed, so omp settings cannot be merged."
        return 1
    fi
    if ! mkdir -p "${live%/*}"; then
        flog_error "Could not create the parent directory for $live."
        return 1
    fi

    # OMP writes model selections to this file. Keep those writes in the agent directory.
    if [ -L "$live" ]; then
        if [ -e "$live" ]; then
            if ! cp -L "$live" "${live}.tmp" || ! mv "${live}.tmp" "$live"; then
                flog_error "Could not turn $live into a regular file."
                return 1
            fi
        elif ! rm "$live"; then
            flog_error "Could not unlink the dangling settings link at $live."
            return 1
        fi
        flog_log "Migrated linked settings at $live"
    elif [ -s "$live" ]; then
        if ! cp "$live" "${live}.bak"; then
            flog_error "Could not back up $live."
            return 1
        fi
        flog_log "Backed up existing settings to ${live}.bak"
    fi

    merge_fragments "$live" "$fragments/defaults.yml" "$live" "$fragments/managed.yml" || return 1
    flog_success "Merged omp settings into $live"
}

# Codex owns the plugin cache and updates config.toml through its CLI.
install_codex_marketplace_plugins() {
    local source="$1" marketplace="${2#*@}" plugins plugin status=0 needs_marketplace=0
    shift
    local pending=()

    if ! plugins=$(codex plugin list --marketplace "$marketplace" --available --json </dev/null) ||
        ! jq -e '(.installed | type == "array") and (.available | type == "array")' <<<"$plugins" >/dev/null; then
        flog_error "Could not read the Codex plugin inventory for $marketplace"
        return 1
    fi
    for plugin in "$@"; do
        if jq -e --arg id "$plugin" 'any(.installed[]; .pluginId == $id)' <<<"$plugins" >/dev/null; then
            flog_log "$plugin is already installed"
        else
            pending+=("$plugin")
            if ! jq -e --arg id "$plugin" 'any(.available[]; .pluginId == $id)' <<<"$plugins" >/dev/null; then
                needs_marketplace=1
            fi
        fi
    done
    [ "${#pending[@]}" -gt 0 ] || return 0

    if [ "$needs_marketplace" -eq 1 ] && ! codex plugin marketplace add "$source" </dev/null; then
        flog_error "Could not add Codex marketplace $source"
        return 1
    fi

    for plugin in "${pending[@]}"; do
        if ! codex plugin add "$plugin" </dev/null; then
            flog_error "Could not install Codex plugin $plugin"
            status=1
        fi
    done
    return "$status"
}

install_codex() {
    local codex_home="${CODEX_HOME:-$HOME/.codex}"
    local claude_settings="$DOTFILE_PATH/lib/claude/settings"
    local context7 servers worktrunk status=0

    link_agent_path "$DOTFILE_PATH/skel/AGENTS.md" "$codex_home/AGENTS.md" || status=1

    if i_dont_have codex; then
        flog_warn "codex is not installed. Skipping its plugins."
        return "$status"
    fi
    if ! context7=$(jq -r '.enabledPlugins["context7@claude-plugins-official"] == true' "$claude_settings/30-plugins.json"); then
        flog_error "Could not read the shared Context7 selection"
        status=1
    elif [ "$context7" = true ]; then
        if ! servers=$(codex mcp list --json </dev/null); then
            flog_error "Could not read the configured Codex MCP servers"
            status=1
        elif jq -e 'any(.[]; .name == "context7")' <<<"$servers" >/dev/null; then
            flog_log "Context7 is already configured in Codex"
        else
            install_codex_marketplace_plugins upstash/context7 context7@context7-marketplace || status=1
        fi
    fi

    if i_have wt; then
        if ! worktrunk=$(jq -r 'if .enabledPlugins["worktrunk@worktrunk"] == true
            then .extraKnownMarketplaces.worktrunk.source.repo // error("missing marketplace source")
            else empty end' "$claude_settings/tool.wt.json"); then
            flog_error "Could not read the shared Worktrunk marketplace source"
            status=1
        elif [ -n "$worktrunk" ]; then
            install_codex_marketplace_plugins "$worktrunk" worktrunk@worktrunk worktrunk-markers@worktrunk || status=1
        fi
    else
        flog_log "wt is not installed. Skipping its Codex plugins."
    fi
    return "$status"
}

install_kimi_context7() {
    local live="$1" input=/dev/null enabled updated tmp

    if ! enabled=$(jq -r '.enabledPlugins["context7@claude-plugins-official"] == true' \
        "$DOTFILE_PATH/lib/claude/settings/30-plugins.json"); then
        flog_error "Could not read the shared Context7 selection"
        return 1
    fi
    [ "$enabled" = true ] || return 0

    if [ -L "$live" ]; then
        flog_warn "Keeping the existing Kimi MCP configuration link at $live"
        return 0
    fi
    [ ! -e "$live" ] || input="$live"
    if ! updated=$(jq -s --arg input "$input" '
        (if $input == "/dev/null" then {} elif length == 1 then .[0]
         else error("expected a single MCP configuration") end)
        | if type != "object" then error("expected an MCP configuration object") else . end
        | if (.mcpServers | type) as $type | $type != "object" and $type != "null"
          then error("expected mcpServers to be an object") else . end
        | if (.mcpServers // {} | has("context7")) then empty
          else .mcpServers.context7 = {url: "https://mcp.context7.com/mcp"} end
    ' "$input"); then
        flog_error "Could not read the Kimi MCP configuration at $live"
        return 1
    fi
    if [ -z "$updated" ]; then
        flog_log "Context7 is already configured in Kimi Code"
        return 0
    fi

    if ! tmp=$(mktemp "${live}.XXXXXX"); then
        flog_error "Could not create a temporary Kimi MCP configuration"
        return 1
    fi
    if ! printf '%s\n' "$updated" >"$tmp" || ! mv -f "$tmp" "$live"; then
        rm -f "$tmp"
        flog_error "Could not write Kimi MCP configuration to $live"
        return 1
    fi
    flog_success "Configured Context7 in Kimi Code"
}

install_kimi_code() {
    local kimi_home="${KIMI_CODE_HOME:-$HOME/.kimi-code}" status=0

    if i_dont_have kimi; then
        flog_log "kimi is not installed. Skipping its configuration."
        return 0
    fi
    if ! mkdir -p "$kimi_home"; then
        flog_error "Could not create the Kimi Code directory at $kimi_home"
        return 1
    fi

    link_agent_path "$DOTFILE_PATH/skel/AGENTS.md" "$kimi_home/AGENTS.md" || status=1
    if [ ! -e "$kimi_home/tui.toml" ] && [ ! -L "$kimi_home/tui.toml" ]; then
        if (set -o noclobber; cat "$DOTFILE_PATH/lib/kimi/tui.toml" >"$kimi_home/tui.toml"); then
            flog_success "Wrote Kimi Code preferences to $kimi_home/tui.toml"
        else
            flog_error "Could not write Kimi Code preferences to $kimi_home/tui.toml"
            status=1
        fi
    fi
    install_kimi_context7 "$kimi_home/mcp.json" || status=1
    KIMI_CODE_HOME="$kimi_home" python3 "$DOTFILE_PATH/lib/kimi/import-plugins.py" || status=1
    return "$status"
}
