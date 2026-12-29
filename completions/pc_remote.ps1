# pc_remote ({my_notes_path}/scripts/bg): the listener pc_remote.py, its sender pc_remote_send.py,
# pc_remote_lan.py (the listener for a PC with neither tailscale nor ntfy, reached through a
# bridge), pc_remote_versions.py (does every PC's listener run the latest code),
# geoquiz_remote.py (the /geoquiz routes' module, run alone it shows what they answer),
# mdreader_remote.py (the same for /mdreader, the Md Reader app's routes),
# apps_remote.py (the phone apps' build stamps against my_java; run alone, over adb) and
# test_apps_remote.py (its message on a harness listener). The shape is
# described in _lib.ps1; the options mirror each script's build_parser().
#
#   python pc_remote_send.py <Tab>                       the actions and queries
#   python pc_remote_send.py key <Tab>                   the keys (KEYS in pc_remote.py)
#   python pc_remote_send.py key leader_t --leader <Tab> ctrl_a / ctrl_b
#   python pc_remote_send.py mouse <Tab>                 the moves and clicks (MOUSE_WORDS in pc_remote.py)
#   python pc_remote_send.py ping --target <Tab>         the PCs of pc_labels.txt
#   python pc_remote_send.py ping -t lenovo2 --lan <Tab> a LAN address
#   python pc_remote.py --key <Tab>                      the keys
#   python pc_remote.py --mouse <Tab>                    the moves and clicks
#   python pc_remote_lan.py --bind <Tab>                 this PC's LAN addresses
#   python pc_remote_versions.py <Tab>                   the PCs of pc_labels.txt
#   python geoquiz_remote.py <Tab>                       info / stats (what the /geoquiz routes answer), a dir
#   python mdreader_remote.py <Tab>                      info / diff (what the /mdreader routes answer), a dir
#   python apps_remote.py --package <Tab>                the applicationIds of the apps in my_java/2026
#   python apps_remote.py --serial <Tab>                 the devices of a running adb
#   python test_apps_remote.py --<Tab>                   --port, --adb, --no-fetch, ...
#
# The actions and keys are read from pc_remote.py (cached until it changes), never from a running
# listener, and no helper reads a token or topic. The PCs come from pc_datasync.ps1's helper, the
# adb devices from android_tools.ps1's.
# The other scripts of scripts/bg (restart_pc_remote, rotate_pc_remote_secrets, pc_tasks,
# wez_bg_tasks, restart_wez_bg) have no PowerShell file yet; the .zsh twin covers them on Linux.

Import-CustomCompletionFile 'pc_datasync'   # Get-PcDatasyncPcs
Import-CustomCompletionFile 'android_tools'   # Get-AndroidSerials, Get-MyJavaAppPackages
$pcRemoteScript = 'pc_remote.py'

# The scripts' dir: the root found (the cwd or a path on the line), else {my_notes_path}/scripts/bg
function Get-PcRemoteRoot {
    param($ctx)
    if ($ctx.Root) { return $ctx.Root }
    if ($env:my_notes_path) {
        $dir = Join-Path $env:my_notes_path 'scripts/bg'
        if (Test-Path -LiteralPath (Join-Path $dir $pcRemoteScript)) { return $dir }
    }
    return $null
}

# ACTION_X = 'name' and the ACTIONS table's titles (ACTION_X: Action( ACTION_X, 'Title', ...)
function Get-PcRemoteActions {
    param($ctx)
    $root = Get-PcRemoteRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root $pcRemoteScript
    Get-CustomCompletionCached "pc_remote|actions|$file" @($file) {
        $text = [IO.File]::ReadAllText($file)
        $names = [ordered]@{}
        foreach ($m in [regex]::Matches($text, "(?m)^(ACTION_[A-Z_]+) = '([a-z_]+)'")) { $names[$m.Groups[1].Value] = $m.Groups[2].Value }
        $titles = @{}
        foreach ($m in [regex]::Matches($text, "(?m)^    (ACTION_[A-Z_]+): Action\(\s*\n\s*ACTION_[A-Z_]+,\s*\n\s*'([^']*)'")) { $titles[$m.Groups[1].Value] = $m.Groups[2].Value }
        foreach ($constant in $names.Keys) {
            $title = if ($titles[$constant]) { $titles[$constant] } else { 'action' }
            New-CompletionValue $names[$constant] $title
        }
    }
}

