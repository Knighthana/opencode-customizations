/**
 * enter-newline — OpenCode Desktop (Rune / Psychoscript) window plugin.
 *
 * Adds a rebindable "Insert newline" command (default Enter) to the composer.
 *
 * History: 2.3.0 also registered steer / queue / system-default send commands,
 * but their implementation called the app's built-in `prompt.submit*` commands
 * through `Commands.Run`. OpenCode Desktop 2.6.x only lets built-in plugins run
 * built-in commands (`Commands.Run` fails for installed/user plugins), and the
 * Composer service has no submit-with-delivery method. Those commands therefore
 * could not work on Desktop 2.6.1 / 2.6.3. 2.4.0 removes them and lets Desktop's
 * native Ctrl/Cmd+Enter and Alt+Enter handle delivery; see README.md for the
 * supported configuration combinations on 2.6.1 and 2.6.3.
 */

const plugin = require("@opencode/plugin")

module.exports = plugin.defineWindow((ctx) => {
  const Composer = ctx.GetService("Composer")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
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
})
