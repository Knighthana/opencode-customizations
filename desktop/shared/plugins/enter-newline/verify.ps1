# Checks that the OpenCode Desktop Rune/Psychoscript plugin files are intact
# and that the global config points at this directory.
#   powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
[CmdletBinding()]
param([switch]$Deep)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_compat.ps1')

$pluginDir = $PSScriptRoot
$manifest = Join-Path $pluginDir 'plugin.toml'
$entry = Join-Path $pluginDir 'init.js'
$configPath = Join-Path $HOME '.config\opencode\opencode.json'
$desktopRoot = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'
$checks = New-Object System.Collections.Generic.List[object]
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') { $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail }) }

Add-Check 'Desktop installed' ((Test-Path -LiteralPath (Join-Path $desktopRoot 'opencode-desktop.exe')) -or (Test-Path -LiteralPath (Join-Path $desktopRoot 'OpenCode.exe'))) $desktopRoot
Add-Check 'plugin.toml present' (Test-Path -LiteralPath $manifest) $manifest
Add-Check 'init.js present' (Test-Path -LiteralPath $entry) $entry

if (Test-Path -LiteralPath $manifest) {
    $toml = Read-Utf8Text $manifest
    Add-Check 'manifest id is enter-newline' ($toml -match '(?m)^\s*id\s*=\s*"enter-newline"') ''
    Add-Check 'manifest contract set' ($toml -match '(?m)^\s*contract\s*=\s*"\d+\.\d+"') ''
    Add-Check 'manifest entry is init.js' ($toml -match '(?m)^\s*entry\s*=\s*"init\.js"') ''
}
if (Test-Path -LiteralPath $entry) {
    $code = Read-Utf8Text $entry
    Add-Check 'defines a window half' ($code -match 'defineWindow') ''
    Add-Check 'offers newline command with Enter default' ($code -match 'id:\s*"newline"' -and $code -match 'bind:\s*"enter"' -and $code -match 'InsertText\("\\n"\)') ''
    Add-Check 'keeps insert-newline keyboard-editable' ($code -match 'editable:\s*true') ''
    Add-Check 'does not hardcode keys in command titles' (-not ($code -match 'title:\s*tr\("command\.[a-z]+",\s*"[^"]*(Enter|Ctrl|Alt)')) ''
    Add-Check 'does not call built-in commands via Commands.Run' (-not ($code -match 'Commands\.Run\(')) 'installed plugins may only run their own commands on Desktop 2.6.x'
    Add-Check 'does not register unworkable steer/queue/system commands' (-not ($code -match 'id:\s*"(steer|queue|system)"')) ''
    $installPath = Join-Path $pluginDir 'install.ps1'
    if (Test-Path -LiteralPath $installPath) {
        $installCode = Read-Utf8Text $installPath
        Add-Check 'installer output advertises only native submit keys' (-not ($installCode -match 'Ctrl\+Enter\s+send')) ''
        Add-Check 'installer output documents native Desktop 2.6.1/2.6.3 keys' ($installCode -match 'Desktop 2\.6\.1 / 2\.6\.3' -and $installCode -match 'native alternate submit' -and $installCode -match 'native queue-first') ''
        Add-Check 'installer output points 2.6.5+ to native prompt.newline' ($installCode -match 'Desktop 2\.6\.5\+' -and $installCode -match 'prompt\.newline') ''
    }
    if ($Deep) {
        Add-Check 'guards composer active' ($code -match 'Active\(\)') ''
        Add-Check 'guards IME composition' ($code -match 'Composing\(\)') ''
        Add-Check 'guards composer focus' ($code -match 'Focused\(\)') ''
        Add-Check 'guards picker overlays' ($code -match 'Picker\(\)') ''
    }
}

$configured = $false
if (Test-Path -LiteralPath $configPath) {
    try {
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        $want = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/').ToLowerInvariant()
        if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
            $configured = [bool](@($config['plugins']) | Where-Object {
                $v = if ($_ -is [string]) { $_ } elseif ($_ -is [System.Collections.IDictionary] -and $_.Contains('package')) { [string]$_['package'] } else { $null }
                $v -and (($v -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() -eq $want
            } | Select-Object -First 1)
        }
    } catch { Add-Check 'global config parses' $false $_.Exception.Message }
}
Add-Check 'config points at this plugin' $configured $configPath

Write-Host 'OpenCode Desktop enter-newline verification'
Write-Host ''
foreach ($check in $checks) {
    Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
    if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}
$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) { Write-Host 'All checks passed.'; exit 0 }
Write-Host "$($failed.Count) check(s) failed."; exit 1
