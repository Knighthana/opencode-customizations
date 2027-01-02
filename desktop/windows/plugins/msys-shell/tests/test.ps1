# Installer / rollback / wrapper behavior tests for msys-shell.
# Uses temporary config directories and an offline discovery file, so it never
# touches the real OpenCode config or background service. Wrapper behavior is
# exercised against a real MSYS2 bash, discovered the same way as install.ps1:
# MSYS2_BASH_PATH / MSYS2_ROOT, PATH entries ending in usr\bin, or common
# per-user/per-machine install roots.
#
#   powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
#   pwsh        -File .\desktop\windows\plugins\msys-shell\tests\test.ps1

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$pluginDir = Split-Path -Parent $PSScriptRoot
$pluginPath = ((Resolve-Path -LiteralPath $pluginDir).Path -replace '\\', '/').TrimEnd('/')
$install = Join-Path $pluginDir 'install.ps1'
$compat = Join-Path $pluginDir '_compat.ps1'
. $compat
$wrapperVersion = [string](ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $pluginDir 'wrapper-version.json')))['version']

function Find-TestBash {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:MSYS2_BASH_PATH) { $candidates.Add($env:MSYS2_BASH_PATH) }
    if ($env:MSYS2_ROOT) { $candidates.Add((Join-Path $env:MSYS2_ROOT 'usr\bin\bash.exe')) }
    if ($env:PATH) {
        foreach ($entry in ($env:PATH -split ';')) {
            $dir = $entry.Trim().Trim('"')
            if (-not $dir) { continue }
            try {
                $dir = [Environment]::ExpandEnvironmentVariables($dir)
                if (-not [IO.Path]::IsPathRooted($dir)) { continue }
                $dir = [IO.Path]::GetFullPath($dir)
            }
            catch { continue }
            $leaf = Split-Path -Leaf $dir
            $parentLeaf = Split-Path -Leaf (Split-Path -Parent $dir)
            if ($leaf -ine 'bin' -or $parentLeaf -ine 'usr') { continue }
            $candidates.Add((Join-Path $dir 'bash.exe'))
        }
    }
    if ($env:SystemDrive) { $candidates.Add((Join-Path $env:SystemDrive 'msys64\usr\bin\bash.exe')) }
    if ($env:LOCALAPPDATA) { $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\msys64\usr\bin\bash.exe')) }
    if ($env:ProgramFiles) { $candidates.Add((Join-Path $env:ProgramFiles 'msys64\usr\bin\bash.exe')) }
    if (${env:ProgramFiles(x86)}) { $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'msys64\usr\bin\bash.exe')) }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    throw 'MSYS2 bash.exe not found for behavior tests. Add MSYS2 usr\bin to PATH, install to a common location, or set MSYS2_BASH_PATH / MSYS2_ROOT.'
}

function ConvertTo-MsysPath([string]$WinPath) {
    if ($WinPath -match '^([A-Za-z]):[\\/](.*)$') {
        return '/' + $Matches[1].ToLowerInvariant() + '/' + ($Matches[2] -replace '\\', '/')
    }
    return ($WinPath -replace '\\', '/')
}

$realBash = Find-TestBash
$realBashNorm = ($realBash -replace '\\', '/')
$realRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $realBash))
$realGcc = Join-Path $realRoot 'ucrt64\bin\gcc.exe'
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc -PathType Leaf)) {
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
$compileParams = @{}
if (Test-Path -LiteralPath $realGcc -PathType Leaf) {
    $compileParams['Compiler'] = $realGcc
}
elseif (Test-Path -LiteralPath $csc -PathType Leaf) {
    $compileParams['CscPath'] = $csc
}
else {
    throw 'No local compiler (MSYS2 gcc or Windows .NET Framework csc.exe) found for behavior tests.'
}
$root = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-test-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $root | Out-Null
$emptyDiscovery = Join-Path $root 'empty-discovery.json'
Write-Utf8Text $emptyDiscovery '[]'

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

function Read-ConfigFrom([string]$Dir) {
    return ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $Dir 'opencode.json'))
}

function Write-ConfigTo([string]$Dir, [object]$Config) {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    Write-Utf8Text (Join-Path $Dir 'opencode.json') ($Config | ConvertTo-Json -Depth 100)
}

function Get-Log([string]$Dir) {
    $path = Join-Path $Dir 'msys-shell.install-log.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return ConvertFrom-JsonHashtable (Read-Utf8Text $path)
}

