# Registers (or unregisters) the composer-tab-lock Psychoscript plugin in the
# global OpenCode Desktop configuration. The plugin lives beside this script
# and is referenced by its absolute path, so editing it here needs no reinstall.
#
#   powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1
#   pwsh        -File .\desktop\shared\plugins\composer-tab-lock\install.ps1
[CmdletBinding()]
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$pluginDir = $PSScriptRoot
$configDir = Join-Path $HOME '.config\opencode'
$configPath = Join-Path $configDir 'opencode.json'
$jsoncPath = Join-Path $configDir 'opencode.jsonc'
$schema = 'https://opencode.ai/config.json'

foreach ($required in @('plugin.toml', 'init.js')) {
    if (-not $Uninstall -and -not (Test-Path -LiteralPath (Join-Path $pluginDir $required))) {
        throw "plugin file not found: $(Join-Path $pluginDir $required)"
    }
}

if (Test-Path -LiteralPath $jsoncPath) {
    throw "Found $jsoncPath. Add this path to its plugins array by hand: $pluginDir"
}

New-Item -ItemType Directory -Force -Path $configDir | Out-Null

$pluginPath = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')
$target = $pluginPath.ToLowerInvariant()
$leaf = Split-Path -Leaf (Resolve-Path -LiteralPath $pluginDir).Path

function Get-EntryPath([object]$entry) {
    if ($entry -is [string]) { return $entry }
    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('package')) { return [string]$entry['package'] }
    if ($entry -and $entry.PSObject.Properties.Name -contains 'package') { return [string]$entry.package }
    return $null
}
function IsLocal([string]$value) { return $value -match '^(?:[A-Za-z]:[\\/]|\\\\|/)' }
function Normalize([string]$value) { if (-not $value) { return '' }; return (($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() }

if (Test-Path -LiteralPath $configPath) {
    $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
    if (-not (Test-Path -LiteralPath "$configPath.bak")) { Copy-Item -LiteralPath $configPath -Destination "$configPath.bak" }
} else {
    $config = [ordered]@{ '$schema' = $schema }
}

if (-not $config.Contains('$schema')) {
    $config['$schema'] = $schema
}

$plugins = @()
if ($config.Contains('plugins') -and $null -ne $config['plugins']) { $plugins = @($config['plugins']) }

$removedStale = @($plugins | Where-Object {
    $value = Get-EntryPath $_
    $value -and (IsLocal $value) -and -not (Test-Path -LiteralPath $value) -and (($value -split '[\\/]')[-1] -eq $leaf)
})

$kept = @($plugins | Where-Object {
    $value = Get-EntryPath $_
    if ($null -eq $value) { return $true }
    if ((Normalize $value) -eq $target) { return $false }
    if ((IsLocal $value) -and -not (Test-Path -LiteralPath $value) -and (($value -split '[\\/]')[-1] -eq $leaf)) { return $false }
    return $true
})

$config['plugins'] = if ($Uninstall) { @($kept) } else { @($kept) + $pluginPath }

Write-Utf8Text $configPath ($config | ConvertTo-Json -Depth 100)

if ($removedStale.Count -gt 0) {
    Write-Host 'composer-tab-lock: removed stale entries:'
    $removedStale | ForEach-Object { Write-Host "  $_" }
}
if ($Uninstall) {
    Write-Host "composer-tab-lock: removed from $configPath"
    Write-Host 'Run "opencode-cli.exe reload" or restart OpenCode Desktop to unload the plugin.'
} else {
    Write-Host "composer-tab-lock: registered in $configPath :"
    Write-Host "  $pluginPath"
    Write-Host 'Next: run "opencode-cli.exe reload", then open Settings > Extensions > Plugins and trust/enable Composer Tab Lock if asked.'
    Write-Host 'If the plugin is already listed, use its Reload button; if a new plugin does not appear, restart OpenCode Desktop.'
    Write-Host "Then run: powershell -File `"$PSCommandPath`" -Uninstall (to remove) or verify.ps1 -Deep (to check)."
}
