#!/usr/bin/env zsh
# Regression test for cached_shell_init (commit 82a5d69): tool init scripts it
# sources must be able to change global shell state. starship's init script
# runs `setopt promptsubst`; if function-local option scoping swallows it, the
# prompt renders as the literal text "$(starship prompt ...)".
#
# Each check launches a fresh interactive zsh that runs this repo's .zshrc in a
# scratch HOME. Plugins are empty local stubs, so nothing is cloned and the
# user's own plugins, caches and .zshrc.local files stay out.

# The checks run with a PATH of starship and the system folders only, so other
# tools (atuin, wt, mise) count as missing. A mise shim reads mise's config
# from HOME, which the checks replace, so look past it for the real binary.
if ! starship=$(path=(${path:#*/mise/shims}) whence -p starship || mise which starship 2>/dev/null); then
    print "FAIL starship is not installed; install it from https://starship.rs"
    exit 1
fi
zsh_bin=$(whence -p zsh)

repo=${0:A:h:h}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
ln -s $repo $scratch/.dotfiles
ln -s $repo/skel/.zshrc $scratch/.zshrc
plugins=$scratch/.config/zsh/plugins
for p in fzf-tab zsh-vi-mode zsh-claudecode-completion zsh-bitwarden \
    zsh-completion-generators zsh-completions; do
    mkdir -p $plugins/$p && : >$plugins/$p/$p.plugin.zsh
done
print 'zvm_bindkey() { :; }' >$plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh
touch $scratch/.config/zsh/.zsh-plugins-updated

fail=0
check() {
    local name=$1 expr=$2
    if env -u CLAUDECODE -u ANTIGRAVITY_AGENT -u GEMINI_CLI -u ZDOTDIR \
        -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u STARSHIP_CONFIG \
        HOME=$scratch SIMPLE_PROMPT= PATH=${starship:h}:/usr/bin:/bin \
        $zsh_bin -ic "$expr" </dev/null >/dev/null 2>&1; then
        print "ok   $name"
    else
        print "FAIL $name"
        fail=1
    fi
}

check "promptsubst survives shell startup" '[[ -o promptsubst ]]'
check "starship owns PROMPT"               '[[ $PROMPT == *starship* ]]'
# .zshrc's last command sets $? for the first prompt; optional-tool skips
# (e.g. cached_shell_init when wt is absent) must not leave it nonzero
check "startup leaves \$? clean"           'true_status=$?; [[ $true_status == 0 ]]'

exit $fail
