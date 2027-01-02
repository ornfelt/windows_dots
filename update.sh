#!/bin/bash

RESET='\033[0m'
RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
CYAN='\033[36m'
MAGENTA='\033[35m'
DARKGRAY='\033[90m'

write_ok()       { echo -e "${GREEN}${1}${RESET}"; }
write_err()      { echo -e "${RED}${1}${RESET}"; }
write_warn()     { echo -e "${YELLOW}${1}${RESET}"; }
write_info()     { echo -e "${CYAN}${1}${RESET}"; }
write_info_alt() { echo -e "${MAGENTA}${1}${RESET}"; }

# The revision stamp of a dir copied below, for the dots-sync skill, by dotfiles' dots_stamp.sh (setup.sh
# installs it, and it knows this repo too): one that fails is only a warning, the copies go on
DOTS_STAMP="$HOME/.local/bin/my_scripts/dots_stamp.sh"
REPO_DIR=$(dirname "$(readlink -f "$0")")
dots_stamp() {
    if [ -f "$DOTS_STAMP" ]; then
        bash "$DOTS_STAMP" --repo "$REPO_DIR" --item "$1" --how deploy || write_warn "No revision stamp for $1"
    else
        write_warn "No revision stamp for $1: $DOTS_STAMP is missing"
    fi
    return 0
}
# Before the new stamp of a dir the copy only merges into: the files the repo deleted since the old one
# go from the PC too (a file this PC changed stays)
dots_prune() {
    [ ! -f "$DOTS_STAMP" ] || bash "$DOTS_STAMP" --repo "$REPO_DIR" --item "$1" --prune deploy || write_warn "Nothing pruned for $1"
    return 0
}

# ------------------------------------------------------------
# Copy Neovim files

src="./nvim/"
dest="$HOME/.config/nvim"

mkdir -p "$dest"

# "$src". copies the hidden files at its top too, as "$src"* doesn't
cp -r "$src". "$dest"
write_ok "Neovim files copied successfully from $src to $dest"
dots_prune nvim
dots_stamp nvim

# ------------------------------------------------------------
# Copy WezTerm config: its own files only, and ~/.wezterm.lua (which wezterm would read first) moved away

wezterm_dest="$HOME/.config/wezterm"

bash ./wezterm/tools/copy_config.sh ./wezterm "$wezterm_dest" &&
    dots_stamp wezterm &&
    bash "$wezterm_dest/tools/migrate_old_layout.sh"

# ------------------------------------------------------------
# Copy Claude hooks

claude_dest="$HOME/.claude"

if [ -d "$claude_dest" ]; then
    write_info_alt "Copying Claude hooks..."

    cp -r "./.claude/hooks" "$claude_dest/"

    write_ok "Claude hooks copied successfully to $claude_dest/hooks"

    if [ -f "./.claude/keybindings.json" ]; then
        cp "./.claude/keybindings.json" "$claude_dest/"
        write_ok "Claude keybindings copied successfully to $claude_dest/keybindings.json"
    fi
    dots_prune claude
    dots_stamp claude
else
    write_warn "Skipping Claude hooks: $claude_dest does not exist."
fi

# ------------------------------------------------------------
# Copy GitHub Copilot CLI files (settings and the wezterm status hooks), same
# as update.ps1: only when Copilot has a ~/.copilot dir on this machine

copilot_dest="$HOME/.copilot"

if [ -d "$copilot_dest" ]; then
    write_info_alt "Copying Copilot files..."

    if [ -f "./.copilot/settings.json" ]; then
        cp "./.copilot/settings.json" "$copilot_dest/"
    fi

    if [ -d "./.copilot/hooks" ]; then
        cp -r "./.copilot/hooks" "$copilot_dest/"
    fi

    write_ok "Copilot files copied successfully to $copilot_dest"
    dots_prune copilot
    dots_stamp copilot
else
    write_warn "Skipping Copilot files: $copilot_dest does not exist."
fi

# ------------------------------------------------------------
# Android's debug key, the same on every PC, so that each of them can update my apps on the phone. It
# comes from my_notes: this repo is public, and whoever has the key can sign such an update

debug_keystore_script="${my_notes_path:-$HOME/Documents/my_notes}/env/android/debug_keystore.py"

if [ -f "$debug_keystore_script" ] && command -v python3 >/dev/null 2>&1; then
    python3 "$debug_keystore_script" install
else
    write_warn "Skipping Android's debug key: no python3 or no $debug_keystore_script."
fi
