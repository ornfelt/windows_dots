# coi.ps1 - GitHub Copilot usage on one line, in the style of cci.ps1:
#   <copilot> business inf . 668 AIC . reset 27d
# The icon and the numbers are in Copilot purple, yellow from 75 % used of a limited
# quota, red from 90 %, grey while there is an error and no data. A flag is appended
# while an open Copilot CLI session waits for you (a permission prompt or ask_user).
# Without VT support in the console the colours become Magenta, Yellow, Red and Gray.
# Linux counterpart: ~/.local/bin/my_scripts/2025/coi.sh.
#
# The parts:
#   business      the Copilot plan
#   inf / 45%     premium requests: unlimited, or the share of the quota used
#   668 AIC       AI credits used this period ("668/1500 AIC" when capped)
#   chat / compl  chat and completions, only shown when they are limited
#   +3 over       premium requests billed as overage
#   reset 27d     time until the quotas reset
#
# Where the numbers come from, in this order:
#   1. the last result, if younger than -MaxAge seconds (default 300)
#   2. https://api.github.com/copilot_internal/user (skipped while backing off after a
#      429/network error), as the account copilot signs in with: COPILOT_GITHUB_TOKEN
#      if set, else your gh login (`gh auth token`; GH_TOKEN/GITHUB_TOKEN are ignored,
#      like the copilot function in the profile does)
#   3. the last result at any age
# The result and the backoff live in ~/.cache/copilot-usage/last.json (or
# $env:XDG_CACHE_HOME\copilot-usage); the token is never stored. Open sessions are the
# inuse.<pid>.lock files of live processes under ~/.copilot/session-state (or
# $env:COPILOT_HOME). Sessions: .cos (copilot_sessions.py).
#
# Usage examples:
#   .coi
# always fetch (the backoff is still honoured):
#   .coi -MaxAge 0
# cache only, never call the API:
#   .coi -NoNetwork
# every quota, the reset date and the open sessions, one per line:
#   .coi -Detail
# another icon (default: the nerd font Copilot glyph in WezTerm, else a star):
#   $env:COI_ICON = '*'; .coi
# this help (also help, --help, -h; case insensitive):
#   .coi -Help
param(
    [string]$Command,
    [int]$MaxAge = 300,
    [switch]$NoNetwork,
    [switch]$Detail,
    [switch]$Help
)

# The comment block at the top of this file, up to param(
function Show-Usage {
    foreach ($line in Get-Content -LiteralPath $PSCommandPath -Encoding UTF8) {
        if ($line -notmatch '^#') { break }
        $line -replace '^# ?', ''
    }
}

$HelpWords = @('help', '--help', '-h')
if ($Help -or ($Command -and $HelpWords -contains $Command)) {
    Show-Usage
    return
}
if ($Command) {
    Write-Host "coi: unknown argument '$Command' (see -Help)" -ForegroundColor Red
    exit 2
}

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'  # no Invoke-WebRequest progress bar

# ------------------------------------------------------------------ config --
$Version = '1.0.0'
$UserAgent = "coi.ps1/$Version"
$ApiUrl = 'https://api.github.com/copilot_internal/user'
$TimeoutSec = 15
$Backoff = @(300, 600, 1200, 1800)
$StaleAfter = 3600
$CopilotHome = if ($env:COPILOT_HOME) { $env:COPILOT_HOME } else { Join-Path $HOME '.copilot' }
$StateDir = Join-Path $CopilotHome 'session-state'
$OpenStatePath = Join-Path $CopilotHome 'open-sessions-state.json'
$RecentDirDays = 7                  # also look for live sessions in dirs touched this recently
$TailBytes = 262144                 # read this much of an open session's events.jsonl
$CacheDir = if ($env:XDG_CACHE_HOME) { Join-Path $env:XDG_CACHE_HOME 'copilot-usage' } else { Join-Path $HOME '.cache\copilot-usage' }
$LastPath = Join-Path $CacheDir 'last.json'
$WarnAt = 75
$CritAt = 90