function Test-ConfigHasLegacyPlugin([object]$Config) {
    if ($null -eq $Config -or -not $Config.Contains('plugins') -or $null -eq $Config['plugins']) { return $false }
    foreach ($entry in @($Config['plugins'])) {
        $package = if ($entry -is [string]) { $entry } elseif ($entry -is [System.Collections.IDictionary] -and $entry.Contains('package')) { [string]$entry['package'] } else { $null }
        if (-not $package) { continue }
        $norm = (($package -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
        if ($norm -eq $pluginPath.ToLowerInvariant() -or $norm -match '(^|/)msys-shell$') { return $true }
    }
    return $false
}

$privateConsoleSource = @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public sealed class MsysShellPrivateConsoleResult
{
    public int ExitCode;
    public byte[] StandardOutput;
    public byte[] StandardError;
}

public static class MsysShellPrivateConsole
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct STARTUPINFO
    {
        public int cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public int dwX;
        public int dwY;
        public int dwXSize;
        public int dwYSize;
        public int dwXCountChars;
        public int dwYCountChars;
        public int dwFillAttribute;
        public int dwFlags;
        public short wShowWindow;
        public short cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PROCESS_INFORMATION
    {
        public IntPtr hProcess;
        public IntPtr hThread;
        public int dwProcessId;
        public int dwThreadId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SECURITY_ATTRIBUTES
    {
        public int nLength;
        public IntPtr lpSecurityDescriptor;
        [MarshalAs(UnmanagedType.Bool)]
        public bool bInheritHandle;
    }

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcessW(
        string lpApplicationName,
        StringBuilder lpCommandLine,
        IntPtr lpProcessAttributes,
        IntPtr lpThreadAttributes,
        bool bInheritHandles,
        uint dwCreationFlags,
        IntPtr lpEnvironment,
        string lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr hHandle, uint dwMilliseconds);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr hProcess, out uint lpExitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        ref SECURITY_ATTRIBUTES lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint GetConsoleOutputCP();

    private static IntPtr OpenInheritable(string path, uint access, uint disposition)
    {
        SECURITY_ATTRIBUTES sa = new SECURITY_ATTRIBUTES();
        sa.nLength = Marshal.SizeOf(typeof(SECURITY_ATTRIBUTES));
        sa.bInheritHandle = true;
        IntPtr handle = CreateFileW(path, access, 7, ref sa, disposition, 0x80, IntPtr.Zero);
        if (handle == new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
        return handle;
    }

    public static MsysShellPrivateConsoleResult Run(string commandLine)
    {
        string inFile = Path.GetTempFileName();
        string outFile = Path.GetTempFileName();
        string errFile = Path.GetTempFileName();
        IntPtr hIn = IntPtr.Zero;
        IntPtr hOut = IntPtr.Zero;
        IntPtr hErr = IntPtr.Zero;
        try
        {
            hIn = OpenInheritable(inFile, 0x80000000, 3);
            hOut = OpenInheritable(outFile, 0x40000000, 2);
            hErr = OpenInheritable(errFile, 0x40000000, 2);
            STARTUPINFO si = new STARTUPINFO();
            si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
            si.dwFlags = 0x00000100 | 0x00000001;
            si.wShowWindow = 0;
            si.hStdInput = hIn;
            si.hStdOutput = hOut;
            si.hStdError = hErr;
            PROCESS_INFORMATION pi;
            StringBuilder cmd = new StringBuilder(commandLine);
            bool ok = CreateProcessW(null, cmd, IntPtr.Zero, IntPtr.Zero, true, 0x00000010,
                IntPtr.Zero, null, ref si, out pi);
            if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error());
            WaitForSingleObject(pi.hProcess, 0xFFFFFFFF);
            uint code = 1;
            if (!GetExitCodeProcess(pi.hProcess, out code)) code = 1;
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
            CloseHandle(hIn); hIn = IntPtr.Zero;
            CloseHandle(hOut); hOut = IntPtr.Zero;
            CloseHandle(hErr); hErr = IntPtr.Zero;
            MsysShellPrivateConsoleResult result = new MsysShellPrivateConsoleResult();
            result.ExitCode = unchecked((int)code);
            result.StandardOutput = File.ReadAllBytes(outFile);
            result.StandardError = File.ReadAllBytes(errFile);
            return result;
        }
        finally
        {
            if (hIn != IntPtr.Zero) CloseHandle(hIn);
            if (hOut != IntPtr.Zero) CloseHandle(hOut);
            if (hErr != IntPtr.Zero) CloseHandle(hErr);
            try { File.Delete(inFile); } catch {}
            try { File.Delete(outFile); } catch {}
            try { File.Delete(errFile); } catch {}
        }
    }
}
'@
if (-not ('MsysShellPrivateConsole' -as [type])) {
    Add-Type -TypeDefinition $privateConsoleSource -Language CSharp
}

function Invoke-PrivateConsoleChild([string]$File, [string[]]$Arguments) {
    $commandLine = (ConvertTo-WindowsArgument $File) + ' ' + (Join-WindowsArguments $Arguments)
    return [MsysShellPrivateConsole]::Run($commandLine)
}

function Invoke-Child([string]$File, [string[]]$Arguments, [hashtable]$EnvVars = @{}, [string]$InputText = $null, [string]$WorkingDirectory = '') {
    $argLine = Join-WindowsArguments $Arguments
    $inputFile = $null
    if ($null -ne $InputText) {
        $inputFile = Join-Path ([IO.Path]::GetTempPath()) ("msys-shell-stdin-" + [Guid]::NewGuid().ToString('N') + '.bin')
        [IO.File]::WriteAllBytes($inputFile, $script:Utf8NoBom.GetBytes($InputText))
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($null -ne $inputFile) {
        # ProcessStartInfo creates a StreamWriter for redirected stdin using
        # Console.InputEncoding, which writes a UTF-8 BOM under CP 65001 on
        # .NET Framework. Redirect a no-BOM temp file through cmd instead so
        # stdin bytes never depend on the caller's encoding.
        $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
        $inner = '"' + $File + '"'
        if ($argLine) { $inner = $inner + ' ' + $argLine }
        $psi.Arguments = '/d /s /c "' + $inner + ' < "' + $inputFile + '""'
    }
    else {
        $psi.FileName = $File
        $psi.Arguments = $argLine
    }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $script:Utf8NoBom
    $psi.StandardErrorEncoding = $script:Utf8NoBom
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    $psi.EnvironmentVariables.Clear()
    $psi.EnvironmentVariables['SystemRoot'] = $env:SystemRoot
    $psi.EnvironmentVariables['USERPROFILE'] = $env:USERPROFILE
    $psi.EnvironmentVariables['PATH'] = (Join-Path $env:SystemRoot 'System32')
    foreach ($key in @($EnvVars.Keys)) {
        $psi.EnvironmentVariables[[string]$key] = [string]$EnvVars[$key]
    }
    try {
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $psi
        [void]$process.Start()
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $process.WaitForExit()
        return [pscustomobject]@{
            Code = $process.ExitCode
            Out = $stdout.Trim()
            Err = $stderr.Trim()
        }
    }
    finally {
        if ($inputFile) { Remove-Item -LiteralPath $inputFile -Force -ErrorAction SilentlyContinue }
    }
}

function Write-TextAtomic([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Write-Utf8Text $Path $Text
}

function Get-NormalizedPluginPath([string]$Value) {
    if (-not $Value) { return '' }
    return (($Value -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

function New-FakeWrapperExe([string]$Path, [string]$InfoText) {
    $dir = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $escaped = $InfoText.Replace('\', '\\').Replace('"', '\"').Replace("`r", '').Replace("`n", '\n')
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if (Test-Path -LiteralPath $realGcc -PathType Leaf) {
            $src = Join-Path $dir ('fake-' + [Guid]::NewGuid().ToString('N') + '.c')
            Write-Utf8Text $src ("#include <stdio.h>`nint main(void) { fputs(`"$escaped`", stdout); return 0; }`n")
            $output = @(& $realGcc @('-O2', '-s', '-o', $Path, $src) 2>&1 | ForEach-Object { [string]$_ })
            $code = $LASTEXITCODE
            Remove-Item -LiteralPath $src -Force -ErrorAction SilentlyContinue
        }
        elseif (Test-Path -LiteralPath $csc -PathType Leaf) {
            $src = Join-Path $dir ('fake-' + [Guid]::NewGuid().ToString('N') + '.cs')
            Write-Utf8Text $src ("using System;`nclass Fake { static int Main() { Console.Out.Write(`"$escaped`"); return 0; } }`n")
            $output = @(& $csc @('-nologo', '-target:exe', '-platform:anycpu', '-optimize+', "-out:$Path", $src) 2>&1 | ForEach-Object { [string]$_ })
            $code = $LASTEXITCODE
            Remove-Item -LiteralPath $src -Force -ErrorAction SilentlyContinue
        }
        else {
            throw 'No compiler available to build fake wrapper.'
        }
    }
    finally {
        $ErrorActionPreference = $previous
    }
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ("fake wrapper build failed:`n" + ($output -join "`n"))
    }
}

function Test-PathParsing([string]$Wrapper, [string]$Label, [string[]]$ExtraPathEntries = @()) {
    $rawPath = '"C:\Windows\System32";"C:\Program Files\Common Files";C:\Windows;"c:\windows";\\?\C:\Windows\System32'
    $probe = Invoke-Child $Wrapper @('-c', 'printf "%s\n" "$PATH"; command -v cmd.exe') @{ PATH = $rawPath }
    $lines = @($probe.Out -split "`r?`n")
    $pathLine = if ($lines.Count -gt 0) { $lines[0] } else { '' }
    $cmdLine = if ($lines.Count -gt 1) { $lines[1] } else { '' }
    $extraPrefix = ''
    foreach ($extra in @($ExtraPathEntries)) { $extraPrefix += $extra + ':' }
    $expected = '/ucrt64/bin:/usr/local/bin:/usr/bin:/bin:' + $extraPrefix + '/c/Windows/System32:/c/Program Files/Common Files:/c/Windows'
    Check "${Label}: quoted/extended/duplicate PATH entries are normalized" ($probe.Code -eq 0 -and $pathLine -ieq $expected) $pathLine
    Check "${Label}: quoted PATH still resolves cmd.exe" ($cmdLine -match '(?i)/c/Windows/System32/cmd\.exe$') $cmdLine
}

function Test-PrivateConsoleBehavior([string]$Wrapper, [string]$Label) {
    $psInline = '[Console]::OutputEncoding.CodePage; Write-Output (([string][char]0x4E2D) + [string][char]0x6587 + [string][char]0x6D4B + [string][char]0x8BD5 + '' '' + [string][char]0x2713)'
    $bashCommand = 'cmd.exe //c chcp; powershell.exe -NoProfile -Command "' + $psInline + '"'
    $result = Invoke-PrivateConsoleChild $Wrapper @('-c', $bashCommand)
    $out = $script:Utf8NoBom.GetString($result.StandardOutput)
    $err = $script:Utf8NoBom.GetString($result.StandardError)
    $expectedText = ([string][char]0x4E2D) + ([string][char]0x6587) + ([string][char]0x6D4B) + ([string][char]0x8BD5) + ' ' + ([string][char]0x2713)
    $ok = $result.ExitCode -eq 0 -and $out -match '(?m)^65001\r?$' -and $out.Contains($expectedText)
    Check "${Label}: private-console piped output uses UTF-8 code page" $ok ("exit=$($result.ExitCode) out=$($out.Trim()) err=$($err.Trim())")
}

function Test-SharedConsolePipeBehavior([string]$Wrapper, [string]$Label) {
    $hostCp = [MsysShellPrivateConsole]::GetConsoleOutputCP()
    if ($hostCp -eq 0 -or $hostCp -eq 65001) { return }
    $probe = Invoke-Child $Wrapper @('-c', 'cmd.exe //c chcp')
    $ok = $probe.Code -eq 0 -and $probe.Out -match ([string]$hostCp) -and -not ($probe.Out -match '65001')
    Check "${Label}: shared-console pipe leaves console code page unchanged" $ok ("host=$hostCp out=$($probe.Out)")
}

function Test-WrapperBehavior([string]$Wrapper, [string]$Label) {
    $probe = Invoke-Child $Wrapper @('-c', 'printf "%s\n" "$MSYSTEM"; printf "%s\n" "${CHERE_INVOKING:-unset}"; printf "%s\n" "${BASH_ENV:-unset}"; printf "%s\n" "${PROMPT_COMMAND:-unset}"; printf "%s\n" "$PATH"; command -v ls; command -v cmd.exe; printf "%s\n" "${PYTHONUTF8:-unset}"; printf "%s\n" "${PYTHONIOENCODING:-unset}"; printf "%s\n" "${LANG:-unset}"')
    $lines = @($probe.Out -split "`r?`n")
    $envLines = $lines[0..3]
    $pathLine = if ($lines.Count -gt 4) { $lines[4] } else { '' }
    $lsLine = if ($lines.Count -gt 5) { $lines[5] } else { '' }
    $cmdLine = if ($lines.Count -gt 6) { $lines[6] } else { '' }
    $pythonUtf8Line = if ($lines.Count -gt 7) { $lines[7] } else { '' }
    $pythonIoLine = if ($lines.Count -gt 8) { $lines[8] } else { '' }
    $langLine = if ($lines.Count -gt 9) { $lines[9] } else { '' }
    Check "${Label}: wrapper exits and sets MSYSTEM" ($probe.Code -eq 0 -and $envLines[0] -ceq 'UCRT64') ("$($envLines -join ' | ') / $($probe.Err)")
    Check "${Label}: wrapper sets CHERE_INVOKING and leaves BASH_ENV/PROMPT_COMMAND unset" ($envLines[1] -ceq '1' -and $envLines[2] -ceq 'unset' -and $envLines[3] -ceq 'unset') ($envLines -join ' | ')
    Check "${Label}: wrapper builds POSIX toolchain PATH" ($pathLine.StartsWith('/ucrt64/bin:/usr/local/bin:/usr/bin:/bin:')) $pathLine
    Check "${Label}: wrapper finds ls and converted cmd.exe" ($lsLine -match '(^|/)ls(\.exe)?$' -and $cmdLine -match 'cmd\.exe$') ("$lsLine / $cmdLine")
    Check "${Label}: wrapper sets UTF-8 environment defaults" ($pythonUtf8Line -ceq '1' -and $pythonIoLine -ceq 'utf-8' -and $langLine -ceq 'C.UTF-8') ("$pythonUtf8Line / $pythonIoLine / $langLine")

    $overrideProbe = Invoke-Child $Wrapper @('-c', 'printf "%s\n" "$PYTHONUTF8"; printf "%s\n" "$PYTHONIOENCODING"; printf "%s\n" "$LANG"') @{ PYTHONUTF8 = '0'; PYTHONIOENCODING = 'latin-1'; LANG = 'C' }
    $overrideLines = @($overrideProbe.Out -split "`r?`n")
    Check "${Label}: wrapper preserves caller UTF-8 environment overrides" ($overrideProbe.Code -eq 0 -and $overrideLines.Count -ge 3 -and $overrideLines[0] -ceq '0' -and $overrideLines[1] -ceq 'latin-1' -and $overrideLines[2] -ceq 'C') ($overrideLines -join ' / ')

    $argProbe = Invoke-Child $Wrapper @('-c', 'printf "%s\n" "$1"; exit 7', '--', 'a b"c')
    Check "${Label}: wrapper preserves quoted arguments and exit code" ($argProbe.Out -ceq 'a b"c' -and $argProbe.Code -eq 7) ("$($argProbe.Out) / $($argProbe.Code)")

    $streams = Invoke-Child $Wrapper @('-c', 'printf out; printf err >&2')
    Check "${Label}: wrapper separates stdout and stderr" ($streams.Out -ceq 'out' -and $streams.Err -ceq 'err') ("$($streams.Out) / $($streams.Err)")

    $stdinProbe = Invoke-Child $Wrapper @() @{} "printf '%s\n' stdin-ok; exit 3`n"
    Check "${Label}: wrapper with no args reads stdin" ($stdinProbe.Code -eq 3 -and $stdinProbe.Out -ceq 'stdin-ok') ("$($stdinProbe.Code) / $($stdinProbe.Out) / $($stdinProbe.Err)")

    $stdinText = ([string][char]0x4E2D) + ([string][char]0x6587) + "`n"
    $stdinBytesProbe = Invoke-Child $Wrapper @('-c', 'od -An -tx1') @{} $stdinText
    $stdinHex = (($stdinBytesProbe.Out -split "`r?`n") | ForEach-Object { ($_ -replace '\s+', '') }) -join ''
    Check "${Label}: stdin bytes stay UTF-8 without BOM" ($stdinBytesProbe.Code -eq 0 -and $stdinHex -ceq 'e4b8ade696870a') $stdinHex

    $cwd = Join-Path $root ("cwd-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $cwd | Out-Null
    try {
        [IO.File]::WriteAllText((Join-Path $cwd 'probe.txt'), 'cwd-ok', $script:Utf8NoBom)
        $cwdProbe = Invoke-Child $Wrapper @('-c', 'cat probe.txt') @{} $null $cwd
        Check "${Label}: wrapper preserves working directory" ($cwdProbe.Code -eq 0 -and $cwdProbe.Out -ceq 'cwd-ok') $cwdProbe.Out
    }
    finally {
        Remove-Item -LiteralPath $cwd -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Background jobs started by an agent command must survive wrapper exit.
    $bgWin = Join-Path ([IO.Path]::GetTempPath()) ("msys-bash-bg-" + [Guid]::NewGuid().ToString('N') + '.txt')
    $bgPosix = ConvertTo-MsysPath $bgWin
    try {
        $bg = Invoke-Child $Wrapper @('-c', '(sleep 1; printf done > "$MSYS_BASH_BG_PROBE") & echo started') @{ MSYS_BASH_BG_PROBE = $bgPosix }
        Start-Sleep -Milliseconds 1800
        $bgDone = (Test-Path -LiteralPath $bgWin -PathType Leaf) -and ((Read-Utf8Text $bgWin).Trim() -eq 'done')
        Check "${Label}: wrapper leaves background processes running" ($bg.Code -eq 0 -and $bg.Out -ceq 'started' -and $bgDone) ("code=$($bg.Code) out=$($bg.Out) file=$bgDone")
    }
    finally {
        Remove-Item -LiteralPath $bgWin -Force -ErrorAction SilentlyContinue
    }

    # OpenCode aborts shell calls with `taskkill /pid <wrapper> /T /F` (Bun's
    # Windows kill branch). Simulate that exact call and verify the whole tree
    # (wrapper -> bash -> background command) is gone.
    $abortWin = Join-Path ([IO.Path]::GetTempPath()) ("msys-bash-abort-" + [Guid]::NewGuid().ToString('N') + '.txt')
    $abortPosix = ConvertTo-MsysPath $abortWin
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Wrapper
        $psi.Arguments = (Join-WindowsArguments @('-c', 'sleep 2; printf late > "$MSYS_BASH_ABORT_PROBE"'))
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $script:Utf8NoBom
        $psi.StandardErrorEncoding = $script:Utf8NoBom
        $psi.EnvironmentVariables.Clear()
        $psi.EnvironmentVariables['SystemRoot'] = $env:SystemRoot
        $psi.EnvironmentVariables['USERPROFILE'] = $env:USERPROFILE
        $psi.EnvironmentVariables['PATH'] = (Join-Path $env:SystemRoot 'System32')
        $psi.EnvironmentVariables['MSYS_BASH_ABORT_PROBE'] = $abortPosix
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        Start-Sleep -Milliseconds 500
        & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $proc.Id /T /F 2>&1 | Out-Null
        Start-Sleep -Milliseconds 2600
        Check "${Label}: host tree-kill removes wrapper, bash and background tree" (-not (Test-Path -LiteralPath $abortWin -PathType Leaf)) $abortWin
    }
    finally {
        Remove-Item -LiteralPath $abortWin -Force -ErrorAction SilentlyContinue
    }
}

try {
    # 1. Install over existing config: whole-file backup, shell-only change, log.
    $configDir = Join-Path $root 'config-main'
    $initial = [ordered]@{
        '$schema' = 'https://opencode.ai/config.json'
        plugins   = @('C:/keep/other-plugin')
        shell     = 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
        model     = 'test/model'
    }
    Write-ConfigTo $configDir $initial
    $originalBytes = [IO.File]::ReadAllBytes((Join-Path $configDir 'opencode.json'))
    & $install -ConfigDir $configDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null

    $config = Read-ConfigFrom $configDir
    $log = Get-Log $configDir
    $wrapper = [string]$config['shell']
    $backupBytes = [IO.File]::ReadAllBytes((Join-Path $configDir 'opencode.json.msys-shell.bak'))
    Check 'install keeps schema/model/plugins' ($config['$schema'] -eq 'https://opencode.ai/config.json' -and $config['model'] -eq 'test/model' -and (@($config['plugins']) -contains 'C:/keep/other-plugin'))
    Check 'install does not register a plugin entry' (@($config['plugins']).Count -eq 1)
    Check 'install sets shell to wrapper' ($wrapper -match 'msys-bash-v\d+\.\d+\.\d+-[0-9a-f]{12}\.exe$' -and (Test-Path -LiteralPath $wrapper -PathType Leaf))
    Check 'install writes per-wrapper conf' (Test-Path -LiteralPath ([IO.Path]::ChangeExtension($wrapper, '.conf')) -PathType Leaf)
    Check 'backup is byte-identical to original config' ([Convert]::ToBase64String($originalBytes) -ceq [Convert]::ToBase64String($backupBytes))
    Check 'install log records backup/files/previous shell' ($log['version'] -eq 3 -and $log['configExisted'] -eq $true -and $log['backup'] -and @($log['changedKeys']) -contains 'shell' -and $log['previousShell']['present'] -eq $true -and $log['previousShell']['value'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe' -and @($log['files']).Count -ge 2)
    Check 'install compiles wrapper locally' ($log['wrapperMode'] -match '^compiled-(msys2|dotnet)$' -and $log['wrapperSource'] -in @('msys-bash.c', 'msys-bash.cs') -and ([string]$log['wrapperVersion']) -match '^\d+\.\d+\.\d+$' -and [bool]$log['wrapperCompiler'] -and [bool]$log['wrapperCompilerVersion'])
    Check 'installed wrapper hash matches log' ((Get-FileHash -LiteralPath $wrapper -Algorithm SHA256).Hash.ToLowerInvariant() -eq [string]$log['wrapperSha256'])
    Test-WrapperBehavior $wrapper 'main install'
    Test-PathParsing $wrapper 'installed wrapper'
    Test-PrivateConsoleBehavior $wrapper 'main install'
    Test-SharedConsolePipeBehavior $wrapper 'main install'

    # 2. Reinstall keeps the original backup and previous-shell record; the
    #    up-to-date installed wrapper (same major, version >= required) is reused without rebuilding.
    & $install -ConfigDir $configDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery | Out-Null
    $logAgain = Get-Log $configDir
    $backupAgain = [IO.File]::ReadAllBytes((Join-Path $configDir 'opencode.json.msys-shell.bak'))
    Check 'reinstall does not overwrite original backup' ([Convert]::ToBase64String($originalBytes) -ceq [Convert]::ToBase64String($backupAgain))
    Check 'reinstall keeps previous shell record' ($logAgain['previousShell']['value'] -eq 'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')
    Check 'reinstall reuses compatible wrapper' ($logAgain['wrapperMode'] -eq 'reused' -and [string](Read-ConfigFrom $configDir)['shell'] -eq $wrapper)
    Check 'reinstall keeps one wrapper exe/conf pair' (@(Get-ChildItem -LiteralPath (Join-Path $configDir 'msys-shell') -Filter 'msys-bash-*.exe').Count -eq 1 -and @(Get-ChildItem -LiteralPath (Join-Path $configDir 'msys-shell') -Filter 'msys-bash-*.conf').Count -eq 1)

    # 3. Uninstall restores the original config byte-for-byte and removes files.
    & $install -ConfigDir $configDir -Uninstall | Out-Null
    $restoredBytes = [IO.File]::ReadAllBytes((Join-Path $configDir 'opencode.json'))
    Check 'uninstall restores original config byte-for-byte' ([Convert]::ToBase64String($originalBytes) -ceq [Convert]::ToBase64String($restoredBytes))
    Check 'uninstall removes backup/log/wrapper dir' (-not (Test-Path -LiteralPath (Join-Path $configDir 'opencode.json.msys-shell.bak')) -and -not (Test-Path -LiteralPath (Join-Path $configDir 'msys-shell.install-log.json')) -and -not (Test-Path -LiteralPath (Join-Path $configDir 'msys-shell')))
    & $install -ConfigDir $configDir -Uninstall | Out-Null
    Check 'second uninstall is a no-op' ([Convert]::ToBase64String($originalBytes) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $configDir 'opencode.json'))))

    # 3b. A leftover unowned .bak is never trusted: first install refreshes it
    #     from the current opencode.json.
    $staleDir = Join-Path $root 'config-stale-backup'
    New-Item -ItemType Directory -Force -Path $staleDir | Out-Null
    $staleConfig = '{"$schema":"https://opencode.ai/config.json","model":"current"}'
    Write-Utf8Text (Join-Path $staleDir 'opencode.json') $staleConfig
    Write-Utf8Text (Join-Path $staleDir 'opencode.json.msys-shell.bak') '{"stale":true}'
    & $install -ConfigDir $staleDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $freshBackup = Read-Utf8Text (Join-Path $staleDir 'opencode.json.msys-shell.bak')
    Check 'first install overwrites stale unowned backup' ($freshBackup -ceq $staleConfig)
    & $install -ConfigDir $staleDir -Uninstall | Out-Null
    Check 'uninstall after stale-backup refresh restores current config' ((Read-Utf8Text (Join-Path $staleDir 'opencode.json')) -ceq $staleConfig)

    # 3c. Uninstall from inside the running wrapper: config is restored, but a
    #     locked wrapper directory keeps the backup/log for a retry.
    $retryDir = Join-Path $root 'config-uninstall-retry'
    New-Item -ItemType Directory -Force -Path $retryDir | Out-Null
    $retryConfig = '{"$schema":"https://opencode.ai/config.json","model":"retry"}'
    Write-Utf8Text (Join-Path $retryDir 'opencode.json') $retryConfig
    & $install -ConfigDir $retryDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $retryWrapper = [string](Read-ConfigFrom $retryDir)['shell']
    $lock = [IO.File]::Open($retryWrapper, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
    try {
        & $install -ConfigDir $retryDir -Uninstall | Out-Null
    }
    finally {
        $lock.Dispose()
    }
    Check 'uninstall with locked wrapper restores config' ((Read-Utf8Text (Join-Path $retryDir 'opencode.json')) -ceq $retryConfig)
    Check 'uninstall with locked wrapper keeps backup/log for retry' ((Test-Path -LiteralPath (Join-Path $retryDir 'opencode.json.msys-shell.bak')) -and (Test-Path -LiteralPath (Join-Path $retryDir 'msys-shell.install-log.json')) -and (Test-Path -LiteralPath (Join-Path $retryDir 'msys-shell')))
    & $install -ConfigDir $retryDir -Uninstall | Out-Null
    Check 'retry uninstall finishes cleanup' (-not (Test-Path -LiteralPath (Join-Path $retryDir 'opencode.json.msys-shell.bak')) -and -not (Test-Path -LiteralPath (Join-Path $retryDir 'msys-shell.install-log.json')) -and -not (Test-Path -LiteralPath (Join-Path $retryDir 'msys-shell')) -and (Read-Utf8Text (Join-Path $retryDir 'opencode.json')) -ceq $retryConfig)

    # 3d. Reinstall refuses to proceed when the backup recorded by the log is missing.
    $noBackupReinstallDir = Join-Path $root 'config-reinstall-no-backup'
    New-Item -ItemType Directory -Force -Path $noBackupReinstallDir | Out-Null
    Write-Utf8Text (Join-Path $noBackupReinstallDir 'opencode.json') $retryConfig
    & $install -ConfigDir $noBackupReinstallDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $beforeNoBackup = Read-Utf8Text (Join-Path $noBackupReinstallDir 'opencode.json')
    Remove-Item -LiteralPath (Join-Path $noBackupReinstallDir 'opencode.json.msys-shell.bak') -Force
    $noBackupError = $null
    try { & $install -ConfigDir $noBackupReinstallDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery | Out-Null } catch { $noBackupError = $_ }
    Check 'reinstall fails before changes when logged backup is missing' ($null -ne $noBackupError -and (Read-Utf8Text (Join-Path $noBackupReinstallDir 'opencode.json')) -ceq $beforeNoBackup)

    # 3e. User-configured extra_path entries live in the wrapper .conf only;
    #     reinstall preserves them, explicit -ExtraPath replaces, empty clears.
    $extraDir = Join-Path $root 'extra-tools'
    New-Item -ItemType Directory -Force -Path $extraDir | Out-Null
    [IO.File]::Copy((Join-Path $env:SystemRoot 'System32\where.exe'), (Join-Path $extraDir 'extra-tool.exe'), $true)
    $extraDirMsys = ConvertTo-MsysPath $extraDir
    $extraDir2 = '/msys/extra path'
    $extraConfigDir = Join-Path $root 'config-extra-path'
    & $install -ConfigDir $extraConfigDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -ExtraPath @($extraDir, $extraDir2) @compileParams | Out-Null
    $extraConfig = Read-ConfigFrom $extraConfigDir
    $extraWrapper = [string]$extraConfig['shell']
    $extraConf = [IO.Path]::ChangeExtension($extraWrapper, '.conf')
    $extraConfText = Read-Utf8Text $extraConf
    $extraLog = Get-Log $extraConfigDir
    Check 'installer writes extra_path conf lines' ($extraConfText -match ('(?m)^extra_path=' + [regex]::Escape($extraDir) + '\r?$') -and $extraConfText -match '(?m)^extra_path=/msys/extra path\r?$')
    Check 'install log records extra paths' (@($extraLog['extraPaths']).Count -eq 2 -and @($extraLog['extraPaths'])[0] -eq $extraDir -and @($extraLog['extraPaths'])[1] -eq $extraDir2)
    $extraProbe = Invoke-Child $extraWrapper @('-c', 'printf "%s\n" "$PATH"; command -v extra-tool')
    $extraLines = @($extraProbe.Out -split "`r?`n")
    $extraPathLine = if ($extraLines.Count -gt 0) { $extraLines[0] } else { '' }
    $extraToolLine = if ($extraLines.Count -gt 1) { $extraLines[1] } else { '' }
    Check 'wrapper extra_path entries precede inherited PATH' ($extraProbe.Code -eq 0 -and $extraPathLine.StartsWith('/ucrt64/bin:/usr/local/bin:/usr/bin:/bin:' + $extraDirMsys + ':/msys/extra path:')) $extraPathLine
    Check 'wrapper resolves tool from extra_path' ($extraToolLine -imatch ('^' + [regex]::Escape($extraDirMsys + '/extra-tool') + '(\.exe)?$')) $extraToolLine

    & $install -ConfigDir $extraConfigDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery | Out-Null
    $extraConfAfter = Read-Utf8Text ([IO.Path]::ChangeExtension([string](Read-ConfigFrom $extraConfigDir)['shell'], '.conf'))
    $extraLogAfter = Get-Log $extraConfigDir
    Check 'reinstall preserves extra_path entries' ($extraConfAfter -match [regex]::Escape($extraDir) -and $extraConfAfter -match '(?m)^extra_path=/msys/extra path\r?$' -and @($extraLogAfter['extraPaths']).Count -eq 2)

    & $install -ConfigDir $extraConfigDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -ExtraPath @($extraDir2) | Out-Null
    $extraConfReplaced = Read-Utf8Text ([IO.Path]::ChangeExtension([string](Read-ConfigFrom $extraConfigDir)['shell'], '.conf'))
    Check 'explicit -ExtraPath replaces existing entries' (-not ($extraConfReplaced -match [regex]::Escape($extraDir)) -and $extraConfReplaced -match '(?m)^extra_path=/msys/extra path\r?$')

    & $install -ConfigDir $extraConfigDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -ExtraPath @() | Out-Null
    $extraConfCleared = Read-Utf8Text ([IO.Path]::ChangeExtension([string](Read-ConfigFrom $extraConfigDir)['shell'], '.conf'))
    Check 'empty -ExtraPath clears extra_path entries' (-not ($extraConfCleared -match '(?m)^extra_path='))

    $badExtraDir = Join-Path $root 'config-extra-bad'
    Write-ConfigTo $badExtraDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; model = 'keep' })
    $badExtraBefore = Read-Utf8Text (Join-Path $badExtraDir 'opencode.json')
    $badExtraError = $null
    try {
        & $install -ConfigDir $badExtraDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -ExtraPath @("bad`npath") @compileParams | Out-Null
    }
    catch { $badExtraError = $_ }
    Check 'newline in -ExtraPath fails before changes' ($null -ne $badExtraError -and (Read-Utf8Text (Join-Path $badExtraDir 'opencode.json')) -ceq $badExtraBefore -and -not (Test-Path -LiteralPath (Join-Path $badExtraDir 'msys-shell')))

    # 4. Fresh config (did not exist): uninstall removes it.
    $freshDir = Join-Path $root 'config-fresh'
    & $install -ConfigDir $freshDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $freshLog = Get-Log $freshDir
    Check 'fresh install creates config with shell' ((Read-ConfigFrom $freshDir)['shell'] -match 'msys-bash-v\d+\.\d+\.\d+-[0-9a-f]{12}\.exe$')
    Check 'fresh install log says config did not exist' ($freshLog['configExisted'] -eq $false -and $null -eq $freshLog['backup'])
    & $install -ConfigDir $freshDir -Uninstall | Out-Null
    Check 'fresh uninstall removes created config' (-not (Test-Path -LiteralPath (Join-Path $freshDir 'opencode.json')))

    # 5. Uninstall checks backup first and changes nothing if it is missing.
    $missingBackupDir = Join-Path $root 'config-missing-backup'
    Write-ConfigTo $missingBackupDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = 'C:/orig.exe' })
    & $install -ConfigDir $missingBackupDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $installedConfig = Read-Utf8Text (Join-Path $missingBackupDir 'opencode.json')
    Remove-Item -LiteralPath (Join-Path $missingBackupDir 'opencode.json.msys-shell.bak') -Force
    $uninstallError = $null
    try { & $install -ConfigDir $missingBackupDir -Uninstall | Out-Null } catch { $uninstallError = $_ }
    Check 'uninstall fails before changes when backup is missing' ($null -ne $uninstallError -and (Read-Utf8Text (Join-Path $missingBackupDir 'opencode.json')) -ceq $installedConfig)

    # 6. Preflight failures leave config and directories untouched.
    $badDir = Join-Path $root 'config-bad'
    $sentinel = '{"$schema":"https://opencode.ai/config.json","model":"keep"}'
    New-Item -ItemType Directory -Force -Path $badDir | Out-Null
    Write-Utf8Text (Join-Path $badDir 'opencode.json') $sentinel
    $missing = Join-Path $root 'missing\usr\bin\bash.exe'
    $previousMsysRoot = $env:MSYS2_ROOT
    $caught = $null
    try {
        $env:MSYS2_ROOT = Join-Path $root 'msys64'
        & $install -ConfigDir $badDir -BashPath @($missing, (Join-Path $root 'also-missing\usr\bin\bash.exe')) -ShellDiscoveryFile $emptyDiscovery | Out-Null
    }
    catch { $caught = $_ }
    finally { $env:MSYS2_ROOT = $previousMsysRoot }
    Check 'explicit invalid list fails during preflight' ($null -ne $caught -and ([string]$caught.Exception.Message) -match 'No usable MSYS2 bash')
    Check 'preflight failure leaves config/backup/log/wrapper untouched' ((Read-Utf8Text (Join-Path $badDir 'opencode.json')) -ceq $sentinel -and -not (Test-Path -LiteralPath (Join-Path $badDir 'msys-shell.install-log.json')) -and -not (Test-Path -LiteralPath (Join-Path $badDir 'opencode.json.msys-shell.bak')) -and -not (Test-Path -LiteralPath (Join-Path $badDir 'msys-shell')))

    $jsoncDir = Join-Path $root 'config-jsonc'
    New-Item -ItemType Directory -Force -Path $jsoncDir | Out-Null
    Write-Utf8Text (Join-Path $jsoncDir 'opencode.jsonc') '{}'
    $jsoncError = $null
    try { & $install -ConfigDir $jsoncDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery | Out-Null } catch { $jsoncError = $_ }
    Check 'jsonc is rejected during preflight' ($null -ne $jsoncError -and -not (Test-Path -LiteralPath (Join-Path $jsoncDir 'opencode.json')) -and -not (Test-Path -LiteralPath (Join-Path $jsoncDir 'msys-shell')))

    # 7. Ordered explicit candidates, file identity, API discovery de-dup.
    $listDir = Join-Path $root 'config-list'
    & $install -ConfigDir $listDir -BashPath @($missing, $realBash) -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    Check 'ordered bash list skips invalid first item' ((Get-Log $listDir)['bash'] -eq $realBashNorm)

    $idRoot1 = Join-Path $root 'id-one'
    $idRoot2 = Join-Path $root 'id-two'
    New-Item -ItemType Directory -Force -Path $idRoot1, $idRoot2 | Out-Null
    [IO.File]::WriteAllText((Join-Path $idRoot1 'bash.exe'), '')
    [IO.File]::WriteAllText((Join-Path $idRoot2 'bash.exe'), '')
    $idAliasDir = Join-Path $root 'id-alias'
    cmd.exe /c mklink /J "$idAliasDir" "$idRoot1" | Out-Null
    $idReal = Get-FileIdentity (Join-Path $idRoot1 'bash.exe')
    $idAlias = Get-FileIdentity (Join-Path $idAliasDir 'bash.exe')
    Check 'file identity resolves junction to same executable' ($null -ne $idReal -and $null -ne $idAlias -and $idReal.Key -eq $idAlias.Key)

    $apiDir = Join-Path $root 'config-api'
    $apiFile = Join-Path $root 'shell-discovery.json'
    Write-Utf8Text $apiFile (@([ordered]@{ path = $realBash; name = 'msys-bash'; acceptable = $true }) | ConvertTo-Json -Depth 10)
    & $install -ConfigDir $apiDir -BashPath $realBashNorm -ShellDiscoveryFile $apiFile @compileParams | Out-Null
    Check 'API duplicate reuses discovery raw path' ((Get-Log $apiDir)['bash'] -eq $realBash)

    $apiAliasDir = Join-Path $root 'config-api-alias'
    $upperBash = $realBashNorm.ToUpperInvariant()
    $apiAliasFile = Join-Path $root 'shell-discovery-alias.json'
    Write-Utf8Text $apiAliasFile (@([ordered]@{ path = $upperBash; name = 'msys-alias'; acceptable = $true }) | ConvertTo-Json -Depth 10)
    & $install -ConfigDir $apiAliasDir -BashPath $realBash -ShellDiscoveryFile $apiAliasFile @compileParams | Out-Null
    Check 'API alias duplicate reuses discovery raw path' ((Get-Log $apiAliasDir)['bash'] -eq $upperBash)

    $apiRelDir = Join-Path $root 'config-api-relative'
    $apiRelFile = Join-Path $root 'shell-discovery-relative.json'
    Write-Utf8Text $apiRelFile (@([ordered]@{ path = '.\msys64\usr\bin\bash.exe'; name = 'msys-relative'; acceptable = $true }) | ConvertTo-Json -Depth 10)
    Push-Location $root
    try { & $install -ConfigDir $apiRelDir -BashPath $realBashNorm -ShellDiscoveryFile $apiRelFile @compileParams | Out-Null }
    finally { Pop-Location }
    Check 'relative API path is not misjudged as duplicate' ((Get-Log $apiRelDir)['bash'] -eq $realBashNorm)

    # 7b. Explicit rebuild uses an MSYS2 compiler and records it.
    if (Test-Path -LiteralPath $realGcc -PathType Leaf) {
        $rebuildDir = Join-Path $root 'config-rebuild'
        Write-ConfigTo $rebuildDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; model = 'rebuild' })
        & $install -ConfigDir $rebuildDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -Rebuild -Compiler $realGcc | Out-Null
        $rebuildLog = Get-Log $rebuildDir
        $rebuildShell = [string](Read-ConfigFrom $rebuildDir)['shell']
        Check 'explicit rebuild uses MSYS2 compiler' ($rebuildLog['wrapperMode'] -eq 'compiled-msys2' -and $rebuildLog['wrapperSource'] -eq 'msys-bash.c' -and $rebuildLog['wrapperCompiler'] -match 'gcc' -and $rebuildLog['wrapperArch'] -eq 'x64' -and (Test-Path -LiteralPath $rebuildShell -PathType Leaf))
        Check 'compiled artifact hash matches log' ((Get-FileHash -LiteralPath $rebuildShell -Algorithm SHA256).Hash.ToLowerInvariant() -eq [string]$rebuildLog['wrapperSha256'])
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pluginDir 'verify.ps1') -ConfigDir $rebuildDir | Out-Null
        Check 'verify passes on compiled native wrapper' ($LASTEXITCODE -eq 0)
        & $install -ConfigDir $rebuildDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -Compiler $realGcc | Out-Null
        $compilerOnlyLog = Get-Log $rebuildDir
        Check '-Compiler alone implies rebuild instead of reuse' ($compilerOnlyLog['wrapperMode'] -eq 'compiled-msys2' -and [string]$compilerOnlyLog['wrapperRebuildReason'] -match 'Compiler')
    }

    # 7c. Explicit .NET fallback compiles AnyCPU IL and records the compiler.
    if (Test-Path -LiteralPath $csc -PathType Leaf) {
        $dotnetDir = Join-Path $root 'config-dotnet'
        Write-ConfigTo $dotnetDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; model = 'dotnet' })
        & $install -ConfigDir $dotnetDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -Rebuild -Compiler 'csc' -ExtraPath @($extraDir) | Out-Null
        $dotnetLog = Get-Log $dotnetDir
        $dotnetShell = [string](Read-ConfigFrom $dotnetDir)['shell']
        Check 'csc fallback compiles AnyCPU wrapper' ($dotnetLog['wrapperMode'] -eq 'compiled-dotnet' -and $dotnetLog['wrapperArch'] -eq 'anycpu' -and $dotnetLog['wrapperSource'] -eq 'msys-bash.cs' -and $dotnetLog['wrapperCompiler'] -match 'csc' -and (Test-Path -LiteralPath $dotnetShell -PathType Leaf))
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pluginDir 'verify.ps1') -ConfigDir $dotnetDir | Out-Null
        Check 'verify passes on csc AnyCPU wrapper' ($LASTEXITCODE -eq 0)
        Test-PathParsing $dotnetShell 'dotnet AnyCPU wrapper' @($extraDirMsys)
        $dotnetExtra = Invoke-Child $dotnetShell @('-c', 'command -v extra-tool')
        Check 'dotnet AnyCPU wrapper resolves extra_path' ($dotnetExtra.Code -eq 0 -and $dotnetExtra.Out.Trim() -imatch ('^' + [regex]::Escape($extraDirMsys + '/extra-tool') + '(\.exe)?$')) $dotnetExtra.Out
        Test-PrivateConsoleBehavior $dotnetShell 'dotnet AnyCPU wrapper'
        $dotnetEnv = Invoke-Child $dotnetShell @('-c', 'printf "%s\n" "${PYTHONUTF8:-unset}"; printf "%s\n" "${PYTHONIOENCODING:-unset}"; printf "%s\n" "${LANG:-unset}"')
        $dotnetEnvLines = @($dotnetEnv.Out -split "`r?`n")
        Check 'dotnet AnyCPU wrapper sets UTF-8 environment defaults' ($dotnetEnv.Code -eq 0 -and $dotnetEnvLines.Count -ge 3 -and $dotnetEnvLines[0] -ceq '1' -and $dotnetEnvLines[1] -ceq 'utf-8' -and $dotnetEnvLines[2] -ceq 'C.UTF-8') ($dotnetEnvLines -join ' / ')
        $dotnetOverride = Invoke-Child $dotnetShell @('-c', 'printf "%s\n" "$PYTHONUTF8"; printf "%s\n" "$PYTHONIOENCODING"; printf "%s\n" "$LANG"') @{ PYTHONUTF8 = '0'; PYTHONIOENCODING = 'latin-1'; LANG = 'C' }
        $dotnetOverrideLines = @($dotnetOverride.Out -split "`r?`n")
        Check 'dotnet AnyCPU wrapper preserves caller UTF-8 overrides' ($dotnetOverride.Code -eq 0 -and $dotnetOverrideLines.Count -ge 3 -and $dotnetOverrideLines[0] -ceq '0' -and $dotnetOverrideLines[1] -ceq 'latin-1' -and $dotnetOverrideLines[2] -ceq 'C') ($dotnetOverrideLines -join ' / ')
        & $install -ConfigDir $dotnetDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery -CscPath $csc | Out-Null
        $cscOnlyLog = Get-Log $dotnetDir
        Check '-CscPath alone implies rebuild instead of reuse' ($cscOnlyLog['wrapperMode'] -eq 'compiled-dotnet' -and [string]$cscOnlyLog['wrapperRebuildReason'] -match 'CscPath')
    }

    # 7d. Noninteractive no-compiler failure and probe failure leave config untouched.
    $noCompRoot = Join-Path $root 'nocomp-msys64'
    $noCompBash = Join-Path $noCompRoot 'usr\bin\bash.exe'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $noCompBash) | Out-Null
    [IO.File]::WriteAllText($noCompBash, '')
    $noCompDir = Join-Path $root 'config-no-compiler'
    $noCompConfig = '{"$schema":"https://opencode.ai/config.json","model":"keep"}'
    New-Item -ItemType Directory -Force -Path $noCompDir | Out-Null
    Write-Utf8Text (Join-Path $noCompDir 'opencode.json') $noCompConfig
    $noCompErr = $null
    try {
        & $install -ConfigDir $noCompDir -BashPath $noCompBash -ShellDiscoveryFile $emptyDiscovery -Rebuild -NonInteractive | Out-Null
    }
    catch { $noCompErr = $_ }
    Check 'missing compiler fails noninteractively without changes' ($null -ne $noCompErr -and ([string]$noCompErr.Exception.Message) -match 'No MSYS2 compiler' -and (Read-Utf8Text (Join-Path $noCompDir 'opencode.json')) -ceq $noCompConfig -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'opencode.json.msys-shell.bak')) -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'msys-shell.install-log.json')) -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'msys-shell')))
    $probeErr = $null
    try {
        & $install -ConfigDir $noCompDir -BashPath $noCompBash -ShellDiscoveryFile $emptyDiscovery -Rebuild -AllowDotNetFallback -NonInteractive | Out-Null
    }
    catch { $probeErr = $_ }
    Check 'failed wrapper probe leaves config and directory untouched' ($null -ne $probeErr -and (Read-Utf8Text (Join-Path $noCompDir 'opencode.json')) -ceq $noCompConfig -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'opencode.json.msys-shell.bak')) -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'msys-shell.install-log.json')) -and -not (Test-Path -LiteralPath (Join-Path $noCompDir 'msys-shell')))

    # 7e. Version compatibility and legacy wrapper replacement.
    . (Join-Path $pluginDir '_wrapper.ps1')
    $script:sourceC = Join-Path $pluginDir 'msys-bash.c'
    $script:sourceCs = Join-Path $pluginDir 'msys-bash.cs'
    $script:Rebuild = $false
    $script:Compiler = ''
    $script:CscPath = ''
    $script:AllowDotNetFallback = $true
    $script:NonInteractive = $true
    $script:testGcc = $realGcc
    $script:testCsc = $csc
    function Get-Msys2Compilers { param($MsysRoot, $HostArch, $Msystem) if (Test-Path -LiteralPath $script:testGcc -PathType Leaf) { return @($script:testGcc) }; return @() }
    function Get-CscPath { if (Test-Path -LiteralPath $script:testCsc -PathType Leaf) { return $script:testCsc }; return $null }

    $reuseDir = Join-Path $root 'config-version-reuse'
    $reuseState = Join-Path $reuseDir 'msys-shell'
    $fake11 = Join-Path $reuseState 'msys-bash-v1.1.0-111111111111.exe'
    New-FakeWrapperExe $fake11 "version=1.1.0`n"
    Write-ConfigTo $reuseDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = ($fake11 -replace '\\', '/'); model = 'reuse' })
    $script:stateDir = $reuseState
    $reusePlan = Get-WrapperPlan -Config (Read-ConfigFrom $reuseDir) -Bash $realBash -Msystem 'UCRT64' -ExpectedVersion '1.0.0' -HostArch (Get-HostArchitecture)
    Check 'installed 1.1.0 wrapper is reused for expected 1.0.0' ($reusePlan.Mode -eq 'reused' -and $reusePlan.Version -ceq '1.1.0' -and $reusePlan.TargetPath -ieq ($fake11 -replace '\\', '/'))

    $olderDir = Join-Path $root 'config-version-older'
    $olderState = Join-Path $olderDir 'msys-shell'
    $fake100 = Join-Path $olderState 'msys-bash-v1.0.0-555555555555.exe'
    New-FakeWrapperExe $fake100 "version=1.0.0`n"
    Write-ConfigTo $olderDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = ($fake100 -replace '\\', '/'); model = 'older' })
    $script:stateDir = $olderState
    $olderPlan = Get-WrapperPlan -Config (Read-ConfigFrom $olderDir) -Bash $realBash -Msystem 'UCRT64' -ExpectedVersion $wrapperVersion -HostArch (Get-HostArchitecture)
    Check 'installed 1.0.0 wrapper is rebuilt for newer patch' ($olderPlan.Mode -match '^compiled-' -and $olderPlan.RebuildReason -eq 'no reusable wrapper' -and $olderPlan.Version -ceq $wrapperVersion)
    if ($olderPlan.TempDir -and (Test-Path -LiteralPath $olderPlan.TempDir)) { Remove-Item -LiteralPath $olderPlan.TempDir -Recurse -Force -ErrorAction SilentlyContinue }

    $majorDir = Join-Path $root 'config-version-major'
    $majorState = Join-Path $majorDir 'msys-shell'
    $fake20 = Join-Path $majorState 'msys-bash-v2.0.0-222222222222.exe'
    New-FakeWrapperExe $fake20 "version=2.0.0`n"
    Write-ConfigTo $majorDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = ($fake20 -replace '\\', '/'); model = 'major' })
    $script:stateDir = $majorState
    $majorPlan = Get-WrapperPlan -Config (Read-ConfigFrom $majorDir) -Bash $realBash -Msystem 'UCRT64' -ExpectedVersion $wrapperVersion -HostArch (Get-HostArchitecture)
    $majorRejected = $majorPlan.Mode -match '^compiled-' -and $majorPlan.RebuildReason -eq 'no reusable wrapper'
    if ($majorPlan.TempDir -and (Test-Path -LiteralPath $majorPlan.TempDir)) { Remove-Item -LiteralPath $majorPlan.TempDir -Recurse -Force -ErrorAction SilentlyContinue }
    & $install -ConfigDir $majorDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $majorShell = [string](Read-ConfigFrom $majorDir)['shell']
    $currentWrapperPattern = 'msys-bash-v' + [regex]::Escape($wrapperVersion) + '-[0-9a-f]{12}\.exe$'
    Check 'installed 2.0.0 wrapper is rejected for expected 1.x and replaced' ($majorRejected -and -not (Test-Path -LiteralPath $fake20) -and $majorShell -match $currentWrapperPattern)

    $oldNameDir = Join-Path $root 'config-legacy-name'
    $oldNameState = Join-Path $oldNameDir 'msys-shell'
    $oldNameExe = Join-Path $oldNameState 'msys-bash-a1-b2-333333333333.exe'
    New-FakeWrapperExe $oldNameExe "version=1.0.0`n"
    Write-ConfigTo $oldNameDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = ($oldNameExe -replace '\\', '/'); model = 'legacy-name' })
    $script:stateDir = $oldNameState
    $oldNamePlan = Get-WrapperPlan -Config (Read-ConfigFrom $oldNameDir) -Bash $realBash -Msystem 'UCRT64' -ExpectedVersion $wrapperVersion -HostArch (Get-HostArchitecture)
    $oldNameRejected = $oldNamePlan.Mode -match '^compiled-'
    if ($oldNamePlan.TempDir -and (Test-Path -LiteralPath $oldNamePlan.TempDir)) { Remove-Item -LiteralPath $oldNamePlan.TempDir -Recurse -Force -ErrorAction SilentlyContinue }
    & $install -ConfigDir $oldNameDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $oldNameShell = [string](Read-ConfigFrom $oldNameDir)['shell']
    Check 'legacy integer-named wrapper is not reused and is cleaned up' ($oldNameRejected -and -not (Test-Path -LiteralPath $oldNameExe) -and $oldNameShell -match $currentWrapperPattern)

    $oldQueryDir = Join-Path $root 'config-legacy-query'
    $oldQueryState = Join-Path $oldQueryDir 'msys-shell'
    $oldQueryExe = Join-Path $oldQueryState 'msys-bash-v1.0.0-444444444444.exe'
    New-FakeWrapperExe $oldQueryExe "abi=1`nbuild=2`n"
    Write-ConfigTo $oldQueryDir ([ordered]@{ '$schema' = 'https://opencode.ai/config.json'; shell = ($oldQueryExe -replace '\\', '/'); model = 'legacy-query' })
    $script:stateDir = $oldQueryState
    $oldQueryPlan = Get-WrapperPlan -Config (Read-ConfigFrom $oldQueryDir) -Bash $realBash -Msystem 'UCRT64' -ExpectedVersion $wrapperVersion -HostArch (Get-HostArchitecture)
    $oldQueryRejected = $oldQueryPlan.Mode -match '^compiled-'
    if ($oldQueryPlan.TempDir -and (Test-Path -LiteralPath $oldQueryPlan.TempDir)) { Remove-Item -LiteralPath $oldQueryPlan.TempDir -Recurse -Force -ErrorAction SilentlyContinue }
    & $install -ConfigDir $oldQueryDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $oldQueryShell = [string](Read-ConfigFrom $oldQueryDir)['shell']
    Check 'legacy abi/build query wrapper is not reused and is cleaned up' ($oldQueryRejected -and -not (Test-Path -LiteralPath $oldQueryExe) -and $oldQueryShell -match $currentWrapperPattern)

    # 8. Upgrade from the old installer: legacy plugin entries must be removed
    #    before backup, and old state/service env/wrapper files cleaned up.
    $upgradeDir = Join-Path $root 'config-upgrade'
    $oldPrompt = 'if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi'
    $oldEnvScript = $pluginPath + '/bash-env.sh'
    $oldConfigObj = [ordered]@{
        '$schema' = 'https://opencode.ai/config.json'
        plugins   = @(
            'C:/keep/other-plugin',
            'C:/old/plugins/msys-shell',
            [ordered]@{ package = $pluginPath; options = [ordered]@{ bash = $realBashNorm; msystem = 'UCRT64'; envScript = $oldEnvScript } }
        )
        shell     = $realBashNorm
        model     = 'upgrade-model'
    }
    Write-ConfigTo $upgradeDir $oldConfigObj
    New-Item -ItemType Directory -Force -Path (Join-Path $upgradeDir 'msys-shell') | Out-Null
    Write-Utf8Text (Join-Path $upgradeDir 'msys-shell.state.json') '{"version":2,"obsolete":true}'
    Write-Utf8Text (Join-Path $upgradeDir 'opencode.json.msys-shell.bak') '{"stale":true,"plugins":["C:/old/plugins/msys-shell"]}'
    Write-Utf8Text (Join-Path $upgradeDir 'msys-shell\old-bash.exe') 'old'
    Write-Utf8Text (Join-Path $upgradeDir 'msys-shell\old-bash.conf') 'old'
    Write-Utf8Text (Join-Path $upgradeDir 'service.json') ([ordered]@{
        password = 'keep-pass'
        env      = [ordered]@{
            BASH_ENV       = $oldEnvScript
            MSYSTEM        = 'UCRT64'
            CHERE_INVOKING = '1'
            PROMPT_COMMAND = $oldPrompt
            USER_VAR       = 'keep'
        }
    } | ConvertTo-Json -Depth 20)

    & $install -ConfigDir $upgradeDir -BashPath $realBash -ShellDiscoveryFile $emptyDiscovery @compileParams | Out-Null
    $upConfig = Read-ConfigFrom $upgradeDir
    $upLog = Get-Log $upgradeDir
    $upBackup = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $upgradeDir 'opencode.json.msys-shell.bak'))
    $upService = ConvertFrom-JsonHashtable (Read-Utf8Text (Join-Path $upgradeDir 'service.json'))

    $upConfigText = Read-Utf8Text (Join-Path $upgradeDir 'opencode.json')
    $upBackupText = Read-Utf8Text (Join-Path $upgradeDir 'opencode.json.msys-shell.bak')
    Check 'upgrade removes legacy plugin entries from config' (-not (Test-ConfigHasLegacyPlugin $upConfig) -and $upConfigText -match 'C:/keep/other-plugin' -and $upConfig['model'] -eq 'upgrade-model' -and $upConfig['shell'] -match 'msys-bash-')
    Check 'upgrade backup excludes legacy plugin entries' (-not ($upBackupText -match 'msys-shell') -and $upBackupText -match 'C:/keep/other-plugin' -and $upBackup['shell'] -eq $realBashNorm -and $upBackup['model'] -eq 'upgrade-model')
    Check 'upgrade log records removed legacy plugin entries' (@($upLog['removedLegacyPlugins']).Count -ge 2 -and @($upLog['changedKeys']) -contains 'plugins' -and @($upLog['changedKeys']) -contains 'shell') ("removed=$(@($upLog['removedLegacyPlugins']) -join ',') changed=$(@($upLog['changedKeys']) -join ',')")
    Check 'upgrade removes old state file and leftover wrapper files' ($upLog['legacyStateRemoved'] -eq $true -and -not (Test-Path -LiteralPath (Join-Path $upgradeDir 'msys-shell.state.json')) -and -not (Test-Path -LiteralPath (Join-Path $upgradeDir 'msys-shell\old-bash.exe')) -and -not (Test-Path -LiteralPath (Join-Path $upgradeDir 'msys-shell\old-bash.conf')) -and @($upLog['legacyFilesRemoved']).Count -ge 2)
    Check 'upgrade cleans legacy service env variables and keeps others' ($upService['password'] -eq 'keep-pass' -and $upService['env']['USER_VAR'] -eq 'keep' -and -not $upService['env'].Contains('BASH_ENV') -and -not $upService['env'].Contains('MSYSTEM') -and -not $upService['env'].Contains('CHERE_INVOKING') -and -not $upService['env'].Contains('PROMPT_COMMAND') -and @($upLog['legacyServiceEnvRemoved']).Count -eq 4)

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pluginDir 'verify.ps1') -ConfigDir $upgradeDir -Deep | Out-Null
    Check 'verify passes on upgraded install and asserts no legacy leftovers' ($LASTEXITCODE -eq 0)

    & $install -ConfigDir $upgradeDir -Uninstall | Out-Null
    $upRolled = Read-ConfigFrom $upgradeDir
    Check 'uninstall after upgrade restores sanitized backup without legacy entry' ($upRolled['shell'] -eq $realBashNorm -and (@($upRolled['plugins']) -contains 'C:/keep/other-plugin') -and -not ((Read-Utf8Text (Join-Path $upgradeDir 'opencode.json')) -match 'msys-shell'))

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'interactive.ps1') -BashPath $realBash | Out-Null
    Check 'interactive prompt branches pass' ($LASTEXITCODE -eq 0)
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
