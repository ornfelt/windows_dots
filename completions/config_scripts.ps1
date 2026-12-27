# The scripts of the dotfiles configs, so far dots_stamp (my_scripts/dots_stamp.ps1): the revision stamps
# of the dirs this PC shares with windows_dots. The .zsh twin (config_scripts.zsh in the dotfiles repo)
# also has the nvim and wezterm configs' test and tool scripts; its dots_stamp.sh takes --item, --how,
# --repo, --show, --check, --prune, --dry-run, --limit and -n / --show-cmd where this one has -Item,
# -How, ..., -ShowCmd.
#
#   .\my_scripts\dots_stamp.ps1 <Tab>                 the items, then the options
#   .\my_scripts\dots_stamp.ps1 nvim -How <Tab>       deploy or collect
#   .\my_scripts\dots_stamp.ps1 -Check -Repo <Tab>    a windows_dots clone
#   .\my_scripts\dots_stamp.ps1 lf -Prune <Tab>       deploy or collect
#
# The options and the items are read from the script's param() block (_scripts.ps1); here is their help.

Register-ScriptCompletion -Name dots_stamp -Values @{
    Item  = [ordered]@{
        all = 'every dir'; claude = '~\.claude'; copilot = '~\.copilot'; wezterm = '~\.config\wezterm'
        nvim = '%LOCALAPPDATA%\nvim'; lf = '%LOCALAPPDATA%\lf'; yazi = '%APPDATA%\yazi\config'
    }
    How   = [ordered]@{ deploy = 'the repo was copied to this PC (update.ps1)'; collect = "dots-sync committed this PC's dir" }
    Prune = [ordered]@{ deploy = 'from this PC, what the repo deleted (update.ps1)'; collect = "from the repo, what this PC deleted (up.ps1)" }
    Limit = [ordered]@{ '0' = 'all of them'; '5' = ''; '20' = ''; '50' = '' }
    Repo  = '<dir>'
}
