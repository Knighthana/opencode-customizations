# Checks that Windows Terminal's settings.json contains the Ctrl+Enter
# sendInput action used by the OpenCode V1 TUI keybind profile.
#
#   powershell -File .\cli-tui\v1\keybinds\windows-terminal\verify.ps1
#   powershell -File .\cli-tui\v1\keybinds\windows-terminal\verify.ps1 -SettingsPath <settings.json>

[CmdletBinding()]
param(
  [switch]$Deep,
  [string]$SettingsPath
)

$ErrorActionPreference = 'Stop'

. (Join-Path (Split-Path -Parent $PSScriptRoot) '_compat.ps1')
. (Join-Path $PSScriptRoot '_common.ps1')

$checks = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
  $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}

$resolvedSettingsPath = $null
$settingsMissing = $false
$skipReason = ''
try {
  $resolvedSettingsPath = Resolve-WtSettingsPath $SettingsPath
}
catch {
  if ($SettingsPath) {
    Add-Check 'Windows Terminal settings.json present' $false $_.Exception.Message
  }
  else {
    $settingsMissing = $true
    $skipReason = $_.Exception.Message
  }
}

if (-not $settingsMissing -and $resolvedSettingsPath -and -not (Test-Path -LiteralPath $resolvedSettingsPath)) {
  if ($SettingsPath) {
    Add-Check 'Windows Terminal settings.json present' $false $resolvedSettingsPath
  }
  else {
    $settingsMissing = $true
    $skipReason = "Windows Terminal settings.json was not found: $resolvedSettingsPath"
  }
}

$settings = $null
if (-not $settingsMissing -and $resolvedSettingsPath -and (Test-Path -LiteralPath $resolvedSettingsPath)) {
  Add-Check 'Windows Terminal settings.json present' $true $resolvedSettingsPath
  try {
    $settings = Read-WtSettings $resolvedSettingsPath
    Add-Check 'settings.json parses as JSON object' $true ''
  }
  catch {
    Add-Check 'settings.json parses as JSON object' $false $_.Exception.Message
  }
}

$actionNotInstalled = $false
if ($settings -is [System.Collections.IDictionary]) {
  $actions = @(Get-WtEntries $settings 'actions')
  $keybindings = @(Get-WtEntries $settings 'keybindings')

  $matchedActions = @($actions | Where-Object { (Get-WtEntryId $_) -eq $script:WtActionId })
  $matchedBindings = @($keybindings | Where-Object { (Get-WtEntryId $_) -eq $script:WtActionId })
  if ($matchedActions.Count -eq 0 -and $matchedBindings.Count -eq 0) {
    $actionNotInstalled = $true
  }
  else {
    $actionOk = $false
    if ($matchedActions.Count -eq 1 -and $matchedActions[0] -is [System.Collections.IDictionary]) {
      $entry = $matchedActions[0]
      if ($entry.Contains('command') -and $entry['command'] -is [System.Collections.IDictionary]) {
        $command = $entry['command']
        if ($command.Contains('action') -and [string]$command['action'] -eq 'sendInput' -and
          $command.Contains('input') -and [string]$command['input'] -eq $script:WtSequence) {
          $actionOk = $true
        }
      }
    }
    Add-Check 'sendInput action uses Ctrl+Enter CSI-u sequence' $actionOk $script:WtActionId

    $bindingOk = $false
    if ($matchedBindings.Count -eq 1 -and $matchedBindings[0] -is [System.Collections.IDictionary]) {
      $entry = $matchedBindings[0]
      if ($entry.Contains('keys') -and [string]$entry['keys'] -eq $script:WtKey) {
        $bindingOk = $true
      }
    }
    Add-Check 'ctrl+enter is bound to the action' $bindingOk $script:WtKey

    $collisions = @($keybindings | Where-Object {
        $entryId = Get-WtEntryId $_
        if ($entryId -eq $script:WtActionId) { return $false }
        if ($_ -isnot [System.Collections.IDictionary] -or -not $_.Contains('keys')) { return $false }
        return ([string]$_['keys'] -eq $script:WtKey)
      })
    Add-Check 'no other action claims ctrl+enter' ($collisions.Count -eq 0) ((@($collisions | ForEach-Object { Get-WtEntryId $_ })) -join ', ')
  }
}

Write-Host 'Windows Terminal Ctrl+Enter verification (V1)'
Write-Host ''
if ($settingsMissing) {
  Write-Host ("SKIP: {0}" -f $skipReason)
  exit 0
}
foreach ($check in $checks) {
  Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
  if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}

$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($actionNotInstalled -and $failed.Count -eq 0) {
  Write-Host ("SKIP: Windows Terminal Ctrl+Enter action is not installed in {0}." -f $resolvedSettingsPath)
  exit 0
}
if ($failed.Count -eq 0) {
  Write-Host 'All checks passed.'
  exit 0
}
Write-Host ("{0} check(s) failed." -f $failed.Count)
exit 1
