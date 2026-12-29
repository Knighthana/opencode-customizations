/**
 * Shared types for the OpenCode V2 LSP plugin.
 *
 * These shapes intentionally mirror the V1 `lsp` config so an existing
 * opencode.json(c) can be reused without rewriting it.
 */

export type LspServerConfig = {
  /** Command used to start the server. First element is resolved through PATH and node_modules/.bin. */
  command?: string[]
  /** File extensions handled by this server, including the leading dot. */
  extensions: string[]
  /** Optional extension -> LSP languageId mapping. */
  languageIds?: Record<string, string>
  /** Files that mark the workspace root for this server. */
  rootMarkers?: string[]
  /** Extra environment variables. */
  env?: Record<string, string>
  /** Value sent as initializationOptions. */
  initialization?: Record<string, unknown>
  /** Set to true to remove a built-in server. */
  disabled?: boolean
  /** Ordered command candidates used by built-in servers. */
  candidates?: string[][]
  /** Human-readable install hint shown when no command can be resolved. */
  installHint?: string
}

export type PluginOptions = {
  /** false disables every server, even if the config says lsp: true. */
  enabled?: boolean
  /** Inject diagnostics into edit/write/patch results. Default true. */
  diagnostics?: boolean
  /** Allow npx/bunx fallbacks for servers shipped on npm. Default true. */
  autoInstall?: boolean
  /** Milliseconds to wait after a publishDiagnostics notification. Default 400. */
  settleMs?: number
  /** Default request timeout in milliseconds. Default 8000. */
  timeout?: number
  /** Timeout for initialize, including first-time downloads. Default 60000. */
  startTimeout?: number
  /** Timeout for the first authoritative diagnostics on a cold server. Defaults to startTimeout. */
  coldTimeout?: number
  /** Per-server overrides, merged over the config file and built-ins. */
  servers?: Record<string, LspServerConfig>
  /** Server ids to disable. */
  disabled?: string[]
  /** Allow project-level `lsp` config to add/override server commands. Default false. */
  allowProjectConfig?: boolean
  /** Development-only self test. Writes a JSON report under the temp directory. */
  selfTest?: boolean
  /** Write LSP stderr and initialize payloads to a temp debug log. */
  debug?: boolean
  /** Use the bundled Bun to install typescript@5 when no tsserver.js exists. Default true. */
  bootstrapTypeScript?: boolean
}

export type ResolvedServer = {
  id: string
  config: LspServerConfig
  builtin: boolean
}

export type ResolvedConfig = {
  enabled: boolean
  diagnostics: boolean
  autoInstall: boolean
  allowProjectConfig: boolean
  settleMs: number
  timeout: number
  startTimeout: number
  coldTimeout: number
  servers: Map<string, ResolvedServer>
}

export type Position = {
  line: number
  character: number
}

export type Range = {
  start: Position
  end: Position
}

export type Diagnostic = {
  range: Range
  severity?: number
  code?: string | number
  source?: string
  message: string
  relatedInformation?: Array<{ location?: { uri: string; range: Range }; message: string }>
}

export type Location = {
  uri: string
  range: Range
}

export type LocationLink = {
  targetUri: string
  targetRange: Range
  targetSelectionRange?: Range
  originSelectionRange?: Range
}

export type Hover = {
  contents: unknown
  range?: Range
}

export type DocumentSymbol = {
  name: string
  detail?: string
  kind: number
  range: Range
  selectionRange: Range
  children?: DocumentSymbol[]
}

export type SymbolInformation = {
  name: string
  kind: number
  location: Location
  containerName?: string
}

export type WorkspaceEdit = {
  changes?: Record<string, Array<{ range: Range; newText: string }>>
  documentChanges?: Array<unknown>
}