# KEYS = { 'tab': ('Tab', 'tab'), ... }
function Get-PcRemoteKeys {
    param($ctx)
    $root = Get-PcRemoteRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root $pcRemoteScript
    Get-CustomCompletionCached "pc_remote|keys|$file" @($file) {
        $text = [IO.File]::ReadAllText($file)
        if ($text -notmatch '(?s)\nKEYS = \{(.*?)\n\}') { return }
        foreach ($m in [regex]::Matches($Matches[1], "'(\w+)': \('([^']*)', '([^']*)'\)")) {
            New-CompletionValue $m.Groups[1].Value "$($m.Groups[2].Value) ($($m.Groups[3].Value))"
        }
    }
}

# MOUSE_WORDS = { 'left': (MOUSE_OP_MOVE, 'left'), 'click': (MOUSE_OP_CLICK, MOUSE_BUTTON_LEFT), ... }
function Get-PcRemoteMouseWords {
    param($ctx)
    $root = Get-PcRemoteRoot $ctx
    if (-not $root) { return }
    $file = Join-Path $root $pcRemoteScript
    Get-CustomCompletionCached "pc_remote|mouse|$file" @($file) {
        $text = [IO.File]::ReadAllText($file)
        if ($text -notmatch '(?s)\nMOUSE_WORDS = \{(.*?)\n\}') { return }
        foreach ($m in [regex]::Matches($Matches[1], "'(\w+)': \(MOUSE_OP_(\w+), '?(?:MOUSE_BUTTON_)?(\w+)'?\)")) {
            New-CompletionValue $m.Groups[1].Value "$($m.Groups[2].Value.ToLower()) $($m.Groups[3].Value.ToLower())"
        }
    }
}

$pcRemoteLeaders = [ordered]@{ ctrl_a = 'Ctrl+A (the default: wezterm on Windows, tmux)'; ctrl_b = 'Ctrl+B (wezterm on Linux)' }
$pcRemoteSteps = [ordered]@{ '1' = '1 % of the monitor (the default)'; '2' = '2 %'; '5' = '5 %'; '10' = '10 %'; '20' = '20 %' }
$pcRemotePixels = [ordered]@{ '50' = '50 px'; '100' = '100 px'; '200' = '200 px' }

# This PC's private IPv4 addresses (what pc_remote_lan.py can bind), and every interface
function Get-PcRemoteLanAddresses {
    try {
        foreach ($address in [Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName())) {
            $text = $address.ToString()
            if ($address.AddressFamily -eq 'InterNetwork' -and $text -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)') {
                New-CompletionValue $text 'a LAN address of this PC'
            }
        }
    } catch { }
    New-CompletionValue '0.0.0.0' 'every interface'
}

$pcRemoteShells = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
$pcRemoteMonitors = [ordered]@{ all = 'every monitor (the default)'; window = 'the active window'; '1' = 'monitor 1'; '2' = 'monitor 2'; '3' = 'monitor 3' }
$pcRemoteQualities = [ordered]@{ '85' = '85 (the default)'; '60' = '60'; '75' = '75'; '100' = '100' }
$pcRemotePort = [ordered]@{ '8799' = 'the default' }
$pcRemoteHelp = @{ Short = 'h'; Long = 'help'; Help = 'the script''s help' }

