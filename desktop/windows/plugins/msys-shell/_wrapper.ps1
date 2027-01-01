# Wrapper acquisition helpers for msys-shell install.ps1.
# Dot-sourced by install.ps1 (uses its script variables: $stateDir,
# $sourceC, $sourceCs, $Rebuild, $Compiler, $CscPath, $AllowDotNetFallback).
#
# Contract:
#   - ABI code and dotted wrapper version are separate: ABI mismatch forces a
#     rebuild; an older version is replaced even when ABI matches.
#   - PE architecture is checked before ever executing a candidate binary.
#   - Wrappers are compiled locally from source; machine paths/MSYSTEM live in
#     .conf/log only.
#   - Any prompt has a noninteractive path (-Compiler/-CscPath/-AllowDotNetFallback/
#     -NonInteractive) and never blocks on redirected stdin.

function Get-CscPath {
    $candidates = @()
    if ($env:SystemRoot) {
        $candidates += (Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe')
        $candidates += (Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
    }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return $null
}

function Get-HostArchitecture {
    $value = $env:PROCESSOR_ARCHITEW6432
    if (-not $value) { $value = $env:PROCESSOR_ARCHITECTURE }
    switch (([string]$value).ToUpperInvariant()) {
        'AMD64' { return 'x64' }
        'ARM64' { return 'arm64' }
        'X86' { return 'x86' }
        default { return 'unknown' }
    }
}

function Get-PeInfo([string]$Path) {
    try {
        $b = [IO.File]::ReadAllBytes($Path)
        if ($b.Length -lt 64 -or $b[0] -ne 0x4D -or $b[1] -ne 0x5A) { return $null }
        $pe = [BitConverter]::ToInt32($b, 0x3C)
        if ($pe -lt 0 -or $pe + 24 -gt $b.Length) { return $null }
        if ($b[$pe] -ne 0x50 -or $b[$pe + 1] -ne 0x45 -or $b[$pe + 2] -ne 0 -or $b[$pe + 3] -ne 0) { return $null }
        $machine = [BitConverter]::ToUInt16($b, $pe + 4)
        $numSections = [BitConverter]::ToUInt16($b, $pe + 6)
        $optSize = [BitConverter]::ToUInt16($b, $pe + 20)
        $opt = $pe + 24
        if ($opt + 2 -gt $b.Length) { return $null }
        $magic = [BitConverter]::ToUInt16($b, $opt)
        $arch = switch ($machine) {
            0x8664 { 'x64' }
            0xAA64 { 'arm64' }
            0x14C { 'x86' }
            0x1C4 { 'arm' }
            default { 'unknown' }
        }
        $isClr = $false
        $isAnyCpu = $false
        $corFlags = 0
        $ddOffset = if ($magic -eq 0x20B) { $opt + 112 } else { $opt + 96 }
        if ($ddOffset + 14 * 8 + 8 -le $b.Length) {
            $clrRva = [BitConverter]::ToUInt32($b, $ddOffset + 14 * 8)
            $clrSize = [BitConverter]::ToUInt32($b, $ddOffset + 14 * 8 + 4)
            if ($clrRva -ne 0 -and $clrSize -ge 24) {
                $secStart = $opt + $optSize
                $clrOffset = -1
                for ($i = 0; $i -lt $numSections; $i++) {
                    $s = $secStart + $i * 40
                    if ($s + 40 -gt $b.Length) { break }
                    $vsize = [BitConverter]::ToUInt32($b, $s + 8)
                    $vaddr = [BitConverter]::ToUInt32($b, $s + 12)
                    $rawSize = [BitConverter]::ToUInt32($b, $s + 16)
                    $rawPtr = [BitConverter]::ToUInt32($b, $s + 20)
                    $span = [Math]::Max([uint32]$vsize, [uint32]$rawSize)
                    if ($clrRva -ge $vaddr -and $clrRva -lt ($vaddr + $span)) {
                        $clrOffset = [int]($rawPtr + ($clrRva - $vaddr))
                        break
                    }
                }
                if ($clrOffset -ge 0 -and $clrOffset + 20 -le $b.Length) {
                    $isClr = $true
                    $corFlags = [BitConverter]::ToUInt32($b, $clrOffset + 16)
                    $isAnyCpu = (($corFlags -band 1) -ne 0) -and (($corFlags -band 2) -eq 0)
                }
            }
        }
        if ($isClr -and $isAnyCpu) { $arch = 'anycpu' }
        return [pscustomobject]@{
            Architecture = $arch
            IsClr = $isClr
            CorFlags = $corFlags
            Machine = $machine
        }
    }
    catch {
        return $null
    }
}

function Invoke-ExeProcess {
    param(
        [string]$File,
        [string]$Arguments,
        [hashtable]$EnvVars = @{},
        [switch]$CleanEnv,
        [int]$TimeoutMs = 10000
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($CleanEnv) {
        $psi.EnvironmentVariables.Clear()
        $psi.EnvironmentVariables['SystemRoot'] = $env:SystemRoot
        $psi.EnvironmentVariables['USERPROFILE'] = $env:USERPROFILE
        $psi.EnvironmentVariables['PATH'] = (Join-Path $env:SystemRoot 'System32')
    }
    foreach ($key in @($EnvVars.Keys)) {
        $psi.EnvironmentVariables[[string]$key] = [string]$EnvVars[$key]
    }
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    try {
        [void]$process.Start()
    }
    catch {
        return [pscustomobject]@{ Code = -1; Out = ''; Err = $_.Exception.Message }
    }
    if (-not $process.WaitForExit($TimeoutMs)) {
        try { $process.Kill() } catch {}
        return [pscustomobject]@{ Code = -1; Out = ''; Err = 'timeout' }
    }
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    return [pscustomobject]@{
        Code = $process.ExitCode
        Out = $stdout.Trim()
        Err = $stderr.Trim()
    }
}

function ConvertTo-WrapperVersion([string]$Value) {
    if ($Value -notmatch '^\d+\.\d+\.\d+$') { return $null }
    try { return [version]$Value } catch { return $null }
}

function Get-WrapperInfo([string]$ExePath) {
    $result = Invoke-ExeProcess -File $ExePath -Arguments '--msys-bash-info' -TimeoutMs 5000
    if ($result.Code -ne 0) { return $null }
    $abi = -1
    $wrapperVersion = ''
    foreach ($line in ($result.Out -split "`r?`n")) {
        $eq = $line.IndexOf('=')
        if ($eq -le 0) { continue }
        $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
        $value = $line.Substring($eq + 1).Trim()
        if ($key -eq 'abi') {
            $parsed = 0
            if ([int]::TryParse($value, [ref]$parsed)) { $abi = $parsed }
        }
        elseif ($key -eq 'version') {
            $wrapperVersion = $value
        }
    }
    if ($abi -lt 0 -or $null -eq (ConvertTo-WrapperVersion $wrapperVersion)) { return $null }
    return [pscustomobject]@{ Abi = $abi; Version = $wrapperVersion }
}

function Test-WrapperBinary {
    param(
        [string]$ExePath,
        [string]$Bash,
        [string]$Msystem,
        [int]$ExpectedAbi,
        [string]$ExpectedVersion,
        [ValidateSet('native', 'anycpu')]
        [string]$ArchKind,
        [string]$HostArch
    )
    $expectedVersionValue = ConvertTo-WrapperVersion $ExpectedVersion
    if ($null -eq $expectedVersionValue) { throw "invalid expected wrapper version: $ExpectedVersion" }
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { throw "wrapper binary missing: $ExePath" }
    $pe = Get-PeInfo $ExePath
    if ($null -eq $pe) { throw "not a PE executable: $ExePath" }
    if ($ArchKind -eq 'native') {
        if ($pe.Architecture -ne $HostArch) {
            throw "wrapper architecture mismatch: got $($pe.Architecture), expected $HostArch"
        }
    }
    elseif ($ArchKind -eq 'anycpu') {
        if ($pe.Architecture -ne 'anycpu') {
            throw "wrapper architecture mismatch: got $($pe.Architecture), expected AnyCPU IL"
        }
    }
    $info = Get-WrapperInfo $ExePath
    if ($null -eq $info) { throw "wrapper does not answer --msys-bash-info: $ExePath" }
    if ($info.Abi -ne $ExpectedAbi) { throw "wrapper ABI mismatch: got $($info.Abi), expected $ExpectedAbi" }
    $infoVersionValue = ConvertTo-WrapperVersion $info.Version
    if ($infoVersionValue.CompareTo($expectedVersionValue) -lt 0) {
        throw "wrapper version is too old: got $($info.Version), expected at least $ExpectedVersion"
    }

    $probeDir = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-probe-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
    try {
        $probeExe = Join-Path $probeDir 'msys-bash.exe'
        [IO.File]::Copy($ExePath, $probeExe, $true)
        Write-TextAtomic (Join-Path $probeDir 'msys-bash.conf') ("bash=$Bash`nmsystem=$Msystem`n")
        $argsLine = Join-WindowsArguments @('-c', 'printf "%s\n" "$MSYSTEM"; printf "%s\n" "$1"; exit 7', '--', 'probe-ok')
        $probe = Invoke-ExeProcess -File $probeExe -Arguments $argsLine -CleanEnv -TimeoutMs 15000
        $lines = @($probe.Out -split "`r?`n")
        if ($probe.Code -ne 7 -or $lines -notcontains $Msystem.ToUpperInvariant() -or $lines -notcontains 'probe-ok') {
            throw "wrapper probe failed (code=$($probe.Code) out=$($probe.Out) err=$($probe.Err))"
        }
    }
    finally {
        Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    return [pscustomobject]@{
        Abi = $info.Abi
        Version = $info.Version
        Architecture = $pe.Architecture
        Sha256 = (Get-FileHash -LiteralPath $ExePath -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

function Get-Msys2Root([string]$BashPath) {
    $resolved = Resolve-CandidatePath $BashPath
    if (-not $resolved) { return $null }
    return (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $resolved)))
}

function Get-Msys2Compilers([string]$MsysRoot, [string]$HostArch, [string]$Msystem) {
    $prefixes = @()
    $msysPrefix = switch ($Msystem.ToUpperInvariant()) {
        'UCRT64' { 'ucrt64' }
        'MINGW64' { 'mingw64' }
        'CLANG64' { 'clang64' }
        'CLANGARM64' { 'clangarm64' }
        default { '' }
    }
    if ($HostArch -eq 'x64') {
        if ($msysPrefix -in @('ucrt64', 'mingw64', 'clang64')) { $prefixes += $msysPrefix }
        foreach ($p in @('ucrt64', 'mingw64', 'clang64')) {
            if ($prefixes -notcontains $p) { $prefixes += $p }
        }
    }
    elseif ($HostArch -eq 'arm64') {
        $prefixes = @('clangarm64')
    }
    else {
        return @()
    }

    $found = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($prefix in $prefixes) {
        $bin = Join-Path $MsysRoot (Join-Path $prefix 'bin')
        foreach ($name in @('gcc.exe', 'clang.exe', 'cc.exe')) {
            $candidate = Join-Path $bin $name
            if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
            $identity = Get-FileIdentity $candidate
            $key = if ($identity) { $identity.Key } else { $candidate.ToLowerInvariant() }
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $found.Add($candidate)
        }
    }
    return @($found)
}

function Resolve-ExplicitCompiler([string]$Value, [string]$ExplicitCsc) {
    if ($Value) {
        $leaf = [IO.Path]::GetFileName($Value)
        if ($Value -ieq 'csc' -or $Value -ieq 'csc.exe' -or $leaf -ieq 'csc.exe') {
            $path = if ($Value -ieq 'csc' -or $Value -ieq 'csc.exe') { Get-CscPath } else { $Value }
            if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "Compiler not found: $Value; no files were changed."
            }
            return [pscustomobject]@{ Kind = 'dotnet'; Path = (Resolve-Path -LiteralPath $path).Path }
        }
        if (Test-Path -LiteralPath $Value -PathType Leaf) {
            return [pscustomobject]@{ Kind = 'native'; Path = (Resolve-Path -LiteralPath $Value).Path }
        }
        $cmd = Get-Command $Value -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -and (Test-Path -LiteralPath $cmd.Source -PathType Leaf)) {
            return [pscustomobject]@{ Kind = 'native'; Path = $cmd.Source }
        }
        throw "Compiler not found: $Value; no files were changed."
    }
    if ($ExplicitCsc) {
        if (-not (Test-Path -LiteralPath $ExplicitCsc -PathType Leaf)) {
            throw "CscPath not found: $ExplicitCsc; no files were changed."
        }
        return [pscustomobject]@{ Kind = 'dotnet'; Path = (Resolve-Path -LiteralPath $ExplicitCsc).Path }
    }
    return $null
}

function Get-CompilerVersion([string]$Path) {
    try {
        if ([IO.Path]::GetFileName($Path) -ieq 'csc.exe') {
            return ([Diagnostics.FileVersionInfo]::GetVersionInfo($Path)).ProductVersion
        }
        $line = & $Path --version 2>&1 | Select-Object -First 1
        if ($line) { return ([string]$line).Trim() }
    }
    catch {}
    return ''
}

function Test-CanPrompt {
    if ($NonInteractive) { return $false }
    try { return -not [Console]::IsInputRedirected } catch { return $false }
}

function Select-BuildCompiler([string]$BashPath, [string]$HostArch, [string]$Msystem) {
    $explicit = Resolve-ExplicitCompiler $Compiler $CscPath
    if ($explicit) { return [pscustomobject]@{ Kind = $explicit.Kind; Path = $explicit.Path } }

    $msysRoot = Get-Msys2Root $BashPath
    $compilers = @()
    if ($msysRoot) { $compilers = @(Get-Msys2Compilers $msysRoot $HostArch $Msystem) }
    if ($compilers.Count -eq 1) {
        return [pscustomobject]@{ Kind = 'native'; Path = $compilers[0] }
    }
    if ($compilers.Count -gt 1) {
        if (-not (Test-CanPrompt)) {
            throw ("Multiple MSYS2 compilers found: " + ($compilers -join ', ') + ". Rerun with -Compiler <path>; no files were changed.")
        }
        Write-Host 'Multiple MSYS2 compilers found:'
        for ($i = 0; $i -lt $compilers.Count; $i++) {
            Write-Host ("  [{0}] {1}" -f ($i + 1), $compilers[$i])
        }
        $answer = Read-Host 'Choose compiler number'
        $index = 0
        if (-not [int]::TryParse([string]$answer, [ref]$index) -or $index -lt 1 -or $index -gt $compilers.Count) {
            throw 'Invalid compiler choice; no files were changed.'
        }
        return [pscustomobject]@{ Kind = 'native'; Path = $compilers[$index - 1] }
    }

    if ($AllowDotNetFallback) {
        $csc = Get-CscPath
        if (-not $csc) { throw 'Windows .NET Framework csc.exe (v4.0.30319) not found; no files were changed.' }
        return [pscustomobject]@{ Kind = 'dotnet'; Path = $csc }
    }
    if (-not (Test-CanPrompt)) {
        throw 'No MSYS2 compiler (gcc/clang/cc) found. Rerun with -Compiler <path>, -CscPath <path>, or -AllowDotNetFallback; no files were changed.'
    }
    $answer = Read-Host 'No MSYS2 compiler found. Use Windows .NET Framework csc.exe? [y/N]'
    if ([string]$answer -notmatch '^(?i)y(es)?$') {
        throw 'Installation cancelled: no compiler available; no files were changed.'
    }
    $csc = Get-CscPath
    if (-not $csc) { throw 'Windows .NET Framework csc.exe (v4.0.30319) not found; no files were changed.' }
    return [pscustomobject]@{ Kind = 'dotnet'; Path = $csc }
}

function Invoke-CompilerCommand([string]$Path, [string[]]$Arguments) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = @(& $Path @Arguments 2>&1 | ForEach-Object { [string]$_ })
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ Code = $code; Output = $output }
}

function Get-WrapperTargetName([int]$Abi, [string]$Version, [string]$Sha256) {
    return ("msys-bash-a{0}-v{1}-{2}.exe" -f $Abi, $Version, $Sha256.Substring(0, 12))
}

function Get-WrapperPlan {
    param(
        $Config,
        [string]$Bash,
        [string]$Msystem,
        [int]$ExpectedAbi,
        [string]$ExpectedVersion,
        [string]$HostArch
    )
    $compileRequested = $Rebuild -or [bool]$Compiler -or [bool]$CscPath
    $existingPath = if ($Config.Contains('shell')) { [string]$Config['shell'] } else { '' }
    if (-not $compileRequested -and $existingPath) {
        try {
            $stateNorm = Get-NormalizedPluginPath $stateDir
            $shellNorm = Get-NormalizedPluginPath $existingPath
            $leaf = Split-Path -Leaf ($existingPath -replace '\\', '/')
            $expectedVersionValue = ConvertTo-WrapperVersion $ExpectedVersion
            if ($shellNorm.StartsWith($stateNorm + '/') -and $leaf -match '^msys-bash-a(\d+)-v(\d+\.\d+\.\d+)-[0-9a-f]{12}\.exe$') {
                $encodedAbi = [int]$Matches[1]
                $encodedVersionValue = ConvertTo-WrapperVersion $Matches[2]
                if ($null -ne $expectedVersionValue -and $null -ne $encodedVersionValue -and $encodedAbi -eq $ExpectedAbi -and $encodedVersionValue.CompareTo($expectedVersionValue) -ge 0 -and (Test-Path -LiteralPath $existingPath -PathType Leaf)) {
                    $pe = Get-PeInfo $existingPath
                    if ($null -ne $pe -and ($pe.Architecture -eq $HostArch -or $pe.Architecture -eq 'anycpu')) {
                        $info = Get-WrapperInfo $existingPath
                        if ($null -ne $info -and $info.Abi -eq $ExpectedAbi) {
                            $infoVersionValue = ConvertTo-WrapperVersion $info.Version
                            if ($null -ne $infoVersionValue -and $infoVersionValue.CompareTo($expectedVersionValue) -ge 0) {
                                $sha = (Get-FileHash -LiteralPath $existingPath -Algorithm SHA256).Hash.ToLowerInvariant()
                                return [pscustomobject]@{
                                    Action = 'reused'
                                    Mode = 'reused'
                                    SourcePath = $existingPath
                                    TargetPath = ($existingPath -replace '\\', '/')
                                    TargetFileName = $leaf
                                    TempDir = $null
                                    Abi = $info.Abi
                                    Version = $info.Version
                                    Arch = $pe.Architecture
                                    Sha256 = $sha
                                    Compiler = 'existing'
                                    CompilerVersion = 'existing'
                                    Source = 'existing'
                                    RebuildReason = ''
                                }
                            }
                        }
                    }
                }
            }
        }
        catch {}
    }

    if ($compileRequested) {
        if ($Rebuild) { $rebuildReason = 'explicit -Rebuild' }
        elseif ($Compiler) { $rebuildReason = "explicit -Compiler $Compiler" }
        elseif ($CscPath) { $rebuildReason = "explicit -CscPath $CscPath" }
        else { $rebuildReason = 'explicit compile request' }
    }
    else {
        $rebuildReason = 'no reusable wrapper'
    }

    $choice = Select-BuildCompiler $Bash $HostArch $Msystem
    $tempDir = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-build-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
    try {
        $tempExe = Join-Path $tempDir 'msys-bash.exe'
        if ($choice.Kind -eq 'native') {
            if (-not (Test-Path -LiteralPath $sourceC -PathType Leaf)) { throw "native wrapper source not found: $sourceC" }
            $compile = Invoke-CompilerCommand $choice.Path @('-O2', '-s', '-municode', '-static-libgcc', '-o', $tempExe, $sourceC)
            if ($compile.Code -ne 0 -or -not (Test-Path -LiteralPath $tempExe -PathType Leaf)) {
                throw ("native wrapper build failed:`n" + ($compile.Output -join "`n"))
            }
            $validated = Test-WrapperBinary -ExePath $tempExe -Bash $Bash -Msystem $Msystem -ExpectedAbi $ExpectedAbi -ExpectedVersion $ExpectedVersion -ArchKind 'native' -HostArch $HostArch
            $mode = 'compiled-msys2'
            $sourceDesc = 'msys-bash.c'
        }
        else {
            if (-not (Test-Path -LiteralPath $sourceCs -PathType Leaf)) { throw "dotnet wrapper source not found: $sourceCs" }
            $compile = Invoke-CompilerCommand $choice.Path @('-nologo', '-target:exe', '-platform:anycpu', '-optimize+', "-out:$tempExe", $sourceCs)
            if ($compile.Code -ne 0 -or -not (Test-Path -LiteralPath $tempExe -PathType Leaf)) {
                throw ("dotnet wrapper build failed:`n" + ($compile.Output -join "`n"))
            }
            $validated = Test-WrapperBinary -ExePath $tempExe -Bash $Bash -Msystem $Msystem -ExpectedAbi $ExpectedAbi -ExpectedVersion $ExpectedVersion -ArchKind 'anycpu' -HostArch $HostArch
            $mode = 'compiled-dotnet'
            $sourceDesc = 'msys-bash.cs'
        }
        $compilerVersion = Get-CompilerVersion $choice.Path
        $targetName = Get-WrapperTargetName $validated.Abi $validated.Version $validated.Sha256
        $targetFull = Join-Path $stateDir $targetName
        return [pscustomobject]@{
            Action = $mode
            Mode = $mode
            SourcePath = $tempExe
            TargetPath = ($targetFull -replace '\\', '/')
            TargetFileName = $targetName
            TempDir = $tempDir
            Abi = $validated.Abi
            Version = $validated.Version
            Arch = $validated.Architecture
            Sha256 = $validated.Sha256
            Compiler = $choice.Path
            CompilerVersion = $compilerVersion
            Source = $sourceDesc
            RebuildReason = $rebuildReason
        }
    }
    catch {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }
}
