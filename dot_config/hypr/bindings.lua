-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- Home Assistant panel (rewisch.homeassistant plugin)
o.bind("SUPER + SHIFT + H", "Home Assistant", "omarchy-shell rewisch.homeassistant toggle")

-- Tmux keybindings viewer: show tmux's real default bindings instead of
-- Omarchy's stock list (which unbinds the defaults first).
hl.unbind("SUPER + ALT + K")
o.bind("SUPER + ALT + K", "Tmux keybindings", "tmux-keybindings")

-- Proton Mail webapp (same launcher the installed Protonmail.desktop uses).
-- SUPER+SHIFT+M was Music (Spotify) by default; unbind it first.
-- Focus the existing app window (matched by its window class, not the title, so a
-- Proton Mail tab in a regular Chromium window doesn't get focused instead) or launch it.
hl.unbind("SUPER + SHIFT + M")
o.bind("SUPER + SHIFT + M", "Proton Mail",
  "omarchy-launch-or-focus-webapp 'chrome-mail.proton.me__-Default' 'https://mail.proton.me'")

-- Proton VPN connect/disconnect via the app's tray menu (starts the app if needed).
o.bind("SUPER + SHIFT + V", "Proton VPN toggle", os.getenv("HOME") .. "/.local/bin/protonvpn-toggle")

-- Galaxy Buds connect/disconnect (pulls them over from the phone and hands them back).
o.bind("SUPER + SHIFT + K", "Kopfhörer toggle", os.getenv("HOME") .. "/.local/bin/buds-toggle")

-- Dictation toggle on SUPER+D instead of Omarchy's ALT+SPACE (backend npu-dictate = whisper on the NPU).
-- Guarded like Omarchy's own dictation keys, so it is only bound while a backend is installed.
if o.dictation_installed() then
  hl.unbind("ALT + SPACE")
  -- Omarchy also binds push-to-talk on holding Right Alt; on the ch layout that is
  -- AltGr (@ # | [ ] { }), so a short pause before the second key started dictation.
  hl.unbind("ALT + Alt_R")
  hl.unbind("ISO_Level3_Shift")
  o.bind("SUPER + D", "Toggle dictation", "omarchy-dictation toggle")
end
