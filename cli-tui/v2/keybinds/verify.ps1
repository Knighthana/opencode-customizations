# Checks the OpenCode V2 TUI keybind template and the global terminal client
# configuration (~/.config/opencode/cli.json).
# Note: the V2 mapping is based on V2 docs/CLI schema and has not been
# validated on a V2 TUI; this checks config structure only.
#
#   powershell -File .\cli-tui\v2\keybinds\verify.ps1
#   powershell -File .\cli-tui\v2\keybinds\verify.ps1 -Deep
#   powershell -File .\cli-tui\v2\keybinds\verify.ps1 -ConfigDir <dir>

[CmdletBinding()]
param(
  [switch]$Deep,
  [string]$ConfigDir
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$templatePath = Join-Path $PSScriptRoot 'cli.json'
$schemaUrl = 'https://opencode.ai/v2/cli.json'
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path (Join-Path $HOME '.config') 'opencode' }
$configPath = Join-Path $configDir 'cli.json'
$legacyTui = Join-Path $configDir 'tui.json'
$legacyTuiJsonc = Join-Path $configDir 'tui.jsonc'

$legacyNames = @(
  'input_submit', 'input_newline', 'input_line_home', 'input_line_end',
  'input_buffer_home', 'input_buffer_end', 'input_select_line_home',
  'input_select_line_end', 'input_select_buffer_home', 'input_select_buffer_end',
  'messages_first', 'messages_last'
)

$checks = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
  $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}

function Get-ValueText([object]$Value) {
  if ($Value -is [string]) { return $Value }
  if ($null -eq $Value) { return 'null' }
  return ($Value | ConvertTo-Json -Compress -Depth 20)
}

function Test-Keybind([object]$Keybinds, [string]$Key, [string]$ExpectedValue) {
  if ($null -eq $Keybinds -or -not ($Keybinds -is [System.Collections.IDictionary])) { return $false }
  if (-not $Keybinds.Contains($Key)) { return $false }
  return ((Get-ValueText $Keybinds[$Key]) -eq $ExpectedValue)
}

$template = $null
$templateKeybinds = $null

Add-Check 'template cli.json present' (Test-Path -LiteralPath $templatePath) $templatePath

if (Test-Path -LiteralPath $templatePath) {
  try {
    $template = ConvertFrom-JsonHashtable (Read-Utf8Text $templatePath)
    Add-Check 'template parses as JSON object' ($template -is [System.Collections.IDictionary]) ''
  }
  catch {
    Add-Check 'template parses as JSON object' $false $_.Exception.Message
  }
}

if ($template -is [System.Collections.IDictionary]) {
  Add-Check 'template schema is V2' ($template.Contains('$schema') -and [string]$template['$schema'] -eq $schemaUrl) ([string]$template['$schema'])

  if ($template.Contains('keybinds') -and $template['keybinds'] -is [System.Collections.IDictionary]) {
    $templateKeybinds = $template['keybinds']
    Add-Check 'template keybinds is an object' $true ''
  }
  else {
    Add-Check 'template keybinds is an object' $false ''
  }
}

