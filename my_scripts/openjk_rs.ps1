# openjk_rs.ps1 - starts openjk-rs (the Rust port of OpenJK: Jedi Academy multiplayer / single
# player, Jedi Outcast single player, the dedicated server) from its cargo dist dir
# (target/dist/release), the same way openjk.ps1 starts the C build from its install. Checks that
# the game data is in place (links it in from the C install after asking) and that the port is
# built and not older than its sources (builds it after asking). The Windows twin of openjk_rs.sh:
# the same args and logic.
#
# Usage examples (nothing runs without `run` as the first arg; the args after it in any order,
# case insensitive; `.openjk_rs help` lists them all):
# cd into the repo and print how to run it, through this script and by hand (runs nothing):
# .openjk_rs
#
# Jedi Academy multiplayer (the default), single player, Jedi Outcast:
# .openjk_rs run
# .openjk_rs run sp
# .openjk_rs run jo
#
# the JA+ mod, on the rend2 renderer, windowed at 1600x900:
# .openjk_rs run japp rend2 win size=1600x900
#
# a multiplayer map with bots, on a fresh config, writing qconsole.log:
# .openjk_rs run map=mp/ffa3 bots fresh log
#
# a single player level with cheats (devmap), rebuilt first:
# .openjk_rs run sp dev=t1_sour build
#
# a dedicated server, raw game args after the options (from the first + arg on):
# .openjk_rs run ded map=mp/duel1 +set g_gametype 3
#
# with the C build's home (its configs, saves and mod dirs) instead of the port's own:
# .openjk_rs run sharedhome
#
# with the Jedi Academy player model mods installed into the port's home first (after asking;
# the C fork's tools/player_mods/install_player_mods.ps1, its mod list), and without:
# .openjk_rs run playermods
# .openjk_rs run sp playermods dev=t1_surprise
# .openjk_rs run playermods=remove
#
# print the PowerShell lines for this run instead of running them:
# .openjk_rs run jo dev print

function Write-Label($text) { Write-Host "$text" -ForegroundColor DarkGray }
function Write-Alt  ($text) { Write-Host "$text" -ForegroundColor Magenta  }
function Write-Extra($text) { Write-Host "$text" -ForegroundColor Blue     }
function Write-Warn ($text) { Write-Host "$text" -ForegroundColor DarkYellow }
function Write-Ok   ($text) { Write-Host "$text" -ForegroundColor Green    }
function Write-Err  ($text) { Write-Host "$text" -ForegroundColor Red      }

$CODE_ROOT = $(if ($env:code_root_dir) { $env:code_root_dir } else { $HOME })

# When true, a missing or out-of-date build is built without asking first
$AUTO_BUILD = $false
# When true, missing pk3 files / runtime dlls (and a mod's files) are linked in without asking first
$AUTO_COPY_DATA = $false
# When true, a file on the same volume is hard-linked; otherwise (or when that fails) it is
# symlinked (needs Developer Mode or admin) - the assets are ~1.5 GB, so nothing is copied
$LINK_SAME_VOLUME = $true

# The Rust port; `cargo xtask dist --release` builds the workspace and lays the binaries out as
# the C install does: <dist>/JediAcademy/{openjk,openjk_sp,openjkded}.<arch>.exe, the renderers,
# OpenJK/ and base/ with the modules; <dist>/JediOutcast/openjo_sp.<arch>.exe, ...
$REPO_ROOT = Join-Path -Path $CODE_ROOT -ChildPath "Code2/Rust/openjk-rs"
$DEFAULT_DIST_SUBPATH = "target/dist/release"
$BUILD_COMMAND = "cargo"
$RELEASE_BUILD_ARGS = @("xtask", "dist", "--release")
$DEBUG_BUILD_ARGS = @("xtask", "dist")
$DEBUG_DIST_NAME = "debug"
# The sources whose change makes a build out of date (target/ and .git/ are skipped); a build's
# time is its newest exe / dll (the dist copy keeps cargo's file times on Windows)
$SOURCE_NAME_PATTERNS = @("*.rs", "Cargo.toml", "Cargo.lock")
$SKIPPED_SOURCE_DIRS = @("target", ".git")
$BUILT_FILE_PATTERNS = @("*.exe", "*.dll")
$BUILD_TIME_FORMAT = "yyyy-MM-dd HH:mm:ss"

$ARCH_NAMES = @{ "AMD64" = "x86_64"; "x86" = "x86"; "ARM64" = "arm64" }
$ARCH = $ARCH_NAMES[$env:PROCESSOR_ARCHITECTURE]
if (-not $ARCH) { $ARCH = "x86_64" }

# The games: <dist>/<dir>/<exe>.<arch>.exe, with the game data in <dir>/base/assets*.pk3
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
# The libraries each game needs next to its exe (relative to <dist>/<dir>; ARCH is filled in)
$GAME_LIBRARIES = @{
	"mp" = @("rd-vanilla_ARCH.dll", "base/cgameARCH.dll", "base/uiARCH.dll", "base/jampgameARCH.dll")
	"sp" = @("rdsp-vanilla_ARCH.dll", "OpenJK/jagameARCH.dll")
	"jo" = @("rdjosp-vanilla_ARCH.dll", "OpenJK/jospgameARCH.dll")
	"ded" = @("base/jampgameARCH.dll")
}
# The third-party dlls the client exes load from their dir (the dist copies them; a dist from
# before that gets them linked in from the C install, after asking)
$RUNTIME_DLLS = @{ "mp" = @("SDL2.dll"); "sp" = @("SDL2.dll"); "jo" = @("SDL2.dll"); "ded" = @() }
# dev / bots load this map; the server starts it with map (no cheats), the others with devmap
$GAME_DEV_MAPS = @{ "mp" = "mp/ffa1"; "sp" = "yavin1"; "jo" = "kejim_post"; "ded" = "mp/ffa1" }
$GAME_MAP_COMMANDS = @{ "mp" = "+devmap"; "sp" = "+devmap"; "jo" = "+devmap"; "ded" = "+map" }
$MP_GAMES = @("mp", "ded")
$GAME_DATA_DIR_NAME = "base"
$GAME_DATA_PATTERN = "assets*.pk3"
$PK3_PATTERN = "*.pk3"
$REQUIRED_PK3S = @{ $JA_DIR = @("assets0.pk3", "assets1.pk3", "assets2.pk3", "assets3.pk3"); $JO_DIR = @("assets0.pk3", "assets1.pk3", "assets2.pk3") }

