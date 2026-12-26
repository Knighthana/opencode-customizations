# Shared helpers for the entry scripts.
#
# The entry scripts run on both Windows PowerShell 5.1 (the version bundled
# with Windows) and PowerShell 7+:
#
#   powershell -File .\install.ps1
#   pwsh        -File .\install.ps1
#
# 5.1 lacks `ConvertFrom-Json -AsHashtable` and `[Text.Encoding]::Latin1`, and
# `Set-Content -Encoding utf8` writes a BOM there. Those differences live here
# so the entry scripts stay readable and keep a single code path.

$script:Utf8NoBom = New-Object Text.UTF8Encoding($false)
$script:Latin1 = [Text.Encoding]::GetEncoding(28591)

# Reads a file as UTF-8 regardless of the host's default ANSI code page.
function Read-Utf8Text([string]$Path) {
  return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}

# Writes UTF-8 without a BOM; Windows PowerShell 5.1 adds one otherwise.
function Write-Utf8Text([string]$Path, [string]$Text) {
  [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

# Converts the output of JavaScriptSerializer into ordered hashtables, so the
# rest of the scripts can use the same indexing, `.Contains()` and
# `ConvertTo-Json` calls on both hosts.
function ConvertTo-OrderedHashtable([object]$Value) {
  if ($null -eq $Value) { return $null }
  if ($Value -is [string]) { return $Value }

  if ($Value -is [System.Collections.IDictionary]) {
    $result = [ordered]@{}

    foreach ($key in $Value.Keys) {
      $result[[string]$key] = ConvertTo-OrderedHashtable $Value[$key]
    }

    return $result
  }

  if ($Value -is [System.Collections.IEnumerable]) {
    return @($Value | ForEach-Object { ConvertTo-OrderedHashtable $_ })
  }

  return $Value
}

# Parses JSON into hashtables on every supported host.
function ConvertFrom-JsonHashtable([string]$Json) {
  if ($PSVersionTable.PSVersion.Major -ge 6) {
    return (ConvertFrom-Json -InputObject $Json -AsHashtable)
  }

  Add-Type -AssemblyName System.Web.Extensions

  $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $serializer.MaxJsonLength = [int]::MaxValue

  return (ConvertTo-OrderedHashtable $serializer.DeserializeObject($Json))
}

# Decodes bytes one-to-one (Latin-1), used to scan app.asar for ASCII markers.
function Get-Latin1Text([byte[]]$Bytes, [int]$Offset, [int]$Count) {
  return $script:Latin1.GetString($Bytes, $Offset, $Count)
}

if (-not ('MsysShellFileIdentity' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class MsysShellFileIdentity {
  [StructLayout(LayoutKind.Sequential)]
  struct FILETIME { public uint Low; public uint High; }

  [StructLayout(LayoutKind.Sequential)]
  struct BY_HANDLE_FILE_INFORMATION {
    public uint FileAttributes;
    public FILETIME CreationTime;
    public FILETIME LastAccessTime;
    public FILETIME LastWriteTime;
    public uint VolumeSerialNumber;
    public uint FileSizeHigh;
    public uint FileSizeLow;
    public uint NumberOfLinks;
    public uint FileIndexHigh;
    public uint FileIndexLow;
  }

  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool GetFileInformationByHandle(
    Microsoft.Win32.SafeHandles.SafeFileHandle hFile,
    out BY_HANDLE_FILE_INFORMATION info);

  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  static extern uint GetFinalPathNameByHandle(
    Microsoft.Win32.SafeHandles.SafeFileHandle hFile,
    StringBuilder path,
    uint pathLength,
    uint flags);

  public static string GetKey(string path) {
    using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
      BY_HANDLE_FILE_INFORMATION info;
      if (!GetFileInformationByHandle(stream.SafeFileHandle, out info)) return null;
      ulong index = ((ulong)info.FileIndexHigh << 32) | info.FileIndexLow;
      return info.VolumeSerialNumber.ToString("X8") + ":" + index.ToString("X16");
    }
  }

  public static string GetFinalPath(string path) {
    using (FileStream stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
      StringBuilder buffer = new StringBuilder(1024);
      uint length = GetFinalPathNameByHandle(stream.SafeFileHandle, buffer, (uint)buffer.Capacity, 0);
      if (length == 0) return null;
      if (length >= buffer.Capacity) {
        buffer = new StringBuilder((int)length + 2);
        length = GetFinalPathNameByHandle(stream.SafeFileHandle, buffer, (uint)buffer.Capacity, 0);
        if (length == 0) return null;
      }
      string value = buffer.ToString(0, (int)length);
      if (value.StartsWith(@"\\?\")) {
        value = value.Substring(4);
        if (value.StartsWith("UNC\\")) value = @"\\" + value.Substring(4);
      }
      return value;
    }
  }
}
'@
}

# Expands environment variables/tilde and turns a relative path (when a base
# directory is supplied) into a full path. Returns $null when a relative path
# has no known base, so callers never guess what it is relative to.
function Resolve-CandidatePath([string]$Path, [string]$BaseDirectory = '') {
  if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
  $value = $Path.Trim()
  if ((($value.StartsWith('"') -and $value.EndsWith('"')) -or
       ($value.StartsWith("'") -and $value.EndsWith("'")) -or
       ($value.StartsWith('`') -and $value.EndsWith('`'))) -and $value.Length -ge 2) {
    $value = $value.Substring(1, $value.Length - 2)
  }
  if ([string]::IsNullOrWhiteSpace($value)) { return $null }
  try { $value = [Environment]::ExpandEnvironmentVariables($value) } catch {}
  if ($value -eq '~' -or $value.StartsWith('~\') -or $value.StartsWith('~/')) {
    $homeDir = $HOME
    if (-not $homeDir) { $homeDir = $env:USERPROFILE }
    if ($homeDir) {
      if ($value.Length -le 1) { $value = $homeDir }
      else { $value = Join-Path $homeDir $value.Substring(2) }
    }
  }
  if (-not [IO.Path]::IsPathRooted($value)) {
    if (-not $BaseDirectory) { return $null }
    $value = Join-Path $BaseDirectory $value
  }
  try { return [IO.Path]::GetFullPath($value) } catch { return $null }
}

# Identity of an existing file: resolves junctions/symlinks/8.3 names and uses
# volume serial + file index so hardlinks/junction aliases compare equal.
function Get-FileIdentity([string]$Path, [string]$BaseDirectory = '') {
  $full = Resolve-CandidatePath $Path $BaseDirectory
  if (-not $full -or -not (Test-Path -LiteralPath $full -PathType Leaf)) { return $null }
  try {
    $key = [MsysShellFileIdentity]::GetKey($full)
    if (-not $key) { return $null }
    $finalPath = $null
    try { $finalPath = [MsysShellFileIdentity]::GetFinalPath($full) } catch {}
    if (-not $finalPath) { $finalPath = $full }
    return [pscustomobject]@{ Key = $key; FullPath = $finalPath }
  }
  catch { return $null }
}

# Case-insensitive lookup for environment maps from `opencode service get env`
# (Windows environment variable names are case-insensitive).
function Get-EnvMapKey([object]$Map, [string]$Name) {
  if ($null -eq $Map -or -not ($Map -is [System.Collections.IDictionary])) { return $null }
  foreach ($key in $Map.Keys) {
    if ([string]$key -ieq $Name) { return [string]$key }
  }
  return $null
}

# Quotes one argument for the Windows command line (CommandLineToArgvW /
# MSVCRT rules), including trailing backslashes before the closing quote.
function ConvertTo-WindowsArgument([string]$Value) {
  if ($null -eq $Value) { return '""' }
  if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
  $builder = New-Object System.Text.StringBuilder
  [void]$builder.Append([char]'"')
  $backslashes = 0
  foreach ($ch in $Value.ToCharArray()) {
    if ($ch -eq '\') { $backslashes++; continue }
    if ($ch -eq '"') {
      if ($backslashes -gt 0) { [void]$builder.Append([char]'\', $backslashes * 2 + 1) }
      else { [void]$builder.Append([char]'\') }
      [void]$builder.Append([char]'"')
      $backslashes = 0
      continue
    }
    if ($backslashes -gt 0) { [void]$builder.Append([char]'\', $backslashes); $backslashes = 0 }
    [void]$builder.Append($ch)
  }
  if ($backslashes -gt 0) { [void]$builder.Append([char]'\', $backslashes * 2) }
  [void]$builder.Append([char]'"')
  return $builder.ToString()
}

# Joins arguments into one Windows process command line string.
function Join-WindowsArguments([string[]]$Arguments) {
  $quoted = @()
  foreach ($argument in @($Arguments)) {
    $quoted += (ConvertTo-WindowsArgument ([string]$argument))
  }
  return ($quoted -join ' ')
}
