/**
 * Fake LSP server for the client tests.
 *
 * The lifecycle scenarios are adapted from Neovim's fake LSP test server:
 * https://github.com/neovim/neovim/blob/master/test/functional/fixtures/fake-lsp-server.lua
 *
 * This file is test-only. It writes every received message to FAKE_LSP_LOG as
 * JSON Lines so the test runner can assert on the client's protocol traffic.
 */

import { appendFileSync } from "node:fs"
import { pathToFileURL } from "node:url"

const logPath = process.env.FAKE_LSP_LOG
const rootUri = process.env.FAKE_LSP_ROOT_URI || pathToFileURL(process.cwd()).toString()
const rootPath = process.env.FAKE_LSP_ROOT || process.cwd()
const mode = process.env.FAKE_LSP_MODE || ""

function log(entry) {
  if (!logPath) return
  try {
    appendFileSync(logPath, `${JSON.stringify(entry)}\n`)
  } catch {
    // Ignore logging failures.
  }
}

let buffer = Buffer.alloc(0)

function send(message) {
  const body = JSON.stringify(message)
  process.stdout.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`)
  log({ direction: "server->client", message })
}

function respond(id, result) {
  send({ jsonrpc: "2.0", id, result })
}

function notify(method, params) {
  send({ jsonrpc: "2.0", method, params })
}

function request(id, method, params) {
  send({ jsonrpc: "2.0", id, method, params })
}

let nextServerRequestId = 1000
const untitledUri = "file:///z%3A/opencode-lsp-fake/untitled.ts"

function diagnostics(message) {
  return [
    {
      range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } },
      severity: 1,
      source: "fake-lsp",
      message,
    },
  ]
}

function normalizeUri(uri) {
  // Deliberately lower-case the drive letter. Some Windows servers do this, and
  // the client must normalize URIs before matching diagnostics to open files.
  return uri.replace(/^file:\/\/\/([A-Za-z]):/, (_, drive) => `file:///${drive.toLowerCase()}:`)
}

function publishDiagnostics(uri, message) {
  notify("textDocument/publishDiagnostics", { uri: normalizeUri(uri), diagnostics: diagnostics(message) })
}

function publishEmpty(uri) {
  notify("textDocument/publishDiagnostics", { uri: normalizeUri(uri), diagnostics: [] })
}

function handle(message) {
  if (message?.id !== undefined && !message.method) {
    log({ direction: "client->server-response", message })
    return
  }

  log({ direction: "client->server", message })

  switch (message?.method) {
    case "initialize": {
      const capabilities = {
        textDocumentSync: 1,
        hoverProvider: true,
        definitionProvider: true,
        referencesProvider: true,
        documentSymbolProvider: true,
        workspaceSymbolProvider: true,
        renameProvider: true,
        codeActionProvider: true,
      }
      if (mode === "pull" || mode === "pull-silent") {
        capabilities.diagnosticProvider = { interFileDependencies: false, workspaceDiagnostics: false }
      }
      respond(message.id, {
        capabilities,
        serverInfo: { name: "fake-lsp", version: "1.0.0" },
      })
      break
    }

    case "initialized":
      // The client must answer server-initiated requests without hanging.
      request(nextServerRequestId++, "workspace/configuration", {
        items: [{ section: "fake.section" }],
      })
      request(nextServerRequestId++, "workspace/workspaceFolders", null)
      request(nextServerRequestId++, "client/registerCapability", {
        registrations: [{ id: "fake.watch", method: "workspace/didChangeWatchedFiles" }],
      })
      request(nextServerRequestId++, "workspace/applyEdit", {
        edit: { changes: {} },
      })
      notify("window/logMessage", { type: 3, message: "fake-lsp initialized" })
      break

    case "textDocument/didOpen": {
      const uri = message.params.textDocument.uri
      if (mode === "progress") {
        notify("$/progress", { token: "fake-init", value: { kind: "begin", title: "Initializing fake LSP" } })
        publishEmpty(uri)
        setTimeout(() => {
          notify("$/progress", { token: "fake-init", value: { kind: "end" } })
          publishDiagnostics(uri, "after-progress")
        }, 80)
        break
      }
      if (mode === "empty-first" || mode === "empty-always") {
        publishEmpty(uri)
        break
      }
      if (mode === "silent" || mode === "slow-hover" || mode === "pull" || mode === "pull-silent") break
      if (mode === "exit-on-open") process.exit(1)
      publishDiagnostics(uri, "opened")
      break
    }

    case "textDocument/diagnostic": {
      if (mode === "pull-silent") break
      respond(message.id, { kind: "full", items: diagnostics(mode === "pull" ? "pull-result" : "diagnostic-result") })
      break
    }

    case "textDocument/didChange": {
      const uri = message.params.textDocument.uri
      if (mode === "empty-first") {
        publishDiagnostics(uri, "after-revalidate")
        break
      }
      if (mode === "empty-always") {
        publishEmpty(uri)
        break
      }
      if (mode === "silent") break
      publishDiagnostics(uri, "changed")
      break
    }

    case "textDocument/hover": {
      const reply = () => {
        respond(message.id, {
          contents: { kind: "markdown", value: "**fake hover**" },
        })
      }
      if (mode === "slow-hover") setTimeout(reply, 300)
      else reply()
      break
    }

    case "textDocument/definition":
      respond(message.id, [
        { uri: message.params.textDocument.uri, range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } } },
      ])
      break

    case "textDocument/references":
      respond(message.id, [
        { uri: message.params.textDocument.uri, range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } } },
        { uri: message.params.textDocument.uri, range: { start: { line: 1, character: 0 }, end: { line: 1, character: 1 } } },
      ])
      break

    case "textDocument/documentSymbol":
      respond(message.id, [
        {
          name: "fakeSymbol",
          kind: 12,
          range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } },
          selectionRange: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } },
        },
      ])
      break

    case "workspace/symbol":
      respond(message.id, [
        {
          name: "fakeWorkspaceSymbol",
          kind: 12,
          location: { uri: untitledUri, range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } } },
        },
      ])
      break

    case "textDocument/rename":
      respond(message.id, {
        changes: {
          [message.params.textDocument.uri]: [
            {
              range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } },
              newText: message.params.newName,
            },
          ],
        },
      })
      break

    case "textDocument/codeAction":
      respond(message.id, [{ title: "Fake quick fix", kind: "quickfix" }])
      break

    case "shutdown":
      respond(message.id, null)
      break

    case "exit":
      log({ event: "exit" })
      process.exit(0)
      break

    default:
      if (message?.id !== undefined) respond(message.id, null)
      break
  }
}

process.stdin.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk])

  while (true) {
    const headerEnd = buffer.indexOf("\r\n\r\n")
    if (headerEnd < 0) return

    const header = buffer.subarray(0, headerEnd).toString("ascii")
    const match = /Content-Length:\s*(\d+)/i.exec(header)
    if (!match) {
      buffer = buffer.subarray(headerEnd + 4)
      continue
    }

    const length = Number(match[1])
    const bodyStart = headerEnd + 4
    if (buffer.length < bodyStart + length) return

    const body = buffer.subarray(bodyStart, bodyStart + length).toString("utf8")
    buffer = buffer.subarray(bodyStart + length)

    try {
      handle(JSON.parse(body))
    } catch (error) {
      log({ event: "parse-error", error: String(error) })
    }
  }
})

process.stdin.on("end", () => {
  log({ event: "stdin-end" })
})

log({ event: "started", rootUri, rootPath })
