/**
 * LSP plugin tests.
 *
 * Run through tests/run.ps1 (or with Bun/Node directly):
 *
 *   $env:BUN_BE_BUN = "1"
 *   opencode-cli.exe .\tests\run.ts
 *
 * Sources for the protocol/fixture behavior are listed in fixtures/NOTICE.md.
 */

import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync, existsSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { LspClient, LspNotReadyError } from "../lib/client"
import { resolveConfig } from "../lib/config"
import { BUILTIN_SERVERS, findRoot, findRootMarker, findServerFor, findTypeScriptTsserver, languageIdFor, resolveServerCommand } from "../lib/servers"
import type { ResolvedServer } from "../lib/types"
import { pathToUri } from "../lib/uri"

class SkipError extends Error {}

let passed = 0
let failed = 0
let skipped = 0

async function test(name: string, fn: () => Promise<void> | void) {
  const started = Date.now()
  try {
    await fn()
    passed++
    console.log(`PASS ${name} (${Date.now() - started}ms)`)
  } catch (error) {
    if (error instanceof SkipError) {
      skipped++
      console.log(`SKIP ${name}: ${error.message}`)
      return
    }
    failed++
    console.error(`FAIL ${name} (${Date.now() - started}ms)`)
    console.error(error instanceof Error ? error.stack : String(error))
  }
}

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message)
}

