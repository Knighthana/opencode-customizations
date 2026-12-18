# Optionally configures Windows Terminal to send the Kitty/CSI-u sequence for
# Ctrl+Enter (\u001b[13;5u), so OpenCode V2 TUI can distinguish Ctrl+Enter from
# Enter. Merges one action and one keybinding into Windows Terminal's
# settings.json, keeps all other settings, and backs up first.
#
#   powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1
#   pwsh        -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1
#   powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1 -Uninstall
#   powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1 -SettingsPath <settings.json>

[CmdletBinding()]
param(
  [switch]$Uninstall,
  [string]$SettingsPath
)

$ErrorActionPreference = 'Stop'

. (Join-Path (Split-Path -Parent $PSScriptRoot) '_compat.ps1')
. (Join-Path $PSScriptRoot '_common.ps1')

$settingsPath = Resolve-WtSettingsPath $SettingsPath
$backupPath = "$settingsPath.cli-tui-v2-keybinds.bak"
$statePath = "$settingsPath.cli-tui-v2-keybinds.state.json"

$state = $null
if (Test-Path -LiteralPath $statePath) {
  try {
    $state = ConvertFrom-JsonHashtable (Read-Utf8Text $statePath)
  }
  catch {
    throw "Could not parse $statePath. Remove it or restore Windows Terminal settings by hand: $($_.Exception.Message)"
  }
}

if ($Uninstall) {
  if (-not (Test-Path -LiteralPath $settingsPath)) {
    if (Test-Path -LiteralPath $statePath) {
      Remove-Item -LiteralPath $statePath -Force
      if (Test-Path -LiteralPath $backupPath) { Remove-Item -LiteralPath $backupPath -Force }
      Write-Host 'Windows Terminal settings not found; removed cli-tui-v2-keybinds state and backup.'
      return
    }
    Write-Host "No Windows Terminal settings file found at $settingsPath."
    return
  }

  $settings = Read-WtSettings $settingsPath
  $actions = @(Get-WtEntries $settings 'actions')
  $keybindings = @(Get-WtEntries $settings 'keybindings')

  $keptActions = @($actions | Where-Object { (Get-WtEntryId $_) -ne $script:WtActionId })
  $keptBindings = @($keybindings | Where-Object { (Get-WtEntryId $_) -ne $script:WtActionId })

  $restoredActions = @()
  if ($state -and $state.Contains('previousActions') -and $null -ne $state['previousActions']) {
    $restoredActions = @($state['previousActions'])
  }
  $restoredBindings = @()
  if ($state -and $state.Contains('previousBindings') -and $null -ne $state['previousBindings']) {
    $restoredBindings = @($state['previousBindings'])
  }

  if ($keptActions.Count -gt 0 -or $restoredActions.Count -gt 0) {
    $settings['actions'] = @($keptActions + $restoredActions)
  }
  elseif ($settings.Contains('actions')) {
    $settings.Remove('actions')
  }

  if ($keptBindings.Count -gt 0 -or $restoredBindings.Count -gt 0) {
    $settings['keybindings'] = @($keptBindings + $restoredBindings)
  }
  elseif ($settings.Contains('keybindings')) {
    $settings.Remove('keybindings')
  }

  Write-Utf8Text $settingsPath ($settings | ConvertTo-Json -Depth 100)

  if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
  if (Test-Path -LiteralPath $backupPath) { Remove-Item -LiteralPath $backupPath -Force }

  Write-Host "Removed Ctrl+Enter action from $settingsPath"
  Write-Host 'Removed cli-tui-v2-keybinds state and backup.'
  return
}

$settings = Read-WtSettings $settingsPath
$actions = @(Get-WtEntries $settings 'actions')
$keybindings = @(Get-WtEntries $settings 'keybindings')

if (-not (Test-Path -LiteralPath $backupPath)) {
  Copy-Item -LiteralPath $settingsPath -Destination $backupPath
  Write-Host "Backed up existing Windows Terminal settings to $backupPath"
}

$existingActions = @($actions | Where-Object { (Get-WtEntryId $_) -eq $script:WtActionId })
$existingBindings = @($keybindings | Where-Object { (Get-WtEntryId $_) -eq $script:WtActionId })

if (-not $state) {
  $state = [ordered]@{
    previousActions  = @($existingActions)
    previousBindings = @($existingBindings)
  }
  Write-Utf8Text $statePath ($state | ConvertTo-Json -Depth 100)
}

$otherCtrlEnter = @($keybindings | Where-Object {
    $entryId = Get-WtEntryId $_
    if ($entryId -eq $script:WtActionId) { return $false }
    if ($_ -isnot [System.Collections.IDictionary] -or -not $_.Contains('keys')) { return $false }
    return ([string]$_['keys'] -eq $script:WtKey)
  })

$keptActions = @($actions | Where-Object { (Get-WtEntryId $_) -ne $script:WtActionId })
$keptBindings = @($keybindings | Where-Object { (Get-WtEntryId $_) -ne $script:WtActionId })

$settings['actions'] = @($keptActions + @(New-WtActionEntry))
$settings['keybindings'] = @($keptBindings + @(New-WtKeybindingEntry))

Write-Utf8Text $settingsPath ($settings | ConvertTo-Json -Depth 100)

Write-Host "Installed Windows Terminal Ctrl+Enter action in $settingsPath"
Write-Host ("  action id: {0} -> sendInput {1}" -f $script:WtActionId, '\u001b[13;5u')
Write-Host ("  keybinding: {0}" -f $script:WtKey)

if ($otherCtrlEnter.Count -gt 0) {
  Write-Host ''
  Write-Host "Warning: another keybinding already uses $($script:WtKey): $((@($otherCtrlEnter | ForEach-Object { Get-WtEntryId $_ })) -join ', ')"
  Write-Host 'The new binding is appended after it; check Windows Terminal if Ctrl+Enter behaves unexpectedly.'
}

Write-Host ''
Write-Host 'Windows Terminal reloads settings.json automatically. This keybinding is global to Windows Terminal.'
