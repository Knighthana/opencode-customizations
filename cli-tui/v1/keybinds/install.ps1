# Installs (or uninstalls) the OpenCode V1 TUI keybind profile in the global
# V1 terminal client configuration (~/.config/opencode/tui.jsonc).
#
#   powershell -File .\cli-tui\v1\keybinds\install.ps1
#   pwsh        -File .\cli-tui\v1\keybinds\install.ps1
#   powershell -File .\cli-tui\v1\keybinds\install.ps1 -Uninstall
#
# Works on Windows PowerShell 5.1 and PowerShell 7+. Only the keybindings from
# the tui.jsonc next to this script are merged; unrelated settings and user
# keybinds are preserved. This is the V1 configuration: OpenCode V2 uses
# cli.json and ignores tui.jsonc.

[CmdletBinding()]
param(
  [switch]$Uninstall,
  [string]$ConfigDir
)

$ErrorActionPreference = 'Stop'

$compat = Join-Path $PSScriptRoot '_compat.ps1'
if (-not (Test-Path -LiteralPath $compat)) {
  throw "shared helper not found: $compat"
}
. $compat

$templatePath = Join-Path $PSScriptRoot 'tui.jsonc'
$schemaUrl = 'https://opencode.ai/tui.json'
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path (Join-Path $HOME '.config') 'opencode' }
$configPath = Join-Path $configDir 'tui.jsonc'
$v2Config = Join-Path $configDir 'cli.json'
$backupPath = Join-Path $configDir 'tui.jsonc.cli-tui-v1-keybinds.bak'
$statePath = Join-Path $configDir 'cli-tui-v1-keybinds.state.json'

function Get-ManagedKeys([object]$Template) {
  $keys = New-Object System.Collections.Generic.List[string]
  if ($Template.Contains('keybinds') -and $null -ne $Template['keybinds'] -and
    $Template['keybinds'] -is [System.Collections.IDictionary]) {
    foreach ($key in $Template['keybinds'].Keys) {
      $keys.Add([string]$key)
    }
  }
  return $keys
}

function Format-KeybindValue([object]$Value) {
  if ($Value -is [string]) { return $Value }
  if ($null -eq $Value) { return 'null' }
  return ($Value | ConvertTo-Json -Compress -Depth 20)
}

if (-not (Test-Path -LiteralPath $templatePath)) {
  throw "keybind template not found: $templatePath"
}

try {
  $template = ConvertFrom-JsonHashtable (Read-Utf8Text $templatePath)
}
catch {
  throw "Could not parse $templatePath as JSON: $($_.Exception.Message)"
}

$managedKeys = @(Get-ManagedKeys $template)
if ($managedKeys.Count -eq 0) {
  throw "keybind template has no keybinds: $templatePath"
}

function Read-ConfigFile([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return [ordered]@{} }
  try {
    $parsed = ConvertFrom-JsonHashtable (Read-Utf8Text $Path)
  }
  catch {
    throw "Could not parse $Path as JSON. Merge keybinds from $templatePath by hand."
  }
  if ($parsed -isnot [System.Collections.IDictionary]) {
    throw "$Path must contain a JSON object."
  }
  return $parsed
}

function Get-KeybindsTable([object]$Config, [bool]$Create) {
  if ($Config.Contains('keybinds') -and $null -ne $Config['keybinds']) {
    if ($Config['keybinds'] -isnot [System.Collections.IDictionary]) {
      throw "The keybinds value in $configPath must be a JSON object."
    }
    return $Config['keybinds']
  }
  if ($Create) {
    $table = [ordered]@{}
    $Config['keybinds'] = $table
    return $table
  }
  return [ordered]@{}
}

$state = $null
if (Test-Path -LiteralPath $statePath) {
  try {
    $state = ConvertFrom-JsonHashtable (Read-Utf8Text $statePath)
  }
  catch {
    throw "Could not parse $statePath. Remove it or restore tui.jsonc keybinds by hand: $($_.Exception.Message)"
  }
}

