-- Rice layer: fancy look, every piece toggleable.
-- Settings come from ~/.config/rice/rice.json via ~/.local/bin/rice (or the
-- Rice dialog, SUPER+ALT+R), rendered to ~/.config/rice/generated/hypr.lua.
-- To revert everything: `rice set enabled off`, or comment out
-- require("hypr.rice") in hyprland.lua.

local home = os.getenv("HOME")

-- The Rice dialog stays reachable even with every feature off.
o.bind("SUPER + ALT + R", "Rice settings", { panel = "rwietl.rice" })

local ok, r = pcall(dofile, home .. "/.config/rice/generated/hypr.lua")
if not ok or type(r) ~= "table" then return end

local function on(name) return r[name] and r[name].on end

-- Theme colors, read on every load so `omarchy theme set` repaints the rice.
local function theme_colors()
  local c = {}
  local f = io.open(home .. "/.local/state/omarchy/current/theme/colors.toml")
  if not f then return c end
  for line in f:lines() do
    local k, v = line:match('^%s*([%w_]+)%s*=%s*"#(%x%x%x%x%x%x)"')
    if k then c[k] = v end
  end
  f:close()
  return c
end
local tc = theme_colors()
local accent = tc.accent or tc.color4 or "ffffff"

-- Gradient partners for the accent. Themes name colors either color0..15 or
-- red/blue/cyan/..., so try both and skip repeats of the accent.
local partners = {}
for _, k in ipairs({ "color5", "magenta", "color2", "blue", "color6", "cyan", "green", "color3", "red", "yellow" }) do
  local v = tc[k]
  if v and v:lower() ~= accent:lower() and not partners[v:lower()] then
    partners[#partners + 1] = v
    partners[v:lower()] = true
  end
end
local partner1, partner2 = partners[1] or accent, partners[2] or partners[1] or accent

local function hex_alpha(pct) return string.format("%02x", math.floor(math.max(0, math.min(100, pct)) * 2.55 + 0.5)) end

-- Windows ---------------------------------------------------------------------

if on("corners") then
  hl.config({
    decoration = { rounding = r.corners.radius, rounding_power = 2.5 },
    group = { groupbar = { rounding = math.min(r.corners.radius, 10), gradient_rounding = math.min(r.corners.radius, 10) } },
  })
end

if on("gaps") then
  hl.config({ general = { gaps_in = r.gaps.inner, gaps_out = r.gaps.outer } })
end

if on("border") then
  local b, d = partner1, partner2
  hl.config({
    general = {
      border_size = r.border.width,
      resize_on_border = true,
      col = {
        active_border = {
          colors = { "rgba(" .. accent .. "ff)", "rgba(" .. b .. "ff)", "rgba(" .. d .. "ff)", "rgba(" .. accent .. "ff)" },
          angle = 45,
        },
      },
    },
  })
  if r.border.spin then
    hl.animation({ leaf = "borderangle", enabled = true, speed = r.border.seconds * 10, bezier = "linear", style = "loop" })
  end
end

if on("glow") then
  local glow = r.glow.accent
  hl.config({
    decoration = {
      shadow = {
        enabled = true,
        range = r.glow.size,
        render_power = glow and 2 or 3,
        offset = glow and "0 0" or "0 6",
        color = "rgba(" .. (glow and accent or "000000") .. hex_alpha(r.glow.intensity * (glow and 1 or 1.4)) .. ")",
        color_inactive = "rgba(000000" .. hex_alpha(r.glow.intensity) .. ")",
      },
    },
  })
end

if on("blur") then
  hl.config({
    decoration = {
      blur = {
        enabled = true,
        size = r.blur.size,
        passes = r.blur.passes,
        noise = 0.02,
        contrast = 1.05,
        brightness = 0.9,
        vibrancy = 0.2,
        popups = true,
        new_optimizations = true,
      },
    },
  })
  if r.blur.shell then
    hl.layer_rule({ match = { namespace = "^(omarchy-bar|omarchy-menu|omarchy-clipboard|omarchy-emojis|omarchy-notifications.*|rwietl-overview)$" }, blur = true, ignore_alpha = 0.1 })
  end
end

if on("focus") then
  hl.config({
    decoration = {
      inactive_opacity = r.focus.opacity / 100,
      dim_inactive = r.focus.dim > 0,
      dim_strength = r.focus.dim / 100,
    },
  })
  hl.animation({ leaf = "fadeDim", enabled = true, speed = 4, bezier = "easeOutQuint" })
end

-- Motion ----------------------------------------------------------------------

if on("bounce") then
  local s = r.bounce.speed / 100
  hl.curve("riceOvershot", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.08 } } })
  hl.curve("riceOut", { type = "bezier", points = { { 0.36, 0 }, { 0.66, -0.56 } } })
  hl.curve("riceSnappy", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
  hl.animation({ leaf = "windows", enabled = true, speed = 4.5 / s, bezier = "riceOvershot" })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.5 / s, bezier = "riceOvershot", style = "popin 80%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 3 / s, bezier = "riceOut", style = "popin 80%" })
  hl.animation({ leaf = "windowsMove", enabled = true, speed = 4 / s, bezier = "riceSnappy", style = "slide" })
end

if on("workspaces") then
  hl.curve("riceWorkspace", { type = "bezier", points = { { 0.22, 1 }, { 0.36, 1 } } })
  local style = r.workspaces.style
  if style == "slidefade" or style == "slidefadevert" then style = style .. " 15%" end
  hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "riceWorkspace", style = style })
  hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 5, bezier = "riceWorkspace", style = "slidevert" })
end

-- Terminal --------------------------------------------------------------------

if on("visualizer") then
  o.bind("SUPER + ALT + V", "Audio visualizer", "omarchy-launch-tui cava -p " .. home .. "/.config/rice/generated/cava.conf")
end

-- Desktop ---------------------------------------------------------------------

if on("overview") then
  o.bind("SUPER + ALT + O", "Workspace overview", home .. "/.local/bin/rice-overview")
  o.bind("SUPER + ALT + 0", "Workspace overview", home .. "/.local/bin/rice-overview")
end
