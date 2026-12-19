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

function Read-ConfigFrom([string]$Dir) {
    return ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $Dir 'opencode.json'))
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

    # 6. Ordered explicit candidate list: skip invalid entries, pick first valid.
    $fakeRoot2 = Join-Path $root 'second64'
    $fakeBash2 = Join-Path $fakeRoot2 'usr\bin\bash.exe'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $fakeBash2), (Join-Path $fakeRoot2 'ucrt64\bin') | Out-Null
    [IO.File]::WriteAllText($fakeBash2, '')
    $fakeBash2Norm = ($fakeBash2 -replace '\\', '/')
    $missing = Join-Path $root 'missing\usr\bin\bash.exe'
    $listConfigDir = Join-Path $root 'config-list'
    & $install -ConfigDir $listConfigDir -BashPath @($missing, $fakeBash2) -NoServiceEnv | Out-Null
    $listConfig = Read-ConfigFrom $listConfigDir
    $listEntry = Get-Entry $listConfig
    Check 'ordered bash list skips invalid first item' ($listConfig['shell'] -eq $fakeBash2Norm)
    Check 'ordered bash list stores selected plugin option' ($listEntry['options']['bash'] -eq $fakeBash2Norm)

    # 7. An explicitly supplied list with no usable entry fails without fallback or writes.
    $badConfigDir = Join-Path $root 'config-bad'
    New-Item -ItemType Directory -Force -Path $badConfigDir | Out-Null
    $sentinel = '{"$schema":"https://opencode.ai/config.json","plugins":[],"model":"keep"}'
    Write-Utf8Text (Join-Path $badConfigDir 'opencode.json') $sentinel
    $previousMsysRoot = $env:MSYS2_ROOT
    $caught = $null
    try {
        $env:MSYS2_ROOT = $fakeRoot
        & $install -ConfigDir $badConfigDir -BashPath @($missing, (Join-Path $root 'also-missing\usr\bin\bash.exe')) -NoServiceEnv | Out-Null
    }
    catch {
        $caught = $_
    }
    finally {
        $env:MSYS2_ROOT = $previousMsysRoot
    }
    $badConfigText = Read-Utf8Text (Join-Path $badConfigDir 'opencode.json')
    Check 'explicit invalid list fails instead of falling back' ($null -ne $caught -and ([string]$caught.Exception.Message) -match 'No usable MSYS2 bash')
    Check 'explicit invalid list leaves config unchanged' ($badConfigText -eq $sentinel -and -not (Test-Path -LiteralPath (Join-Path $badConfigDir 'msys-shell.state.json')))

    # 8. Real file identity: a junction path and its target are the same file.
    $junction = Join-Path $root 'alias64'
    cmd.exe /c mklink /J "$junction" "$fakeRoot" | Out-Null
    $idReal = Get-FileIdentity $fakeBash
    $idAlias = Get-FileIdentity (Join-Path $junction 'usr\bin\bash.exe')
    Check 'file identity resolves junction to same executable' ($null -ne $idReal -and $null -ne $idAlias -and $idReal.Key -eq $idAlias.Key)

    # 9. A Desktop discovery entry for the same file keeps its raw path spelling.
    $apiConfigDir = Join-Path $root 'config-api'
    $apiFile = Join-Path $root 'shell-discovery.json'
    $apiJson = @([ordered]@{ path = $fakeBash; name = 'msys-bash'; acceptable = $true }) | ConvertTo-Json -Depth 10
    Write-Utf8Text $apiFile $apiJson
    & $install -ConfigDir $apiConfigDir -BashPath $fakeBash -ShellDiscoveryFile $apiFile -NoServiceEnv | Out-Null
    $apiConfig = Read-ConfigFrom $apiConfigDir
    $apiEntry = Get-Entry $apiConfig
    $apiState = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $apiConfigDir 'msys-shell.state.json'))
    Check 'API duplicate reuses discovery raw path for shell' ($apiConfig['shell'] -eq $fakeBash)
    Check 'API duplicate reuses discovery raw path everywhere' ($apiEntry['options']['bash'] -eq $fakeBash -and $apiState['bash'] -eq $fakeBash)

    # 10. A discovery entry using a junction alias also matches by file identity.
    $apiAliasDir = Join-Path $root 'config-api-alias'
    $aliasBash = Join-Path $junction 'usr\bin\bash.exe'
    $apiAliasFile = Join-Path $root 'shell-discovery-alias.json'
    $apiAliasJson = @([ordered]@{ path = $aliasBash; name = 'msys-alias'; acceptable = $true }) | ConvertTo-Json -Depth 10
    Write-Utf8Text $apiAliasFile $apiAliasJson
    & $install -ConfigDir $apiAliasDir -BashPath $fakeBash -ShellDiscoveryFile $apiAliasFile -NoServiceEnv | Out-Null
    Check 'API alias duplicate reuses discovery raw path' ((Read-ConfigFrom $apiAliasDir)['shell'] -eq $aliasBash)

    # 11. Relative discovery paths have no known base and must not be guessed as duplicates.
    $apiRelDir = Join-Path $root 'config-api-relative'
    $apiRelFile = Join-Path $root 'shell-discovery-relative.json'
    $apiRelJson = @([ordered]@{ path = '.\msys64\usr\bin\bash.exe'; name = 'msys-relative'; acceptable = $true }) | ConvertTo-Json -Depth 10
    Write-Utf8Text $apiRelFile $apiRelJson
    Push-Location $root
    try {
        & $install -ConfigDir $apiRelDir -BashPath $fakeBash -ShellDiscoveryFile $apiRelFile -NoServiceEnv | Out-Null
    }
    finally {
        Pop-Location
    }
    Check 'relative API path is not misjudged as duplicate' ((Read-ConfigFrom $apiRelDir)['shell'] -eq $fakeBashNorm)
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
