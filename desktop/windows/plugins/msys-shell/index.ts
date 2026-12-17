/**
 * msys-shell — OpenCode server plugin.
 *
 * Forces the agent's shell tool to run through MSYS2 bash with the configured
 * MSYSTEM toolchain on PATH, without relying on the background service's
 * inherited PATH. The installer also sets the global `shell` setting for the
 * built-in terminal and the service's BASH_ENV/MSYSTEM/CHERE_INVOKING so the
 * setup keeps working even if this plugin fails to load after an update.
 *
 * Options (from the `plugins` entry in opencode.json):
 *   bash       absolute path to <msys2>/usr/bin/bash.exe
 *   msystem    UCRT64 (default), MINGW64, CLANG64, MSYS, ...
 *   envScript  optional path to bash-env.sh used by the service BASH_ENV
 */

import { Plugin } from "@opencode/plugin"
import { existsSync } from "node:fs"
import { resolve } from "node:path"

const MSYSTEMS = ["UCRT64", "MINGW64", "MINGW32", "CLANG64", "CLANG32", "CLANGARM64", "MSYS"]

function forwardSlashes(value: string): string {
  return value.replaceAll("\\", "/")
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

    // Tell the model which shell syntax to write. The hook above still runs
    // if this transform is unavailable on a future API; it is best-effort.
    try {
      await ctx.tool.transform((editor) => {
        editor.update("shell", (tool) => {
          const marker = "MSYS2 bash"
          if (typeof tool.description !== "string" || tool.description.includes(marker)) return
          tool.description =
            `${tool.description}\n\nOn this Windows host the shell tool runs ${marker} ` +
            `(MSYSTEM=${msystem}) at ${bash}. Use POSIX bash syntax and paths in shell commands, ` +
            `not PowerShell or cmd syntax. For Windows-specific tasks (registry, services, WMI) ` +
            `you can invoke reg.exe, sc.exe, or powershell.exe from inside bash when needed.`
        })
      })
    } catch (error) {
      console.log(`[msys-shell] could not update shell tool description: ${(error as Error).message}`)
    }

    console.log(`[msys-shell] shell tool -> ${bash} (MSYSTEM=${msystem})`)
  },
})
