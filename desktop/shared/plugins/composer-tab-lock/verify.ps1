# Verifies the composer-tab-lock Psychoscript plugin files and its registration
# in the global OpenCode Desktop configuration.
#   powershell -File .\desktop\shared\plugins\composer-tab-lock\verify.ps1 -Deep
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

Add-Check 'Desktop installed' (Test-Path -LiteralPath (Join-Path $desktopRoot 'opencode-desktop.exe')) $desktopRoot
Add-Check 'plugin.toml present' (Test-Path -LiteralPath $manifest) $manifest
Add-Check 'init.js present' (Test-Path -LiteralPath $entry) $entry

if (Test-Path -LiteralPath $manifest) {
    $toml = Read-Utf8Text $manifest
    Add-Check 'manifest id is composer-tab-lock' ($toml -match '(?m)^\s*id\s*=\s*"composer-tab-lock"') ''
    Add-Check 'manifest contract set' ($toml -match '(?m)^\s*contract\s*=\s*"\d+\.\d+"') ''
    Add-Check 'manifest entry is init.js' ($toml -match '(?m)^\s*entry\s*=\s*"init\.js"') ''
}
if (Test-Path -LiteralPath $entry) {
    $code = Read-Utf8Text $entry
    Add-Check 'defines a window half' ($code -match 'defineWindow') ''
    Add-Check 'registers a command' ($code -match 'AddCommand') ''
    Add-Check 'binds Tab and Shift+Tab' ($code -match 'bind:\s*"tab,\s*shift\+tab"') ''
    Add-Check 'keeps command editable in a focused field' ($code -match 'editable:\s*true') ''
    Add-Check 'uses composer service' ($code -match 'GetService\("Composer"\)') ''
    Add-Check 'guards composer active and focused' ($code -match 'Composer\.Active\(\)' -and $code -match 'Composer\.Focused\(\)') ''
    Add-Check 'guards picker overlay' ($code -match 'Composer\.Picker\(\)') ''
    Add-Check 'does not insert text or call built-ins' (-not ($code -match 'InsertText|Commands\.Run|Insert\(')) ''
    Add-Check 'title does not hardcode key names' (-not ($code -match 'title:\s*tr\("command\.[a-z]+",\s*"[^"]*(Tab|Enter)')) ''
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

if ($Deep) {
    $toml = if (Test-Path -LiteralPath $manifest) { Read-Utf8Text $manifest } else { '' }
    $code = if (Test-Path -LiteralPath $entry) { Read-Utf8Text $entry } else { '' }
    Add-Check 'local locales provide command keys' ((Test-Path -LiteralPath (Join-Path $pluginDir 'locales\en.json')) -and (Test-Path -LiteralPath (Join-Path $pluginDir 'locales\zh.json'))) ''
    Add-Check 'keeps default Tab behavior when composer is not focused' ($code -match 'return false') ''
    Add-Check 'has no server-write or other capabilities' (-not ($toml -match 'capabilities\s*=')) ''
    Add-Check 'no built-in prompt keybind override required' (-not ($code -match 'keybinds|prompt\.submit|prompt\.newline')) ''
}

Write-Host 'OpenCode Desktop composer-tab-lock verification'
Write-Host ''
foreach ($check in $checks) {
    Write-Host ("[{0}] {1}" -f $(if ($check.Ok) { 'PASS' } else { 'FAIL' }), $check.Name)
    if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}
$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) { Write-Host 'All checks passed.'; exit 0 }
Write-Host "$($failed.Count) check(s) failed."; exit 1
