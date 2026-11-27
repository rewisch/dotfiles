--- Rendered HTML preview: headless Chromium takes a screenshot of the page at the
--- exact pixel size of the preview pane, which is then shown through yazi's image
--- adapter (sixel in foot). Resizing the pane renders a new, matching screenshot.
---
--- The pane size is capped by `max_width`/`max_height` in the [preview] section of
--- yazi.toml, so those need to be at least as large as the pane to fill it.
---
--- Args (set in yazi.toml, e.g. `run = "html --online --width=800"`):
---   --online    allow the page to load network resources (default: blocked)
---   --width=N   minimum viewport width in CSS pixels (default: 480); wider panes
---               get a wider viewport, narrower ones a scaled-down page

local M = {}

local TIMEOUT = 15 -- seconds before a render is given up
local PROFILE = "html-profile"

-- The real binary: /usr/bin/chromium is a launcher that appends
-- ~/.config/chromium-flags.conf (extensions, Wayland), which only slows headless down.
local function chromium()
	local bin = "/usr/lib/chromium/chromium"
	return fs.cha(Url(bin)) and bin or "chromium"
end

local function file_url(path)
	return "file://" .. (path:gsub("[^%w/%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- Screenshot size in pixels (pw x ph), and the viewport (w x h CSS pixels at `scale`) producing it
local function geometry(job)
	local min_w = tonumber(job.args.width) or 480
	local cw, ch = rt.term.cell_size()
	if not cw or not ch or cw <= 0 or job.area.w <= 0 then
		local w, h = rt.preview.max_width, rt.preview.max_height
		return { pw = w, ph = h, w = w, h = h, scale = 1 }
	end

	local pw = math.min(math.floor(job.area.w * cw), rt.preview.max_width)
	local ph = math.min(math.floor(job.area.h * ch), rt.preview.max_height)
	-- A cell is ~10px wide at 1x with a 16px font, so cw / 10 makes the page's text about terminal-sized
	local w = math.max(min_w, math.floor(pw / (cw / 10)))
	local scale = pw / w
	return { pw = pw, ph = ph, w = w, h = math.floor(ph / scale), scale = scale }
end

-- A cancelled preview kills Chromium without cleaning up, so collect what earlier renders left behind
local function sweep(dir)
	for _, f in ipairs(fs.read_dir(dir, { glob = "*." .. PROFILE, resolve = false }) or {}) do
		local born = tonumber(tostring(f.url):match("%.(%d+)%." .. PROFILE .. "$"))
		if born and os.time() - born > TIMEOUT * 2 then
			fs.remove("dir_all", f.url)
		end
	end
end

local function render(job, cache, geo)
	-- A profile per render: headless instances sharing one profile refuse to run concurrently
	local profile = Url(string.format("%s.%d.%s", cache, os.time(), PROFILE))
	local shot = profile:join("shot.png")
	if cache.parent then
		sweep(cache.parent)
	end

	-- stylua: ignore
	local cmd = Command(chromium()):arg {
		"--headless", "--disable-gpu", "--hide-scrollbars",
		"--no-first-run", "--no-default-browser-check",
		"--disable-extensions", "--disable-sync", "--disable-background-networking",
		"--user-data-dir=" .. tostring(profile),
		"--window-size=" .. geo.w .. "," .. geo.h,
		"--force-device-scale-factor=" .. string.format("%.4f", geo.scale),
		"--virtual-time-budget=2000",
		"--screenshot=" .. tostring(shot),
	}
	if not job.args.online then
		-- Dead proxy for everything incl. loopback: hovering a file must not phone home
		cmd = cmd:arg { "--proxy-server=http://127.0.0.1:9", "--proxy-bypass-list=<-loopback>" }
	end

	local child, err = cmd:arg(file_url(tostring(job.file.path))):spawn()
	if not child then
		return Err("Failed to start `chromium`, error: %s", err)
	end

	local status
	for _ = 1, TIMEOUT / 0.05 do
		status, err = child:try_wait()
		if status or err then
			break
		end
		ya.sleep(0.05)
	end

	if not status then
		child:start_kill()
		err = Err("Error while running `chromium`: %s", err or "timed out")
	elseif not status.success then
		err = Err("`chromium` exited with error code: %s", status.code)
	else
		local ok, e = fs.rename(shot, cache)
		err = not ok and Err("Failed to store the screenshot: %s", e) or nil
	end

	fs.remove("dir_all", profile)
	return err
end

function M:peek(job)
	local start, base = os.clock(), ya.file_cache(job)
	if not base then
		return
	end

	-- Not a preloader on purpose: that would run Chromium for every HTML file of a directory
	local geo = geometry(job)
	local cache = Url(string.format("%s-%dx%d", base, geo.pw, geo.ph))
	if not fs.cha(cache) then
		local err = render(job, cache, geo)
		if err then
			return ya.preview_widget(job, err)
		end
	end

	ya.sleep(math.max(0, rt.preview.image_delay / 1000 + start - os.clock()))

	local _, err = ya.image_show(cache, job.area)
	ya.preview_widget(job, err)
end

function M:seek() end

return M
