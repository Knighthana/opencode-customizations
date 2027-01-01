# Scans tracked files for content that does not belong in a public repository:
# references to private/audit repositories, absolute user paths, and secrets.
#
#   powershell -File .\tools\check-public.ps1
#   pwsh        -File .\tools\check-public.ps1
#
# Works on Windows PowerShell 5.1 and PowerShell 7+. Exit code 0 means clean.
# The patterns are written as \uXXXX escapes so this file stays ASCII and the
# Chinese terms match even when Windows PowerShell 5.1 reads it as ANSI.

[CmdletBinding()]
param(
  [string]$Root
)

$ErrorActionPreference = "Stop"

$root = if ($Root) { (Resolve-Path -LiteralPath $Root).Path } else { Split-Path -Parent $PSScriptRoot }

$rules = @(
  @{
    Name    = "private-repo reference"
    Pattern = '(\u79c1\u6709\u4ed3\u5e93|\u672c\u5730\u79c1\u6709|\u672c\u673a OpenCode|\u6539\u52a8\u5ba1\u8ba1|\u4e0d\u63a8\u5230\u8fdc\u7a0b|\u4e2a\u4eba\u673a\u5668\u7684\u914d\u7f6e|\u8e29\u5751\u8bb0\u5f55)'
  },
  @{
    Name    = "absolute user path"
    Pattern = '[A-Za-z]:\\Users\\[^\\\s"'']+'
  },
  @{
    Name    = "credential"
    Pattern = '(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{20,}|unl_[A-Za-z0-9_-]{16,}|ssh-(?:rsa|ed25519) [A-Za-z0-9+/=]{20,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY)'
  },
  @{
    Name    = "machine-specific MSYS2 path"
    Pattern = '[A-Za-z]:[\\/]Tools[\\/]msys64'
  },
  @{
    Name    = "computer name"
    Pattern = '(?-i:DESKTOP-[A-Z0-9]{5,})'
  },
  @{
    Name    = "personal email"
    Pattern = '[A-Za-z0-9._%+-]+@(?:outlook|gmail|hotmail|live|yahoo|qq|163|126|icloud)\.[A-Za-z]{2,}'
  }
)

function Get-RepositoryFiles([string]$Path) {
  $git = Get-Command git -ErrorAction SilentlyContinue

  if ($git) {
    $listed = & git -C $Path ls-files 2>$null

    if ($LASTEXITCODE -eq 0 -and $listed) {
      return @($listed)
    }
  }

  # `-Name` yields paths relative to $Path, which avoids mixing 8.3 and long
  # path prefixes when TEMP or the repository lives under a short name.
  return @(
    Get-ChildItem -LiteralPath $Path -Recurse -File -Force -Name |
      Where-Object { $_ -notmatch "^\.git([\\/]|$)" }
  )
}

$findings = New-Object System.Collections.Generic.List[object]
$scanned = 0

foreach ($relative in Get-RepositoryFiles $root) {
  $relative = $relative -replace "/", [IO.Path]::DirectorySeparatorChar
  $file = Join-Path $root $relative

  if (-not (Test-Path -LiteralPath $file)) { continue }

  $bytes = [IO.File]::ReadAllBytes($file)

  # Binaries are not allowed in this repository; installers compile wrappers
  # locally. Report them instead of silently scanning/skipping them.
  if ([Array]::IndexOf($bytes, [byte]0) -ge 0 -or $relative -match '\.(exe|dll|so|dylib|pdb|obj)$') {
    $findings.Add([pscustomobject]@{
        File    = $relative
        Line    = 0
        Rule    = "binary file"
        Content = "(binary payloads must be built locally, not committed)"
      })
    continue
  }

  $scanned++
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  $lines = [regex]::Split($text, "\r?\n")

  for ($i = 0; $i -lt $lines.Length; $i++) {
    foreach ($rule in $rules) {
      if ($lines[$i] -match $rule.Pattern) {
        $findings.Add([pscustomobject]@{
            File    = $relative
            Line    = $i + 1
            Rule    = $rule.Name
            Content = $lines[$i].Trim()
          })
      }
    }
  }
}

# Entry README shape guard (desktop plugins; new Windows entries must follow
# the whitelist in docs/maintenance.md).
$readmeForbidden = @(
  @{ Name = "README implementation term"; Pattern = 'csc\.exe|install-log\.json|msys-bash\.cs|\bCAS\b|tests[\\/]test\.|\u4e0d\u518d\u7528\u6b63\u5219|\u7ea6 [0-9]+ \u884c|state\.json' }
)
$allowedH2Pattern = '^(?:\u662f\u4ec0\u4e48|\u4f5c\u7528|\u5b83\u505a\u4ec0\u4e48|\u8981\u6c42|\u5b89\u88c5|\u4f7f\u7528|\u9650\u5236|\u5378\u8f7d)$'
foreach ($relative in Get-RepositoryFiles $root) {
  $normalized = $relative -replace '\\', '/'
  if ($normalized -notmatch '(^|/)desktop/(shared|windows|macos|linux)/plugins/[^/]+/README\.md$') { continue }
  $file = Join-Path $root ($relative -replace '/', [IO.Path]::DirectorySeparatorChar)
  if (-not (Test-Path -LiteralPath $file)) { continue }
  $bytes = [IO.File]::ReadAllBytes($file)
  if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { continue }
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  $lines = [regex]::Split($text, "\r?\n")
  for ($i = 0; $i -lt $lines.Length; $i++) {
    $line = $lines[$i]
    if ($normalized -match '^desktop/windows/plugins/[^/]+/README\.md$' -and $line -match '^##\s+(.+?)\s*$') {
      $heading = $Matches[1]
      if ($heading -notmatch $allowedH2Pattern) {
        $findings.Add([pscustomobject]@{
            File    = $relative
            Line    = $i + 1
            Rule    = "README section not in whitelist"
            Content = $line.Trim()
          })
      }
    }
    foreach ($rule in $readmeForbidden) {
      if ($line -match $rule.Pattern) {
        $findings.Add([pscustomobject]@{
            File    = $relative
            Line    = $i + 1
            Rule    = $rule.Name
            Content = $line.Trim()
          })
      }
    }
  }
}

Write-Host ""
Write-Host "Public-repository scan"
Write-Host "---------------------"

if ($findings.Count -eq 0) {
  Write-Host ("Scanned {0} text files; no findings." -f $scanned) -ForegroundColor Green
  exit 0
}

foreach ($finding in $findings) {
  Write-Host ("{0}:{1}: [{2}] {3}" -f $finding.File, $finding.Line, $finding.Rule, $finding.Content) -ForegroundColor Red
}

Write-Host ""
Write-Host ("{0} finding(s) in {1} scanned files." -f $findings.Count, $scanned)
Write-Host "Remove private context from public docs; keep personal notes outside this repo."
exit 1