$Icon = if ($env:COI_ICON) { $env:COI_ICON }
elseif ($env:TERM_PROGRAM -eq 'WezTerm') { [string][char]0xF4B8 }  # nf-oct-copilot
else { [string][char]0x2726 }
$Dot = [string][char]0x00B7         # " . " separator
$Flag = [string][char]0x2691        # session needs attention
$Infinity = [string][char]0x221E
$Reset = [string][char]0x21BB
$ColorNormal = '#A371F7'            # GitHub Copilot purple
$ColorIcon = '#A371F7'
$ColorWarn = '#D29922'
$ColorCrit = '#F85149'
$ColorError = '#8B949E'

$Now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$Inv = [Globalization.CultureInfo]::InvariantCulture

# ----------------------------------------------------------------- helpers --
# Property or key of a JSON object, $null when missing (also under Set-StrictMode).
# The leading comma keeps a one-element array from being unrolled into its element.
function Get-Prop($obj, $name) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [Collections.IDictionary]) { return , $obj[$name] }
    $p = $obj.PSObject.Properties[$name]
    if ($p) { return , $p.Value }
    return $null
}

function Test-Object($v) { return ($v -is [Collections.IDictionary]) -or ($v -is [Management.Automation.PSCustomObject]) }

# Numbers and numeric strings, else $null.
function ConvertTo-Number($v) {
    if ($null -eq $v -or $v -is [bool]) { return $null }
    if ($v -is [ValueType]) { return [double]$v }
    $d = 0.0
    if ([double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, $Inv, [ref]$d)) { return $d }
    return $null
}

function Test-Number($v) { return ($v -is [ValueType]) -and ($v -isnot [bool]) }

# "2027-01-01T00:00:00.000Z" / "2027-01-01" (midnight UTC) -> epoch seconds
function ConvertFrom-Iso8601($s) {
    # PowerShell 7's ConvertFrom-Json already turned it into a DateTime
    if ($s -is [DateTime]) { return ([DateTimeOffset]$s).ToUnixTimeSeconds() }
    if ($s -isnot [string]) { return $null }
    $m = [regex]::Match($s, '^\s*(\d{4})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2}))?(?:[.,]\d+)?)?([Zz]|[+-]\d{2}:?\d{2})?\s*$')
    if (-not $m.Success) { return $null }
    $hour = if ($m.Groups[4].Success) { [int]$m.Groups[4].Value } else { 0 }
    $min = if ($m.Groups[5].Success) { [int]$m.Groups[5].Value } else { 0 }
    $sec = if ($m.Groups[6].Success) { [int]$m.Groups[6].Value } else { 0 }
    $offset = [TimeSpan]::Zero
    $z = $m.Groups[7].Value
    if ($z -and $z -ne 'Z' -and $z -ne 'z') {
        $o = [regex]::Match($z, '([+-])(\d{2}):?(\d{2})')
        $offset = New-Object TimeSpan ([int]$o.Groups[2].Value), ([int]$o.Groups[3].Value), 0
        if ($o.Groups[1].Value -eq '-') { $offset = $offset.Negate() }
    }
    try {
        $dto = New-Object DateTimeOffset ([int]$m.Groups[1].Value), ([int]$m.Groups[2].Value), ([int]$m.Groups[3].Value),
            $hour, $min, $sec, $offset
        return $dto.ToUnixTimeSeconds()
    } catch { return $null }
}

function Read-JsonFile($path) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try {
        $content = [IO.File]::ReadAllText($path)
        if ([string]::IsNullOrWhiteSpace($content)) { return $null }
        $data = $content | ConvertFrom-Json
        if (Test-Object $data) { return $data }
    } catch { }
    return $null
}

# PSCustomObject from ConvertFrom-Json -> nested ordered hashtables, so it can be edited.
function ConvertTo-Hash($v) {
    if ($v -is [Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $v.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hash $p.Value }
        return $h
    }
    if ($v -is [Array]) {
        $list = @(foreach ($item in $v) { ConvertTo-Hash $item })
        return , $list
    }
    return $v
}

