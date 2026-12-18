<#
.SYNOPSIS
    Install or roll back the msys-shell OpenCode plugin.

.DESCRIPTION
    Install:
      - registers this directory in the global `plugins` array with the
        `bash`, `msystem`, and `envScript` options;
      - sets global `shell` to MSYS2 bash for the built-in terminal;
      - sets the backend service environment BASH_ENV, MSYSTEM, and
        CHERE_INVOKING;
      - records the previous values in msys-shell.state.json before changing
        anything.

    Uninstall:
      - restores every value recorded in msys-shell.state.json;
      - removes the plugin entry and the installer backup;
      - removes the state file.

    Run from a normal terminal, not from OpenCode's built-in terminal or shell
    tool: changing service environment restarts the background service.

.PARAMETER Uninstall
    Roll back the installation and restore the previous config/environment.

.PARAMETER BashPath
    Absolute path to <msys2>\usr\bin\bash.exe. If omitted on first install,
    common MSYS2 locations are checked.

.PARAMETER Msystem
    MSYS2 environment prefix: UCRT64 (default), MINGW64, MINGW32, CLANG64,
    CLANG32, CLANGARM64, or MSYS.

.PARAMETER ConfigDir
    Global OpenCode config directory. Defaults to %USERPROFILE%\.config\opencode.
    Useful for installer tests.

.PARAMETER NoServiceEnv
    Do not read or modify the backend service environment. Useful for tests.

.PARAMETER CliPath
    Path to opencode-cli.exe. Defaults to the one bundled with OpenCode Desktop.
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [string]$BashPath,
    [ValidateSet("UCRT64", "MINGW64", "MINGW32", "CLANG64", "CLANG32", "CLANGARM64", "MSYS")]
    [string]$Msystem = "UCRT64",
    [string]$ConfigDir,
    [switch]$NoServiceEnv,
    [string]$CliPath
)

$ErrorActionPreference = 'Stop'

$compat = Join-Path $PSScriptRoot '_compat.ps1'
if (-not (Test-Path -LiteralPath $compat)) {
    throw "shared helper not found: $compat"
}
. $compat

$pluginId = 'msys-shell'
$pluginDir = $PSScriptRoot
$pluginPath = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path $HOME '.config\opencode' }
$configPath = Join-Path $configDir 'opencode.json'
$jsoncPath = Join-Path $configDir 'opencode.jsonc'
$statePath = Join-Path $configDir 'msys-shell.state.json'
$backupPath = Join-Path $configDir 'opencode.json.msys-shell.bak'
$schema = 'https://opencode.ai/config.json'
$envScript = $pluginPath + '/bash-env.sh'
$managedEnv = @('BASH_ENV', 'MSYSTEM', 'CHERE_INVOKING')

if (Test-Path -LiteralPath $jsoncPath) {
    throw @"
Found $jsoncPath.
This installer only edits opencode.json and an opencode.jsonc may take precedence.
Add this entry to the `plugins` array there by hand:

  { "package": "$pluginPath", "options": { "bash": "<msys2>/usr/bin/bash.exe", "msystem": "$Msystem", "envScript": "$envScript" } }

and set `shell` to the same bash path.
"@
}

$msystemValue = $Msystem.ToUpperInvariant()

function Normalize-PluginPath([string]$value) {
    if (-not $value) { return '' }
    return (($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

function Test-LocalPluginPath([string]$value) {
    if (-not $value) { return $false }
    return $value -match '^(?:[A-Za-z]:[\\/]|\\\\|/)'
}

function Get-PackageEntry([object]$entry) {
    if ($entry -is [string]) { return $entry }
    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('package')) {
        return [string]$entry['package']
    }
    return $null
}

function Get-EntryOptions([object]$entry) {
    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('options')) {
        return $entry['options']
    }
    return $null
}

function Resolve-BashPath([string]$explicitPath, [object]$state) {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($explicitPath) {
        $candidates.Add($explicitPath)
    }
    elseif ($state -and $state.Contains('bash') -and $state['bash']) {
        $candidates.Add([string]$state['bash'])
    }
    else {
        if ($env:MSYS2_ROOT) {
            $candidates.Add((Join-Path $env:MSYS2_ROOT 'usr\bin\bash.exe'))
        }
        $candidates.Add('C:\msys64\usr\bin\bash.exe')
        if ($env:LOCALAPPDATA) {
            $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\msys64\usr\bin\bash.exe'))
        }
        if ($env:ProgramFiles) {
            $candidates.Add((Join-Path $env:ProgramFiles 'msys64\usr\bin\bash.exe'))
        }
    }

    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
        $resolved = (Resolve-Path -LiteralPath $candidate).Path -replace '\\', '/'
        if ((Split-Path -Leaf $resolved) -ine 'bash.exe') {
            throw "bash path must point to usr/bin/bash.exe: $resolved"
        }
        return $resolved
    }

    throw 'MSYS2 bash.exe not found. Pass -BashPath <msys2>\usr\bin\bash.exe.'
}

