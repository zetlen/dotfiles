```sh
git clone https://github.com/zetlen/dotfiles.git .dotfiles && \
  cd .dotfiles && \
  ./install_dotfiles.sh
```

### Optional tools

The optional tools step offers Neovim, Claude Code, Codex, oh-my-pi, and Antigravity
individually. Mise records accepted installs in its global config. The Neovim option links the editor toolchain config, which includes
language servers. Run the installer interactively to opt in. `-y` skips new
optional installs. The configuration steps also run on machines where you skip
these installs.

### Agent setup

The shared agent skills step clones `skulls` beside `.dotfiles` and links its
skill directories into `~/.agents/skills` for Codex and oh-my-pi.
Claude Code receives the same links in `~/.claude/skills`. Existing skill
entries take precedence. The step removes links to skills that `skulls` no
longer has.
Pull changes in the `skulls` checkout to update the linked skills.

The oh-my-pi setup merges the fragments in `lib/omp/config` into
`~/.omp/agent/config.yml`. The merged settings keep omp on subscription and
free models. The repo owns `retry.fallbackChains` and `modelPresets`, so each
run replaces the first and removes the second.
Named sets of model roles live as overlays in `lib/omp/overlays`
and apply to one session at a time: `ompo claude` starts omp with the Claude
roles, `ompo` alone uses the repo roles from
`lib/omp/config/defaults.yml`, and `ompo current` uses whatever is in
`~/.omp/agent/config.yml`. The `ompp` shell function starts a session that may also use
pay-per-token providers: `ompp` alone adds paid fallbacks, and
`ompp gemini` also selects the Gemini roles from `lib/omp/overlays/metered`.

The Codex step links the shared `AGENTS.md` into `$CODEX_HOME` or `~/.codex`.
It merges `lib/codex/config.yml` into `config.toml` there on every install and
saves the prior config as `config.toml.bak`. Settings in the fragment take
precedence, and other values in the live config carry forward.
The Claude settings fragments select Context7 and Worktrunk for both harnesses.
Codex installs their native plugins through its CLI. Worktrunk requires `wt` on
`PATH`. Context7 uses its bundled MCP server when the host has no Context7
configuration.

The Antigravity step links the shared instructions and statusline into
`~/.gemini/`. It registers `~/.agents/skills` in `~/.gemini/config/skills.json`
and merges `lib/antigravity/settings/*.json` into
`~/.gemini/antigravity-cli/settings.json`. It backs up existing settings as
`settings.json.bak` and preserves local approval rules.

Run `~/.dotfiles/install_dotfiles.sh --antigravity` to apply just this setup
without running the other dotfiles steps or installing plugins.

Start `agy` to sign in before setting up plugins. Then run
`~/.dotfiles/install_dotfiles.sh --antigravity-plugins` to install the native
Context7 plugin if selected in `lib/claude/settings/30-plugins.json` and import
enabled user-scope Claude Code plugins with `agy plugin import claude`.
