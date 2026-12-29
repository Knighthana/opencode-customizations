import { existsSync, readFileSync } from "node:fs"
import { homedir, platform } from "node:os"
import { dirname, join, resolve } from "node:path"
import { BUILTIN_SERVERS } from "./servers"
import type { LspServerConfig, PluginOptions, ResolvedConfig, ResolvedServer } from "./types"

type RawConfig = Record<string, unknown>

function stripJsonc(text: string): string {
  let out = ""
  let inString = false
  let escaped = false
  let lineComment = false
  let blockComment = false

  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    const next = text[i + 1]

    if (lineComment) {
      if (c === "\n") {
        lineComment = false
        out += c
      }
      continue
    }

    if (blockComment) {
      if (c === "*" && next === "/") {
        blockComment = false
        i++
      }
      continue
    }

    if (inString) {
      out += c
      if (escaped) escaped = false
      else if (c === "\\") escaped = true
      else if (c === '"') inString = false
      continue
    }

    if (c === '"') {
      inString = true
      out += c
      continue
    }

    if (c === "/" && next === "/") {
      lineComment = true
      i++
      continue
    }

    if (c === "/" && next === "*") {
      blockComment = true
      i++
      continue
    }

    if (c === ",") {
      let j = i + 1
      while (j < text.length && /\s/.test(text[j])) j++
      if (text[j] === "}" || text[j] === "]") continue
    }

    out += c
  }

  return out
}

function readJsonc(path: string): RawConfig | undefined {
  if (!existsSync(path)) return undefined
  try {
    const parsed = JSON.parse(stripJsonc(readFileSync(path, "utf8")))
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? (parsed as RawConfig) : undefined
  } catch {
    return undefined
  }
}

function globalConfigPaths(): string[] {
  const home = homedir()
  const paths: string[] = []

  paths.push(
    join(home, ".config", "opencode", "opencode.json"),
    join(home, ".config", "opencode", "opencode.jsonc"),
  )

  // System/managed config has the highest precedence in OpenCode, so read it last.
  if (platform() === "win32") {
    const programData = process.env.ProgramData || "C:\\ProgramData"
    paths.push(join(programData, "opencode", "opencode.json"), join(programData, "opencode", "opencode.jsonc"))
  } else {
    paths.push("/etc/opencode/opencode.json", "/etc/opencode/opencode.jsonc")
  }

  return [...new Set(paths)]
}

function projectConfigPaths(directory: string): string[] {
  const paths: string[] = []

  // Walk from the filesystem root down to the location so closer files win.
  const chain: string[] = []
  let current = resolve(directory)
  while (true) {
    chain.unshift(current)
    const parent = dirname(current)
    if (parent === current) break
    current = parent
  }

  for (const dir of chain) {
    paths.push(
      join(dir, "opencode.json"),
      join(dir, "opencode.jsonc"),
      join(dir, ".opencode", "opencode.json"),
      join(dir, ".opencode", "opencode.jsonc"),
    )
  }

  return [...new Set(paths)]
}

function isEmptyObject(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value)
}

/**
 * Reads the effective `lsp` key without depending on V2 internals. V2 still
 * accepts and preserves this key, it simply does not act on it.
 */
function readLspFromConfig(paths: string[]): {
  enabled: boolean | undefined
  servers: Map<string, LspServerConfig>
  disabled: Set<string>
} {
  const servers = new Map<string, LspServerConfig>()
  const disabled = new Set<string>()
  let enabled: boolean | undefined

  for (const path of paths) {
    const doc = readJsonc(path)
    if (!doc || !("lsp" in doc)) continue
    const lsp = doc.lsp

    if (lsp === false) {
      enabled = false
      servers.clear()
      disabled.clear()
      continue
    }

    if (lsp === true) {
      enabled = true
      continue
    }

    if (!isEmptyObject(lsp)) continue
    enabled = enabled === false ? false : true

    for (const [id, value] of Object.entries(lsp)) {
      if (!isEmptyObject(value)) continue
      const entry = value as LspServerConfig
      if (entry.disabled === true) {
        servers.delete(id)
        disabled.add(id)
        continue
      }
      servers.set(id, { ...entry })
      disabled.delete(id)
    }
  }

  return { enabled, servers, disabled }
}

