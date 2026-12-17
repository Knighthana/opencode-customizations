/**
 * session-directory — choose a new working directory for the current session.
 *
 * The app's move endpoint (/api/session/:id/move) keeps the conversation and
 * re-homes it on another project folder. This plugin exposes it as a visible
 * session header button and a command, especially useful when the original
 * project folder disappeared after a repository move.
 */

const plugin = require("@opencode/plugin")
const ui = require("@opencode/ui")

module.exports = plugin.defineWindow((ctx) => {
  const Sessions = ctx.GetService("Sessions")
  const Workspace = ctx.GetService("Workspace")
  const Server = ctx.GetService("Server")
  const Toast = ctx.GetService("Toast")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  const moveCurrent = async (sessionId) => {
    let session = null
    try {
      session = sessionId ? Sessions.Get(sessionId) : Sessions.Routed()
    } catch {}
    session = session || Sessions.Routed()
    if (!session) {
      Toast.Error(tr("directory.noSession", "没有打开的会话"))
      return
    }

    const target = await Workspace.PickDirectoryAsync({
      title: tr("directory.pickTitle", "选择另一个目录以继续此会话"),
    })
    if (!target) return

    try {
      const response = await Server.RequestAsync(
        "POST",
        "/api/session/" + encodeURIComponent(session.id) + "/move",
        { directory: target },
        { server: session.serverId || "local" },
      )
      if (!response.ok) {
        Toast.Error(
          tr("directory.failed", "移动会话失败"),
          response.text || response.error || "",
        )
        return
      }
      Toast.Success(tr("directory.moved", "会话工作目录已更改"), target)
    } catch (error) {
      Toast.Error(tr("directory.failed", "移动会话失败"), String(error?.message ?? error))
    }
  }

  ctx.AddSlot({
    id: "change-directory",
    at: "session.header",
    order: 50,
    render: (view, props) => {
      if (!props.sessionId) return null
      return ui.button({
        key: "change-directory-btn",
        text: tr("directory.button", "更改目录"),
        icon: "folder-open",
        size: "small",
        variant: "ghost",
        help: tr("directory.help", "将会话移动到另一个工作目录"),
        onPress: () => void moveCurrent(props.sessionId),
      })
    },
  })

  ctx.AddCommand({
    id: "move",
    title: tr("directory.command", "更改会话工作目录…"),
    description: tr("directory.commandDescription", "将会话移动到另一个目录"),
    keywords: "directory folder move working 目录 工作目录 移动",
    section: "session",
    bind: "mod+shift+d",
    requiresSession: true,
    run: () => void moveCurrent(),
  })
})
