# openjk.ps1 - starts OpenJK (Jedi Academy multiplayer / single player, Jedi Outcast single player,
# the dedicated server) from the install its build tree puts in the install prefix.
#
# Usage examples (nothing runs without `run` as the first arg; the args after it in any order,
# case insensitive; `.openjk help` lists them all):
# cd into the repo and print how to run it, through this script and by hand (runs nothing):
# .openjk
#
# Jedi Academy multiplayer (the default), single player, Jedi Outcast:
# .openjk run
# .openjk run sp
# .openjk run jo
#
# the JA+ mod, on the rend2 renderer, windowed at 1600x900:
# .openjk run japp rend2 win size=1600x900
#
# a multiplayer map with bots, on a fresh config, writing qconsole.log:
# .openjk run map=mp/ffa3 bots fresh log
#
# a single player level with cheats (devmap), rebuilt (Debug) and installed first (a build that is
# newer than the install is installed on its own; noinstall skips that):
# .openjk run sp dev=t1_sour build config=Debug
#
# install / update the player model mods (D:/2024/star_wars_ja_mods/players) into the game's home
# first, and remove them again:
# .openjk run playermods dev win
# .openjk run playermods=remove
#
# a dedicated server, raw game args after the options (from the first + arg on):
# .openjk run ded map=mp/duel1 +set g_gametype 3
#
# print the PowerShell lines for this run instead of running them:
# .openjk run jo dev print

function Write-Label($text) { Write-Host "$text" -ForegroundColor DarkGray }
function Write-Alt  ($text) { Write-Host "$text" -ForegroundColor Magenta  }
function Write-Extra($text) { Write-Host "$text" -ForegroundColor Blue     }
function Write-Warn ($text) { Write-Host "$text" -ForegroundColor DarkYellow }
function Write-Ok   ($text) { Write-Host "$text" -ForegroundColor Green    }
function Write-Err  ($text) { Write-Host "$text" -ForegroundColor Red      }

# When true, missing game data is extracted without asking first (the `yes` option does the same)
$AUTO_COPY_DATA = $false

$CODE_ROOT = $(if ($env:code_root_dir) { $env:code_root_dir } else { $HOME })
# The checkout: the first of these that exists
$REPO_ROOT_CANDIDATES = @((Join-Path -Path $CODE_ROOT -ChildPath "Code/c++/OpenJK"), (Join-Path -Path $CODE_ROOT -ChildPath "Code2/C++/OpenJK"))
$REPO_ROOT = $REPO_ROOT_CANDIDATES[0]
foreach ($repoCandidate in $REPO_ROOT_CANDIDATES) {
	if (Test-Path -Path $repoCandidate -PathType Container) { $REPO_ROOT = $repoCandidate; break }
}
# Build trees: the build*/ dirs holding a CMake cache; the exes are in <tree>/<config>/ (Visual
# Studio) or <tree>/ (Ninja). The tree / config with the newest exe of the game wins, and the
# install prefix is where the game runs from
$BUILD_DIR_PATTERN = "build*"
$CMAKE_CACHE_NAME = "CMakeCache.txt"
$INSTALL_PREFIX_VAR = "CMAKE_INSTALL_PREFIX"
$PORTABLE_VAR = "BuildPortableVersion"
$CONFIGS = @("Debug", "Release", "RelWithDebInfo", "MinSizeRel")
# Every run installs the tree first when it holds a built exe / dll newer than the last install, or
# the last install came from another tree / config (the stamp in the install prefix records it)
$BUILT_FILE_PATTERNS = @("*.exe", "*.dll")
$INSTALL_STAMP_NAME = "openjk_install_stamp.txt"
$BUILD_TIME_FORMAT = "yyyy-MM-dd HH:mm:ss"

# The install prefix when no build tree names one, or when it names CMake's Windows default under
# Program Files (not writable without admin): `cmake --install --prefix` installs there instead.
# `build` configures build/ with it when no tree exists yet
$DEFAULT_INSTALL_PREFIX = Join-Path -Path $env:LOCALAPPDATA -ChildPath "openjk"
$UNWRITABLE_PREFIX_ROOTS = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
$DEFAULT_BUILD_DIR = "build"
$DEFAULT_CONFIG = "RelWithDebInfo"
$CONFIGURE_ARGS = @("-A", "x64", "-D$INSTALL_PREFIX_VAR=$DEFAULT_INSTALL_PREFIX")
$ARCH_NAMES = @{ "AMD64" = "x86_64"; "x86" = "x86"; "ARM64" = "arm64" }
$ARCH = $ARCH_NAMES[$env:PROCESSOR_ARCHITECTURE]
if (-not $ARCH) { $ARCH = "x86_64" }

# The games: <install prefix>/<dir>/<exe>.<arch>.exe, with the game data in <dir>/base/assets*.pk3
$GAME_NAMES = @("mp", "sp", "jo", "ded")
$DEFAULT_GAME = "mp"
$GAME_ALIASES = @{ "ja" = "mp"; "multiplayer" = "mp"; "jasp" = "sp"; "singleplayer" = "sp"; "jk2" = "jo"; "josp" = "jo"; "outcast" = "jo"; "server" = "ded"; "dedicated" = "ded" }
$GAME_EXES = @{ "mp" = "openjk"; "sp" = "openjk_sp"; "jo" = "openjo_sp"; "ded" = "openjkded" }
$JA_DIR = "JediAcademy"
$JO_DIR = "JediOutcast"
$GAME_DIRS = @{ "mp" = $JA_DIR; "sp" = $JA_DIR; "jo" = $JO_DIR; "ded" = $JA_DIR }
$GAME_INFO = @{
	"mp" = "Jedi Academy multiplayer (also: ja, multiplayer)"
	"sp" = "Jedi Academy single player (also: jasp, singleplayer)"
	"jo" = "Jedi Outcast single player (also: jk2, josp, outcast)"
	"ded" = "Jedi Academy dedicated server (also: server, dedicated)"
}
# dev / bots load this map; the server starts it with map (no cheats), the others with devmap
$GAME_DEV_MAPS = @{ "mp" = "mp/ffa1"; "sp" = "yavin1"; "jo" = "kejim_post"; "ded" = "mp/ffa1" }
$GAME_MAP_COMMANDS = @{ "mp" = "+devmap"; "sp" = "+devmap"; "jo" = "+devmap"; "ded" = "+map" }
$MP_GAMES = @("mp", "ded")
$GAME_DATA_DIR_NAME = "base"
$GAME_DATA_PATTERN = "assets*.pk3"