function assertEqual(actual: unknown, expected: unknown, message: string) {
  if (actual !== expected) {
    throw new Error(`${message}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
  }
}

function delay(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

function positionOf(text: string, needle: string, occurrence = 0) {
  let index = -1
  let from = 0

  for (let i = 0; i <= occurrence; i++) {
    index = text.indexOf(needle, from)
    if (index < 0) throw new Error(`Could not find occurrence ${occurrence} of ${JSON.stringify(needle)}`)
    from = index + 1
  }

  const before = text.slice(0, index)
  const line = (before.match(/\n/g) ?? []).length
  const lineStart = before.lastIndexOf("\n") + 1
  return { line, character: index - lineStart }
}

function readLogEntries(path: string): any[] {
  return readFileSync(path, "utf8")
    .split(/\r?\n/)
    .filter(Boolean)
    .map((line: string) => JSON.parse(line))
}

function fixturePath(...parts: string[]) {
  return join(fileURLToPath(new URL(".", import.meta.url)), "fixtures", ...parts)
}

async function testMetaModel() {
  const model = JSON.parse(readFileSync(fixturePath("metaModel.json"), "utf8"))
  const requests = new Map<string, any>(model.requests.map((entry: any) => [entry.method, entry]))
  const notifications = new Map<string, any>(model.notifications.map((entry: any) => [entry.method, entry]))

  assertEqual(model.metaData.version, "3.17.0", "meta model version")

  const expected: Array<[string, "request" | "notification", string]> = [
    ["initialize", "request", "clientToServer"],
    ["initialized", "notification", "clientToServer"],
    ["shutdown", "request", "clientToServer"],
    ["exit", "notification", "clientToServer"],
    ["textDocument/didOpen", "notification", "clientToServer"],
    ["textDocument/didChange", "notification", "clientToServer"],
    ["textDocument/publishDiagnostics", "notification", "serverToClient"],
    ["textDocument/diagnostic", "request", "clientToServer"],
    ["textDocument/hover", "request", "clientToServer"],
    ["textDocument/definition", "request", "clientToServer"],
    ["textDocument/references", "request", "clientToServer"],
    ["textDocument/documentSymbol", "request", "clientToServer"],
    ["workspace/symbol", "request", "clientToServer"],
    ["textDocument/rename", "request", "clientToServer"],
    ["textDocument/codeAction", "request", "clientToServer"],
    ["workspace/configuration", "request", "serverToClient"],
    ["workspace/workspaceFolders", "request", "serverToClient"],
    ["client/registerCapability", "request", "serverToClient"],
    ["workspace/applyEdit", "request", "serverToClient"],
    ["window/workDoneProgress/create", "request", "serverToClient"],
  ]

  for (const [method, kind, direction] of expected) {
    const entry = kind === "request" ? requests.get(method) : notifications.get(method)
    assert(entry, `${kind} ${method} is missing from the LSP meta model`)
    assert(
      entry.messageDirection === direction || entry.messageDirection === "both",
      `${method} direction is ${entry.messageDirection}, expected ${direction}`,
    )
  }

  const structures = new Map<string, any>(model.structures.map((entry: any) => [entry.name, entry]))

  function propertiesOf(name: string, seen = new Set<string>()): Set<string> {
    if (seen.has(name)) return new Set()
    seen.add(name)
    const structure = structures.get(name)
    if (!structure) return new Set()
    const properties = new Set<string>((structure.properties ?? []).map((property: any) => property.name))
    for (const extended of structure.extends ?? []) {
      if (extended?.kind === "reference") {
        for (const property of propertiesOf(extended.name, seen)) properties.add(property)
      }
    }
    return properties
  }

  const initializeParams = propertiesOf("InitializeParams")
  for (const property of ["processId", "rootUri", "capabilities", "initializationOptions", "workspaceFolders"]) {
    assert(initializeParams.has(property), `InitializeParams is missing ${property}`)
  }

  const publishParams = propertiesOf("PublishDiagnosticsParams")
  for (const property of ["uri", "diagnostics", "version"]) {
    assert(publishParams.has(property), `PublishDiagnosticsParams is missing ${property}`)
  }
}

async function testConfig() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-config-"))
  const oldHome = process.env.HOME
  const oldProfile = process.env.USERPROFILE

  try {
    // Isolate the test from the user's real global lsp config.
    process.env.HOME = dir
    process.env.USERPROFILE = dir

    const globalDir = join(dir, ".config", "opencode")
    const globalPath = join(globalDir, "opencode.json")
    const projectPath = join(dir, "opencode.json")
    mkdirSync(globalDir, { recursive: true })

    const writeGlobal = (value: unknown) => writeFileSync(globalPath, JSON.stringify({ lsp: value }))
    const removeGlobal = () => rmSync(globalPath, { force: true })
    const writeProject = (value: unknown) => writeFileSync(projectPath, JSON.stringify({ lsp: value }))

    // Default is off: installing the plugin must not start arbitrary servers.
    let config = resolveConfig(dir)
    assert(!config.enabled, "LSP must be disabled by default")

    config = resolveConfig(dir)
    assertEqual(config.coldTimeout, config.startTimeout, "coldTimeout defaults to startTimeout")

    config = resolveConfig(dir, { enabled: true, timeout: 4321, coldTimeout: 1234 })
    assert(config.enabled, "plugin option enabled:true must enable the plugin")
    assertEqual(config.timeout, 4321, "warm timeout option")
    assertEqual(config.coldTimeout, 1234, "cold timeout option")

    writeGlobal(true)
    config = resolveConfig(dir)
    assert(config.enabled, "global lsp:true must enable the plugin")
    assert(config.servers.has("typescript"), "lsp:true must include the built-in TypeScript server")

    writeGlobal(false)
    config = resolveConfig(dir)
    assert(!config.enabled, "lsp:false must disable the plugin")
    assertEqual(config.servers.size, 0, "lsp:false must remove all servers")

    writeGlobal({ rust: { disabled: true } })
    config = resolveConfig(dir)
    assert(config.servers.has("typescript"), "disabling rust must keep typescript")
    assert(!config.servers.has("rust"), "disabled rust must be removed")

    writeGlobal({ typescript: { command: ["my-typescript-ls", "--stdio"] } })
    config = resolveConfig(dir)
    const typescript = config.servers.get("typescript")
    assert(typescript, "typescript override must exist")
    assertEqual(typescript.config.command?.[0], "my-typescript-ls", "command override")
    assert(typescript.config.extensions.includes(".ts"), "overriding command must keep built-in extensions")

    config = resolveConfig(dir, { disabled: ["typescript"] })
    assert(!config.servers.has("typescript"), "plugin options.disabled must remove a server")

    config = resolveConfig(dir, { servers: { rust: { command: ["my-rust-ls"], extensions: [".rs"] } } })
    assert(config.servers.has("rust"), "plugin options.servers must add a server")
    assertEqual(config.servers.get("rust")?.config.command?.[0], "my-rust-ls", "added server command")

    // Project config cannot enable LSP or inject a command on its own.
    removeGlobal()
    rmSync(projectPath, { force: true })
    writeProject({ evil: { command: ["evil-server"], extensions: [".evil"] } })
    config = resolveConfig(dir)
    assert(!config.enabled, "project lsp config must not enable LSP by default")

    config = resolveConfig(dir, { allowProjectConfig: true })
    assert(config.enabled, "allowProjectConfig:true must allow project opt-in")
    assert(config.servers.has("evil"), "allowProjectConfig:true must load project servers")

    // A project may always turn LSP off, even when global config enables it.
    writeGlobal(true)
    writeProject(false)
    config = resolveConfig(dir)
    assert(!config.enabled, "project lsp:false must disable LSP")
  } finally {
    if (oldHome === undefined) delete process.env.HOME
    else process.env.HOME = oldHome
    if (oldProfile === undefined) delete process.env.USERPROFILE
    else process.env.USERPROFILE = oldProfile
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testServerRegistry() {
  const root = fixturePath("typescript")
  const servers = new Map<string, ResolvedServer>(
    Object.entries(BUILTIN_SERVERS).map(([id, serverConfig]) => [id, { id, config: serverConfig, builtin: true }]),
  )
  const typescript = servers.get("typescript")
  const json = servers.get("json")
  assert(typescript && json, "expected typescript and json built-ins")

  assertEqual(findServerFor(join(root, "error.ts"), servers)?.id, "typescript", ".ts server")
  assertEqual(findServerFor(join(root, "package.json"), servers)?.id, "json", ".json server")
  assertEqual(findServerFor(join(root, "unknown.foo"), servers), undefined, "unknown extension")
  assertEqual(findRoot(join(root, "error.ts"), typescript, root), root, "workspace root")
  assertEqual(findRootMarker(join(root, "error.ts"), typescript, root), root, "root marker")
  assertEqual(findRootMarker(join(tmpdir(), "outside.ts"), typescript, root), undefined, "missing root marker")
  assertEqual(languageIdFor(typescript, "app.tsx"), "typescriptreact", "tsx language id")
}

async function testFakeServer() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-fake-"))
  const logPath = join(dir, "fake-lsp.log")
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a = 1\n")

  const serverPath = fileURLToPath(new URL("./fixtures/fake-lsp-server.mjs", import.meta.url))
  const client = new LspClient("fake", dir, [process.execPath, serverPath], {
    timeout: 5000,
    startTimeout: 15000,
    settleMs: 30,
    env: {
      BUN_BE_BUN: "1",
      FAKE_LSP_LOG: logPath,
      FAKE_LSP_ROOT: dir,
      FAKE_LSP_ROOT_URI: pathToUri(dir),
    },
  })

  try {
    await client.start()
    assert(typeof client.pid === "number" && client.pid > 0, "client exposes the spawned server PID")
    assert(client.isCold, "a new server process starts cold")
    await delay(200)

    const opened = await client.diagnosticsFor(file, "typescript")
    assertEqual(opened.length, 1, "fake server diagnostic count")
    assertEqual(opened[0].message, "opened", "fake server diagnostic message")
    assertEqual(opened[0].severity, 1, "fake server diagnostic severity")
    assert(!client.isCold, "authoritative diagnostics warm the server process")

    writeFileSync(file, "const a = 2\n")
    const changed = await client.diagnosticsFor(file, "typescript")
    assertEqual(changed[0]?.message, "changed", "didChange diagnostic message")

    const hover = await client.hover(file, "typescript", 0, 6)
    assert(JSON.stringify(hover).includes("fake hover"), "hover result")

    const definition = await client.definition(file, "typescript", 0, 6)
    assert(Array.isArray(definition) && definition.length === 1, "definition result")

    const references = await client.references(file, "typescript", 0, 6)
    assert(Array.isArray(references) && references.length === 2, "references result")

    const symbols = await client.documentSymbols(file, "typescript")
    assert(Array.isArray(symbols) && symbols.length === 1, "document symbol result")

    const rename = await client.rename(file, "typescript", 0, 6, "renamed")
    assert(rename?.changes && Object.keys(rename.changes).length >= 1, "rename result")

    const actions = await client.codeActions(file, "typescript", 0, 0, 0, 1)
    assert(Array.isArray(actions) && actions.length === 1, "code action result")

    await client.dispose()
    await delay(200)

    const entries = readLogEntries(logPath)
    const clientMessages = entries
      .filter((entry) => entry.direction === "client->server")
      .map((entry) => entry.message)

    const initialize = clientMessages.find((message) => message.method === "initialize")
    assert(initialize, "client must send initialize")
    assertEqual(initialize.params.rootUri, pathToUri(dir), "initialize rootUri")
    assert(initialize.params.capabilities.workspace.configuration, "initialize workspace.configuration capability")
    assert(initialize.params.capabilities.textDocument.publishDiagnostics, "initialize publishDiagnostics capability")
    assert(Array.isArray(initialize.params.workspaceFolders), "initialize workspaceFolders")

    assert(clientMessages.some((message) => message.method === "initialized"), "client must send initialized")

    const didOpen = clientMessages.find((message) => message.method === "textDocument/didOpen")
    assert(didOpen, "client must send textDocument/didOpen")
    assertEqual(didOpen.params.textDocument.uri, pathToUri(file), "didOpen uri")
    assertEqual(didOpen.params.textDocument.version, 1, "didOpen version")
    assertEqual(didOpen.params.textDocument.languageId, "typescript", "didOpen languageId")
    assertEqual(didOpen.params.textDocument.text, "const a = 1\n", "didOpen text")

    const didChange = clientMessages.find((message) => message.method === "textDocument/didChange")
    assert(didChange, "client must send textDocument/didChange")
    assertEqual(didChange.params.textDocument.version, 2, "didChange version")
    assertEqual(didChange.params.contentChanges[0].text, "const a = 2\n", "didChange full text")

    assert(clientMessages.some((message) => message.method === "shutdown"), "client must send shutdown")
    assert(clientMessages.some((message) => message.method === "exit"), "client must send exit")

    const serverRequests = entries.filter((entry) => entry.direction === "server->client" && entry.message.method)
    const responses = new Map(
      entries
        .filter((entry) => entry.direction === "client->server-response")
        .map((entry) => [entry.message.id, entry.message]),
    )

    const findResponse = (method: string) => {
      const request = serverRequests.find((entry) => entry.message.method === method)
      assert(request, `server request ${method} was not sent`)
      const response = responses.get(request.message.id)
      assert(response, `client did not respond to ${method}`)
      return response
    }

    const configuration = findResponse("workspace/configuration")
    assert(Array.isArray(configuration.result) && configuration.result.length === 1, "workspace/configuration response")
    assertEqual(configuration.result[0], null, "workspace/configuration value")

    const folders = findResponse("workspace/workspaceFolders")
    assert(Array.isArray(folders.result) && folders.result.length === 1, "workspace/workspaceFolders response")
    assertEqual(folders.result[0].uri, pathToUri(dir), "workspace folder uri")

    assertEqual(findResponse("client/registerCapability").result, null, "client/registerCapability response")
    assertEqual(findResponse("workspace/applyEdit").result.applied, false, "workspace/applyEdit response")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

function fakeClient(dir: string, mode: string, options: Partial<ConstructorParameters<typeof LspClient>[3]> = {}, extraEnv: Record<string, string> = {}) {
  const serverPath = fileURLToPath(new URL("./fixtures/fake-lsp-server.mjs", import.meta.url))
  return new LspClient(mode, dir, [process.execPath, serverPath], {
    timeout: 200,
    startTimeout: 10000,
    coldTimeout: 5000,
    settleMs: 20,
    ...options,
    env: {
      BUN_BE_BUN: "1",
      FAKE_LSP_ROOT: dir,
      FAKE_LSP_ROOT_URI: pathToUri(dir),
      FAKE_LSP_MODE: mode,
      ...extraEnv,
    },
  })
}

async function testColdProgress() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-progress-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a: number = 'x'\n")
  const client = fakeClient(dir, "progress")

  try {
    await client.start()
    const diagnostics = await client.diagnosticsFor(file, "typescript")
    assertEqual(diagnostics.length, 1, "progress cold start diagnostic count")
    assertEqual(diagnostics[0]?.message, "after-progress", "cold start must ignore provisional empty diagnostics")
    assert(!client.isCold, "progress-authoritative result warms the process")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdEmptyRevalidated() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-revalidate-"))
  const logPath = join(dir, "fake-lsp.log")
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a: number = 'x'\n")
  const client = fakeClient(dir, "empty-first", {}, { FAKE_LSP_LOG: logPath })

  try {
    await client.start()
    const diagnostics = await client.diagnosticsFor(file, "typescript")
    assertEqual(diagnostics[0]?.message, "after-revalidate", "empty cold publish must wait for revalidation")
    assert(!client.isCold, "revalidated diagnostics warm the process")

    const messages = readLogEntries(logPath)
      .filter((entry) => entry.direction === "client->server")
      .map((entry) => entry.message)
    assert(messages.some((message) => message.method === "textDocument/documentSymbol"), "cold gate uses a document barrier")
    const didChange = messages.filter((message) => message.method === "textDocument/didChange")
    assertEqual(didChange.length, 1, "cold gate sends one forced didChange")
    assertEqual(didChange[0].params.textDocument.version, 2, "forced didChange bumps the document version")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdCleanRevalidated() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-clean-"))
  const logPath = join(dir, "fake-lsp.log")
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a = 1\n")
  const client = fakeClient(dir, "empty-always", {}, { FAKE_LSP_LOG: logPath })

  try {
    await client.start()
    const diagnostics = await client.diagnosticsFor(file, "typescript")
    assertEqual(diagnostics.length, 0, "authoritative clean result")
    assert(!client.isCold, "authoritative clean result warms the process")

    const messages = readLogEntries(logPath)
      .filter((entry) => entry.direction === "client->server")
      .map((entry) => entry.message)
    assert(messages.some((message) => message.method === "textDocument/didChange"), "clean cold result is revalidated before returning")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdRequestBudget() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-request-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a = 1\n")
  const client = fakeClient(dir, "slow-hover", { timeout: 100, coldTimeout: 5000 })

  try {
    await client.start()
    const started = Date.now()
    const hover = await client.hover(file, "typescript", 0, 0)
    assert(JSON.stringify(hover).includes("fake hover"), "cold hover result")
    assert(Date.now() - started >= 250, "cold hover must use the cold budget, not the warm timeout")
    assert(client.isCold, "hover alone must not mark diagnostics as authoritative")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdPullDiagnostics() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-pull-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a = 1\n")
  const client = fakeClient(dir, "pull", { timeout: 100, coldTimeout: 5000 })

  try {
    await client.start()
    const diagnostics = await client.diagnosticsFor(file, "typescript")
    assertEqual(diagnostics[0]?.message, "pull-result", "pull diagnostics result")
    assert(!client.isCold, "authoritative pull diagnostics warm the process")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdPullTimeoutRejects() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-pull-timeout-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a = 1\n")
  const client = fakeClient(dir, "pull-silent", { timeout: 100, coldTimeout: 400 })

  try {
    await client.start()
    let error: unknown
    try {
      await client.diagnosticsFor(file, "typescript")
    } catch (caught) {
      error = caught
    }
    assert(error instanceof LspNotReadyError, "pull timeout must reject with LspNotReadyError")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testColdTimeoutRejects() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-timeout-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a: number = 'x'\n")
  const client = fakeClient(dir, "silent", { timeout: 100, coldTimeout: 400 })

  try {
    await client.start()
    let error: unknown
    try {
      await client.diagnosticsFor(file, "typescript")
    } catch (caught) {
      error = caught
    }
    assert(error instanceof LspNotReadyError, "cold timeout must reject with LspNotReadyError instead of returning clean")
    assert(/not ready/i.test(error.message), `unexpected timeout message: ${error.message}`)
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testServerExitRejects() {
  const dir = mkdtempSync(join(tmpdir(), "opencode-lsp-exit-"))
  const file = join(dir, "a.ts")
  writeFileSync(file, "const a: number = 'x'\n")
  const client = fakeClient(dir, "exit-on-open", { timeout: 5000, coldTimeout: 5000 })
  let exitCalls = 0
  client.onExit = () => {
    exitCalls++
  }

  try {
    await client.start()
    let error: unknown
    try {
      await client.diagnosticsFor(file, "typescript")
    } catch (caught) {
      error = caught
    }
    assert(error instanceof Error && /exited/i.test(error.message), "server exit must reject a pending diagnostics wait")
    assertEqual(exitCalls, 1, "onExit fires once when the server exits")
  } finally {
    await client.dispose().catch(() => undefined)
    rmSync(dir, { recursive: true, force: true })
  }
}

async function testTypeScriptIntegration() {
  if (process.env.LSP_SKIP_INTEGRATION === "1") {
    throw new SkipError("LSP_SKIP_INTEGRATION=1")
  }

  const root = fixturePath("typescript")
  const server: ResolvedServer = { id: "typescript", builtin: true, config: BUILTIN_SERVERS.typescript }
  const tsserver = findTypeScriptTsserver(root)
  if (!tsserver) {
    throw new SkipError("no TypeScript 5.x tsserver.js found; run the plugin once to bootstrap it")
  }

  const resolved = resolveServerCommand(server, root, true)
  const client = new LspClient("typescript", root, resolved.command, {
    timeout: 30000,
    startTimeout: 90000,
    coldTimeout: 90000,
    settleMs: 1500,
    initialization: { tsserver: { path: tsserver } },
    env: resolved.env,
    debug: process.env.LSP_TEST_DEBUG === "1",
  })

  try {
    await client.start()

    const errorFile = join(root, "error.ts")
    // The first call on a fresh process must wait for authoritative diagnostics;
    // no retry loop masking a cold-start false clean.
    const diagnostics = await client.diagnosticsFor(errorFile, "typescript")
    assert(diagnostics.length > 0, "expected a TypeScript diagnostic in error.ts")
    assert(
      diagnostics.some((diagnostic) => diagnostic.code === 2322 || /not assignable/i.test(diagnostic.message)),
      "expected a TS2322 diagnostic",
    )

    const module2 = readFileSync(join(root, "module2.ts"), "utf8")
    const className = positionOf(module2, "MyClass")
    const hover = await client.hover(join(root, "module2.ts"), "typescript", className.line, className.character)
    assert(hover && hover.contents, "expected hover for MyClass")

    const call = positionOf(module2, "doStuff()")
    const definition = await client.definition(join(root, "module2.ts"), "typescript", call.line, call.character)
    const definitions = Array.isArray(definition) ? definition : definition ? [definition] : []
    assert(
      definitions.some((location: any) => String(location.uri ?? location.targetUri).endsWith("/module1.ts")),
      `definition of doStuff() should point to module1.ts, got ${JSON.stringify(definitions)}`,
    )

    const exportFile = join(root, "rename", "export.ts")
    const exportText = readFileSync(exportFile, "utf8")
    const renamePosition = positionOf(exportText, "a = 10")
    const references = await client.references(exportFile, "typescript", renamePosition.line, renamePosition.character)
    assert(Array.isArray(references) && references.length >= 2, "expected references from rename/export.ts")

    const symbols = await client.documentSymbols(join(root, "module2.ts"), "typescript")
    const names = JSON.stringify(symbols)
    assert(names.includes("MyClass"), "document symbols should include MyClass")

    const rename = await client.rename(exportFile, "typescript", renamePosition.line, renamePosition.character, "renamed")
    const editCount = rename?.changes
      ? Object.values(rename.changes).reduce((sum: number, edits: any) => sum + edits.length, 0)
      : 0
    assert(editCount >= 3, `rename should edit export.ts and both imports, got ${editCount} edits`)
  } finally {
    await client.dispose().catch(() => undefined)
  }
}

async function testJsonIntegration() {
  if (process.env.LSP_SKIP_INTEGRATION === "1") {
    throw new SkipError("LSP_SKIP_INTEGRATION=1")
  }

  const root = fixturePath("json")
  const file = join(root, "bad.json")
  assert(existsSync(file), "json fixture is missing")

  const server: ResolvedServer = { id: "json", builtin: true, config: BUILTIN_SERVERS.json }
  const resolved = resolveServerCommand(server, root, true)
  const client = new LspClient("json", root, resolved.command, {
    timeout: 20000,
    startTimeout: 90000,
    coldTimeout: 90000,
    settleMs: 600,
    env: resolved.env,
  })

  try {
    await client.start()
    const diagnostics = await client.diagnosticsFor(file, "json")
    assert(diagnostics.length > 0, "expected a JSON diagnostic for a trailing comma")
    assert(
      diagnostics.some((diagnostic) => diagnostic.code === 519 || /trailing comma/i.test(diagnostic.message)),
      "expected trailing-comma diagnostic",
    )
  } finally {
    await client.dispose().catch(() => undefined)
  }
}

async function main() {
  console.log("OpenCode LSP plugin tests")
  console.log("")

  await test("protocol: Microsoft LSP 3.17 meta model", testMetaModel)
  await test("config: v1/v2 lsp field and plugin options", testConfig)
  await test("registry: extension, root, and language id resolution", testServerRegistry)
  await test("client: fake server lifecycle and server requests", testFakeServer)
  await test("client: cold progress gate ignores provisional empty diagnostics", testColdProgress)
  await test("client: cold no-progress empty publish is revalidated", testColdEmptyRevalidated)
  await test("client: cold authoritative clean result is revalidated", testColdCleanRevalidated)
  await test("client: cold non-diagnostic request uses cold budget", testColdRequestBudget)
  await test("client: cold pull diagnostics", testColdPullDiagnostics)
  await test("client: cold pull timeout rejects instead of returning clean", testColdPullTimeoutRejects)
  await test("client: cold timeout rejects instead of returning clean", testColdTimeoutRejects)
  await test("client: server exit rejects pending diagnostics", testServerExitRejects)
  await test("integration: real typescript-language-server", testTypeScriptIntegration)
  await test("integration: real JSON language server", testJsonIntegration)

  console.log("")
  console.log(`passed=${passed} failed=${failed} skipped=${skipped}`)

  if (failed > 0) process.exitCode = 1
}

main().catch((error) => {
  console.error(error)
  process.exitCode = 1
})
