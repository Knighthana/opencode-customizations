# Installer / rollback tests for cli-tui/v1/keybinds.
# Uses a temporary config directory and a temporary Windows Terminal settings
# file, so it never touches the real config or Windows Terminal settings.
#
#   powershell -File .\cli-tui\v1\keybinds\tests\test.ps1
#   pwsh        -File .\cli-tui\v1\keybinds\tests\test.ps1

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$entryDir = Split-Path -Parent $PSScriptRoot
$compat = Join-Path $entryDir '_compat.ps1'
. $compat

$install = Join-Path $entryDir 'install.ps1'
$verify = Join-Path $entryDir 'verify.ps1'
$wtInstall = Join-Path $entryDir 'windows-terminal\install.ps1'
$wtVerify = Join-Path $entryDir 'windows-terminal\verify.ps1'
$templatePath = Join-Path $entryDir 'tui.jsonc'

$root = Join-Path ([IO.Path]::GetTempPath()) ('cli-tui-v1-keybinds-test-' + [Guid]::NewGuid().ToString('N'))
$configDir = Join-Path $root 'config'
$wtDir = Join-Path $root 'wt'
$wtSettingsPath = Join-Path $wtDir 'settings.json'
New-Item -ItemType Directory -Force -Path $configDir, $wtDir | Out-Null

$configPath = Join-Path $configDir 'tui.jsonc'
$backupPath = Join-Path $configDir 'tui.jsonc.cli-tui-v1-keybinds.bak'
$statePath = Join-Path $configDir 'cli-tui-v1-keybinds.state.json'
$wtBackupPath = "$wtSettingsPath.cli-tui-v1-keybinds.bak"
$wtStatePath = "$wtSettingsPath.cli-tui-v1-keybinds.state.json"

$passed = 0
$failed = 0

function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
  if ($Ok) {
    $script:passed++
    Write-Host ("PASS  {0}" -f $Name)
  }
  else {
    $script:failed++
    Write-Host ("FAIL  {0} {1}" -f $Name, $Detail)
  }
}

function Read-Json([string]$Path) {
  return ConvertFrom-JsonHashtable (Read-Utf8Text $Path)
}

function Get-WtEntriesForTest([object]$Settings, [string]$Name) {
  if (-not $Settings.Contains($Name) -or $null -eq $Settings[$Name]) { return @() }
  $value = $Settings[$Name]
  if ($value -is [System.Collections.IDictionary]) { return @($value) }
  return @($value)
}

function Get-WtEntryById([object]$Settings, [string]$Name, [string]$Id) {
  $entries = @(Get-WtEntriesForTest $Settings $Name)
  return @($entries | Where-Object {
      $_ -is [System.Collections.IDictionary] -and $_.Contains('id') -and [string]$_['id'] -eq $Id
    })
}