# 668 -> "668", 1234.5 -> "1235", 12345 -> "12.3k"
function Format-Amount($n) {
    if (-not (Test-Number $n)) { return '--' }
    if ([math]::Abs($n) -ge 10000) { return ([math]::Round($n / 1000, 1)).ToString('0.#', $Inv) + 'k' }
    if ([math]::Abs($n) -ge 100 -or $n -eq [math]::Floor($n)) { return ([math]::Round($n)).ToString('0', $Inv) }
    return ([math]::Round($n, 1)).ToString('0.#', $Inv)
}

# seconds -> "27d", "1d 5h", "5h", "42m"
function Format-Span($seconds) {
    if (-not (Test-Number $seconds)) { return '--' }
    $s = [math]::Max(0, [long]$seconds)
    $d = [math]::Floor($s / 86400)
    $h = [math]::Floor(($s % 86400) / 3600)
    if ($d -ge 3) { return "${d}d" }
    if ($d -ge 1) { if ($h -gt 0) { return "${d}d ${h}h" } return "${d}d" }
    if ($h -ge 1) { return "${h}h" }
    return ('{0}m' -f [math]::Max(1, [math]::Floor($s / 60)))
}

function Format-Local($epoch) {
    if (-not (Test-Number $epoch)) { return '--' }
    return [DateTimeOffset]::FromUnixTimeSeconds([long]$epoch).ToLocalTime().ToString('yyyy-MM-dd HH:mm', $Inv)
}

# ---------------------------------------------------------------- normalize --
$QuotaNames = @(@('premium_interactions', 'premium'), @('chat', 'chat'), @('completions', 'compl'))

function New-Quota($id, $name) {
    return [ordered]@{
        id = $id; name = $name; unlimited = $false; percent = $null; used = $null
        entitlement = $null; remaining = $null; overage = $null; overage_permitted = $false
    }
}

function ConvertFrom-ApiUser($raw, $now) {
    $st = [ordered]@{ quotas = @(); fetched_at = $now }
    if (-not (Test-Object $raw)) { return $st }
    $st.login = Get-Prop $raw 'login'
    $st.plan = Get-Prop $raw 'copilot_plan'
    $st.sku = Get-Prop $raw 'access_type_sku'
    $st.token_based = ((Get-Prop $raw 'token_based_billing') -eq $true)
    $reset = ConvertFrom-Iso8601 (Get-Prop $raw 'quota_reset_date_utc')
    if ($null -eq $reset) { $reset = ConvertFrom-Iso8601 (Get-Prop $raw 'quota_reset_date') }
    if ($null -eq $reset) { $reset = ConvertFrom-Iso8601 (Get-Prop $raw 'limited_user_reset_date') }
    $st.resets_at = $reset

    $snaps = Get-Prop $raw 'quota_snapshots'
    if (Test-Object $snaps) {
        foreach ($entry in $QuotaNames) {
            $s = Get-Prop $snaps $entry[0]
            if (-not (Test-Object $s)) { continue }
            $q = New-Quota $entry[0] $entry[1]
            $q.unlimited = ((Get-Prop $s 'unlimited') -eq $true)
            $q.entitlement = ConvertTo-Number (Get-Prop $s 'entitlement')
            $q.remaining = ConvertTo-Number (Get-Prop $s 'remaining')
            $q.used = ConvertTo-Number (Get-Prop $s 'credits_used')
            if ($null -eq $q.used -and -not $q.unlimited -and $q.entitlement -gt 0 -and $null -ne $q.remaining) {
                $q.used = [math]::Max(0, $q.entitlement - $q.remaining)
            }
            $left = ConvertTo-Number (Get-Prop $s 'percent_remaining')
            if (-not $q.unlimited -and $null -ne $left) { $q.percent = [math]::Min(100, [math]::Max(0, 100 - $left)) }
            $q.overage = ConvertTo-Number (Get-Prop $s 'overage_count')
            $q.overage_permitted = ((Get-Prop $s 'overage_permitted') -eq $true)
            $st.quotas += , $q
        }
    } else {
        # free plan: limited_user_quotas (left) out of monthly_quotas
        $left = Get-Prop $raw 'limited_user_quotas'
        $total = Get-Prop $raw 'monthly_quotas'
        foreach ($entry in $QuotaNames) {
            $ent = ConvertTo-Number (Get-Prop $total $entry[0])
            $rem = ConvertTo-Number (Get-Prop $left $entry[0])
            if ($null -eq $ent) { continue }
            $q = New-Quota $entry[0] $entry[1]
            $q.entitlement = $ent
            $q.remaining = $rem
            if ($null -ne $rem -and $ent -gt 0) {
                $q.used = [math]::Max(0, $ent - $rem)
                $q.percent = [math]::Min(100, [math]::Max(0, 100 * $q.used / $ent))
            }
            $st.quotas += , $q
        }
    }
    return $st
}

