# Minimal LSP server used only by the plugin self test.
# It speaks Content-Length framed JSON-RPC on stdin/stdout.

$ErrorActionPreference = "Stop"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8

function Send-Message($message) {
  $body = $message | ConvertTo-Json -Compress -Depth 30
  $bytes = $utf8.GetBytes($body)
  [Console]::Out.Write("Content-Length: $($bytes.Length)`r`n`r`n$body")
  [Console]::Out.Flush()
}

function Send-Result($id, $result) {
  Send-Message @{ jsonrpc = "2.0"; id = $id; result = $result }
}

function Send-Notification($method, $params) {
  Send-Message @{ jsonrpc = "2.0"; method = $method; params = $params }
}

function New-Range($line, $character) {
  @{
    start = @{ line = $line; character = $character }
    end   = @{ line = $line; character = $character + 3 }
  }
}

function New-Diagnostic {
  @{
    range    = (New-Range 0 0)
    severity = 1
    source   = "fake-lsp"
    message  = "fake diagnostic from the OpenCode LSP self test"
  }
}

$initialized = $false
$openedUris = @{}

while ($true) {
  $header = [Console]::In.ReadLine()
  if ($null -eq $header) { break }
  if ($header -notmatch '^Content-Length:\s*(\d+)') { continue }

  $length = [int]$Matches[1]
  while (($line = [Console]::In.ReadLine()) -ne "") {
    if ($null -eq $line) { break }
  }

  $buffer = New-Object char[] $length
  $read = 0
  while ($read -lt $length) {
    $count = [Console]::In.ReadBlock($buffer, $read, $length - $read)
    if ($count -le 0) { break }
    $read += $count
  }
  if ($read -ne $length) { break }

  $json = -join $buffer[0..($length - 1)]
  $message = $json | ConvertFrom-Json
  $method = $message.method
  $id = $message.id

  switch ($method) {
    "initialize" {
      Send-Result $id @{
        capabilities = @{
          textDocumentSync = 1
          hoverProvider = $true
          definitionProvider = $true
          referencesProvider = $true
          documentSymbolProvider = $true
          workspaceSymbolProvider = $true
          renameProvider = $true
          codeActionProvider = $true
          diagnosticProvider = @{ interFileDependencies = $false; workspaceDiagnostics = $false }
        }
        serverInfo = @{ name = "fake-lsp"; version = "1.0.0" }
      }
    }
    "initialized" {
      $initialized = $true
    }
    "textDocument/didOpen" {
      $uri = $message.params.textDocument.uri
      $openedUris[$uri] = $true
      Send-Notification "textDocument/publishDiagnostics" @{
        uri = $uri
        diagnostics = @((New-Diagnostic))
      }
    }
    "textDocument/didChange" {
      $uri = $message.params.textDocument.uri
      Send-Notification "textDocument/publishDiagnostics" @{
        uri = $uri
        diagnostics = @((New-Diagnostic))
      }
    }
    "textDocument/diagnostic" {
      Send-Result $id @{ kind = "full"; items = @((New-Diagnostic)) }
    }
    "textDocument/hover" {
      Send-Result $id @{ contents = @{ kind = "markdown"; value = "**fake hover** from the OpenCode LSP self test" } }
    }
    "textDocument/definition" {
      $uri = $message.params.textDocument.uri
      Send-Result $id @(@{ uri = $uri; range = (New-Range 0 0) })
    }
    "textDocument/references" {
      $uri = $message.params.textDocument.uri
      Send-Result $id @(@{ uri = $uri; range = (New-Range 0 0) })
    }
    "textDocument/documentSymbol" {
      Send-Result $id @(@{
        name = "selftest"
        kind = 12
        range = (New-Range 0 0)
        selectionRange = (New-Range 0 0)
      })
    }
    "workspace/symbol" {
      $uri = if ($openedUris.Count -gt 0) { $openedUris.Keys | Select-Object -First 1 } else { "file:///selftest.txt" }
      Send-Result $id @(@{
        name = "selftest"
        kind = 12
        location = @{ uri = $uri; range = (New-Range 0 0) }
      })
    }
    "textDocument/rename" {
      $uri = $message.params.textDocument.uri
      $changes = @{}
      $changes[$uri] = @(@{ range = (New-Range 0 0); newText = $message.params.newName })
      Send-Result $id @{ changes = $changes }
    }
    "textDocument/codeAction" {
      Send-Result $id @(@{ title = "Fake quick fix"; kind = "quickfix" })
    }
    "shutdown" {
      Send-Result $id $null
    }
    "exit" {
      break
    }
    default {
      if ($null -ne $id) { Send-Result $id $null }
    }
  }

  if ($method -eq "exit") { break }
}
