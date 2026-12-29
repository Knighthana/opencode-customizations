# Installs (or uninstalls) the Enter-newline GUI plugin in the global
# OpenCode Desktop configuration.
#
#   powershell -File .\desktop\shared\plugins\enter-newline\install.ps1
#   pwsh        -File .\desktop\shared\plugins\enter-newline\install.ps1
#
# Both the Windows PowerShell 5.1 that ships with Windows and PowerShell 7+
# work. The plugin lives beside this script and is referenced by its absolute
# path, so editing it here needs no reinstall.

[CmdletBinding()]
param(
  [switch]$Uninstall
)

$ErrorActionPreference = "Stop"

$compat = Join-Path $PSScriptRoot "_compat.ps1"

if (-not (Test-Path -LiteralPath $compat)) {
  throw "shared helper not found: $compat"
}

. $compat

$pluginDir = $PSScriptRoot
$manifestFile = Join-Path $pluginDir "plugin.toml"
$entryFile = Join-Path $pluginDir "init.js"
$configDir = Join-Path $HOME ".config\opencode"
$configPath = Join-Path $configDir "opencode.json"
$jsoncPath = Join-Path $configDir "opencode.jsonc"
$schemaUrl = "https://opencode.ai/config.json"

function Normalize-PluginPath([string]$value) {
  if (-not $value) { return "" }

  return (($value -replace "\\", "/").TrimEnd("/")).ToLowerInvariant()
}

# Only drive-letter, UNC and root paths are checked on disk. Package names
# (including @scope/name) are left alone.
function Test-LocalPluginPath([string]$value) {
  if (-not $value) { return $false }

  return $value -match '^(?:[A-Za-z]:[\\/]|\\\\|/)'
}

function Get-PackageEntry([object]$entry) {
  if ($entry -is [string]) { return $entry }

  if ($entry -is [System.Collections.IDictionary] -and $entry.Contains("package")) {
    return [string]$entry["package"]
  }

  return $null
}

if (-not $Uninstall -and (-not (Test-Path -LiteralPath $manifestFile) -or -not (Test-Path -LiteralPath $entryFile))) {
  throw "plugin files not found: $pluginDir (need plugin.toml and init.js)"
}

if (Test-Path -LiteralPath $jsoncPath) {
  throw @"
Found $jsoncPath.
This installer only edits opencode.json, and an existing opencode.jsonc may take
precedence. Add this entry to the `plugins` array in that file by hand:

  "$((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/')"

Then re-run this installer (powershell or pwsh both work):
  powershell -File "$PSCommandPath"
"@
}

$pluginPath = (Resolve-Path -LiteralPath $pluginDir).Path -replace "\\", "/"
$normalizedPlugin = Normalize-PluginPath $pluginPath
$pluginLeaf = Split-Path -Leaf (Resolve-Path -LiteralPath $pluginDir).Path

New-Item -ItemType Directory -Force -Path $configDir | Out-Null

$config = $null

if (Test-Path -LiteralPath $configPath) {
  $raw = Read-Utf8Text $configPath

  try {
    $config = ConvertFrom-JsonHashtable $raw
  } catch {
    throw "Could not parse $configPath as JSON. Add this path to `plugins` by hand instead: $pluginPath"
  }

  $backup = "$configPath.bak"
  if (-not (Test-Path -LiteralPath $backup)) {
    Copy-Item -LiteralPath $configPath -Destination $backup
    Write-Host "Backed up existing config to $backup"
  }
}

if ($null -eq $config) {
  $config = [ordered]@{}
}

if (-not $config.Contains('$schema')) {
  $config['$schema'] = $schemaUrl
}

$existing = @()

if ($config.Contains("plugins") -and $null -ne $config["plugins"]) {
  $existing = @($config["plugins"])
}

$removedStale = New-Object System.Collections.Generic.List[string]

