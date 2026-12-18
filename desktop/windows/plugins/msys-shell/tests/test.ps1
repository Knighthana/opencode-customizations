# Installer / rollback tests for msys-shell.
# Uses a temporary config directory and a fake bash.exe path, so it never
# touches the real OpenCode config or background service.
#
#   powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
#   pwsh        -File .\desktop\windows\plugins\msys-shell\tests\test.ps1

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$pluginDir = Split-Path -Parent $PSScriptRoot
$install = Join-Path $pluginDir 'install.ps1'
$compat = Join-Path $pluginDir '_compat.ps1'
. $compat

$root = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-test-" + [Guid]::NewGuid().ToString('N'))
$fakeRoot = Join-Path $root 'msys64'
$fakeBash = Join-Path $fakeRoot 'usr\bin\bash.exe'
$configDir = Join-Path $root 'config'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $fakeBash), (Join-Path $fakeRoot 'ucrt64\bin'), $configDir | Out-Null
[IO.File]::WriteAllText($fakeBash, '')
$fakeBashNorm = ($fakeBash -replace '\\', '/')
$pluginPath = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')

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

function Read-Config {
    return ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $configDir 'opencode.json'))
}

function Get-Entry([object]$config) {
    if (-not $config.Contains('plugins') -or $null -eq $config['plugins']) { return $null }
    return @($config['plugins']) | Where-Object {
        $value = if ($_ -is [string]) { $_ } elseif ($_ -is [System.Collections.IDictionary] -and $_.Contains('package')) { [string]$_[ 'package'] } else { $null }
        $value -and ((($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() -eq ($pluginPath.ToLowerInvariant()))
    } | Select-Object -First 1
}

try {
    # 1. Install over an existing config: keep unrelated keys/plugins, snapshot shell.
    $initial = [ordered]@{
        '$schema' = 'https://opencode.ai/config.json'
        plugins   = @('C:/keep/other-plugin')
        shell     = 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
        model     = 'test/model'
    }
    Write-Utf8Text (Join-Path $configDir 'opencode.json') ($initial | ConvertTo-Json -Depth 20)

    & $install -ConfigDir $configDir -BashPath $fakeBash -NoServiceEnv | Out-Null

    $config = Read-Config
    $entry = Get-Entry $config
    Check 'install keeps schema/model' ($config['$schema'] -eq 'https://opencode.ai/config.json' -and $config['model'] -eq 'test/model')
    Check 'install keeps unrelated plugin' (@($config['plugins']) -contains 'C:/keep/other-plugin')
    Check 'install registers object entry' ($entry -is [System.Collections.IDictionary] -and $entry['options']['bash'] -eq $fakeBashNorm -and $entry['options']['msystem'] -eq 'UCRT64' -and $entry['options']['envScript'] -eq ($pluginPath + '/bash-env.sh'))
    Check 'install sets shell to bash' ($config['shell'] -eq $fakeBashNorm)
    Check 'install creates state backup' (Test-Path -LiteralPath (Join-Path $configDir 'msys-shell.state.json')) ''
    Check 'install creates config backup' (Test-Path -LiteralPath (Join-Path $configDir 'opencode.json.msys-shell.bak')) ''

    $state = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $configDir 'msys-shell.state.json'))
    Check 'state records previous shell' ($state['previous']['shell']['present'] -eq $true -and $state['previous']['shell']['value'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')
    Check 'state records absent service env' ($state['previous']['serviceEnv']['MSYSTEM']['present'] -eq $false -and $state['previous']['serviceEnv']['BASH_ENV']['present'] -eq $false -and $state['previous']['serviceEnv']['CHERE_INVOKING']['present'] -eq $false)

    # 2. Reinstall is idempotent and preserves original snapshot and first backup.
    $backupBefore = Read-Utf8Text (Join-Path $configDir 'opencode.json.msys-shell.bak')
    & $install -ConfigDir $configDir -BashPath $fakeBash -NoServiceEnv | Out-Null
    $backupAfter = Read-Utf8Text (Join-Path $configDir 'opencode.json.msys-shell.bak')
    Check 'reinstall preserves first config backup' ($backupBefore -eq $backupAfter)
    $again = Read-Config
    $entries = @($again['plugins'] | Where-Object {
        $value = if ($_ -is [string]) { $_ } elseif ($_ -is [System.Collections.IDictionary] -and $_.Contains('package')) { [string]$_[ 'package'] } else { $null }
        $value -and ((($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant() -eq $pluginPath.ToLowerInvariant())
    })
    Check 'reinstall has no duplicate entry' ($entries.Count -eq 1)
    $stateAgain = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $configDir 'msys-shell.state.json'))
    Check 'reinstall preserves previous shell' ($stateAgain['previous']['shell']['value'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')

    # 3. Uninstall restores shell and unrelated entries, removes state/backup.
    & $install -ConfigDir $configDir -Uninstall -NoServiceEnv | Out-Null
    $rolled = Read-Config
    Check 'uninstall restores previous shell' ($rolled['shell'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')
    Check 'uninstall removes plugin entry' ($null -eq (Get-Entry $rolled))
    Check 'uninstall keeps unrelated plugin/model' ((@($rolled['plugins']) -contains 'C:/keep/other-plugin') -and $rolled['model'] -eq 'test/model')
    Check 'uninstall removes state file' (-not (Test-Path -LiteralPath (Join-Path $configDir 'msys-shell.state.json')))
    Check 'uninstall removes config backup' (-not (Test-Path -LiteralPath (Join-Path $configDir 'opencode.json.msys-shell.bak')))

    # 4. Second uninstall is a no-op.
    & $install -ConfigDir $configDir -Uninstall -NoServiceEnv | Out-Null
    Check 'second uninstall is safe' ((Read-Config)['shell'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')

    # 5. Fresh config with no previous shell: uninstall removes the property.
    Remove-Item -LiteralPath (Join-Path $configDir 'opencode.json') -Force
    & $install -ConfigDir $configDir -BashPath $fakeBash -NoServiceEnv | Out-Null
    $fresh = Read-Config
    Check 'fresh install creates shell' ($fresh['shell'] -eq $fakeBashNorm)
    & $install -ConfigDir $configDir -Uninstall -NoServiceEnv | Out-Null
    $freshRolled = Read-Config
    Check 'fresh uninstall removes shell property' (-not $freshRolled.Contains('shell'))
    Check 'fresh uninstall leaves schema' ($freshRolled['$schema'] -eq 'https://opencode.ai/config.json')
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