if ($templateKeybinds -is [System.Collections.IDictionary]) {
  Add-Check 'input.submit is ctrl+return' (Test-Keybind $templateKeybinds 'input.submit' 'ctrl+return') (Get-ValueText $templateKeybinds['input.submit'])
  Add-Check 'input.newline is return,shift+return,alt+return,ctrl+j' (Test-Keybind $templateKeybinds 'input.newline' 'return,shift+return,alt+return,ctrl+j') (Get-ValueText $templateKeybinds['input.newline'])
  Add-Check 'Home/End move by line' ((Test-Keybind $templateKeybinds 'input.line.home' 'home') -and (Test-Keybind $templateKeybinds 'input.line.end' 'end')) ''
  Add-Check 'Ctrl+A/E move by buffer' ((Test-Keybind $templateKeybinds 'input.buffer.home' 'ctrl+a') -and (Test-Keybind $templateKeybinds 'input.buffer.end' 'ctrl+e')) ''
  Add-Check 'Shift+Home/End select by line' ((Test-Keybind $templateKeybinds 'input.select.line.home' 'shift+home') -and (Test-Keybind $templateKeybinds 'input.select.line.end' 'shift+end')) ''
  Add-Check 'Ctrl+Shift+A/E select by buffer' ((Test-Keybind $templateKeybinds 'input.select.buffer.home' 'ctrl+shift+a') -and (Test-Keybind $templateKeybinds 'input.select.buffer.end' 'ctrl+shift+e')) ''
  Add-Check 'session first/last avoid Home/End' ((Test-Keybind $templateKeybinds 'session.first' 'ctrl+g') -and (Test-Keybind $templateKeybinds 'session.last' 'ctrl+alt+g')) ''
  Add-Check 'template omits default-only dialog overrides' (-not $templateKeybinds.Contains('dialog.select.home') -and -not $templateKeybinds.Contains('dialog.select.end')) ''

  $legacyFound = @($templateKeybinds.Keys | Where-Object { $legacyNames -contains [string]$_ })
  Add-Check 'template has no legacy V1 keybind names' ($legacyFound.Count -eq 0) ($legacyFound -join ', ')

  if ($Deep) {
    $badIds = @($templateKeybinds.Keys | Where-Object { [string]$_ -notmatch '^[a-z0-9-]+(\.[a-z0-9_-]+)+$' })
    Add-Check 'template uses dot-separated V2 command IDs' ($badIds.Count -eq 0) ($badIds -join ', ')
  }
}

$config = $null
$configKeybinds = $null
$configExists = Test-Path -LiteralPath $configPath

if ($configExists) {
  try {
    $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
    Add-Check 'cli.json parses as JSON object' ($config -is [System.Collections.IDictionary]) ''
  }
  catch {
    Add-Check 'cli.json parses as JSON object' $false $_.Exception.Message
  }
}

if ($config -is [System.Collections.IDictionary]) {
  Add-Check 'cli.json schema is V2' ($config.Contains('$schema') -and [string]$config['$schema'] -eq $schemaUrl) ([string]$config['$schema'])

  if ($config.Contains('keybinds') -and $config['keybinds'] -is [System.Collections.IDictionary]) {
    $configKeybinds = $config['keybinds']
    Add-Check 'cli.json keybinds is an object' $true ''
  }
  else {
    Add-Check 'cli.json keybinds is an object' $false ''
  }
}

if ($configKeybinds -is [System.Collections.IDictionary] -and $templateKeybinds -is [System.Collections.IDictionary]) {
  $mismatches = New-Object System.Collections.Generic.List[string]
  foreach ($key in $templateKeybinds.Keys) {
    if (-not (Test-Keybind $configKeybinds $key (Get-ValueText $templateKeybinds[$key]))) {
      $mismatches.Add([string]$key) | Out-Null
    }
  }
  Add-Check 'installed managed keybinds match template' ($mismatches.Count -eq 0) ($mismatches -join ', ')

  $legacyInConfig = @($configKeybinds.Keys | Where-Object { $legacyNames -contains [string]$_ })
  Add-Check 'cli.json has no legacy V1 keybind names' ($legacyInConfig.Count -eq 0) ($legacyInConfig -join ', ')
}

Write-Host 'OpenCode V2 CLI/TUI keybinds verification'
Write-Host ''
foreach ($check in $checks) {
  Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
  if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}

if (Test-Path -LiteralPath $legacyTuiJsonc) {
  Write-Host ''
  Write-Host "Note: $legacyTuiJsonc is not read by OpenCode V2; cli.json is authoritative."
}
if (Test-Path -LiteralPath $legacyTui) {
  Write-Host ''
  Write-Host "Note: legacy $legacyTui is only a migration source when cli.json is absent; cli.json is authoritative."
}

$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0 -and -not $configExists) {
  Write-Host ("SKIP: cli.json is not installed at {0}. Run install.ps1 first." -f $configPath)
  exit 0
}
if ($failed.Count -eq 0) {
  Write-Host 'All checks passed.'
  exit 0
}
Write-Host ("{0} check(s) failed." -f $failed.Count)
exit 1