# Where the game data is linked from: the C build's install (openjk.ps1's), i.e. the
# CMAKE_INSTALL_PREFIX of each C build tree (%LOCALAPPDATA%\openjk when that is under Program
# Files, as openjk.ps1 installs there), then that default prefix; then other dist dirs here
$C_REPO_ROOT_CANDIDATES = @((Join-Path -Path $CODE_ROOT -ChildPath "Code/c++/OpenJK"), (Join-Path -Path $CODE_ROOT -ChildPath "Code2/C++/OpenJK"))
$C_BUILD_DIR_PATTERN = "build*"
$CMAKE_CACHE_NAME = "CMakeCache.txt"
$INSTALL_PREFIX_VAR = "CMAKE_INSTALL_PREFIX"
$PORTABLE_VAR = "BuildPortableVersion"
$C_DEFAULT_INSTALL_PREFIX = Join-Path -Path $env:LOCALAPPDATA -ChildPath "openjk"
$UNWRITABLE_PREFIX_ROOTS = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }

# fs_homepath (configs, saves, mod dirs, qconsole.log). The engine's default is
# Documents\My Games\OpenJK (OpenJO for Jedi Outcast) - the C build's home unless that build is
# portable (BuildPortableVersion, the game's dir is its home). The port runs with its own
# <name>-rs home instead, so it never rewrites the C build's configs or saves; `sharedhome` uses
# the C build's
$DATA_HOME = Join-Path -Path ([Environment]::GetFolderPath("MyDocuments")) -ChildPath "My Games"
$GAME_HOME_NAMES = @{ "mp" = "OpenJK"; "sp" = "OpenJK"; "jo" = "OpenJO"; "ded" = "OpenJK" }
$RS_HOME_SUFFIX = "-rs"
$FRESH_HOME_DIR = Join-Path -Path $env:TEMP -ChildPath "openjk-rs-fresh"

# Launch options (Show-Help)
$ALIAS_NAME = ".openjk_rs"
$RUN_COMMAND = "run"
$HELP_TOKENS = @("help", "h")
$PRINT_TOKENS = @("print", "onlyprint", "showcmd")
$SHARED_HOME_TOKENS = @("sharedhome", "sharehome", "chome")
$OPTION_VALUE_SEPARATOR = "="
$PASSTHROUGH_PREFIX = "+"
# cl_renderer is archived in the config, so vanilla is needed to leave rend2 again (mp only)
$RENDERERS = [ordered]@{ "rend2" = "rd-rend2"; "vanilla" = "rd-vanilla" }
$JAPLUS_MOD = "japlus"
$JAPLUS_TOKENS = @("japp", "japlus")
# The player model mods (Jedi Academy only): the C fork's tools/player_mods/install_player_mods.ps1
# (its mod list, override pk3 and modelscale.cfg) with -Dest <home>/base, as openjk-rs's
# install_player_mods.sh runs the C fork's .sh; the manifest it writes there tells what is installed
$PLAYER_MODS_INSTALLER = "tools/player_mods/install_player_mods.ps1"
$PLAYER_MODS_MANIFEST = "player_mods_manifest.txt"
$PLAYER_MODS_TOKENS = @("playermods", "pmods", "mods")
$PLAYER_MODS_GAMES = @("mp", "sp", "ded")
# The players dir: <any drive>/2024/<subpath> (the HDD's drive letter may change; openjk.ps1's
# mods), else ~/Downloads/<subpath>
$HDD_DATA_DIR = "2024"
$PLAYERS_SUBPATH = "star_wars_ja_mods/players"
# When true, playermods installs / updates the mods without asking first
$AUTO_INSTALL_PLAYER_MODS = $false
# A mod dir found only in the C build's home: these files of it are linked into the port's home
# (its configs, bans and logs stay where they are)
$MOD_LINK_PATTERNS = @("*.dll", "*.pk3")
$BOTS = @("Tavion", "Desann", "Alora")
$BOT_SKILL = "3"
$BOT_WAIT_FRAMES = "200"
$WINDOWED_ARGS = @("+set", "r_fullscreen", "0")
$FULLSCREEN_ARGS = @("+set", "r_fullscreen", "1")
$LOG_ARGS = @("+set", "logfile", "2")
$NO_BOTS_ARGS = @("+set", "bot_enable", "0")
$NO_SOUND_ARGS = @("+set", "s_initsound", "0")
# Exit code of a process Windows could not start (STATUS_DLL_NOT_FOUND: a dll is missing)
$EXIT_DLL_NOT_FOUND = -1073741515

