# Shared helpers for the optional Windows Terminal Ctrl+Enter action scripts.
# Dot-source the parent entry's _compat.ps1 before this file.

$script:WtActionId = 'User.sendInput.CtrlEnter'
$script:WtKey = 'ctrl+enter'
$script:WtSequence = "$([char]27)[13;5u"
$script:WtActionName = 'Send Ctrl+Enter to OpenCode'

function Resolve-WtSettingsPath([string]$ExplicitPath) {
  if ($ExplicitPath) { return $ExplicitPath }

  if (-not $env:LOCALAPPDATA) {
    throw 'LOCALAPPDATA is not set. Pass -SettingsPath <settings.json>.'
  }

  $candidates = @(
    (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json'),
    (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'),
    (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json')
  )

  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath $candidate) { return $candidate }
  }

  throw 'Windows Terminal settings.json was not found. Pass -SettingsPath <settings.json> or add the action by hand (see README).'
}

function Read-WtSettings([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) {
    throw "Windows Terminal settings file not found: $Path"
  }

  try {
    $settings = ConvertFrom-JsonHashtable (Read-Utf8Text $Path)
  }
  catch {
    throw "Could not parse $Path. If it contains comments or trailing commas, add the action manually (see README): $($_.Exception.Message)"
  }

  if ($settings -isnot [System.Collections.IDictionary]) {
    throw "$Path must contain a JSON object."
  }

  return $settings
}

function Get-WtEntries([object]$Settings, [string]$Name) {
  if (-not $Settings.Contains($Name) -or $null -eq $Settings[$Name]) { return @() }

  $value = $Settings[$Name]
  if ($value -is [System.Collections.IDictionary]) { return @($value) }
  if ($value -is [string] -or -not ($value -is [System.Collections.IEnumerable])) {
    throw "The '$Name' value in Windows Terminal settings must be an array."
  }
  return @($value)
}

function Get-WtEntryId([object]$Entry) {
  if ($Entry -is [System.Collections.IDictionary] -and $Entry.Contains('id')) {
    return [string]$Entry['id']
  }
  return ''
}

function New-WtActionEntry {
  return [ordered]@{
    command = [ordered]@{
      action = 'sendInput'
      input  = $script:WtSequence
    }
    id      = $script:WtActionId
    name    = $script:WtActionName
  }
}

function New-WtKeybindingEntry {
  return [ordered]@{
    keys = $script:WtKey
    id   = $script:WtActionId
  }
}