Register-CustomCompletion @{
    Commands      = @('pc_remote')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'pc_remote'
    Launchers     = @(New-PythonLauncher -Script $pcRemoteScript -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'r'; Long = 'run'; Arg = 'action'; Help = 'run one action and exit (as the positional)' }
        @{ Short = 'n'; Long = 'dry-run'; Help = 'print the keystrokes instead of sending them' }
        @{ Short = 'd'; Long = 'debug'; Help = 'print the equivalent powershell and run nothing' }
        @{ Short = 'l'; Long = 'list'; Help = 'list the actions and the keys' }
        @{ Short = 's'; Long = 'status'; Help = 'what it would listen on, and whether it runs' }
        @{ Long = 'logs'; Arg = 'lines'; Help = 'print the end of the log and exit' }
        @{ Long = 'scrollback'; Arg = 'lines'; Help = 'print what the wezterm and tmux panes show and exit' }
        @{ Long = 'newest-instance'; Help = '--scrollback: the newest wezterm only' }
        @{ Short = 't'; Long = 'text'; Arg = 'text'; Help = 'paste this into the focused window (then Enter) and exit' }
        @{ Long = 'no-enter'; Help = '--text: no Enter after it' }
        @{ Short = 'k'; Long = 'key'; Arg = 'key'; Help = 'press one of the keys and exit' }
        @{ Long = 'leader'; Arg = 'leader'; Help = '--key: the leader of a leader key' }
        @{ Short = 'm'; Long = 'mouse'; Arg = 'mouse'; Help = 'move the pointer one step, or click, and exit' }
        @{ Long = 'step'; Arg = 'step'; Help = '--mouse: a step as a share of the monitor (percent)' }
        @{ Long = 'pixels'; Arg = 'pixels'; Help = '--mouse: a step of exactly this many pixels' }
        @{ Long = 'screenshot'; Arg = 'file'; Help = 'take a screenshot and save it' }
        @{ Long = 'monitor'; Arg = 'monitor'; Help = '--screenshot: what is on it' }
        @{ Long = 'format'; Arg = 'format'; Help = '--screenshot: the image format' }
        @{ Long = 'quality'; Arg = 'quality'; Help = '--screenshot: for webp and jpeg' }
        @{ Long = 'pointer'; Help = '--screenshot: the mouse pointer drawn in, and where it is' }
        @{ Long = 'peers'; Help = 'the tailnet machines, and which run pc_remote' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'also print every keystroke and wait' }
        @{ Long = 'no-ntfy'; Help = 'do not subscribe to ntfy' }
        @{ Long = 'no-tailscale'; Help = 'no http listener' }
        @{ Long = 'bind'; Arg = 'bind'; Help = 'the address of the http listener (default: the tailnet one)' }
        @{ Long = 'port'; Arg = 'port'; Help = 'the port of the http listener' }
        @{ Long = 'server'; Arg = 'text'; Help = 'the ntfy server' }
        @{ Long = 'topic'; Arg = 'text'; Help = 'the ntfy topic' }
        @{ Long = 'reply-topic'; Arg = 'text'; Help = 'the ntfy topic of the replies' }
        @{ Long = 'token'; Arg = 'text'; Help = 'the shared secret, instead of pc_remote_token' }
    )
    Positional    = @{ Arg = 'action'; Max = 1; ExcludedBy = @('r', 'run') }
    Values        = @{
        action  = { param($ctx) Get-PcRemoteActions $ctx }
        key     = { param($ctx) Get-PcRemoteKeys $ctx }
        mouse   = { param($ctx) Get-PcRemoteMouseWords $ctx }
        leader  = $pcRemoteLeaders
        step    = $pcRemoteSteps
        pixels  = $pcRemotePixels
        lines   = [ordered]@{ '50' = '50'; '100' = '100 (the --logs default)'; '500' = '500' }
        text    = [ordered]@{}
        file    = '<file>'
        monitor = $pcRemoteMonitors
        format  = [ordered]@{ png = 'png (the default)'; webp = 'webp (needs Pillow)'; jpeg = 'jpeg (needs Pillow)'; jpg = 'as jpeg' }
        quality = $pcRemoteQualities
        bind    = [ordered]@{ '127.0.0.1' = 'this PC only'; '0.0.0.0' = 'every interface' }
        port    = $pcRemotePort
    }
}

