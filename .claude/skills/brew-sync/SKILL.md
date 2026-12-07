---
name: brew-sync
description: Weekly Homebrew upkeep on the Mac. Check health with brew doctor, upgrade outdated packages, regenerate the Brewfile to match what's installed, and open a pull request if it changed.
---

Weekly Homebrew upkeep, so drift is caught a week at a time instead of all at once. `check_brew_sync` in `zshrc` reminds the user at shell start when it hasn't run in a week, or when macOS has changed major version since it last ran.

In the commands below, `$SF` is the system_files checkout, `${SYSTEM_FILES_DIR:-$HOME/workspace/system_files}`, `$OPT_IN` is `$HOME/.config/system_files/brew-sync`, and `$LAST_RUN` is `$HOME/.config/system_files/brew-sync-last-run`. Shell state doesn't carry between commands, so write them out in each one.

## 0. Which machine is this

- **No `brew` on PATH** (Ghost, or any Linux box): say there's no Homebrew here and stop.
- **Opted in** means `$OPT_IN` says `yes`. `setup.sh` asks once and saves the answer, yes or no. Such a machine runs every step.
- **Not opted in** (the work computer) runs steps 1 and 2 only, then says why it stopped. Its installs aren't the personal Mac's and the repo is public, so never regenerate the Brewfile or open a pull request from it. Never write `$OPT_IN` or `$LAST_RUN` on it either: the answer is the user's, through `setup.sh` or by editing the file. If `$OPT_IN` is missing, say that `setup.sh` asks.

## 1. Check health

Run `brew doctor` and report only the warnings that need action, most urgent first. Skip its boilerplate ("these warnings are just used to help the Homebrew maintainers…"). Don't fix anything without asking.

- **Outdated Command Line Tools or Xcode** ("too outdated"): report this first. Homebrew refuses every source build until it's fixed, and one refusal fails the whole upgrade batch. The CLT comes from `softwareupdate --list` / System Settings > Software Update and is never installed automatically. Xcode.app comes from the App Store, or can be deleted if it isn't used (`xcode-select -p` shows whether the CLT is the active toolchain).
- **Kegs with no formulae** ("Deleted from homebrew/core"): the formula can never be installed again, so it has to come out of the Brewfile. Before uninstalling the keg, check that nothing links to it.
- **Deprecated or disabled formulae and casks**: list them and the dates Homebrew gives, as candidates for replacement.

## 2. Upgrade

1. If step 1 found outdated Command Line Tools or Xcode, stop here until the user has fixed it. Don't write `$LAST_RUN`, so the reminder keeps firing.
2. Run `brew update`, then `brew outdated --verbose`. List outdated formulae and casks separately, with versions. If nothing is outdated, say so and go on to step 3.
3. Ask once before upgrading. With the question, name any outdated cask whose upgrade would quit an app that's running, above all the terminal this session runs in, and offer to leave those out (`brew upgrade --formula`, plus the other casks by name).
4. Run `brew upgrade`, or the narrower form the user chose.
5. A cask whose installer needs `sudo` fails here, because this session can't type a password. Name it and suggest the user run `! brew upgrade --cask <name>` themselves. Report any other failure with its output. Don't retry blindly.

## 3. Regenerate the Brewfile (opted-in machines only)

1. Check the checkout first. `git -C "$SF" branch --show-current` must print `main`, and `git -C "$SF" status --porcelain Brewfile Brewfile.mas` must print nothing. Then run `git -C "$SF" pull --ff-only`. If any of these fails, stop and say why. Don't stash or discard the user's work. The pull matters: the diff has to be against what's on GitHub, or changes already merged from another machine show up again.
2. Run `brew bundle check --file="$SF/Brewfile" --verbose`. Anything it lists is in the Brewfile but not installed here, often because it was added from another machine. Regenerating would drop it, so ask first: install it (`brew bundle install --file="$SF/Brewfile"`), or let it drop out.
3. Run `zsh -ic update_brewfile` to regenerate `Brewfile` (no App Store apps, sorted) and `Brewfile.mas` (App Store apps only). Don't call `brew bundle dump` directly: without `--no-mas` it puts App Store apps back into the main Brewfile.
4. Run `git -C "$SF" diff Brewfile Brewfile.mas`, show it to the user, and list the packages added and removed.

## 4. Open a pull request (opted-in machines only, and only if the diff isn't empty)

`main` takes changes only through pull requests, so never commit to it.

1. If an earlier one is still open (`cd "$SF" && gh pr list --state open --json headRefName,url --jq '.[] | select(.headRefName | startswith("brew-sync-")) | .url'`), don't open another: the new diff repeats its changes. Link it, run `git -C "$SF" checkout -- Brewfile Brewfile.mas` to put `main`'s copies back, and go on to step 5. Once it's merged, the next run picks up anything it left out.
2. `git -C "$SF" switch -c brew-sync-$(date +%F)`. Add the time to the name if that branch already exists.
3. Commit `Brewfile` and `Brewfile.mas` with the message `Update Brewfile from the Mac`, then `git -C "$SF" push -u origin HEAD`.
4. `cd "$SF" && gh pr create` with that title and the added and removed lists in the body. Don't pass `--base`. Never merge it: the user merges every pull request.
5. `git -C "$SF" switch main`. Every dotfile is symlinked from this checkout, so leaving it on the branch changes the live config.

If the diff is empty, there's no branch and no pull request.

## 5. Finish (opted-in machines only)

1. Run `sw_vers -productVersion > "$HOME/.config/system_files/brew-sync-last-run"`. This resets the weekly reminder and records the macOS version that the next major upgrade is compared with. Write it whenever the run gets this far, even if the user declined the upgrades or nothing changed.
2. Close with one line each: the doctor findings, what was upgraded, and the pull request link or "Brewfile unchanged".
