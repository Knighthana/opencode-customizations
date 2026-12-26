# Checks that OpenCode Desktop loads this Psychoscript window plugin and the
# server half, and that the global config points at this directory.
#   powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
[CmdletBinding()]
param([switch]$Deep)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$pluginDir = $PSScriptRoot
$manifest = Join-Path $pluginDir 'plugin.toml'
$entry = Join-Path $pluginDir 'init.js'
$serverEntry = Join-Path $pluginDir 'index.ts'
$configPath = Join-Path $HOME '.config\opencode\opencode.json'
$statePath = Join-Path $HOME '.config\opencode\net-proxy.json'
$desktopRoot = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'
$cli = Join-Path $desktopRoot 'opencode-cli.exe'
$checks = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') { $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail }) }

Add-Check 'Desktop installed' ((Test-Path -LiteralPath (Join-Path $desktopRoot 'opencode-desktop.exe')) -or (Test-Path -LiteralPath $cli)) $desktopRoot
Add-Check 'plugin.toml present' (Test-Path -LiteralPath $manifest) $manifest
Add-Check 'init.js present' (Test-Path -LiteralPath $entry) $entry
Add-Check 'server index.ts present' (Test-Path -LiteralPath $serverEntry) $serverEntry

if (Test-Path -LiteralPath $manifest) {
    $toml = Read-Utf8Text $manifest
    Add-Check 'manifest id is net-proxy' ($toml -match '(?m)^\s*id\s*=\s*"net-proxy"') ''
    Add-Check 'manifest contract set' ($toml -match '(?m)^\s*contract\s*=\s*"\d+\.\d+"') ''
    Add-Check 'manifest entry is init.js' ($toml -match '(?m)^\s*entry\s*=\s*"init\.js"') ''
    Add-Check 'manifest asks server-write capability' ($toml -match 'server-write') ''
}
if (Test-Path -LiteralPath $entry) {
    $code = Read-Utf8Text $entry
    Add-Check 'defines a window half' ($code -match 'defineWindow') ''
    Add-Check 'adds composer pill' ($code -match 'AddComposerPill') ''
    Add-Check 'adds home view slot' ($code -match 'AddSlot' -and $code -match 'home\.main') ''
    Add-Check 'does not duplicate draft composer pill' (-not ($code -match 'at:\s*"new-session\.composer\.after"')) ''
    Add-Check 'calls net-proxy RPC' ($code -match 'RpcAsync\("net-proxy"') ''
    Add-Check 'adds proxy slash command' ($code -match 'slash:\s*\{\s*name:\s*"proxy"') ''
}

$configured = $false
if (Test-Path -LiteralPath $configPath) {
    try {
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        $want = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/').ToLowerInvariant()
        if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
            $configured = [bool](@($config['plugins']) | Where-Object {
                $v = if ($_ -is [string]) { $_ } elseif ($_ -is [System.Collections.IDictionary] -and $_.Contains('package')) { [string]$_['package'] } else { $null }
                $v -and (($v -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() -eq $want
            } | Select-Object -First 1)
        }
    } catch { Add-Check 'global config parses' $false $_.Exception.Message }
}
Add-Check 'config points at this plugin' $configured $configPath

$stateOk = $true
$stateDetail = 'no state file yet (mode: auto)'
if (Test-Path -LiteralPath $statePath) {
    try {
        $state = ConvertFrom-JsonHashtable (Read-Utf8Text $statePath)
        $mode = [string]$state['mode']
        $stateOk = $mode -in @('auto', 'proxy', 'direct')
        $stateDetail = if ($stateOk) { "mode: $mode" } else { "invalid mode: $mode" }
    } catch { $stateOk = $false; $stateDetail = $_.Exception.Message }
}
Add-Check 'Switch state is valid' $stateOk $stateDetail

if ($Deep) {
    Add-Check 'uses ComposerPill rows API' ((Read-Utf8Text $entry) -match 'icon:\s*"globe"' -and (Read-Utf8Text $entry) -match 'rows:') ''
    Add-Check 'server RPC contract present' ((Test-Path -LiteralPath (Join-Path $pluginDir 'rpc.ts'))) ''
}

Write-Host 'OpenCode Desktop net-proxy verification'
Write-Host ''
foreach ($check in $checks) {
    Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
    if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}
$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) { Write-Host 'All checks passed.'; exit 0 }
Write-Host "$($failed.Count) check(s) failed."; exit 1
