/**
 * composer-tab-lock — OpenCode Desktop (Rune / Psychoscript) window plugin.
 *
 * Desktop leaves plain Tab / Shift+Tab to Rune's focus traversal when the
 * composer's suggestion popup is closed, so one stray Tab moves focus out of
 * the prompt. This plugin registers an editable plugin command bound to both
 * keys; Rune routes focused text-field keys to the app before focus traversal,
 * and the composer handles its suggestion popup before plugin shortcuts, so
 * Tab still accepts completions when the popup is open. With no popup the
 * command returns true and swallows the key, keeping focus in the composer.
 */

const plugin = require("@opencode/plugin")

module.exports = plugin.defineWindow((ctx) => {
  const Composer = ctx.GetService("Composer")
  const I18n = ctx.GetService("I18n")

  const tr = (key, fallback) => {
    const value = I18n.T(key)
    return value && value !== key ? value : fallback
  }

  ctx.AddCommand({
    id: "hold-focus",
    title: tr("command.holdFocus", "保持输入框焦点"),
    description: tr(
      "command.holdFocus.description",
      "在输入框中吞掉 Tab / Shift+Tab，不让焦点跳到其他控件；补全弹层仍优先响应 Tab",
    ),
    keywords: "tab focus composer input lock keep 焦点 输入框 切换 快捷键",
    section: "prompt",
    bind: "tab, shift+tab",
    editable: true,
    hidden: true,
    run() {
      if (!Composer.Active() || !Composer.Focused()) return false
      if (Composer.Picker()) return false
      return true
    },
  })
})
