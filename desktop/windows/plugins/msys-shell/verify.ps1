# Checks that msys-shell is installed and that its shell wrapper works.
#
#   powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
#   pwsh        -File .\desktop\windows\plugins\msys-shell\verify.ps1
#
# Exit code 0 = everything passed, 1 = something needs attention.

[CmdletBinding()]
param(
    [switch]$Deep,
    [string]$ConfigDir
)

$ErrorActionPreference = 'Stop'

$compat = Join-Path $PSScriptRoot '_compat.ps1'
if (-not (Test-Path -LiteralPath $compat)) {
    throw "shared helper not found: $compat"
}
. $compat

$pluginDir = $PSScriptRoot
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path $HOME '.config\opencode' }
$configPath = Join-Path $configDir 'opencode.json'
$backupPath = Join-Path $configDir 'opencode.json.msys-shell.bak'
$logPath = Join-Path $configDir 'msys-shell.install-log.json'
$legacyStatePath = Join-Path $configDir 'msys-shell.state.json'
$servicePath = Join-Path $configDir 'service.json'
$pluginPathNorm = (((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
$legacyPromptCommand = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
$stateDir = Join-Path $configDir 'msys-shell'
$desktopRoot = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'
$desktopExe = @(
    (Join-Path $desktopRoot 'opencode-desktop.exe'),
    (Join-Path $desktopRoot 'OpenCode.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $desktopExe) { $desktopExe = Join-Path $desktopRoot 'opencode-desktop.exe' }

$checks = New-Object System.Collections.Generic.List[object]

function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}

function Test-HasLegacyPluginEntry([object]$Config) {
    if ($null -eq $Config -or -not ($Config -is [System.Collections.IDictionary]) -or -not $Config.Contains('plugins') -or $null -eq $Config['plugins']) {
        return $false
    }
    foreach ($entry in @($Config['plugins'])) {
        $package = $null
        if ($entry -is [string]) { $package = $entry }
        elseif ($entry -is [System.Collections.IDictionary] -and $entry.Contains('package')) { $package = [string]$entry['package'] }
        if (-not $package) { continue }
        $norm = (($package -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
        if ($norm -eq $pluginPathNorm -or $norm -match '(^|/)msys-shell$') { return $true }
    }
    return $false
}

function Test-LegacyServiceEnv([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $service = ConvertFrom-JsonHashtable (Read-Utf8Text $Path)
        if ($null -eq $service -or -not $service.Contains('env') -or $null -eq $service['env']) { return $false }
        foreach ($key in @($service['env'].Keys)) {
            $k = [string]$key
            $v = [string]$service['env'][$key]
            if ($k -ieq 'BASH_ENV') {
                $norm = ($v -replace '\\', '/').ToLowerInvariant()
                if ($norm -match '(^|/)plugins/msys-shell/bash-env\.sh$' -or $norm -match '(^|/)msys-shell/bash-env\.sh$') { return $true }
            }
            if ($k -ieq 'PROMPT_COMMAND' -and $v -ceq $legacyPromptCommand) { return $true }
        }
    }
    catch {}
    return $false
}

function Invoke-WrapperProbe([string]$Wrapper, [string[]]$Arguments, [string]$WorkingDirectory = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Wrapper
    $psi.Arguments = (Join-WindowsArguments $Arguments)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    $psi.EnvironmentVariables.Clear()
    $psi.EnvironmentVariables['SystemRoot'] = $env:SystemRoot
    $psi.EnvironmentVariables['USERPROFILE'] = $env:USERPROFILE
    $psi.EnvironmentVariables['PATH'] = (Join-Path $env:SystemRoot 'System32')
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    return [pscustomobject]@{
        Code = $process.ExitCode
        Out  = $stdout.Trim()
        Err  = $stderr.Trim()
    }
}

$versionFile = Join-Path $desktopRoot 'opencode-cli.version'
$desktopVersion = 'unknown'
if (Test-Path -LiteralPath $versionFile) {
    $desktopVersion = (Read-Utf8Text $versionFile).Trim()
}
elseif (Test-Path -LiteralPath $desktopExe) {
    $desktopVersion = (Get-Item -LiteralPath $desktopExe).VersionInfo.ProductVersion
}

foreach ($file in @('msys-bash.c', 'msys-bash.cs', 'wrapper-version.json', 'install.ps1', 'verify.ps1', '_compat.ps1', '_wrapper.ps1')) {
    Add-Check ("File present: {0}" -f $file) (Test-Path -LiteralPath (Join-Path $pluginDir $file)) (Join-Path $pluginDir $file)
}

Add-Check 'Global config present' (Test-Path -LiteralPath $configPath) $configPath

$configOk = $false
$configError = ''
$configShell = ''
if (Test-Path -LiteralPath $configPath) {
    try {
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        $configOk = $true
        if ($config.Contains('shell')) { $configShell = [string]$config['shell'] }
    }
    catch {
        $configError = $_.Exception.Message
    }
}
Add-Check 'Global config parses as JSON' $configOk $configError
if ($configOk) {
    Add-Check 'No legacy msys-shell plugin entry in config' (-not (Test-HasLegacyPluginEntry $config)) ''
}
Add-Check 'No legacy state file' (-not (Test-Path -LiteralPath $legacyStatePath)) $legacyStatePath
Add-Check 'No legacy service environment leftovers' (-not (Test-LegacyServiceEnv $servicePath)) $servicePath

$log = $null
$logOk = $false
$logDetail = 'missing'
if (Test-Path -LiteralPath $logPath) {
    try {
        $log = ConvertFrom-JsonHashtable (Read-Utf8Text $logPath)
        $logOk = $log.Contains('version') -and $log.Contains('configExisted') -and $log.Contains('files') -and $log.Contains('changedKeys') -and $log.Contains('wrapperMode') -and $log.Contains('wrapperVersion')
        $logDetail = if ($logOk) { 'install log present' } else { 'missing log fields' }
    }
    catch {
        $logDetail = $_.Exception.Message
    }
}
Add-Check 'Install log present and valid' $logOk $logDetail

$wrapper = $configShell
$wrapperOk = $wrapper -and (Test-Path -LiteralPath $wrapper -PathType Leaf)
Add-Check 'Configured shell wrapper exists' ([bool]$wrapperOk) $wrapper
$confPath = if ($wrapper) { [IO.Path]::ChangeExtension($wrapper, '.conf') } else { '' }
$confOk = $confPath -and (Test-Path -LiteralPath $confPath -PathType Leaf)
Add-Check 'Wrapper config exists' ([bool]$confOk) $confPath

$bash = ''
$msystem = ''
if ($confOk) {
    foreach ($rawLine in ((Read-Utf8Text $confPath) -split "`r?`n")) {
        $line = $rawLine.Trim()
        $eq = $line.IndexOf('=')
        if ($eq -le 0) { continue }
        $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        $value = $line.Substring($eq + 1).Trim()
        if ($key -eq 'bash') { $bash = $value }
        elseif ($key -eq 'msystem') { $msystem = $value }
    }
}
Add-Check 'Wrapper config names existing bash and MSYSTEM' (($bash -and (Test-Path -LiteralPath $bash -PathType Leaf)) -and [bool]$msystem) ("bash=$bash msystem=$msystem")

if ($logOk -and $log['configExisted']) {
    $backupExists = Test-Path -LiteralPath $backupPath -PathType Leaf
    Add-Check 'Backup exists for rollback' $backupExists $backupPath
    if ($backupExists) {
        $backupLegacy = $true
        try {
            $backupConfig = ConvertFrom-JsonHashtable (Read-Utf8Text $backupPath)
            $backupLegacy = Test-HasLegacyPluginEntry $backupConfig
        }
        catch {}
        Add-Check 'Backup has no legacy msys-shell plugin entry' (-not $backupLegacy) $backupPath
    }
}

if ($wrapperOk -and $bash -and $msystem) {
    $prefix = switch ($msystem.ToUpperInvariant()) {
        'UCRT64' { '/ucrt64' }
        'MINGW64' { '/mingw64' }
        'MINGW32' { '/mingw32' }
        'CLANG64' { '/clang64' }
        'CLANG32' { '/clang32' }
        'CLANGARM64' { '/clangarm64' }
        default { '' }
    }
    $probe = Invoke-WrapperProbe $wrapper @('-c', 'printf "%s\n" "$MSYSTEM"; printf "%s\n" "$PATH"; command -v ls; command -v cmd.exe')
    $lines = @($probe.Out -split "`r?`n")
    $probeMsystem = if ($lines.Count -gt 0) { $lines[0] } else { '' }
    $probePath = if ($lines.Count -gt 1) { $lines[1] } else { '' }
    $probeLs = if ($lines.Count -gt 2) { $lines[2] } else { '' }
    $probeCmd = if ($lines.Count -gt 3) { $lines[3] } else { '' }
    $expectedPrefix = if ($prefix) { "$prefix/bin:/usr/local/bin:/usr/bin:/bin" } else { '/usr/local/bin:/usr/bin:/bin' }
    Add-Check 'Wrapper exits successfully' ($probe.Code -eq 0) $probe.Err
    Add-Check 'Wrapper sets MSYSTEM' ($probeMsystem -ceq $msystem.ToUpperInvariant()) $probeMsystem
    Add-Check 'Wrapper sets POSIX toolchain PATH' ($probePath.StartsWith($expectedPrefix)) $probePath
    Add-Check 'Wrapper resolves shell utilities' ($probeLs -match '(^|/)ls(\.exe)?$') $probeLs
    Add-Check 'Wrapper resolves converted Windows PATH tools' ($probeCmd -match 'cmd\.exe$') $probeCmd
} else {
    Add-Check 'Wrapper exits successfully' $false 'wrapper/bash/msystem unavailable'
    Add-Check 'Wrapper sets MSYSTEM' $false ''
    Add-Check 'Wrapper sets POSIX toolchain PATH' $false ''
    Add-Check 'Wrapper resolves shell utilities' $false ''
    Add-Check 'Wrapper resolves converted Windows PATH tools' $false ''
}

if ($wrapperOk) {
    $versionPath = Join-Path $pluginDir 'wrapper-version.json'
    $expectedVersion = ''
    if (Test-Path -LiteralPath $versionPath -PathType Leaf) {
        try {
            $versionInfo = ConvertFrom-JsonHashtable (Read-Utf8Text $versionPath)
            $expectedVersion = [string]$versionInfo['version']
        } catch {}
    }
    $infoProbe = Invoke-WrapperProbe $wrapper @('--msys-bash-info')
    $actualVersion = ''
    foreach ($line in ($infoProbe.Out -split "`r?`n")) {
        $eq = $line.IndexOf('=')
        if ($eq -le 0) { continue }
        $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        $value = $line.Substring($eq + 1).Trim()
        if ($key -eq 'version') { $actualVersion = $value }
    }
    $versionOk = $false
    if ($expectedVersion -match '^\d+\.\d+\.\d+$' -and $actualVersion -match '^\d+\.\d+\.\d+$') {
        try {
            $expectedValue = [version]$expectedVersion
            $actualValue = [version]$actualVersion
            $versionOk = $actualValue.Major -eq $expectedValue.Major -and $actualValue.CompareTo($expectedValue) -ge 0
        } catch { $versionOk = $false }
    }
    Add-Check 'Wrapper reports compatible version' ($infoProbe.Code -eq 0 -and $versionOk) ("version=$actualVersion expected major=$($expectedVersion.Split('.')[0]) version>=$expectedVersion")

    $pwshProbe = Invoke-WrapperProbe $wrapper @('-c', 'command -v pwsh')
    if ($pwshProbe.Code -ne 0 -or -not $pwshProbe.Out.Trim()) {
        Write-Host ''
        Write-Host 'WARN  pwsh (PowerShell 7) is not visible in the wrapper shell PATH.'
        Write-Host '      Add its install directory with install.ps1 -ExtraPath "<dir>" or an extra_path= line'
        Write-Host '      in the wrapper .conf, or add that directory to the Windows user PATH.'
        Write-Host '      powershell.exe still resolves to Windows PowerShell 5.1.'
    }
}

if ($Deep -and $wrapperOk) {
    $quoteProbe = Invoke-WrapperProbe $wrapper @('-c', 'printf "%s\n" "$1"; exit 7', '--', 'a b"c')
    Add-Check 'Wrapper forwards quoted arguments' ($quoteProbe.Out -ceq 'a b"c') $quoteProbe.Out
    Add-Check 'Wrapper propagates exit code' ($quoteProbe.Code -eq 7) ([string]$quoteProbe.Code)

    $cwd = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-cwd-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $cwd | Out-Null
    try {
        [IO.File]::WriteAllText((Join-Path $cwd 'probe.txt'), 'cwd-ok', $script:Utf8NoBom)
        $cwdProbe = Invoke-WrapperProbe $wrapper @('-c', 'cat probe.txt') $cwd
        Add-Check 'Wrapper preserves working directory' ($cwdProbe.Code -eq 0 -and $cwdProbe.Out -ceq 'cwd-ok') $cwdProbe.Out
    }
    finally {
        Remove-Item -LiteralPath $cwd -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
Write-Host 'OpenCode Desktop msys-shell verification'
Write-Host '-----------------------------------------'
Write-Host ("Desktop {0}" -f $desktopVersion)
Write-Host ''

foreach ($check in $checks) {
    $mark = if ($check.Ok) { 'PASS' } else { 'FAIL' }
    Write-Host ("[{0}] {1}" -f $mark, $check.Name)
    if ($check.Detail) { Write-Host ("       {0}" -f $check.Detail) }
}

$failed = @($checks | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) {
    Write-Host 'All checks passed.'
    Write-Host 'Check the agent shell manually with: echo "$BASH_VERSION" && type gcc'
    exit 0
}

Write-Host "$($failed.Count) check(s) failed."
Write-Host 'See README.md > Limits and rerun install.ps1 if needed.'
exit 1
