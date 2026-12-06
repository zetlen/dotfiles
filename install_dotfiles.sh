#!/bin/bash
# shellcheck disable=SC2059,SC2034

. "$HOME/.dotfiles/skel/.profile"
. "$HOME/.dotfiles/lib/common.sh"
. "$HOME/.dotfiles/lib/installing.sh"
. "$HOME/.dotfiles/lib/agents.sh"

case "$1" in
    --antigravity)
        install_antigravity
        exit $?
        ;;
    --antigravity-plugins)
        install_antigravity_plugins
        exit $?
        ;;
esac

if [ ! -d "$OSPATH" ]; then
    die_bc "Unknown OS '${OSNAME}'. Gotta install everything manually."
fi

__pkg_is_installed() {
    i_have "$1"
}

__pkg_is_available() {
    false
}

__pkg_install_all() {
    flog_warn "Could not detect what package manager to use. The following commands are expected in PATH:"
    __pkg_get_installable
    flog_warn "Install may fail without missing packages."
}

declare -a installed_pkgs
declare -a unavailable_pkgs
declare -a to_install

__pkg_get_installable() {
    installed_pkgs=()
    unavailable_pkgs=()
    to_install=()
    flog_log "Checking for packages: $*"
    for pkg in "$@"; do
        if i_dont_have "$pkg" && ! __pkg_is_installed "$pkg"; then
            if __pkg_is_available "$pkg"; then
                to_install+=("$pkg")
            else
                unavailable_pkgs+=("$pkg")
            fi
        else
            installed_pkgs+=("$pkg")
        fi
    done
    if ((${#installed_pkgs[@]})); then
        flog_success "Already installed: ${installed_pkgs[*]}"
    fi
    if ((${#unavailable_pkgs[@]})); then
        flog_error "Package manager doesn't have: ${unavailable_pkgs[*]}"
    fi
    if ((${#to_install[@]})); then
        flog_log "To install: ${to_install[*]}"
        echo "${to_install[*]}"
    else
        flog_success "Nothing to install, everything's here."
    fi
}

if REPO_PATH=$(git rev-parse --show-toplevel); then
    TAGFMT="-wip-$(date '+%H%M%Z')"
    flog_log "Installing zetlen dotfiles version" "${__flog_standouton}$(git describe --dirty="$TAGFMT" --tags --always)${__flog_standoutoff}"
else
    die_bc "This script must be run from the root of the zetlen/dotfiles Git repository, but no Git repository was detected."
fi

run_dotfile_steps() {

    __zdi_step_10__verifying_paths() {
        if [ "$REPO_PATH" != "$DOTFILE_PATH" ]; then
            die_bc "This repo is located in the directory ${REPO_PATH}, but it only works if it is checked out in ${DOTFILE_PATH}."
        fi
        flog_success "Repo path is $REPO_PATH"
        if [ "$(pwd)" != "$REPO_PATH" ]; then
            die_bc "Current directory is $(pwd). This script must be executed from its own directory, which is ${REPO_PATH}."
            return 1
        fi
        flog_success "Current directory is repo root"
    }

    __zdi_step_20__installing_system_packages() {
        flog_log "Finding package install routing for $OSNAME..."
        if [ ! -e "${OSPATH}/install.sh" ]; then
            flog_warn "No install script for OS "$OSNAME" present."
        else
            . "${OSPATH}/install.sh" || die_bc "Error running install script ${OSPATH}/install.sh"
            flog_success "Found ${OSPATH}/install.sh"
            __pkg_install_all
        fi
    }

    __zdi_step_30__linking_to_homedir() {
        flog_indent 1
        sync_links_from_dir "${DOTFILE_PATH}/skel"
        flog_indent 1
        [ -d "${OSPATH}/skel" ] && flog_log "Installing dotfiles specific to ${OSNAME}..." && sync_links_from_dir "${OSPATH}/skel"
        flog_success All dotfiles symlinked.
        flog_indent -1
    }

    __zdi_step_40__writing_gitconfig() {
        GITCONFIG_BASEDIR="$(normalize_dir $DOTFILE_PATH lib/gitconfig)"
        if flog_confirm "Set git user.name to $(whoami)?"; then
            git config --global user.name "$(whoami)"
        fi
        if flog_confirm "Set git email and signing key to zetlen@gmail.com?"; then
            git config --global user.email "zetlen@gmail.com"
            gpg --show-key --keyid-format=long "${DOTFILE_PATH}/lib/bootstrap/gpg_z_pub.asc" |
                awk '$1 == "pub" {split($2, a, "/"); print a[2]}' |
                xargs git config --global user.signingkey
        fi
        git config --global include.path "${GITCONFIG_BASEDIR}/common.gitconfig" 'common.gitconfig'
        for GIT_TOOL in $(find "${GITCONFIG_BASEDIR}/tools/" -mindepth 1 -maxdepth 1 -type d -execdir basename {} \;); do
            GIT_TOOL_DIR="${GITCONFIG_BASEDIR}/tools/${GIT_TOOL}"
            GIT_TOOL_CONFIG="${GIT_TOOL_DIR}/.gitconfig"
            if command -v "$GIT_TOOL" &>/dev/null; then
                flog_success "${__flog_color_green}${GIT_TOOL}${__flog_color_normal} is available, enabling it in .gitconfig"
                # --fixed-value: match the existing include literally rather than as a regex on the tool name
                [ -f "$GIT_TOOL_CONFIG" ] && git config --global --fixed-value include.path "$GIT_TOOL_CONFIG" "$GIT_TOOL_CONFIG"
                [ -x "${GIT_TOOL_DIR}/install.sh" ] && "${GIT_TOOL_DIR}/install.sh"
            else
                [ -f "$GIT_TOOL_CONFIG" ] && git config --global --fixed-value --unset include.path "$GIT_TOOL_CONFIG"
                [ -x "${GIT_TOOL_DIR}/uninstall.sh" ] && "${GIT_TOOL_DIR}/uninstall.sh"
            fi
        done
        flog_success "Built .gitconfig"
    }

    __zdi_step_50__installing_bash_extras() {
        if [ ! -f "$HOME/.bash-git-prompt/gitprompt.sh" ]; then
            flog_warn "Git prompt not found. Cloning bash-git-prompt repository to .bash-git-prompt"
            git clone --depth=1 https://github.com/magicmonty/bash-git-prompt.git "$HOME/.bash-git-prompt"
        fi
        flog_success "Nice bash prompt installed."
    }

    __zdi_step_60__installing_tool_versions() {
        if i_dont_have rustup; then
            flog_log "Installing rustup"
            curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal
        else
            flog_log "Updating rustup"
            rustup update
        fi
        flog_log "Installing cargo-binstall"
        curl -L --proto '=https' --tlsv1.2 -sSf https://raw.githubusercontent.com/cargo-bins/cargo-binstall/main/install-from-binstall-release.sh | bash

        if i_dont_have mise; then
            flog_log "Installing mise"
            curl https://mise.run | sh
            __dotfiles_setup_path
        fi
        flog_log "Installing all mise versions"
        mise bootstrap
    }

    __zdi_step_70__setting_up_zsh() {
        if i_dont_have zsh; then
            flog_error "zsh is not installed!"
            return 1
        elif ! grep -qF zsh /etc/shells; then
            flog_error "zsh was not listed as an acceptable shell in /etc/shells!"
            return 1
        elif [[ "$SHELL" = "$(command -v zsh)" ]] || confirm_cmd "sudo usermod --shell $(command -v zsh) $(whoami)"; then
            flog_confirm "Run zsh to set up initial environment?" && zsh "$HOME/.zshrc"
            flog_success "zsh has been installed!"
        fi
    }

    __zdi_step_80__setting_up_editors() {
        # Plain vim: lightweight, vim-plug.
        if [ ! -e ~/.vim/autoload/plug.vim ]; then
            TO_DOWNLOAD="https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim"
            flog_warn "Missing vim plugins."

            flog_log "Downloading ${__flog_startul}${TO_DOWNLOAD}${__flog_endul}"
            curl -fLo ~/.vim/autoload/plug.vim --create-dirs "$TO_DOWNLOAD"
        fi
        flog_success "Vim and vim-plug are installed."
        if flog_confirm "Launch vim and update plugins?"; then
            mise x -- vim +PlugUpgrade +PlugUpdate +qall
        fi
    }

    __zdi_step_85__installing_optional_tools() {
        local status=0
        if [ -n "${FLOG_CONFIRM_ALL:-}" ] || [ ! -t 0 ]; then
            flog_log "Skipping optional tools. Each install requires an interactive choice."
            return 0
        fi
        if i_dont_have mise; then
            flog_error "Install mise before choosing optional tools."
            return 1
        fi

        if flog_confirm "Install Neovim and its language servers with mise?"; then
            install_optional_neovim || status=1
        fi
        install_optional_tools claude:claude-code codex:codex omp:oh-my-pi agy:agy herdr:herdr || status=1
        return "$status"
    }

    # ~/.claude/settings.json can be neither symlinked nor `include`d: Claude
    # Code rewrites it in place (/config, /model, /plugin) and its schema has
    # no include directive. So this is the gitconfig treatment, not the vimrc
    # one -- fragments in the repo, deep-merged over an app-owned live file.
    # Only keys a fragment declares are managed; everything else survives.
    #
    # Deliberately left unmanaged, so do not add fragments for them:
    #   model                     names drift; pinning one guarantees a stale
    #                             value later
    #   hooks                     plugins write absolute paths, and the tools
    #                             behind them are not on every host (the herdr
    #                             hook even declares itself herdr-owned and
    #                             overwritten on reinstall)
    #   theme, editorMode,        toggled from inside the app; managing them
    #   effortLevel, tui          means an install run silently reverts /config
    #   permissions.allow,        grown per-host by answering prompts
    #   permissions.defaultMode
    # enabledPlugins is only partly managed: a fragment pins a small core and
    # leaves every other plugin key on the host alone (see the merge helper).
    __zdi_step_90__writing_claude_settings() {
        local claude_dir live frag_dir frag tool
        local frags=()
        claude_dir="$(normalize_dir "$HOME" .claude)"
        live="$(normalize_dir "$claude_dir" settings.json)"
        frag_dir="$(normalize_dir "$DOTFILE_PATH" lib/claude/settings)"

        if i_dont_have yq; then
            flog_error "yq is not installed, so settings fragments cannot be merged."
            return 1
        fi

        mkdir -p "$claude_dir"
        if [ -s "$live" ]; then
            cp "$live" "${live}.bak"
            flog_log "Backed up existing settings to ${live}.bak"
        fi

        for frag in "${frag_dir}"/[0-9]*.json; do
            [ -e "$frag" ] && frags+=("$frag")
        done

        # tool.<command>.json applies only where <command> exists, exactly as
        # tool.*.gitconfig does. Note the asymmetry: git config --unset removes
        # a stale include, but there is no way to subtract merged JSON, so keys
        # from a tool that later disappears linger (inert) in settings.json.
        for frag in "${frag_dir}"/tool.*.json; do
            [ -e "$frag" ] || continue
            tool="${frag##*/tool.}"
            tool="${tool%.json}"
            if i_have "$tool"; then
                flog_success "${__flog_color_green}${tool}${__flog_color_normal} is available, merging $(basename "$frag")"
                frags+=("$frag")
            else
                flog_warn "${tool} not found, skipping $(basename "$frag")"
            fi
        done

        if ((${#frags[@]} == 0)); then
            flog_warn "No settings fragments found in ${frag_dir}"
            return 1
        fi

        merge_fragments "$live" "${frags[@]}" || return 1
        flog_success "Merged ${#frags[@]} fragment(s) into ${live}"
    }

    __zdi_step_95__setting_up_omp() {
        install_omp
    }

    __zdi_step_96__linking_shared_agent_skills() {
        install_shared_agent_skills
    }

    # Herdr records installed plugins in ~/.config/herdr/plugins.json, which
    # holds absolute paths and is rewritten by every install, so it cannot be
    # linked. lib/herdr/plugins lists the sources instead, and this installs
    # each one the host lacks or has at a different ref. Deleting a line does
    # not uninstall the plugin. Plugin config files are linked from skel.
    __zdi_step_97__installing_herdr_plugins() {
        local list installed src
        local args=()
        list="$(normalize_dir "$DOTFILE_PATH" lib/herdr/plugins)"

        if i_dont_have herdr; then
            flog_warn "herdr is not installed, skipping its plugins."
            return 0
        fi

        installed="$(herdr plugin list --json | jq -r '.result.plugins[].source
            | select(.kind == "github")
            | "\(.owner)/\(.repo)" + (if .requested_ref then "@\(.requested_ref)" else "" end)')" || {
            flog_error "Could not read the installed herdr plugins."
            return 1
        }

        while read -r src; do
            [[ -z "$src" || "$src" == \#* ]] && continue
            if grep -qxF "$src" <<<"$installed"; then
                flog_success "$src is installed"
                continue
            fi
            args=("${src%@*}")
            [[ "$src" == *@* ]] && args+=(--ref "${src#*@}")
            # stdin is the list file; install must not read it. mise x puts
            # build toolchains such as go on PATH.
            if mise x -- herdr plugin install --yes "${args[@]}" </dev/null; then
                flog_success "Installed herdr plugin $src"
            else
                flog_error "Could not install herdr plugin $src"
            fi
        done <"$list"
    }

    __zdi_step_98__setting_up_codex() {
        install_codex
    }

    __zdi_step_99__setting_up_antigravity() {
        install_antigravity
    }

    # Defining a step function is registering it: declare -fF lists them in
    # lexicographic order, which is why the NN prefix is zero-padded with gaps
    # of 10, the same convention as lib/common/*.sh and lib/vim/common/*.vim.
    # Two digits sort the way they read where one does not -- a step 9 followed
    # by a step 10 would run the 10th first, ahead of the path check that
    # refuses to install from the wrong directory -- and the gaps leave room to
    # insert a step without renumbering its neighbours.
    #
    # Everything after the second __ is the label, underscores shown as spaces.
    # The counter is the step's position, never its prefix, so renumbering is
    # invisible in the output.
    local __zdi_installers=($(IFS=$'\n' declare -fF | grep -Eo '\b__zdi_step_.+__.*$'))

    local installer
    local label status=0
    local total_steps="${#__zdi_installers[@]}"
    for ((i = 0; i < $total_steps; i++)); do
        installer="${__zdi_installers[$i]}"
        label="${installer#__zdi_step_*__*}"
        flog_log "${__flog_color_standout}${label//_/ }${__flog_color_normal} ($((i + 1)) of $total_steps)"
        if flog_confirm "proceed?"; then
            flog_indent 2
            if ! "$installer"; then
                flog_error "Step failed: ${label//_/ }"
                status=1
            fi
            flog_indent -2
            echo ''
        fi
    done
    [ "$status" -eq 0 ] || return "$status"

    flog_confirm "run new zsh shell to initialize new plugins" &&
        exec zsh -l ||
        flog_warn "next new shell may be slow to load"
}

if [[ "$1" == "-y" ]]; then
    FLOG_CONFIRM_ALL=1
fi

FLOG_CONFIRM_ALL=${FLOG_CONFIRM_ALL} run_dotfile_steps