Register-CustomCompletion @{
    Commands      = @('pc_remote_send')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'pc_remote_send'
    Launchers     = @(New-PythonLauncher -Script 'pc_remote_send.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'a'; Long = 'action'; Arg = 'sendaction'; Help = 'the action (as the positional)' }
        @{ Short = 't'; Long = 'target'; Arg = 'pc'; Help = 'which PC (with --lan: the bridge)' }
        @{ Long = 'lan'; Arg = 'lan'; Help = 'a pc_remote_lan.py PC at this LAN address (ip[:port]), through --target as the bridge' }
        @{ Long = 'lan-name'; Arg = 'text'; Help = '--lan: its computer name (default: its LAN address)' }
        @{ Long = 'no-enter'; Help = 'text: no Enter after it' }
        @{ Short = 'k'; Long = 'key'; Arg = 'key'; Help = 'key: its name (as the value after it)' }
        @{ Long = 'leader'; Arg = 'leader'; Help = 'key: the leader a leader_* key starts with' }
        @{ Long = 'step'; Arg = 'step'; Help = 'mouse: a step as a share of the monitor (percent)' }
        @{ Long = 'pixels'; Arg = 'pixels'; Help = 'mouse: a step of exactly this many pixels' }
        @{ Long = 'monitor'; Arg = 'monitor'; Help = 'screenshot: what is on it' }
        @{ Long = 'format'; Arg = 'format'; Help = 'screenshot: the image format' }
        @{ Long = 'quality'; Arg = 'quality'; Help = 'screenshot: for webp and jpeg' }
        @{ Long = 'pointer'; Help = 'screenshot: the mouse pointer drawn in, and where it is' }
        @{ Short = 'o'; Long = 'output'; Arg = 'file'; Help = 'screenshot: the file to write' }
        @{ Long = 'via'; Arg = 'via'; Help = 'the transport' }
        @{ Short = 'w'; Long = 'wait'; Help = 'wait until the action finished' }
        @{ Short = 'y'; Long = 'yes'; Help = 'no question before a destructive action' }
        @{ Short = 'n'; Long = 'lines'; Arg = 'lines'; Help = 'logs: how many lines' }
        @{ Long = 'scrollback-lines'; Arg = 'lines'; Help = 'scrollback: lines per pane' }
        @{ Long = 'newest-instance'; Help = 'scrollback: the newest wezterm only' }
        @{ Long = 'host'; Arg = 'text'; Help = 'the tailnet address or name of the PC' }
        @{ Long = 'port'; Arg = 'port'; Help = 'the port of the listener' }
        @{ Long = 'token'; Arg = 'text'; Help = 'the shared secret' }
        @{ Long = 'server'; Arg = 'text'; Help = 'the ntfy server' }
        @{ Long = 'topic'; Arg = 'text'; Help = 'the ntfy topic' }
        @{ Long = 'reply-topic'; Arg = 'text'; Help = 'the ntfy topic of the replies' }
        @{ Long = 'no-color'; Help = 'plain output' }
        @{ Short = 'd'; Long = 'debug'; Help = 'print the equivalent shell command and send nothing' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell of --debug' }
    )
    Positional    = @{ Arg = 'sendarg'; Max = 2 }
    Values        = @{
        sendaction = { param($ctx) Get-PcRemoteSendActions $ctx }
        # the action, then the key name (key), the move or click (mouse) or the text (text)
        sendarg    = {
            param($ctx)
            $bare = @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words)
            if ($bare.Count -eq 0) { Get-PcRemoteSendActions $ctx }
            elseif ($ctx.Words[$bare[0]] -eq 'key') { Get-PcRemoteKeys $ctx }
            elseif ($ctx.Words[$bare[0]] -eq 'mouse') { Get-PcRemoteMouseWords $ctx }
        }
        key        = { param($ctx) Get-PcRemoteKeys $ctx }
        leader     = $pcRemoteLeaders
        step       = $pcRemoteSteps
        pixels     = $pcRemotePixels
        pc         = { param($ctx) Get-PcDatasyncPcs $ctx }
        lan        = [ordered]@{}
        text       = [ordered]@{}
        file       = '<file>'
        monitor    = $pcRemoteMonitors
        format     = [ordered]@{ png = 'png'; webp = 'webp (needs Pillow on the PC)'; jpeg = 'jpeg (needs Pillow on the PC)' }
        quality    = $pcRemoteQualities
        via        = [ordered]@{ both = 'every configured one (the default)'; tailscale = 'tailscale only'; ntfy = 'ntfy only' }
        lines      = [ordered]@{ '50' = '50'; '100' = '100'; '500' = '500' }
        port       = $pcRemotePort
        shell      = $pcRemoteShells
    }
}

