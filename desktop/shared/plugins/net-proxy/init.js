/**
 * net-proxy — OpenCode Desktop (Rune / Psychoscript) window half.
 *
 * The server half (`index.ts`) owns the actual proxy state and environment
 * variables. This half only draws the switch and talks to the server plugin
 * over RPC; it never touches files or environment variables itself.
 */

const plugin = require("@opencode/plugin")
const ui = require("@opencode/ui")

module.exports = plugin.defineWindow((ctx) => {
  const Server = ctx.GetService("Server")
  const I18n = ctx.GetService("I18n")
  const Popover = ctx.GetService("Popover")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  let state = {
    mode: "auto",
    upstream: "",
    effective: "auto",
    available: true,
    ready: false,
  }

  let composerPill
  let homeSlot

  const refreshContributions = () => {
    try {
      composerPill?.Refresh()
      homeSlot?.Refresh()
    } catch {}
  }

  const update = (next) => {
    const merged = { ...state, ...next, ready: true }
    const changed =
      merged.mode !== state.mode ||
      merged.upstream !== state.upstream ||
      merged.effective !== state.effective ||
      merged.available !== state.available ||
      merged.ready !== state.ready
    state = merged
    if (changed) refreshContributions()
  }

  const parseOutput = (response) => {
    if (!response || !response.ok) return null
    const body = response.json
    if (!body || typeof body !== "object") return null
    if (body.output && typeof body.output === "object") return body.output
    if (typeof body.mode === "string") return body
    return null
  }

  const refresh = async () => {
    try {
      const response = await Server.RpcAsync("net-proxy", "status", {})
      const next = parseOutput(response)
      if (next) update(next)
    } catch {
      if (!state.ready) update({})
    }
  }

  const setMode = async (mode) => {
    try {
      const response = await Server.RpcAsync("net-proxy", "set", { mode })
      const next = parseOutput(response)
      if (next) update(next)
      else await refresh()
    } catch (error) {
      console.log(`[net-proxy] set ${mode} failed: ${error?.message ?? error}`)
      await refresh()
    }
  }

  const cycleMode = () => {
    const next = state.mode === "proxy" ? "direct" : state.mode === "direct" ? "auto" : "proxy"
    return setMode(next)
  }

  const label = () => {
    if (!state.ready) return tr("proxy.toggle", "代理开关")
    if (state.mode === "auto") return tr("proxy.auto", "代理: 自动")
    if (state.mode === "direct") return tr("proxy.off", "代理: 关")
    if (state.effective === "proxy") return tr("proxy.on", "代理: 开")
    return tr("proxy.interrupted", "代理: 中断·直连")
  }

  const tone = () => {
    if (state.mode !== "proxy") return undefined
    return state.effective === "proxy" ? "success" : "danger"
  }

  const title = () => (state.upstream ? `${tr("proxy.title", "代理开关")} · ${state.upstream}` : tr("proxy.title", "代理开关"))

  const modeRows = () => [
    {
      id: "on",
      label: tr("proxy.use", "走代理"),
      icon: "globe",
      detail: state.upstream,
      run: () => void setMode("proxy"),
    },
    {
      id: "off",
      label: tr("proxy.direct", "直连"),
      icon: "circle-x",
      run: () => void setMode("direct"),
    },
    {
      id: "auto",
      label: tr("proxy.passive", "不干预（auto）"),
      icon: "circle-check",
      run: () => void setMode("auto"),
    },
  ]

  ctx.AddPopover({
    id: "proxy-menu",
    title: tr("proxy.title", "代理开关"),
    width: 230,
    render: (view, props) => {
      const rows = modeRows()
      const current = state.mode === "proxy" ? "on" : state.mode === "direct" ? "off" : "auto"
      return ui.col(
        { gap: 2, pad: 4 },
        rows.map((row) =>
          ui.row(
            {
              key: row.id,
              gap: 8,
              align: "center",
              px: 8,
              py: 6,
              radius: 6,
              hover: "surface-hover",
              selected: current === row.id,
              onPress: () => {
                Popover.Close()
                row.run()
              },
            },
            [
              ui.icon(row.icon, { size: 14, color: "icon-weak" }),
              ui.text(row.label, { size: 13, color: "text-base" }),
              ui.spacer({}),
              row.detail ? ui.text(row.detail, { size: 11, color: "text-weaker", truncate: true, maxW: 130 }) : null,
            ],
          ),
        ),
      )
    },
  })

  composerPill = ctx.AddComposerPill({
    id: "proxy",
    order: 1000,
    show: () => {
      return {
        label: label(),
        icon: "globe",
        tone: tone(),
        title: title(),
        rows: modeRows().map(({ id, label, icon, detail, run }) => ({ id, label, icon, detail, run })),
      }
    },
    renderMenu: (view) => {
      const rows = modeRows()
      return ui.col(
        { gap: 2, pad: 4 },
        rows.map((row) =>
          ui.row(
            {
              key: row.id,
              gap: 8,
              align: "center",
              px: 8,
              py: 6,
              radius: 6,
              hover: "surface-hover",
              onPress: row.run,
            },
            [
              ui.icon(row.icon, { size: 14, color: "icon-weak" }),
              ui.text(row.label, { size: 13, color: "text-base" }),
              ui.spacer({}),
              row.detail ? ui.text(row.detail, { size: 11, color: "text-weaker", truncate: true, maxW: 130 }) : null,
            ],
          ),
        ),
      )
    },
  })

  // The new-session screen has no session composer yet. Place the same switch
  // in the shell's new-session composer slot.
  const renderHomePill = () =>
    ui.row({ key: "proxy-home-row", gap: 6, align: "center" }, [
      ui.pill({
        key: "proxy-home-pill",
        text: label(),
        icon: "globe",
        tone: tone(),
        help: title(),
        onPress: () => {
          void refresh()
          Popover.Toggle({ id: "proxy-menu", anchorKey: "proxy-home-pill" })
        },
      }),
    ])

  homeSlot = ctx.AddSlot({
    id: "proxy-home",
    at: "home.main",
    order: 1000,
    render: renderHomePill,
  })

  ctx.AddSlot({
    id: "proxy-new-session",
    at: "new-session.composer.after",
    order: 1000,
    render: renderHomePill,
  })

  ctx.AddCommand({
    id: "toggle",
    title: tr("proxy.command.title", "代理开关：开 / 关 / 自动"),
    description: tr("proxy.command.description", "切换服务进程的代理模式"),
    keywords: "proxy network 代理",
    section: "prompt",
    bind: "mod+shift+p",
    slash: { name: "proxy", arguments: true },
    run: (input) => {
      const arg = String(input ?? "")
        .trim()
        .toLowerCase()

      if (arg === "on" || arg === "proxy") return void setMode("proxy")
      if (arg === "off" || arg === "direct") return void setMode("direct")
      if (arg === "auto") return void setMode("auto")

      return void cycleMode()
    },
  })

  void refresh()
})