# Missing game data is extracted from <any drive>/2024/<zip> (the drive letter of the HDD may
# change); only base/assets*.pk3 is taken (the zips' OpenAL32.dll crashes OpenJK)
$HDD_DATA_DIR = "2024"
$GAME_DATA_ZIPS = @{ $JA_DIR = "JK_JA_GameData.zip"; $JO_DIR = "jedi_outcast_gamedata.zip" }
$GAME_DATA_ZIP_ENTRY = "$GAME_DATA_DIR_NAME/$GAME_DATA_PATTERN"

# playermods: the fork's installer copies the player model mods into the game's home base/ (Jedi
# Academy only) and writes a manifest there; the players dir is playermods=<dir>, else the first of
# <any drive>/2024/<subpath> and ~/Downloads/<subpath> that exists
$PLAYER_MODS_INSTALLER = "tools/player_mods/install_player_mods.ps1"
$PLAYER_MODS_MANIFEST = "player_mods_manifest.txt"
$PLAYER_MODS_SUBPATH = "star_wars_ja_mods/players"
$PLAYER_MODS_TOKENS = @("playermods", "pmods", "mods")
$PLAYER_MODS_GAMES = @("mp", "sp", "ded")

# Launch options (Show-Help)
$SCRIPT_INVOCATION = $MyInvocation.InvocationName
$RUN_COMMAND = "run"
$HELP_TOKENS = @("help", "h")
$PRINT_TOKENS = @("print", "onlyprint", "showcmd")
$OPTION_VALUE_SEPARATOR = "="
$PASSTHROUGH_PREFIX = "+"
# cl_renderer is archived in the config, so vanilla is needed to leave rend2 again (mp only)
$RENDERERS = [ordered]@{ "rend2" = "rd-rend2"; "vanilla" = "rd-vanilla" }
$JAPLUS_MOD = "japlus"
$JAPLUS_TOKENS = @("japp", "japlus")
$BOTS = @("Tavion", "Desann", "Alora")
$BOT_SKILL = "3"
$BOT_WAIT_FRAMES = "200"
$WINDOWED_ARGS = @("+set", "r_fullscreen", "0")
$FULLSCREEN_ARGS = @("+set", "r_fullscreen", "1")
$LOG_ARGS = @("+set", "logfile", "2")
$NO_BOTS_ARGS = @("+set", "bot_enable", "0")
$NO_SOUND_ARGS = @("+set", "s_initsound", "0")
$NO_SCALE_ARGS = @("+set", "g_modelScale", "0")
$FRESH_HOME_DIR = Join-Path -Path $env:TEMP -ChildPath "openjk-fresh"
# The game's own home (fs_homepath): configs, mods like japlus, qconsole.log. A portable build
# (BuildPortableVersion) has none: it uses the game's dir
$DEFAULT_HOME_DIR = Join-Path -Path ([Environment]::GetFolderPath("MyDocuments")) -ChildPath "My Games/OpenJK"

