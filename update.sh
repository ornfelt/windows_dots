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

# ------------------------------------------------------------
# Copy Neovim files

src="./nvim/"
dest="$HOME/.config/nvim"

mkdir -p "$dest"

cp -r "$src"* "$dest"
write_ok "Neovim files copied successfully from $src to $dest"

# ------------------------------------------------------------
# Copy WezTerm config

src="./.wezterm.lua"
dest="$HOME/"

cp "$src" "$dest"
write_ok "WezTerm config copied successfully from $src to $dest"

# ------------------------------------------------------------
# Copy additional WezTerm files

wezterm_dest="$HOME/.config/wezterm"

if [ -d "$wezterm_dest" ]; then
    write_info "Copying additional WezTerm files..."

    # session-manager.lua goes to its own dir (it is shared with Windows, which
    # keeps it in %USERPROFILE%\.wezterm\wezterm-session-manager)
    mkdir -p "$wezterm_dest/wezterm-session-manager"
    cp "./wezterm/session-manager.lua" "$wezterm_dest/wezterm-session-manager/"
    echo -e "${DARKGRAY}  wezterm-session-manager/session-manager.lua${RESET}"

    # Every other .lua module in ./wezterm (not recursive)
    for file in ./wezterm/*.lua; do
        [ -f "$file" ] || continue
        [ "$(basename "$file")" = "session-manager.lua" ] && continue
        cp "$file" "$wezterm_dest/"
        echo -e "${DARKGRAY}  $(basename "$file")${RESET}"
    done

    write_ok "WezTerm files copied successfully to $wezterm_dest"
else
    write_warn "Skipping additional WezTerm files: $wezterm_dest does not exist."
fi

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
else
    write_warn "Skipping Copilot files: $copilot_dest does not exist."
fi
