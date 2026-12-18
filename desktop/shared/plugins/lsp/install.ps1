# Installs (or uninstalls) the OpenCode V2 LSP server plugin in the global
# OpenCode configuration.
#
#   pwsh -File .\desktop\shared\plugins\lsp\install.ps1
#   pwsh -File .\desktop\shared\plugins\lsp\install.ps1 -Uninstall
#
# The plugin directory is referenced by absolute path, so edits here need no
# reinstall. Existing plugin options are preserved when reinstalling.

[CmdletBinding()]
param(
  [switch]$Uninstall
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "_compat.ps1")

$pluginDir = $PSScriptRoot
$pluginFile = Join-Path $pluginDir "index.ts"
$configDir = Join-Path $HOME ".config\opencode"
$configPath = Join-Path $configDir "opencode.json"
$jsoncPath = Join-Path $configDir "opencode.jsonc"
$schemaUrl = "https://opencode.ai/config.json"

function Normalize-PluginPath([string]$value) {
  if (-not $value) { return "" }

  return (($value -replace "\\", "/").TrimEnd("/")).ToLowerInvariant()
}

function Get-PackageEntry([object]$entry) {
  if ($entry -is [string]) { return $entry }

  if ($entry -is [System.Collections.IDictionary] -and $entry.Contains("package")) {
    return [string]$entry["package"]
  }

  return $null
}

if (-not $Uninstall -and -not (Test-Path -LiteralPath $pluginFile)) {
  throw "plugin file not found: $pluginFile"
}

if (Test-Path -LiteralPath $jsoncPath) {
  throw @"
Found $jsoncPath.
This installer only edits opencode.json, and an existing opencode.jsonc may take
precedence. Add this entry to the `plugins` array in that file by hand:

  "$((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/')"

Then run: pwsh -File "$PSCommandPath"
"@
}

$pluginPath = (Resolve-Path -LiteralPath $pluginDir).Path -replace "\\", "/"
$normalizedPlugin = Normalize-PluginPath $pluginPath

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

$previousOptions = $null

for ($i = 0; $i -lt $existing.Count; $i++) {
  $entry = $existing[$i]
  $value = Get-PackageEntry $entry

  if ($null -eq $value) { continue }
  if ((Normalize-PluginPath $value) -ne $normalizedPlugin) { continue }

  if ($entry -is [System.Collections.IDictionary] -and $entry.Contains("options")) {
    $previousOptions = $entry["options"]
  }
}

$pluginLeaf = Split-Path -Leaf (Resolve-Path -LiteralPath $pluginDir).Path
$removedStale = New-Object System.Collections.Generic.List[string]

$kept = @(
  $existing | Where-Object {
    $value = Get-PackageEntry $_

    if ($null -eq $value) { return $true }
    if ((Normalize-PluginPath $value) -eq $normalizedPlugin) { return $false }

    # Drop an old copy of this plugin left behind after the repository moved.
    if (($value -match '^(?:[A-Za-z]:[\\/]|\\\\|/)') -and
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
  $entry = if ($null -ne $previousOptions) {
    [ordered]@{
      package = $pluginPath
      options = $previousOptions
    }
  } else {
    $pluginPath
  }

  $config["plugins"] = @($kept + @($entry))
  Write-Host "Added to $configPath :"
  Write-Host "  $pluginPath"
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
  Write-Host "Reload OpenCode or run: opencode-cli.exe reload"
  exit 0
}

Write-Host "Next steps:"
Write-Host "  1. Run: opencode-cli.exe reload"
Write-Host "     (or press Ctrl+R in Desktop / restart OpenCode Desktop)"
Write-Host "  2. Check: powershell -File `"$PSScriptRoot\verify.ps1`""
Write-Host "     (PowerShell 7+ users can replace powershell with pwsh)"
Write-Host "  3. In a session, call the lsp_servers tool to see which language"
Write-Host "     servers are available and which are missing."
Write-Host ""
Write-Host "npm language servers are downloaded on demand through the Bun"
Write-Host "runtime bundled with OpenCode; native servers such as gopls and"
Write-Host "rust-analyzer need their normal toolchains. See README.md."
Write-Host ""
Write-Host "LSP is disabled by default because servers are arbitrary executables." -ForegroundColor Yellow
Write-Host "Enable it globally with `"lsp`": true in $configPath," -ForegroundColor Yellow
Write-Host "or with plugin option `"enabled`": true." -ForegroundColor Yellow
Write-Host "Project-level lsp config cannot enable it unless `"allowProjectConfig`": true is set." -ForegroundColor Yellow
