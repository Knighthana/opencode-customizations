# Checks the OpenCode V1 TUI keybind template and the global V1 terminal
# client configuration (~/.config/opencode/tui.jsonc).
#
#   powershell -File .\cli-tui\v1\keybinds\verify.ps1
#   powershell -File .\cli-tui\v1\keybinds\verify.ps1 -Deep
#   powershell -File .\cli-tui\v1\keybinds\verify.ps1 -ConfigDir <dir>

[CmdletBinding()]
param(
  [switch]$Deep,
  [string]$ConfigDir
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$templatePath = Join-Path $PSScriptRoot 'tui.jsonc'
$schemaUrl = 'https://opencode.ai/tui.json'
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path (Join-Path $HOME '.config') 'opencode' }
$configPath = Join-Path $configDir 'tui.jsonc'
$v2Config = Join-Path $configDir 'cli.json'

$v2Names = @(
  'input.submit', 'input.newline', 'input.line.home', 'input.line.end',
  'input.buffer.home', 'input.buffer.end', 'input.select.line.home',
  'input.select.line.end', 'input.select.buffer.home', 'input.select.buffer.end',
  'session.first', 'session.last'
)

$expected = [ordered]@{
  'input_submit'              = 'ctrl+return'
  'input_newline'             = 'return,shift+return,alt+return,ctrl+j'
  'input_line_home'           = 'home'
  'input_line_end'            = 'end'
  'input_buffer_home'         = 'ctrl+a'
  'input_buffer_end'          = 'ctrl+e'
  'input_select_line_home'    = 'shift+home'
  'input_select_line_end'     = 'shift+end'
  'input_select_buffer_home'  = 'ctrl+shift+a'
  'input_select_buffer_end'   = 'ctrl+shift+e'
  'messages_first'            = 'ctrl+g'
  'messages_last'             = 'ctrl+alt+g'
  'dialog.select.home'        = 'home'
  'dialog.select.end'         = 'end'
}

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

function Test-ExpectedMap([object]$Keybinds) {
  if ($null -eq $Keybinds -or -not ($Keybinds -is [System.Collections.IDictionary])) { return @('keybinds object missing') }
  $bad = New-Object System.Collections.Generic.List[string]
  foreach ($key in $expected.Keys) {
    if (-not (Test-Keybind $Keybinds $key ([string]$expected[$key]))) {
      $bad.Add([string]$key) | Out-Null
    }
  }
  return @($bad)
}

$template = $null
$templateKeybinds = $null

Add-Check 'template tui.jsonc present' (Test-Path -LiteralPath $templatePath) $templatePath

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
  Add-Check 'template schema is V1' ($template.Contains('$schema') -and [string]$template['$schema'] -eq $schemaUrl) ([string]$template['$schema'])

  if ($template.Contains('keybinds') -and $template['keybinds'] -is [System.Collections.IDictionary]) {
    $templateKeybinds = $template['keybinds']
    Add-Check 'template keybinds is an object' $true ''
  }
  else {
    Add-Check 'template keybinds is an object' $false ''
  }
}

if ($templateKeybinds -is [System.Collections.IDictionary]) {
  $badTemplate = @(Test-ExpectedMap $templateKeybinds)
  Add-Check 'template matches V1 gist keybinds' ($badTemplate.Count -eq 0) ($badTemplate -join ', ')

  $v2InTemplate = @($templateKeybinds.Keys | Where-Object { $v2Names -contains [string]$_ })
  Add-Check 'template has no V2 dotted keybind names' ($v2InTemplate.Count -eq 0) ($v2InTemplate -join ', ')

  if ($Deep) {
    $extra = @($templateKeybinds.Keys | Where-Object { -not $expected.Contains([string]$_) })
    Add-Check 'template adds no unexpected keys' ($extra.Count -eq 0) ($extra -join ', ')
  }
}

$config = $null
$configKeybinds = $null
$configExists = Test-Path -LiteralPath $configPath

if ($configExists) {
  try {
    $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
    Add-Check 'tui.jsonc parses as JSON object' ($config -is [System.Collections.IDictionary]) ''
  }
  catch {
    Add-Check 'tui.jsonc parses as JSON object' $false $_.Exception.Message
  }
}

if ($config -is [System.Collections.IDictionary]) {
  Add-Check 'tui.jsonc schema is V1' ($config.Contains('$schema') -and [string]$config['$schema'] -eq $schemaUrl) ([string]$config['$schema'])

  if ($config.Contains('keybinds') -and $config['keybinds'] -is [System.Collections.IDictionary]) {
    $configKeybinds = $config['keybinds']
    Add-Check 'tui.jsonc keybinds is an object' $true ''
  }
  else {
    Add-Check 'tui.jsonc keybinds is an object' $false ''
  }
}

if ($configKeybinds -is [System.Collections.IDictionary]) {
  $mismatches = New-Object System.Collections.Generic.List[string]
  foreach ($key in $templateKeybinds.Keys) {
    if (-not (Test-Keybind $configKeybinds $key (Get-ValueText $templateKeybinds[$key]))) {
      $mismatches.Add([string]$key) | Out-Null
    }
  }
  Add-Check 'installed managed keybinds match template' ($mismatches.Count -eq 0) ($mismatches -join ', ')

  $v2InConfig = @($configKeybinds.Keys | Where-Object { $v2Names -contains [string]$_ })
  Add-Check 'tui.jsonc has no V2 dotted keybind names' ($v2InConfig.Count -eq 0) ($v2InConfig -join ', ')
}

Write-Host 'OpenCode V1 CLI/TUI keybinds verification'
Write-Host ''
foreach ($check in $checks) {
  Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
  if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}

if (Test-Path -LiteralPath $v2Config) {
  Write-Host ''
  Write-Host "Note: found V2 $v2Config. OpenCode V2 does not read tui.jsonc; use cli-tui/v2/keybinds for V2."
}

$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0 -and -not $configExists) {
  Write-Host ("SKIP: tui.jsonc is not installed at {0}. Run install.ps1 first." -f $configPath)
  exit 0
}
if ($failed.Count -eq 0) {
  Write-Host 'All checks passed.'
  exit 0
}
Write-Host ("{0} check(s) failed." -f $failed.Count)
exit 1
