OSNAME="$(get_os_id)"
OSPATH="$(get_os_dotfile_path)"

die_bc() {
    flog_error "Cannot proceed! $*"
    exit 1
}

confirm_cmd() {
    fmted="$(printf 'Run %s%s%s ?' "$__flog_startul" "$*" "$__flog_endul")"
    flog_confirm "$fmted" && eval "$*"
}

link_or_warn() {
    # $1 src_path, $2 tgt_path, $3 display name
    if ln -s "$1" "$2"; then
        flog_success "Symlinked $3 to $1"
    else
        flog_error "Failed to symlink $2 to $1"
        return 1
    fi
}

force_sync_link() {
    flog_warn "FORCE_SYNC_LINKS=1, overwriting"
    rm "$2"
    link_or_warn "$1" "$2" "$3"
}

install_optional_tools() {
    local entry command tool status=0

    for entry in "$@"; do
        command="${entry%%:*}"
        tool="${entry#*:}"
        if i_have "$command"; then
            flog_log "$command is already on PATH"
        elif flog_confirm "Install $command with mise?"; then
            if mise use --global "$tool@latest"; then
                flog_success "Installed $command with mise"
            else
                flog_error "Could not install $command with mise."
                status=1
            fi
        fi
    done
    return "$status"
}

install_optional_neovim() {
    local source="$DOTFILE_PATH/lib/vim/30-editor.toml"
    local target="$HOME/.config/mise/conf.d/30-editor.toml"

    if [ ! "$source" -ef "$target" ]; then
        if [ -e "$target" ] || [ -L "$target" ]; then
            flog_error "Could not enable the Neovim toolchain because $target already exists."
            return 1
        fi
        if ! mkdir -p "${target%/*}"; then
            flog_error "Could not create the parent directory for $target."
            return 1
        fi
        link_or_warn "$source" "$target" "30-editor.toml" || return 1
    fi
    if ! mise --yes install; then
        flog_error "Mise could not install the Neovim toolchain."
        return 1
    fi
    flog_success "Installed Neovim and its language servers with mise"

    if flog_confirm "Sync Neovim plugins?"; then
        mise x -- nvim --headless -c 'lua vim.pack.update(nil, { force = true })' -c 'qa!'
    fi
}

# merge_fragments <live_file> <fragment>...
#
# Deep-merges fragments over a live, app-owned JSON or YAML file, in argument
# order; the live file's extension picks the output format. Used where a file
# can be neither symlinked nor `include`d because the app rewrites it in place
# and its schema has no include directive: ~/.claude/settings.json (/config,
# /model, /plugin) and ~/.omp/agent/config.yml (a runtime model switch saves
# modelRoles). The repo owns fragments and the installer merges them.
#
# The live file itself may appear among the arguments; anything before it is
# a default that only seeds keys the host lacks. Not listed, it goes first.
#
# yq's `*` merges objects RECURSIVELY but replaces arrays WHOLESALE, and both
# halves are load-bearing: enabledPlugins is an object, so pinning a few
# plugins leaves the host's other choices alone, while permissions.ask is an
# array the repo therefore owns outright. A key no fragment declares is left
# exactly as the app wrote it.
#
# Writes through a temp file so a yq failure leaves the live file intact.
merge_fragments() {
    local live="$1" out=yaml f
    shift
    if [ "$#" -eq 0 ]; then
        flog_error "merge_fragments: no fragments given for $live"
        return 1
    fi
    if [ ! -s "$live" ]; then
        echo '{}' >"$live" || return 1
    fi
    for f in "$@"; do
        [ "$f" = "$live" ] && break
    done
    [ "$f" = "$live" ] || set -- "$live" "$@"
    [ "${live##*.}" = json ] && out=json
    if yq eval-all -o "$out" '. as $f ireduce ({}; . * $f)' "$@" >"${live}.tmp"; then
        mv "${live}.tmp" "$live"
    else
        rm -f "${live}.tmp"
        flog_error "yq failed to merge fragments; $live left untouched."
        return 1
    fi
}

sync_links_from_dir() {
    local src_dir="$1"
    local f src_path tgt_path tgt_dir tgt_orig tgt_old_path
    local files=()
    while IFS= read -r f; do
        files+=("${f#./}")
    done < <(cd "$src_dir" && find . -type f -o -type l)
    for f in "${files[@]}"; do
        src_path="$(normalize_dir "$src_dir" "$f")"
        tgt_path="$(normalize_dir "$HOME" "$f")"
        tgt_dir="$(dirname "$tgt_path")"
        if [ ! -d "$tgt_dir" ]; then
            flog_log "Creating directory $tgt_dir"
            mkdir -p "$tgt_dir"
        fi
        if [ -L "$tgt_path" ]; then
            tgt_orig="$(readlink "$tgt_path")"
            tgt_orig="$(normalize_dir "$tgt_orig")"
            if [ "$tgt_orig" = "$src_path" ]; then
                flog_log "$f is already symlinked to $src_path"
                if [ "$FORCE_SYNC_LINKS" = "1" ]; then
                    force_sync_link "$src_path" "$tgt_path" "$f"
                fi
            elif [ "${tgt_orig#$DOTFILE_PATH}" = "$tgt_orig" ]; then
                flog_warn "$f is already symlinked to ${tgt_orig}."
                if [ "$FORCE_SYNC_LINKS" = "1" ]; then
                    force_sync_link "$src_path" "$tgt_path" "$f"
                else
                    flog_warn "Not symlinking $src_path because $f is already symlinked to $tgt_orig."
                fi
            else
                flog_log "Updating symlink of $f to $src_path"
                rm "$tgt_path"
                link_or_warn "$src_path" "$tgt_path" "$f"
            fi
        elif [ -d "$tgt_path" ]; then
            # never fall through to `ln -s` here: it would silently create the
            # link *inside* this directory and report success
            flog_warn "A directory already exists at $tgt_path."
            flog_warn "Not symlinking $f. Move or remove $tgt_path, then run this again."
        elif [ -e "$tgt_path" ]; then
            flog_warn "A file already exists at $tgt_path."
            if flog_confirm "Replace with symlink to ${src_path}?"; then
                tgt_old_path="${tgt_path}.local"
                if [ -e "$tgt_old_path" ]; then
                    flog_warn "$tgt_old_path exists as well! Move or remove it first."
                else
                    mv "$tgt_path" "$tgt_old_path"
                    flog_success "Moved old $tgt_path to $tgt_old_path"
                    link_or_warn "$src_path" "$tgt_path" "$f"
                fi
            fi
        else
            link_or_warn "$src_path" "$tgt_path" "$f"
        fi
    done
}
