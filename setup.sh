#!/usr/bin/env bash

set -euo pipefail

# macOS only — this script uses Homebrew, xcode-select, `defaults` and mas.
# Without this guard a Linux run dies further down at the XCode Command Line
# Tools check with a misleading error message.
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "setup.sh is for macOS. On Ubuntu/Debian, run ./setup-ubuntu.sh instead." >&2
  exit 1
fi

echo "Starting system setup..."


create_symlink() {
  local source=$1
  local target=$2

  # Ensure target directory exists
  mkdir -p "$(dirname "$target")"

  if [ -L "$target" ]; then
    echo "Symlink already exists: $target"
    # Verify it points to the correct location
    current_source=$(readlink "$target")
    if [ "$current_source" != "$source" ]; then
      echo "Warning: $target points to $current_source instead of $source"
      echo -n "Update symlink? (y/n) "
      REPLY="n"
      read -r REPLY </dev/tty || true
      if [ "$REPLY" = "y" ] || [ "$REPLY" = "Y" ]; then
        ln -sf "$source" "$target"
        echo "Updated symlink: $target -> $source"
      fi
    fi
  elif [ -e "$target" ]; then
    echo "Warning: $target exists but is not a symlink"
    echo -n "Replace with symlink? (y/n) "
    REPLY="n"
    read -r REPLY </dev/tty || true
    if [ "$REPLY" = "y" ] || [ "$REPLY" = "Y" ]; then
      mv "$target" "${target}.backup"
      ln -s "$source" "$target"
      echo "Created symlink and backed up original: $target -> $source"
    fi
  else
    ln -s "$source" "$target"
    echo "Created symlink: $target -> $source"
  fi
}

# Check if we're on Apple Silicon
if [[ $(uname -m) == 'arm64' ]]; then
  echo "Apple Silicon detected"
  
  # Check if Rosetta 2 is installed
  echo "Checking for Rosetta 2..."
  if ! pkgutil --pkg-info=com.apple.pkg.RosettaUpdateAuto > /dev/null 2>&1; then
    echo "Rosetta 2 not installed. Installing now..."
    echo "This requires sudo access. You may be prompted for your password."
    sudo softwareupdate --install-rosetta --agree-to-license
    echo "Rosetta 2 installation complete"
  else
    echo "Rosetta 2 already installed"
  fi
fi

# Check for XCode and Command Line Tools
echo "Checking for XCode Command Line Tools..."
if ! xcode-select -p &>/dev/null; then
  echo "XCode Command Line Tools not found. Please install them first."
  echo "Run: xcode-select --install"
  exit 1
fi

# Existence isn't enough. After a macOS upgrade the old CLT stays installed,
# Software Update lists the new one but never installs it on its own, and
# Homebrew then refuses every source build (taps like oven-sh/bun ship no
# bottles), taking the rest of the upgrade batch down with it.
echo "Checking for Command Line Tools updates (asks Apple; takes a few seconds)..."
CLT_LABEL=$(softwareupdate --list 2>&1 | sed -n 's/^\* Label: \(Command Line Tools.*\)$/\1/p' | tail -1 || true)
if [ -n "$CLT_LABEL" ]; then
  echo "Update available: $CLT_LABEL"
  echo -n "Install it now? Requires sudo. (y/n) "
  REPLY="n"
  read -r REPLY </dev/tty || true
  if [ "$REPLY" = "y" ] || [ "$REPLY" = "Y" ]; then
    sudo softwareupdate --install "$CLT_LABEL" \
      || echo "CLT update failed; install it from System Settings > Software Update."
  else
    echo "Skipped. Homebrew will refuse source builds until the CLT is updated."
  fi
else
  echo "Command Line Tools are up to date"
fi

# Xcode.app updates come from the App Store, not softwareupdate, but Homebrew
# blocks source builds on an outdated one too. Since the year-based versions
# (macOS 26 / Xcode 26) a current Xcode's major is at least macOS's major.
if [ -d /Applications/Xcode.app ]; then
  XCODE_MAJOR=$(defaults read /Applications/Xcode.app/Contents/Info CFBundleShortVersionString 2>/dev/null | cut -d. -f1 || true)
  MACOS_MAJOR=$(sw_vers -productVersion | cut -d. -f1)
  if [ -n "$XCODE_MAJOR" ] && [ "$XCODE_MAJOR" -lt "$MACOS_MAJOR" ]; then
    echo "Warning: Xcode $XCODE_MAJOR is older than macOS $MACOS_MAJOR; Homebrew will refuse source builds."
    echo "Update it from the App Store, or delete /Applications/Xcode.app if you don't use it."
  fi
