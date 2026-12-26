# Checks that msys-shell is installed, points at a usable MSYS2 bash, and is
# loaded by the OpenCode Desktop background service.
#
#   powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
#   pwsh        -File .\desktop\windows\plugins\msys-shell\verify.ps1
#
# Exit code 0 = everything passed, 1 = something needs attention.

[CmdletBinding()]
param(
    [switch]$Deep,
    [string]$ConfigDir,
    [switch]$NoServiceEnv
)

$ErrorActionPreference = 'Stop'

$compat = Join-Path $PSScriptRoot '_compat.ps1'
if (-not (Test-Path -LiteralPath $compat)) {
    throw "shared helper not found: $compat"
}
. $compat

$pluginDir = $PSScriptRoot
$pluginPath = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')
$configDir = if ($ConfigDir) { $ConfigDir } else { Join-Path $HOME '.config\opencode' }
$configPath = Join-Path $configDir 'opencode.json'
$statePath = Join-Path $configDir 'msys-shell.state.json'
$desktopRoot = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'
# Rune (2.6+) uses opencode-desktop.exe + root opencode-cli.exe; Electron
# (2.5.1 and earlier) used OpenCode.exe + resources\opencode-cli.exe.
$desktopExe = @(
    (Join-Path $desktopRoot 'opencode-desktop.exe'),
    (Join-Path $desktopRoot 'OpenCode.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $desktopExe) { $desktopExe = Join-Path $desktopRoot 'opencode-desktop.exe' }
$cli = @(
    (Join-Path $desktopRoot 'opencode-cli.exe'),
    (Join-Path $desktopRoot 'resources\opencode-cli.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $cli) { $cli = Join-Path $desktopRoot 'opencode-cli.exe' }

$checks = New-Object System.Collections.Generic.List[object]

function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}

function Normalize-PluginPath([string]$value) {
    if (-not $value) { return '' }
    return (($value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

function Get-PackageEntry([object]$entry) {
    if ($entry -is [string]) { return $entry }
    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('package')) {
        return [string]$entry['package']
    }
    return $null
}

function Invoke-NativeText([string]$File, [string[]]$Arguments) {
    $stdout = [IO.Path]::GetTempFileName()
    $stderr = [IO.Path]::GetTempFileName()
    try {
        Start-Process -FilePath $File -ArgumentList $Arguments -NoNewWindow -Wait `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr | Out-Null
        return Read-Utf8Text $stdout
    }
    finally {
        Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
    }
}

$version = ''
$versionFile = Join-Path $desktopRoot 'opencode-cli.version'
$desktopVersion = 'unknown'
if (Test-Path -LiteralPath $versionFile) {
    # Rune (2.6+) keeps the Desktop/CLI version here; the launcher exe's
    # ProductVersion is only the installer stub version (1.1.1).
    $desktopVersion = (Read-Utf8Text $versionFile).Trim()
}
elseif (Test-Path -LiteralPath $desktopExe) {
    $desktopVersion = (Get-Item -LiteralPath $desktopExe).VersionInfo.ProductVersion
}
$cliOk = Test-Path -LiteralPath $cli
if ($cliOk) {
    $version = (Invoke-NativeText $cli @('--version')).Trim()
    Add-Check 'CLI reachable' ($version -match 'opencode') $version
}
else {
    Add-Check 'CLI reachable' $false $cli
}

foreach ($file in @('index.ts', 'bash-env.sh', 'install.ps1', 'verify.ps1', '_compat.ps1')) {
    Add-Check ("File present: {0}" -f $file) (Test-Path -LiteralPath (Join-Path $pluginDir $file)) (Join-Path $pluginDir $file)
}

if ($Deep) {
    $installCode = Read-Utf8Text (Join-Path $pluginDir 'install.ps1')
    $indexCode = Read-Utf8Text (Join-Path $pluginDir 'index.ts')
    $compatCode = Read-Utf8Text (Join-Path $pluginDir '_compat.ps1')
    Add-Check 'Install accepts ordered bash candidates' ($installCode -match '\[string\[\]\]\s*\$BashPath') ''
    Add-Check 'Install reads Desktop shell discovery' ($installCode -match '/api/config/shell' -and $installCode -match '\$ShellDiscoveryFile') ''
    Add-Check 'Install reports unusable explicit list' ($installCode -match 'No usable MSYS2 bash') ''
    Add-Check 'Install manages PROMPT_COMMAND for the built-in terminal' ($installCode -match "managedEnv\s*=\s*@\([^)]*'PROMPT_COMMAND'") ''
    Add-Check 'CLI arguments are quoted for Windows' ($compatCode -match 'function\s+Join-WindowsArguments' -and $installCode -match 'Join-WindowsArguments\s+\$Arguments') ''
    Add-Check 'File identity handles junctions and file IDs' ($compatCode -match 'function\s+Get-FileIdentity' -and $compatCode -match 'GetFinalPathNameByHandle|GetFileInformationByHandle') ''
    Add-Check 'Shell hook requires matching configured bash' ($indexCode -match 'function\s+isConfiguredBash' -and $indexCode -match 'isConfiguredBash\(event\.shell[,)]') ''
}

Add-Check 'Global config present' (Test-Path -LiteralPath $configPath) $configPath

$configured = $false
$entryOptions = $null
$bash = ''
$msystem = ''
$envScript = ''
$configShell = ''
$configOk = $false
$configError = ''

if (Test-Path -LiteralPath $configPath) {
    try {
        $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
        $configOk = $true
        $normalized = Normalize-PluginPath $pluginPath
        if ($config.Contains('plugins') -and $null -ne $config['plugins']) {
            $entry = @($config['plugins']) | Where-Object {
                (Normalize-PluginPath (Get-PackageEntry $_)) -eq $normalized
            } | Select-Object -First 1
            if ($entry) {
                $configured = $true
                if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('options')) {
                    $entryOptions = $entry['options']
                }
            }
        }
        if ($config.Contains('shell')) { $configShell = [string]$config['shell'] }
    }
    catch {
        $configError = $_.Exception.Message
    }
}

Add-Check 'Global config parses as JSON' $configOk $configError
Add-Check 'Config points at this plugin' ([bool]$configured) $pluginPath

if ($entryOptions -is [System.Collections.IDictionary]) {
    if ($entryOptions.Contains('bash')) { $bash = [string]$entryOptions['bash'] }
    if ($entryOptions.Contains('msystem')) { $msystem = [string]$entryOptions['msystem'] }
    if ($entryOptions.Contains('envScript')) { $envScript = [string]$entryOptions['envScript'] }
}
Add-Check 'Plugin options present' ([bool]$bash -and [bool]$msystem -and [bool]$envScript) ("bash=$bash msystem=$msystem envScript=$envScript")

$bashOk = $bash -and (Test-Path -LiteralPath $bash -PathType Leaf)
Add-Check 'Configured MSYS2 bash exists' ([bool]$bashOk) $bash
$envScriptOk = $envScript -and (Test-Path -LiteralPath $envScript -PathType Leaf)
Add-Check 'Configured BASH_ENV script exists' ([bool]$envScriptOk) $envScript

$shellMatches = $bash -and ((Normalize-PluginPath $configShell) -eq (Normalize-PluginPath $bash))
Add-Check 'Config shell matches plugin bash' ([bool]$shellMatches) $configShell

$stateOk = $false
$stateDetail = 'missing'
$previous = $null
if (Test-Path -LiteralPath $statePath) {
    try {
        $state = ConvertFrom-JsonHashtable (Read-Utf8Text $statePath)
        $stateOk = $state.Contains('previous') -and $state['previous'].Contains('shell') -and $state['previous'].Contains('serviceEnv')
        if ($stateOk) { $previous = $state['previous'] }
        $stateDetail = if ($stateOk) { 'previous values recorded for rollback' } else { 'missing previous fields' }
    }
    catch {
        $stateDetail = $_.Exception.Message
    }
}
Add-Check 'Rollback state present and valid' $stateOk $stateDetail

$listed = $false
$pluginLine = ''
if ($cliOk) {
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $plugins = Invoke-NativeText $cli @('plugin', 'list')
        $line = ($plugins -split "`n" | Where-Object { $_ -match "(?m)^\s*msys-shell\s" } | Select-Object -First 1)
        if ($line) {
            $listed = $true
            $pluginLine = $line.Trim()
            break
        }
        Start-Sleep -Milliseconds 700
    }
}
Add-Check 'Server lists msys-shell' $listed $pluginLine

if (-not $NoServiceEnv -and $cliOk) {
    try {
        $envText = (Invoke-NativeText $cli @('service', 'get', 'env')).Trim()
        $serviceEnv = if ($envText) { ConvertFrom-JsonHashtable $envText } else { [ordered]@{} }
        $bashKey = Get-EnvMapKey $serviceEnv 'BASH_ENV'
        $msystemKey = Get-EnvMapKey $serviceEnv 'MSYSTEM'
        $chereKey = Get-EnvMapKey $serviceEnv 'CHERE_INVOKING'
        $promptKey = Get-EnvMapKey $serviceEnv 'PROMPT_COMMAND'
        $bashEnv = if ($bashKey) { [string]$serviceEnv[$bashKey] } else { '' }
        $envMsystem = if ($msystemKey) { [string]$serviceEnv[$msystemKey] } else { '' }
        $chere = if ($chereKey) { [string]$serviceEnv[$chereKey] } else { '' }
        $promptCommand = if ($promptKey) { [string]$serviceEnv[$promptKey] } else { '' }
        $expectedPromptCommand = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
        Add-Check 'Service BASH_ENV matches plugin script' ((Normalize-PluginPath $bashEnv) -eq (Normalize-PluginPath $envScript)) $bashEnv
        Add-Check 'Service MSYSTEM matches plugin option' ($msystem -and ($envMsystem -ieq $msystem)) $envMsystem
        Add-Check 'Service CHERE_INVOKING is enabled' ($chere -eq '1') $chere
        Add-Check 'Service PROMPT_COMMAND sources BASH_ENV' ($promptCommand -eq $expectedPromptCommand) $promptCommand
    }
    catch {
        Add-Check 'Service environment readable' $false $_.Exception.Message
    }
}

Write-Host ''
Write-Host 'OpenCode Desktop msys-shell verification'
Write-Host '-----------------------------------------'
Write-Host ("Desktop {0} / CLI {1}" -f $desktopVersion, $version)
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
Write-Host 'See README.md > Limits and rerun install.ps1 if the repository moved.'
exit 1
