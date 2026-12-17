# Verifies the session-overview Psychoscript plugin files and its registration
# in the global OpenCode Desktop configuration.
[CmdletBinding()]
param([switch]$Deep)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$pluginDir = $PSScriptRoot
$manifest = Join-Path $pluginDir 'plugin.toml'
$entry = Join-Path $pluginDir 'init.js'
$configPath = Join-Path $HOME '.config\opencode\opencode.json'
$desktopRoot = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'
$checks = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') { $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail }) }

Add-Check 'Desktop installed' (Test-Path -LiteralPath (Join-Path $desktopRoot 'opencode-desktop.exe')) $desktopRoot
Add-Check 'plugin.toml present' (Test-Path -LiteralPath $manifest) $manifest
Add-Check 'init.js present' (Test-Path -LiteralPath $entry) $entry

if (Test-Path -LiteralPath $manifest) {
    $toml = Read-Utf8Text $manifest
    Add-Check 'manifest id is session-overview' ($toml -match '(?m)^\s*id\s*=\s*"session-overview"') ''
    Add-Check 'manifest contract set' ($toml -match '(?m)^\s*contract\s*=\s*"\d+\.\d+"') ''
    Add-Check 'manifest entry is init.js' ($toml -match '(?m)^\s*entry\s*=\s*"init\.js"') ''
}
if (Test-Path -LiteralPath $entry) {
    $code = Read-Utf8Text $entry
    Add-Check 'defines a window half' ($code -match 'defineWindow') ''
    Add-Check 'adds overview dialog' ($code -match 'AddDialog') ''
    Add-Check 'adds top-left slot' ($code -match 'AddSlot' -and $code -match 'window\.overlay') ''
    Add-Check 'adds fallback command' ($code -match 'AddCommand') ''
    Add-Check 'keeps native cursor (no custom cursor)' (-not ($code -match 'cursor\s*:')) ''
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

if ($Deep) {
    Add-Check 'uses sessions service' ((Read-Utf8Text $entry) -match 'Sessions') ''
    Add-Check 'uses sessions-stack icon' ((Read-Utf8Text $entry) -match 'sessions-stack') ''
}

Write-Host 'OpenCode Desktop session-overview verification'
Write-Host ''
foreach ($check in $checks) {
    Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
    if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}
$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) { Write-Host 'All checks passed.'; exit 0 }
Write-Host "$($failed.Count) check(s) failed."; exit 1
