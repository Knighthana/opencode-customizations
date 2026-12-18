# Registers (or unregisters) the session-overview Psychoscript plugin in the
# global OpenCode Desktop configuration. The plugin lives beside this script
# and is referenced by its absolute path.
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
    if ($entry -and $entry.PSObject.Properties.Name -contains 'package') { return [string]$entry.package }
    return $null
}
function IsLocal([string]$value) { return $value -match '^(?:[A-Za-z]:[\\/]|\\\\|/)' }
function Normalize([string]$value) { if (-not $value) { return '' }; return (($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() }

if (Test-Path -LiteralPath $configPath) {
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if (-not (Test-Path -LiteralPath "$configPath.bak")) { Copy-Item -LiteralPath $configPath -Destination "$configPath.bak" }
} else {
    $config = [pscustomobject]@{ '$schema' = $schema }
}

$plugins = @()
if ($config.PSObject.Properties.Name -contains 'plugins') { $plugins = @($config.plugins) }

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

$next = if ($Uninstall) { $kept } else { @($kept) + $pluginPath }
if ($config.PSObject.Properties.Name -contains 'plugins') { $config.plugins = $next }
else { $config | Add-Member -NotePropertyName plugins -NotePropertyValue $next }

[IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))

if ($removedStale.Count -gt 0) {
    Write-Host "session-overview: removed stale entries:"
    $removedStale | ForEach-Object { Write-Host "  $_" }
}
if ($Uninstall) {
    Write-Host "session-overview: removed from $configPath"
} else {
    Write-Host "session-overview: registered in $configPath :"
    Write-Host "  $pluginPath"
    Write-Host "Next: open Settings > Extensions > Plugins, enable/trust Session Overview if asked, or restart OpenCode Desktop."
    Write-Host "The overview icon appears at the top-left; shortcut: Alt+Home."
    Write-Host "Note: OpenCode Desktop 2.6.3+ already restores native Home and Alt+Home. On 2.6.3+ this plugin is optional and not recommended; if already installed, disable Session Overview in Settings > Extensions > Plugins."
}
