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

# Removes links in $1 that point into the skills folder $2 at a skill that
# no longer exists there. Links to anything else, and real folders, stay.
prune_agent_skill_links() {
    local dir="$1" skills="$2" link target status=0
    for link in "$dir"/*; do
        [ -L "$link" ] || continue
        target="$(readlink "$link")"
        case "$target" in
            "$skills"/*) ;;
            *) continue ;;
        esac
        [ -e "$link" ] && continue
        if rm "$link"; then
            flog_log "Removed $link because $target no longer exists"
        else
            flog_error "Could not remove the stale link $link"
            status=1
        fi
    done
    return "$status"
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
    prune_agent_skill_links "$HOME/.agents/skills" "$checkout/skills" || status=1
    prune_agent_skill_links "$HOME/.claude/skills" "$checkout/skills" || status=1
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

    # The repo owns these maps outright. merge_fragments never deletes a key,
    # so an entry removed from managed.yml, or a preset omp saved, would
    # otherwise stay in the live file. A stale preset can route a session to
    # pay-per-token models.
    if [ -s "$live" ]; then
        if ! yq eval 'del(.modelPresets) | del(.retry.fallbackChains)' "$live" >"${live}.tmp" ||
            ! mv "${live}.tmp" "$live"; then
            rm -f "${live}.tmp"
            flog_error "Could not clear repo-owned omp settings from $live."
            return 1
        fi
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

install_codex_config() {
    local live="$1" input=/dev/null pending

    if i_dont_have yq; then
        flog_error "yq is not installed, so Codex settings cannot be merged."
        return 1
    fi
    [ ! -e "$live" ] || input="$live"
    if ! pending=$(mktemp "${live}.tmp.XXXXXX"); then
        flog_error "Could not create a temporary file for $live"
        return 1
    fi

    if CODEX_CONFIG_FRAGMENT="$DOTFILE_PATH/lib/codex/config.yml" \
        yq eval -p toml -o toml '. * load(strenv(CODEX_CONFIG_FRAGMENT))' "$input" >"$pending" &&
        { [ ! -s "$live" ] || cp -p "$live" "${live}.bak"; } &&
        mv -f "$pending" "$live"; then
        flog_success "Merged Codex settings into $live"
    else
        rm -f "$pending"
        flog_error "Could not merge Codex settings into $live"
        return 1
    fi
}

install_codex() {
    local codex_home="${CODEX_HOME:-$HOME/.codex}"
    local claude_settings="$DOTFILE_PATH/lib/claude/settings"
    local context7 servers worktrunk status=0

    link_agent_path "$DOTFILE_PATH/skel/AGENTS.md" "$codex_home/AGENTS.md" || status=1
    install_codex_config "$codex_home/config.toml" || status=1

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

install_antigravity_settings() {
    local agy_dir live frag_dir frag tool input=/dev/null pending
    local frags=()
    agy_dir="$(normalize_dir "$HOME" .gemini/antigravity-cli)"
    live="$(normalize_dir "$agy_dir" settings.json)"
    frag_dir="$(normalize_dir "$DOTFILE_PATH" lib/antigravity/settings)"

    if i_dont_have jq; then
        flog_error "jq is not installed, so Antigravity settings cannot be merged."
        return 1
    fi
    if ! mkdir -p "$agy_dir"; then
        flog_error "Could not create the parent directory for $live."
        return 1
    fi

    for frag in "${frag_dir}"/[0-9]*.json; do
        [ -e "$frag" ] && frags+=("$frag")
    done

    for frag in "${frag_dir}"/tool.*.json; do
        [ -e "$frag" ] || continue
        tool="${frag##*/tool.}"
        tool="${tool%.json}"
        if i_have "$tool"; then
            # shellcheck disable=SC2154
            flog_success "${__flog_color_green}${tool}${__flog_color_normal} is available, merging $(basename "$frag")"
            frags+=("$frag")
        else
            flog_warn "${tool} not found, skipping $(basename "$frag")"
        fi
    done

    if ((${#frags[@]} == 0)); then
        flog_warn "No Antigravity settings fragments found in ${frag_dir}"
        return 1
    fi

    [ ! -s "$live" ] || input="$live"
    if ! pending=$(mktemp "${live}.tmp.XXXXXX"); then
        flog_error "Could not create a temporary file for $live."
        return 1
    fi

    if jq -ne '
        reduce inputs as $fragment ({};
            if ($fragment | type) != "object" then error("Expected a settings object") else . end
            | (.permissions.ask // []) as $ask
            | . * $fragment
            | if $fragment.permissions.ask == null then .
              elif ($fragment.permissions.ask | type) != "array" or ($ask | type) != "array"
              then error("Expected an array of approval rules")
              else .permissions.ask = (
                  reduce ($ask[], $fragment.permissions.ask[]) as $rule
                      ([]; if index($rule) == null then . + [$rule] else . end)
              )
              end
        )
    ' "$input" "${frags[@]}" >"$pending" &&
        { [ ! -s "$live" ] || cp -p "$live" "${live}.bak"; } &&
        mv -f "$pending" "$live"; then
        flog_success "Merged ${#frags[@]} Antigravity fragment(s) into ${live}"
    else
        rm -f "$pending"
        flog_error "Could not merge Antigravity settings into $live."
        return 1
    fi
}

install_antigravity_skills_manifest() {
    local manifest="$HOME/.gemini/config/skills.json"
    local skills_dir="$HOME/.agents/skills"
    local pending

    if i_dont_have jq; then
        flog_error "jq is not installed, so Antigravity skills.json cannot be updated."
        return 1
    fi
    if ! mkdir -p "${manifest%/*}"; then
        flog_error "Could not create the parent directory for $manifest."
        return 1
    fi
    if ! pending=$(mktemp "${manifest}.tmp.XXXXXX"); then
        flog_error "Could not create a temporary file for $manifest."
        return 1
    fi

    # Personal discovery manifests do not expand ~, so record the resolved $HOME path.
    if [ -s "$manifest" ]; then
        if ! jq -e 'type == "object"' "$manifest" >/dev/null 2>&1; then
            rm -f "$pending"
            flog_error "Existing $manifest is not a JSON object."
            return 1
        fi
        if jq --arg skills_dir "$skills_dir" '
            .entries = (
                (.entries // [])
                | if any(.[]; .path == $skills_dir) then . else . + [{"path": $skills_dir}] end
            )
        ' "$manifest" >"$pending" && mv -f "$pending" "$manifest"; then
            flog_success "Updated Antigravity skills manifest at $manifest"
        else
            rm -f "$pending"
            flog_error "Could not update Antigravity skills manifest at $manifest."
            return 1
        fi
    else
        if jq -n --arg skills_dir "$skills_dir" '{"entries": [{"path": $skills_dir}]}' >"$pending" &&
            mv -f "$pending" "$manifest"; then
            flog_success "Created Antigravity skills manifest at $manifest"
        else
            rm -f "$pending"
            flog_error "Could not create Antigravity skills manifest at $manifest."
            return 1
        fi
    fi
}

install_antigravity_plugins() {
    local claude_settings="$DOTFILE_PATH/lib/claude/settings"
    local mcp_config="$HOME/.gemini/config/mcp_config.json"
    local claude_plugins="$HOME/.claude/plugins"
    local installed context7 status=0

    if i_dont_have agy; then
        flog_error "Install and sign in to agy before setting up its plugins."
        return 1
    fi
    if i_dont_have jq; then
        flog_error "jq is not installed, so Antigravity plugins cannot be inspected."
        return 1
    fi

    if ! installed=$(agy plugin list --json </dev/null) ||
        ! jq -e 'type == "array"' <<<"$installed" >/dev/null; then
        flog_error "Could not read installed Antigravity plugins."
        return 1
    fi

    if ! context7=$(jq -r '.enabledPlugins["context7@claude-plugins-official"] == true' "$claude_settings/30-plugins.json"); then
        flog_error "Could not read the shared Context7 selection."
        status=1
    elif [ "$context7" = true ]; then
        if jq -e 'any(.[]; .name == "context7")' <<<"$installed" >/dev/null; then
            flog_log "Context7 plugin is already installed in Antigravity"
        elif [ -r "$mcp_config" ] &&
            jq -e '(.mcpServers | type == "object") and (.mcpServers | has("context7"))' "$mcp_config" >/dev/null 2>&1; then
            flog_log "Context7 MCP server is already configured in Antigravity"
        elif agy plugin install context7@antigravity-plugins-partners </dev/null; then
            flog_success "Installed Antigravity plugin context7@antigravity-plugins-partners"
        else
            flog_error "Could not install Context7. Marketplace installs require an active agy sign-in."
            status=1
        fi
    fi

    if [ -f "$claude_plugins/installed_plugins.json" ] ||
        { [ -d "$claude_plugins" ] && [ -n "$(ls -A "$claude_plugins" 2>/dev/null)" ]; }; then
        # Omit --force so an existing native plugin such as context7 stays intact.
        if agy plugin import claude </dev/null; then
            flog_success "Imported Claude Code plugins into Antigravity"
        else
            flog_error "Could not import Claude Code plugins into Antigravity"
            status=1
        fi
    else
        flog_log "No Claude Code plugins found under $claude_plugins; skipping import."
    fi

    return "$status"
}

install_antigravity() {
    local status=0 script="$HOME/.gemini/antigravity-cli/statusline.sh"
    local rules="$HOME/.gemini/AGENTS.md"
    if ! link_agent_path "$DOTFILE_PATH/skel/AGENTS.md" "$rules"; then
        status=1
    elif [ ! -f "$rules" ] || [ ! -r "$rules" ]; then
        flog_error "Cannot load Antigravity instructions: $rules is not a readable file."
        status=1
    fi
    if ! link_agent_path "$DOTFILE_PATH/skel/.gemini/antigravity-cli/statusline.sh" "$script"; then
        status=1
    elif [ ! -f "$script" ] || [ ! -x "$script" ]; then
        flog_error "Cannot configure Antigravity: $script is not an executable file."
        status=1
    else
        install_antigravity_settings || status=1
    fi
    install_antigravity_skills_manifest || status=1
    return "$status"
}