# pc_remote_send.py's positional: the listener's actions, then its queries
function Get-PcRemoteSendActions {
    param($ctx)
    Get-PcRemoteActions $ctx
    New-CompletionValue 'ping' 'is the listener there, over each transport'
    New-CompletionValue 'key' 'press a key'
    New-CompletionValue 'mouse' 'move the pointer a step, or click'
    New-CompletionValue 'text' 'paste a text, then Enter'
    New-CompletionValue 'status' 'what it is doing'
    New-CompletionValue 'logs' 'the end of its log'
    New-CompletionValue 'scrollback' 'what the panes show'
    New-CompletionValue 'actions' 'its list of actions'
    New-CompletionValue 'screenshot' 'save a screenshot of the PC'
    New-CompletionValue 'peers' 'the tailnet machines'
}

Register-CustomCompletion @{
    Commands      = @('pc_remote_lan')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'pc_remote_lan'
    Launchers     = @(New-PythonLauncher -Script 'pc_remote_lan.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Long = 'bind'; Arg = 'lanbind'; Help = 'the address to listen on (default: the LAN address, looked at every minute)' }
        @{ Long = 'port'; Arg = 'port'; Help = 'the port' }
        @{ Long = 'token'; Arg = 'text'; Help = 'the shared secret (default: pc_remote_token)' }
        @{ Long = 'allow'; Arg = 'allow'; Help = 'the clients answered, addresses or networks, comma separated' }
        @{ Short = 'n'; Long = 'dry-run'; Help = 'narrate the keystrokes and pastes, press nothing' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'also print every keystroke and wait' }
        @{ Long = 'no-supervise'; Help = 'one process, not restarted when it dies' }
        @{ Short = 's'; Long = 'status'; Help = 'the address, token, firewall and app settings' }
        @{ Long = 'firewall'; Help = 'add the inbound rule for the local subnet (elevated)' }
        @{ Short = 'd'; Long = 'debug'; Help = 'print the commands that reach this listener, run nothing' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell of --debug' }
    )
    Values        = @{
        lanbind = { Get-PcRemoteLanAddresses }
        port    = $pcRemotePort
        text    = [ordered]@{}
        allow   = [ordered]@{ '192.168.0.0/16' = 'the usual home LAN'; '10.0.0.0/8' = 'a 10.x LAN'; '172.16.0.0/12' = 'a 172.16-31.x LAN' }
        shell   = $pcRemoteShells
    }
}

Register-CustomCompletion @{
    Commands      = @('pc_remote_versions')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'pc_remote_versions'
    Launchers     = @(New-PythonLauncher -Script 'pc_remote_versions.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'p'; Long = 'pc'; Arg = 'pc'; Help = 'only this PC (as the positional), repeatable' }
        @{ Long = 'no-fetch'; Help = 'compare with origin/main as last fetched here' }
        @{ Long = 'via'; Arg = 'via'; Help = 'the transport' }
        @{ Long = 'lan'; Arg = 'lan'; Help = 'also the pc_remote_lan.py PC at this LAN address (ip[:port]), through --bridge' }
        @{ Long = 'lan-name'; Arg = 'text'; Help = '--lan: its computer name (default: its LAN address)' }
        @{ Long = 'bridge'; Arg = 'pc'; Help = '--lan: the PC that forwards to it' }
        @{ Long = 'restart'; Help = 'then Pull notes + restart on every PC that needs it (asks first)' }
        @{ Short = 'y'; Long = 'yes'; Help = '--restart without asking' }
        @{ Short = 'v'; Long = 'verbose'; Help = 'every differing file, the current PCs too' }
        @{ Long = 'json'; Help = 'the result as json' }
        @{ Long = 'timeout'; Arg = 'seconds'; Help = 'seconds per request' }
        @{ Long = 'ntfy-wait'; Arg = 'seconds'; Help = 'how long the ntfy answers are waited for' }
        @{ Long = 'no-color'; Help = 'plain output' }
        @{ Short = 'd'; Long = 'debug'; Help = 'print the equivalent commands and run nothing' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell of --debug' }
    )
    Positional    = @{ Arg = 'pc' }
    Values        = @{
        pc      = { param($ctx) Get-PcDatasyncPcs $ctx }
        via     = [ordered]@{ both = 'tailscale, then ntfy for the rest (the default)'; tailscale = 'tailscale only'; ntfy = 'ntfy only' }
        lan     = [ordered]@{}
        text    = [ordered]@{}
        seconds = [ordered]@{ '8' = '8 (the --timeout default)'; '12' = '12 (the --ntfy-wait default)'; '30' = '30' }
        shell   = $pcRemoteShells
    }
}

# geoquiz_remote.py's words: the route (its ROUTE_INFO / ROUTE_STATS), then the geo-quiz dir
function Get-GeoQuizRemoteWords {
    param($ctx)
    $root = Get-PcRemoteRoot $ctx
    $file = if ($root) { Join-Path $root 'geoquiz_remote.py' }
    $routes = @(if ($file -and (Test-Path -LiteralPath $file)) {
        Get-CustomCompletionCached "geoquiz_remote|routes|$file" @($file) {
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($file), "(?m)^ROUTE_(INFO|STATS) = '(\w+)'")) { $m.Groups[2].Value }
        }
    })
    $about = @{ info = 'what /geoquiz/info answers (the default)'; stats = 'what /geoquiz/stats answers' }
    if (-not ($ctx.Words | Where-Object { $routes -contains $_ })) {
        foreach ($route in $routes) { New-CompletionValue $route $about[$route] }
    }
    Get-PathValues $ctx.Word -Dirs
}