$kept = @(
  $existing | Where-Object {
    $value = Get-PackageEntry $_

    if ($null -eq $value) { return $true }
    if ((Normalize-PluginPath $value) -eq $normalizedPlugin) { return $false }

    # After the repository moves, the old absolute path stays in the config and
    # points at nothing. Drop that copy of this plugin (same directory name) so
    # it does not remain as a duplicate, broken entry.
    if ((Test-LocalPluginPath $value) -and
      -not (Test-Path -LiteralPath $value) -and
      ((Split-Path -Leaf $value) -eq $pluginLeaf)) {
      $removedStale.Add($value) | Out-Null
      return $false
    }

    return $true
  }
)

if ($Uninstall) {
  $config["plugins"] = $kept
  Write-Host "Removed from $configPath :"
  Write-Host "  $pluginPath"
} else {
  $config["plugins"] = @($kept + @($pluginPath))
  Write-Host "Added to $configPath :"
  Write-Host "  $pluginPath"
}

if ($removedStale.Count -gt 0) {
  Write-Host ""
  Write-Host "Removed stale entries for this plugin (path no longer exists):"
  $removedStale | ForEach-Object { Write-Host "  $_" }
}

$json = $config | ConvertTo-Json -Depth 100
Write-Utf8Text $configPath $json

Write-Host ""
Write-Host "Current plugins:"
if (@($config["plugins"]).Count -eq 0) {
  Write-Host "  (none)"
} else {
  @($config["plugins"]) | ForEach-Object { Write-Host "  $(Get-PackageEntry $_)" }
}

$missing = @(
  @($config["plugins"]) | Where-Object {
    $value = Get-PackageEntry $_

    if ($null -eq $value) { return $false }
    if ($value -notmatch "[\\/]" -and $value -notmatch "^\.") { return $false }

    return -not (Test-Path -LiteralPath $value)
  }
)

if ($missing.Count -gt 0) {
  Write-Host ""
  Write-Host "Warning: these plugin entries point at missing directories:" -ForegroundColor Yellow

  $missing | ForEach-Object { Write-Host "  $(Get-PackageEntry $_)" -ForegroundColor Yellow }

  Write-Host "Remove stale entries with -Uninstall after restoring the path, or edit $configPath." -ForegroundColor Yellow
}

Write-Host ""

if ($Uninstall) {
  Write-Host "Restart OpenCode Desktop to unload the plugin."
  exit 0
}

Write-Host "Next steps:"
Write-Host "  1. Run: opencode-cli.exe reload, then open Settings > Extensions > Plugins and"
Write-Host "     enable/trust Enter Newline if asked (use the plugin's Reload button if listed;"
Write-Host "     restart OpenCode Desktop if a new plugin does not appear)."
Write-Host "  2. Run: powershell -File `"$PSScriptRoot\verify.ps1`" -Deep"
Write-Host "     (PowerShell 7 users can substitute pwsh.)"
Write-Host ""
Write-Host "NOTE (Desktop 2.6.5+ including 2.6.7): native Prompt shortcuts run before plugin commands."
Write-Host "  To keep BOTH Enter and Shift+Enter newline: unbind prompt.submit, leave prompt.newline at"
Write-Host "  its default Shift+Enter, and keep this plugin enabled for Enter. Do NOT record Enter on"
Write-Host "  prompt.newline: Settings replaces the binding instead of adding an alternative key."
Write-Host "  Native-only alternative: set prompt.newline to Enter, unbind prompt.submit, and uninstall"
Write-Host "  this plugin (Shift+Enter will no longer be bound). See desktop/shared/plugins/enter-newline/README.md."
Write-Host ""
Write-Host "Expected behaviour in the prompt composer (Desktop 2.6.1 / 2.6.3):"
Write-Host "  Enter              newline (this plugin; rebindable in Shortcuts)"
Write-Host "  Shift+Enter        newline (native)"
Write-Host "  Ctrl+Enter         native alternate submit (opposite follow-up behaviour)"
Write-Host "  Alt+Enter          native queue-first while a turn is running"
Write-Host "  Alt+Shift+Enter    native in-place submit (Windows/Linux)"
Write-Host ""
Write-Host "The plugin adds only 'Insert newline' under Settings > Shortcuts (prompt)"
Write-Host "and appears under Settings > Extensions > Plugins."