if ($Uninstall) {
  $configExisted = Test-Path -LiteralPath $configPath

  if (-not $configExisted -and -not $state) {
    Write-Host "No cli-tui-v1-keybinds installation found at $configPath."
    return
  }

  $config = Read-ConfigFile $configPath
  $keybinds = Get-KeybindsTable $config $false
  $previous = $null
  if ($state -and $state.Contains('previous') -and $state['previous'] -is [System.Collections.IDictionary]) {
    $previous = $state['previous']
  }

  foreach ($key in $managedKeys) {
    if ($previous -and $previous.Contains($key)) {
      $entry = $previous[$key]
      if ($entry['present']) {
        $keybinds[$key] = $entry['value']
      }
      elseif ($keybinds.Contains($key)) {
        $keybinds.Remove($key)
      }
      continue
    }

    # Without state (for example after a manual delete), only remove entries
    # that still match this template so user edits are not lost.
    if ($keybinds.Contains($key)) {
      $current = Format-KeybindValue $keybinds[$key]
      $expected = Format-KeybindValue $template['keybinds'][$key]
      if ($current -eq $expected) {
        $keybinds.Remove($key)
      }
    }
  }

  if ($keybinds.Count -eq 0) {
    if ($config.Contains('keybinds')) { $config.Remove('keybinds') }
  }

  $existedOriginally = if ($state -and $state.Contains('configExisted')) { [bool]$state['configExisted'] } else { $true }
  $remaining = @($config.Keys | Where-Object { $_ -ne '$schema' })

  if (-not $existedOriginally -and $remaining.Count -eq 0) {
    if (Test-Path -LiteralPath $configPath) { Remove-Item -LiteralPath $configPath -Force }
    Write-Host "Removed $configPath"
  }
  else {
    New-Item -ItemType Directory -Force -Path $configDir | Out-Null
    Write-Utf8Text $configPath ($config | ConvertTo-Json -Depth 100)
    Write-Host "Restored keybindings in $configPath"
  }

  if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
  if (Test-Path -LiteralPath $backupPath) { Remove-Item -LiteralPath $backupPath -Force }
  Write-Host 'Removed cli-tui-v1-keybinds state and backup.'
  return
}

$configExisted = Test-Path -LiteralPath $configPath
$config = Read-ConfigFile $configPath

New-Item -ItemType Directory -Force -Path $configDir | Out-Null

if ($configExisted -and -not (Test-Path -LiteralPath $backupPath)) {
  Copy-Item -LiteralPath $configPath -Destination $backupPath
  Write-Host "Backed up existing config to $backupPath"
}

$config['$schema'] = $schemaUrl
$keybinds = Get-KeybindsTable $config $true

if (-not $state) {
  $previous = [ordered]@{}
  foreach ($key in $managedKeys) {
    if ($keybinds.Contains($key)) {
      $previous[$key] = [ordered]@{
        present = $true
        value   = $keybinds[$key]
      }
    }
    else {
      $previous[$key] = [ordered]@{ present = $false }
    }
  }

  $state = [ordered]@{
    configExisted = $configExisted
    previous      = $previous
  }
  Write-Utf8Text $statePath ($state | ConvertTo-Json -Depth 100)
}

foreach ($key in $managedKeys) {
  $keybinds[$key] = $template['keybinds'][$key]
}

Write-Utf8Text $configPath ($config | ConvertTo-Json -Depth 100)

Write-Host "Installed V1 TUI keybinds to $configPath :"
foreach ($key in $managedKeys) {
  Write-Host ("  {0} = {1}" -f $key, (Format-KeybindValue $template['keybinds'][$key]))
}

if (Test-Path -LiteralPath (Join-Path $configDir 'tui.json')) {
  Write-Host ''
  Write-Host 'Note: tui.json also exists; V1 loads tui.json first and tui.jsonc after it, so these keybinds take precedence.'
}
if (Test-Path -LiteralPath $v2Config) {
  Write-Host ''
  Write-Host "Note: found V2 $v2Config. OpenCode V2 does not read tui.jsonc; install cli-tui/v2/keybinds for V2."
}
