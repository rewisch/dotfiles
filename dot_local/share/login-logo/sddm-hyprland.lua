-- Hyprland config for the SDDM login screen: Omarchy's stock greeter config
-- plus our keyboard layout, which the stock one leaves at the US default.
-- Keep the layout in line with ~/.config/hypr/input.lua.
dofile("/usr/share/sddm/hyprland.lua")

hl.config({
  input = {
    kb_layout = "ch",
    kb_variant = "de",
  },
})
