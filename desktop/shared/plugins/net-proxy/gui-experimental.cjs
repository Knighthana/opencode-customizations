/**
 * net-proxy — OpenCode Desktop GUI part.
 *
 * Adds a pill above the composer that switches the server-side proxy on, off,
 * or back to "auto". The app's ComposerPill API only renders above a session's
 * composer, so a first-round session has no pill yet: the same switch is also
 * mounted into the new-session composer container while no session exists.
 *
 * No build step: this is a hand-written CommonJS bundle like the enter-newline
 * plugin. `@opencode/plugin/gui`, `@opencode/plugin/rpc` and `solid-js` are
 * provided by the app at runtime.
 *
 * The pill only talks to the server part over RPC; it never touches files or
 * environment variables itself (a window has no Node APIs).
 */

const gui = require("@opencode/plugin/gui")
const { Rpc } = require("@opencode/plugin/rpc")
const { createEffect, createSignal } = require("solid-js")

// Plain JSON Schema on the GUI side: the window only needs the token id and the
// method names, and validation happens on the server against the Effect Schema
// contract. (2.4.2's RPC validators reject JSON Schema on the server, so the
// server part uses Effect Schema; see rpc.ts.)
const Status = {
  type: "object",
  properties: {
    mode: { type: "string" },
    upstream: { type: "string" },
    effective: { type: "string" },
    available: { type: "boolean" },
  },
  required: ["mode", "upstream", "effective", "available"],
  additionalProperties: false,
}

const NetProxy = Rpc.define({
  id: "net-proxy",
  methods: {
    status: { input: { type: "object", additionalProperties: false }, output: Status, errors: {} },
    set: {
      input: {
        type: "object",
        properties: {
          mode: { type: "string" },
          upstream: { type: "string" },
        },
        required: ["mode"],
        additionalProperties: false,
      },
      output: Status,
      errors: {},
    },
  },
  events: {
    changed: { schema: Status },
  },
})

const [view, setView] = createSignal({
  mode: "auto",
  upstream: "",
  effective: "auto",
  available: true,
  ready: false,
})

// The app's new-session screen (the first-round composer) has no composer lane,
// so ComposerPill never renders there. Mount the switch into the container the
// app itself queries for the new-session composer.
const HOME_SLOT = '[data-slot="new-session-composer"]'

const HOME_STYLE = `
[data-net-proxy-home]{display:flex;align-items:center;min-width:0;padding-bottom:8px}
[data-net-proxy-anchor]{position:relative;display:flex;min-width:0}
[data-net-proxy-pill]{pointer-events:auto;display:flex;align-items:center;gap:6px;height:32px;min-width:0;max-width:100%;padding:0 10px;border:0.5px solid transparent;border-radius:8px;background:var(--v2-background-bg-base);color:var(--v2-text-text-base);font-size:13px;font-weight:440;line-height:var(--line-height-compact,1.3);letter-spacing:-.04px;white-space:nowrap;box-shadow:var(--v2-elevation-raised);cursor:pointer;outline:none}
[data-color-scheme=dark] [data-net-proxy-pill]{background:var(--v2-background-bg-layer-01)}
[data-net-proxy-pill]:hover{background:var(--v2-background-bg-layer-02,var(--v2-background-bg-base))}
[data-net-proxy-pill]:focus-visible{outline:2px solid var(--v2-border-border-accent,var(--v2-state-fg-success));outline-offset:2px}
[data-net-proxy-icon]{display:flex;flex:0 0 auto;width:16px;height:16px;color:var(--v2-icon-icon-muted)}
[data-net-proxy-home][data-tone=success] [data-net-proxy-icon]{color:var(--v2-state-fg-success)}
[data-net-proxy-home][data-tone=danger] [data-net-proxy-icon]{color:var(--v2-state-fg-danger)}
[data-net-proxy-label]{min-width:0;overflow:hidden;text-overflow:ellipsis}
[data-net-proxy-menu]{position:absolute;left:0;bottom:calc(100% + 6px);z-index:60;display:flex;flex-direction:column;gap:1px;min-width:220px;max-width:min(320px,calc(100vw - 40px));padding:4px;border:0.5px solid transparent;border-radius:10px;background:var(--v2-background-bg-layer-01);color:var(--v2-text-text-base);box-shadow:var(--v2-elevation-floating)}
[data-net-proxy-menu][hidden]{display:none}
[data-net-proxy-menu] button{display:flex;align-items:center;gap:8px;width:100%;height:28px;padding:0 8px;border:0;border-radius:6px;background:transparent;color:inherit;font:inherit;font-size:13px;text-align:left;cursor:pointer}
[data-net-proxy-menu] button:hover,[data-net-proxy-menu] button[data-current=true]{background:var(--v2-overlay-simple-overlay-hover)}
[data-net-proxy-menu] [data-check]{width:14px;flex:0 0 auto;color:var(--v2-text-text-accent,var(--v2-state-fg-success));font-size:12px;text-align:center}
[data-net-proxy-menu] [data-detail]{margin-left:auto;max-width:150px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:var(--v2-text-text-muted);font-size:12px}
`