# ------------------------------------------------------------------- format --
function Get-Quota($st, $id) {
    foreach ($q in @($st.quotas | Where-Object { $null -ne $_ })) {
        if ((Get-Prop $q 'id') -eq $id) { return $q }
    }
    return $null
}

function Test-HasData($st) {
    return ($null -ne $st) -and ($null -ne $st.quotas) -and (@($st.quotas | Where-Object { $null -ne $_ }).Count -gt 0)
}

function Get-MaxPercent($st) {
    $best = $null
    foreach ($q in @($st.quotas | Where-Object { $null -ne $_ })) {
        $p = Get-Prop $q 'percent'
        if ((Test-Number $p) -and ($null -eq $best -or $p -gt $best)) { $best = $p }
    }
    return $best
}

function Get-PctText($q) {
    if ((Get-Prop $q 'unlimited') -eq $true) { return $Infinity }
    $p = Get-Prop $q 'percent'
    if (Test-Number $p) { return ('{0}%' -f [math]::Floor($p + 0.5)) }
    return '--'
}

function Get-Unit($st) { if ($st.token_based -eq $false) { return 'req' } return 'AIC' }

$ShortError = @{
    unauthorized = '!auth'; no_credentials = '!cred'; rate_limited = '!429'
    network = '!net'; parse = '!parse'; no_copilot = '!seat'
}

function Get-ErrorText($st) {
    $s = $ShortError[[string](Get-Prop $st.error 'code')]
    if ($s) { return $s }
    return '!err'
}

function Get-BarText($st) {
    $parts = @()
    if (-not (Test-HasData $st)) {
        if ($st.error) { $parts += Get-ErrorText $st } else { $parts += '--' }
    } else {
        $premium = Get-Quota $st 'premium_interactions'
        $head = Get-PctText $premium
        if ($st.plan) { $head = "$($st.plan) $head" }
        $parts += $head
        $used = Get-Prop $premium 'used'
        if (Test-Number $used) {
            $ent = Get-Prop $premium 'entitlement'
            $amount = Format-Amount $used
            if ((Get-Prop $premium 'unlimited') -ne $true -and (Test-Number $ent) -and $ent -gt 0) { $amount += '/' + (Format-Amount $ent) }
            $parts += "$amount $(Get-Unit $st)"
        }
        foreach ($id in 'chat', 'completions') {
            $q = Get-Quota $st $id
            if ($q -and (Get-Prop $q 'unlimited') -ne $true) { $parts += "$(Get-Prop $q 'name') $(Get-PctText $q)" }
        }
        $over = Get-Prop $premium 'overage'
        if ((Test-Number $over) -and $over -gt 0) { $parts += "+$(Format-Amount $over) over" }
        if (Test-Number $st.resets_at) { $parts += "$Reset $(Format-Span ($st.resets_at - $Now))" }
    }
    $text = $parts -join " $Dot "
    if ((Get-Prop $st.sessions 'attention') -gt 0) { $text += " $Flag" }
    return $text.Trim()
}

