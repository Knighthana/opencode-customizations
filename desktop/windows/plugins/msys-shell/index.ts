/**
 * msys-shell — OpenCode server plugin.
 *
 * Forces the agent's shell tool to run through MSYS2 bash with the configured
 * MSYSTEM toolchain on PATH, without relying on the background service's
 * inherited PATH. The installer also sets the global `shell` setting for the
 * built-in terminal and the service's BASH_ENV/MSYSTEM/CHERE_INVOKING/PATH
 * (the built-in terminal is an interactive non-login bash, so PATH must be in
 * the service environment) so the setup keeps working even if this plugin
 * fails to load after an update.
 *
 * Options (from the `plugins` entry in opencode.json):
 *   bash       absolute path to <msys2>/usr/bin/bash.exe
 *   msystem    UCRT64 (default), MINGW64, CLANG64, MSYS, ...
 *   envScript  optional path to bash-env.sh used by the service BASH_ENV
 */

import { Plugin } from "@opencode/plugin"
import { existsSync, realpathSync } from "node:fs"
import { resolve } from "node:path"

const MSYSTEMS = ["UCRT64", "MINGW64", "MINGW32", "CLANG64", "CLANG32", "CLANGARM64", "MSYS"]

function forwardSlashes(value: string): string {
  return value.replaceAll("\\", "/")
}

function canonicalExecutable(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined
  let trimmed = value.trim()
  if (trimmed.length >= 2) {
    const first = trimmed[0]
    const last = trimmed[trimmed.length - 1]
    if ((first === '"' && last === '"') || (first === "'" && last === "'") || (first === "`" && last === "`")) {
      trimmed = trimmed.slice(1, -1)
    }
  }
  if (!trimmed) return undefined
  const absolute = resolve(forwardSlashes(trimmed))
  let real = absolute
  try {
    real = realpathSync.native(absolute)
  } catch {}
  return process.platform === "win32" ? forwardSlashes(real).toLowerCase() : forwardSlashes(real)
}

function isConfiguredBash(selected: unknown, configured: string): boolean {
  const configuredKey = canonicalExecutable(configured)
  const selectedKey = canonicalExecutable(selected)
  return !!configuredKey && configuredKey === selectedKey
}

export default Plugin.define({
  id: "msys-shell",

  async setup(ctx) {
    const rawBash = typeof ctx.options.bash === "string" ? ctx.options.bash.trim() : ""
    if (!rawBash) {
      console.log("[msys-shell] missing `bash` option; shell tool left unchanged")
      return
    }

    const bash = forwardSlashes(resolve(rawBash))
    if (!/^[A-Za-z]:\//.test(bash) && !bash.startsWith("/")) {
      console.log(`[msys-shell] bash path must be absolute: ${rawBash}`)
      return
    }
    if (!existsSync(bash)) {
      console.log(`[msys-shell] bash not found: ${bash}; shell tool left unchanged`)
      return
    }

    const msystem = MSYSTEMS.includes(String(ctx.options.msystem).toUpperCase())
      ? String(ctx.options.msystem).toUpperCase()
      : "UCRT64"
    const rawEnvScript = typeof ctx.options.envScript === "string" ? ctx.options.envScript.trim() : ""
    const envScript = rawEnvScript ? forwardSlashes(resolve(rawEnvScript)) : undefined
    const root = resolve(bash, "..", "..", "..")
    const pathDirs = []
    if (msystem !== "MSYS") pathDirs.push(resolve(root, msystem.toLowerCase(), "bin"))
    pathDirs.push(resolve(root, "usr", "bin"))

    await ctx.shell.hook("create.before", (event) => {
      // Respect the user's current shell choice. Only inject the MSYS2
      // environment when the selected shell is the configured MSYS2 bash.
      if (!isConfiguredBash(event.shell, bash)) return
      event.shell = bash
      event.env.MSYSTEM = msystem
      event.env.CHERE_INVOKING = "1"
      if (envScript && existsSync(envScript)) event.env.BASH_ENV = envScript

      const pathKey = Object.keys(event.env).find((key) => key.toLowerCase() === "path") ?? "PATH"
      const current = event.env[pathKey] ?? ""
      const parts = current.split(";").filter(Boolean)
      const seen = new Set(parts.map((part) => forwardSlashes(part).replace(/\/+$/, "").toLowerCase()))
      const added = []
      for (const dir of pathDirs) {
        const key = forwardSlashes(dir).replace(/\/+$/, "").toLowerCase()
        if (seen.has(key)) continue
        seen.add(key)
        added.push(dir)
      }
      event.env[pathKey] = [...added, ...parts].join(";")
    })

    // Tell the model which shell syntax to write when the selected shell is
    // this MSYS2 bash; do not claim it is active after the user picks another
    // shell in Desktop settings. The hook above still runs if this transform
    // is unavailable on a future API; it is best-effort.
    try {
      await ctx.tool.transform((editor) => {
        editor.update("shell", (tool) => {
          const marker = "MSYS2 bash"
          if (typeof tool.description !== "string" || tool.description.includes(marker)) return
          tool.description =
            `${tool.description}\n\nOn this Windows host MSYS2 bash is available at ${bash} ` +
            `(MSYSTEM=${msystem}). When the selected shell for this tool is that MSYS2 bash, use POSIX bash ` +
            `syntax and paths in shell commands, not PowerShell or cmd syntax. If the user selected another ` +
            `shell, follow that shell instead. For Windows-specific tasks (registry, services, WMI) you can ` +
            `invoke reg.exe, sc.exe, or powershell.exe from inside bash when needed.`
        })
      })
    } catch (error) {
      console.log(`[msys-shell] could not update shell tool description: ${(error as Error).message}`)
    }

    console.log(`[msys-shell] shell tool -> ${bash} (MSYSTEM=${msystem})`)
  },
})