function label(v) {
  if (!v.ready) return "代理"
  if (v.mode === "auto") return "代理: 自动"
  if (v.mode === "direct") return "代理: 关"
  if (v.effective === "proxy") return "代理: 开"
  return "代理: 中断·直连"
}

function tone(v) {
  if (v.mode !== "proxy") return undefined
  return v.effective === "proxy" ? "success" : "danger"
}

function globe() {
  const ns = "http://www.w3.org/2000/svg"
  const svg = document.createElementNS(ns, "svg")
  svg.setAttribute("viewBox", "0 0 24 24")
  svg.setAttribute("width", "16")
  svg.setAttribute("height", "16")
  svg.setAttribute("fill", "none")
  svg.setAttribute("stroke", "currentColor")
  svg.setAttribute("stroke-width", "1.8")
  svg.setAttribute("stroke-linecap", "round")
  svg.setAttribute("stroke-linejoin", "round")
  svg.setAttribute("aria-hidden", "true")

  const circle = document.createElementNS(ns, "circle")
  circle.setAttribute("cx", "12")
  circle.setAttribute("cy", "12")
  circle.setAttribute("r", "9")

  const path = document.createElementNS(ns, "path")
  path.setAttribute("d", "M3 12h18M12 3c2.4 2.5 3.6 5.5 3.6 9s-1.2 6.5-3.6 9c-2.4-2.5-3.6-5.5-3.6-9S9.6 5.5 12 3z")

  svg.appendChild(circle)
  svg.appendChild(path)

  return svg
}

// The switch on the new-session screen. It deliberately uses the same DOM shape
// and labels as the session pill; the only difference is where it is mounted.
function mountHomePill(input) {
  let root
  let slot
  let button
  let labelEl
  let menuEl
  let expanded = false
  let scheduled
  let disposed = false

  // Hidden new-session screens can stay mounted; use the visible one when there
  // is a choice, and fall back to the first while the app is still laying out.
  const findSlot = () => {
    const all = document.querySelectorAll(HOME_SLOT)

    for (const element of all) {
      if (element.getClientRects().length > 0) return element
    }

    return all[0]
  }

  const close = () => {
    if (!expanded) return

    expanded = false
    if (menuEl) menuEl.hidden = true
    if (button) button.setAttribute("aria-expanded", "false")
  }

  const render = () => {
    const v = input.view()

    if (!root) return

    root.dataset.tone = tone(v) ?? "none"

    if (labelEl) labelEl.textContent = label(v)
    if (button) {
      button.setAttribute("aria-label", `代理开关：${label(v)}`)
      button.title = v.upstream ? `代理开关 · ${v.upstream}` : "代理开关"
    }
    if (!menuEl) return

    for (const row of menuEl.querySelectorAll("[data-mode]")) {
      const current = row.dataset.mode === v.mode

      row.dataset.current = current ? "true" : "false"
      row.setAttribute("aria-checked", current ? "true" : "false")

      const check = row.querySelector("[data-check]")

      if (check) check.textContent = current ? "✓" : ""
    }

    const detail = menuEl.querySelector('[data-mode="proxy"] [data-detail]')

    if (detail) detail.textContent = v.upstream
  }

  const build = () => {
    const home = document.createElement("div")
    home.setAttribute("data-net-proxy-home", "")
    home.dataset.tone = "none"

    const anchor = document.createElement("div")
    anchor.setAttribute("data-net-proxy-anchor", "")

    button = document.createElement("button")
    button.type = "button"
    button.setAttribute("data-net-proxy-pill", "")
    button.setAttribute("aria-haspopup", "menu")
    button.setAttribute("aria-expanded", "false")

    const icon = document.createElement("span")
    icon.setAttribute("data-net-proxy-icon", "")
    icon.appendChild(globe())

    labelEl = document.createElement("span")
    labelEl.setAttribute("data-net-proxy-label", "")
    labelEl.textContent = "代理"

    button.appendChild(icon)
    button.appendChild(labelEl)

    menuEl = document.createElement("div")
    menuEl.setAttribute("data-net-proxy-menu", "")
    menuEl.setAttribute("role", "menu")
    menuEl.hidden = true

    for (const item of [
      { mode: "proxy", text: "走代理" },
      { mode: "direct", text: "直连" },
      { mode: "auto", text: "不干预（auto）" },
    ]) {
      const row = document.createElement("button")
      row.type = "button"
      row.dataset.mode = item.mode
      row.setAttribute("role", "menuitemradio")
      row.setAttribute("aria-checked", "false")

      const check = document.createElement("span")
      check.setAttribute("data-check", "")

      const text = document.createElement("span")
      text.setAttribute("data-text", "")
      text.textContent = item.text

      row.appendChild(check)
      row.appendChild(text)

      if (item.mode === "proxy") {
        const detail = document.createElement("span")
        detail.setAttribute("data-detail", "")
        row.appendChild(detail)
      }

      menuEl.appendChild(row)
    }

    button.addEventListener("click", (event) => {
      event.preventDefault()
      event.stopPropagation()

      if (expanded) return close()

      expanded = true
      menuEl.hidden = false
      button.setAttribute("aria-expanded", "true")
      void input.refresh()
    })

    menuEl.addEventListener("click", (event) => {
      const target = event.target instanceof Element ? event.target.closest("[data-mode]") : null

      if (!target) return

      event.preventDefault()
      event.stopPropagation()
      close()
      void input.setMode(target.dataset.mode)
    })

    anchor.appendChild(button)
    anchor.appendChild(menuEl)
    home.appendChild(anchor)

    return home
  }

  const sync = () => {
    if (disposed) return

    const next = findSlot()

    if (!next) {
      if (root) root.remove()

      root = undefined
      slot = undefined
      button = undefined
      labelEl = undefined
      menuEl = undefined
      expanded = false
      return
    }

    if (root && slot === next && slot.contains(root)) return

    if (root) root.remove()

    slot = next
    root = build()
    next.prepend(root)
    render()
  }

  const schedule = () => {
    if (scheduled || disposed) return

    // Coalesces the burst of mutations a route change or a streaming response
    // produces. A task, not a frame: the pill must also mount while the window
    // is in the background. 100 ms is below what a person notices when a new
    // session opens, and keeps the document query off the mutation hot path.
    scheduled = setTimeout(() => {
      scheduled = undefined
      sync()
    }, 100)
  }

  const onPointerDown = (event) => {
    if (!expanded) return
    if (root && event.target instanceof Node && root.contains(event.target)) return

    close()
  }

  const onKeyDown = (event) => {
    if (event.key !== "Escape" || !expanded) return

    close()
    if (button) button.focus()
  }

  // Install the observer only after the first mount succeeded: if the app's
  // markup surprises us, setup must not leave a listener behind.
  createEffect(render)
  sync()

  const observer = new MutationObserver(schedule)
  observer.observe(document.body, { childList: true, subtree: true })
  document.addEventListener("pointerdown", onPointerDown, true)
  document.addEventListener("keydown", onKeyDown, true)

  return {
    dispose() {
      disposed = true
      if (scheduled) clearTimeout(scheduled)
      observer.disconnect()
      document.removeEventListener("pointerdown", onPointerDown, true)
      document.removeEventListener("keydown", onKeyDown, true)

      if (root) root.remove()

      root = undefined
      slot = undefined
    },
  }
}