try {
  # --- Template -----------------------------------------------------------
  $template = Read-Json $templatePath
  $templateKb = $template['keybinds']
  Check 'template uses V1 schema' ([string]$template['$schema'] -eq 'https://opencode.ai/tui.json')
  Check 'template maps Ctrl+Enter to submit' ([string]$templateKb['input_submit'] -eq 'ctrl+return')
  Check 'template maps Enter to newline' ([string]$templateKb['input_newline'] -eq 'return,shift+return,alt+return,ctrl+j')
  Check 'template sets Home/End line navigation' ([string]$templateKb['input_line_home'] -eq 'home' -and [string]$templateKb['input_line_end'] -eq 'end')
  Check 'template sets Ctrl+A/E buffer navigation' ([string]$templateKb['input_buffer_home'] -eq 'ctrl+a' -and [string]$templateKb['input_buffer_end'] -eq 'ctrl+e')
  Check 'template sets messages_first/last' ([string]$templateKb['messages_first'] -eq 'ctrl+g' -and [string]$templateKb['messages_last'] -eq 'ctrl+alt+g')
  Check 'template sets dialog Home/End' ([string]$templateKb['dialog.select.home'] -eq 'home' -and [string]$templateKb['dialog.select.end'] -eq 'end')
  $v2Names = @('input.submit', 'input.newline', 'input.line.home', 'input.buffer.home', 'session.first', 'session.last')
  $v2InTemplate = @($templateKb.Keys | Where-Object { $v2Names -contains [string]$_ })
  Check 'template has no V2 dotted key names' ($v2InTemplate.Count -eq 0)

  # --- tui.jsonc install / verify / reinstall / uninstall ----------------
  $initial = [ordered]@{
    theme    = [ordered]@{ name = 'tokyonight'; mode = 'dark' }
    keybinds = [ordered]@{
      'app.debug'    = 'ctrl+shift+d'
      'input_submit' = 'alt+return'
      'custom.keep'  = 'ctrl+alt+z'
    }
  }
  Write-Utf8Text $configPath ($initial | ConvertTo-Json -Depth 20)

  & $install -ConfigDir $configDir | Out-Null

  $installed = Read-Json $configPath
  Check 'install sets V1 schema' ([string]$installed['$schema'] -eq 'https://opencode.ai/tui.json')
  Check 'install keeps unrelated top-level settings' ($installed['theme']['name'] -eq 'tokyonight' -and $installed['theme']['mode'] -eq 'dark')
  Check 'install keeps unrelated keybinds' ([string]$installed['keybinds']['app.debug'] -eq 'ctrl+shift+d' -and [string]$installed['keybinds']['custom.keep'] -eq 'ctrl+alt+z')

  $mismatch = @()
  foreach ($key in $templateKb.Keys) {
    if (-not $installed['keybinds'].Contains($key) -or [string]$installed['keybinds'][$key] -ne [string]$templateKb[$key]) {
      $mismatch += [string]$key
    }
  }
  Check 'install writes all managed keybinds' ($mismatch.Count -eq 0) ($mismatch -join ', ')
  Check 'install creates config backup' (Test-Path -LiteralPath $backupPath)
  Check 'backup preserves pre-install config' ((Read-Json $backupPath)['keybinds']['input_submit'] -eq 'alt+return')
  Check 'install creates state file' (Test-Path -LiteralPath $statePath)
  $state = Read-Json $statePath
  Check 'state records previous input_submit' ($state['previous']['input_submit']['present'] -eq $true -and $state['previous']['input_submit']['value'] -eq 'alt+return')
  Check 'state records previously absent key' ($state['previous']['input_newline']['present'] -eq $false)

  $verifyOut = & $verify -ConfigDir $configDir -Deep *>&1 | Out-String
  Check 'verify passes after install' ($LASTEXITCODE -eq 0) $verifyOut.Trim()

  $backupBefore = Read-Utf8Text $backupPath
  & $install -ConfigDir $configDir | Out-Null
  Check 'reinstall preserves first config backup' ((Read-Utf8Text $backupPath) -eq $backupBefore)
  $stateAgain = Read-Json $statePath
  Check 'reinstall preserves previous snapshot' ($stateAgain['previous']['input_submit']['value'] -eq 'alt+return')

  & $install -ConfigDir $configDir -Uninstall | Out-Null
  $rolled = Read-Json $configPath
  Check 'uninstall restores previous input_submit' ([string]$rolled['keybinds']['input_submit'] -eq 'alt+return')
  $leftover = @($templateKb.Keys | Where-Object { $_ -ne 'input_submit' -and $rolled['keybinds'].Contains($_) })
  Check 'uninstall removes previously absent managed keys' ($leftover.Count -eq 0) ($leftover -join ', ')
  Check 'uninstall keeps unrelated settings' ($rolled['theme']['name'] -eq 'tokyonight' -and [string]$rolled['keybinds']['app.debug'] -eq 'ctrl+shift+d' -and [string]$rolled['keybinds']['custom.keep'] -eq 'ctrl+alt+z')
  Check 'uninstall removes state and backup' (-not (Test-Path -LiteralPath $statePath) -and -not (Test-Path -LiteralPath $backupPath))

  & $install -ConfigDir $configDir -Uninstall | Out-Null
  Check 'second uninstall is safe' ((Read-Json $configPath)['theme']['name'] -eq 'tokyonight')

  Remove-Item -LiteralPath $configPath -Force
  & $install -ConfigDir $configDir | Out-Null
  Check 'fresh install creates tui.jsonc' (Test-Path -LiteralPath $configPath)
  Check 'fresh install has no backup when tui.jsonc did not exist' (-not (Test-Path -LiteralPath $backupPath))
  & $install -ConfigDir $configDir -Uninstall | Out-Null
  Check 'fresh uninstall removes tui.jsonc created by installer' (-not (Test-Path -LiteralPath $configPath))

  $verifyOut = & $verify -ConfigDir $configDir *>&1 | Out-String
  Check 'verify skips without installed tui.jsonc' ($LASTEXITCODE -eq 0 -and $verifyOut -match '(?m)^SKIP:' -and $verifyOut -notmatch '\[FAIL\]') $verifyOut.Trim()

  Write-Utf8Text $configPath '{"$schema":"https://opencode.ai/tui.json","keybinds":{}}'
  $verifyBadOut = & $verify -ConfigDir $configDir *>&1 | Out-String
  Check 'verify fails for installed incomplete tui.jsonc' ($LASTEXITCODE -ne 0 -and $verifyBadOut -match '\[FAIL\]') $verifyBadOut.Trim()
  Remove-Item -LiteralPath $configPath -Force

  # --- Windows Terminal settings install / verify / uninstall ------------
  $wtInitial = [ordered]@{
    '$schema'    = 'https://aka.ms/terminal-profiles-schema'
    profiles     = [ordered]@{ defaults = [ordered]@{ opacity = 87 } }
    actions      = @(
      [ordered]@{ command = [ordered]@{ action = 'sendInput'; input = 'x' }; id = 'User.keep' }
    )
    keybindings  = @(
      [ordered]@{ keys = 'ctrl+c'; id = 'Terminal.CopyToClipboard' }
    )
  }
  Write-Utf8Text $wtSettingsPath ($wtInitial | ConvertTo-Json -Depth 20)

  $wtSkipOut = & $wtVerify -SettingsPath $wtSettingsPath *>&1 | Out-String
  Check 'Windows Terminal verify skips when action is not installed' ($LASTEXITCODE -eq 0 -and $wtSkipOut -match '(?m)^SKIP:' -and $wtSkipOut -notmatch '\[FAIL\]') $wtSkipOut.Trim()

  & $wtInstall -SettingsPath $wtSettingsPath | Out-Null

  $wtInstalled = Read-Json $wtSettingsPath
  $actions = @(Get-WtEntryById $wtInstalled 'actions' 'User.sendInput.CtrlEnter')
  $bindings = @(Get-WtEntryById $wtInstalled 'keybindings' 'User.sendInput.CtrlEnter')
  $expectedSequence = "$([char]27)[13;5u"
  Check 'Windows Terminal action installed' ($actions.Count -eq 1 -and $actions[0]['command']['action'] -eq 'sendInput' -and [string]$actions[0]['command']['input'] -eq $expectedSequence)
  Check 'Windows Terminal ctrl+enter binding installed' ($bindings.Count -eq 1 -and [string]$bindings[0]['keys'] -eq 'ctrl+enter')
  Check 'Windows Terminal unrelated settings preserved' ((@(Get-WtEntryById $wtInstalled 'actions' 'User.keep')).Count -eq 1 -and (@(Get-WtEntryById $wtInstalled 'keybindings' 'Terminal.CopyToClipboard')).Count -eq 1 -and $wtInstalled['profiles']['defaults']['opacity'] -eq 87)
  Check 'Windows Terminal backup created' (Test-Path -LiteralPath $wtBackupPath)
  Check 'Windows Terminal state created' (Test-Path -LiteralPath $wtStatePath)

  $wtVerifyOut = & $wtVerify -SettingsPath $wtSettingsPath *>&1 | Out-String
  Check 'Windows Terminal verify passes after install' ($LASTEXITCODE -eq 0) $wtVerifyOut.Trim()

  $wtBackupBefore = Read-Utf8Text $wtBackupPath
  & $wtInstall -SettingsPath $wtSettingsPath | Out-Null
  Check 'Windows Terminal reinstall preserves backup' ((Read-Utf8Text $wtBackupPath) -eq $wtBackupBefore)
  $wtAgain = Read-Json $wtSettingsPath
  Check 'Windows Terminal reinstall has no duplicates' ((@(Get-WtEntryById $wtAgain 'actions' 'User.sendInput.CtrlEnter')).Count -eq 1 -and (@(Get-WtEntryById $wtAgain 'keybindings' 'User.sendInput.CtrlEnter')).Count -eq 1)

  & $wtInstall -SettingsPath $wtSettingsPath -Uninstall | Out-Null
  $wtRolled = Read-Json $wtSettingsPath
  Check 'Windows Terminal uninstall removes action and binding' ((@(Get-WtEntryById $wtRolled 'actions' 'User.sendInput.CtrlEnter')).Count -eq 0 -and (@(Get-WtEntryById $wtRolled 'keybindings' 'User.sendInput.CtrlEnter')).Count -eq 0)
  Check 'Windows Terminal uninstall keeps unrelated settings' ((@(Get-WtEntryById $wtRolled 'actions' 'User.keep')).Count -eq 1 -and (@(Get-WtEntryById $wtRolled 'keybindings' 'Terminal.CopyToClipboard')).Count -eq 1)
  Check 'Windows Terminal uninstall removes state and backup' (-not (Test-Path -LiteralPath $wtStatePath) -and -not (Test-Path -LiteralPath $wtBackupPath))

  $wtSkipOut = & $wtVerify -SettingsPath $wtSettingsPath *>&1 | Out-String
  Check 'Windows Terminal verify skips after uninstall' ($LASTEXITCODE -eq 0 -and $wtSkipOut -match '(?m)^SKIP:' -and $wtSkipOut -notmatch '\[FAIL\]') $wtSkipOut.Trim()

  & $wtInstall -SettingsPath $wtSettingsPath -Uninstall | Out-Null
  Check 'Windows Terminal second uninstall is safe' ((@(Get-WtEntryById (Read-Json $wtSettingsPath) 'actions' 'User.keep')).Count -eq 1)

  # Existing action with the same id is restored on uninstall.
  $wtPreexisting = [ordered]@{
    actions = @(
      [ordered]@{ command = [ordered]@{ action = 'sendInput'; input = 'old' }; id = 'User.sendInput.CtrlEnter' }
    )
    keybindings = @(
      [ordered]@{ keys = 'ctrl+alt+enter'; id = 'User.sendInput.CtrlEnter' }
    )
  }
  Write-Utf8Text $wtSettingsPath ($wtPreexisting | ConvertTo-Json -Depth 20)
  $wtWrongOut = & $wtVerify -SettingsPath $wtSettingsPath *>&1 | Out-String
  Check 'Windows Terminal verify fails for installed wrong action' ($LASTEXITCODE -ne 0 -and $wtWrongOut -match '\[FAIL\]') $wtWrongOut.Trim()
  & $wtInstall -SettingsPath $wtSettingsPath | Out-Null
  $wtReplaced = Read-Json $wtSettingsPath
  $replacedAction = @(Get-WtEntryById $wtReplaced 'actions' 'User.sendInput.CtrlEnter')
  Check 'Windows Terminal replaces same-id action' ($replacedAction.Count -eq 1 -and [string]$replacedAction[0]['command']['input'] -eq $expectedSequence)
  & $wtInstall -SettingsPath $wtSettingsPath -Uninstall | Out-Null
  $wtRestored = Read-Json $wtSettingsPath
  $restoredAction = @(Get-WtEntryById $wtRestored 'actions' 'User.sendInput.CtrlEnter')
  $restoredBinding = @(Get-WtEntryById $wtRestored 'keybindings' 'User.sendInput.CtrlEnter')
  Check 'Windows Terminal uninstall restores previous same-id action' ($restoredAction.Count -eq 1 -and [string]$restoredAction[0]['command']['input'] -eq 'old')
  Check 'Windows Terminal uninstall restores previous same-id binding' ($restoredBinding.Count -eq 1 -and [string]$restoredBinding[0]['keys'] -eq 'ctrl+alt+enter')
}
finally {
  Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
