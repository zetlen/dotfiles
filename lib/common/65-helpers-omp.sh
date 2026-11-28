# Overlays in lib/omp/overlays select a set of model roles for one omp
# process, without writing ~/.omp/agent/config.yml.

# Starts omp with the named subscription overlay (claude, gpt, ...).
ompo() {
    local dir="$DOTFILE_PATH/lib/omp/overlays"
    if [ -z "$1" ] || [ "$1" = metered ] || [ ! -f "$dir/$1.yml" ]; then
        echo "ompo: no overlay named '$1' in $dir" >&2
        return 1
    fi
    local name="$1"
    shift
    omp --config "$dir/$name.yml" "$@"
}

# Starts omp with lib/omp/overlays/metered.yml, which allows pay-per-token
# providers and fallbacks for this session only. A first argument naming an
# overlay in lib/omp/overlays/metered (gemini, glm, ...) loads it as well.
ompp() {
    local dir="$DOTFILE_PATH/lib/omp/overlays" setup=()
    if [ -n "$1" ] && [ -f "$dir/metered/$1.yml" ]; then
        setup=(--config "$dir/metered/$1.yml")
        shift
    fi
    omp --config "$dir/metered.yml" "${setup[@]}" "$@"
}