Register-CustomCompletion @{
    Commands      = @('geoquiz_remote')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'geoquiz_remote'
    Launchers     = @(New-PythonLauncher -Script 'geoquiz_remote.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'c'; Long = 'checkout'; Arg = 'checkout'; Help = 'the geo-quiz dir (default: {code_root_dir}/dev/js/my_js/geo-quiz)' }
        @{ Long = 'json'; Help = 'print the answer as json' }
        @{ Short = 'd'; Long = 'debug'; Aliases = @('--show-cmd'); Help = 'print the equivalent shell commands, run nothing' }
    )
    Positional    = @{ Arg = 'word'; Max = 2 }
    Values        = @{
        word     = { param($ctx) Get-GeoQuizRemoteWords $ctx }
        checkout = '<dir>'
    }
}

Register-CustomCompletion @{
    Commands      = @('mdreader_remote')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'mdreader_remote'
    Launchers     = @(New-PythonLauncher -Script 'mdreader_remote.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'n'; Long = 'notes'; Arg = 'dir'; Help = 'the notes repo (as the positional; default {my_notes_path})' }
        @{ Short = 'c'; Long = 'checkout'; Arg = 'dir'; Help = 'the md-reader dir (default: {code_root_dir}/dev/x/utils/md/md-reader)' }
        @{ Long = 'note'; Arg = 'note'; Help = 'diff: the note' }
        @{ Long = 'from'; Arg = 'blob'; Help = 'diff: the blob id of the version that was read' }
        @{ Long = 'lang'; Arg = 'lang'; Help = 'diff: its language' }
        @{ Long = 'json'; Help = 'print the answer as json' }
        @{ Short = 'd'; Long = 'debug'; Aliases = @('--show-cmd'); Help = 'print the equivalent shell command, run nothing' }
    )
    Positional    = @{ Arg = 'word'; Max = 2 }
    Values        = @{
        word = {
            param($ctx)
            if (-not ($ctx.Words | Where-Object { $_ -in 'info', 'diff' })) {
                New-CompletionValue 'info' 'what /mdreader/info answers (the default)'
                New-CompletionValue 'diff' 'what /mdreader/diff answers'
            }
            Get-PathValues $ctx.Word -Dirs
        }
        note = { param($ctx) if ($env:my_notes_path) { Get-PathValues $ctx.Word -Filter '*.md' -Base $env:my_notes_path } }
        lang = [ordered]@{ en = 'in English'; sv = 'in Swedish' }
        dir  = '<dir>'
    }
}