function mergeServers(
  target: Map<string, ResolvedServer>,
  input: Record<string, LspServerConfig> | undefined,
  builtin: boolean,
) {
  if (!input) return
  for (const [id, value] of Object.entries(input)) {
    if (!value || typeof value !== "object") continue
    if (value.disabled === true) {
      target.delete(id)
      continue
    }

    const existing = target.get(id)
    if (existing) {
      target.set(id, {
        id,
        builtin: existing.builtin,
        config: {
          ...existing.config,
          ...value,
          extensions: value.extensions?.length ? value.extensions : existing.config.extensions,
          initialization: value.initialization ?? existing.config.initialization,
          env: { ...existing.config.env, ...value.env },
          rootMarkers: value.rootMarkers ?? existing.config.rootMarkers,
          candidates: existing.config.candidates,
          installHint: existing.config.installHint,
        },
      })
      continue
    }

    target.set(id, { id, config: { ...value }, builtin })
  }
}

function applyOverrides(target: Map<string, ResolvedServer>, overrides: Record<string, LspServerConfig> | undefined) {
  if (!overrides) return
  for (const [id, value] of Object.entries(overrides)) {
    if (!value || typeof value !== "object") continue
    if (value.disabled === true) {
      target.delete(id)
      continue
    }
    const existing = target.get(id)
    if (existing) {
      const merged: LspServerConfig = {
        ...existing.config,
        ...value,
        extensions: value.extensions?.length ? value.extensions : existing.config.extensions,
        initialization: value.initialization ?? existing.config.initialization,
        env: { ...existing.config.env, ...value.env },
        rootMarkers: value.rootMarkers ?? existing.config.rootMarkers,
        candidates: existing.config.candidates,
        installHint: existing.config.installHint,
      }
      target.set(id, { id, config: merged, builtin: existing.builtin })
    } else {
      target.set(id, { id, config: { ...value }, builtin: false })
    }
  }
}

export function resolveConfig(directory: string, options: PluginOptions = {}): ResolvedConfig {
  const globalConfig = readLspFromConfig(globalConfigPaths())
  const projectConfig = readLspFromConfig(projectConfigPaths(directory))
  const allowProjectConfig = options.allowProjectConfig === true

  // LSP starts arbitrary executables, so it is off unless the user explicitly
  // opts in. Project config alone must never enable it: a cloned repository
  // could otherwise point a server command at malicious code.
  let enabled = false
  if (options.enabled === true) enabled = true
  if (globalConfig.enabled === true) enabled = true
  if (globalConfig.enabled === false) enabled = false
  if (options.enabled === false) enabled = false
  if (projectConfig.enabled === false) enabled = false
  if (!enabled && allowProjectConfig && projectConfig.enabled === true) enabled = true

  const servers = new Map<string, ResolvedServer>()

  if (enabled) {
    for (const [id, config] of Object.entries(BUILTIN_SERVERS)) {
      servers.set(id, { id, config, builtin: true })
    }
  }

  mergeServers(servers, Object.fromEntries(globalConfig.servers), false)

  if (allowProjectConfig) {
    mergeServers(servers, Object.fromEntries(projectConfig.servers), false)
  }

  for (const id of globalConfig.disabled) {
    servers.delete(id)
  }

  // A project may always remove a server; it just cannot add one unless
  // allowProjectConfig is explicitly enabled.
  for (const id of projectConfig.disabled) {
    servers.delete(id)
  }

  applyOverrides(servers, options.servers)

  for (const id of options.disabled ?? []) {
    servers.delete(id)
  }

  const startTimeout = Number.isFinite(options.startTimeout) ? Math.max(1000, options.startTimeout!) : 60000

  return {
    enabled,
    diagnostics: options.diagnostics !== false,
    autoInstall: options.autoInstall !== false,
    allowProjectConfig,
    settleMs: Number.isFinite(options.settleMs) ? Math.max(0, options.settleMs!) : 400,
    timeout: Number.isFinite(options.timeout) ? Math.max(1000, options.timeout!) : 8000,
    startTimeout,
    coldTimeout: Number.isFinite(options.coldTimeout) ? Math.max(1000, options.coldTimeout!) : startTimeout,
    servers,
  }
}