function Show-Help {
	Write-Alt "openjk - start OpenJK from the install of its newest build under $REPO_ROOT/$BUILD_DIR_PATTERN"
	Write-Host @"

Usage: $SCRIPT_INVOCATION $RUN_COMMAND [options] [+game args...]
Nothing runs without $RUN_COMMAND as the first arg; a bare $SCRIPT_INVOCATION cds into the repo and prints how to run it.
Options are case insensitive, in any order, with or without leading dashes.

Game (default $DEFAULT_GAME):
"@
	foreach ($name in $GAME_NAMES) {
		Write-Host ("  {0,-6} {1,-34} {2}" -f $name, "$($GAME_DIRS[$name])/$($GAME_EXES[$name]).$ARCH.exe", $GAME_INFO[$name])
	}
	Write-Host @"

Build / install (the tree: the build*/ dir and config with the newest exe of the game; runs from
its $INSTALL_PREFIX_VAR, or $DEFAULT_INSTALL_PREFIX when that is under Program Files):
  tree=<dir>             this build dir instead (relative to the repo, or absolute)
  config=<name>          this config instead ($($CONFIGS -join ' / '); $DEFAULT_CONFIG when nothing is built)
  build                  cmake --build, then cmake --install ($DEFAULT_BUILD_DIR/ configured when no tree exists)
  install                cmake --install, even when the install is up to date
  noinstall              don't install a build that is newer than the install (done on its own otherwise)

Game data:
  yes                    extract missing game data without asking (from <drive>:/$HDD_DATA_DIR/$($GAME_DATA_ZIPS[$JA_DIR]) / $($GAME_DATA_ZIPS[$JO_DIR]))

Player mods (Jedi Academy: $($PLAYER_MODS_GAMES -join ', '); the fork's $PLAYER_MODS_INSTALLER):
  $($PLAYER_MODS_TOKENS -join ' | ')  install / update the player model mods into <home>/$GAME_DATA_DIR_NAME first (unchanged
                         files are kept) - the fork's mod list, override pk3 and modelscale.cfg
  playermods=remove      remove what the installer put into <home>/$GAME_DATA_DIR_NAME first (its manifest)
  playermods=<dir>       install from this players dir (default <drive>:/$HDD_DATA_DIR/$PLAYER_MODS_SUBPATH, else ~/Downloads/$PLAYER_MODS_SUBPATH)
  noscale                g_modelScale 0: the mods keep their own size (no modelscale.cfg / /modelscale)

Renderer / mods:
  $($RENDERERS.Keys -join ' | ')         cl_renderer $($RENDERERS.Values -join ' / ') (mp only; it is remembered in the config)
  mod=<name>             fs_game <name> (a mod dir in the game's dir or in its home)
  $($JAPLUS_TOKENS -join ' | ')         mod=$JAPLUS_MOD (JA+)

Window / sound:
  win                    windowed (r_fullscreen 0)
  full                   fullscreen (r_fullscreen 1)
  size=<W>x<H>           r_mode -1, r_customwidth / r_customheight
  nosound                s_initsound 0

Starting:
  dev                    $($GAME_MAP_COMMANDS["mp"]) of the game's dev map (mp $($GAME_DEV_MAPS["mp"]), sp $($GAME_DEV_MAPS["sp"]), jo $($GAME_DEV_MAPS["jo"]); ded uses $($GAME_MAP_COMMANDS["ded"]))
  dev=<map>, map=<map>   that map instead
  bots                   +addbot $($BOTS -join ', ') (skill $BOT_SKILL) on the map (the dev map if none; mp / ded)
  nobots                 bot_enable 0 (mp / ded)
  connect=<address>      +connect <address> instead of a map (mp)
  fresh                  empty fs_homepath at $FRESH_HOME_DIR (cleared each run)
  log                    logfile 2 (qconsole.log in <home>/<mod or base>)

Other:
  +...                   this arg and all after it go to the game as they are
  $($PRINT_TOKENS -join ' | ')  print the PowerShell lines for this run instead of running them
  $($HELP_TOKENS -join ' | ') (also -help, --help)  this help

The game's home is $DEFAULT_HOME_DIR, or the game's dir for a portable build ($PORTABLE_VAR).

Examples:
  $SCRIPT_INVOCATION $RUN_COMMAND japp rend2 win
  $SCRIPT_INVOCATION $RUN_COMMAND map=mp/ffa3 bots fresh log
  $SCRIPT_INVOCATION $RUN_COMMAND sp dev=t1_sour build config=Debug
  $SCRIPT_INVOCATION $RUN_COMMAND playermods dev win
  $SCRIPT_INVOCATION $RUN_COMMAND ded map=mp/duel1 +set g_gametype 3

"@
	Show-ManualRun
}

function Show-Usage {
	# A bare call: how to run OpenJK, through this script and by hand
	Write-Alt "openjk - $REPO_ROOT"
	Write-Label "Run it through this script (the options after $RUN_COMMAND; '$SCRIPT_INVOCATION help' lists them):"
	Write-Extra "$SCRIPT_INVOCATION $RUN_COMMAND [$($GAME_NAMES -join ' | ')]"
	Show-ManualRun
}

function Show-ManualRun {
	# Prints how to build / install it and start each installed game by hand, without this script
	$build = @(Find-GameBuilds)[0]
	$tree = $(if ($build) { $build.Tree } else { @(Find-BuildTrees)[0] })
	if (-not $tree) { $tree = Join-Path -Path $REPO_ROOT -ChildPath $DEFAULT_BUILD_DIR }
	$config = $(if ($build -and $build.Config) { $build.Config } else { $DEFAULT_CONFIG })
	$prefix = Get-InstallPrefix $tree
	$treeRel = Get-RepoRelative $tree

	Write-Label "Or by hand - build and install (from $REPO_ROOT; into $prefix):"
	Write-Extra "cmake --build $(Format-ShellArg $treeRel) --config $config --parallel; cmake --install $(Format-ShellArg $treeRel) --config $config --prefix $(Format-ShellArg $prefix)"
	$found = $false
	foreach ($name in $GAME_NAMES) {
		$gameDir = Join-Path -Path $prefix -ChildPath $GAME_DIRS[$name]
		$exeName = Get-ExeName $name
		if (-not (Test-Path -Path (Join-Path -Path $gameDir -ChildPath $exeName) -PathType Leaf)) { continue }
		if (-not $found) { Write-Label "and run an installed game from its dir:"; $found = $true }
		Write-Extra "Push-Location $(Format-ShellArg $gameDir); .\$exeName; Pop-Location   # ${name}: $(Get-GameTitle $name)"
	}
	if (-not $found) { Write-Warn "Nothing is installed in $prefix yet." }
}

function Read-Command($arg) {
	# Returns on run; help shows the help, anything else the usage, and exits
	$name = ([string]$arg).TrimStart("-").ToLowerInvariant()
	if ($name -eq $RUN_COMMAND) { return }
	if ($HELP_TOKENS -contains $name) {
		Show-Help
		exit 0
	}
	Write-Err "Nothing runs without $RUN_COMMAND as the first arg (got: $arg)."
	Show-Usage
	exit 1
}

function Read-Options($argList) {
	# The launch options from the script args; exits on an unknown one
	$opts = @{
		Help = $false; PrintOnly = $false; Game = $DEFAULT_GAME; Tree = $null; Config = $null
		Build = $false; Install = $false; NoInstall = $false; Yes = $false; Renderer = $null; Mod = $null
		PlayerMods = $null; PlayersDir = $null; NoScale = $false
		Windowed = $false; Fullscreen = $false; Size = $null; NoSound = $false; Dev = $false
		Map = $null; Bots = $false; NoBots = $false; Connect = $null; Fresh = $false; Log = $false
		Extra = @()
	}

	for ($i = 0; $i -lt $argList.Count; $i++) {
		$raw = [string]$argList[$i]
		if ($raw.StartsWith($PASSTHROUGH_PREFIX)) {
			$opts.Extra = @($argList | Select-Object -Skip $i | ForEach-Object { [string]$_ })
			break
		}

		$name, $value = $raw.TrimStart("-") -split $OPTION_VALUE_SEPARATOR, 2
		$name = $name.ToLowerInvariant()
		if ($GAME_ALIASES.ContainsKey($name)) { $name = $GAME_ALIASES[$name] }

		if ($HELP_TOKENS -contains $name) { $opts.Help = $true }
		elseif ($PRINT_TOKENS -contains $name) { $opts.PrintOnly = $true }
		elseif ($GAME_NAMES -contains $name) { $opts.Game = $name }
		elseif ($name -eq "tree" -and $value) { $opts.Tree = $value }
		elseif ($name -eq "config" -and ($CONFIGS -contains $value)) { $opts.Config = $CONFIGS | Where-Object { $_ -ieq $value } }
		elseif ($name -eq "build") { $opts.Build = $true }
		elseif ($name -eq "install") { $opts.Install = $true }
		elseif ($name -eq "noinstall") { $opts.NoInstall = $true }
		elseif ($name -eq "yes") { $opts.Yes = $true }
		elseif ($PLAYER_MODS_TOKENS -contains $name) {
			if (-not $value) { $opts.PlayerMods = "install" }
			elseif ($value -ieq "remove" -or $value -ieq "uninstall") { $opts.PlayerMods = "remove" }
			else { $opts.PlayerMods = "install"; $opts.PlayersDir = $value }
		}
		elseif ($name -eq "noscale") { $opts.NoScale = $true }
		elseif ($RENDERERS.Contains($name)) { $opts.Renderer = $RENDERERS[$name] }
		elseif ($name -eq "mod" -and $value) { $opts.Mod = $value }
		elseif ($JAPLUS_TOKENS -contains $name) { $opts.Mod = $JAPLUS_MOD }
		elseif ($name -eq "win") { $opts.Windowed = $true }
		elseif ($name -eq "full") { $opts.Fullscreen = $true }
		elseif ($name -eq "size" -and $value -match '^\d+x\d+$') { $opts.Size = $value }
		elseif ($name -eq "nosound") { $opts.NoSound = $true }
		elseif ($name -eq "dev") { $opts.Map = $value; $opts.Dev = $true }
		elseif ($name -eq "map" -and $value) { $opts.Map = $value; $opts.Dev = $true }
		elseif ($name -eq "bots") { $opts.Bots = $true }
		elseif ($name -eq "nobots") { $opts.NoBots = $true }
		elseif ($name -eq "connect" -and $value) { $opts.Connect = $value }
		elseif ($name -eq "fresh") { $opts.Fresh = $true }
		elseif ($name -eq "log") { $opts.Log = $true }
		else {
			Write-Err "Unknown arg: $raw (tree= / config=<$($CONFIGS -join '|')> / mod= / size=<W>x<H> / map= / connect= need a value) - see '$SCRIPT_INVOCATION help'."
			exit 1
		}
	}

	# dev / map= / bots load a map; a dev / bots without one (and a server) get the game's dev map
	if ($opts.Dev -or $opts.Bots -or $opts.Game -eq "ded") {
		if (-not $opts.Map) { $opts.Map = $GAME_DEV_MAPS[$opts.Game] }
	}
	if ($opts.Windowed -and $opts.Fullscreen) { Write-Warn "win and full both given - using full."; $opts.Windowed = $false }
	if ($MP_GAMES -notcontains $opts.Game) {
		$ignored = @()
		if ($opts.Renderer) { $ignored += $opts.Renderer }
		if ($opts.Bots) { $ignored += "bots" }
		if ($opts.NoBots) { $ignored += "nobots" }
		if ($opts.Connect) { $ignored += "connect=$($opts.Connect)" }
		if ($ignored.Count -gt 0) { Write-Warn "$($ignored -join ', ') is multiplayer only - ignoring it for $($opts.Game)." }
		$opts.Renderer = $null; $opts.Bots = $false; $opts.NoBots = $false; $opts.Connect = $null
	}
	if ($opts.PlayerMods -and $PLAYER_MODS_GAMES -notcontains $opts.Game) {
		Write-Warn "playermods is for Jedi Academy ($($PLAYER_MODS_GAMES -join ', ')) - ignoring it for $($opts.Game)."
		$opts.PlayerMods = $null
	}
	return $opts
}

function Get-GameTitle($game) {
	# The game's description without its aliases
	return ($GAME_INFO[$game] -split ' \(')[0]
}

function Get-ExeName($game) {
	return "$($GAME_EXES[$game]).$ARCH.exe"
}

function Get-RepoRelative($path) {
	$full = [System.IO.Path]::GetFullPath($path)
	$root = [System.IO.Path]::GetFullPath($REPO_ROOT).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
	if ($full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) { return $full.Substring($root.Length) }
	return $full
}

function Find-BuildTrees {
	# The build*/ dirs holding a CMake cache, newest cache first
	return @(Get-ChildItem -Path $REPO_ROOT -Directory -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -like $BUILD_DIR_PATTERN -and (Test-Path -Path (Join-Path -Path $_.FullName -ChildPath $CMAKE_CACHE_NAME) -PathType Leaf) } |
		Sort-Object { (Get-Item -Path (Join-Path -Path $_.FullName -ChildPath $CMAKE_CACHE_NAME)).LastWriteTime } -Descending |
		ForEach-Object { $_.FullName })
}

function Find-GameBuilds($game = $DEFAULT_GAME, $trees = (Find-BuildTrees), $config = $null) {
	# The game's exe in each tree's <config>/ (or the tree itself), newest first, as
	# @{ Tree; Config; Exe }; only the given config when one is given
	$exeName = Get-ExeName $game
	$found = @()
	foreach ($tree in $trees) {
		$configs = $(if ($config) { @($config) } else { $CONFIGS })
		foreach ($cfg in $configs) {
			$exe = Join-Path -Path (Join-Path -Path $tree -ChildPath $cfg) -ChildPath $exeName
			if (Test-Path -Path $exe -PathType Leaf) { $found += @{ Tree = $tree; Config = $cfg; Exe = Get-Item -Path $exe } }
		}
		$exe = Join-Path -Path $tree -ChildPath $exeName
		if (-not $config -and (Test-Path -Path $exe -PathType Leaf)) { $found += @{ Tree = $tree; Config = $null; Exe = Get-Item -Path $exe } }
	}
	return @($found | Sort-Object { $_.Exe.LastWriteTime } -Descending)
}

function Get-CacheValue($tree, $var) {
	# The tree's cached <var>:<TYPE>=<value>, else $null
	$cache = Join-Path -Path $tree -ChildPath $CMAKE_CACHE_NAME
	if (-not (Test-Path -Path $cache -PathType Leaf)) { return $null }
	$line = Select-String -Path $cache -Pattern "^${var}:[A-Z]*=(.*)$" | Select-Object -First 1
	if ($line) { return $line.Matches[0].Groups[1].Value }
	return $null
}

function Get-InstallPrefix($tree) {
	# The tree's cached CMAKE_INSTALL_PREFIX, else (or when under Program Files) the default
	$prefix = $(if ($tree) { Get-CacheValue $tree $INSTALL_PREFIX_VAR })
	if (-not $prefix) { return $DEFAULT_INSTALL_PREFIX }
	$prefix = [System.IO.Path]::GetFullPath($prefix)
	foreach ($root in $UNWRITABLE_PREFIX_ROOTS) {
		if ($prefix.StartsWith($root.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $DEFAULT_INSTALL_PREFIX }
	}
	return $prefix
}

function Test-PortableBuild($tree) {
	# True when the tree builds a portable OpenJK (no homepath: the game's dir is its home)
	return ((Get-CacheValue $tree $PORTABLE_VAR) -match '^(ON|1|TRUE|YES)$')
}

function Resolve-Game($opts) {
	# The tree (tree=, else the one with the newest exe of the game, else the newest tree, else
	# build/), its config, the game's exe in it, the install prefix, the game's dir and exe, and
	# the game's home (fs_homepath)
	$trees = $(if ($opts.Tree) {
		@($(if ([System.IO.Path]::IsPathRooted($opts.Tree)) { $opts.Tree } else { Join-Path -Path $REPO_ROOT -ChildPath $opts.Tree }))
	} else { Find-BuildTrees })
	$newest = @(Find-GameBuilds $opts.Game $trees $opts.Config)[0]
	$tree = $(if ($newest) { $newest.Tree } elseif ($trees.Count -gt 0) { $trees[0] } else { Join-Path -Path $REPO_ROOT -ChildPath $DEFAULT_BUILD_DIR })
	$config = $(if ($opts.Config) { $opts.Config } elseif ($newest) { $newest.Config } else { $DEFAULT_CONFIG })
	$exeName = Get-ExeName $opts.Game
	$treeExe = $(if ($config -and (Test-Path -Path (Join-Path -Path $tree -ChildPath $config) -PathType Container)) {
		Join-Path -Path (Join-Path -Path $tree -ChildPath $config) -ChildPath $exeName
	} else { Join-Path -Path $tree -ChildPath $exeName })
	$prefix = Get-InstallPrefix $tree
	$gameDir = Join-Path -Path $prefix -ChildPath $GAME_DIRS[$opts.Game]
	$portable = Test-PortableBuild $tree
	return @{
		Tree = $tree; Config = $config; TreeExe = $treeExe; Prefix = $prefix; GameDir = $gameDir
		ExeName = $exeName; ExePath = Join-Path -Path $gameDir -ChildPath $exeName; Portable = $portable
		HomeDir = $(if ($opts.Fresh) { $FRESH_HOME_DIR } elseif ($portable) { $gameDir } else { $DEFAULT_HOME_DIR })
	}
}

function Get-BuildCommands($opts, $game) {
	# The PowerShell lines configuring (when the tree has no cache), building and installing the
	# tree, as `build` / `install` ask
	$commands = @()
	if ($opts.Build) {
		if (-not (Test-Path -Path (Join-Path -Path $game.Tree -ChildPath $CMAKE_CACHE_NAME) -PathType Leaf)) {
			$commands += "cmake -S $(Format-ShellArg $REPO_ROOT) -B $(Format-ShellArg $game.Tree) $(($CONFIGURE_ARGS | ForEach-Object { Format-ShellArg $_ }) -join ' ')"
		}
		$commands += "cmake --build $(Format-ShellArg $game.Tree) --config $($game.Config) --parallel"
	}
	if ($opts.Build -or $opts.Install) {
		$commands += "cmake --install $(Format-ShellArg $game.Tree) --config $($game.Config) --prefix $(Format-ShellArg $game.Prefix)"
	}
	return $commands
}

function Invoke-BuildAndInstall($opts, $game) {
	# Configures (when needed), builds and installs the tree, as `build` / `install` ask
	if ($opts.Build) {
		if (-not (Test-Path -Path (Join-Path -Path $game.Tree -ChildPath $CMAKE_CACHE_NAME) -PathType Leaf)) {
			Write-Warn "No configured $($game.Tree) yet - configuring it."
			Write-Extra "cmake -S $REPO_ROOT -B $($game.Tree) $($CONFIGURE_ARGS -join ' ')"
			& cmake -S $REPO_ROOT -B $game.Tree @CONFIGURE_ARGS
			if ($LASTEXITCODE -ne 0) { Write-Err "Configure failed."; exit 1 }
		}
		Write-Extra "cmake --build $($game.Tree) --config $($game.Config) --parallel"
		& cmake --build $game.Tree --config $game.Config --parallel
		if ($LASTEXITCODE -ne 0) { Write-Err "Build failed."; exit 1 }
	}
	Write-Extra "cmake --install $($game.Tree) --config $($game.Config) --prefix $($game.Prefix)"
	& cmake --install $game.Tree --config $game.Config --prefix $game.Prefix
	if ($LASTEXITCODE -ne 0) { Write-Err "Install failed."; exit 1 }
	Set-Content -Path (Join-Path -Path $game.Prefix -ChildPath $INSTALL_STAMP_NAME) -Value (Get-InstallSource $game) -Encoding ascii
	Write-Ok "Installed into $($game.Prefix)."
}

function Get-InstallSource($game) {
	# What the install stamp records: the tree and config installed from
	return "$([System.IO.Path]::GetFullPath($game.Tree))|$($game.Config)"
}

function Get-InstallReason($game) {
	# Why the tree should be installed before this run, else $null: the game is not installed, the
	# last install came from another tree / config (or predates the stamp), or a built exe / dll is
	# newer than it. $null too when the tree holds no build of the game
	if (-not (Test-Path -Path $game.TreeExe -PathType Leaf)) { return $null }
	if (-not (Test-Path -Path $game.ExePath -PathType Leaf)) { return "$($game.ExeName) is not installed yet" }
	$stamp = Join-Path -Path $game.Prefix -ChildPath $INSTALL_STAMP_NAME
	if (-not (Test-Path -Path $stamp -PathType Leaf)) { return "no install stamp in $($game.Prefix) yet" }
	$source = (Get-Content -Path $stamp -TotalCount 1)
	if ($source -ne (Get-InstallSource $game)) { return "the install came from $source" }
	$builtDir = Split-Path -Path $game.TreeExe -Parent
	$stampTime = (Get-Item -Path $stamp).LastWriteTime
	$newer = @(Get-ChildItem -Path (Join-Path -Path $builtDir -ChildPath "*") -File -Include $BUILT_FILE_PATTERNS -ErrorAction SilentlyContinue |
		Where-Object { $_.LastWriteTime -gt $stampTime } | Sort-Object LastWriteTime -Descending)
	if ($newer.Count -gt 0) {
		return "$($newer.Count) built file(s) newer than the install ($(($newer | Select-Object -First 3 | ForEach-Object { $_.Name }) -join ', ')$(if ($newer.Count -gt 3) { ', ...' }))"
	}
	return $null
}

function Get-GameDataPaks($dataDir) {
	return @(Get-ChildItem -Path $dataDir -File -Filter $GAME_DATA_PATTERN -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
}

function Find-HddFile($subPath) {
	# The first <drive>:/2024/<subPath> that exists (the HDD's drive letter may change)
	foreach ($drive in (Get-PSDrive -PSProvider FileSystem | Sort-Object Name)) {
		$candidate = Join-Path -Path (Join-Path -Path $drive.Root -ChildPath $HDD_DATA_DIR) -ChildPath $subPath
		if (Test-Path -Path $candidate) { return $candidate }
	}
	return $null
}

function Confirm-Copy($opts, $question) {
	if ($AUTO_COPY_DATA -or $opts.Yes) {
		Write-Label "AUTO_COPY_DATA / yes is set - going ahead without asking."
		return $true
	}
	$answer = Read-Host "$question [y/N]"
	return ($answer -ieq "y" -or $answer -ieq "yes")
}

function Expand-GameData($zipPath, $gameDir) {
	# Extracts the zip's base/assets*.pk3 into <game dir>/base (nothing else)
	Add-Type -AssemblyName System.IO.Compression.FileSystem
	$dataDir = Join-Path -Path $gameDir -ChildPath $GAME_DATA_DIR_NAME
	New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
	$zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
	try {
		foreach ($entry in ($zip.Entries | Where-Object { ($_.FullName -replace '\\', '/') -like $GAME_DATA_ZIP_ENTRY })) {
			$target = Join-Path -Path $dataDir -ChildPath $entry.Name
			if (Test-Path -Path $target -PathType Leaf) { Write-Ok "$($entry.Name) already exists in $dataDir, skipping."; continue }
			Write-Label "Extracting $($entry.FullName) ($([math]::Round($entry.Length / 1MB)) MB)..."
			[System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target)
			Write-Ok "Extracted $($entry.Name) -> $dataDir"
		}
	} finally {
		$zip.Dispose()
	}
}

function Sync-GameData($opts, $game) {
	# Extracts missing base/assets*.pk3 from <drive>:/2024/<the game's zip> (after one
	# confirmation); exits when the game's base/ still holds none
	$dataDir = Join-Path -Path $game.GameDir -ChildPath $GAME_DATA_DIR_NAME
	$paks = Get-GameDataPaks $dataDir
	if ($paks.Count -eq 0) {
		$zipName = $GAME_DATA_ZIPS[$GAME_DIRS[$opts.Game]]
		$zipPath = Find-HddFile $zipName
		if ($zipPath) {
			Write-Warn "No $GAME_DATA_PATTERN in $dataDir."
			if (Confirm-Copy $opts "Extract $GAME_DATA_ZIP_ENTRY from ${zipPath}?") { Expand-GameData $zipPath $game.GameDir }
			else { Write-Warn "Skipped extracting." }
		} else {
			Write-Warn "No mounted drive holds $HDD_DATA_DIR/$zipName."
		}
		$paks = Get-GameDataPaks $dataDir
	}
	if ($paks.Count -eq 0) {
		Write-Err "No $GAME_DATA_PATTERN in $dataDir - copy them from the game's GameData/$GAME_DATA_DIR_NAME (or plug in / map the drive with $HDD_DATA_DIR/)."
		exit 1
	}
	Write-Label "Game data: $dataDir ($($paks -join ', '))"
}

function Get-PlayerModsCommand($opts, $game) {
	# The PowerShell line installing (or removing) the player mods in the game's home base/, else
	# $null (with a warning) when the installer or the players dir is missing
	$installer = Join-Path -Path $REPO_ROOT -ChildPath $PLAYER_MODS_INSTALLER
	$dest = Join-Path -Path $game.HomeDir -ChildPath $GAME_DATA_DIR_NAME
	if (-not (Test-Path -Path $installer -PathType Leaf)) { Write-Warn "No $PLAYER_MODS_INSTALLER in $REPO_ROOT - not touching the player mods."; return $null }
	if ($opts.PlayerMods -eq "remove") { return "& $(Format-ShellArg $installer) -Dest $(Format-ShellArg $dest) -Uninstall" }
	$players = $opts.PlayersDir
	if (-not $players) { $players = Find-HddFile $PLAYER_MODS_SUBPATH }
	if (-not $players) {
		$downloads = Join-Path -Path (Join-Path -Path $HOME -ChildPath "Downloads") -ChildPath $PLAYER_MODS_SUBPATH
		if (Test-Path -Path $downloads -PathType Container) { $players = $downloads }
	}
	if (-not $players -or -not (Test-Path -Path $players -PathType Container)) {
		Write-Warn "No $(if ($players) { $players } else { "<drive>:/$HDD_DATA_DIR/$PLAYER_MODS_SUBPATH or ~/Downloads/$PLAYER_MODS_SUBPATH" }) - not installing the player mods."
		return $null
	}
	return "& $(Format-ShellArg $installer) -Players $(Format-ShellArg $players) -Dest $(Format-ShellArg $dest) -Game $(Format-ShellArg $game.GameDir)"
}

function Sync-PlayerMods($opts, $game) {
	# playermods: installs / updates (or removes) the player mods in <home>/base through the fork's
	# installer; reports what is installed either way (Jedi Academy only)
	if ($PLAYER_MODS_GAMES -notcontains $opts.Game) { return }
	$dest = Join-Path -Path $game.HomeDir -ChildPath $GAME_DATA_DIR_NAME
	$manifest = Join-Path -Path $dest -ChildPath $PLAYER_MODS_MANIFEST
	if ($opts.PlayerMods -eq "remove" -and -not (Test-Path -Path $manifest -PathType Leaf)) {
		Write-Label "No player mods in $dest."
	} elseif ($opts.PlayerMods) {
		$command = Get-PlayerModsCommand $opts $game
		if ($command) {
			if ($opts.PlayerMods -eq "install") { New-Item -ItemType Directory -Force -Path $dest | Out-Null }
			Write-Extra $command
			Invoke-Expression $command
		}
	}
	if (Test-Path -Path $manifest -PathType Leaf) {
		$count = @(Get-Content -Path $manifest | Where-Object { $_ -notmatch '^#' }).Count
		Write-Label "Player mods: $count files in $dest ($PLAYER_MODS_MANIFEST)$(if ($opts.NoScale) { ' - g_modelScale 0' })"
	} elseif ($opts.PlayerMods -eq "install") {
		Write-Warn "Player mods: none in $dest."
	}
}

function Get-LaunchArgs($opts) {
	# The cvars of the options, then the commands, then the raw args
	$launchArgs = @()
	if ($opts.Fresh) { $launchArgs += @("+set", "fs_homepath", $FRESH_HOME_DIR) }
	if ($opts.Mod) { $launchArgs += @("+set", "fs_game", $opts.Mod) }
	if ($opts.Renderer) { $launchArgs += @("+set", "cl_renderer", $opts.Renderer) }
	if ($opts.Windowed) { $launchArgs += $WINDOWED_ARGS }
	if ($opts.Fullscreen) { $launchArgs += $FULLSCREEN_ARGS }
	if ($opts.Size) {
		$width, $height = $opts.Size -split 'x'
		$launchArgs += @("+set", "r_mode", "-1", "+set", "r_customwidth", $width, "+set", "r_customheight", $height)
	}
	if ($opts.NoSound) { $launchArgs += $NO_SOUND_ARGS }
	if ($opts.Log) { $launchArgs += $LOG_ARGS }
	if ($opts.NoBots) { $launchArgs += $NO_BOTS_ARGS }
	if ($opts.NoScale) { $launchArgs += $NO_SCALE_ARGS }

	if ($opts.Connect) {
		if ($opts.Map) { Write-Warn "connect joins a server - ignoring the map." }
		$launchArgs += @("+connect", $opts.Connect)
	} elseif ($opts.Map) {
		$launchArgs += @($GAME_MAP_COMMANDS[$opts.Game], $opts.Map)
		if ($opts.Bots) {
			$launchArgs += @("+wait", $BOT_WAIT_FRAMES)
			foreach ($bot in $BOTS) { $launchArgs += @("+addbot", $bot, $BOT_SKILL) }
		}
	}

	return @($launchArgs + $opts.Extra)
}

function Reset-FreshHome {
	# The `fresh` fs_homepath is emptied first, so no openjk.cfg carries over
	if (Test-Path -Path $FRESH_HOME_DIR) {
		Remove-Item -Path $FRESH_HOME_DIR -Recurse -Force -ErrorAction SilentlyContinue
	}
	Write-Label "Fresh home: $FRESH_HOME_DIR"
}

function Format-ShellArg($arg) {
	# Single-quotes an arg PowerShell would split or expand
	if ($arg -match '^[\w.\-+:\\/=]+$') { return $arg }
	return "'" + ($arg -replace "'", "''") + "'"
}

function Format-ProcessArg($arg) {
	# Double-quotes an arg the game's command line parser would split
	if ($arg -and $arg -notmatch '[\s"]') { return $arg }
	return '"' + ($arg -replace '"', '\"') + '"'
}

function Start-Client($opts, $game, $launchArgs) {
	# Runs the game from its install dir and waits for it (it loads its renderer and game modules
	# and base/ from there); the exes are GUI apps, so & would not wait for them
	$startArgs = @{ FilePath = $game.ExePath; WorkingDirectory = $game.GameDir; Wait = $true; PassThru = $true; NoNewWindow = $true }
	if ($launchArgs.Count -gt 0) { $startArgs.ArgumentList = ($launchArgs | ForEach-Object { Format-ProcessArg $_ }) -join ' ' }
	$process = Start-Process @startArgs
	$exitCode = $process.ExitCode

	if ($exitCode -eq 0) {
		Write-Label "$($game.ExeName) exited (exit code 0)."
		return
	}
	Write-Err "$($game.ExeName) exited with exit code $exitCode."
	Write-Err "Add 'log' for qconsole.log in $(Join-Path -Path $game.HomeDir -ChildPath $(if ($opts.Mod) { $opts.Mod } else { $GAME_DATA_DIR_NAME })) (crashlog-*.txt is written to $($game.HomeDir))."
	exit 1
}

if ($args.Count -eq 0) {
	# A bare call cds into the repo (a script's Set-Location stays in the calling shell) and shows
	# how to run it, running nothing
	if (-not (Test-Path -Path $REPO_ROOT -PathType Container)) {
		Write-Err "OpenJK repo not found: $($REPO_ROOT_CANDIDATES -join ' or ')"
		exit 1
	}
	Set-Location -Path $REPO_ROOT
	Show-Usage
	exit 0
}
Read-Command $args[0]
$runArgs = @($args | Select-Object -Skip 1)
$options = Read-Options $runArgs
if ($options.Help) {
	Show-Help
	exit 0
}

Write-Alt "openjk ($($options.Game): $(Get-GameTitle $options.Game))..."

if (-not (Test-Path -Path $REPO_ROOT -PathType Container)) {
	Write-Err "OpenJK repo not found: $($REPO_ROOT_CANDIDATES -join ' or ')"
	exit 1
}

$game = Resolve-Game $options
$launchArgs = Get-LaunchArgs $options

# A build newer than the install is installed first, unless noinstall (build / install do it anyway)
if (-not ($options.Build -or $options.Install)) {
	$installReason = Get-InstallReason $game
	if ($installReason -and $options.NoInstall) {
		Write-Warn "Not installing the build in $($game.Tree) ($($game.Config)) - noinstall: $installReason."
	} elseif ($installReason) {
		Write-Label "The build in $($game.Tree) ($($game.Config)) is installed first: $installReason."
		$options.Install = $true
	}
}

if ($options.PrintOnly) {
	# The PowerShell lines reproducing this run (the game data check is left out)
	Write-Host
	Write-Extra "# $SCRIPT_INVOCATION $(($args | ForEach-Object { Format-ShellArg ([string]$_) }) -join ' ')"
	foreach ($line in (Get-BuildCommands $options $game)) { Write-Extra $line }
	if ($options.Fresh) { Write-Extra "Remove-Item -Recurse -Force $(Format-ShellArg $FRESH_HOME_DIR) -ErrorAction SilentlyContinue" }
	if ($options.PlayerMods) { $modsCommand = Get-PlayerModsCommand $options $game; if ($modsCommand) { Write-Extra $modsCommand } }
	Write-Extra "Push-Location $(Format-ShellArg $game.GameDir); & .\$($game.ExeName)$(if ($launchArgs.Count -gt 0) { ' ' + (($launchArgs | ForEach-Object { Format-ShellArg $_ }) -join ' ') }); Pop-Location"
	exit 0
}

if ($options.Build -or $options.Install) {
	Invoke-BuildAndInstall $options $game
	$game = Resolve-Game $options
}

if (-not (Test-Path -Path $game.ExePath -PathType Leaf)) {
	if (Test-Path -Path $game.TreeExe -PathType Leaf) {
		Write-Err "$($game.ExePath) is not installed - drop 'noinstall' (or run cmake --install $($game.Tree) --config $($game.Config) --prefix $($game.Prefix))."
	} else {
		Write-Err "No $($game.ExePath) and no $($game.TreeExe) - add 'build' (builds and installs $($game.Tree))."
	}
	exit 1
}

Write-Label "Using: $($game.ExePath)"
Write-Label "  installed $((Get-Item -Path $game.ExePath).LastWriteTime.ToString($BUILD_TIME_FORMAT)) from $($game.Tree) ($($game.Config))"
Sync-GameData $options $game
if ($options.Fresh) { Reset-FreshHome }
Sync-PlayerMods $options $game
Write-Label "Home (fs_homepath): $($game.HomeDir)$(if ($game.Portable -and -not $options.Fresh) { ' (portable build: the game dir)' })"

Write-Host

Write-Extra "Push-Location $($game.GameDir); & .\$($game.ExeName)$(if ($launchArgs.Count -gt 0) { ' ' + ($launchArgs -join ' ') }); Pop-Location"
Start-Client $options $game $launchArgs
