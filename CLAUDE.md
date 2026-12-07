# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repo Is

Personal macOS dotfiles and system configuration for a developer machine. All config files are **symlinked** from this repo to the home directory by `setup.sh` — edits here are immediately live (no copy/sync step needed).

There is also an **Ubuntu port** for headless servers, driven by `setup-ubuntu.sh` + `aptfile-ubuntu`. It is strictly additive: files that needed changing have a `-ubuntu` sibling, and the macOS originals are never modified. See "Ubuntu Port" below before touching anything with a `-ubuntu` suffix.

The Ubuntu box is **Ghost**, the headless machine Claude Code works from. This repo holds config files that tools read and the scripts that install them. Services that run unattended on Ghost don't belong here. Personal Claude Code config (a user `CLAUDE.md`, Claude settings, plugins, MCP servers) doesn't belong here either: this repo is also cloned on a work computer, where none of it should land. Ghost's Claude Code managed policy stays, since only `setup-ubuntu.sh` installs it.

**Nothing depends outward.** Other repos may build on this one and assume it's installed. Nothing here may name them, link their files or call their scripts. The one exception is softwaregravy-sdlc, the plugin marketplace that holds the development process: this repo may name it and register it.

## Applying Changes by Type

| Change type | How it takes effect |
|---|---|
| `zshrc`, `vimrc`, `gitconfig`, `starship.toml`, `tmux.conf`, `screenrc`, etc. | Immediately via symlink; `source ~/.zshrc` to reload in the current shell session |
| `Brewfile` — add or remove packages | Run `brew bundle --file=Brewfile` after editing; `brew bundle cleanup --no-mas` to uninstall removed packages (`--no-mas` so it ignores App Store apps, which live in `Brewfile.mas`) |
| `Brewfile.mas` — Mac App Store apps | Installed by `setup.sh` (interactive — App Store requires sign-in/authorization, can't run unattended). Routine `brew bundle` against the main `Brewfile` never touches these |
| `setup.sh` Vim plugin list (`VIM_PACKAGES` array) | Run `setup.sh` again, or manually: `git clone <url> ~/.vim/pack/vendor/start/<name>` |
| `*-ubuntu` files (`zshrc-ubuntu`, `vimrc-ubuntu`, …) | Immediately via symlink on an Ubuntu box; `source ~/.zshrc` to reload. **macOS never reads these.** |
| `claude/managed-settings-ubuntu.json` | **Not** symlinked: `setup-ubuntu.sh` installs a root-owned copy at `/etc/claude-code/managed-settings.json`. Re-run `./setup-ubuntu.sh --skip-apt` to apply an edit, then restart Claude Code |
| `CODEX_GUARD` in `setup.sh` and `setup-ubuntu.sh` (`forced_login_method = "chatgpt"`) | **Not** symlinked: Codex writes `~/.codex/config.toml` itself, so each setup script makes sure that one line is at its top. Re-run `./setup-ubuntu.sh --skip-apt` on Ubuntu, or `setup.sh` on the Mac, to apply. Codex then refuses an API-key login, so `OPENAI_API_KEY` from `~/.keys` can't move it onto API billing. The Mac installs Codex as `cask "codex"` in the `Brewfile`; signing in (`codex login`, Sign in with ChatGPT) is a hand step on both |
| `aptfile-ubuntu` — add or remove packages | Run `./setup-ubuntu.sh` again (it re-runs apt), or just `sudo apt install <pkg>`. Removal is manual — there is no `brew bundle cleanup` equivalent |
| `iterm2/com.googlecode.iterm2.plist` | Not symlinked — iTerm2 reads/writes this file directly (Preferences > General > "Load preferences from a custom folder or URL", wired up by `setup.sh`). Edit via the iTerm2 GUI as normal; changes autosave into this file, then `git diff`/commit it. **Quit iTerm2 first** before hand-editing this file or running `defaults write com.googlecode.iterm2 ...` — iTerm2 holds the whole domain in memory and overwrites the file wholesale on its next save/quit |

## Key Conventions

- **pnpm over npm**: `npm` is aliased to warn and redirect. Use `p` (alias) or `pnpm` directly. Never suggest `npm install`.
- **Brewfile sync**: Run the `/brew-sync` skill weekly on the Mac. It runs `brew doctor`, upgrades outdated packages, regenerates the Brewfiles with `update_brewfile()` and opens a PR if they changed. `check_brew_sync` (in `zshrc`) reminds you at shell start when it hasn't run in a week, or when macOS has changed major version since. Both are **opt-in per machine**. `setup.sh` asks once and saves the answer, yes or no, in `~/.config/system_files/brew-sync`, outside the repo. Only a Mac whose file says `yes` gets the reminder, regenerates the Brewfile or opens a PR. The work computer says no, and since the repo is public, it never puts its package list into a PR. `/brew-sync` writes `brew-sync-last-run` beside it: the file's modified time is when it last ran, and its contents are the macOS version at the time. `update_brewfile()` dumps current Homebrew state to two files — `Brewfile` (taps/brews/casks/vscode, dumped with `--no-mas`) and `Brewfile.mas` (Mac App Store apps only). The split exists because App Store (`mas`) installs require interactive authorization and would otherwise break the non-interactive `brew bundle` flow.
- **API keys**: Loaded at shell startup from `~/.keys/` (not in this repo — gitignored). Key name templates are in `keys/`. Never commit real keys. There is no OpenAI key: OpenAI is reached only through Codex on its ChatGPT sign-in, never an API key.
- **Vim plugins**: Managed in the `VIM_PACKAGES` array in `setup.sh`. Plugins are cloned to `~/.vim/pack/vendor/start/<name>` during setup. Use the `/add-vim-plugin` skill to add new ones.
- **iTerm2 config**: Profiles, keybindings, hotkey-window bindings, and color schemes live in `iterm2/com.googlecode.iterm2.plist`, loaded via iTerm2's own "custom preferences folder" feature rather than a symlink. `setup.sh` points iTerm2 at that folder (skipped if iTerm2 is currently running, since it caches prefs in memory). To edit: quit iTerm2 if it's running, make the change, relaunch — never edit the plist while iTerm2 is open.

## Ubuntu Port

Tested on Ubuntu 24.04 "noble", x86_64, headless. Entrypoint is `setup-ubuntu.sh` (`setup.sh` now refuses to run on non-Darwin and points at it).

**Rule: never edit a macOS file to make Ubuntu work.** If a config needs to differ, add or update the `-ubuntu` sibling. If a change is portable, make it in *both* files and say so in the commit.

| Ubuntu-only file | Notes |
|---|---|
| `setup-ubuntu.sh` | apt instead of Homebrew. Phases are individually fail-soft; only "not Linux", "running as root", "repo missing", "sudo failed" and "zsh/git/curl absent after apt" abort the run |
| `aptfile-ubuntu` | The `Brewfile` analogue. One package per line, `#` comments. Names are filtered through `apt-cache show` before install so one bad name can't sink the batch |
| `zshenv-ubuntu` | Becomes `~/.zshenv`, the one file every zsh reads, so `~/.local/bin` (claude, starship, bat, fd) is on PATH for `zsh -c`, `zsh -lc` and `ssh ghost cmd` too, not just interactive shells. Ubuntu's `~/.profile` adds it only for bash and sh. Kept to PATH: it runs before every zsh command. No macOS sibling |
| `zshrc-ubuntu` | GNU vs BSD commands (`ls --color=auto`, `top -o %CPU`, `date +%s`, basename-only `--exclude-dir`); no `/opt/homebrew` or `/Applications` on PATH; every `eval "$(x init …)"` is guarded with `command -v` because this file is the login shell; tmux auto-attach on SSH |
| `vimrc-ubuntu` | Headless vim has no `+clipboard`, so copy goes over **OSC 52** via the `vim-oscyank` plugin. Vim 9.1 in noble has no native OSC 52 and never will (LTS doesn't rebase vim) |
| `tmux.conf-ubuntu` | `pbcopy` → OSC 52. `set -g set-clipboard on` is load-bearing: tmux only forwards an application's OSC 52 when the value is exactly `on`, not `external` |
| `gitconfig-ubuntu` | The same as `gitconfig` apart from its header comment, since the AI commit hook it left out was retired |
| `claude/managed-settings-ubuntu.json` | Ghost's Claude Code managed policy: starting permission mode `auto`, bypass-permissions mode disabled. Managed settings outrank `~/.claude/settings.json`, so the permission mode belongs here, not in the user settings. Installed as a root-owned **copy** in `/etc/claude-code/`, never a symlink: a link into this user-owned repo would let anything running as the user, unattended Claude workers included, loosen it. A differing existing file is copied into the run's backup directory first |
| `CHEATSHEET-ubuntu.md` | Ubuntu deltas to `CHEATSHEET.md` |

Not ported: `Brewfile`, `Brewfile.mas`, `iterm2/`, `iTerm2 State.itermexport`, `init.vim` (vestigial — `setup.sh` never linked it).

**Path convention differs:** macOS uses `~/workspace/system_files` (singular), the Ubuntu box uses `~/workspaces/system_files` (**plural**). `zshrc-ubuntu` sets `SYSTEM_FILES_DIR` accordingly.

**Never run `git lfs install` on the server** — `~/.gitconfig` is a symlink into this repo, so it would dirty the working tree. The lfs filter is already in `gitconfig-ubuntu`.

**Not available via apt**, installed separately by `setup-ubuntu.sh`: `mise`, `ngrok`, `tailscale` and `google-chrome-stable` (official signed apt repos; Chrome's package owns its own `.sources` file and keyring after the first install; Tailscale updates itself through its `auto-update` pref, which the script sets on every run, and `tailscale up` stays a manual login step), `starship` (`install.sh` into `~/.local/bin`), `zsh-fast-syntax-highlighting` (git clone into `~/.zsh`), `pnpm` (corepack, after mise installs node).

## setup.sh

Full machine bootstrap — creates all symlinks, installs Homebrew packages, sets up language runtimes via mise, and clones Vim plugins. Re-running is safe (idempotent for most steps). Requires interactive terminal (prompts for some decisions).

## Version Managers

- **mise** is the single runtime manager for Ruby, Python, and Node (replaced pyenv, RVM, and fnm). Activated in `zshrc` via `mise activate zsh`; auto-switches on `.ruby-version` / `.python-version` / `.node-version`. Global defaults are pinned in `setup.sh` with `mise use -g ruby@latest python@latest node@lts` (`@latest` = newest stable, not nightly).
- **direnv** activates per-project env on `cd` (`direnv hook zsh`). The `PATH_add bin` pattern puts a Ruby project's binstubs on PATH so `rails`/`rake`/`rspec` run without `bundle exec`.
- **Prompt**: `starship` (`starship.toml`), which replaced the old hand-rolled `zshrc.cmdprompt`.

## Agent skills

### Issue tracker

Issues live in GitHub Issues on `softwaregravy/system_files`, worked with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default roles, each label named after its role: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created only when a term or decision is settled. See `docs/agents/domain.md`.
