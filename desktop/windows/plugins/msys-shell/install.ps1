<#
.SYNOPSIS
    Install or uninstall the msys-shell MSYS2 bash wrapper.

.DESCRIPTION
    Install:
      - runs all checks first (JSON config, bash candidate, wrapper compile);
      - backs up opencode.json once, before the first install;
      - creates a small wrapper executable + per-wrapper config under
        <configDir>\msys-shell\;
      - writes an install log describing created files and the backup;
      - edits opencode.json last, changing only its `shell` key to the wrapper.

    Uninstall:
      - restores the whole opencode.json backup (or removes opencode.json if
        it did not exist before install);
      - removes the wrapper directory, backup and install log.

    No background service environment is read or modified.

.PARAMETER Uninstall
    Restore the pre-install opencode.json backup and remove wrapper files.

.PARAMETER BashPath
    Ordered list of candidate paths to <msys2>\usr\bin\bash.exe. Invalid
    entries are skipped; if the whole explicit list is unusable the installer
    fails instead of falling back to automatic discovery.

.PARAMETER Msystem
    MSYS2 environment prefix: UCRT64 (default), MINGW64, MINGW32, CLANG64,
    CLANG32, CLANGARM64, or MSYS.

.PARAMETER ConfigDir
    Global OpenCode config directory. Defaults to %USERPROFILE%\.config\opencode.

.PARAMETER CliPath
    Path to opencode-cli.exe, used only for optional /api/config/shell
    discovery de-duplication. Defaults to the bundled CLI.

.PARAMETER ShellDiscoveryFile
    Optional file with the JSON output of /api/config/shell; avoids calling
    the CLI (useful offline and in tests).

.PARAMETER ExtraPath
    Additional directories placed in the wrapper shell's PATH after the
    MSYS2 toolchain directories and before the inherited Windows PATH.
    Stored as repeatable `extra_path=` lines in the wrapper .conf. Omit to
    preserve existing extra_path lines from the current wrapper config; pass
    an empty array to clear them. Does not modify Windows user/system PATH.
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [string[]]$BashPath,
    [ValidateSet("UCRT64", "MINGW64", "MINGW32", "CLANG64", "CLANG32", "CLANGARM64", "MSYS")]
    [string]$Msystem = "UCRT64",
    [string]$ConfigDir,
    [string]$CliPath,
    [string]$ShellDiscoveryFile,
    [switch]$Rebuild,
    [string]$Compiler,
    [string]$CscPath,
    [switch]$AllowDotNetFallback,
    [switch]$NonInteractive,
    [string[]]$ExtraPath
)

$ErrorActionPreference = 'Stop'

$compat = Join-Path $PSScriptRoot '_compat.ps1'
if (-not (Test-Path -LiteralPath $compat)) {
    throw "shared helper not found: $compat"
}
. $compat
$wrapperHelpers = Join-Path $PSScriptRoot '_wrapper.ps1'
if (-not (Test-Path -LiteralPath $wrapperHelpers)) { throw "wrapper helper not found: $wrapperHelpers" }
. $wrapperHelpers