# apps_remote.py --package: Get-MyJavaAppPackages (android_tools.ps1), the my_java/2026 applicationIds

Register-CustomCompletion @{
    Commands      = @('apps_remote')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'apps_remote'
    Launchers     = @(New-PythonLauncher -Script 'apps_remote.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'r'; Long = 'repo'; Arg = 'dir'; Help = 'the checkout (as the positional; default {code_root_dir}/dev/java/my_java)' }
        @{ Long = 'adb'; Help = 'read the stamps of the apps on the phone over adb' }
        @{ Short = 's'; Long = 'serial'; Arg = 'serial'; Help = 'the adb device (default: the only one)' }
        @{ Short = 'p'; Long = 'package'; Arg = 'package'; Help = 'only this package (repeatable)' }
        @{ Long = 'all-packages'; Help = 'every installed app, not only the repo''s applicationIds' }
        @{ Long = 'stamp'; Arg = 'stamp'; Help = 'compare this stamp line (repeatable, --package names it)' }
        @{ Long = 'no-fetch'; Help = 'compare with the last fetch' }
        @{ Long = 'files'; Help = 'list the changed files' }
        @{ Long = 'files-max'; Arg = 'count'; Help = 'files named per app' }
        @{ Long = 'json'; Help = 'print the answer as json' }
        @{ Short = 'd'; Long = 'debug'; Aliases = @('--show-cmd'); Help = 'print the equivalent shell commands, run nothing' }
    )
    Positional    = @{ Arg = 'dir'; Max = 1 }
    Values        = @{
        dir     = { param($ctx) Get-PathValues $ctx.Word -Dirs }
        serial  = { Get-AndroidSerials }
        package = { Get-MyJavaAppPackages }
        stamp   = '<line>'
        count   = [ordered]@{ '40' = '40 (the default)'; '0' = 'none' }
    }
}

Register-CustomCompletion @{
    Commands      = @('test_apps_remote')
    ProjectMarker = @($pcRemoteScript)
    Title         = 'test_apps_remote'
    Launchers     = @(New-PythonLauncher -Script 'test_apps_remote.py' -Named)
    Options       = @(
        $pcRemoteHelp
        @{ Short = 'r'; Long = 'repo'; Arg = 'dir'; Help = 'the my_java checkout (as the positional)' }
        @{ Long = 'port'; Arg = 'port'; Help = 'the harness port' }
        @{ Long = 'adb'; Help = 'add the phone''s apps over adb' }
        @{ Short = 's'; Long = 'serial'; Arg = 'serial'; Help = 'the adb device' }
        @{ Long = 'no-fetch'; Help = 'no git fetch (compared with the last one)' }
        @{ Short = 'd'; Long = 'debug'; Aliases = @('--show-cmd'); Help = 'print the equivalent commands, run nothing' }
    )
    Positional    = @{ Arg = 'dir'; Max = 1 }
    Values        = @{
        dir    = { param($ctx) Get-PathValues $ctx.Word -Dirs }
        port   = [ordered]@{ '8813' = 'the default (never the listener''s 8799)' }
        serial = { Get-AndroidSerials }
    }
}