# normal | warn | crit | error, the level that picks the text colour
function Get-Level($st) {
    if (-not (Test-HasData $st)) {
        if ($st.error) { return 'error' }
        return 'normal'
    }
    $m = Get-MaxPercent $st
    if ($null -eq $m) { return 'normal' }
    if ($m -ge $CritAt) { return 'crit' }
    if ($m -ge $WarnAt) { return 'warn' }
    return 'normal'
}

# ------------------------------------------------------------------ token --
# COPILOT_GITHUB_TOKEN, else the gh login from the keyring. GH_TOKEN/GITHUB_TOKEN are
# hidden from gh, which would otherwise hand them back instead of your login.
function Get-GitHubToken {
    $v = $env:COPILOT_GITHUB_TOKEN
    if (-not [string]::IsNullOrWhiteSpace($v)) { return @{ token = $v.Trim(); source = 'COPILOT_GITHUB_TOKEN' } }
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { return $null }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $saved = @{}
    foreach ($name in 'GH_TOKEN', 'GITHUB_TOKEN') {
        $value = [Environment]::GetEnvironmentVariable($name, 'Process')
        if ($null -ne $value) {
            $saved[$name] = $value
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
    }
    try {
        $out = & gh auth token --hostname github.com 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $t = ([string](@($out)[0])).Trim()
            if ($t) { return @{ token = $t; source = 'gh' } }
        }
    } catch {
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
        $ErrorActionPreference = $prev
    }
    return $null
}

function Get-HeaderValue($resp, $name) {
    try {
        $h = $resp.Headers
        if ($h -is [Net.WebHeaderCollection]) { return $h[$name] }
        $vals = $null
        if ($h.TryGetValues($name, [ref]$vals)) { return @($vals)[0] }
    } catch { }
    return $null
}

# -------------------------------------------------------------------- fetch --
$last = ConvertTo-Hash (Read-JsonFile $LastPath)
if ($null -eq $last) { $last = [ordered]@{} }
$state = $null
$err = $null

# 1) recent result
if ($last.state -and $null -ne $last.fetched_at -and ($Now - $last.fetched_at) -le $MaxAge) {
    $state = $last.state
}

# 2) API, unless backing off
if (-not $state -and -not $NoNetwork) {
    if ($null -ne $last.retry_at -and $Now -lt $last.retry_at) {
        $err = [ordered]@{ code = 'rate_limited'; message = 'backing off'; retry_at = $last.retry_at; at = $Now }
    } else {
        $creds = Get-GitHubToken
        if (-not $creds) {
            $err = [ordered]@{ code = 'no_credentials'; message = 'no gh login (run gh auth login)'; at = $Now }
        } else {
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            } catch { }
            $http = $null
            $body = $null
            $rateLeft = $null
            try {
                $resp = Invoke-WebRequest -Uri $ApiUrl -UseBasicParsing -TimeoutSec $TimeoutSec -UserAgent $UserAgent -Headers @{
                    'Authorization' = "token $($creds.token)"
                    'Accept' = 'application/json'
                }
                $http = [int]$resp.StatusCode
                $body = $resp.Content
                if ($body -is [byte[]]) { $body = [Text.Encoding]::UTF8.GetString($body) }
            } catch {
                $r = $_.Exception.Response
                if ($r -and $r.StatusCode) {
                    $http = [int]$r.StatusCode
                    $rateLeft = Get-HeaderValue $r 'X-RateLimit-Remaining'
                } else {
                    $msg = $_.Exception.Message
                    if (-not $msg) { $msg = 'request failed' }
                    $err = [ordered]@{ code = 'network'; message = $msg; at = $Now }
                }
            }
            $creds = $null

            if ($null -ne $http) {
                if ($http -eq 200) {
                    $data = $null
                    try { $data = $body | ConvertFrom-Json } catch { }
                    if (Test-Object $data) {
                        $state = ConvertFrom-ApiUser $data $Now
                        $state.source = 'api'
                        $last.Remove('retry_at')
                        $last.backoff_attempt = 0
                    } else {
                        $err = [ordered]@{ code = 'parse'; message = 'response is not valid JSON'; http = $http; at = $Now }
                    }
                } else {
                    $code = if ($http -eq 429 -or ($http -eq 403 -and [string]$rateLeft -eq '0')) { 'rate_limited' }
                    elseif ($http -eq 401 -or $http -eq 403) { 'unauthorized' }
                    elseif ($http -eq 404) { 'no_copilot' }
                    elseif ($http -ge 500) { 'network' }
                    else { 'parse' }
                    $err = [ordered]@{ code = $code; message = "HTTP $http"; http = $http; at = $Now }
                }
            }

            # back off after a 429 or a network error
            if ($err -and ($err.code -eq 'rate_limited' -or $err.code -eq 'network')) {
                $prev = if ($null -ne $last.backoff_attempt) { [int]$last.backoff_attempt } else { 0 }
                $attempt = [math]::Min($prev + 1, $Backoff.Count)
                $last.backoff_attempt = $attempt
                $last.retry_at = $Now + $Backoff[$attempt - 1]
                $err.retry_at = $last.retry_at
            }
        }
    }
}

