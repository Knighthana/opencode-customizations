# Runs the LSP plugin test suite through the Bun runtime bundled with
# OpenCode Desktop. No system Node.js is required.
#
#   pwsh -File .\desktop\shared\plugins\lsp\tests\run.ps1
#   pwsh -File .\desktop\shared\plugins\lsp\tests\run.ps1 -SkipIntegration
#
# Exit code 0 = all non-skipped tests passed, 1 = a test failed.

[CmdletBinding()]
param(
  [switch]$SkipIntegration
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$runner = Join-Path $scriptDir "run.ts"
$desktopRoot = Join-Path $env:LOCALAPPDATA "Programs\ai.opencode.desktop"
# Rune (Desktop 2.6+) keeps opencode-cli.exe beside the desktop launcher;
# Electron (2.5.1 and earlier) kept it under resources\.
$cli = @(
  (Join-Path $desktopRoot "opencode-cli.exe"),
  (Join-Path $desktopRoot "resources\opencode-cli.exe")
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $cli) { $cli = Join-Path $desktopRoot "opencode-cli.exe" }

if (-not (Test-Path -LiteralPath $cli)) {
  $command = Get-Command opencode-cli.exe -ErrorAction SilentlyContinue
  if ($command) { $cli = $command.Source }
}

if (-not (Test-Path -LiteralPath $cli)) {
  throw "opencode-cli.exe not found. Set PATH or install OpenCode Desktop."
}

if (-not (Test-Path -LiteralPath $runner)) {
  throw "test runner not found: $runner"
}

$previousBun = $env:BUN_BE_BUN
$previousSkip = $env:LSP_SKIP_INTEGRATION

try {
  $env:BUN_BE_BUN = "1"

  if ($SkipIntegration) {
    $env:LSP_SKIP_INTEGRATION = "1"
  }

  & $cli $runner
  exit $LASTEXITCODE
} finally {
  if ($null -eq $previousBun) { Remove-Item Env:BUN_BE_BUN -ErrorAction SilentlyContinue }
  else { $env:BUN_BE_BUN = $previousBun }

  if ($null -eq $previousSkip) { Remove-Item Env:LSP_SKIP_INTEGRATION -ErrorAction SilentlyContinue }
  else { $env:LSP_SKIP_INTEGRATION = $previousSkip }
}
