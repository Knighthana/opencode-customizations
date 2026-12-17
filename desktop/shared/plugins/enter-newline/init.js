/**
 * enter-newline — OpenCode Desktop (Rune / Psychoscript) window plugin.
 *
 * Turns composer key handling into independently assignable functions:
 *
 *   insert newline              (default Enter)
 *   interject / steer a turn    (default Ctrl/Cmd+Enter)
 *   queue a follow-up           (default Alt+Enter)
 *   send with the system default (unbound by default)
 *
 * Each function is a command listed under Settings > Shortcuts (prompt
 * section), so the user can assign, change, or clear its key natively.
 * Titles intentionally avoid key names so a rebound function stays accurate.
 * Shift+Enter remains the app's own newline shortcut.
 */

const plugin = require("@opencode/plugin")

module.exports = plugin.defineWindow((ctx) => {
  const Composer = ctx.GetService("Composer")
  const Commands = ctx.GetService("Commands")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  const runDelivery = (desired) => {
    const delivery = Composer.Delivery()
    let commandId = "prompt.submit"

    // Idle / first message: delivery is "send" (or unknown); no follow-up split.
    if (delivery && delivery !== "send") {
      if (desired === "steer" || desired === "queue") {
        commandId = delivery === desired ? "prompt.submit" : "prompt.submit.alternate"
      }
    }

    if (Commands.Run(commandId)) return true
    if (commandId !== "prompt.submit" && Commands.Run("prompt.submit")) return true
    // Let the key fall through to the app's own handling rather than
    // swallowing it when no submit command is currently available.
    return false
  }

  const guardComposer = () => {
    if (!Composer.Active() || !Composer.Focused()) return false
    if (Composer.Composing()) return false
    if (Composer.Picker()) return false
    return true
  }

  ctx.AddCommand({
    id: "newline",
    title: tr("command.newline", "插入换行"),
    description: tr("command.newline.description", "在输入框中插入一个换行（默认 Enter）"),
    keywords: "newline enter line break composer 换行",
    section: "prompt",
    bind: "enter",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false

      Composer.InsertText("\n")
      return true
    },
  })

  ctx.AddCommand({
    id: "steer",
    title: tr("command.steer", "插话发送（引导当前轮次）"),
    description: tr("command.steer.description", "会话运行中把后续消息立即插话到当前轮次（默认 Ctrl+Enter）"),
    keywords: "steer interject followup send submit 插话 引导 发送",
    section: "prompt",
    bind: "mod+enter",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false
      return runDelivery("steer")
    },
  })

  ctx.AddCommand({
    id: "queue",
    title: tr("command.queue", "加入队列发送"),
    description: tr("command.queue.description", "会话运行中把后续消息加入队列，等当前轮次结束后发送（默认 Alt+Enter）"),
    keywords: "queue followup send submit 加入队列 排队 发送",
    section: "prompt",
    bind: "alt+enter",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false
      return runDelivery("queue")
    },
  })

  ctx.AddCommand({
    id: "system",
    title: tr("command.system", "跟随系统设置发送"),
    description: tr("command.system.description", "按「后续消息行为」系统设置发送（默认未分配按键）"),
    keywords: "system default followup send submit 跟随系统 发送",
    section: "prompt",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false
      return runDelivery("system")
    },
  })
})