$pluginDir = $PSScriptRoot
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path $HOME '.config\opencode' }
$configPath = Join-Path $configDir 'opencode.json'
$jsoncPath = Join-Path $configDir 'opencode.jsonc'
$backupPath = Join-Path $configDir 'opencode.json.msys-shell.bak'
$logPath = Join-Path $configDir 'msys-shell.install-log.json'
$legacyStatePath = Join-Path $configDir 'msys-shell.state.json'
$stateDir = Join-Path $configDir 'msys-shell'
$sourceC = Join-Path $pluginDir 'msys-bash.c'
$sourceCs = Join-Path $pluginDir 'msys-bash.cs'
$versionPath = Join-Path $pluginDir 'wrapper-version.json'
$msystemValue = $Msystem.ToUpperInvariant()
$legacyPromptCommand = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
$pluginPathNorm = (((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()

function Get-NormalizedPluginPath([string]$Value) {
    if (-not $Value) { return '' }
    return (($Value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

function Get-PluginEntryPackage([object]$Entry) {
    if ($Entry -is [string]) { return $Entry }
    if ($Entry -is [System.Collections.IDictionary] -and $Entry.Contains('package')) {
        return [string]$Entry['package']
    }
    return $null
}

# Removes old msys-shell plugin entries from a config object before it is
# backed up or written. Returns the removed package strings.
function Remove-LegacyPluginEntries([object]$Config) {
    $removed = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Config -or -not $Config.Contains('plugins') -or $null -eq $Config['plugins']) {
        return @()
    }
    $kept = New-Object System.Collections.Generic.List[object]
    foreach ($entry in @($Config['plugins'])) {
        $package = Get-PluginEntryPackage $entry
        $norm = Get-NormalizedPluginPath $package
        $isLegacy = $false
        if ($norm) {
            if ($norm -eq $pluginPathNorm) { $isLegacy = $true }
            elseif ($norm -match '(^|/)msys-shell$') { $isLegacy = $true }
        }
        if ($isLegacy) {
            $removed.Add([string]$package)
        }
        else {
            $kept.Add($entry)
        }
    }
    if ($removed.Count -gt 0) {
        if ($kept.Count -eq 0) {
            $Config.Remove('plugins')
        }
        else {
            $Config['plugins'] = $kept.ToArray()
        }
    }
    return @($removed)
}

# Removes known leftovers of the old service-environment implementation from
# service.json. Returns the removed variable names.
function Clear-LegacyServiceEnv([string]$Dir) {
    $removed = @()
    $servicePath = Join-Path $Dir 'service.json'
    if (-not (Test-Path -LiteralPath $servicePath -PathType Leaf)) { return @() }
    try {
        $root = ConvertFrom-JsonHashtable (Read-Utf8Text $servicePath)
    }
    catch {
        Write-Warning "Could not parse $servicePath; skipping legacy service env cleanup."
        return @()
    }
    if ($null -eq $root -or -not $root.Contains('env') -or $null -eq $root['env']) { return @() }
    $envMap = $root['env']
    if (-not ($envMap -is [System.Collections.IDictionary])) { return @() }
    $legacyFound = $false
    foreach ($key in @($envMap.Keys)) {
        $k = [string]$key
        $v = [string]$envMap[$key]
        if ($k -ieq 'BASH_ENV') {
            if ((Get-NormalizedPluginPath $v) -match '(^|/)plugins/msys-shell/bash-env\.sh$' -or (Get-NormalizedPluginPath $v) -match '(^|/)msys-shell/bash-env\.sh$') {
                $legacyFound = $true
            }
        }
        if ($k -ieq 'PROMPT_COMMAND' -and $v -ceq $legacyPromptCommand) {
            $legacyFound = $true
        }
    }
    if (-not $legacyFound) { return @() }
    foreach ($managed in @('BASH_ENV', 'MSYSTEM', 'CHERE_INVOKING', 'PROMPT_COMMAND')) {
        $foundKey = $null
        foreach ($key in @($envMap.Keys)) {
            if ([string]$key -ieq $managed) { $foundKey = [string]$key; break }
        }
        if ($foundKey) {
            $envMap.Remove($foundKey)
            $removed += $managed
        }
    }
    if ($envMap.Count -eq 0) {
        $root.Remove('env')
    }
    Write-TextAtomic $servicePath ($root | ConvertTo-Json -Depth 50)
    return @($removed)
}

if (Test-Path -LiteralPath $jsoncPath) {
    throw @"
Found $jsoncPath.
This installer only edits opencode.json and cannot safely rewrite opencode.jsonc
without losing comments/formatting. Move the settings into opencode.json and
rerun, or merge by hand.
"@
}

function Read-ConfExtraPaths([string]$Path) {
    $items = New-Object System.Collections.Generic.List[string]
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
    try {
        foreach ($rawLine in ((Read-Utf8Text $Path) -split "`r?`n")) {
            $line = $rawLine.Trim()
            if (-not $line -or $line.StartsWith('#')) { continue }
            $eq = $line.IndexOf('=')
            if ($eq -le 0) { continue }
            $key = $line.Substring(0, $eq).Trim()
            if ($key -ieq 'extra_path') {
                $value = $line.Substring($eq + 1).Trim()
                if ($value) { $items.Add($value) }
            }
        }
    }
    catch {}
    return @($items)
}

function Normalize-ExtraPathList([string[]]$Values) {
    $items = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($item in @($Values)) {
        if ($null -eq $item) { continue }
        $value = ([string]$item).Trim()
        if (-not $value) { continue }
        if ($value -match '[\r\n]') { throw 'Invalid -ExtraPath value: newline characters are not allowed.' }
        $key = $value.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $items.Add($value)
    }
    return @($items)
}

function Write-TextAtomic([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $temp = $Path + '.tmp-' + [Guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($temp, $Text, $script:Utf8NoBom)
        if (Test-Path -LiteralPath $Path) {
            Move-Item -LiteralPath $temp -Destination $Path -Force
        }
        else {
            [IO.File]::Move($temp, $Path)
        }
    }
    finally {
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        }
    }
}

function Write-BytesAtomic([string]$Path, [byte[]]$Bytes) {
    $temp = $Path + '.tmp-' + [Guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllBytes($temp, $Bytes)
        if (Test-Path -LiteralPath $Path) {
            Move-Item -LiteralPath $temp -Destination $Path -Force
        }
        else {
            [IO.File]::Move($temp, $Path)
        }
    }
    finally {
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        }
    }
}

$currentLocation = ''
try { $currentLocation = (Get-Location).ProviderPath } catch { $currentLocation = (Get-Location).Path }

function New-CandidateRecord([string]$Raw, [string]$Source, [bool]$AutoLayout) {
    return [pscustomobject]@{ Raw = $Raw; Source = $Source; AutoLayout = $AutoLayout }
}

function Resolve-Cli {
    if ($CliPath) { return $CliPath }
    if ($env:LOCALAPPDATA) {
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

function Add-DesktopShellCandidates([hashtable]$Map, [string]$Cli, [string]$DiscoveryFile) {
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
    elseif ($Cli -and (Test-Path -LiteralPath $Cli -PathType Leaf)) {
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
        [object]$PriorLog,
        [hashtable]$DesktopDiscovery
    )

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
    if ($PriorLog -and $PriorLog.Contains('bash') -and $PriorLog['bash']) {
        $candidates.Add((New-CandidateRecord ([string]$PriorLog['bash']) 'log' $false))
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
    }
}

# Read only what preflight needs; no files are modified before every check passes.
$priorLog = $null
if (Test-Path -LiteralPath $logPath) {
    try {
        $priorLog = ConvertFrom-JsonHashtable (Read-Utf8Text $logPath)
    }
    catch {
        throw "Could not parse install log $logPath. Restore from backup manually or remove the log: $($_.Exception.Message)"
    }
}

if ($Uninstall) {
    if ($null -eq $priorLog) {
        Write-Host "msys-shell: no install log at $logPath; nothing to uninstall."
        exit 0
    }
    $configExistedBefore = $true
    if ($priorLog.Contains('configExisted')) { $configExistedBefore = [bool]$priorLog['configExisted'] }
    if ($configExistedBefore) {
        if (-not (Test-Path -LiteralPath $backupPath -PathType Leaf)) {
            throw "Backup $backupPath is missing; cannot restore opencode.json. Restore it manually using the install log."
        }
        $bytes = [IO.File]::ReadAllBytes($backupPath)
        Write-BytesAtomic $configPath $bytes
    }
    elseif (Test-Path -LiteralPath $configPath) {
        Remove-Item -LiteralPath $configPath -Force
    }
    $dirRemoved = $true
    if (Test-Path -LiteralPath $stateDir) {
        try { Remove-Item -LiteralPath $stateDir -Recurse -Force -ErrorAction Stop }
        catch {
            $dirRemoved = $false
            Write-Warning "Could not fully remove $stateDir (a running wrapper may hold a file): $($_.Exception.Message)"
        }
    }
    if (-not $dirRemoved) {
        # Keep the backup and install log so uninstall can be retried after
        # leaving the wrapped shell; config itself has already been restored.
        Write-Host "msys-shell: opencode.json restored, but wrapper files are still in use."
        Write-Host 'Run "install.ps1 -Uninstall" again from a normal terminal (or after switching shell) to finish cleanup.'
        exit 0
    }
    if (Test-Path -LiteralPath $backupPath) {
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $legacyStatePath) {
        Remove-Item -LiteralPath $legacyStatePath -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
    Write-Host "msys-shell: uninstalled (config restored from backup)."
    Write-Host 'Run "opencode-cli.exe reload" or restart OpenCode Desktop.'
    exit 0
}

# ------------------------------- preflight -------------------------------
$configExisted = Test-Path -LiteralPath $configPath
$config = [ordered]@{}
$originalConfigBytes = $null
if ($configExisted) {
    try {
        $originalConfigBytes = [IO.File]::ReadAllBytes($configPath)
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        if ($null -eq $config) { $config = [ordered]@{} }
    }
    catch {
        throw "Could not parse $configPath as JSON. Fix it before installing."
    }
}
$removedConfigEntries = @(Remove-LegacyPluginEntries $config)

$extraPathProvided = $PSBoundParameters.ContainsKey('ExtraPath')
if ($extraPathProvided) {
    $extraPaths = @(Normalize-ExtraPathList $ExtraPath)
}
else {
    $previousConfPath = $null
    if ($config.Contains('shell') -and $config['shell']) {
        try {
            $candidateConf = [IO.Path]::ChangeExtension([string]$config['shell'], '.conf')
            if ($candidateConf -and (Test-Path -LiteralPath $candidateConf -PathType Leaf)) {
                $previousConfPath = $candidateConf
            }
        }
        catch {}
    }
    $extraPaths = @(Normalize-ExtraPathList @(Read-ConfExtraPaths $previousConfPath))
}

$desktopDiscovery = @{}
$cli = Resolve-Cli
Add-DesktopShellCandidates $desktopDiscovery $cli $ShellDiscoveryFile
$explicitProvided = $PSBoundParameters.ContainsKey('BashPath')
$selection = Resolve-BashSelection -ExplicitBash $BashPath -ExplicitProvided $explicitProvided -PriorLog $priorLog -DesktopDiscovery $desktopDiscovery
$bash = $selection.Bash

# Resolve/acquire wrapper before touching backup or opencode.json. Failure,
# missing compiler, user refusal and probe failure must leave config untouched.
if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
    throw "wrapper version file not found: $versionPath"
}
$versionInfo = ConvertFrom-JsonHashtable (Read-Utf8Text $versionPath)
$expectedVersion = [string]$versionInfo['version']
$hostArch = Get-HostArchitecture
$plan = Get-WrapperPlan -Config $config -Bash $bash -Msystem $msystemValue -ExpectedVersion $expectedVersion -HostArch $hostArch

try {

# Backup handling: only a backup recorded by an install log is trusted on
# reinstall. Without a log (first install of this scheme), always refresh or
# remove any leftover .bak so an unowned stale file can never be restored.
$removedBackupEntries = @()
if ($null -ne $priorLog) {
    $configExistedBefore = if ($priorLog.Contains('configExisted')) { [bool]$priorLog['configExisted'] } else { Test-Path -LiteralPath $backupPath -PathType Leaf }
    $previousShell = if ($priorLog.Contains('previousShell')) { $priorLog['previousShell'] } else { $null }
    if ($configExistedBefore) {
        if (-not (Test-Path -LiteralPath $backupPath -PathType Leaf)) {
            throw "Install log records a backup but $backupPath is missing; restore opencode.json manually or remove the log."
        }
        try {
            $backupConfig = ConvertFrom-JsonHashtable (Read-Utf8Text $backupPath)
            if ($null -ne $backupConfig) {
                $removedBackupEntries = @(Remove-LegacyPluginEntries $backupConfig)
                if ($removedBackupEntries.Count -gt 0) {
                    Write-TextAtomic $backupPath ($backupConfig | ConvertTo-Json -Depth 100)
                }
            }
        }
        catch {
            throw "Could not parse backup $backupPath as JSON: $($_.Exception.Message)"
        }
    }
}
else {
    $configExistedBefore = $configExisted
    $previousShell = [ordered]@{ present = $false; value = $null }
    if ($config.Contains('shell')) {
        $previousShell['present'] = $true
        $previousShell['value'] = $config['shell']
    }
    if ($configExistedBefore) {
        if ($removedConfigEntries.Count -gt 0) {
            # Backup must not resurrect the old plugin entry: store the
            # sanitized config (old shell, plugin entries removed).
            Write-TextAtomic $backupPath ($config | ConvertTo-Json -Depth 100)
        }
        else {
            Write-BytesAtomic $backupPath $originalConfigBytes
        }
    }
    elseif (Test-Path -LiteralPath $backupPath) {
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
    }
}

if ($plan.Action -eq 'reused') {
    $wrapperPath = $plan.TargetPath
    $confPath = [IO.Path]::ChangeExtension($wrapperPath, '.conf')
}
else {
    New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
    $targetWin = $plan.TargetPath
    $needCopy = $true
    if (Test-Path -LiteralPath $targetWin -PathType Leaf) {
        $existingSha = (Get-FileHash -LiteralPath $targetWin -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingSha -eq $plan.Sha256) { $needCopy = $false }
    }
    if ($needCopy) {
        [IO.File]::Copy($plan.SourcePath, $targetWin, $true)
    }
    $wrapperPath = $plan.TargetPath
    $confPath = [IO.Path]::ChangeExtension($wrapperPath, '.conf')
}
if ($plan.TempDir -and (Test-Path -LiteralPath $plan.TempDir)) {
    Remove-Item -LiteralPath $plan.TempDir -Recurse -Force -ErrorAction SilentlyContinue
}
$confLines = @("bash=$bash", "msystem=$msystemValue")
foreach ($extra in @($extraPaths)) { $confLines += "extra_path=$extra" }
Write-TextAtomic $confPath (($confLines -join "`n") + "`n")

# Simple leftover cleanup (no migration framework): old wrapper files, old
# state file, and obvious old service-env variables are removed when found.
$legacyFilesRemoved = New-Object System.Collections.Generic.List[string]
foreach ($file in @(Get-ChildItem -LiteralPath $stateDir -File -ErrorAction SilentlyContinue)) {
    $full = ($file.FullName -replace '\\', '/').ToLowerInvariant()
    $keepExe = $wrapperPath.ToLowerInvariant()
    $keepConf = ($confPath -replace '\\', '/').ToLowerInvariant()
    if ($full -eq $keepExe -or $full -eq $keepConf) { continue }
    try {
        Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
        $legacyFilesRemoved.Add($file.Name)
    }
    catch {}
}
$legacyStateRemoved = $false
if (Test-Path -LiteralPath $legacyStatePath) {
    Remove-Item -LiteralPath $legacyStatePath -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $legacyStatePath)) { $legacyStateRemoved = $true }
}
$legacyServiceEnvRemoved = @(Clear-LegacyServiceEnv $configDir)
$removedLegacyAll = @((@($removedConfigEntries) + @($removedBackupEntries)) | Select-Object -Unique)
$changedKeys = @('shell')
if ($removedConfigEntries.Count -gt 0) { $changedKeys = @('plugins', 'shell') }

# Write the operation log before changing config; config is the last write.
$logData = [ordered]@{
    version               = 3
    kind                  = 'install-log'
    installedAtUtc        = [DateTime]::UtcNow.ToString('o')
    config                = ($configPath -replace '\\', '/')
    configExisted         = $configExistedBefore
    backup                = if ($configExistedBefore) { $backupPath -replace '\\', '/' } else { $null }
    wrapperDir            = $stateDir -replace '\\', '/'
    files                 = @(
        ($wrapperPath),
        ($confPath -replace '\\', '/')
    )
    changedKeys           = @($changedKeys)
    previousShell         = $previousShell
    bash                  = $bash
    msystem               = $msystemValue
    extraPaths            = @($extraPaths)
    removedLegacyPlugins  = @($removedLegacyAll)
    legacyStateRemoved    = $legacyStateRemoved
    legacyServiceEnvRemoved = @($legacyServiceEnvRemoved)
    legacyFilesRemoved    = @($legacyFilesRemoved)
    wrapperMode           = $plan.Mode
    wrapperVersion        = $plan.Version
    wrapperArch           = $plan.Arch
    wrapperSha256         = $plan.Sha256
    wrapperSource         = $plan.Source
    wrapperCompiler       = $plan.Compiler
    wrapperCompilerVersion = $plan.CompilerVersion
    wrapperRebuildReason  = $plan.RebuildReason
}
Write-TextAtomic $logPath ($logData | ConvertTo-Json -Depth 20)

$config['shell'] = $wrapperPath
Write-TextAtomic $configPath ($config | ConvertTo-Json -Depth 100)

}
finally {
    if ($null -ne $plan -and $plan.TempDir -and (Test-Path -LiteralPath $plan.TempDir)) {
        Remove-Item -LiteralPath $plan.TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "msys-shell: installed."
Write-Host "  bash   : $bash"
Write-Host "  MSYSTEM: $msystemValue"
if (@($extraPaths).Count -gt 0) {
    Write-Host ("  extra PATH: {0}" -f (@($extraPaths) -join '; '))
}
Write-Host "  shell  : $wrapperPath"
Write-Host ("  wrapper: {0} (version={1}, {2})" -f $plan.Mode, $plan.Version, $plan.Arch)
if ($plan.Mode -like 'compiled-*') {
    Write-Host ("  compiler: {0} ({1})" -f $plan.Compiler, $plan.CompilerVersion)
    if ($plan.RebuildReason) { Write-Host ("  rebuild : {0}" -f $plan.RebuildReason) }
}
if ($configExistedBefore) {
    Write-Host "  backup : $backupPath"
}
Write-Host ''
Write-Host 'Run "opencode-cli.exe reload" or restart OpenCode Desktop, then verify.ps1.'
Write-Host 'Uninstall with: powershell -File .\install.ps1 -Uninstall'
exit 0