module.exports = gui.Plugin.define({
  i18n: {
    en: {
      pill: "Proxy",
      on: "Use proxy",
      off: "Direct",
      auto: "Do not manage (auto)",
      toggle: "Proxy switch: on / off / auto",
    },
  },

  setup(ctx) {
    // The RPC client is read where it is used: it changes when the server restarts.
    const client = () => ctx.client.rpc(NetProxy)

    const update = (next) => setView({ ...next, ready: true })

    const refresh = async () => {
      try {
        update(await client().status({}))
      } catch {
        setView((current) => ({ ...current, ready: false }))
      }
    }

    const setMode = async (mode) => {
      try {
        update(await client().set({ mode }))
      } catch (error) {
        console.log(`[net-proxy] set ${mode} failed: ${error?.message ?? error}`)
        void refresh()
      }
    }

    // The server pushes every change, so there is no polling. A single retry
    // covers the window between GUI load and the server plugin registering.
    let unsubscribe = () => {}
    const subscribe = () => {
      try {
        unsubscribe = client().events.on("changed", (event) => update(event.data))
      } catch {
        // Server not ready yet; the retry below tries once more.
      }
    }

    void refresh()
    subscribe()
    const retry = setTimeout(subscribe, 3000)

    // The new-session pill is an extra: a change in the app's markup must not
    // take down the session pill or the command.
    let home = { dispose() {} }

    try {
      ctx.add(gui.Style, HOME_STYLE)
      home = mountHomePill({ view, refresh, setMode })
    } catch (error) {
      console.log(`[net-proxy] new-session pill unavailable: ${error?.message ?? error}`)
    }

    ctx.add(gui.ComposerPill, {
      id: "proxy",
      order: 1000,
      show: () => {
        const v = view()

        return {
          label: label(v),
          icon: "globe",
          tone: tone(v),
          title: v.upstream ? `代理开关 · ${v.upstream}` : "代理开关",
          rows: [
            {
              id: "on",
              label: "走代理",
              icon: "globe",
              detail: v.upstream,
              run: () => void setMode("proxy"),
            },
            {
              id: "off",
              label: "直连",
              run: () => void setMode("direct"),
            },
            {
              id: "auto",
              label: "不干预（auto）",
              run: () => void setMode("auto"),
            },
          ],
        }
      },
    })

    ctx.add(gui.Command, () => ({
      id: "toggle",
      title: "代理开关：开 / 关 / 自动",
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

        const current = view()
        void setMode(current.mode === "proxy" ? "direct" : "proxy")
      },
    }))

    return () => {
      clearTimeout(retry)
      unsubscribe()
      home.dispose()
    }
  },
})
