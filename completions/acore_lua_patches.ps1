# apply_patches.ps1 ({code_root_dir}/dev/wow/azerothcore_lua_scripts/patches): puts the local fixes back
# after repos/general/run_all.ps1 has cloned the repos again. The shape is described in _lib.ps1. The
# .zsh twin has the .sh script's names for the options (-n, -R, --show-cmd).
#
#   .\patches\apply_patches.ps1 <Tab>    the patches beside the script (lua/lua-battlepass, ...), any number
#   .\patches\apply_patches.ps1 -<Tab>   the options

$acoreLuaPatchesScript = 'patches/apply_patches.ps1'

function Get-AcoreLuaPatchNames {
    param($Ctx)
    if (-not $Ctx.Root) { return }
    $dir = Join-Path $Ctx.Root 'patches'
    foreach ($section in Get-ChildItem -LiteralPath $dir -Directory) {
        foreach ($patch in Get-ChildItem -LiteralPath $section.FullName -Filter '*.patch') {
            $name = "$($section.Name)/$($patch.BaseName)"
            if ($Ctx.Words -notcontains $name) { New-CompletionValue $name "the fixes for $($patch.BaseName)" }
        }
    }
}

Register-CustomCompletion @{
    Commands      = @('apply_patches')
    ProjectDir    = 'dev/wow/azerothcore_lua_scripts'
    ProjectMarker = @($acoreLuaPatchesScript)
    Title         = 'apply_patches'
    IgnoreCase    = $true
    Options       = @(
        @{ Name = '-DryRun'; Aliases = @('-n'); Help = 'only show what would happen' }
        @{ Name = '-Reverse'; Aliases = @('-r'); Help = 'take the fixes out again' }
        @{ Name = '-ShowCmd'; Help = 'print the git commands instead of running them' }
        @{ Name = '-Help'; Aliases = @('-h'); Help = 'show the help' }
    )
    Positional    = @{ Arg = 'patch'; Max = 99 }
    Values        = @{ patch = { param($ctx) Get-AcoreLuaPatchNames $ctx } }
}
