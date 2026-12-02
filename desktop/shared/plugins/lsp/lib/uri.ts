import { fileURLToPath, pathToFileURL } from "node:url"
import { relative, resolve, sep } from "node:path"

export function pathToUri(path: string): string {
  return pathToFileURL(resolve(path)).toString()
}

export function uriToPath(uri: string): string | undefined {
  if (!uri.startsWith("file://")) return undefined
  try {
    return fileURLToPath(uri)
  } catch {
    return undefined
  }
}

/**
 * Stable cache key for a file URI. Servers normalize drive letters and
 * percent-encoding differently (`D:` vs `d:`, `%3A` vs `:`), so match by path.
 */
export function uriKey(uri: string): string {
  const path = uriToPath(uri)
  if (!path) return uri
  return process.platform === "win32" ? resolve(path).toLowerCase() : resolve(path)
}

export function displayPath(uri: string, root: string): string {
  const path = uriToPath(uri)
  if (!path) return uri
  const rel = relative(root, path)
  if (!rel || rel.startsWith("..")) return path
  return rel.split(sep).join("/")
}

export function displayLocation(uri: string, root: string, line: number, character: number): string {
  return `${displayPath(uri, root)}:${line + 1}:${character + 1}`
}
