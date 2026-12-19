# Overlays in lib/omp/overlays select a set of model roles for one omp
# process, without writing ~/.omp/agent/config.yml.

# Starts omp with the named subscription overlay (claude, gemini, ...).
# With no arguments, uses the repo's roles from lib/omp/config/defaults.yml.
# "current" starts omp with the config.yml roles and no overlay.
ompo() {
    local dir="$DOTFILE_PATH/lib/omp/overlays"
    if [ "$1" = current ]; then
        shift
        omp "$@"
        return
    fi
    if [ $# -eq 0 ]; then
        omp --config "$DOTFILE_PATH/lib/omp/config/defaults.yml"
        return
    fi
    if [ "$1" = metered ] || [ ! -f "$dir/$1.yml" ]; then
        echo "ompo: no overlay named '$1' in $dir" >&2
        return 1
    fi
    local name="$1"
    shift
    omp --config "$dir/$name.yml" "$@"
}

# Starts omp with lib/omp/overlays/metered.yml, which allows pay-per-token
# providers and fallbacks for this session only. A first argument naming a
# metered setup (gemini, glm, ...) or a subscription overlay (claude,
# gemini, ...) loads it as well; "current" keeps the config.yml roles.
ompp() {
    local dir="$DOTFILE_PATH/lib/omp/overlays" setup=()
    if [ "$1" = current ]; then
        shift
    elif [ -n "$1" ] && [ -f "$dir/metered/$1.yml" ]; then
        setup=(--config "$dir/metered/$1.yml")
        shift
    elif [ -n "$1" ] && [ "$1" != metered ] && [ -f "$dir/$1.yml" ]; then
        setup=(--config "$dir/$1.yml")
        shift
    fi
    omp --config "$dir/metered.yml" "${setup[@]}" "$@"
}
