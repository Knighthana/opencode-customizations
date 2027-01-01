# Isolated tests for interactive prompt branches (compiler choice, rebuild
# confirmation, .NET fallback confirmation). Prompts are mocked with Read-Host
# overrides; no real interactive console is required.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$BashPath
)

$ErrorActionPreference = 'Stop'
$pluginDir = Split-Path -Parent $PSScriptRoot
$compat = Join-Path $pluginDir '_compat.ps1'
. $compat

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-interactive-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

$stateDir = Join-Path $tempRoot 'state'
$sourceC = Join-Path $pluginDir 'msys-bash.c'
$sourceCs = Join-Path $pluginDir 'msys-bash.cs'
$Rebuild = $false
$Compiler = ''
$CscPath = ''
$AllowDotNetFallback = $false
$NonInteractive = $false

function Write-TextAtomic([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}
function Get-NormalizedPluginPath([string]$Value) {
    if (-not $Value) { return '' }
    return (($Value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

. (Join-Path $pluginDir '_wrapper.ps1')

$script:CanPromptValue = $true
function Test-CanPrompt { return $script:CanPromptValue }
$script:PromptLog = New-Object System.Collections.Generic.List[string]
$script:Answers = New-Object System.Collections.Generic.Queue[string]
function Set-Answers([string[]]$Values) {
    $script:PromptLog.Clear()
    $script:Answers.Clear()
    foreach ($v in @($Values)) { $script:Answers.Enqueue($v) }
}
function Read-Host {
    param([string]$Prompt)
    $script:PromptLog.Add([string]$Prompt)
    if ($script:Answers.Count -gt 0) { return $script:Answers.Dequeue() }
    return ''
}
function Set-CanPrompt([bool]$Value) {
    $script:CanPromptValue = $Value
}

$passed = 0
$failed = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    if ($Ok) { $script:passed++; Write-Host ("PASS  {0}" -f $Name) }
    else { $script:failed++; Write-Host ("FAIL  {0} {1}" -f $Name, $Detail) }
}

try {
    # 1. Multiple MSYS2 compilers: prompt and use the selected one.
    function Get-Msys2Compilers { param($MsysRoot, $HostArch, $Msystem) return @('C:\fake\gcc-one.exe', 'C:\fake\clang-two.exe') }
    Set-CanPrompt $true
    Set-Answers @('2')
    $entry = Select-BuildCompiler $BashPath 'x64' 'UCRT64'
    Check 'multiple compilers prompt and select 2' ($entry.Kind -eq 'native' -and $entry.Path -eq 'C:\fake\clang-two.exe' -and ($script:PromptLog -join '|') -match 'Choose compiler number') ("$($entry.Path) / $($script:PromptLog -join '|')")

    # 2. No MSYS2 compiler: decline .NET fallback -> fail; accept -> dotnet path.
    function Get-Msys2Compilers { param($MsysRoot, $HostArch, $Msystem) return @() }
    function Get-CscPath { return 'C:\fake\csc.exe' }
    Set-CanPrompt $true
    Set-Answers @('n')
    $declined = $null
    try { $null = Select-BuildCompiler $BashPath 'x64' 'UCRT64' } catch { $declined = $_ }
    Check 'no compiler + decline .NET fallback fails' ($null -ne $declined -and ([string]$declined.Exception.Message) -match 'cancelled')

    Set-Answers @('y')
    $fallback = Select-BuildCompiler $BashPath 'x64' 'UCRT64'
    Check 'no compiler + accept .NET fallback selects dotnet' ($fallback.Kind -eq 'dotnet' -and $fallback.Path -eq 'C:\fake\csc.exe' -and ($script:PromptLog -join '|') -match '\.NET Framework')

    # 3. Multiple MSYS2 compilers: noninteractive fails instead of choosing.
    function Get-Msys2Compilers { param($MsysRoot, $HostArch, $Msystem) return @('C:\fake\gcc-one.exe', 'C:\fake\clang-two.exe') }
    Set-CanPrompt $false
    $multiNonInteractive = $null
    try { $null = Select-BuildCompiler $BashPath 'x64' 'UCRT64' } catch { $multiNonInteractive = $_ }
    Check 'noninteractive multiple compilers fails' ($null -ne $multiNonInteractive -and ([string]$multiNonInteractive.Exception.Message) -match 'Multiple MSYS2 compilers')

    # 4. Explicit rebuild with a real compiler produces a validated plan.
    $wrapperVersion = [string](ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $pluginDir 'wrapper-version.json')))['version']
    $realRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $BashPath))
    $realGcc = Join-Path $realRoot 'ucrt64\bin\gcc.exe'
    if (Test-Path -LiteralPath $realGcc -PathType Leaf) {
        function Get-Msys2Compilers { param($MsysRoot, $HostArch, $Msystem) return @($script:RealGcc) }
        $script:RealGcc = $realGcc
        $script:Rebuild = $true
        $plan = Get-WrapperPlan -Config ([ordered]@{}) -Bash $BashPath -Msystem 'UCRT64' -ExpectedVersion $wrapperVersion -HostArch 'x64'
        try {
            Check 'explicit rebuild compiles and records reason' ($plan.Mode -eq 'compiled-msys2' -and [string]$plan.RebuildReason -match 'explicit -Rebuild' -and (Test-Path -LiteralPath $plan.SourcePath -PathType Leaf))
        }
        finally {
            $script:Rebuild = $false
            if ($plan.TempDir -and (Test-Path -LiteralPath $plan.TempDir)) {
                Remove-Item -LiteralPath $plan.TempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
