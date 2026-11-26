```sh
git clone https://github.com/zetlen/dotfiles.git .dotfiles && \
  cd .dotfiles && \
  ./install_dotfiles.sh
```

### Optional tools

The optional tools step offers Neovim, Claude Code, Codex, oh-my-pi, and Kimi Code
individually. Mise records accepted agent installs in its global config. The
Neovim option links the editor toolchain config, which includes language
servers. Run the installer interactively to opt in. `-y` skips new optional
installs. The configuration steps also run on machines where you skip these
installs.

### Agent setup

The shared agent skills step clones `skulls` beside `.dotfiles` and links its
skill directories into `~/.agents/skills` for Codex, oh-my-pi, and Kimi Code.
Claude Code receives the same links in `~/.claude/skills`. Existing skill
entries take precedence.
Pull changes in the `skulls` checkout to update the linked skills.

The oh-my-pi setup merges the fragments in `lib/omp/config` into
`~/.omp/agent/config.yml`.

The Codex step links the shared `AGENTS.md` into `$CODEX_HOME` or `~/.codex`.
The Claude settings fragments select Context7 and Worktrunk for both harnesses.
Codex installs their native plugins through its CLI and keeps its own
`config.toml` and plugin cache. Worktrunk requires `wt` on `PATH`. Context7
uses its bundled MCP server when the host has no Context7 configuration.

The Kimi Code step links the shared `AGENTS.md` into `$KIMI_CODE_HOME` or
`~/.kimi-code`. It seeds a missing `tui.toml` with auto-updates disabled so
mise handles upgrades. It adds Context7 to `mcp.json` when the shared Claude
settings enable it and Kimi Code has no Context7 entry. The installer registers
skills from enabled, user-installed Claude Code plugins and adapts the
Commit Commands plugin for Kimi. The Worktrunk plugin also requires `wt` on
`PATH`. Kimi keeps its existing plugin entries and enablement settings.
Claude-specific hooks and language servers require their own integration.
