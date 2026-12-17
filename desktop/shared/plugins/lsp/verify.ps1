# Checks that OpenCode V2 loads the LSP plugin and that the global config points
# at this directory.
#
#   pwsh -File .\desktop\shared\plugins\lsp\verify.ps1
#   pwsh -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
#
# Exit code 0 = everything passed, 1 = something needs attention.

[CmdletBinding()]
param(
  [switch]$Deep
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "_compat.ps1")

$pluginDir = $PSScriptRoot
$pluginFile = Join-Path $pluginDir "index.ts"
$configPath = Join-Path $HOME ".config\opencode\opencode.json"
$jsoncPath = Join-Path $HOME ".config\opencode\opencode.jsonc"
$desktopRoot = Join-Path $env:LOCALAPPDATA "Programs\ai.opencode.desktop"
$cli = Join-Path $desktopRoot "opencode-cli.exe"
if (-not (Test-Path -LiteralPath $cli)) { $cli = Join-Path $desktopRoot "resources\opencode-cli.exe" }
$logPath = Join-Path $HOME ".local\share\opencode\log\opencode.log"

$checks = New-Object System.Collections.Generic.List[object]

function Add-Check([string]$Name, [bool]$Ok, [string]$Detail = "") {
  $checks.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}

function Normalize-PluginPath([string]$value) {
  if (-not $value) { return "" }

  return (($value -replace "\\", "/").TrimEnd("/")).ToLowerInvariant()
}

function Get-PackageEntry([object]$entry) {
  if ($entry -is [string]) { return $entry }

  if ($entry -is [System.Collections.IDictionary] -and $entry.Contains("package")) {
    return [string]$entry["package"]
  }

  return $null
}

$pluginPath = (Resolve-Path -LiteralPath $pluginDir).Path -replace "\\", "/"
$normalizedPlugin = Normalize-PluginPath $pluginPath

Add-Check "Plugin entrypoint exists" (Test-Path -LiteralPath $pluginFile) $pluginFile
Add-Check "LSP client exists" (Test-Path -LiteralPath (Join-Path $pluginDir "lib\client.ts")) (Join-Path $pluginDir "lib\client.ts")
Add-Check "Fake LSP self-test exists" (Test-Path -LiteralPath (Join-Path $pluginDir "tests\fake-lsp.ps1")) (Join-Path $pluginDir "tests\fake-lsp.ps1")
Add-Check "Test runner exists" (Test-Path -LiteralPath (Join-Path $pluginDir "tests\run.ts")) (Join-Path $pluginDir "tests\run.ts")
Add-Check "Test fixtures exist" (Test-Path -LiteralPath (Join-Path $pluginDir "tests\fixtures\metaModel.json")) (Join-Path $pluginDir "tests\fixtures\metaModel.json")

if (Test-Path -LiteralPath $jsoncPath) {
  Add-Check "No opencode.jsonc shadowing config" $false "Found $jsoncPath; add the plugin there by hand or move it to opencode.json"
}

$configPoints = $false
$configDetail = ""

if (Test-Path -LiteralPath $configPath) {
  try {
    $config = ConvertFrom-JsonHashtable (Read-Utf8Text $configPath)
    $entries = @()

    if ($config.Contains("plugins") -and $null -ne $config["plugins"]) {
      $entries = @($config["plugins"])
    }

    foreach ($entry in $entries) {
      $value = Get-PackageEntry $entry

      if ($null -ne $value -and (Normalize-PluginPath $value) -eq $normalizedPlugin) {
        $configPoints = $true
        break
      }
    }

    $configDetail = $configPath
  } catch {
    $configDetail = "Could not parse $configPath"
  }
} else {
  $configDetail = "Missing $configPath"
}

Add-Check "Config points at this plugin" $configPoints $configDetail

$cliExists = Test-Path -LiteralPath $cli

if (-not $cliExists) {
  $command = Get-Command opencode-cli.exe -ErrorAction SilentlyContinue
  if ($command) {
    $cli = $command.Source
    $cliExists = $true
  }
}

Add-Check "opencode-cli.exe found" $cliExists $cli

$pluginListed = $false
$listDetail = ""

if ($cliExists) {
  try {
    $listDetail = (& $cli plugin list 2>&1 | Out-String)
    $pluginListed = ($listDetail -match [regex]::Escape($pluginPath)) -or ($listDetail -match "(?m)^\s*opencode-lsp\s")
  } catch {
    $listDetail = $_.Exception.Message
  }
}

Add-Check "Server lists opencode-lsp" $pluginListed "opencode-cli.exe plugin list"

if ($Deep) {
  $loadedInLog = $false
  $loadError = $false

  if (Test-Path -LiteralPath $logPath) {
    $tail = Get-Content -LiteralPath $logPath -Tail 4000 -ErrorAction SilentlyContinue
    $loadedInLog = ($tail | Select-String -Pattern 'loading plugin.*opencode-lsp|id=.*plugins/lsp' -Quiet)
    $loadError = ($tail | Select-String -Pattern 'opencode-lsp.*(failed|error)|failed.*opencode-lsp' -Quiet)
  }

  Add-Check "Server log shows a load" $loadedInLog $logPath
  Add-Check "Server log shows no load error" (-not $loadError) $logPath

  $selfTestPath = Join-Path $env:TEMP "opencode-lsp-selftest.json"

  if (Test-Path -LiteralPath $selfTestPath) {
    try {
      $report = ConvertFrom-Json -InputObject (Read-Utf8Text $selfTestPath)
      Add-Check "Plugin self-test passed" ([bool]$report.ok) $selfTestPath
    } catch {
      Add-Check "Plugin self-test report readable" $false $selfTestPath
    }
  }
}

Write-Host "OpenCode LSP plugin verification"
Write-Host ""

foreach ($check in $checks) {
  $status = if ($check.Ok) { "PASS" } else { "FAIL" }
  $color = if ($check.Ok) { "Green" } else { "Red" }
  Write-Host ("[{0}] {1}" -f $status, $check.Name) -ForegroundColor $color

  if ($check.Detail) {
    Write-Host ("       {0}" -f $check.Detail) -ForegroundColor DarkGray
  }
}

$failed = @($checks | Where-Object { -not $_.Ok })

Write-Host ""

if ($failed.Count -eq 0) {
  Write-Host "All checks passed." -ForegroundColor Green
  exit 0
}

Write-Host "$($failed.Count) check(s) failed. See docs/compatibility.md and README.md." -ForegroundColor Red
exit 1
