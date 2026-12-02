import { existsSync, readdirSync } from "node:fs"
import { homedir, platform } from "node:os"
import { basename, delimiter, dirname, extname, isAbsolute, join, relative, resolve } from "node:path"
import type { LspServerConfig, ResolvedServer } from "./types"

const WINDOWS = platform() === "win32"

/**
 * Built-in servers. `candidates` is ordered by preference: project-local
 * binaries are found by resolveExecutable before these, then system commands,
 * then npx/bunx fallbacks for packages that live on npm.
 */
export const BUILTIN_SERVERS: Record<string, LspServerConfig> = {
  typescript: {
    extensions: [".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".mts", ".cts"],
    languageIds: {
      ".ts": "typescript",
      ".tsx": "typescriptreact",
      ".js": "javascript",
      ".jsx": "javascriptreact",
      ".mjs": "javascript",
      ".cjs": "javascript",
      ".mts": "typescript",
      ".cts": "typescript",
    },
    rootMarkers: ["tsconfig.json", "jsconfig.json", "package.json"],
    candidates: [
      ["typescript-language-server", "--stdio"],
      ["npx", "--yes", "typescript-language-server", "--stdio"],
      ["bunx", "typescript-language-server", "--stdio"],
    ],
    installHint: "Install typescript-language-server (npm i -D typescript-language-server typescript) or make npx available.",
  },

  pyright: {
    extensions: [".py", ".pyi"],
    languageIds: { ".py": "python", ".pyi": "python" },
    rootMarkers: ["pyproject.toml", "setup.py", "setup.cfg", "tox.ini", "requirements.txt", "Pipfile", ".venv"],
    candidates: [
      ["pyright-langserver", "--stdio"],
      ["basedpyright-langserver", "--stdio"],
      ["pylsp"],
      ["npx", "--yes", "-p", "pyright", "pyright-langserver", "--stdio"],
      ["bunx", "-p", "pyright", "pyright-langserver", "--stdio"],
    ],
    installHint: "Install pyright/basedpyright, pylsp, or make npx available.",
  },

  gopls: {
    extensions: [".go"],
    languageIds: { ".go": "go" },
    rootMarkers: ["go.work", "go.mod"],
    candidates: [["gopls"]],
    installHint: "Install gopls: go install golang.org/x/tools/gopls@latest",
  },

  rust: {
    extensions: [".rs"],
    languageIds: { ".rs": "rust" },
    rootMarkers: ["Cargo.toml", "rust-project.json"],
    candidates: [["rust-analyzer"]],
    installHint: "Install rust-analyzer (rustup component add rust-analyzer).",
  },

  clangd: {
    extensions: [".c", ".h", ".cc", ".cpp", ".cxx", ".c++", ".hh", ".hpp", ".hxx", ".h++"],
    languageIds: {
      ".c": "c",
      ".h": "c",
      ".cc": "cpp",
      ".cpp": "cpp",
      ".cxx": "cpp",
      ".c++": "cpp",
      ".hh": "cpp",
      ".hpp": "cpp",
      ".hxx": "cpp",
      ".h++": "cpp",
    },
    rootMarkers: ["compile_commands.json", "compile_flags.txt", "CMakeLists.txt", "meson.build", "Makefile"],
    candidates: [["clangd", "--background-index", "--clang-tidy"]],
    installHint: "Install clangd (LLVM) and put it on PATH.",
  },

  bash: {
    extensions: [".sh", ".bash", ".zsh", ".ksh"],
    languageIds: { ".sh": "shellscript", ".bash": "shellscript", ".zsh": "shellscript", ".ksh": "shellscript" },
    rootMarkers: [".git"],
    candidates: [
      ["bash-language-server", "start"],
      ["npx", "--yes", "bash-language-server", "start"],
      ["bunx", "bash-language-server", "start"],
    ],
    installHint: "Install bash-language-server (npm i -g bash-language-server).",
  },

  json: {
    extensions: [".json", ".jsonc"],
    languageIds: { ".json": "json", ".jsonc": "jsonc" },
    rootMarkers: [".git", "package.json"],
    candidates: [
      ["vscode-json-language-server", "--stdio"],
      ["npx", "--yes", "-p", "vscode-langservers-extracted", "vscode-json-language-server", "--stdio"],
      ["bunx", "-p", "vscode-langservers-extracted", "vscode-json-language-server", "--stdio"],
    ],
    installHint: "Install vscode-langservers-extracted or make npx available.",
  },

  yaml: {
    extensions: [".yaml", ".yml"],
    languageIds: { ".yaml": "yaml", ".yml": "yaml" },
    rootMarkers: [".git"],
    candidates: [
      ["yaml-language-server", "--stdio"],
      ["npx", "--yes", "yaml-language-server", "--stdio"],
      ["bunx", "yaml-language-server", "--stdio"],
    ],
    installHint: "Install yaml-language-server or make npx available.",
  },

  css: {
    extensions: [".css", ".scss", ".less"],
    languageIds: { ".css": "css", ".scss": "scss", ".less": "less" },
    rootMarkers: [".git", "package.json"],
    candidates: [
      ["vscode-css-language-server", "--stdio"],
      ["npx", "--yes", "-p", "vscode-langservers-extracted", "vscode-css-language-server", "--stdio"],
      ["bunx", "-p", "vscode-langservers-extracted", "vscode-css-language-server", "--stdio"],
    ],
    installHint: "Install vscode-langservers-extracted or make npx available.",
  },

  html: {
    extensions: [".html", ".htm"],
    languageIds: { ".html": "html", ".htm": "html" },
    rootMarkers: [".git", "package.json"],
    candidates: [
      ["vscode-html-language-server", "--stdio"],
      ["npx", "--yes", "-p", "vscode-langservers-extracted", "vscode-html-language-server", "--stdio"],
      ["bunx", "-p", "vscode-langservers-extracted", "vscode-html-language-server", "--stdio"],
    ],
    installHint: "Install vscode-langservers-extracted or make npx available.",
  },

  lua: {
    extensions: [".lua"],
    languageIds: { ".lua": "lua" },
    rootMarkers: [".luarc.json", ".git"],
    candidates: [["lua-language-server"]],
    installHint: "Install lua-language-server and put it on PATH.",
  },

  php: {
    extensions: [".php"],
    languageIds: { ".php": "php" },
    rootMarkers: ["composer.json", ".git"],
    candidates: [
      ["intelephense", "--stdio"],
      ["npx", "--yes", "intelephense", "--stdio"],
      ["bunx", "intelephense", "--stdio"],
    ],
    installHint: "Install intelephense (npm i -g intelephense) or make npx available.",
  },

  ruby: {
    extensions: [".rb", ".rake", ".gemspec", ".ru"],
    languageIds: { ".rb": "ruby", ".rake": "ruby", ".gemspec": "ruby", ".ru": "ruby" },
    rootMarkers: ["Gemfile", ".ruby-version", ".git"],
    candidates: [["ruby-lsp"], ["solargraph", "stdio"]],
    installHint: "Install ruby-lsp (gem install ruby-lsp) or solargraph.",
  },

  csharp: {
    extensions: [".cs", ".csx"],
    languageIds: { ".cs": "csharp", ".csx": "csharp" },
    rootMarkers: ["*.sln", "*.csproj", ".git"],
    candidates: [["csharp-ls"], ["OmniSharp", "--languageserver"]],
    installHint: "Install csharp-ls (dotnet tool install -g csharp-ls) or OmniSharp.",
  },

  java: {
    extensions: [".java"],
    languageIds: { ".java": "java" },
    rootMarkers: ["pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle", ".git"],
    candidates: [["jdtls"]],
    installHint: "Install Eclipse JDT Language Server (jdtls) and put it on PATH.",
  },

  kotlin: {
    extensions: [".kt", ".kts"],
    languageIds: { ".kt": "kotlin", ".kts": "kotlin" },
    rootMarkers: ["build.gradle", "build.gradle.kts", "settings.gradle", ".git"],
    candidates: [["kotlin-language-server"]],
    installHint: "Install kotlin-language-server and put it on PATH.",
  },

  dart: {
    extensions: [".dart"],
    languageIds: { ".dart": "dart" },
    rootMarkers: ["pubspec.yaml", ".git"],
    candidates: [["dart", "language-server", "--protocol=lsp"]],
    installHint: "Install the Dart SDK and put dart on PATH.",
  },

  zig: {
    extensions: [".zig", ".zon"],
    languageIds: { ".zig": "zig", ".zon": "zig" },
    rootMarkers: ["build.zig", "build.zig.zon", ".git"],
    candidates: [["zls"]],
    installHint: "Install zls and put it on PATH.",
  },

  swift: {
    extensions: [".swift"],
    languageIds: { ".swift": "swift" },
    rootMarkers: ["Package.swift", ".git"],
    candidates: [["sourcekit-lsp"]],
    installHint: "Install the Swift toolchain (sourcekit-lsp ships with it).",
  },

  terraform: {
    extensions: [".tf", ".tfvars"],
    languageIds: { ".tf": "terraform", ".tfvars": "terraform-vars" },
    rootMarkers: [".terraform", ".git"],
    candidates: [["terraform-ls", "serve"]],
    installHint: "Install terraform-ls and put it on PATH.",
  },

  elixir: {
    extensions: [".ex", ".exs"],
    languageIds: { ".ex": "elixir", ".exs": "elixir" },
    rootMarkers: ["mix.exs", ".git"],
    candidates: [["elixir-ls"], ["language_server.bat"]],
    installHint: "Install ElixirLS and put its launcher on PATH.",
  },

  ocaml: {
    extensions: [".ml", ".mli"],
    languageIds: { ".ml": "ocaml", ".mli": "ocaml" },
    rootMarkers: ["dune-project", ".git"],
    candidates: [["ocamllsp"]],
    installHint: "Install ocaml-lsp-server (opam install ocaml-lsp-server).",
  },

  haskell: {
    extensions: [".hs", ".lhs"],
    languageIds: { ".hs": "haskell", ".lhs": "haskell" },
    rootMarkers: ["*.cabal", "stack.yaml", "cabal.project", ".git"],
    candidates: [["haskell-language-server-wrapper", "--lsp"]],
    installHint: "Install haskell-language-server.",
  },

  nix: {
    extensions: [".nix"],
    languageIds: { ".nix": "nix" },
    rootMarkers: ["flake.nix", "default.nix", ".git"],
    candidates: [["nixd"], ["nil"]],
    installHint: "Install nixd or nil.",
  },

  clojure: {
    extensions: [".clj", ".cljs", ".cljc", ".edn"],
    languageIds: { ".clj": "clojure", ".cljs": "clojure", ".cljc": "clojure", ".edn": "clojure" },
    rootMarkers: ["deps.edn", "project.clj", "shadow-cljs.edn", ".git"],
    candidates: [["clojure-lsp"]],
    installHint: "Install clojure-lsp.",
  },

  gleam: {
    extensions: [".gleam"],
    languageIds: { ".gleam": "gleam" },
    rootMarkers: ["gleam.toml", ".git"],
    candidates: [["gleam", "lsp"]],
    installHint: "Install the Gleam compiler and put gleam on PATH.",
  },

  prisma: {
    extensions: [".prisma"],
    languageIds: { ".prisma": "prisma" },
    rootMarkers: ["schema.prisma", "package.json", ".git"],
    candidates: [
      ["prisma-language-server", "--stdio"],
      ["npx", "--yes", "-p", "@prisma/language-server", "prisma-language-server", "--stdio"],
      ["bunx", "-p", "@prisma/language-server", "prisma-language-server", "--stdio"],
    ],
    installHint: "Install @prisma/language-server or make npx available.",
  },

  svelte: {
    extensions: [".svelte"],
    languageIds: { ".svelte": "svelte" },
    rootMarkers: ["svelte.config.js", "svelte.config.ts", "package.json"],
    candidates: [
      ["svelte-language-server", "--stdio"],
      ["npx", "--yes", "svelte-language-server", "--stdio"],
      ["bunx", "svelte-language-server", "--stdio"],
    ],
    installHint: "Install svelte-language-server or make npx available.",
  },

  astro: {
    extensions: [".astro"],
    languageIds: { ".astro": "astro" },
    rootMarkers: ["astro.config.mjs", "astro.config.ts", "package.json"],
    candidates: [
      ["astro-ls", "--stdio"],
      ["npx", "--yes", "-p", "@astrojs/language-server", "astro-ls", "--stdio"],
      ["bunx", "-p", "@astrojs/language-server", "astro-ls", "--stdio"],
    ],
    installHint: "Install @astrojs/language-server or make npx available.",
  },

  vue: {
    extensions: [".vue"],
    languageIds: { ".vue": "vue" },
    rootMarkers: ["package.json", "vite.config.ts", "vite.config.js"],
    candidates: [
      ["vue-language-server", "--stdio"],
      ["npx", "--yes", "-p", "@vue/language-server", "vue-language-server", "--stdio"],
      ["bunx", "-p", "@vue/language-server", "vue-language-server", "--stdio"],
    ],
    installHint: "Install @vue/language-server or make npx available.",
  },
}

const EXTENSIONS = WINDOWS
  ? (process.env.PATHEXT || ".COM;.EXE;.BAT;.CMD;.PS1").split(";").filter(Boolean)
  : [""]

function executableCandidates(name: string): string[] {
  if (!WINDOWS) return [name]
  if (EXTENSIONS.some((ext) => name.toLowerCase().endsWith(ext.toLowerCase()))) return [name]
  return [name, ...EXTENSIONS.map((ext) => name + ext.toLowerCase())]
}

function isExecutablePath(path: string): boolean {
  return existsSync(path)
}

function pathDirectories(): string[] {
  return (process.env.PATH || process.env.Path || "")
    .split(delimiter)
    .map((dir) => dir.trim())
    .filter(Boolean)
}

function nodeModulesBinDirectories(root: string): string[] {
  const dirs: string[] = []
  let current = resolve(root)
  while (true) {
    dirs.push(join(current, "node_modules", ".bin"))
    const parent = dirname(current)
    if (parent === current) break
    current = parent
  }
  return dirs
}

/**
 * Resolve a command name to an absolute executable. Searches project
 * node_modules/.bin first, then PATH. Returns undefined when missing.
 */
export function resolveExecutable(name: string, root: string): string | undefined {
  if (!name) return undefined

  if (isAbsolute(name) || name.includes("/") || name.includes("\\")) {
    for (const candidate of executableCandidates(name)) {
      if (isExecutablePath(candidate)) return resolve(candidate)
    }
    return undefined
  }

  const dirs = [...nodeModulesBinDirectories(root), ...pathDirectories(), homedir()]

  for (const dir of dirs) {
    for (const candidate of executableCandidates(name)) {
      const path = join(dir, candidate)
      if (isExecutablePath(path)) return path
    }
  }

  return undefined
}

export function resolveServerCommand(
  server: ResolvedServer,
  root: string,
  autoInstall: boolean,
): { command: string[]; env?: Record<string, string>; resolvedFrom?: string } {
  const configured = server.config.command
  if (configured?.length) {
    const first = resolveExecutable(configured[0], root)
    if (first) return { command: [first, ...configured.slice(1)], resolvedFrom: configured[0] }
    // An explicit command is authoritative: let spawn report a useful error.
    return { command: configured }
  }

  const candidates = server.config.candidates ?? []
  for (const candidate of candidates) {
    if (!candidate.length) continue

    const runner = basename(candidate[0]).toLowerCase()
    const isNpx = runner === "npx" || runner === "npx.cmd"
    const isBunx = runner === "bunx" || runner === "bunx.exe" || runner === "bunx.cmd"

    if (!autoInstall && (isNpx || isBunx)) continue

    if (isBunx) {
      const bunx = resolveExecutable(candidate[0], root)
      if (bunx) return { command: [bunx, ...candidate.slice(1)], resolvedFrom: candidate[0] }

      // OpenCode ships a Bun runtime in its own binary. BUN_BE_BUN=1 makes it
      // behave like `bun`, so npm-based language servers work without Node.js.
      if ((process.versions as Record<string, string | undefined>).bun && process.execPath) {
        return {
          command: [process.execPath, "x", "--bun", ...candidate.slice(1)],
          env: { BUN_BE_BUN: "1" },
          resolvedFrom: "bundled bun",
        }
      }
      continue
    }

    const first = resolveExecutable(candidate[0], root)
    if (first) return { command: [first, ...candidate.slice(1)], resolvedFrom: candidate[0] }
  }

  throw new Error(
    `No command found for LSP server "${server.id}". ${server.config.installHint ?? "Install it and put it on PATH."}`,
  )
}

export function languageIdFor(server: ResolvedServer, file: string): string {
  const ext = extname(file).toLowerCase()
  const mapped = server.config.languageIds?.[ext]
  return mapped ?? (ext.replace(/^\./, "") || "plaintext")
}

/**
 * Find a TypeScript 5.x tsserver.js when the user did not configure one.
 * typescript-language-server needs lib/tsserver.js; TypeScript 7 packages no
 * longer ship it, so prefer a workspace install and then common global paths.
 */
export function findTypeScriptTsserver(root: string): string | undefined {
  const candidates: string[] = []

  let current = resolve(root)
  while (true) {
    candidates.push(join(current, "node_modules", "typescript", "lib", "tsserver.js"))
    const parent = dirname(current)
    if (parent === current) break
    current = parent
  }

  candidates.push(join(homedir(), ".bun", "install", "global", "node_modules", "typescript", "lib", "tsserver.js"))

  if (process.env.BUN_INSTALL) {
    candidates.push(join(process.env.BUN_INSTALL, "global", "node_modules", "typescript", "lib", "tsserver.js"))
  }

  if (process.env.APPDATA) {
    candidates.push(join(process.env.APPDATA, "npm", "node_modules", "typescript", "lib", "tsserver.js"))
  }

  candidates.push("/usr/local/lib/node_modules/typescript/lib/tsserver.js")
  candidates.push("/usr/lib/node_modules/typescript/lib/tsserver.js")

  return candidates.find((candidate) => existsSync(candidate))
}

export function findServerFor(file: string, servers: Map<string, ResolvedServer>): ResolvedServer | undefined {
  const ext = extname(file).toLowerCase()
  let best: { server: ResolvedServer; length: number } | undefined

  for (const server of servers.values()) {
    for (const extension of server.config.extensions ?? []) {
      const normalized = extension.startsWith(".") ? extension.toLowerCase() : `.${extension.toLowerCase()}`
      if (ext === normalized && (!best || normalized.length > best.length)) {
        best = { server, length: normalized.length }
      }
    }
  }

  return best?.server
}

function markerMatches(dir: string, marker: string): boolean {
  if (marker.includes("*")) {
    const star = marker.indexOf("*")
    const prefix = marker.slice(0, star)
    const suffix = marker.slice(star + 1)
    try {
      return readdirSync(dir).some((entry) => entry.startsWith(prefix) && entry.endsWith(suffix))
    } catch {
      return false
    }
  }
  return existsSync(join(dir, marker))
}

export function findRootMarker(file: string, server: ResolvedServer, workspace: string): string | undefined {
  const markers = server.config.rootMarkers ?? []
  if (!markers.length) return resolve(workspace)

  let current = dirname(resolve(file))
  const boundary = resolve(workspace)

  while (true) {
    if (markers.some((marker) => markerMatches(current, marker))) return current
    const parent = dirname(current)
    if (parent === current) break
    const rel = relative(boundary, parent)
    if (rel.startsWith("..")) break
    current = parent
  }

  return undefined
}

export function findRoot(file: string, server: ResolvedServer, workspace: string): string {
  return findRootMarker(file, server, workspace) ?? resolve(workspace)
}
