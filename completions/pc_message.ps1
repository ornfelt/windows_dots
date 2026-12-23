# pc_message ({my_notes_path}/scripts/bg/pc_message.py): sends a text or a file to one PC over
# tailscale, encrypted, into that PC's inbox; --list / --read show this PC's inbox. The shape is
# described in _lib.ps1; the options mirror pc_message.py's build_parser().
#
#   python pc_message.py <Tab>                  the PCs (the first word, unless --to)
#   python pc_message.py lenovo2 --file <Tab>   the plain file completion
#   python pc_message.py --to <Tab>             the PCs
#   python pc_message.py --read <Tab>           this PC's inbox, newest first
#   python "$env:my_notes_path\scripts\bg\pc_message.py" --cmd-shell <Tab>   from any dir
#
# The PCs come from pc_datasync.ps1's Get-PcDatasyncPcs ({my_notes_path}/env/pc_labels.txt), the
# inbox from C:/local/datasync/inbox (or PC_DATASYNC_DIR / PC_DATASYNC_LOCAL_ROOT), cached until a
# message arrives. The words after the PC are free text (or one existing file's path, sent as the
# file: --file completes paths). The launcher is -Named: python's own completion stays for the
# other scripts of scripts/bg. The .zsh twin reads ~/Documents/local on Linux.

Import-CustomCompletionFile 'pc_datasync'   # Get-PcDatasyncPcs
$pcMessageScript = 'pc_message.py'

# This PC's inbox, newest first: the name, its time and size
function Get-PcMessageInbox {
    $dir = if ($env:PC_DATASYNC_DIR) { $env:PC_DATASYNC_DIR } else {
        Join-Path $(if ($env:PC_DATASYNC_LOCAL_ROOT) { $env:PC_DATASYNC_LOCAL_ROOT } else { 'C:/local' }) 'datasync'
    }
    $inbox = Join-Path $dir 'inbox'
    if (-not (Test-Path -LiteralPath $inbox)) { return }
    Get-CustomCompletionCached "pc_message|inbox|$inbox" @($inbox) {
        Get-ChildItem -LiteralPath $inbox -File | Sort-Object LastWriteTime -Descending | ForEach-Object {
            New-CompletionValue $_.Name ('{0:yyyy-MM-dd HH:mm}, {1} bytes' -f $_.LastWriteTime, $_.Length)
        }
    }
}

# The PCs, as pc_datasync completes them
function Get-PcMessagePcs {
    param($ctx)
    if (Get-Command Get-PcDatasyncPcs -ErrorAction SilentlyContinue) { Get-PcDatasyncPcs $ctx }
}

Register-CustomCompletion @{
    Commands      = @('pc_message')
    ProjectMarker = @($pcMessageScript, 'pc_datasync.py')
    Title         = 'pc_message'
    Launchers     = @(New-PythonLauncher -Script $pcMessageScript -Named)
    Options       = @(
        @{ Short = 'h'; Long = 'help'; Help = 'the help' }
        @{ Long = 'to'; Arg = 'pc'; Help = 'the PC (every word is then text)' }
        @{ Short = 'f'; Long = 'file'; Arg = 'file'; Help = 'send this file (its name goes along, encrypted)' }
        @{ Long = 'text'; Help = 'send the words as text even when they name a file' }
        @{ Short = 'l'; Long = 'list'; Help = 'this PC''s inbox, newest first' }
        @{ Short = 'r'; Long = 'read'; Arg = 'inbox'; Help = 'print a message of this PC''s inbox: the newest, or the one whose name contains it' }
        @{ Short = 'n'; Long = 'count'; Arg = 'count'; Help = '--list: how many' }
        @{ Long = 'timeout'; Arg = 'seconds'; Help = 'seconds to wait for the PC' }
        @{ Long = 'show-cmd'; Help = 'print the equivalent command (the POST of the encrypted envelope, or the inbox listing) instead of running' }
        @{ Long = 'cmd-shell'; Arg = 'shell'; Help = 'the shell for --show-cmd' }
        @{ Long = 'no-color'; Help = 'plain output' }
    )
    Positional    = @{ Arg = 'words' }
    Values        = @{
        pc      = { param($ctx) Get-PcMessagePcs $ctx }
        file    = '<file>'
        inbox   = { Get-PcMessageInbox }
        # the PC first (unless --to), then free text
        words   = {
            param($ctx)
            $to = @($ctx.Words | Where-Object { $_ -eq '--to' -or $_ -like '--to=*' })
            if ($to.Count -eq 0 -and @(Get-CustomCompletionBareWords $ctx.Spec $ctx.Words).Count -eq 0) { Get-PcMessagePcs $ctx }
        }
        count   = [ordered]@{ '20' = 'the default'; '50' = '50'; '200' = '200' }
        seconds = [ordered]@{ '30' = 'the default'; '10' = 'quick'; '120' = 'a big file on a relay' }
        shell   = [ordered]@{ powershell = 'PowerShell (the default on Windows)'; bash = 'bash (the default elsewhere)' }
    }
}