function Resolve-Cli {
    if ($CliPath) { return $CliPath }
    if ($env:LOCALAPPDATA) {
        # Rune (2.6+) keeps the CLI beside the desktop launcher; Electron
        # (2.5.1 and earlier) keeps it under resources\.
        foreach ($relative in @(
            'Programs\ai.opencode.desktop\opencode-cli.exe',
            'Programs\ai.opencode.desktop\resources\opencode-cli.exe'
        )) {
            $bundled = Join-Path $env:LOCALAPPDATA $relative
            if (Test-Path -LiteralPath $bundled) { return $bundled }
        }
    }
    return $null
}

function Invoke-Cli([string]$cli, [string[]]$Arguments) {
    $stdout = [IO.Path]::GetTempFileName()
    $stderr = [IO.Path]::GetTempFileName()
    try {
        $process = Start-Process -FilePath $cli -ArgumentList $Arguments -NoNewWindow -Wait -PassThru `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        return [pscustomobject]@{
            Code = $process.ExitCode
            Out  = Read-Utf8Text $stdout
            Err  = Read-Utf8Text $stderr
        }
    }
    finally {
        Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
    }
}

function Get-ServiceEnvMap([string]$cli) {
    $result = Invoke-Cli $cli @('service', 'get', 'env')
    if ($result.Code -ne 0) {
        throw "Could not read service environment: $($result.Err.Trim())"
    }
    $text = $result.Out.Trim()
    if (-not $text) { return [ordered]@{} }
    return ConvertFrom-JsonHashtable $text
}

function Set-ServiceEnv([string]$cli, [string]$Name, [string]$Value) {
    $result = Invoke-Cli $cli @('service', 'set', 'env', $Name, $Value)
    if ($result.Code -ne 0) {
        throw "opencode service set env $Name failed: $($result.Err.Trim())"
    }
    Start-Sleep -Milliseconds 900
}

function Unset-ServiceEnv([string]$cli, [string]$Name) {
    $result = Invoke-Cli $cli @('service', 'unset', 'env', $Name)
    if ($result.Code -ne 0) {
        throw "opencode service unset env $Name failed: $($result.Err.Trim())"
    }
    Start-Sleep -Milliseconds 900
}

$state = $null
if (Test-Path -LiteralPath $statePath) {
    try {
        $state = ConvertFrom-JsonHashtable (Read-Utf8Text $statePath)
    }
    catch {
        throw "Could not parse $statePath. Restore config/service environment manually or fix/remove the state file: $($_.Exception.Message)"
    }
}

if ($Uninstall) {
    $config = $null
    if (Test-Path -LiteralPath $configPath) {
        try {
            $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        }
        catch {
            throw "Could not parse $configPath as JSON. Remove the plugin entry and restore `shell` by hand."
        }
    }
    else {
        $config = [ordered]@{}
    }

    $plugins = @()
    if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
        $plugins = @($config['plugins'])
    }

    $target = Normalize-PluginPath $pluginPath
    $kept = @($plugins | Where-Object {
            $value = Get-PackageEntry $_
            if ($null -eq $value) { return $true }
            if ((Normalize-PluginPath $value) -eq $target) { return $false }
            if ((Test-LocalPluginPath $value) -and
                -not (Test-Path -LiteralPath $value) -and
                ((Split-Path -Leaf $value) -ieq $pluginId)) {
                return $false
            }
            return $true
        })

    if ($config.Contains('plugins')) {
        $config['plugins'] = @($kept)
    }

    $previous = $null
    if ($state -and $state.Contains('previous')) { $previous = $state['previous'] }

    if ($previous -and $previous.Contains('shell')) {
        $shellRecord = $previous['shell']
        if ($shellRecord['present']) {
            $config['shell'] = [string]$shellRecord['value']
        }
        elseif ($config.Contains('shell')) {
            $config.Remove('shell')
        }
    }

    if (Test-Path -LiteralPath $configPath) {
        $json = $config | ConvertTo-Json -Depth 100
        Write-Utf8Text $configPath $json
    }

    if (-not $NoServiceEnv) {
        if ($previous -and $previous.Contains('serviceEnv')) {
            $previousEnv = $previous['serviceEnv']
            $cli = Resolve-Cli
            if (-not $cli -or -not (Test-Path -LiteralPath $cli)) {
                throw 'opencode-cli.exe not found; cannot restore service environment. Pass -CliPath or use -NoServiceEnv.'
            }
            $currentEnv = Get-ServiceEnvMap $cli
            foreach ($key in $managedEnv) {
                if (-not $previousEnv.Contains($key)) { continue }
                $record = $previousEnv[$key]
                $presentNow = $currentEnv.Contains($key)
                if ($record['present']) {
                    $wanted = [string]$record['value']
                    if (-not $presentNow -or [string]$currentEnv[$key] -ne $wanted) {
                        Set-ServiceEnv $cli $key $wanted
                    }
                }
                elseif ($presentNow) {
                    Unset-ServiceEnv $cli $key
                }
            }
        }
    }

    if (Test-Path -LiteralPath $statePath) {
        Remove-Item -LiteralPath $statePath -Force
    }
    if (Test-Path -LiteralPath $backupPath) {
        Remove-Item -LiteralPath $backupPath -Force
    }

    Write-Host "msys-shell: removed from $configPath"
    if (-not $NoServiceEnv) {
        Write-Host 'msys-shell: service environment restored (the service restarts automatically).'
    }
    Write-Host 'Reload OpenCode Desktop (Ctrl+R) or restart it to unload the plugin.'
    exit 0
}

# ------------------------------- install ---------------------------------

if (-not $NoServiceEnv -and $env:OPENCODE_TERMINAL -eq '1') {
    throw "Run this installer from a normal terminal, not from OpenCode's built-in terminal or shell tool. Changing the service environment restarts the background service and would interrupt this command."
}

$cli = $null
$currentEnv = $null
if (-not $NoServiceEnv) {
    $cli = Resolve-Cli
    if (-not $cli -or -not (Test-Path -LiteralPath $cli)) {
        throw 'opencode-cli.exe not found. Pass -CliPath <path> or use -NoServiceEnv.'
    }
    $currentEnv = Get-ServiceEnvMap $cli
}

$bash = Resolve-BashPath $BashPath $state

if (Test-Path -LiteralPath $configPath) {
    try {
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
    }
    catch {
        throw "Could not parse $configPath as JSON. Add the plugin entry and `shell` by hand instead."
    }
}
else {
    $config = [ordered]@{}
}

if (-not $config.Contains('$schema')) {
    $config['$schema'] = $schema
}

$previous = $null
if ($state -and $state.Contains('previous')) {
    $previous = $state['previous']
}
else {
    $previousShell = [ordered]@{ present = $false; value = $null }
    if ($config.Contains('shell')) {
        $previousShell['present'] = $true
        $previousShell['value'] = $config['shell']
    }
    $previousEnv = [ordered]@{}
    foreach ($key in $managedEnv) {
        $record = [ordered]@{ present = $false; value = $null }
        if ($currentEnv -and $currentEnv.Contains($key)) {
            $record['present'] = $true
            $record['value'] = [string]$currentEnv[$key]
        }
        $previousEnv[$key] = $record
    }
    $previous = [ordered]@{
        shell      = $previousShell
        serviceEnv = $previousEnv
    }
}

$existing = @()
if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
    $existing = @($config['plugins'])
}
$target = Normalize-PluginPath $pluginPath
$kept = @($existing | Where-Object {
        $value = Get-PackageEntry $_
        if ($null -eq $value) { return $true }
        if ((Normalize-PluginPath $value) -eq $target) { return $false }
        if ((Test-LocalPluginPath $value) -and
            -not (Test-Path -LiteralPath $value) -and
            ((Split-Path -Leaf $value) -ieq $pluginId)) {
            return $false
        }
        return $true
    })

$entry = [ordered]@{
    package = $pluginPath
    options = [ordered]@{
        bash      = $bash
        msystem   = $msystemValue
        envScript = $envScript
    }
}
$config['plugins'] = @($kept + @($entry))
$config['shell'] = $bash

$stateData = [ordered]@{
    version  = 1
    plugin   = $pluginPath
    bash     = $bash
    msystem  = $msystemValue
    envScript = $envScript
    previous = $previous
}

New-Item -ItemType Directory -Force -Path $configDir | Out-Null
if ((Test-Path -LiteralPath $configPath) -and -not (Test-Path -LiteralPath $backupPath)) {
    Copy-Item -LiteralPath $configPath -Destination $backupPath
}
Write-Utf8Text $statePath ($stateData | ConvertTo-Json -Depth 100)
Write-Utf8Text $configPath ($config | ConvertTo-Json -Depth 100)

if (-not $NoServiceEnv) {
    $desired = [ordered]@{
        BASH_ENV       = $envScript
        MSYSTEM        = $msystemValue
        CHERE_INVOKING = '1'
    }
    foreach ($key in $managedEnv) {
        $wanted = [string]$desired[$key]
        if ($currentEnv.Contains($key) -and [string]$currentEnv[$key] -eq $wanted) { continue }
        Set-ServiceEnv $cli $key $wanted
    }
}

Write-Host "msys-shell: registered in $configPath"
Write-Host "  plugin : $pluginPath"
Write-Host "  bash   : $bash"
Write-Host "  MSYSTEM: $msystemValue"
if (-not $NoServiceEnv) {
    Write-Host '  service environment: BASH_ENV, MSYSTEM, CHERE_INVOKING updated'
}
Write-Host ''
Write-Host 'Reload OpenCode Desktop (Ctrl+R) or restart it. Then run verify.ps1.'
Write-Host 'Uninstall with: powershell -File .\install.ps1 -Uninstall'
