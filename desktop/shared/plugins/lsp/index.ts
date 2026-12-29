import { Plugin } from "@opencode/plugin"
import { spawn } from "node:child_process"
import { appendFileSync, existsSync, readdirSync, statSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { extname, join, relative, resolve, sep } from "node:path"
import { fileURLToPath } from "node:url"
import { LspClient } from "./lib/client"
import { resolveConfig } from "./lib/config"
import {
  formatCodeActions,
  formatDiagnostics,
  formatDocumentSymbols,
  formatHover,
  formatLocations,
  formatServerList,
  formatWorkspaceEdit,
} from "./lib/format"
import { findRoot, findRootMarker, findServerFor, findTypeScriptTsserver, languageIdFor, resolveExecutable, resolveServerCommand } from "./lib/servers"
import type { Diagnostic, PluginOptions, ResolvedServer } from "./lib/types"

type ToolResult = { content: Array<{ type: "text"; text: string }>; metadata?: Record<string, unknown> }
let instanceGeneration = 0

type Instance = { client: LspClient; command: string[]; server: ResolvedServer; root: string; generation: number }

type Ctx = any

const SEVERITY: Record<string, number | undefined> = {
  error: 1,
  warning: 2,
  information: 3,
  info: 3,
  hint: 4,
}

const IGNORED_DIRECTORIES = new Set([
  ".git",
  ".hg",
  ".svn",
  "node_modules",
  "dist",
  "build",
  "out",
  "target",
  "vendor",
  ".venv",
  "venv",
  "__pycache__",
  ".next",
  ".nuxt",
  ".cache",
])

function text(value: string, metadata?: Record<string, unknown>): ToolResult {
  return { content: [{ type: "text", text: value }], ...(metadata ? { metadata } : {}) }
}

function resolveFile(workspace: string, file: string): string {
  if (!file || typeof file !== "string") throw new Error("`file` is required")
  const path = resolve(workspace, file)
  if (!existsSync(path)) throw new Error(`File not found: ${path}`)
  if (!statSync(path).isFile()) throw new Error(`Not a file: ${path}`)
  return path
}

function position(input: any): { line: number; character: number } {
  const line = Number(input?.line)
  const character = Number(input?.character ?? 1)
  if (!Number.isInteger(line) || line < 1) throw new Error("`line` must be a 1-based integer")
  if (!Number.isInteger(character) || character < 1) throw new Error("`character` must be a 1-based integer")
  return { line: line - 1, character: character - 1 }
}

function filterSeverity(diagnostics: Diagnostic[], severity: string | undefined): Diagnostic[] {
  const max = severity ? SEVERITY[severity] : undefined
  if (!max) return diagnostics
  return diagnostics.filter((diagnostic) => (diagnostic.severity ?? 99) <= max)
}

function extractFiles(tool: string, input: any): string[] {
  const files: string[] = []
  for (const key of ["path", "filePath", "file_path", "file"]) {
    if (typeof input?.[key] === "string") files.push(input[key])
  }

  if (tool === "patch") {
    const patch = typeof input?.patch === "string" ? input.patch : typeof input?.patchText === "string" ? input.patchText : ""
    for (const line of patch.split(/\r?\n/)) {
      const match = /^\*\*\* (?:Add|Update|Delete) File:\s*(.+?)\s*$/.exec(line)
      if (match?.[1]) files.push(match[1])
    }
  }

  return [...new Set(files)]
}

function appendDiagnostics(result: any, block: string) {
  if (!result || typeof result !== "object") return
  if (typeof result.content === "string") {
    if (result.content.includes("<lsp-diagnostics>")) return
    result.content += `\n\n${block}`
    return
  }
  if (Array.isArray(result.content)) {
    if (result.content.some((item: any) => typeof item?.text === "string" && item.text.includes("<lsp-diagnostics>"))) return
    result.content.push({ type: "text", text: block })
    return
  }
  result.content = [{ type: "text", text: block }]
}

function walkFiles(directory: string, extensions: Set<string>, maxFiles: number): string[] {
  const files: string[] = []
  const stack = [directory]

  while (stack.length && files.length < maxFiles) {
    const current = stack.pop()!
    let entries: Array<{ name: string; isDirectory: () => boolean; isFile: () => boolean }> = []
    try {
      entries = readdirSync(current, { withFileTypes: true })
    } catch {
      continue
    }

    for (const entry of entries) {
      if (files.length >= maxFiles) break
      const full = join(current, entry.name)
      if (entry.isDirectory()) {
        if (!IGNORED_DIRECTORIES.has(entry.name) && !entry.name.startsWith(".git")) stack.push(full)
        continue
      }
      if (!entry.isFile()) continue
      if (extensions.has(extname(entry.name).toLowerCase())) files.push(full)
    }
  }

  return files
}

function serverCommandDisplay(server: ResolvedServer, root: string): string | undefined {
  try {
    if (server.config.command?.length) return server.config.command.join(" ")
    const candidates = server.config.candidates ?? []
    if (!candidates.length) return undefined
    return candidates[0].join(" ")
  } catch {
    return undefined
  }
}

let typeScriptBootstrap: Promise<string | undefined> | undefined

/**
 * Install typescript@5 into the bundled Bun's global directory when the user
 * has no TypeScript anywhere. typescript-language-server needs lib/tsserver.js,
 * and TypeScript 7 no longer ships it.
 */
function installTypeScript(workspace: string): Promise<string | undefined> {
  if (!(process.versions as Record<string, string | undefined>).bun || !process.execPath) {
    return Promise.resolve(undefined)
  }

  return new Promise((resolve) => {
    let done = false
    const finish = (value: string | undefined) => {
      if (done) return
      done = true
      clearTimeout(timer)
      resolve(value)
    }

    const child = spawn(process.execPath, ["add", "-g", "typescript@5"], {
      cwd: workspace,
      env: { ...process.env, BUN_BE_BUN: "1" },
      stdio: "ignore",
      windowsHide: true,
    })

    const timer = setTimeout(() => {
      try {
        child.kill()
      } catch {
        // Ignore.
      }
      finish(undefined)
    }, 120_000)

    child.on("error", () => finish(undefined))
    child.on("exit", () => finish(findTypeScriptTsserver(workspace)))
  })
}

async function runSelfTest(options: PluginOptions, workspace: string) {
  const reportPath = join(tmpdir(), "opencode-lsp-selftest.json")
  const report: Record<string, unknown> = { startedAt: new Date().toISOString() }

  try {
    const script = fileURLToPath(new URL("./tests/fake-lsp.ps1", import.meta.url))
    if (!existsSync(script)) throw new Error(`fake LSP script not found: ${script}`)

    const pwsh = resolveExecutable("pwsh", workspace) ?? resolveExecutable("powershell", workspace)
    if (!pwsh) throw new Error("pwsh/powershell not found for self test")

    const root = tmpdir()
    const file = join(root, "opencode-lsp-selftest.txt")
    writeFileSync(file, "hello from opencode lsp selftest\n")

    const client = new LspClient("selftest", root, [pwsh, "-NoProfile", "-File", script], {
      timeout: 8000,
      settleMs: 100,
      debug: true,
    })

    await client.start()
    report.capabilities = client.capabilities
    report.diagnostics = await client.diagnosticsFor(file, "plaintext")
    report.hover = await client.hover(file, "plaintext", 0, 0)
    report.definition = await client.definition(file, "plaintext", 0, 0)
    report.references = await client.references(file, "plaintext", 0, 0, true)
    report.symbols = await client.documentSymbols(file, "plaintext")
    await client.dispose()
    report.ok = true
  } catch (error) {
    report.ok = false
    report.error = String((error && (error as any).stack) || error)
  }

  report.finishedAt = new Date().toISOString()
  try {
    writeFileSync(reportPath, JSON.stringify(report, null, 2))
  } catch {
    // Ignore report write failures.
  }
}

export default Plugin.define({
  id: "opencode-lsp",
  async setup(ctx: Ctx) {
    const workspace = resolve(ctx.location?.directory ?? process.cwd())
    const options = (ctx.options ?? {}) as PluginOptions
    const config = resolveConfig(workspace, options)

    if (options.selfTest === true) {
      void runSelfTest(options, workspace)
    }

    const instances = new Map<string, Instance>()
    const starting = new Map<string, Promise<Instance>>()

    const instanceFor = async (file: string): Promise<Instance> => {
      if (!config.enabled) throw new Error("LSP is disabled (`lsp: false` or plugin option `enabled: false`).")

      const server = findServerFor(file, config.servers)
      if (!server) {
        throw new Error(
          `No LSP server configured for ${extname(file) || "this file"}. Configure one under the top-level "lsp" key or plugin options.servers.`,
        )
      }

      const root = findRoot(file, server, workspace)
      const key = `${server.id}@${root}`
      const existing = instances.get(key)
      if (existing) return existing

      const pending = starting.get(key)
      if (pending) return pending

      const promise = (async () => {
        const resolved = resolveServerCommand(server, root, config.autoInstall)

        // typescript-language-server needs a TypeScript 5.x tsserver.js. Find
        // one automatically when the user did not specify it.
        const initialization: Record<string, any> = { ...(server.config.initialization ?? {}) }
        if (server.id === "typescript" && !initialization.tsserver?.path) {
          let tsserver = findTypeScriptTsserver(root)
          if (!tsserver && config.autoInstall && options.bootstrapTypeScript !== false) {
            typeScriptBootstrap ??= installTypeScript(root)
            tsserver = await typeScriptBootstrap
            if (!tsserver) typeScriptBootstrap = undefined
          }
          if (tsserver) initialization.tsserver = { ...(initialization.tsserver ?? {}), path: tsserver }
        }

        const client = new LspClient(server.id, root, resolved.command, {
          timeout: config.timeout,
          startTimeout: config.startTimeout,
          coldTimeout: config.coldTimeout,
          settleMs: config.settleMs,
          initialization,
          env: { ...server.config.env, ...resolved.env },
          debug: options.debug === true,
        })
        const instance = { client, command: resolved.command, server, root, generation: ++instanceGeneration }
        client.onExit = () => {
          if (instances.get(key) === instance) instances.delete(key)
        }
        await client.start()
        instances.set(key, instance)
        starting.delete(key)
        return instance
      })()

      starting.set(key, promise)
      try {
        return await promise
      } catch (error) {
        starting.delete(key)
        throw error
      }
    }

    const diagnose = async (
      instance: Instance,
      file: string,
      severity?: string,
      limit = 50,
      timeout = config.timeout,
    ): Promise<{ text: string; count: number }> => {
      const languageId = languageIdFor(instance.server, file)
      const diagnostics = filterSeverity(await instance.client.diagnosticsFor(file, languageId, timeout), severity)
      return { text: formatDiagnostics(diagnostics, instance.root, file, limit), count: diagnostics.length }
    }

    const diagnosticsFor = async (
      file: string,
      severity?: string,
      limit = 50,
      timeout = config.timeout,
    ): Promise<{ text: string; count: number }> => {
      return diagnose(await instanceFor(file), file, severity, limit, timeout)
    }

    const describeServers = () =>
      [...config.servers.values()].map((server) => {
        let available = false
        let command: string | undefined
        let error: string | undefined
        try {
          const root = findRoot(join(workspace, "opencode-placeholder"), server, workspace)

          if (server.config.command?.length) {
            available = !!resolveExecutable(server.config.command[0], root)
            command = server.config.command.join(" ")
            if (!available) error = `Command not found: ${server.config.command[0]}`
          } else {
            const resolved = resolveServerCommand(server, root, config.autoInstall)
            available = true
            command = resolved.command.join(" ")
          }
        } catch (e) {
          command = serverCommandDisplay(server, workspace)
          error = String((e as Error)?.message ?? e)
        }
        return {
          id: server.id,
          extensions: server.config.extensions,
          command,
          available,
          running: [...instances.values()].some((instance) => instance.server.id === server.id),
          error,
          builtin: server.builtin,
        }
      })

    const registration = await ctx.tool.transform((editor: any) => {
      editor.namespace({
        name: "lsp",
        description:
          "Language Server Protocol tools. Use these for type-aware diagnostics, hover, definitions, references, symbols, and rename previews. They only work when an LSP server is installed for the file's language.",
      })

      const add = (name: string, description: string, input: unknown, execute: (value: any, context: any) => Promise<ToolResult>) => {
        editor.add({
          name,
          description,
          input,
          options: { namespace: "lsp", codemode: true },
          execute,
        })
      }

      add(
        "servers",
        "List configured LSP servers, whether their command can be found, and whether one is running.",
        { type: "object", properties: {}, additionalProperties: false },
        async () => {
          if (!config.enabled) {
            return text(
              [
                "LSP is disabled.",
                "",
                "LSP servers are arbitrary executables and can run code, so the plugin stays off until you opt in.",
                "Enable it globally with `\"lsp\": true` in `~/.config/opencode/opencode.json`, or with plugin option `\"enabled\": true`.",
                "Project-level `lsp` config cannot enable LSP unless plugin option `\"allowProjectConfig\": true` is set.",
              ].join("\n"),
            )
          }
          return text(formatServerList(describeServers()))
        },
      )

      add(
        "config",
        "Show the resolved LSP configuration for this project. Useful when a server is missing or starts with the wrong options.",
        { type: "object", properties: {}, additionalProperties: false },
        async () =>
          text(
            JSON.stringify(
              {
                enabled: config.enabled,
                diagnostics: config.diagnostics,
                autoInstall: config.autoInstall,
                allowProjectConfig: config.allowProjectConfig,
                bootstrapTypeScript: options.bootstrapTypeScript !== false,
                timeout: config.timeout,
                startTimeout: config.startTimeout,
                coldTimeout: config.coldTimeout,
                settleMs: config.settleMs,
                servers: Object.fromEntries(
                  [...config.servers.entries()].map(([id, server]) => [
                    id,
                    {
                      builtin: server.builtin,
                      ...server.config,
                      env: server.config.env
                        ? Object.fromEntries(Object.keys(server.config.env).map((key) => [key, "***"]))
                        : undefined,
                    },
                  ]),
                ),
              },
              null,
              2,
            ),
          ),
      )

      if (!config.enabled) return

      add(
        "diagnostics",
        "Get language-server diagnostics for one file. Use this after edits when a project has an LSP server installed.",
        {
          type: "object",
          properties: {
            file: { type: "string", description: "Path relative to the project or absolute." },
            severity: { type: "string", enum: ["error", "warning", "information", "info", "hint", "all"] },
            limit: { type: "integer", minimum: 1, maximum: 200 },
          },
          required: ["file"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const result = await diagnosticsFor(file, input.severity === "all" ? undefined : input.severity, input.limit ?? 50)
          return text(result.text, { count: result.count })
        },
      )

      add(
        "workspace_diagnostics",
        "Scan files in a directory and return language-server diagnostics. Limited by maxFiles; prefer per-file diagnostics for large projects.",
        {
          type: "object",
          properties: {
            directory: { type: "string", description: "Directory relative to the project. Defaults to the project root." },
            maxFiles: { type: "integer", minimum: 1, maximum: 100 },
            severity: { type: "string", enum: ["error", "warning", "information", "info", "hint", "all"] },
          },
          additionalProperties: false,
        },
        async (input) => {
          const directory = resolve(workspace, input.directory ?? ".")
          if (!existsSync(directory) || !statSync(directory).isDirectory()) throw new Error(`Directory not found: ${directory}`)
          const extensions = new Set<string>()
          for (const server of config.servers.values()) {
            try {
              resolveServerCommand(server, workspace, config.autoInstall)
            } catch {
              // Skip extensions whose server cannot be started; don't report one
              // skipped line per file.
              continue
            }
            for (const extension of server.config.extensions) {
              extensions.add(extension.startsWith(".") ? extension.toLowerCase() : `.${extension.toLowerCase()}`)
            }
          }
          const files = walkFiles(directory, extensions, input.maxFiles ?? 20)
          const lines: string[] = []
          let total = 0
          for (const file of files) {
            try {
              const result = await diagnosticsFor(file, input.severity === "all" ? undefined : input.severity, 20)
              if (result.count > 0) {
                total += result.count
                const display = relative(workspace, file).split(sep).join("/")
                lines.push(`${display}\n${result.text}`)
              }
            } catch (error) {
              const display = relative(workspace, file).split(sep).join("/")
              lines.push(`${display}\n  (skipped: ${String((error as Error)?.message ?? error)})`)
            }
          }
          return text(lines.length ? lines.join("\n\n") : "No diagnostics.", { count: total, scanned: files.length })
        },
      )

      add(
        "hover",
        "Get type/documentation hover text at a 1-based line and character position.",
        {
          type: "object",
          properties: {
            file: { type: "string" },
            line: { type: "integer", minimum: 1 },
            character: { type: "integer", minimum: 1 },
          },
          required: ["file", "line", "character"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const pos = position(input)
          const instance = await instanceFor(file)
          const result = await instance.client.hover(file, languageIdFor(instance.server, file), pos.line, pos.character)
          return text(formatHover(result))
        },
      )

      add(
        "definition",
        "Find the definition of the symbol at a 1-based line and character position.",
        {
          type: "object",
          properties: {
            file: { type: "string" },
            line: { type: "integer", minimum: 1 },
            character: { type: "integer", minimum: 1 },
          },
          required: ["file", "line", "character"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const pos = position(input)
          const instance = await instanceFor(file)
          const result = await instance.client.definition(file, languageIdFor(instance.server, file), pos.line, pos.character)
          return text(formatLocations(result, instance.root))
        },
      )

      add(
        "references",
        "Find references to the symbol at a 1-based line and character position.",
        {
          type: "object",
          properties: {
            file: { type: "string" },
            line: { type: "integer", minimum: 1 },
            character: { type: "integer", minimum: 1 },
            includeDeclaration: { type: "boolean", description: "Include the declaration itself. Default true." },
          },
          required: ["file", "line", "character"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const pos = position(input)
          const instance = await instanceFor(file)
          const result = await instance.client.references(
            file,
            languageIdFor(instance.server, file),
            pos.line,
            pos.character,
            input.includeDeclaration !== false,
          )
          return text(formatLocations(result, instance.root))
        },
      )

      add(
        "symbols",
        "List document symbols for a file, or workspace symbols for a query.",
        {
          type: "object",
          properties: {
            file: { type: "string", description: "File to list symbols for. Omit when using query." },
            query: { type: "string", description: "Workspace symbol query. Required when file is omitted." },
            limit: { type: "integer", minimum: 1, maximum: 100 },
          },
          additionalProperties: false,
        },
        async (input) => {
          if (input.file) {
            const file = resolveFile(workspace, input.file)
            const instance = await instanceFor(file)
            const result = await instance.client.documentSymbols(file, languageIdFor(instance.server, file))
            return text(formatDocumentSymbols(result, instance.root))
          }
          if (!input.query) throw new Error("Provide `file` or `query`")
          const running = [...instances.values()]
          if (!running.length) throw new Error("No LSP server is running yet. Open or diagnose a file first.")
          const lines: string[] = []
          for (const instance of running) {
            try {
              const result = await instance.client.workspaceSymbols(input.query)
              if (Array.isArray(result) && result.length) lines.push(formatDocumentSymbols(result, instance.root))
            } catch {
              // A server may not support workspace symbols.
            }
          }
          return text(lines.length ? lines.join("\n") : "No symbols.")
        },
      )

      add(
        "rename",
        "Preview a rename. Returns files and edit counts; it does not modify files.",
        {
          type: "object",
          properties: {
            file: { type: "string" },
            line: { type: "integer", minimum: 1 },
            character: { type: "integer", minimum: 1 },
            newName: { type: "string" },
          },
          required: ["file", "line", "character", "newName"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const pos = position(input)
          const instance = await instanceFor(file)
          const result = await instance.client.rename(
            file,
            languageIdFor(instance.server, file),
            pos.line,
            pos.character,
            input.newName,
          )
          return text(formatWorkspaceEdit(result, instance.root))
        },
      )

      add(
        "code_actions",
        "List code actions (quick fixes, refactors) for a range.",
        {
          type: "object",
          properties: {
            file: { type: "string" },
            line: { type: "integer", minimum: 1 },
            character: { type: "integer", minimum: 1 },
            endLine: { type: "integer", minimum: 1 },
            endCharacter: { type: "integer", minimum: 1 },
          },
          required: ["file", "line", "character"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const pos = position(input)
          const endLine = input.endLine ? Number(input.endLine) - 1 : pos.line
          const endCharacter = input.endCharacter ? Number(input.endCharacter) - 1 : pos.character
          const instance = await instanceFor(file)
          const result = await instance.client.codeActions(
            file,
            languageIdFor(instance.server, file),
            pos.line,
            pos.character,
            endLine,
            endCharacter,
          )
          return text(formatCodeActions(result))
        },
      )

      add(
        "restart",
        "Stop the language server for a file so the next request starts it again.",
        {
          type: "object",
          properties: { file: { type: "string" } },
          required: ["file"],
          additionalProperties: false,
        },
        async (input) => {
          const file = resolveFile(workspace, input.file)
          const server = findServerFor(file, config.servers)
          if (!server) throw new Error(`No LSP server configured for ${extname(file)}`)
          const root = findRoot(file, server, workspace)
          const key = `${server.id}@${root}`
          const instance = instances.get(key)
          if (!instance) return text(`No running server for ${server.id}.`)
          instances.delete(key)
          await instance.client.dispose()
          return text(`Stopped ${server.id} for ${root}. The next request will start a fresh server.`)
        },
      )
    })

    let hookRegistration: any

    if (config.enabled && config.diagnostics) {
      try {
        hookRegistration = await ctx.tool.hook("execute.after", async (event: any) => {
          if (options.debug === true) {
            try {
              appendFileSync(
                join(tmpdir(), "opencode-lsp-debug.log"),
                `[hook] ${new Date().toISOString()} status=${event?.status} tool=${event?.tool} input=${JSON.stringify(event?.input)}\n`,
              )
            } catch {
              // Ignore.
            }
          }

          if (event?.status !== "completed") return
          if (!["edit", "write", "patch"].includes(event.tool)) return

          const files = extractFiles(event.tool, event.input)
          if (!files.length) return

          const blocks: string[] = []
          for (const file of files.slice(0, 4)) {
            const path = resolve(workspace, file)
            if (!existsSync(path)) continue
            try {
              const server = findServerFor(path, config.servers)
              if (!server) continue

              const root = findRootMarker(path, server, workspace)
              if (!root) continue

              const key = `${server.id}@${root}`
              let instance = instances.get(key)

              if (!instance) {
                // The client handles cold starts internally: wait for the
                // authoritative result rather than racing a fixed timeout.
                instance = await instanceFor(path)
              }

              const result = await diagnose(instance, path, "warning", 20, config.timeout)
              if (result.count > 0) {
                const display = relative(workspace, path).split(sep).join("/") || path
                blocks.push(`<lsp-diagnostics file="${display}">\n${result.text}\n</lsp-diagnostics>`)
              }
            } catch {
              // Missing servers must never break a successful edit.
            }
          }

          if (blocks.length) appendDiagnostics(event.result, blocks.join("\n\n"))
        })
      } catch (error) {
        console.error("[opencode-lsp] tool hook API unavailable; diagnostics will not be injected automatically", error)
      }
    }

    return async () => {
      await registration?.dispose?.()
      await hookRegistration?.dispose?.()
      await Promise.all([...instances.values()].map((instance) => instance.client.dispose()))
      instances.clear()
    }
  },
})
