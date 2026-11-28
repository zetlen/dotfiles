# Completion for ompo and ompp (lib/common/65-helpers-omp.sh): the first
# argument completes overlay names, plus "default" for the config.yml roles.
# -V keeps each group unsorted and the sort style covers fzf-tab, which
# re-sorts matches on its own, so "default" stays first.

_ompo() {
    local -a overlays
    overlays=(default "$DOTFILE_PATH"/lib/omp/overlays/*.yml(N:t:r))
    overlays=(${overlays:#metered})
    (( CURRENT == 2 )) && _describe -V 'overlay' overlays
}

_ompp() {
    local -a setups overlays
    setups=(default "$DOTFILE_PATH"/lib/omp/overlays/metered/*.yml(N:t:r))
    overlays=("$DOTFILE_PATH"/lib/omp/overlays/*.yml(N:t:r))
    overlays=(${overlays:#metered})
    (( CURRENT == 2 )) || return
    _describe -V 'metered setup' setups
    _describe -V 'subscription overlay' overlays
}

# This file is sourced before compinit runs, and compinit must only run once
# (after all fpath changes) or the zcompdump cache rebuilds on every startup.
# skel/.zshrc calls this after its compinit; the guard covers any other entry
# point where the completion system never comes up.
__omp_register_completions() {
    (( $+functions[compdef] )) || return 0
    compdef _ompo ompo
    compdef _ompp ompp
    zstyle ':completion:*:*:(ompo|ompp):*' sort false
}