function Show-Help {
	Write-Alt "openjk_rs - build (when missing or out of date, after asking) and start openjk-rs from $REPO_ROOT/$DEFAULT_DIST_SUBPATH"
	Write-Host @"

Usage: $ALIAS_NAME $RUN_COMMAND [options] [+game args...]
Nothing runs without $RUN_COMMAND as the first arg; a bare $ALIAS_NAME cds into the repo and prints how to run it.
Options are case insensitive, in any order, with or without leading dashes.

Game (default $DEFAULT_GAME):
"@
	foreach ($name in $GAME_NAMES) {
		Write-Host ("  {0,-6} {1,-34} {2}" -f $name, "$($GAME_DIRS[$name])/$(Get-ExeName $name)", $GAME_INFO[$name])
	}
	Write-Host @"

Build (a missing build, or one older than the sources, is offered for building before the run):
  tree=<dir>             this dist dir instead of $DEFAULT_DIST_SUBPATH (relative to the repo, or absolute;
                         target/dist/$DEBUG_DIST_NAME builds without --release)
  build                  $BUILD_COMMAND $($RELEASE_BUILD_ARGS -join ' ') first, without asking (builds the workspace and lays out the dist dir)
  install                the same: the dist step is the port's install

Renderer / mods:
  $($RENDERERS.Keys -join ' | ')         cl_renderer $($RENDERERS.Values -join ' / ') (mp only; it is remembered in the config)
  mod=<name>             fs_game <name> (a mod dir in the game's dir or the home; one only in the C build's home
                         gets its $($MOD_LINK_PATTERNS -join ' / ') files linked in, after asking)
  $($JAPLUS_TOKENS -join ' | ')         mod=$JAPLUS_MOD (JA+)

Player mods (Jedi Academy: $($PLAYER_MODS_GAMES -join ', '); the C fork's $PLAYER_MODS_INSTALLER):
  $($PLAYER_MODS_TOKENS -join ' | ')  install / update the player model mods into <home>/$GAME_DATA_DIR_NAME first (after asking;
                         unchanged files are kept) - the C fork's mod list, override pk3 and modelscale.cfg
  playermods=remove      remove what the installer put into <home>/$GAME_DATA_DIR_NAME first (its manifest)
  playermods=<dir>       install from this players dir (default <drive>:/$HDD_DATA_DIR/$PLAYERS_SUBPATH, else ~/Downloads/$PLAYERS_SUBPATH)
  noscale                g_modelScale 0: the mods keep their own size (no modelscale.cfg / /modelscale)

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

Home (fs_homepath; default: the port's own $DATA_HOME\<OpenJK or OpenJO>$RS_HOME_SUFFIX):
  $($SHARED_HOME_TOKENS -join ' | ')  the C build's home ($DATA_HOME\OpenJK, OpenJO for jo; the C install's game dir
                         for a portable C build) - its configs, saves and mods
  home=<dir>             this dir
  fresh                  empty fs_homepath at $FRESH_HOME_DIR (cleared each run)
  log                    logfile 2 (qconsole.log in <home>/<mod or base>)

Other:
  +...                   this arg and all after it go to the game as they are
  $($PRINT_TOKENS -join ' | ')  print the PowerShell lines for this run instead of running them
  $($HELP_TOKENS -join ' | ') (also -help, --help)  this help

The game data must be in <dist>/<dir>/$GAME_DATA_DIR_NAME/$GAME_DATA_PATTERN; missing pk3 files are linked in (after asking)
from the C build's install ($C_DEFAULT_INSTALL_PREFIX\<dir>\$GAME_DATA_DIR_NAME, or its build tree's $INSTALL_PREFIX_VAR).

Examples:
  $ALIAS_NAME $RUN_COMMAND japp rend2 win
  $ALIAS_NAME $RUN_COMMAND map=mp/ffa3 bots fresh log
  $ALIAS_NAME $RUN_COMMAND sp dev=t1_sour build
  $ALIAS_NAME $RUN_COMMAND ded map=mp/duel1 +set g_gametype 3

"@
	Show-ManualRun
}

function Show-Usage {
	# A bare call: how to run openjk-rs, through this script and by hand
	Write-Alt "openjk-rs - $REPO_ROOT"
	Write-Label "Run it through this script (the options after $RUN_COMMAND; '$ALIAS_NAME help' lists them):"
	Write-Extra "$ALIAS_NAME $RUN_COMMAND [$($GAME_NAMES -join ' | ')]"
	Show-ManualRun
}