fi

# Create directories
echo "Setting up workspace directory..."
WORKSPACE_DIR="$HOME/workspace"
mkdir -p "$WORKSPACE_DIR"

# Clone or update system files
SYSTEM_FILES_DIR="$WORKSPACE_DIR/system_files"
if [ ! -d "$SYSTEM_FILES_DIR" ]; then
  echo "Cloning system files repository..."
  git clone https://github.com/softwaregravy/system_files.git "$SYSTEM_FILES_DIR"
else
  echo "Updating system files repository..."
  (cd "$SYSTEM_FILES_DIR" && git pull)
fi

# Create and secure .keys directory
KEYS_TEMPLATE_DIR="$SYSTEM_FILES_DIR/keys"
# make sure we have one locally so nothing else fails
mkdir -p "$KEYS_TEMPLATE_DIR"

echo "Setting up .keys directory..."
KEYS_DIR="$HOME/.keys"
mkdir -p "$KEYS_DIR"
chmod 700 "$KEYS_DIR"

# Copy over files
for template in "$KEYS_TEMPLATE_DIR"/*; do
  if [ -f "$template" ]; then
    filename=$(basename "$template")
    target="$KEYS_DIR/$filename"
    if [ ! -f "$target" ]; then
      cp "$template" "$target"
      chmod 600 "$target"
      echo "Created key template at $target"
    fi
  fi
done

# ~/.keys/openai came from a keys/openai template, gone since OpenAI is reached
# only through Codex on its ChatGPT sign-in (Nov 2026). A copy holding only that
# template's placeholder, exports commented out or not, is deleted; one with
# anything else in it is left, with a warning, since it may hold a live key.
openai_placeholder_only() {
  awk '
    { line = $0; sub(/^[#[:space:]]+/, "", line); sub(/[[:space:]]+$/, "", line) }
    line == "" || line == "OpenAI API Configuration" { next }
    line == "export OPENAI_API_KEY=\"your_key_here\"" { next }
    line == "export OPENAI_ORG_ID=\"optional_org_id_here\"  # if you have one" { next }
    { other = 1; exit }
    END { exit other }' "$1"
}
retire_openai_key_file() {
  local f="$KEYS_DIR/openai"
  if [ ! -f "$f" ] || [ -L "$f" ]; then return 0; fi
  if openai_placeholder_only "$f"; then
    rm "$f" && echo "Removed $f: it held only the old template's placeholder"
  else
    echo "Warning: $f holds more than the old placeholder, so it was left. Revoke the key in it, then delete it." >&2
  fi
}
retire_openai_key_file

# Check for Homebrew and install if not present
echo "Checking for Homebrew..."
if ! command -v brew &>/dev/null; then
  echo "Installing Homebrew..."
  echo "Homebrew installation requires sudo access. You may be prompted for your password."
  sudo -v
  # Keep-alive: update existing sudo time stamp until the script has finished
  while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
  
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # Add Homebrew to the PATH for the current script
  eval "$(/opt/homebrew/bin/brew shellenv)"
else
  echo "Homebrew already installed"
fi

# Trust required third-party taps before bundling.
# Homebrew now requires explicit trust for non-official taps; without it,
# brew bundle ignores their formulae/casks and prints a trust warning.
echo "Trusting third-party Homebrew taps..."
brew trust --tap github/gh oven-sh/bun shopify/shopify

# Install programs from Brewfile
echo "Installing programs from Brewfile..."
if [ -f "$SYSTEM_FILES_DIR/Brewfile" ]; then
  # Fail-soft: under `set -e` one failed package would otherwise skip every
  # later phase (runtimes, symlinks, Vim plugins). brew prints what failed.
  brew bundle --file="$SYSTEM_FILES_DIR/Brewfile" \
    || echo "brew bundle: some Brewfile packages failed (see above); continuing setup."
else
  echo "Warning: Brewfile not found in $SYSTEM_FILES_DIR"
fi

# Install Mac App Store apps (Brewfile.mas) — kept separate from the main
# Brewfile because mas installs require App Store authorization and can't run
# unattended. This is the bootstrap path (run rarely), so the prompt/sign-in is
# fine; periodic `brew bundle` against the main Brewfile stays non-interactive.
# Sign into the App Store first.
if [ -f "$SYSTEM_FILES_DIR/Brewfile.mas" ]; then
  echo "Installing Mac App Store apps (requires App Store sign-in)..."
  brew bundle --file="$SYSTEM_FILES_DIR/Brewfile.mas" \
    || echo "brew bundle: some App Store apps failed (signed in?); continuing setup."
fi

# Weekly Homebrew upkeep is opt-in per machine (#35). An opted-in Mac gets a
# reminder at shell start to run /brew-sync, which upgrades packages and opens
# a PR when the Brewfile changes. A work computer says no, so its package list
# never goes into a PR on this public repo. Ask once and keep the answer, yes
# or no, outside the repo: later runs read it back instead of asking again.
# To change it, edit the file. With no terminal to ask on, nothing is saved,
# and the next run asks.
brew_sync_opt_in() {
  local answer_file="$HOME/.config/system_files/brew-sync"
  if [ -f "$answer_file" ]; then
    echo "Weekly /brew-sync: $(cat "$answer_file") (saved in $answer_file; edit it to change)"
    return 0
  fi
  echo "Weekly /brew-sync: a reminder at shell start to run it in Claude Code;"
  echo "it upgrades Homebrew packages and opens a PR when the Brewfile changes."
  echo -n "Opt this Mac in? Answer n on a work computer. (y/n) "
  REPLY=""
  if ! read -r REPLY 2>/dev/null </dev/tty; then
    echo
    echo "No terminal to ask on; nothing saved. The next setup run asks again."
    return 0
  fi
  mkdir -p "$(dirname "$answer_file")"
  if [ "$REPLY" = "y" ] || [ "$REPLY" = "Y" ]; then
    echo yes > "$answer_file"
    echo "Opted in. Open a new shell and it will remind you to run /brew-sync."
  else
    echo no > "$answer_file"
    echo "Opted out. Saved in $answer_file; edit it to change."
  fi
}
brew_sync_opt_in

# Codex login guard, the macOS twin of setup-ubuntu.sh's P8c. zshrc sources
# every file in ~/.keys, so a key put there would be exported. This line keeps
# the Codex CLI (cask "codex" in the Brewfile) on its ChatGPT sign-in, so a key
# in the environment never moves Codex onto API billing. It goes into Codex's
# own config.toml rather than a link to this repo: Codex writes that file itself
# (MCP servers, trusted project paths), and through a link those would land here.
CODEX_GUARD='forced_login_method = "chatgpt"'

codex_login_guard() {
  local cfg="$HOME/.codex/config.toml" tmp
  if [ -L "$cfg" ]; then
    echo "Warning: $cfg is a symlink; left alone. Make it a regular file and re-run" >&2
    return 0
  fi
  # Top-level keys come before the first [table], so only those lines count.
  if [ -f "$cfg" ] && awk -v want="$CODEX_GUARD" '
      /^[[:space:]]*\[/ { exit }
      { line = $0; sub(/^[[:space:]]+/, "", line); sub(/[[:space:]]*(#.*)?$/, "", line) }
      line == want { found = 1; exit }
      END { exit !found }' "$cfg"; then
    echo "Codex login guard already in $cfg"
    return 0
  fi
  mkdir -p "$(dirname "$cfg")"
  tmp="$(mktemp "$cfg.XXXXXX")" || { echo "Warning: could not write $cfg" >&2; return 0; }
  {
    printf '%s\n' "$CODEX_GUARD"
    # a second top-level forced_login_method would make the file invalid TOML
    if [ -f "$cfg" ]; then
      awk '/^[[:space:]]*\[/ { table = 1 }
           !table && /^[[:space:]]*forced_login_method[[:space:]]*=/ { next }
           { print }' "$cfg"
    fi
  } > "$tmp" && mv "$tmp" "$cfg" || { rm -f "$tmp"; echo "Warning: could not write $cfg" >&2; return 0; }
  echo "Set $CODEX_GUARD in $cfg"
  return 0
}

# Signing in is the one hand step, so point at it until it's done.
codex_signin_check() {
  local status
  command -v codex &>/dev/null || return 0
  status="$(env -u OPENAI_API_KEY codex login status 2>&1 || true)"
  case "$status" in
    *ChatGPT*) echo "Codex is signed in with ChatGPT" ;;
    *) echo "Codex is not signed in with ChatGPT. Run: codex login, then choose Sign in with ChatGPT" ;;
  esac
  return 0
}

echo "Checking the Codex CLI..."
codex_login_guard
codex_signin_check


# Set up language runtimes with mise (replaces pyenv, RVM, and fnm)
echo "Setting up language runtimes with mise..."
if command -v mise &>/dev/null; then
  # Help ruby-build find OpenSSL when compiling Ruby (mirrors zshrc).
  if brew list openssl@3 &>/dev/null; then
    export RUBY_CONFIGURE_OPTS="--with-openssl-dir=$(brew --prefix openssl@3)"
  fi
  # Honor idiomatic version files (.ruby-version / .node-version / .nvmrc /
  # .python-version). Modern mise ignores these by default — without this,
  # `cd` into a project with a .ruby-version would NOT auto-switch ruby.
  mise settings idiomatic_version_file_enable_tools=ruby,node,python
  # Pin global defaults; per-project versions come from .ruby-version /
  # .node-version / .python-version files plus `mise use` + direnv.
  # ruby@latest / python@latest = newest *stable* release (not nightly);
  # node@lts = current Node LTS line.
  mise use --global ruby@latest python@latest node@lts \
    || echo "mise: some runtimes failed to install; set them up later with 'mise use -g ...'"
else
  echo "mise not found — ensure it is installed via the Brewfile. Skipping runtime setup."
fi

# Create symbolic links
echo "Setting up symbolic links..."
LINKS=(
"$SYSTEM_FILES_DIR/setup.sh:$HOME/setup.sh"
"$SYSTEM_FILES_DIR/zshrc:$HOME/.zshrc"
"$SYSTEM_FILES_DIR/vimrc:$HOME/.vimrc"
"$SYSTEM_FILES_DIR/screenrc:$HOME/.screenrc"
"$SYSTEM_FILES_DIR/tmux.conf:$HOME/.tmux.conf"
"$SYSTEM_FILES_DIR/irbrc:$HOME/.irbrc"
"$SYSTEM_FILES_DIR/inputrc:$HOME/.inputrc"
"$SYSTEM_FILES_DIR/gemrc:$HOME/.gemrc"
"$SYSTEM_FILES_DIR/gitconfig:$HOME/.gitconfig"
"$SYSTEM_FILES_DIR/npmrc:$HOME/.npmrc"
"$SYSTEM_FILES_DIR/starship.toml:$HOME/.config/starship.toml"
"$SYSTEM_FILES_DIR/ir_black.vim:$HOME/.vim/colors/ir_black.vim"
"$SYSTEM_FILES_DIR/ngrok.yml:$HOME/Library/Application Support/ngrok/ngrok.yml"
"$SYSTEM_FILES_DIR/vim/after/syntax/sh.vim:$HOME/.vim/after/syntax/sh.vim"
"$SYSTEM_FILES_DIR/bin/setup-github-repo:$HOME/.local/bin/setup-github-repo"
)

for link in "${LINKS[@]}"; do
  source="${link%%:*}"
  target="${link#*:}"
  create_symlink "$(realpath "$source")" "$target"
done

# Point iTerm2 at a version-controlled preferences folder (not a symlink —
# iTerm2 itself reads/writes the plist there directly). This must run while
# iTerm2 is closed: it caches its whole prefs domain in memory and overwrites
# these keys with its stale in-memory copy on its next save/quit otherwise.
echo "Configuring iTerm2 custom preferences folder..."
ITERM_PREFS_DIR="$SYSTEM_FILES_DIR/iterm2"
mkdir -p "$ITERM_PREFS_DIR"
if pgrep -x iTerm2 >/dev/null; then
  echo "iTerm2 is running — skipping custom prefs folder setup."
  echo "Quit iTerm2 and re-run setup.sh to link it to $ITERM_PREFS_DIR."
else
  defaults write com.googlecode.iterm2 PrefsCustomFolder -string "$ITERM_PREFS_DIR"
  defaults write com.googlecode.iterm2 LoadPrefsFromCustomFolder -bool true
  echo "iTerm2 will read/write preferences from $ITERM_PREFS_DIR on next launch."
fi

# Setup Vim packages
echo "Setting up Vim packages..."
VIM_PACKAGES=(
"https://github.com/preservim/nerdtree.git"
"https://github.com/preservim/nerdcommenter.git"
"https://github.com/vim-ruby/vim-ruby.git"
"https://github.com/tpope/vim-rails.git"
"https://github.com/tpope/vim-markdown.git"
"https://github.com/pangloss/vim-javascript.git"
"https://github.com/leafgarland/typescript-vim.git"
"https://github.com/MaxMEllon/vim-jsx-pretty.git"
"https://github.com/vim-scripts/AutoComplPop.git"
"https://github.com/chrisbra/vim-zsh.git"
# Add more packages here 
)

setup_vim_package() {
  local repo_url=$1
  local package_name=$(basename "$repo_url" .git)
  local package_dir="$HOME/.vim/pack/vendor/start/$package_name"

  if [ ! -d "$package_dir" ]; then
    echo "Installing Vim package: $package_name..."
    mkdir -p "$package_dir"
    git clone "$repo_url" "$package_dir"
  else
    echo "Updating Vim package: $package_name..."
    (cd "$package_dir" && git pull)
  fi
}

# Ensure Vim package directories exist
mkdir -p "$HOME/.vim/pack/vendor/start"

# Install or update each package
for package in "${VIM_PACKAGES[@]}"; do
  setup_vim_package "$package"
done

echo "Generating helptags for all Vim packages..."
vim -u NONE -c "silent! helptags ALL" -c q >/dev/null 2>&1

# Setup GitHub SSH keys if they don't exist
SSH_DIR="$HOME/.ssh"
if [ ! -f "$SSH_DIR/id_ed25519" ]; then
  echo "Setting up GitHub SSH keys..."
  mkdir -p "$SSH_DIR"
  chmod 700 "$SSH_DIR"
  ssh-keygen -t ed25519 -C "$(git config --get user.email)" -f "$SSH_DIR/id_ed25519" -N ""
  # Start ssh-agent and add key
  eval "$(ssh-agent -s)"
  ssh-add "$SSH_DIR/id_ed25519"

  echo "New SSH key generated. Please add this public key to your GitHub account:"
  cat "$SSH_DIR/id_ed25519.pub"
  echo "Visit https://github.com/settings/ssh/new to add the key"
else
  echo "GitHub SSH keys already exist"
fi

# Install yek if not present
echo "Checking for yek..."
if ! command -v yek &>/dev/null; then
  echo "Installing yek..."
  curl -fsSL https://azimi.me/yek.sh | bash \
    || echo "yek: install failed (host unreachable?); skipping — install later from https://github.com/mohsen1/yek"
else
  echo "yek already installed"
fi

# The AI prepare-commit-msg hook is retired (Nov 2026). Take out what earlier
# runs set up: its link in ~/.git-hooks, the directory once nothing else is in
# it, and then a global core.hooksPath that still points there. Any other hook
# in ~/.git-hooks keeps the directory and the hooksPath, and a hooksPath
# pointing anywhere else is left alone.
retire_commit_hook() {
  local dir="$HOME/.git-hooks" hooks_path
  if [ -L "$dir" ]; then
    rm "$dir" && echo "Removed the $dir link"
  elif [ -d "$dir" ]; then
    if [ -L "$dir/prepare-commit-msg" ]; then
      rm "$dir/prepare-commit-msg" && echo "Removed the retired $dir/prepare-commit-msg link"
    fi
    rmdir "$dir" 2>/dev/null && echo "Removed the empty $dir"
  fi
  hooks_path="$(git config --global --get core.hooksPath || true)"
  case "$hooks_path" in
    "~/.git-hooks" | "~/.git-hooks/" | "$HOME/.git-hooks" | "$HOME/.git-hooks/")
      if [ -e "$dir" ]; then
        echo "Kept core.hooksPath: $dir still holds other hooks"
      else
        git config --global --unset core.hooksPath && echo "Unset core.hooksPath ($hooks_path)"
      fi ;;
  esac
  return 0
}
retire_commit_hook

# Precompile all copmletions
echo "Pre-compiling zsh completions..."

# Generate and compile completion dump using zsh
zsh << 'EOF'
COMPDUMP="${ZDOTDIR:-$HOME}/.zcompdump"
FPATH="$(brew --prefix)/share/zsh/site-functions:$FPATH"
autoload -Uz compinit
compinit
zcompile -M "$COMPDUMP"
chmod 644 "$COMPDUMP"*
EOF


echo "Setup complete!"
