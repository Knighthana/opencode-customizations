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

type Waiter = {
  ok: (diagnostics: Diagnostic[]) => void
  fail: (error: Error) => void
}

type OpenDocument = {
  uri: string
  version: number
  text: string
  languageId: string
  /** True only after a diagnostics publish is safe to surface to the agent. */
  authoritative: boolean
  provisional?: Diagnostic[]
  /** A progress begin while this document was pending requires a publish after progress end. */
  sawProgress: boolean
  progressEndSeq: number
  publishSeq: number
  /** Fallback for push-only servers without progress: a forced revalidation didChange was sent. */
  revalidated: boolean
  revalidatedSeq: number
  gateStarted: boolean
  gateVersion: number
}

export type LspClientOptions = {
  timeout: number
  /** Timeout for initialize, including a first-time package download. Default 60000. */
  startTimeout?: number
  /** Timeout for the first authoritative diagnostics after a cold start. Defaults to startTimeout. */
  coldTimeout?: number
  settleMs: number
  initialization?: Record<string, unknown>
  env?: Record<string, string>
  debug?: boolean
}

const SEVERITY_NAMES = ["", "error", "warning", "information", "hint"]

export class LspNotReadyError extends Error {
  constructor(id: string, timeout: number, detail?: string) {
    super(`LSP server ${id} is not ready after ${timeout}ms${detail ? `: ${detail}` : ""}`)
    this.name = "LspNotReadyError"
  }
}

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
  private opened = new Map<string, OpenDocument>()
  private activeProgress = new Set<string>()
  private eventSeq = 0
  private disposed = false
  private exited = false
  private cold = true
  private stderr = ""
  capabilities: Record<string, any> = {}
  onExit?: (error?: Error) => void

  constructor(id: string, root: string, command: string[], options: LspClientOptions) {
    this.id = id
    this.root = root
    this.command = command
    this.options = options
  }

  get rootUri(): string {
    return pathToUri(this.root)
  }

  /** PID of the language-server process, available once spawned. */
  get pid(): number | undefined {
    return this.child?.pid
  }

  /** True until this process generation has produced authoritative diagnostics. */
  get isCold(): boolean {
    return this.cold
  }

  private coldBudget(): number {
    return this.options.coldTimeout ?? this.options.startTimeout ?? 60_000
  }

  private requestBudget(): number {
    // Non-diagnostic requests (hover, definition, references, ...) can also be
    // the first call after spawn, before any diagnostics have warmed the process.
    return this.cold ? this.coldBudget() : this.options.timeout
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

    this.child.on("error", (error: Error) => {
      this.handleExit(error)
    })
    this.child.on("exit", (code: number | null, signal: string | null) => {
      if (this.disposed) return
      const detail = this.stderr.trim() ? `: ${this.stderr.trim().slice(-2000)}` : ""
      this.handleExit(new Error(`LSP server ${this.id} exited (code=${code}, signal=${signal})${detail}`))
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

  private handleExit(error: Error) {
    if (this.disposed || this.exited) return
    this.exited = true
    this.failAll(error)
    this.onExit?.(error)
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

    if (message?.method === "$/progress") {
      this.onProgress(message.params)
      return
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
      this.onPublishDiagnostics(uri, diagnostics)
    }
  }

  private onProgress(params: any) {
    const token = params?.token
    if (token === undefined || token === null) return
    const key = String(token)
    const kind = params?.value?.kind

    if (kind === "begin") {
      this.activeProgress.add(key)
      // Progress began while these documents are still waiting: do not trust
      // any provisional publish that happened before the progress ends.
      for (const doc of this.opened.values()) {
        if (!doc.authoritative) {
          doc.sawProgress = true
          doc.progressEndSeq = 0
        }
      }
      return
    }

    if (kind === "end") {
      this.activeProgress.delete(key)
      if (this.activeProgress.size === 0) {
        const seq = ++this.eventSeq
        for (const doc of this.opened.values()) {
          if (!doc.authoritative && doc.sawProgress) doc.progressEndSeq = seq
        }
      }
    }
  }

  private onPublishDiagnostics(uri: string, diagnostics: Diagnostic[]) {
    const key = uriKey(uri)
    const seq = ++this.eventSeq
    const doc = this.opened.get(key)

    if (!doc) {
      this.diagnostics.set(key, diagnostics)
      return
    }

    doc.publishSeq = seq
    doc.provisional = diagnostics
    if (!this.isAuthoritative(doc, seq)) return
    this.markAuthoritative(key, doc, diagnostics)
  }

  private isAuthoritative(doc: OpenDocument, publishSeq: number): boolean {
    // A publish observed while the server is still reporting progress is only
    // provisional; wait for the publish that follows the final progress end.
    if (doc.sawProgress) {
      return this.activeProgress.size === 0 && doc.progressEndSeq > 0 && publishSeq > doc.progressEndSeq
    }
    // Servers without progress get a barrier + same-text didChange revalidation.
    if (doc.revalidated) return publishSeq > doc.revalidatedSeq
    if (this.cold) {
      // An empty publish on a cold server without progress may be provisional.
      // Non-empty diagnostics are useful evidence and cannot be a false clean.
      return (doc.provisional?.length ?? 0) > 0
    }
    return true
  }

  private markAuthoritative(key: string, doc: OpenDocument, diagnostics: Diagnostic[]) {
    this.diagnostics.set(key, diagnostics)
    doc.authoritative = true
    doc.provisional = undefined
    this.cold = false
    this.flushWaiters(key, diagnostics)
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

  async open(file: string, languageId: string): Promise<{ uri: string; key: string; text: string; doc: OpenDocument }> {
    const uri = pathToUri(file)
    const key = uriKey(uri)
    const text = readFileSync(file, "utf8")
    const current = this.opened.get(key)

    if (!current) {
      const doc: OpenDocument = {
        uri,
        version: 1,
        text,
        languageId,
        authoritative: false,
        sawProgress: this.activeProgress.size > 0,
        progressEndSeq: 0,
        publishSeq: 0,
        revalidated: false,
        revalidatedSeq: 0,
        gateStarted: false,
        gateVersion: 1,
      }
      this.opened.set(key, doc)
      this.diagnostics.delete(key)
      this.notify("textDocument/didOpen", {
        textDocument: { uri, languageId, version: 1, text },
      })
      return { uri, key, text, doc }
    }

    if (current.text !== text) {
      current.version += 1
      current.text = text
      current.languageId = languageId
      current.authoritative = false
      current.provisional = undefined
      current.sawProgress = this.activeProgress.size > 0
      current.progressEndSeq = 0
      current.publishSeq = 0
      current.revalidated = false
      current.revalidatedSeq = 0
      current.gateStarted = false
      current.gateVersion = current.version
      this.diagnostics.delete(key)
      this.notify("textDocument/didChange", {
        textDocument: { uri, version: current.version },
        contentChanges: [{ text }],
      })
    }

    return { uri, key, text, doc: current }
  }

  private flushWaiters(key: string, diagnostics: Diagnostic[]) {
    const waiters = this.waiters.get(key)
    if (!waiters?.length) return
    for (const waiter of waiters) waiter.ok(diagnostics)
  }

  private failWaiters(error: Error) {
    const all = [...this.waiters.values()].flat()
    this.waiters.clear()
    for (const waiter of all) waiter.fail(error)
  }

  private waitForDiagnostics(key: string, timeoutMs: number): Promise<Diagnostic[]> {
    return new Promise((resolve, reject) => {
      let settled = false
      let latest: Diagnostic[] | undefined
      let settleTimer: ReturnType<typeof setTimeout> | undefined
      let deadline: ReturnType<typeof setTimeout> | undefined

      const remove = () => {
        const list = this.waiters.get(key) ?? []
        const remaining = list.filter((waiter) => waiter !== entry)
        if (remaining.length) this.waiters.set(key, remaining)
        else this.waiters.delete(key)
      }

      const fail = (error: Error) => {
        if (settled) return
        settled = true
        if (deadline) clearTimeout(deadline)
        if (settleTimer) clearTimeout(settleTimer)
        remove()
        reject(error)
      }

      const finish = () => {
        if (settled) return
        settled = true
        if (deadline) clearTimeout(deadline)
        if (settleTimer) clearTimeout(settleTimer)
        remove()
        resolve(latest ?? this.diagnostics.get(key) ?? [])
      }

      const entry: Waiter = {
        ok: (diagnostics) => {
          if (settled) return
          latest = diagnostics
          if (settleTimer) clearTimeout(settleTimer)
          settleTimer = setTimeout(finish, this.options.settleMs)
        },
        fail,
      }

      deadline = setTimeout(() => fail(new LspNotReadyError(this.id, Math.max(0, timeoutMs))), Math.max(0, timeoutMs))
      const list = this.waiters.get(key) ?? []
      list.push(entry)
      this.waiters.set(key, list)
    })
  }

  private scheduleColdGate(doc: OpenDocument) {
    if (doc.gateStarted || doc.authoritative || doc.sawProgress || doc.revalidated) return
    doc.gateStarted = true
    const version = doc.version
    doc.gateVersion = version
    // Give servers that emit progress a brief window to announce it before
    // falling back to the barrier + revalidation path.
    setTimeout(() => {
      void this.runColdGate(doc, version)
    }, 250)
  }

  private async runColdGate(doc: OpenDocument, version: number) {
    if (this.disposed || !this.cold || doc.authoritative || doc.sawProgress || doc.revalidated || doc.version !== version) {
      return
    }

    // Force the server through a request that requires the document/project
    // to be loaded, then request a fresh publication for the current version.
    if (this.capabilities?.documentSymbolProvider) {
      try {
        await this.request("textDocument/documentSymbol", { textDocument: { uri: doc.uri } }, Math.min(this.coldBudget(), 10_000))
      } catch {
        // Method may be unsupported or time out; still force re-analysis below.
      }
    }

    if (this.disposed || !this.cold || doc.authoritative || doc.sawProgress || doc.revalidated || doc.version !== version) {
      return
    }

    doc.version += 1
    doc.revalidatedSeq = ++this.eventSeq
    doc.revalidated = true
    try {
      this.notify("textDocument/didChange", {
        textDocument: { uri: doc.uri, version: doc.version },
        contentChanges: [{ text: doc.text }],
      })
    } catch {
      // The exit handler fails pending waiters if the process is gone.
    }
  }

  async diagnosticsFor(file: string, languageId: string, timeout = this.options.timeout): Promise<Diagnostic[]> {
    if (this.disposed) throw new Error(`LSP server ${this.id} is disposed`)

    const { uri, key, doc } = await this.open(file, languageId)
    // Cold requests use the cold budget; warm requests keep the configured
    // per-request timeout. A timeout must reject (never resolve as an empty,
    // "clean" diagnostics list).
    const budget = this.cold ? this.coldBudget() : timeout
    const deadline = Date.now() + budget
    const remaining = () => Math.max(0, deadline - Date.now())

    const pull = this.capabilities?.diagnosticProvider
    if (pull) {
      try {
        const result = await this.request("textDocument/diagnostic", { textDocument: { uri } }, remaining())
        if (result?.kind === "full" && Array.isArray(result.items)) {
          this.markAuthoritative(key, doc, result.items)
          return result.items
        }
        if (result?.kind === "unchanged") {
          const cached = this.diagnostics.get(key)
          if (cached) {
            doc.authoritative = true
            this.cold = false
            return cached
          }
        }
      } catch (error) {
        if (remaining() <= 0 || this.disposed) {
          throw new LspNotReadyError(this.id, budget, String((error as Error)?.message ?? error))
        }
        // Method unsupported or transient: fall through to push diagnostics.
      }
    }

    if (doc.authoritative && this.diagnostics.has(key)) return this.diagnostics.get(key) ?? []

    if (this.cold && !doc.sawProgress && !doc.revalidated && !doc.authoritative) {
      this.scheduleColdGate(doc)
    }

    return await this.waitForDiagnostics(key, remaining())
  }

  async hover(file: string, languageId: string, line: number, character: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/hover", { textDocument: { uri }, position: { line, character } }, this.requestBudget())
  }

  async definition(file: string, languageId: string, line: number, character: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/definition", { textDocument: { uri }, position: { line, character } }, this.requestBudget())
  }

  async references(file: string, languageId: string, line: number, character: number, includeDeclaration = true) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/references", {
      textDocument: { uri },
      position: { line, character },
      context: { includeDeclaration },
    }, this.requestBudget())
  }

  async documentSymbols(file: string, languageId: string) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/documentSymbol", { textDocument: { uri } }, this.requestBudget())
  }

  async workspaceSymbols(query: string) {
    return this.request("workspace/symbol", { query }, this.requestBudget())
  }

  async rename(file: string, languageId: string, line: number, character: number, newName: string) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/rename", {
      textDocument: { uri },
      position: { line, character },
      newName,
    }, this.requestBudget())
  }

  async codeActions(file: string, languageId: string, line: number, character: number, endLine: number, endCharacter: number) {
    const { uri } = await this.open(file, languageId)
    return this.request("textDocument/codeAction", {
      textDocument: { uri },
      range: { start: { line, character }, end: { line: endLine, character: endCharacter } },
      context: { diagnostics: this.diagnostics.get(uriKey(uri)) ?? [] },
    }, this.requestBudget())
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
    this.failAll(new Error(`LSP server ${this.id} disposed`))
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
    this.failWaiters(error)
  }
}

export function severityName(severity: number | undefined): string {
  return SEVERITY_NAMES[severity ?? 0] || "diagnostic"
}
