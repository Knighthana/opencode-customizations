import type { Diagnostic, DocumentSymbol, Hover, Location, LocationLink, SymbolInformation, WorkspaceEdit } from "./types"
import { displayLocation, displayPath } from "./uri"
import { pathToUri } from "./uri"
import { severityName } from "./client"

const SYMBOL_KINDS = [
  "unknown",
  "file",
  "module",
  "namespace",
  "package",
  "class",
  "method",
  "property",
  "field",
  "constructor",
  "enum",
  "interface",
  "function",
  "variable",
  "constant",
  "string",
  "number",
  "boolean",
  "array",
  "object",
  "key",
  "null",
  "enum member",
  "struct",
  "event",
  "operator",
  "type parameter",
]

export function formatDiagnostic(diagnostic: Diagnostic, root: string, file?: string): string {
  const start = diagnostic.range?.start ?? { line: 0, character: 0 }
  const location = file
    ? displayLocation(pathToUri(file), root, start.line, start.character)
    : `line ${start.line + 1}:${start.character + 1}`
  const severity = severityName(diagnostic.severity)
  const source = diagnostic.source ? ` [${diagnostic.source}${diagnostic.code !== undefined ? `:${diagnostic.code}` : ""}]` : ""
  const message = (diagnostic.message ?? "").replace(/\r?\n/g, " ").trim()
  return `${location} - ${severity}: ${message}${source}`
}

export function formatDiagnostics(diagnostics: Diagnostic[], root: string, file?: string, limit = 50): string {
  if (!diagnostics.length) return "No diagnostics."
  const sorted = [...diagnostics].sort((a, b) => {
    const sa = a.severity ?? 99
    const sb = b.severity ?? 99
    if (sa !== sb) return sa - sb
    return (a.range?.start.line ?? 0) - (b.range?.start.line ?? 0)
  })
  const lines = sorted.slice(0, limit).map((diagnostic) => formatDiagnostic(diagnostic, root, file))
  if (sorted.length > limit) lines.push(`... and ${sorted.length - limit} more diagnostics`)
  return lines.join("\n")
}

function hoverText(contents: unknown): string {
  if (typeof contents === "string") return contents
  if (Array.isArray(contents)) return contents.map(hoverText).filter(Boolean).join("\n\n")
  if (contents && typeof contents === "object") {
    const value = contents as any
    if (typeof value.value === "string") return value.value
    if (typeof value.language === "string" && typeof value.value === "string") {
      return `\`\`\`${value.language}\n${value.value}\n\`\`\``
    }
  }
  return JSON.stringify(contents)
}

export function formatHover(hover: Hover | null | undefined): string {
  if (!hover?.contents) return "No hover information."
  return hoverText(hover.contents).trim() || "No hover information."
}

export function formatLocations(locations: Location | Location[] | LocationLink[] | null | undefined, root: string): string {
  if (!locations) return "No results."
  const list = Array.isArray(locations) ? locations : [locations]
  if (!list.length) return "No results."

  const lines: string[] = []
  for (const item of list) {
    if (!item || typeof item !== "object") continue
    if ("targetUri" in item) {
      const range = item.targetSelectionRange ?? item.targetRange
      lines.push(displayLocation(item.targetUri, root, range.start.line, range.start.character))
    } else if ("uri" in item) {
      lines.push(displayLocation(item.uri, root, item.range.start.line, item.range.start.character))
    }
  }
  return lines.length ? lines.join("\n") : "No results."
}

export function formatDocumentSymbols(symbols: DocumentSymbol[] | SymbolInformation[] | null | undefined, root: string): string {
  if (!symbols?.length) return "No symbols."
  const lines: string[] = []

  const kind = (value: number) => SYMBOL_KINDS[value] ?? `kind ${value}`

  const walk = (symbol: DocumentSymbol, depth: number) => {
    const detail = symbol.detail ? ` — ${symbol.detail}` : ""
    lines.push(`${"  ".repeat(depth)}${symbol.name} (${kind(symbol.kind)})${detail}`)
    for (const child of symbol.children ?? []) walk(child, depth + 1)
  }

  for (const symbol of symbols as any[]) {
    if (symbol && (Array.isArray(symbol.children) || symbol.selectionRange || symbol.range)) {
      walk(symbol as DocumentSymbol, 0)
    } else if (symbol?.location) {
      const info = symbol as SymbolInformation
      lines.push(`${info.name} (${kind(info.kind)}) — ${displayLocation(info.location.uri, root, info.location.range.start.line, info.location.range.start.character)}`)
    }
  }

  return lines.length ? lines.join("\n") : "No symbols."
}

export function formatWorkspaceEdit(edit: WorkspaceEdit | null | undefined, root: string): string {
  if (!edit) return "No rename edits."

  const counts = new Map<string, number>()
  if (edit.changes) {
    for (const [uri, edits] of Object.entries(edit.changes)) counts.set(uri, (counts.get(uri) ?? 0) + edits.length)
  }
  if (Array.isArray(edit.documentChanges)) {
    for (const change of edit.documentChanges as any[]) {
      const uri = change?.textDocument?.uri
      if (uri && Array.isArray(change.edits)) counts.set(uri, (counts.get(uri) ?? 0) + change.edits.length)
    }
  }

  if (!counts.size) return "Rename produced no edits."

  const lines = [`Rename produced edits in ${counts.size} file(s). Not applied.`]
  for (const [uri, count] of counts) {
    lines.push(`- ${displayPath(uri, root)}: ${count} edit(s)`)
  }
  lines.push("Review the change and apply it with the edit/patch tool.")
  return lines.join("\n")
}

export function formatCodeActions(actions: unknown): string {
  if (!Array.isArray(actions) || !actions.length) return "No code actions."
  return actions
    .map((action: any, index: number) => `${index + 1}. ${action.title}${action.kind ? ` (${action.kind})` : ""}`)
    .join("\n")
}

export function formatServerList(entries: Array<{
  id: string
  extensions: string[]
  command?: string
  available: boolean
  running: boolean
  error?: string
  builtin: boolean
}>): string {
  const lines = ["LSP servers:"]
  for (const entry of entries) {
    const status = entry.running ? "running" : entry.available ? "available" : "missing"
    const source = entry.builtin ? "built-in" : "configured"
    const command = entry.command ? ` — ${entry.command}` : ""
    const error = entry.error ? `\n    ${entry.error}` : ""
    lines.push(`- ${entry.id} [${status}, ${source}] ${entry.extensions.join(", ")}${command}${error}`)
  }
  return lines.join("\n")
}
