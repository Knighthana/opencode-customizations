<#
.SYNOPSIS
    Install or roll back the msys-shell OpenCode plugin.

.DESCRIPTION
    Install:
      - registers this directory in the global `plugins` array with the
        `bash`, `msystem`, and `envScript` options;
      - sets global `shell` to MSYS2 bash for the built-in terminal;
      - sets the backend service environment BASH_ENV, MSYSTEM,
        CHERE_INVOKING, and PROMPT_COMMAND (sources bash-env.sh before the
        first prompt) so the built-in interactive terminal launched by
        OpenCode Desktop finds the toolchain without touching MSYS2 profiles
        or the user's rc files;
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
    Ordered list of candidate paths to <msys2>\usr\bin\bash.exe. Invalid
    entries are skipped; if the whole explicit list is unusable the installer
    fails instead of falling back to automatic discovery. If omitted, saved
    state, MSYS2_ROOT, common guesses and PATH are scanned.

.PARAMETER ShellDiscoveryFile
    Optional file containing the JSON output of
    `opencode-cli.exe api get /api/config/shell`. Mostly useful for offline
    installs and tests; by default the bundled CLI is queried.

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
    [string[]]$BashPath,
    [ValidateSet("UCRT64", "MINGW64", "MINGW32", "CLANG64", "CLANG32", "CLANGARM64", "MSYS")]
    [string]$Msystem = "UCRT64",
    [string]$ConfigDir,
    [switch]$NoServiceEnv,
    [string]$CliPath,
    [string]$ShellDiscoveryFile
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
$promptCommand = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
$managedEnv = @('BASH_ENV', 'MSYSTEM', 'CHERE_INVOKING', 'PROMPT_COMMAND')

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

$currentLocation = ''
try { $currentLocation = (Get-Location).ProviderPath } catch { $currentLocation = (Get-Location).Path }

function New-CandidateRecord([string]$Raw, [string]$Source, [bool]$AutoLayout) {
    return [pscustomobject]@{ Raw = $Raw; Source = $Source; AutoLayout = $AutoLayout }
}

function Add-DesktopShellCandidates([hashtable]$Map, [string]$Cli, [string]$DiscoveryFile, [bool]$QueryLive) {
    # Phase 2 input: Desktop's own discovered shells. Their raw `path` strings
    # are kept so reusing one does not create a second GUI menu entry.
    $entries = @()
    if ($DiscoveryFile) {
        if (-not (Test-Path -LiteralPath $DiscoveryFile -PathType Leaf)) {
            throw "Shell discovery file not found: $DiscoveryFile"
        }
        try {
            $parsed = ConvertFrom-JsonHashtable (Read-Utf8Text $DiscoveryFile)
            if ($null -ne $parsed) { $entries = @($parsed) }
        }
        catch {
            throw "Could not parse shell discovery file: $($_.Exception.Message)"
        }
    }
    elseif ($QueryLive -and $Cli -and (Test-Path -LiteralPath $Cli -PathType Leaf)) {
        $result = Invoke-Cli $Cli @('api', 'get', '/api/config/shell')
        if ($result.Code -eq 0 -and $result.Out.Trim()) {
            try {
                $parsed = ConvertFrom-JsonHashtable $result.Out
                if ($null -ne $parsed) { $entries = @($parsed) }
            }
            catch {
                Write-Warning "Could not parse /api/config/shell output; skipping discovery de-duplication."
            }
        }
    }
    foreach ($entry in $entries) {
        $raw = ''
        if ($entry -is [System.Collections.IDictionary]) {
            if ($entry.Contains('path')) { $raw = [string]$entry['path'] }
        }
        elseif ($entry -is [string]) {
            $raw = $entry
        }
        if (-not $raw) { continue }
        # No base directory: relative paths are not guessed against the current
        # directory. Environment variables/tilde are expanded by the helper.
        $identity = Get-FileIdentity $raw
        if ($null -eq $identity) { continue }
        if (-not $Map.ContainsKey($identity.Key)) {
            $Map[$identity.Key] = $raw
        }
    }
}