function Show-ManualRun {
	# Prints how to build and start each game by hand, without this script (the data check left out)
	$distDir = Join-Path -Path $REPO_ROOT -ChildPath $DEFAULT_DIST_SUBPATH
	Write-Label "Or by hand - build (from $REPO_ROOT; into $DEFAULT_DIST_SUBPATH):"
	Write-Extra "$BUILD_COMMAND $($RELEASE_BUILD_ARGS -join ' ')"
	$found = $false
	foreach ($name in $GAME_NAMES) {
		$gameDir = Join-Path -Path $distDir -ChildPath $GAME_DIRS[$name]
		$exeName = Get-ExeName $name
		if (-not (Test-Path -Path (Join-Path -Path $gameDir -ChildPath $exeName) -PathType Leaf)) { continue }
		if (-not $found) { Write-Label "and run a game from its dir (its own home, as this script does):"; $found = $true }
		$homeDir = Join-Path -Path $DATA_HOME -ChildPath "$($GAME_HOME_NAMES[$name])$RS_HOME_SUFFIX"
		Write-Extra "Push-Location $(Format-ShellArg $gameDir); & .\$exeName +set fs_homepath $(Format-ShellArg $homeDir); Pop-Location   # ${name}: $(Get-GameTitle $name)"
	}
	if (-not $found) { Write-Warn "Nothing is built in $distDir yet." }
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
		Help = $false; PrintOnly = $false; Game = $DEFAULT_GAME; Tree = $null; Build = $false
		Renderer = $null; Mod = $null; Windowed = $false; Fullscreen = $false
		Size = $null; NoSound = $false; Dev = $false; Map = $null; Bots = $false; NoBots = $false; Connect = $null
		Fresh = $false; SharedHome = $false; Home = $null; Log = $false; Extra = @()
		PlayerMods = $null; PlayersDir = $null; NoScale = $false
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
		elseif ($name -eq "build" -or $name -eq "install") { $opts.Build = $true }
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
		elseif ($SHARED_HOME_TOKENS -contains $name) { $opts.SharedHome = $true }
		elseif ($name -eq "home" -and $value) { $opts.Home = $value }
		elseif ($name -eq "log") { $opts.Log = $true }
		elseif ($PLAYER_MODS_TOKENS -contains $name) {
			if (-not $value) { $opts.PlayerMods = "install" }
			elseif ($value -ieq "remove" -or $value -ieq "uninstall") { $opts.PlayerMods = "remove" }
			else { $opts.PlayerMods = "install"; $opts.PlayersDir = $value }
		}
		elseif ($name -eq "noscale") { $opts.NoScale = $true }
		else {
			Write-Err "Unknown arg: $raw (tree= / mod= / size=<W>x<H> / map= / connect= / home= need a value) - see '$ALIAS_NAME help'."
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
	if ($opts.Game -eq "ded" -and $opts.Renderer) {
		Write-Warn "The dedicated server has no renderer - ignoring $($opts.Renderer)."
		$opts.Renderer = $null
	}
	$homes = @()
	if ($opts.Fresh) { $homes += "fresh" }
	if ($opts.SharedHome) { $homes += "sharedhome" }
	if ($opts.Home) { $homes += "home=$($opts.Home)" }
	if ($homes.Count -gt 1) { Write-Warn "$($homes -join ', ') given - using $($homes[0])." }
	return $opts
}

function Get-GameTitle($game) {
	# The game's description without its aliases
	return ($GAME_INFO[$game] -split ' \(')[0]
}

function Get-ExeName($game) {
	return "$($GAME_EXES[$game]).$ARCH.exe"
}

function Get-FullPath($path) {
	# The absolute path (relative ones against the current dir), without a trailing separator
	return [System.IO.Path]::GetFullPath($(if ([System.IO.Path]::IsPathRooted($path)) { $path } else { Join-Path -Path (Get-Location).Path -ChildPath $path })).TrimEnd('\', '/')
}

function Get-CacheValue($tree, $var) {
	# The tree's cached <var>:<TYPE>=<value>, else $null
	$cache = Join-Path -Path $tree -ChildPath $CMAKE_CACHE_NAME
	if (-not (Test-Path -Path $cache -PathType Leaf)) { return $null }
	$line = Select-String -Path $cache -Pattern "^${var}:[A-Z]*=(.*)$" | Select-Object -First 1
	if ($line) { return $line.Matches[0].Groups[1].Value }
	return $null
}

function Find-CBuildTrees {
	# The C build trees (build*/ dirs holding a CMake cache), newest cache first
	$trees = @()
	foreach ($repo in $C_REPO_ROOT_CANDIDATES) {
		$trees += @(Get-ChildItem -Path $repo -Directory -Filter $C_BUILD_DIR_PATTERN -ErrorAction SilentlyContinue |
			Where-Object { Test-Path -Path (Join-Path -Path $_.FullName -ChildPath $CMAKE_CACHE_NAME) -PathType Leaf })
	}
	return @($trees | Sort-Object { (Get-Item -Path (Join-Path -Path $_.FullName -ChildPath $CMAKE_CACHE_NAME)).LastWriteTime } -Descending |
		ForEach-Object { $_.FullName })
}

function Get-CInstallPrefix($tree) {
	# The tree's cached CMAKE_INSTALL_PREFIX, else (or when under Program Files) the default, as openjk.ps1
	$prefix = $(if ($tree) { Get-CacheValue $tree $INSTALL_PREFIX_VAR })
	if (-not $prefix) { return $C_DEFAULT_INSTALL_PREFIX }
	$prefix = [System.IO.Path]::GetFullPath($prefix)
	foreach ($root in $UNWRITABLE_PREFIX_ROOTS) {
		if ($prefix.StartsWith($root.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $C_DEFAULT_INSTALL_PREFIX }
	}
	return $prefix
}

function Find-CInstallPrefixes {
	# The C build trees' install prefixes (newest cache first), then the default prefix, each once
	$prefixes = @(Find-CBuildTrees | ForEach-Object { Get-CInstallPrefix $_ }) + @($C_DEFAULT_INSTALL_PREFIX)
	return @($prefixes | Select-Object -Unique)
}

function Get-CHomeDir($game) {
	# The C build's home: the newest C tree's install game dir when that build is portable,
	# else the engine's default Documents\My Games\<OpenJK or OpenJO>
	$tree = @(Find-CBuildTrees)[0]
	if ($tree -and ((Get-CacheValue $tree $PORTABLE_VAR) -match '^(ON|1|TRUE|YES)$')) {
		return Join-Path -Path (Get-CInstallPrefix $tree) -ChildPath $GAME_DIRS[$game]
	}
	return Join-Path -Path $DATA_HOME -ChildPath $GAME_HOME_NAMES[$game]
}

function Resolve-Game($opts) {
	# The dist dir, its build args (and whether this script builds it), the game's dir and exe,
	# the home (fs_homepath), the C build's home and the required libraries
	$distDir = $(if (-not $opts.Tree) { Join-Path -Path $REPO_ROOT -ChildPath $DEFAULT_DIST_SUBPATH }
		elseif ([System.IO.Path]::IsPathRooted($opts.Tree)) { $opts.Tree }
		else { Join-Path -Path $REPO_ROOT -ChildPath $opts.Tree })
	$distDir = Get-FullPath $distDir
	$buildArgs = $(if ((Split-Path -Path $distDir -Leaf) -eq $DEBUG_DIST_NAME) { $DEBUG_BUILD_ARGS } else { $RELEASE_BUILD_ARGS })
	# Only <cargo target dir>/dist/<profile> is what the build writes; another tree= (a copy of
	# a dist dir) is run as it is, without building or the out-of-date check
	$cargoDist = Get-FullPath (Join-Path -Path $(if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path -Path $REPO_ROOT -ChildPath "target" }) -ChildPath "dist")
	$buildable = ($distDir -ieq (Join-Path -Path $cargoDist -ChildPath "release")) -or ($distDir -ieq (Join-Path -Path $cargoDist -ChildPath $DEBUG_DIST_NAME))
	$gameDir = Join-Path -Path $distDir -ChildPath $GAME_DIRS[$opts.Game]
	$exeName = Get-ExeName $opts.Game

	$cHomeDir = Get-CHomeDir $opts.Game
	$homeDir = $(if ($opts.Fresh) { $FRESH_HOME_DIR }
		elseif ($opts.SharedHome) { $cHomeDir }
		elseif ($opts.Home) { Get-FullPath $opts.Home }
		else { Join-Path -Path $DATA_HOME -ChildPath "$($GAME_HOME_NAMES[$opts.Game])$RS_HOME_SUFFIX" })

	$libraries = @($GAME_LIBRARIES[$opts.Game] | ForEach-Object { $_ -replace 'ARCH', $ARCH })
	if ($opts.Renderer -and $opts.Renderer -ne "rd-vanilla") { $libraries += "$($opts.Renderer)_$ARCH.dll" }
	return @{
		DistDir = $distDir; BuildArgs = $buildArgs; Buildable = $buildable; CargoDist = $cargoDist
		GameDir = $gameDir; ExeName = $exeName; ExePath = Join-Path -Path $gameDir -ChildPath $exeName
		HomeDir = $homeDir; CHomeDir = $cHomeDir; Libraries = $libraries
	}
}

function Get-MissingFiles($dir, $names) {
	# The names not found in dir
	return @($names | Where-Object { $_ -and -not (Test-Path -LiteralPath (Join-Path -Path $dir -ChildPath $_)) })
}

function Confirm-YesNo($auto, $question) {
	# True on y / yes (or when auto is true); no when stdin is not a console
	if ($auto) {
		Write-Label "$question - yes (set in the script)."
		return $true
	}
	if ([Console]::IsInputRedirected) {
		Write-Warn "$question - no (not a terminal)."
		return $false
	}
	$answer = Read-Host "$question [y/N]"
	return ($answer -ieq "y" -or $answer -ieq "yes")
}

function Get-BuildTime($game) {
	# The newest exe / dll in the dist dir (the dist copies keep cargo's file times on Windows,
	# so the game's own exe can be older than a build that only relinked another target)
	$newest = Get-ChildItem -Path $game.DistDir -Recurse -File -Include $BUILT_FILE_PATTERNS -ErrorAction SilentlyContinue |
		Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
	if ($newest) { return $newest.LastWriteTimeUtc }
	return (Get-Item -LiteralPath $game.ExePath).LastWriteTimeUtc
}

function Find-NewerSource($referenceTime) {
	# The first source file newer than the reference time (empty when the build is current)
	$skipped = @($SKIPPED_SOURCE_DIRS | ForEach-Object { Join-Path -Path $REPO_ROOT -ChildPath $_ })
	$dirs = [System.Collections.Generic.Stack[string]]::new()
	$dirs.Push($REPO_ROOT)
	while ($dirs.Count -gt 0) {
		$dir = $dirs.Pop()
		foreach ($file in [System.IO.Directory]::EnumerateFiles($dir)) {
			$name = [System.IO.Path]::GetFileName($file)
			if (-not ($SOURCE_NAME_PATTERNS | Where-Object { $name -like $_ })) { continue }
			if ([System.IO.File]::GetLastWriteTimeUtc($file) -gt $referenceTime) { return $file }
		}
		foreach ($sub in [System.IO.Directory]::EnumerateDirectories($dir)) {
			if ($skipped -notcontains $sub) { $dirs.Push($sub) }
		}
	}
	return $null
}

function Invoke-Build($game) {
	if (-not (Get-Command -Name $BUILD_COMMAND -ErrorAction SilentlyContinue)) {
		Write-Err "$BUILD_COMMAND not found on PATH - install the Rust toolchain (rustup) first."
		exit 1
	}
	Write-Extra "Push-Location $REPO_ROOT; $BUILD_COMMAND $($game.BuildArgs -join ' '); Pop-Location"
	Push-Location -Path $REPO_ROOT
	try {
		& $BUILD_COMMAND @($game.BuildArgs)
		$exitCode = $LASTEXITCODE
	} finally {
		Pop-Location
	}
	if ($exitCode -ne 0) {
		Write-Err "Build failed (exit code $exitCode)."
		exit 1
	}
	Write-Ok "Build done."
}

function Test-Build($opts, $game) {
	# Builds when asked (build), or after asking when the exe / a library is missing or the
	# sources are newer than the build; exits when a missing build is not built
	if (-not (Test-Path -Path $REPO_ROOT -PathType Container)) {
		Write-Err "openjk-rs repo not found: $REPO_ROOT"
		exit 1
	}
	$needed = @($game.ExeName) + $game.Libraries

	if (-not $game.Buildable) {
		if ($opts.Build) { Write-Warn "build writes $($game.CargoDist), not $($game.DistDir) - ignoring it." }
		$missing = Get-MissingFiles $game.GameDir $needed
		if ($missing.Count -gt 0) {
			Write-Err "$($missing -join ', ') missing from $($game.GameDir) (tree=$($opts.Tree) is not built by this script)."
			exit 1
		}
	} elseif ($opts.Build) {
		Invoke-Build $game
	} else {
		$missing = Get-MissingFiles $game.GameDir $needed
		if ($missing.Count -gt 0) {
			Write-Warn "Not built: $($missing -join ', ') missing from $($game.GameDir)."
			if (Confirm-YesNo $AUTO_BUILD "Build it now ($BUILD_COMMAND $($game.BuildArgs -join ' '))?") {
				Invoke-Build $game
			} else {
				Write-Err "Nothing to run - build it with '$ALIAS_NAME $RUN_COMMAND build' or $BUILD_COMMAND $($game.BuildArgs -join ' ') in $REPO_ROOT."
				exit 1
			}
		} else {
			$buildTime = Get-BuildTime $game
			$newer = Find-NewerSource $buildTime
			if ($newer) {
				Write-Warn "The build is older than the sources (e.g. $($newer.Substring($REPO_ROOT.Length).TrimStart('\', '/')) changed since $($buildTime.ToLocalTime().ToString($BUILD_TIME_FORMAT)))."
				if (Confirm-YesNo $AUTO_BUILD "Rebuild it now ($BUILD_COMMAND $($game.BuildArgs -join ' '))?") {
					Invoke-Build $game
				} else {
					Write-Label "Running the existing build."
				}
			}
		}
	}

	$missing = Get-MissingFiles $game.GameDir $needed
	if ($missing.Count -gt 0) {
		Write-Err "The build finished but $($missing -join ', ') is still missing from $($game.GameDir)."
		exit 1
	}
	$commit = (& git -C $REPO_ROOT log -1 --format='%h %s' 2>$null)
	if ($commit -and $commit.Length -gt 80) { $commit = $commit.Substring(0, 80) }
	Write-Label "Using: $($game.ExePath)"
	Write-Label "  built $((Get-BuildTime $game).ToLocalTime().ToString($BUILD_TIME_FORMAT)) ($commit)"
}

function Find-SourceDir($opts, $targetDir, $subDir, $required) {
	# The first <C install prefix>/<game dir>/<subDir> (the C installs, then the other dist dirs
	# here) that holds every required file, else $null
	$candidates = @(Find-CInstallPrefixes | ForEach-Object { Join-Path -Path (Join-Path -Path $_ -ChildPath $GAME_DIRS[$opts.Game]) -ChildPath $subDir })
	$candidates += @(Get-ChildItem -Path (Join-Path -Path $REPO_ROOT -ChildPath "target/dist") -Directory -ErrorAction SilentlyContinue |
		ForEach-Object { Join-Path -Path (Join-Path -Path $_.FullName -ChildPath $GAME_DIRS[$opts.Game]) -ChildPath $subDir })
	$targetFull = Get-FullPath $targetDir
	$seen = @{}
	foreach ($candidate in $candidates) {
		if (-not (Test-Path -Path $candidate -PathType Container)) { continue }
		$candidate = Get-FullPath $candidate
		if ($candidate -ieq $targetFull -or $seen.ContainsKey($candidate.ToLowerInvariant())) { continue }
		$seen[$candidate.ToLowerInvariant()] = $true
		$missing = Get-MissingFiles $candidate $required
		if ($missing.Count -eq 0) {
			Write-Ok "Found: $candidate"
			return $candidate
		}
		Write-Warn "$candidate is missing $($missing -join ', ') - skipping it."
	}
	return $null
}

function New-FileLink($source, $destDir) {
	# Hard-links the file when source and destination share a volume (and LINK_SAME_VOLUME is
	# set), symlinks it otherwise or when that fails; an existing destination is replaced
	$dest = Join-Path -Path $destDir -ChildPath (Split-Path -Path $source -Leaf)
	if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force }
	if ($LINK_SAME_VOLUME -and ([System.IO.Path]::GetPathRoot((Get-FullPath $source)) -ieq [System.IO.Path]::GetPathRoot((Get-FullPath $destDir)))) {
		try {
			New-Item -ItemType HardLink -Path $dest -Target $source -ErrorAction Stop | Out-Null
			Write-Ok "Linked $source -> $dest"
			return
		} catch { }
	}
	try {
		New-Item -ItemType SymbolicLink -Path $dest -Target $source -ErrorAction Stop | Out-Null
		Write-Ok "Symlinked $source -> $dest"
	} catch {
		Write-Err "Could not link $source -> $destDir (a symlink needs Developer Mode or admin; copy it by hand)."
	}
}

function Sync-GameData($opts, $game) {
	# Links the source's missing pk3 files into <game dir>/base (after asking), then checks the
	# required ones; exits when one is still missing
	$dataDir = Join-Path -Path $game.GameDir -ChildPath $GAME_DATA_DIR_NAME
	$required = $REQUIRED_PK3S[$GAME_DIRS[$opts.Game]]
	$sourceDir = $null

	$missingRequired = Get-MissingFiles $dataDir $required
	if ($missingRequired.Count -gt 0) {
		Write-Warn "Game data missing from ${dataDir}: $($missingRequired -join ', ')"
		$sourceDir = Find-SourceDir $opts $dataDir $GAME_DATA_DIR_NAME $required
	}

	if ($sourceDir) {
		# A portable C build's base/ is its home too: the player mods its installer put there
		# (its manifest) are left out - playermods installs them into the port's home
		$sourceManifest = Join-Path -Path $sourceDir -ChildPath $PLAYER_MODS_MANIFEST
		$modFiles = @(if (Test-Path -Path $sourceManifest -PathType Leaf) {
			Get-Content -Path $sourceManifest | Where-Object { $_ -notmatch '^#' } | ForEach-Object { ($_ -split "`t")[1] }
		})
		$sourceNames = @(Get-ChildItem -Path $sourceDir -File -Filter $PK3_PATTERN -ErrorAction SilentlyContinue | Sort-Object Name |
			ForEach-Object { $_.Name } | Where-Object { $modFiles -notcontains $_ })
		$toLink = Get-MissingFiles $dataDir $sourceNames
		if ($toLink.Count -gt 0) {
			if (Confirm-YesNo $AUTO_COPY_DATA "Link $($toLink -join ', ') from $sourceDir into ${dataDir}?") {
				New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
				foreach ($name in $toLink) { New-FileLink (Join-Path -Path $sourceDir -ChildPath $name) $dataDir }
			} else {
				Write-Warn "Skipped linking."
			}
		}
	} elseif ($missingRequired.Count -gt 0) {
		$searched = @(Find-CInstallPrefixes | ForEach-Object { Join-Path -Path (Join-Path -Path $_ -ChildPath $GAME_DIRS[$opts.Game]) -ChildPath $GAME_DATA_DIR_NAME })
		Write-Warn "No C install ($($searched -join ', ')) holds $($required -join ', ')."
	}

	$stillMissing = Get-MissingFiles $dataDir $required
	if ($stillMissing.Count -gt 0) {
		Write-Err "Required game data missing from ${dataDir}: $($stillMissing -join ', ')"
		Write-Err "Install the C build with its data ('.openjk run yes'), or link / copy the game's GameData/$GAME_DATA_DIR_NAME/$GAME_DATA_PATTERN in by hand."
		exit 1
	}
	$paks = @(Get-ChildItem -Path $dataDir -File -Filter $GAME_DATA_PATTERN -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
	Write-Label "Game data: $dataDir ($($paks -join ', '))"
}

function Sync-RuntimeDlls($opts, $game) {
	# The third-party dlls the exe loads from its dir (SDL2.dll): the dist copies them; when one
	# is missing (an older dist) it is linked in from the C install, after asking
	$missing = Get-MissingFiles $game.GameDir $RUNTIME_DLLS[$opts.Game]
	if ($missing.Count -eq 0) { return }
	Write-Warn "Missing from $($game.GameDir): $($missing -join ', ') - rebuild ('build') to have the dist copy it."
	$sourceDir = Find-SourceDir $opts $game.GameDir "." $missing
	if ($sourceDir -and (Confirm-YesNo $AUTO_COPY_DATA "Link $($missing -join ', ') from $sourceDir into $($game.GameDir)?")) {
		foreach ($name in $missing) { New-FileLink (Join-Path -Path $sourceDir -ChildPath $name) $game.GameDir }
	}
	$missing = Get-MissingFiles $game.GameDir $RUNTIME_DLLS[$opts.Game]
	if ($missing.Count -gt 0) {
		Write-Err "$($missing -join ', ') still missing from $($game.GameDir) - $($game.ExeName) will not start."
		exit 1
	}
}

function Find-PlayerModsInstaller {
	# The C fork's player mods installer, else $null
	foreach ($repo in $C_REPO_ROOT_CANDIDATES) {
		$installer = Join-Path -Path $repo -ChildPath $PLAYER_MODS_INSTALLER
		if (Test-Path -Path $installer -PathType Leaf) { return $installer }
	}
	return $null
}

function Find-PlayersDir($opts) {
	# playermods=<dir>, else <any drive>/2024/<subpath>, else ~/Downloads/<subpath>, else $null
	if ($opts.PlayersDir) { return $opts.PlayersDir }
	foreach ($drive in (Get-PSDrive -PSProvider FileSystem | Sort-Object Name)) {
		$candidate = Join-Path -Path (Join-Path -Path $drive.Root -ChildPath $HDD_DATA_DIR) -ChildPath $PLAYERS_SUBPATH
		if (Test-Path -Path $candidate -PathType Container) { return $candidate }
	}
	$downloads = Join-Path -Path (Join-Path -Path $HOME -ChildPath "Downloads") -ChildPath $PLAYERS_SUBPATH
	if (Test-Path -Path $downloads -PathType Container) { return $downloads }
	return $null
}

function Get-PlayerModsCommand($opts, $game) {
	# The PowerShell line installing (or removing) the player mods in <home>/base, else $null
	$installer = Find-PlayerModsInstaller
	if (-not $installer) { return $null }
	$dest = Join-Path -Path $game.HomeDir -ChildPath $GAME_DATA_DIR_NAME
	if ($opts.PlayerMods -eq "remove") { return "& $(Format-ShellArg $installer) -Dest $(Format-ShellArg $dest) -Uninstall" }
	$players = Find-PlayersDir $opts
	$playersArg = $(if ($players) { " -Players $(Format-ShellArg $players)" } else { "" })
	return "& $(Format-ShellArg $installer)$playersArg -Dest $(Format-ShellArg $dest) -Game $(Format-ShellArg $game.GameDir)"
}

function Sync-PlayerMods($opts, $game) {
	# playermods: installs / updates (or removes) the player mods in <home>/base through the C
	# fork's installer, after asking; reports what is installed either way (Jedi Academy only)
	if ($PLAYER_MODS_GAMES -notcontains $opts.Game) { return }
	$dest = Join-Path -Path $game.HomeDir -ChildPath $GAME_DATA_DIR_NAME
	$manifest = Join-Path -Path $dest -ChildPath $PLAYER_MODS_MANIFEST
	if ($opts.PlayerMods) {
		$command = Get-PlayerModsCommand $opts $game
		if (-not $command) {
			Write-Err "No player mods installer at $($C_REPO_ROOT_CANDIDATES -join ' or ')/$PLAYER_MODS_INSTALLER - update the C fork."
			exit 1
		}
		if ($opts.SharedHome) {
			# sharedhome: the C build's home belongs to the C build's own installer
			Write-Warn "sharedhome: not touching the C build's home - install there with '.openjk run playermods' (the C fork's $PLAYER_MODS_INSTALLER)."
		} elseif ($opts.PlayerMods -eq "remove") {
			if (-not (Test-Path -Path $manifest -PathType Leaf)) {
				Write-Label "No player mods in $dest."
			} elseif (Confirm-YesNo $AUTO_INSTALL_PLAYER_MODS "Remove the player mods from ${dest}?") {
				Write-Extra $command
				try { Invoke-Expression $command } catch { Write-Err "The player mods could not be removed: $_" }
			}
		} else {
			if ($opts.Fresh -or (Confirm-YesNo $AUTO_INSTALL_PLAYER_MODS "Install / update the player mods in ${dest}?")) {
				New-Item -ItemType Directory -Force -Path $dest | Out-Null
				Write-Extra $command
				try { Invoke-Expression $command } catch { Write-Err "The player mods install failed: $_" }
			} else {
				Write-Warn "Skipped the player mods install."
			}
		}
	}
	if (Test-Path -Path $manifest -PathType Leaf) {
		$count = @(Get-Content -Path $manifest | Where-Object { $_ -notmatch '^#' }).Count
		Write-Label "Player mods: $count files in $dest ($PLAYER_MODS_MANIFEST)$(if ($opts.NoScale) { ' - g_modelScale 0' })"
	} elseif ($opts.PlayerMods -and $opts.PlayerMods -ne "remove") {
		Write-Warn "Player mods: none in $dest."
	}
}

function Sync-Mod($opts, $game) {
	# A mod dir found neither in the game's dir nor in the home, but in the C build's home: its
	# libraries / pk3s are linked into the home's mod dir (after asking)
	if (-not $opts.Mod) { return }
	$gameMod = Join-Path -Path $game.GameDir -ChildPath $opts.Mod
	$homeMod = Join-Path -Path $game.HomeDir -ChildPath $opts.Mod
	$source = Join-Path -Path $game.CHomeDir -ChildPath $opts.Mod
	if ((Test-Path -Path $gameMod -PathType Container) -or (Test-Path -Path $homeMod -PathType Container)) {
		Write-Label "Mod: $($opts.Mod) ($(if (Test-Path -Path $gameMod -PathType Container) { $gameMod } else { $homeMod }))"
		return
	}
	if (-not (Test-Path -Path $source -PathType Container) -or $opts.SharedHome) {
		Write-Warn "No mod dir $($opts.Mod) in $($game.GameDir) or $($game.HomeDir) - fs_game $($opts.Mod) may not load it."
		return
	}
	$files = @(Get-ChildItem -Path (Join-Path -Path $source -ChildPath "*") -File -Include $MOD_LINK_PATTERNS -ErrorAction SilentlyContinue)
	if ($files.Count -eq 0) {
		Write-Warn "$source holds no $($MOD_LINK_PATTERNS -join ' / ') files - fs_game $($opts.Mod) may not load it."
		return
	}
	if ($opts.Fresh) {
		Write-Label "Mod: linking $($opts.Mod)'s files from $source into the fresh home."
	} elseif (-not (Confirm-YesNo $AUTO_COPY_DATA "Mod $($opts.Mod) is only in the C build's home - link its $(($files | ForEach-Object { $_.Name }) -join ', ') into ${homeMod}?")) {
		Write-Warn "Skipped - fs_game $($opts.Mod) may not load it (or use sharedhome)."
		return
	}
	New-Item -ItemType Directory -Force -Path $homeMod | Out-Null
	foreach ($file in $files) { New-FileLink $file.FullName $homeMod }
	Write-Ok "Linked into $homeMod (its configs stay in $source)."
}

function Get-LaunchArgs($opts, $game) {
	# The home, the cvars of the options, then the commands, then the raw args
	$launchArgs = @("+set", "fs_homepath", $game.HomeDir)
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
	if ($opts.NoScale) { $launchArgs += @("+set", "g_modelScale", "0") }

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

function Start-Game($opts, $game, $launchArgs) {
	# Runs the game from its dist dir and waits for it (it loads its renderer and game modules
	# and base/ from there); the client exes are GUI apps, so & would not wait for them
	$startArgs = @{ FilePath = $game.ExePath; WorkingDirectory = $game.GameDir; Wait = $true; PassThru = $true; NoNewWindow = $true }
	if ($launchArgs.Count -gt 0) { $startArgs.ArgumentList = ($launchArgs | ForEach-Object { Format-ProcessArg $_ }) -join ' ' }
	$process = Start-Process @startArgs
	$exitCode = $process.ExitCode

	if ($exitCode -eq 0) {
		Write-Label "$($game.ExeName) exited (exit code 0)."
		return
	}
	Write-Err "$($game.ExeName) exited with exit code $exitCode."
	if ($exitCode -eq $EXIT_DLL_NOT_FOUND) {
		Write-Err "0xC0000135: it could not be started - a dll is missing (SDL2.dll next to the exe? dumpbin /dependents $($game.ExePath))."
	}
	Write-Err "Add 'log' for qconsole.log in $(Join-Path -Path $game.HomeDir -ChildPath $(if ($opts.Mod) { $opts.Mod } else { $GAME_DATA_DIR_NAME })) (a crash also writes crashlog-*.txt to $(Join-Path -Path $DATA_HOME -ChildPath $GAME_HOME_NAMES[$opts.Game]))."
	exit 1
}

if ($args.Count -eq 0) {
	# A bare call cds into the repo (a script's Set-Location stays in the calling shell) and shows
	# how to run it, running nothing
	if (-not (Test-Path -Path $REPO_ROOT -PathType Container)) {
		Write-Err "openjk-rs repo not found: $REPO_ROOT"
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

Write-Alt "openjk-rs ($($options.Game): $(Get-GameTitle $options.Game))..."

$game = Resolve-Game $options
$launchArgs = Get-LaunchArgs $options $game

if ($options.PrintOnly) {
	# The PowerShell lines reproducing this run (the data checks are left out)
	Write-Host
	Write-Extra "# $ALIAS_NAME $(($args | ForEach-Object { Format-ShellArg ([string]$_) }) -join ' ')"
	if ($game.Buildable -and ($options.Build -or -not (Test-Path -Path $game.ExePath -PathType Leaf))) {
		Write-Extra "Push-Location $(Format-ShellArg $REPO_ROOT); $BUILD_COMMAND $($game.BuildArgs -join ' '); Pop-Location"
	}
	if ($options.Fresh) { Write-Extra "Remove-Item -Recurse -Force $(Format-ShellArg $FRESH_HOME_DIR) -ErrorAction SilentlyContinue" }
	if ($options.PlayerMods -and -not $options.SharedHome) {
		$modsCommand = Get-PlayerModsCommand $options $game
		if ($modsCommand) { Write-Extra $modsCommand }
	}
	Write-Extra "Push-Location $(Format-ShellArg $game.GameDir); & .\$($game.ExeName)$(if ($launchArgs.Count -gt 0) { ' ' + (($launchArgs | ForEach-Object { Format-ShellArg $_ }) -join ' ') }); Pop-Location"
	exit 0
}

Test-Build $options $game
Sync-RuntimeDlls $options $game
Sync-GameData $options $game
if ($options.Fresh) { Reset-FreshHome }
New-Item -ItemType Directory -Force -Path $game.HomeDir | Out-Null
if ($options.Fresh -or $options.Home) {
	Write-Label "Home: $($game.HomeDir)"
} elseif ($options.SharedHome) {
	Write-Label "Home: $($game.HomeDir) (shared with the C build)"
} else {
	Write-Label "Home: $($game.HomeDir) (the port's own; sharedhome uses the C build's $($game.CHomeDir))"
}
Sync-PlayerMods $options $game
Sync-Mod $options $game

Write-Host

Write-Extra "Push-Location $($game.GameDir); & .\$($game.ExeName)$(if ($launchArgs.Count -gt 0) { ' ' + ($launchArgs -join ' ') }); Pop-Location"
Start-Game $options $game $launchArgs
