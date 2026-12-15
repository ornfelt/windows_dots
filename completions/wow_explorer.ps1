# wow_explorer ({code_root_dir}/dev/wow/my_wow/c/wow_explorer), the MPQ file explorer: its exe is
# explorer(.exe), Windows Explorer's name too, so it completes only inside a wow_explorer tree
# (the typed exe or the cwd under it; RequireRoot).
# The options mirror src/explorer.c (explorer -h); plain getopt, short options only.

Register-CustomCompletion @{
    Commands      = @('explorer')
    ProjectDir    = 'dev/wow/my_wow/c/wow_explorer'
    ProjectMarker = @('src/explorer.c', 'src/gfx_ui')
    RequireRoot   = $true
    Options       = @(
        @{ Short = 'h'; Help = 'show the help' }
        @{ Short = 'p'; Arg = 'path';   Help = 'the game path, the dir holding Data/ (default: WOW_DATA)' }
        @{ Short = 'l'; Arg = 'locale'; Help = 'the locale (default enGB)' }
        Get-GfxOptions window, device, resolution -ShortOnly
        @{ Short = 's'; Arg = 'scale';  Help = 'the ui scale (default: what the display is scaled by)' }
    )
    # its own backend table (src/gfx_ui/gfx_app.cpp) has no jkg
    Values        = (Get-GfxValues -ExcludeDevices jkg) + @{
        path   = '<dir>'
        locale = $WowLocales
        scale  = [ordered]@{ '1' = '100 %'; '1.25' = '125 %'; '1.5' = '150 %'; '2' = '200 %' }
    }
}