function Resolve-BashSelection {
    param(
        [string[]]$ExplicitBash,
        [bool]$ExplicitProvided,
        [object]$State,
        [string]$ExistingPluginBash,
        [hashtable]$DesktopDiscovery
    )

    # Phase 1: discovery. Collect every plausible bash candidate in priority
    # order; nothing is validated, deduplicated or filtered here.
    $candidates = New-Object System.Collections.Generic.List[object]
    if ($ExplicitProvided) {
        if ($null -eq $ExplicitBash -or @($ExplicitBash).Count -eq 0) {
            $candidates.Add((New-CandidateRecord '' 'BashPath' $false))
        }
        else {
            foreach ($item in @($ExplicitBash)) {
                $raw = if ($null -eq $item) { '' } else { [string]$item }
                $candidates.Add((New-CandidateRecord $raw 'BashPath' $false))
            }
        }
    }
    if ($ExistingPluginBash) {
        $candidates.Add((New-CandidateRecord $ExistingPluginBash 'config' $false))
    }
    if ($State -and $State.Contains('bash') -and $State['bash']) {
        $candidates.Add((New-CandidateRecord ([string]$State['bash']) 'state' $false))
    }
    if ($env:MSYS2_ROOT) {
        try { $candidates.Add((New-CandidateRecord (Join-Path $env:MSYS2_ROOT 'usr\bin\bash.exe') 'MSYS2_ROOT' $true)) } catch {}
    }
    if ($env:SystemDrive) {
        $candidates.Add((New-CandidateRecord (Join-Path $env:SystemDrive 'msys64\usr\bin\bash.exe') 'common' $true))
    }
    $candidates.Add((New-CandidateRecord 'C:\msys64\usr\bin\bash.exe' 'common' $true))
    if ($env:LOCALAPPDATA) {
        $candidates.Add((New-CandidateRecord (Join-Path $env:LOCALAPPDATA 'Programs\msys64\usr\bin\bash.exe') 'common' $true))
    }
    if ($env:ProgramFiles) {
        $candidates.Add((New-CandidateRecord (Join-Path $env:ProgramFiles 'msys64\usr\bin\bash.exe') 'common' $true))
    }
    if (${env:ProgramFiles(x86)}) {
        $candidates.Add((New-CandidateRecord (Join-Path ${env:ProgramFiles(x86)} 'msys64\usr\bin\bash.exe') 'common' $true))
    }
    if ($env:PATH) {
        foreach ($entry in ($env:PATH -split ';')) {
            $dir = $entry.Trim().Trim('"')
            if (-not $dir) { continue }
            try {
                $dir = [Environment]::ExpandEnvironmentVariables($dir)
                if (-not [IO.Path]::IsPathRooted($dir)) { continue }
                $dir = [IO.Path]::GetFullPath($dir)
            } catch { continue }
            $leaf = Split-Path -Leaf $dir
            $parentLeaf = Split-Path -Leaf (Split-Path -Parent $dir)
            if ($leaf -ine 'bin' -or $parentLeaf -ine 'usr') { continue }
            $candidate = Join-Path $dir 'bash.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $candidates.Add((New-CandidateRecord $candidate 'PATH' $true))
            }
        }
    }

    # Phase 2: validate, deduplicate by real file identity, then map a selected
    # file already discovered by Desktop back to Desktop's raw path string.
    $valid = New-Object System.Collections.Generic.List[object]
    $manualValid = New-Object System.Collections.Generic.List[object]
    $outcomes = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    foreach ($candidate in $candidates) {
        $raw = if ($null -eq $candidate.Raw) { '' } else { [string]$candidate.Raw }
        $reason = ''
        $full = $null
        $identity = $null
        $record = $null
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $reason = 'empty candidate'
        }
        else {
            $full = Resolve-CandidatePath $raw $currentLocation
            if (-not $full) { $reason = 'path is not resolvable' }
            elseif (-not (Test-Path -LiteralPath $full -PathType Leaf)) { $reason = "not found: $full" }
            elseif ((Split-Path -Leaf $full) -ine 'bash.exe') { $reason = "not bash.exe: $full" }
            elseif ($candidate.AutoLayout -and (($full -replace '\\', '/') -notmatch '/usr/bin/bash\.exe$')) { $reason = "not an MSYS2 usr/bin/bash.exe layout: $full" }
            else {
                $identity = Get-FileIdentity $full
                if ($null -eq $identity) { $reason = 'could not read file identity' }
            }
        }
        if (-not $reason) {
            if (-not $seen.ContainsKey($identity.Key)) {
                $seen[$identity.Key] = $true
                $record = [pscustomobject]@{
                    Source = $candidate.Source
                    Raw = $raw
                    Path = ($full -replace '\\', '/')
                    Key = $identity.Key
                }
                $valid.Add($record)
                if ($candidate.Source -eq 'BashPath') { $manualValid.Add($record) }
            }
            else {
                # Self-duplicate of an earlier candidate: same real file. Keep
                # the earlier (higher priority/order) record.
                $reason = 'duplicate of earlier candidate'
            }
        }
        $outcomes.Add([pscustomobject]@{ Candidate = $candidate; Okay = ($null -ne $record); Reason = $reason; Record = $record })
    }

    if ($ExplicitProvided -and $manualValid.Count -eq 0) {
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add('No usable MSYS2 bash in -BashPath candidates:')
        foreach ($outcome in $outcomes) {
            if ($outcome.Candidate.Source -ne 'BashPath') { continue }
            $reason = if ($outcome.Reason) { $outcome.Reason } else { 'unusable' }
            $rawText = if ([string]::IsNullOrWhiteSpace([string]$outcome.Candidate.Raw)) { '<empty>' } else { [string]$outcome.Candidate.Raw }
            $lines.Add("  - $rawText : $reason")
        }
        throw ($lines -join "`n")
    }
    if ($valid.Count -eq 0) {
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add('MSYS2 bash.exe not found. Pass -BashPath <msys2>\usr\bin\bash.exe.')
        foreach ($outcome in $outcomes) {
            $reason = if ($outcome.Reason) { $outcome.Reason } else { 'unusable' }
            $rawText = if ([string]::IsNullOrWhiteSpace([string]$outcome.Candidate.Raw)) { '<empty>' } else { [string]$outcome.Candidate.Raw }
            $lines.Add("  - [$($outcome.Candidate.Source)] $rawText : $reason")
        }
        throw ($lines -join "`n")
    }

    $selected = if ($manualValid.Count -gt 0) { $manualValid[0] } else { $valid[0] }
    $output = $selected.Path
    if ($DesktopDiscovery.ContainsKey($selected.Key)) {
        $output = [string]$DesktopDiscovery[$selected.Key]
    }
    return [pscustomobject]@{
        Bash = $output
        Source = $selected.Source
        IdentityKey = $selected.Key
        Valid = $valid
        Outcomes = $outcomes
    }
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
        $argumentLine = Join-WindowsArguments $Arguments
        $process = Start-Process -FilePath $cli -ArgumentList $argumentLine -NoNewWindow -Wait -PassThru `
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
            foreach ($key in @($previousEnv.Keys)) {
                $record = $previousEnv[$key]
                $existingKey = Get-EnvMapKey $currentEnv $key
                $presentNow = [bool]$existingKey
                if ($record['present']) {
                    $wanted = [string]$record['value']
                    if (-not $presentNow -or [string]$currentEnv[$existingKey] -ne $wanted) {
                        $targetKey = if ($existingKey) { $existingKey } else { $key }
                        Set-ServiceEnv $cli $targetKey $wanted
                    }
                }
                elseif ($presentNow) {
                    Unset-ServiceEnv $cli $existingKey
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
    Write-Host 'Run "opencode-cli.exe reload" or restart OpenCode Desktop to unload the plugin.'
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

$existingPluginBash = ''
if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
    $targetPath = Normalize-PluginPath $pluginPath
    foreach ($pluginEntry in @($config['plugins'])) {
        if ((Normalize-PluginPath (Get-PackageEntry $pluginEntry)) -ne $targetPath) { continue }
        $existingOptions = Get-EntryOptions $pluginEntry
        if ($existingOptions -is [System.Collections.IDictionary] -and $existingOptions.Contains('bash')) {
            $existingPluginBash = [string]$existingOptions['bash']
        }
        break
    }
}

$desktopDiscovery = @{}
$queryLive = (-not $NoServiceEnv)
Add-DesktopShellCandidates $desktopDiscovery $cli $ShellDiscoveryFile $queryLive
$explicitProvided = $PSBoundParameters.ContainsKey('BashPath')
$selection = Resolve-BashSelection -ExplicitBash $BashPath -ExplicitProvided $explicitProvided -State $state -ExistingPluginBash $existingPluginBash -DesktopDiscovery $desktopDiscovery
$bash = $selection.Bash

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
        $existingKey = Get-EnvMapKey $currentEnv $key
        if ($existingKey) {
            $record['present'] = $true
            $record['value'] = [string]$currentEnv[$existingKey]
        }
        $previousEnv[$key] = $record
    }
    $previous = [ordered]@{
        shell      = $previousShell
        serviceEnv = $previousEnv
    }
}

if (-not $previous.Contains('serviceEnv') -or $null -eq $previous['serviceEnv']) {
    $previous['serviceEnv'] = [ordered]@{}
}
$previousEnv = $previous['serviceEnv']
# State written by older installers has no PROMPT_COMMAND record; add it before
# this install changes it so uninstall can still restore the pre-install state.
foreach ($key in $managedEnv) {
    if ($previousEnv.Contains($key)) { continue }
    $record = [ordered]@{ present = $false; value = $null }
    $existingKey = Get-EnvMapKey $currentEnv $key
    if ($existingKey) {
        $record['present'] = $true
        $record['value'] = [string]$currentEnv[$existingKey]
    }
    $previousEnv[$key] = $record
}

# Earlier msys-shell builds tried to inject PATH into the service environment.
# opencode-pty rebuilds PATH from the Windows registry for the built-in
# terminal, so that override never helped it; undo it before switching to
# PROMPT_COMMAND and drop the record so uninstall does not touch PATH again.
if (-not $NoServiceEnv) {
    $legacyPathKey = Get-EnvMapKey $previousEnv 'PATH'
    if ($legacyPathKey) {
        $legacyPathRecord = $previousEnv[$legacyPathKey]
        $currentPathKey = Get-EnvMapKey $currentEnv 'PATH'
        if ($legacyPathRecord['present']) {
            $wantedLegacyPath = [string]$legacyPathRecord['value']
            if (-not $currentPathKey -or [string]$currentEnv[$currentPathKey] -ne $wantedLegacyPath) {
                $targetKey = if ($currentPathKey) { $currentPathKey } else { 'PATH' }
                Set-ServiceEnv $cli $targetKey $wantedLegacyPath
                $currentEnv[$targetKey] = $wantedLegacyPath
            }
        }
        elseif ($currentPathKey) {
            Unset-ServiceEnv $cli $currentPathKey
            $currentEnv.Remove($currentPathKey)
        }
        $previousEnv.Remove($legacyPathKey)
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
        PROMPT_COMMAND = $promptCommand
    }
    foreach ($key in $managedEnv) {
        $wanted = [string]$desired[$key]
        $existingKey = Get-EnvMapKey $currentEnv $key
        if ($existingKey -and [string]$currentEnv[$existingKey] -eq $wanted) { continue }
        $targetKey = if ($existingKey) { $existingKey } else { $key }
        Set-ServiceEnv $cli $targetKey $wanted
    }
}

Write-Host "msys-shell: registered in $configPath"
Write-Host "  plugin : $pluginPath"
Write-Host "  bash   : $bash"
Write-Host "  MSYSTEM: $msystemValue"
if (-not $NoServiceEnv) {
    Write-Host '  service environment: BASH_ENV, MSYSTEM, CHERE_INVOKING, PROMPT_COMMAND updated'
}
Write-Host ''
Write-Host 'Run "opencode-cli.exe reload" or restart OpenCode Desktop. Then run verify.ps1.'
Write-Host 'Uninstall with: powershell -File .\install.ps1 -Uninstall'
