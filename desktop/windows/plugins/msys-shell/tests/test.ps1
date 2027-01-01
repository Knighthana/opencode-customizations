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
    Check 'state records absent service env' ($state['previous']['serviceEnv']['MSYSTEM']['present'] -eq $false -and $state['previous']['serviceEnv']['BASH_ENV']['present'] -eq $false -and $state['previous']['serviceEnv']['CHERE_INVOKING']['present'] -eq $false -and $state['previous']['serviceEnv']['PROMPT_COMMAND']['present'] -eq $false)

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

    # 12. Helper check: Windows argument quoting for values with spaces/quotes.
    $quoted = Join-WindowsArguments @('service', 'set', 'env', 'PROMPT_COMMAND', 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi')
    Check 'Windows argument quoting wraps PROMPT_COMMAND' ($quoted -eq 'service set env PROMPT_COMMAND "if [ -f \"${BASH_ENV:-}\" ]; then . \"$BASH_ENV\"; fi"') $quoted

    # 13. Service environment via a fake CLI: PROMPT_COMMAND is set, preserved
    #     on reinstall, and restored on uninstall.
    $serviceConfigDir = Join-Path $root 'config-service'
    $fakeCliScript = Join-Path $root 'fake-cli.ps1'
    $fakeCliCmd = Join-Path $root 'fake-cli.cmd'
    $serviceEnvFile = Join-Path $root 'service-env.json'
    $fakeCliCode = @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$CliArgs)