# 3) fallback: the last result at any age
if (-not $state -and $last.state) { $state = $last.state }
if (-not $state) { $state = [ordered]@{ quotas = @() } }

# ----------------------------------------------------------------- sessions --
# The last $TailBytes of an events.jsonl; the first, partial line is dropped.
function Read-Tail($path, $bytes) {
    $fs = $null
    try {
        $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        $start = [math]::Max(0, $fs.Length - $bytes)
        [void]$fs.Seek($start, [IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] ($fs.Length - $start)
        $read = 0
        while ($read -lt $buf.Length) {
            $n = $fs.Read($buf, $read, $buf.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        $lines = [Text.Encoding]::UTF8.GetString($buf, 0, $read) -split "`n"
        if ($start -gt 0 -and $lines.Count -gt 0) { $lines = @($lines | Select-Object -Skip 1) }
        return $lines
    } catch {
        return @()
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

# $true while a permission prompt or an ask_user question has no answer yet
function Test-NeedsYou($eventsPath) {
    $perm = @{}
    $ask = @{}
    foreach ($line in Read-Tail $eventsPath $TailBytes) {
        $m = [regex]::Match($line, '^\{"type":"([^"]+)"')
        if (-not $m.Success) { continue }
        $type = $m.Groups[1].Value
        if ($type -match '^session\.(start|resume|resumed|shutdown)$') {
            $perm.Clear(); $ask.Clear()
        } elseif ($type -eq 'permission.requested' -or $type -eq 'permission.completed') {
            try { $id = [string](Get-Prop (Get-Prop ($line | ConvertFrom-Json) 'data') 'requestId') } catch { continue }
            if (-not $id) { continue }
            if ($type -eq 'permission.requested') { $perm[$id] = $true } else { $perm.Remove($id) }
        } elseif ($type -eq 'tool.execution_start') {
            if ($line -notmatch '"toolName":"ask_user"') { continue }
            try { $id = [string](Get-Prop (Get-Prop ($line | ConvertFrom-Json) 'data') 'toolCallId') } catch { continue }
            if ($id) { $ask[$id] = $true }
        } elseif ($type -eq 'tool.execution_complete' -or $type -eq 'human_response.recorded') {
            if ($ask.Count -eq 0) { continue }
            foreach ($c in [regex]::Matches($line, '"toolCallId":"([^"]+)"')) { $ask.Remove($c.Groups[1].Value) }
        }
    }
    return ($perm.Count + $ask.Count) -gt 0
}

function Get-SessionName($dir) {
    $ws = Join-Path $dir 'workspace.yaml'
    try {
        foreach ($line in [IO.File]::ReadAllLines($ws)) {
            if ($line -match '^cwd:\s*(.+?)\s*$') { return Split-Path -Leaf ($Matches[1].Trim("'", '"')) }
        }
    } catch { }
    return (Split-Path -Leaf $dir).Substring(0, 8)
}

# Live sessions: ~/.copilot/session-state/<id>/inuse.<pid>.lock with a running <pid>.
# Candidates are the sessions in open-sessions-state.json plus recently touched dirs.
$sessions = [ordered]@{ total = 0; working = 0; idle = 0; attention = 0; waiting = @() }
if (Test-Path -LiteralPath $StateDir -PathType Container) {
    $openState = Read-JsonFile $OpenStatePath
    $candidates = [ordered]@{}
    if ($openState) { foreach ($p in $openState.PSObject.Properties) { $candidates[$p.Name] = $true } }
    $since = (Get-Date).AddDays(-$RecentDirDays)
    foreach ($d in Get-ChildItem -LiteralPath $StateDir -Directory -ErrorAction SilentlyContinue) {
        if ($d.LastWriteTime -ge $since -and $d.Name -notmatch '^\.') { $candidates[$d.Name] = $true }
    }
    foreach ($id in $candidates.Keys) {
        $dir = Join-Path $StateDir $id
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
        $alive = $false
        foreach ($lock in Get-ChildItem -LiteralPath $dir -File -Filter 'inuse.*.lock' -Force -ErrorAction SilentlyContinue) {
            if ($lock.Name -match '^inuse\.(\d+)\.lock$' -and (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue)) { $alive = $true; break }
        }
        if (-not $alive) { continue }
        $sessions.total++
        if (Test-NeedsYou (Join-Path $dir 'events.jsonl')) {
            $sessions.attention++
            $sessions.waiting += Get-SessionName $dir
        } elseif ((Get-Prop (Get-Prop $openState $id) 'working') -eq $true) {
            $sessions.working++
        } else {
            $sessions.idle++
        }
    }
}

if ($null -eq $state.quotas) { $state.quotas = @() }
$state.error = $err
$state.stale = ($null -ne $state.fetched_at) -and (($Now - $state.fetched_at) -gt $StaleAfter)
$state.sessions = $sessions

# persist for the next call (only real fetches refresh the timestamp)
if ($state.source -eq 'api') {
    $last.state = $state
    $last.fetched_at = if ($null -ne $state.fetched_at) { $state.fetched_at } else { $Now }
}
try {
    if (-not (Test-Path -LiteralPath $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }
    $tmp = "$LastPath.tmp"
    [IO.File]::WriteAllText($tmp, ($last | ConvertTo-Json -Depth 10 -Compress))
    Move-Item -LiteralPath $tmp -Destination $LastPath -Force
} catch { }

# ------------------------------------------------------------------- output --
$text = Get-BarText $state
$color = switch (Get-Level $state) {
    'crit' { $ColorCrit }
    'warn' { $ColorWarn }
    'error' { $ColorError }
    default { $ColorNormal }
}

# -Detail: label/value lines under the bar
$details = @()
if ($Detail) {
    $plan = @($state.plan, $(if ($state.sku) { "($($state.sku))" })) | Where-Object { $_ }
    if ($plan) { $details += , @('plan', ($plan -join ' ')) }
    if ($state.login) { $details += , @('login', $state.login) }
    foreach ($q in @($state.quotas | Where-Object { $null -ne $_ })) {
        $bits = @()
        if ((Get-Prop $q 'unlimited') -eq $true) { $bits += 'unlimited' } else { $bits += "$(Get-PctText $q) used" }
        $used = Get-Prop $q 'used'
        $ent = Get-Prop $q 'entitlement'
        if ((Get-Prop $q 'unlimited') -ne $true -and (Test-Number $ent) -and $ent -gt 0) {
            if (Test-Number $used) { $bits += "$(Format-Amount $used)/$(Format-Amount $ent) $(Get-Unit $state)" }
            else { $bits += "of $(Format-Amount $ent) $(Get-Unit $state)" }
        } elseif ((Test-Number $used) -and ($used -gt 0 -or (Get-Prop $q 'id') -eq 'premium_interactions')) {
            $bits += "$(Format-Amount $used) $(if ((Get-Unit $state) -eq 'AIC') { 'AI credits' } else { 'requests' }) used"
        }
        $over = Get-Prop $q 'overage'
        if ((Test-Number $over) -and $over -gt 0) { $bits += "$(Format-Amount $over) overage" }
        elseif ((Get-Prop $q 'overage_permitted') -eq $true) { $bits += 'overage allowed' }
        $details += , @((Get-Prop $q 'name'), ($bits -join ', '))
    }
    if (Test-Number $state.resets_at) { $details += , @('resets', "$(Format-Local $state.resets_at) (in $(Format-Span ($state.resets_at - $Now)))") }
    $s = $state.sessions
    $open = "$($s.total) open"
    $bits = @()
    if ($s.working) { $bits += "$($s.working) working" }
    if ($s.idle) { $bits += "$($s.idle) idle" }
    if ($s.attention) { $bits += "$($s.attention) need you ($((@($s.waiting) | Select-Object -Unique) -join ', '))" }
    if ($bits) { $open += ': ' + ($bits -join ', ') }
    $details += , @('sessions', $open)
    if ($null -ne $state.fetched_at) {
        $src = if ($state.source) { $state.source } else { 'cache' }
        $ageSec = $Now - $state.fetched_at
        $when = if ($ageSec -lt 60) { 'just now' } else { "$(Format-Span $ageSec) ago" }
        $age = "$src, fetched $when"
        if ($state.stale) { $age += ' (stale)' }
        $details += , @('source', $age)
    }
    if ($err) {
        $e = "$(Get-ErrorText $state) $($err.message)"
        if (Test-Number $err.retry_at) { $e += ", retry after $(Format-Local $err.retry_at)" }
        $details += , @('error', $e)
    }
}
$detailLines = @(foreach ($d in $details) { '  {0,-9} {1}' -f $d[0], $d[1] })

if ($env:NO_COLOR -or [Console]::IsOutputRedirected) {
    "$Icon $text"
    $detailLines
    return
}

# Truecolor where the console does VT sequences (Windows Terminal, WezTerm, conhost
# with VT on), else the nearest console colours.
$vt = $false
try { $vt = [bool]$Host.UI.SupportsVirtualTerminal } catch { }
if ($env:WT_SESSION -or $env:TERM_PROGRAM -or $env:COLORTERM -match 'truecolor|24bit') { $vt = $true }

$prevEncoding = $null
try {
    $prevEncoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
} catch { }
try {
    if ($vt) {
        $esc = [char]27
        function Get-Ansi($hex) {
            $h = $hex.TrimStart('#')
            '{0}[38;2;{1};{2};{3}m' -f $esc, [Convert]::ToInt32($h.Substring(0, 2), 16),
                [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16)
        }
        Write-Host ('{0}{1}{2}[0m {3}{4}{2}[0m' -f (Get-Ansi $ColorIcon), $Icon, $esc, (Get-Ansi $color), $text)
        foreach ($d in $details) {
            Write-Host ('  {0}{1,-9}{2}[0m {3}' -f (Get-Ansi $ColorError), $d[0], $esc, $d[1])
        }
    } else {
        $console = @{ $ColorCrit = 'Red'; $ColorWarn = 'Yellow'; $ColorError = 'Gray' }
        $fg = $console[$color]
        if (-not $fg) { $fg = 'Magenta' }
        Write-Host $Icon -ForegroundColor Magenta -NoNewline
        Write-Host ' ' -NoNewline
        Write-Host $text -ForegroundColor $fg
        foreach ($d in $details) {
            Write-Host ('  {0,-9} ' -f $d[0]) -ForegroundColor DarkGray -NoNewline
            Write-Host $d[1]
        }
    }
} finally {
    if ($prevEncoding) { try { [Console]::OutputEncoding = $prevEncoding } catch { } }
}
