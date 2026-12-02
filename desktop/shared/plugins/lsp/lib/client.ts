import { spawn } from "node:child_process"
import { appendFileSync, existsSync, readFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { basename, join } from "node:path"
import type { Diagnostic } from "./types"
import { pathToUri, uriKey } from "./uri"

type Pending = {
  resolve: (value: any) => void
  reject: (error: Error) => void
  timer: ReturnType<typeof setTimeout>
}

type Waiter = (diagnostics: Diagnostic[]) => void

export type LspClientOptions = {
  timeout: number
  /** Timeout for initialize, including a first-time package download. Default 60000. */
  startTimeout?: number
  settleMs: number
  initialization?: Record<string, unknown>
  env?: Record<string, string>
  debug?: boolean
}

const SEVERITY_NAMES = ["", "error", "warning", "information", "hint"]

export class LspClient {
  readonly id: string
  readonly root: string
  readonly command: string[]
  private readonly options: LspClientOptions
  private child: any
  private buffer = Buffer.alloc(0)
  private nextId = 1
  private pending = new Map<number, Pending>()
  private diagnostics = new Map<string, Diagnostic[]>()
  private waiters = new Map<string, Waiter[]>()
  private opened = new Map<string, { version: number; text: string; languageId: string }>()
  private disposed = false
  private stderr = ""
  capabilities: Record<string, any> = {}

  constructor(id: string, root: string, command: string[], options: LspClientOptions) {
    this.id = id
    this.root = root
    this.command = command
    this.options = options
  }

  get rootUri(): string {
    return pathToUri(this.root)
  }

  async start(): Promise<void> {
    if (this.child) return

    const [command, ...args] = this.command
    const shell = process.platform === "win32" && /\.(cmd|bat)$/i.test(command)

    if (this.options.debug) {
      try {
        appendFileSync(
          join(tmpdir(), "opencode-lsp-debug.log"),
          `\n=== ${new Date().toISOString()} ${this.id} ===\n${JSON.stringify(
            { command: this.command, root: this.root, initialization: this.options.initialization, env: this.options.env },
            null,
            2,
          )}\n`,
        )
      } catch {
        // Ignore debug log failures.
      }
    }

    this.child = spawn(command, args, {
      cwd: this.root,
      env: { ...process.env, ...(this.options.env ?? {}) },
      stdio: ["pipe", "pipe", "pipe"],
      windowsHide: true,
      shell,
    })

    this.child.on("error", (error: Error) => this.failAll(error))
    this.child.on("exit", (code: number | null, signal: string | null) => {
      if (this.disposed) return
      const detail = this.stderr.trim() ? `: ${this.stderr.trim().slice(-2000)}` : ""
      this.failAll(new Error(`LSP server ${this.id} exited (code=${code}, signal=${signal})${detail}`))
    })
    this.child.stdout.on("data", (chunk: Buffer) => this.onData(chunk))
    this.child.stderr.on("data", (chunk: Buffer) => {
      this.stderr = (this.stderr + chunk.toString("utf8")).slice(-8192)
      if (this.options.debug) {
        try {
          appendFileSync(join(tmpdir(), "opencode-lsp-debug.log"), `[${this.id}] ${chunk.toString("utf8")}`)
        } catch {
          // Ignore debug log failures.
        }
      }
    })

    const initializeResult = await (async () => {
      try {
        return await this.request("initialize", {
          processId: process.pid,
          clientInfo: { name: "opencode-lsp", version: "1.0.0" },
          rootUri: this.rootUri,
          rootPath: this.root,
          workspaceFolders: [{ uri: this.rootUri, name: basename(this.root) || "workspace" }],
          capabilities: {
            workspace: {
              workspaceFolders: true,
              configuration: true,
              workspaceEdit: { documentChanges: true },
            },
            textDocument: {
              synchronization: { dynamicRegistration: false, willSave: false, willSaveWaitUntil: false, didSave: false },
              hover: { contentFormat: ["markdown", "plaintext"] },
              definition: { linkSupport: true },
              references: {},
              documentSymbol: { hierarchicalDocumentSymbolSupport: true },
              workspaceSymbol: {},
              rename: { prepareSupport: false },
              publishDiagnostics: { relatedInformation: true, versionSupport: true },
              diagnostic: { dynamicRegistration: false, relatedDocumentSupport: false },
            },
            window: { workDoneProgress: true },
          },
          initializationOptions: this.options.initialization ?? {},
        }, this.options.startTimeout ?? 60_000)
      } catch (error) {
        this.terminate()
        throw error
      }
    })()

    this.capabilities = initializeResult?.capabilities ?? {}
    this.notify("initialized", {})
  }

  private onData(chunk: Buffer) {
    this.buffer = Buffer.concat([this.buffer, chunk])

    while (true) {
      const headerEnd = this.buffer.indexOf("\r\n\r\n")
      if (headerEnd < 0) return

      const header = this.buffer.subarray(0, headerEnd).toString("ascii")
      const match = /Content-Length:\s*(\d+)/i.exec(header)
      if (!match) {
        this.buffer = this.buffer.subarray(headerEnd + 4)
        continue
      }

      const length = Number(match[1])
      const bodyStart = headerEnd + 4
      if (this.buffer.length < bodyStart + length) return

      const body = this.buffer.subarray(bodyStart, bodyStart + length).toString("utf8")
      this.buffer = this.buffer.subarray(bodyStart + length)

      try {
        this.onMessage(JSON.parse(body))
      } catch (error) {
        if (this.options.debug) console.error(`[opencode-lsp:${this.id}] invalid message`, error)
      }
    }
  }

  private onMessage(message: any) {
    if (this.options.debug) {
      try {
        appendFileSync(join(tmpdir(), "opencode-lsp-debug.log"), `<<< ${JSON.stringify(message)}\n`)
      } catch {
        // Ignore debug log failures.
      }
    }

    if (message && message.id !== undefined && message.method) {
      this.onServerRequest(message)
      return
    }

    if (message && message.id !== undefined && ("result" in message || "error" in message)) {
      const pending = this.pending.get(message.id)
      if (!pending) return
      this.pending.delete(message.id)
      clearTimeout(pending.timer)
      if (message.error) pending.reject(new Error(message.error.message ?? JSON.stringify(message.error)))
      else pending.resolve(message.result)
      return
    }

    if (message?.method === "textDocument/publishDiagnostics") {
      const uri = message.params?.uri
      if (typeof uri !== "string") return
      const diagnostics = Array.isArray(message.params?.diagnostics) ? message.params.diagnostics : []
      const key = uriKey(uri)
      this.diagnostics.set(key, diagnostics)
      this.flushWaiters(key, diagnostics)
      return
    }
  }

  private onServerRequest(message: any) {
    const reply = (result: unknown) => this.send({ jsonrpc: "2.0", id: message.id, result })
    const fail = (code: number, text: string) => this.send({ jsonrpc: "2.0", id: message.id, error: { code, message: text } })

    switch (message.method) {
      case "workspace/configuration":
        reply((message.params?.items ?? []).map(() => null))
        return
      case "workspace/workspaceFolders":
        reply([{ uri: this.rootUri, name: basename(this.root) || "workspace" }])
        return
      case "client/registerCapability":
      case "client/unregisterCapability":
      case "window/workDoneProgress/create":
      case "window/showMessageRequest":
      case "workspace/codeLens/refresh":
      case "workspace/semanticTokens/refresh":
        reply(null)
        return
      case "workspace/applyEdit":
        reply({ applied: false })
        return
      default:
        if (this.options.debug) console.error(`[opencode-lsp:${this.id}] unhandled server request ${message.method}`)
        fail(-32601, `Unsupported request: ${message.method}`)
    }
  }

  private send(message: unknown) {
    if (!this.child?.stdin || this.child.stdin.destroyed) {
      throw new Error(`LSP server ${this.id} is not running`)
    }
    if (this.options.debug) {
      try {
        appendFileSync(join(tmpdir(), "opencode-lsp-debug.log"), `>>> ${JSON.stringify(message)}\n`)
      } catch {
        // Ignore debug log failures.
      }
    }
    const body = JSON.stringify(message)
    this.child.stdin.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`)
  }

  request(method: string, params: unknown, timeout = this.options.timeout): Promise<any> {
    if (this.disposed) return Promise.reject(new Error(`LSP server ${this.id} is disposed`))
    const id = this.nextId++
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id)
        reject(new Error(`LSP request ${method} timed out after ${timeout}ms`))
      }, timeout)
      this.pending.set(id, { resolve, reject, timer })
      try {
        this.send({ jsonrpc: "2.0", id, method, params })
      } catch (error) {
        this.pending.delete(id)
        clearTimeout(timer)
        reject(error)
      }
    })
  }

  notify(method: string, params: unknown) {
    this.send({ jsonrpc: "2.0", method, params })
  }

  async open(file: string, languageId: string): Promise<{ uri: string; text: string }> {
    const uri = pathToUri(file)
    const key = uriKey(uri)
    const text = readFileSync(file, "utf8")
    const current = this.opened.get(uri)

    if (!current) {
      this.opened.set(uri, { version: 1, text, languageId })
      this.diagnostics.delete(key)
      this.notify("textDocument/didOpen", {
        textDocument: { uri, languageId, version: 1, text },
      })
      return { uri, text }
    }

    if (current.text !== text) {
      current.version += 1
      current.text = text
      this.diagnostics.delete(key)
      this.notify("textDocument/didChange", {
        textDocument: { uri, version: current.version },
        contentChanges: [{ text }],
      })
    }

    return { uri, text }
  }

  private flushWaiters(key: string, diagnostics: Diagnostic[]) {
    const waiters = this.waiters.get(key)
    if (!waiters?.length) return
    this.waiters.delete(key)
    for (const waiter of waiters) waiter(diagnostics)
  }

  async diagnosticsFor(file: string, languageId: string, timeout = this.options.timeout): Promise<Diagnostic[]> {
    const { uri } = await this.open(file, languageId)
    const key = uriKey(uri)
    const pull = this.capabilities?.diagnosticProvider

    if (pull) {
      try {
        const result = await this.request("textDocument/diagnostic", { textDocument: { uri } }, timeout)
        if (result?.kind === "full" && Array.isArray(result.items)) return result.items
        if (result?.kind === "unchanged") return this.diagnostics.get(key) ?? []
      } catch {
        // Fall through to push diagnostics.
      }
    }

    if (this.diagnostics.has(key)) return this.diagnostics.get(key) ?? []

    return await new Promise<Diagnostic[]>((resolve) => {
      let latest: Diagnostic[] | undefined
      let settleTimer: ReturnType<typeof setTimeout> | undefined
      let finished = false

      const finish = () => {
        if (finished) return
        finished = true
        clearTimeout(deadline)
        if (settleTimer) clearTimeout(settleTimer)
        const list = this.waiters.get(key) ?? []
        const remaining = list.filter((waiter) => waiter !== waiterFn)
        if (remaining.length) this.waiters.set(key, remaining)
        else this.waiters.delete(key)
        resolve(latest ?? this.diagnostics.get(key) ?? [])
      }

      const waiterFn: Waiter = (diagnostics) => {
        latest = diagnostics
        if (settleTimer) clearTimeout(settleTimer)
        settleTimer = setTimeout(finish, this.options.settleMs)
      }

      const deadline = setTimeout(finish, timeout)
      const waiters = this.waiters.get(key) ?? []
      waiters.push(waiterFn)
      this.waiters.set(key, waiters)
    })
  }

  async hover(file: string, languageId: string, line: number, character: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/hover", { textDocument: { uri }, position: { line, character } })
  }

  async definition(file: string, languageId: string, line: number, character: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/definition", { textDocument: { uri }, position: { line, character } })
  }

  async references(file: string, languageId: string, line: number, character: number, includeDeclaration = true) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/references", {
      textDocument: { uri },
      position: { line, character },
      context: { includeDeclaration },
    })
  }

  async documentSymbols(file: string, languageId: string) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/documentSymbol", { textDocument: { uri } })
  }

  async workspaceSymbols(query: string) {
    return this.request("workspace/symbol", { query })
  }

  async rename(file: string, languageId: string, line: number, character: number, newName: string) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/rename", {
      textDocument: { uri },
      position: { line, character },
      newName,
    })
  }

  async codeActions(file: string, languageId: string, line: number, character: number, endLine: number, endCharacter: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/codeAction", {
      textDocument: { uri },
      range: { start: { line, character }, end: { line: endLine, character: endCharacter } },
      context: { diagnostics: this.diagnostics.get(uriKey(uri)) ?? [] },
    })
  }

  async workspaceDiagnostics(file: string, languageId: string): Promise<Diagnostic[]> {
    if (!existsSync(file)) return []
    return this.diagnosticsFor(file, languageId)
  }

  async dispose() {
    if (this.disposed) return
    try {
      if (this.child && !this.child.killed) {
        await Promise.race([
          this.request("shutdown", null, 1000).catch(() => undefined),
          new Promise((resolve) => setTimeout(resolve, 1200)),
        ])
        this.notify("exit", null)
      }
    } catch {
      // Ignore shutdown failures.
    }
    this.disposed = true
    for (const pending of this.pending.values()) {
      clearTimeout(pending.timer)
      pending.reject(new Error(`LSP server ${this.id} disposed`))
    }
    this.pending.clear()
    await new Promise((resolve) => setTimeout(resolve, 100))
    this.terminate()
  }

  private terminate() {
    const pid = this.child?.pid
    if (!pid) return
    if (this.child?.exitCode !== null && this.child?.exitCode !== undefined) return

    if (process.platform === "win32") {
      try {
        spawn("taskkill", ["/pid", String(pid), "/t", "/f"], { stdio: "ignore", windowsHide: true })
        return
      } catch {
        // Fall through to kill().
      }
    }

    try {
      this.child?.kill()
    } catch {
      // Ignore.
    }
  }

  private failAll(error: Error) {
    for (const pending of this.pending.values()) {
      clearTimeout(pending.timer)
      pending.reject(error)
    }
    this.pending.clear()
  }
}

export function severityName(severity: number | undefined): string {
  return SEVERITY_NAMES[severity ?? 0] || "diagnostic"
}
