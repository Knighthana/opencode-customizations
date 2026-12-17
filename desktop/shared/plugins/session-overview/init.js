/**
 * session-overview — task overview icon and all-sessions manager.
 *
 * Adds a top-left overview entry point (sidebar header slot, command palette
 * and View menu) and a modal list of every known session across connected
 * servers. From one place a session can be opened, switched to, searched,
 * renamed, archived or deleted.
 */

const plugin = require("@opencode/plugin")
const ui = require("@opencode/ui")

module.exports = plugin.defineWindow((ctx) => {
  const Sessions = ctx.GetService("Sessions")
  const Tabs = ctx.GetService("Tabs")
  const Dialog = ctx.GetService("Dialog")
  const Server = ctx.GetService("Server")
  const Toast = ctx.GetService("Toast")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  const tick = ctx.CreateSignal()
  const filter = ctx.CreateSignal()
  const query = ctx.CreateEditor("")

  let filterMode = "all"
  filter.Connect((mode) => {
    filterMode = mode || "all"
    tick.Fire()
  })
  query.Changed.Connect(() => tick.Fire())
  Sessions.Changed.Connect(() => tick.Fire())
  Tabs.Changed.Connect(() => tick.Fire())

  const open = () => {
    tick.Fire()
    Dialog.Open("overview")
  }

  const sessionServer = (session) => session.serverId || "local"

  const openSession = (session) => {
    try {
      Tabs.Open({ sessionId: session.id, server: sessionServer(session) })
      Dialog.Close()
    } catch (error) {
      Toast.Error(tr("overview.openFailed", "打开会话失败"), String(error?.message ?? error))
    }
  }

  const renameSession = async (session) => {
    const next = await Dialog.PromptAsync({
      title: tr("overview.renameTitle", "重命名会话"),
      body: session.id,
      initial: session.title || "",
      confirmLabel: tr("overview.save", "保存"),
      cancelLabel: tr("overview.cancel", "取消"),
    })
    if (next == null) return
    const title = String(next).trim()
    if (!title || title === session.title) return
    const response = await Server.RequestAsync(
      "PATCH",
      "/api/session/" + encodeURIComponent(session.id),
      { title },
      { server: sessionServer(session) },
    )
    if (!response.ok) {
      Toast.Error(tr("overview.renameFailed", "重命名会话失败"), response.text || response.error || "")
      return
    }
    tick.Fire()
  }

  const archiveSession = async (session) => {
    const ok = await Dialog.ConfirmAsync({
      title: tr("overview.archiveTitle", "归档会话"),
      body: session.title || session.id,
      confirmLabel: tr("overview.archive", "归档"),
      cancelLabel: tr("overview.cancel", "取消"),
    })
    if (!ok) return
    const response = await Server.RequestAsync(
      "PATCH",
      "/api/session/" + encodeURIComponent(session.id),
      { archived: true },
      { server: sessionServer(session) },
    )
    if (!response.ok) {
      Toast.Error(tr("overview.archiveFailed", "归档会话失败"), response.text || response.error || "")
      return
    }
    tick.Fire()
  }

  const deleteSession = async (session) => {
    const ok = await Dialog.ConfirmAsync({
      title: tr("overview.deleteTitle", "删除会话"),
      body: session.title || session.id,
      confirmLabel: tr("overview.delete", "删除"),
      cancelLabel: tr("overview.cancel", "取消"),
      destructive: true,
    })
    if (!ok) return
    const response = await Server.RequestAsync(
      "DELETE",
      "/api/session/" + encodeURIComponent(session.id),
      undefined,
      { server: sessionServer(session) },
    )
    if (!response.ok) {
      Toast.Error(tr("overview.deleteFailed", "删除会话失败"), response.text || response.error || "")
      return
    }
    tick.Fire()
  }

  const statusColor = (session) => {
    if (session.status === "waiting-permission" || session.status === "waiting-question") return "status-warning"
    if (session.status === "error") return "status-danger"
    if (session.busy || session.status === "busy") return "status-success"
    return "border-strong"
  }

  const statusLabel = (session) => {
    if (session.status === "waiting-permission") return tr("overview.waitingPermission", "等待权限")
    if (session.status === "waiting-question") return tr("overview.waitingQuestion", "等待回答")
    if (session.status === "error") return tr("overview.error", "出错")
    if (session.busy || session.status === "busy") return tr("overview.busy", "运行中")
    return tr("overview.idle", "空闲")
  }

  ctx.AddDialog({
    id: "overview",
    title: tr("overview.title", "任务全览"),
    size: "large",
    render: (view) => {
      const version = tick.Version() + ":" + query.Version() + ":" + filterMode
      return view.Memo("overview-content", version, () => {
        let all = []
        try {
          all = Sessions.List({ server: "*" }) || []
        } catch {
          all = []
        }
        const needle = query.Text().trim().toLowerCase()
        let sessions = all.slice()
        if (needle) {
          sessions = sessions.filter((s) =>
            [s.title, s.directory, s.id, s.status || ""].some((value) =>
              String(value || "")
                .toLowerCase()
                .includes(needle),
            ),
          )
        }
        if (filterMode === "busy") {
          sessions = sessions.filter((s) => s.busy || s.status === "busy" || s.status === "waiting-permission" || s.status === "waiting-question")
        } else if (filterMode === "unread") {
          sessions = sessions.filter((s) => s.status === "waiting-permission" || s.status === "waiting-question" || s.status === "error")
        }
        sessions.sort((a, b) => {
          const aActive = a.busy || a.status === "waiting-permission" || a.status === "waiting-question" ? 1 : 0
          const bActive = b.busy || b.status === "waiting-permission" || b.status === "waiting-question" ? 1 : 0
          if (aActive !== bActive) return bActive - aActive
          return (b.updated || b.created || 0) - (a.updated || a.created || 0)
        })

        const filters = [
          { id: "all", label: tr("overview.all", "全部"), count: all.length },
          { id: "busy", label: tr("overview.running", "运行中"), count: all.filter((s) => s.busy || s.status === "busy" || s.status === "waiting-permission" || s.status === "waiting-question").length },
          { id: "unread", label: tr("overview.attention", "需关注"), count: all.filter((s) => s.status === "waiting-permission" || s.status === "waiting-question" || s.status === "error").length },
        ]

        const rows = sessions.map((session) => {
          const active = session.busy || session.status === "waiting-permission" || session.status === "waiting-question"
          return ui.row(
            {
              key: session.id,
              gap: 10,
              align: "center",
              px: 10,
              py: 8,
              radius: 8,
              border: "border-weak",
              fill: "surface-1",
              hover: "surface-hover",
              onPress: () => openSession(session),
            },
            [
              ui.box({ w: 8, h: 8, radius: 4, fill: statusColor(session) }),
              ui.col({ grow: 1, minW: 0, gap: 2 }, [
                ui.row({ gap: 6, align: "center", minW: 0 }, [
                  ui.text(session.title || tr("overview.untitled", "未命名会话"), {
                    size: 13,
                    weight: "medium",
                    color: "text-strong",
                    truncate: true,
                    grow: 1,
                  }),
                  active ? ui.badge({ text: statusLabel(session) }) : null,
                ]),
                ui.text(session.directory || "", {
                  size: 11,
                  color: "text-weaker",
                  truncate: true,
                  mono: true,
                }),
              ]),
              ui.button({
                text: tr("overview.open", "打开"),
                size: "small",
                variant: "outline",
                onPress: () => openSession(session),
              }),
              ui.button({
                text: tr("overview.rename", "改名"),
                size: "small",
                variant: "ghost",
                onPress: () => void renameSession(session),
              }),
              ui.button({
                text: tr("overview.archive", "归档"),
                size: "small",
                variant: "ghost",
                onPress: () => void archiveSession(session),
              }),
              ui.button({
                text: tr("overview.delete", "删除"),
                size: "small",
                variant: "ghost",
                onPress: () => void deleteSession(session),
              }),
            ],
          )
        })

        return ui.col({ gap: 10, h: "full", minH: 0, p: 16 }, [
          ui.dialogHeader({
            title: tr("overview.title", "任务全览"),
            description: tr("overview.headerDescription", "在一个界面中搜索、打开和管理全部会话"),
            closeLabel: tr("overview.close", "关闭"),
          }),
          ui.row({ gap: 8, align: "center" }, [
            ui.field({
              key: "overview-search",
              editor: query,
              icon: "search",
              placeholder: tr("overview.search", "搜索会话标题、目录或 ID…"),
              clearable: true,
              grow: 1,
              focusDown: "overview-list",
            }),
            ui.button({
              text: tr("overview.refresh", "刷新"),
              size: "small",
              variant: "outline",
              onPress: () => tick.Fire(),
            }),
          ]),
          ui.row({ gap: 6, align: "center", wrap: true }, [
            ...filters.map((item) =>
              ui.button({
                key: item.id,
                text: item.label + " · " + item.count,
                size: "small",
                variant: filterMode === item.id ? "contrast" : "ghost",
                pressed: filterMode === item.id,
                onPress: () => filter.Fire(item.id),
              }),
            ),
            ui.spacer({}),
            ui.text(tr("overview.total", "共 {1} 个会话"), { size: 11, color: "text-weaker" }, sessions.length),
          ]),
          ui.col({ key: "overview-list", grow: 1, minH: 0, scrollY: true, gap: 6, pr: 4 }, rows.length
            ? rows
            : [
                ui.box({ pad: 24, center: true, fill: "surface-1", radius: 8 }, [
                  ui.text(tr("overview.empty", "没有匹配的会话"), { size: 13, color: "text-weak" }),
                ]),
              ]),
        ])
      })
    },
  })

  let sidebarLayout = false
  let overlayContribution

  const renderTopLeftIcon = (key) =>
    ui.iconButton({
      key,
      icon: "sessions-stack",
      help: tr("overview.title", "任务全览"),
      variant: "ghost",
      size: "large",
      onPress: open,
    })

  // The sidebar layout renders sidebar.header; the top-tabs layout does not.
  // Sidebar keeps the top-left titlebar icon next to the sidebar toggle.
  // Top-tabs has no free titlebar slot, so it replaces the search icon in
  // place (the overview dialog itself has session search) rather than
  // covering the automations or update controls.
  ctx.AddSlot({
    id: "overview-sidebar-probe",
    at: "sidebar.header",
    order: 0,
    render: () => {
      if (!sidebarLayout) {
        sidebarLayout = true
        try {
          overlayContribution?.Refresh()
        } catch {}
      }
      return null
    },
  })

  overlayContribution = ctx.AddSlot({
    id: "overview-overlay",
    at: "window.overlay",
    order: 10,
    render: () => {
      if (sidebarLayout) {
        return ui.box({ key: "overview-overlay-box", pin: { left: 98, top: 8 } }, [
          renderTopLeftIcon("overview-overlay-icon"),
        ])
      }
      return ui.box(
        {
          key: "overview-overlay-search-replace",
          pin: { left: 52, top: 8 },
          w: 40,
          h: 28,
          center: true,
          radius: 6,
          fill: "bg-weak",
          role: "button",
          label: tr("overview.title", "任务全览"),
          help: tr("overview.title", "任务全览"),
          cursor: "pointer",
          hover: "surface-hover",
          press: "surface-press",
          onPress: open,
        },
        [ui.icon("sessions-stack", { size: 16, color: "icon-weak" })],
      )
    },
  })

  ctx.AddCommand({
    id: "open",
    title: tr("overview.command", "任务全览：管理全部会话"),
    description: tr("overview.commandDescription", "在一个列表中查看、切换和管理全部会话"),
    keywords: "session overview tasks 任务 全览 会话 首页",
    section: "navigation",
    bind: "alt+home",
    run: open,
  })
})
