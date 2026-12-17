/**
 * enter-newline — OpenCode Desktop (Rune / Psychoscript) window plugin.
 *
 * Swaps the composer's Enter behaviour to the layout most chat apps call
 * "newline mode":
 *
 *   Enter          -> insert a newline
 *   Ctrl/Cmd+Enter -> send / queue / steer (configurable in Settings)
 *   Shift+Enter    -> insert a newline (the app's own shortcut, unchanged)
 *
 * While a turn is running, Desktop's follow-up behaviour setting controls the
 * normal submit and `prompt.submit.alternate` sends the opposite way. This
 * plugin adds a setting under Settings > General so Ctrl+Enter can always send
 * as an interjection (steer), always queue, or follow the system setting.
 */

const plugin = require("@opencode/plugin")
const ui = require("@opencode/ui")

module.exports = plugin.defineWindow((ctx) => {
  const Composer = ctx.GetService("Composer")
  const Commands = ctx.GetService("Commands")
  const Store = ctx.GetService("Store")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  // "steer" (default), "queue", "alternate", or "system"
  const submitMode = Store.Value("ctrlEnterMode", "steer")

  ctx.AddSettingsPage({
    id: "enter-newline",
    page: "general",
    title: tr("settings.section", "Enter Newline"),
    entries: [
      {
        id: "enter-newline-submit-mode",
        title: tr("settings.mode.title", "Ctrl+Enter 发送方式"),
        description: tr("settings.mode.description", "会话运行中按 Ctrl+Enter 发送后续消息时使用的投递方式。"),
        keywords: "enter newline ctrl enter submit steer queue followup 插话 引导 队列",
      },
    ],
    render: (view) =>
      view.Memo("enter-newline-settings", `${submitMode.Version()}:${I18n.Locale().id}`, () =>
        ui.settingsList(
          { key: "enter-newline-settings-list", title: tr("settings.section", "Enter Newline") },
          [
            ui.settingsRow(
              {
                id: "enter-newline-submit-mode",
                title: tr("settings.mode.title", "Ctrl+Enter 发送方式"),
                description: tr(
                  "settings.mode.description",
                  "会话运行中按 Ctrl+Enter 发送后续消息时使用的投递方式。",
                ),
              },
              ui.select({
                key: "enter-newline-submit-mode-select",
                value: submitMode.Get(),
                options: [
                  { value: "steer", label: tr("settings.mode.steer", "插话（引导当前轮次）") },
                  { value: "queue", label: tr("settings.mode.queue", "加入队列") },
                  { value: "alternate", label: tr("settings.mode.alternate", "跟随系统设置的反向方式") },
                  { value: "system", label: tr("settings.mode.system", "跟随系统设置") },
                ],
                onChange: (event) => {
                  const next = event && typeof event.value === "string" ? event.value : "steer"
                  if (next === "steer" || next === "queue" || next === "alternate" || next === "system") {
                    submitMode.Set(next)
                  }
                },
              }),
            ),
          ],
        ),
      ),
  })

  const runDelivery = (desired) => {
    const delivery = Composer.Delivery()
    let commandId = "prompt.submit"

    // Idle / first message: delivery is "send" (or unknown); no follow-up split.
    if (delivery && delivery !== "send") {
      if (desired === "alternate") {
        commandId = "prompt.submit.alternate"
      } else if (desired === "steer" || desired === "queue") {
        commandId = delivery === desired ? "prompt.submit" : "prompt.submit.alternate"
      } else {
        commandId = "prompt.submit"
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
    title: tr("command.newline", "Enter：插入换行"),
    description: tr("command.newline.description", "输入框内按 Enter 插入换行"),
    keywords: "newline enter composer 换行",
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
    id: "send",
    title: tr("command.send", "Ctrl+Enter：发送消息"),
    description: tr("command.send.description", "在输入框中按 Ctrl/Cmd+Enter 发送提示"),
    keywords: "send submit composer 发送 插话 引导 队列",
    section: "prompt",
    bind: "mod+enter",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false
      return runDelivery(submitMode.Get())
    },
  })

  ctx.AddCommand({
    id: "queue",
    title: tr("command.queue", "Alt+Enter：加入队列"),
    description: tr("command.queue.description", "在输入框中按 Alt+Enter 把后续消息加入队列"),
    keywords: "queue followup alt enter 加入队列 排队",
    section: "prompt",
    bind: "alt+enter",
    editable: true,
    hidden: true,
    run() {
      if (!guardComposer()) return false
      return runDelivery("queue")
    },
  })
})