$ErrorActionPreference = 'Stop'
$envFile = Join-Path (Split-Path -Parent $PSCommandPath) 'service-env.json'
function Read-EnvMap {
    $map = [ordered]@{}
    if (Test-Path -LiteralPath $envFile) {
        $text = [IO.File]::ReadAllText($envFile)
        if ($text.Trim()) {
            $obj = $text | ConvertFrom-Json
            foreach ($prop in $obj.PSObject.Properties) { $map[[string]$prop.Name] = [string]$prop.Value }
        }
    }
    return $map
}
function Save-EnvMap([object]$Map) {
    $json = if ($Map.Count -eq 0) { '{}' } else { $Map | ConvertTo-Json -Depth 10 }
    [IO.File]::WriteAllText($envFile, $json, (New-Object Text.UTF8Encoding($false)))
}
if ($CliArgs.Count -ge 3 -and $CliArgs[0] -eq 'service' -and $CliArgs[1] -eq 'get' -and $CliArgs[2] -eq 'env') {
    $map = Read-EnvMap
    if ($map.Count -eq 0) { Write-Output '{}' } else { $map | ConvertTo-Json -Depth 10 }
    exit 0
}
if ($CliArgs.Count -ge 5 -and $CliArgs[0] -eq 'service' -and $CliArgs[1] -eq 'set' -and $CliArgs[2] -eq 'env') {
    $map = Read-EnvMap
    $name = $CliArgs[3]
    $existing = $null
    foreach ($key in @($map.Keys)) { if ([string]$key -ieq $name) { $existing = [string]$key } }
    if ($existing) { $map[$existing] = [string]$CliArgs[4] } else { $map[$name] = [string]$CliArgs[4] }
    Save-EnvMap $map
    exit 0
}
if ($CliArgs.Count -ge 4 -and $CliArgs[0] -eq 'service' -and $CliArgs[1] -eq 'unset' -and $CliArgs[2] -eq 'env') {
    $map = Read-EnvMap
    $name = $CliArgs[3]
    $existing = $null
    foreach ($key in @($map.Keys)) { if ([string]$key -ieq $name) { $existing = [string]$key } }
    if ($existing) { $map.Remove($existing) }
    Save-EnvMap $map
    exit 0
}
if ($CliArgs.Count -ge 3 -and $CliArgs[0] -eq 'api' -and $CliArgs[1] -eq 'get' -and $CliArgs[2] -eq '/api/config/shell') {
    Write-Output '[]'
    exit 0
}
Write-Output '[]'
exit 0
'@
    Write-Utf8Text $fakeCliScript $fakeCliCode
    Write-Utf8Text $fakeCliCmd "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0fake-cli.ps1`" %*`r`n"
    $expectedPromptCommand = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
    $previousTerminal = $env:OPENCODE_TERMINAL
    # Service-env install must also work when invoked from OpenCode's shell tool.
    $env:OPENCODE_TERMINAL = '1'
    try {
        Write-Utf8Text $serviceEnvFile '{}'
        & $install -ConfigDir $serviceConfigDir -BashPath $fakeBash -CliPath $fakeCliCmd | Out-Null
        $serviceEnv = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'service install sets BASH_ENV' ($serviceEnv['BASH_ENV'] -eq ($pluginPath + '/bash-env.sh'))
        Check 'service install sets MSYSTEM and CHERE_INVOKING' ($serviceEnv['MSYSTEM'] -eq 'UCRT64' -and $serviceEnv['CHERE_INVOKING'] -eq '1')
        Check 'service install sets PROMPT_COMMAND' ([string]$serviceEnv['PROMPT_COMMAND'] -eq $expectedPromptCommand) ([string]$serviceEnv['PROMPT_COMMAND'])

        & $install -ConfigDir $serviceConfigDir -BashPath $fakeBash -CliPath $fakeCliCmd | Out-Null
        $serviceEnvAgain = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'reinstall keeps PROMPT_COMMAND unchanged' ([string]$serviceEnvAgain['PROMPT_COMMAND'] -eq $expectedPromptCommand -and @($serviceEnvAgain.Keys).Count -eq 4)

        & $install -ConfigDir $serviceConfigDir -Uninstall -CliPath $fakeCliCmd | Out-Null
        $serviceEnvRolled = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'service uninstall removes all managed env' (-not $serviceEnvRolled.Contains('PROMPT_COMMAND') -and -not $serviceEnvRolled.Contains('BASH_ENV') -and -not $serviceEnvRolled.Contains('MSYSTEM') -and -not $serviceEnvRolled.Contains('CHERE_INVOKING'))

        # An existing PROMPT_COMMAND override is replaced and restored verbatim.
        $customPrompt = 'echo custom-prompt'
        Write-Utf8Text $serviceEnvFile ([ordered]@{ PROMPT_COMMAND = $customPrompt } | ConvertTo-Json)
        $restoreConfigDir = Join-Path $root 'config-service-restore'
        & $install -ConfigDir $restoreConfigDir -BashPath $fakeBash -CliPath $fakeCliCmd | Out-Null
        $serviceEnvCustom = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'install replaces existing PROMPT_COMMAND with prompt hook' ([string]$serviceEnvCustom['PROMPT_COMMAND'] -eq $expectedPromptCommand) ([string]$serviceEnvCustom['PROMPT_COMMAND'])
        & $install -ConfigDir $restoreConfigDir -Uninstall -CliPath $fakeCliCmd | Out-Null
        $serviceEnvRestored = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'uninstall restores previous PROMPT_COMMAND verbatim' ($serviceEnvRestored['PROMPT_COMMAND'] -eq $customPrompt) ([string]$serviceEnvRestored['PROMPT_COMMAND'])

        # Legacy state from the earlier PATH-based installer: reinstall removes
        # the stale service PATH override and drops PATH from rollback state.
        $legacyConfigDir = Join-Path $root 'config-service-legacy'
        New-Item -ItemType Directory -Force -Path $legacyConfigDir | Out-Null
        $legacyState = [ordered]@{
            version  = 1
            plugin   = $pluginPath
            bash     = $fakeBashNorm
            msystem  = 'UCRT64'
            envScript = $pluginPath + '/bash-env.sh'
            previous = [ordered]@{
                shell      = [ordered]@{ present = $false; value = $null }
                serviceEnv = [ordered]@{
                    BASH_ENV       = [ordered]@{ present = $false; value = $null }
                    MSYSTEM        = [ordered]@{ present = $false; value = $null }
                    CHERE_INVOKING = [ordered]@{ present = $false; value = $null }
                    PATH           = [ordered]@{ present = $false; value = $null }
                }
            }
        }
        Write-Utf8Text (Join-Path $legacyConfigDir 'msys-shell.state.json') ($legacyState | ConvertTo-Json -Depth 20)
        $stalePath = 'C:\msys64\ucrt64\bin;C:\msys64\usr\bin;C:\Windows'
        Write-Utf8Text $serviceEnvFile ([ordered]@{ PATH = $stalePath; BASH_ENV = 'old'; MSYSTEM = 'UCRT64'; CHERE_INVOKING = '1' } | ConvertTo-Json)
        & $install -ConfigDir $legacyConfigDir -BashPath $fakeBash -CliPath $fakeCliCmd | Out-Null
        $legacyEnv = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        $legacyStateAfter = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $legacyConfigDir 'msys-shell.state.json'))
        Check 'legacy PATH override is removed on reinstall' (-not $legacyEnv.Contains('PATH')) ([string]$legacyEnv['PATH'])
        Check 'legacy reinstall sets PROMPT_COMMAND' ([string]$legacyEnv['PROMPT_COMMAND'] -eq $expectedPromptCommand)
        Check 'legacy rollback state drops PATH record' (-not $legacyStateAfter['previous']['serviceEnv'].Contains('PATH'))
        & $install -ConfigDir $legacyConfigDir -Uninstall -CliPath $fakeCliCmd | Out-Null
        $legacyEnvRolled = ConvertFrom-JsonHashtable (Read-Utf8Text $serviceEnvFile)
        Check 'legacy uninstall removes remaining managed env' (@($legacyEnvRolled.Keys).Count -eq 0)
    }
    finally {
        $env:OPENCODE_TERMINAL = $previousTerminal
    }
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
