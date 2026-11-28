local mp = require("mp")
local input = require("mp.input")
local assdraw = require("mp.assdraw")
local utils = require("mp.utils")

local function load_preferences()
    local ffi = require("ffi")

    ffi.cdef[[
        int __stdcall MultiByteToWideChar(unsigned int code_page, unsigned long flags,
            const char *text, int length, wchar_t *wide, int capacity);
        unsigned int __stdcall GetPrivateProfileIntW(const wchar_t *section, const wchar_t *key,
            int fallback, const wchar_t *filename);
        int __stdcall WritePrivateProfileStringW(const wchar_t *section, const wchar_t *key,
            const wchar_t *value, const wchar_t *filename);
    ]]

    local win = ffi.load("kernel32")
    local function wide(text)
        local length = win.MultiByteToWideChar(65001, 0, text, -1, nil, 0)
        assert(length > 0, "Could not encode the player settings path")
        local buffer = ffi.new("wchar_t[?]", length)
        win.MultiByteToWideChar(65001, 0, text, -1, buffer, length)
        return buffer
    end

    local path = mp.command_native({"expand-path", "~~/player-settings.ini"})
    local filename = wide(utils.join_path(utils.getcwd(), path):gsub("/", "\\"))
    local section = wide("Playback")
    local keys = {skip = wide("SkipSeconds"), scale = wide("InterfaceScale")}

    local preferences = {scale_min = 50, scale_max = 150, scale_step = 5}
    local skip = win.GetPrivateProfileIntW(section, keys.skip, 10, filename)
    local scale = win.GetPrivateProfileIntW(section, keys.scale, 100, filename)
    preferences.skip = skip == 5 and 5 or 10
    if scale < preferences.scale_min or scale > preferences.scale_max then scale = 100 end
    preferences.scale = math.floor(scale / preferences.scale_step + 0.5) * preferences.scale_step

    function preferences.save(key)
        local saved = win.WritePrivateProfileStringW(section, keys[key], wide(tostring(preferences[key])), filename) ~= 0
        if not saved then
            mp.msg.warn("Could not save " .. key .. " to the player settings file")
            mp.osd_message("Could not save player settings.", 3)
        end
    end

    return preferences
end

local preferences = load_preferences()

local overlay = mp.create_osd_overlay("ass-events")
local color = {white = "FAF7F4", soft = "E8DDD1", accent = "D8DEFC", shadow = "120D09", panel = "211C19"}
local font = "Trebuchet MS"
local icon_sizes = {play = 32, pause = 32, back = 31, forward = 31}
local control_sections = {"player-bottom", "player-open", "player-system", "player-settings-button", "player-settings"}
local state = {
    idle = true, paused = false, fullscreen = false, maximized = false,
    opacity = 1, reveal_until = 0, menu = false, volume = 100, mute = false,
}
local layout, active_areas = {}, {}
local events, previous_frame = {}, nil
local subtitle_offset = 0

local function clamp(value, first, last)
    return math.min(last, math.max(first, value))
end

local function style(tint, opacity)
    local alpha = math.floor(255 * (1 - clamp(opacity * state.opacity, 0, 1)) + 0.5)
    return string.format("\\1c&H%s&\\1a&H%02X&", tint, alpha)
end

local function shape(path, tint, opacity, drawing_scale)
    events[#events + 1] = "{\\an7\\pos(0,0)\\bord0\\shad0\\blur0\\p" .. (drawing_scale or 1) ..
        style(tint, opacity) .. "}" .. path
end

local function rect(x, y, w, h, tint, opacity)
    if w <= 0 or h <= 0 then return end
    shape(string.format("m %.1f %.1f l %.1f %.1f %.1f %.1f %.1f %.1f",
        x, y, x + w, y, x + w, y + h, x, y + h), tint, opacity)
end

local function circle(x, y, radius, tint, opacity)
    local c = radius * 0.5523
    shape(string.format(
        "m %.1f %.1f b %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f " ..
        "%.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f",
        x + radius, y, x + radius, y + c, x + c, y + radius, x, y + radius,
        x - c, y + radius, x - radius, y + c, x - radius, y,
        x - radius, y - c, x - c, y - radius, x, y - radius,
        x + c, y - radius, x + radius, y - c, x + radius, y), tint, opacity)
end

local function rounded_rect(x, y, w, h, radius, tint, opacity)
    local path = assdraw.ass_new()
    path:round_rect_cw(x, y, x + w, y + h, radius)
    shape(path.text, tint, opacity, path.scale)
end

local function text(value, x, y, size, anchor, tint, opacity, right)
    local clip = right and string.format("\\clip(0,0,%d,%d)", right, layout.h) or ""
    events[#events + 1] = string.format(
        "{\\an%d\\pos(%.1f,%.1f)\\fn%s\\fs%.1f\\q2\\bord0\\shad0%s%s}%s",
        anchor, x, y, font, size, clip, style(tint, opacity), mp.command_native({"escape-ass", value}))
end

local function icon(name, x, y, size)
    local function polygon(points, opacity)
        local path = {}
        for i = 1, #points, 2 do
            path[#path + 1] = string.format("%.1f %.1f", x + points[i] * size, y + points[i + 1] * size)
        end
        shape("m " .. path[1] .. " l " .. table.concat(path, " ", 2), color.white, opacity or 1)
    end
    local function stroke(x1, y1, x2, y2, width)
        local length = math.sqrt((x2 - x1)^2 + (y2 - y1)^2)
        local dx, dy = -(y2 - y1) * width / (2 * length), (x2 - x1) * width / (2 * length)
        polygon({x1 + dx, y1 + dy, x2 + dx, y2 + dy, x2 - dx, y2 - dy, x1 - dx, y1 - dy})
    end
    local function arc(cx, cy, radius, first, last, thickness, direction)
        local points = {}
        local segments = math.ceil(math.abs(last - first) / 14)
        local function point(index, r)
            local angle = math.rad(first + (last - first) * index / segments)
            points[#points + 1] = direction * (cx + r * math.cos(angle))
            points[#points + 1] = cy + r * math.sin(angle)
        end
        for i = 0, segments do point(i, radius + thickness / 2) end
        for i = segments, 0, -1 do point(i, radius - thickness / 2) end
        polygon(points)
    end
    if name == "play" then
        polygon({-0.28,-0.46, 0.44,0, -0.28,0.46})
    elseif name == "pause" then
        polygon({-0.34,-0.43, -0.12,-0.43, -0.12,0.43, -0.34,0.43})
        polygon({0.12,-0.43, 0.34,-0.43, 0.34,0.43, 0.12,0.43})
    elseif name == "back" or name == "forward" then
        local direction = name == "back" and -1 or 1
        local radius, finish, weight = 0.37, 318, 0.066
        local angle = math.rad(finish)
        local nx, ny = math.cos(angle), math.sin(angle)
        local tx, ty = -ny, nx
        local tip_x, tip_y = nx * radius + tx * 0.08, ny * radius + ty * 0.08
        arc(0, 0, radius, 35, finish, weight, direction)
        stroke(nx * radius * direction, ny * radius, tip_x * direction, tip_y, weight)
        for _, side in ipairs({-1, 1}) do
            local tail_x = tip_x - tx * 0.18 + side * nx * 0.11
            local tail_y = tip_y - ty * 0.18 + side * ny * 0.11
            stroke(tail_x * direction, tail_y, tip_x * direction, tip_y, weight)
        end
        text(tostring(preferences.skip), x, y + 0.025 * size, size * 0.47, 5, color.white, 1)
    elseif name == "volume" or name == "mute" then
        polygon({-0.47,-0.14, -0.31,-0.14, -0.10,-0.34, -0.10,0.34, -0.31,0.14, -0.47,0.14})
        if name == "mute" then
            stroke(0.08, -0.13, 0.35, 0.13, 0.07)
            stroke(0.35, -0.13, 0.08, 0.13, 0.07)
        else
            for band = 1, math.ceil(clamp(state.volume, 0, 100) * 3 / 100) do
                arc(-0.055, 0, 0.09 + band * 0.14, -39, 39, 0.06, 1)
            end
        end
    elseif name == "settings" then
        arc(0, 0, 0.32, 0, 360, 0.075, 1)
        for tooth = 0, 7 do
            local angle = math.pi * tooth / 4
            local dx, dy = math.cos(angle), math.sin(angle)
            stroke(dx * 0.32, dy * 0.32, dx * 0.46, dy * 0.46, 0.115)
        end
        arc(0, 0, 0.13, 0, 360, 0.065, 1)
    elseif name == "tracks" then
        stroke(-0.44, -0.30, 0.44, -0.30, 0.07)
        stroke(-0.44, -0.28, -0.44, 0.28, 0.07)
        stroke(0.44, -0.28, 0.44, 0.28, 0.07)
        stroke(-0.44, 0.30, 0.44, 0.30, 0.07)
        stroke(-0.26, 0.10, -0.05, 0.10, 0.07)
        stroke(0.05, 0.10, 0.26, 0.10, 0.07)
    elseif name == "fullscreen" or name == "restore" then
        for _, dx in ipairs({-1, 1}) do
            for _, dy in ipairs({-1, 1}) do
                local outer = name == "fullscreen" and 0.40 or 0.16
                local inner = name == "fullscreen" and 0.15 or 0.41
                stroke(dx * outer, dy * outer, dx * inner, dy * outer, 0.075)
                stroke(dx * outer, dy * outer, dx * outer, dy * inner, 0.075)
            end
        end
    elseif name == "folder" then
        polygon({-0.48,-0.30, -0.12,-0.30, 0,-0.18, 0.43,-0.18, 0.43,0.31, -0.48,0.31}, 0.30)
        stroke(-0.48, -0.30, -0.12, -0.30, 0.07)
        stroke(-0.12, -0.30, 0, -0.18, 0.07)
        stroke(0, -0.18, 0.43, -0.18, 0.07)
        stroke(0.43, -0.18, 0.43, 0.31, 0.07)
        stroke(0.43, 0.31, -0.48, 0.31, 0.07)
        stroke(-0.48, 0.31, -0.48, -0.30, 0.07)
    elseif name == "minimize" then
        stroke(-0.30, 0.12, 0.30, 0.12, 0.075)
    elseif name == "maximize" then
        stroke(-0.30, -0.30, 0.30, -0.30, 0.075)
        stroke(-0.30, 0.30, 0.30, 0.30, 0.075)
        stroke(-0.30, -0.30, -0.30, 0.30, 0.075)
        stroke(0.30, -0.30, 0.30, 0.30, 0.075)
    elseif name == "close" then
        stroke(-0.28, -0.28, 0.28, 0.28, 0.075)
        stroke(0.28, -0.28, -0.28, 0.28, 0.075)
    end
end

local function reveal()
    state.reveal_until = mp.get_time() + 2.2
end

local function toggle_pause()
    if not state.idle and not state.settings then mp.commandv("cycle", "pause") end
    reveal()
end

local function seek(seconds)
    if not state.idle then mp.commandv("no-osd", "seek", seconds, "relative+exact") end
    reveal()
end

local function change_volume(step)
    if not state.settings then mp.commandv("no-osd", "add", "volume", step) end
    reveal()
end

local function toggle_mute()
    if not state.settings then mp.commandv("no-osd", "cycle", "mute") end
    reveal()
end

local function fullscreen()
    mp.commandv("cycle", "fullscreen")
    reveal()
end

local function track_menu()
    if state.idle or state.menu or state.settings then return end
    local names, choices = {}, {}
    for _, kind in ipairs({"audio", "sub"}) do
        local prefix = kind == "audio" and "Audio" or "Subtitles"
        local property = kind == "audio" and "aid" or "sid"
        if kind == "sub" then
            local active = mp.get_property(property) == "no"
            names[#names + 1] = prefix .. "  /  Off" .. (active and "  (selected)" or "")
            choices[#choices + 1] = {property = property, id = "no"}
        end
        for _, track in ipairs(mp.get_property_native("track-list", {})) do
            if track.type == kind then
                local label = track.title or track.lang or ("Track " .. track.id)
                names[#names + 1] = prefix .. "  /  " .. label .. (track.selected and "  (selected)" or "")
                choices[#choices + 1] = {property = property, id = tostring(track.id)}
            end
        end
    end
    state.menu = true
    input.select({
        prompt = "Audio and subtitles",
        items = names,
        console_opt_overrides = {font_size = math.floor(21 * preferences.scale / 100 + 0.5), background_alpha = 65},
        submit = function(index)
            local choice = choices[index]
            if choice and not state.idle then mp.set_property(choice.property, choice.id) end
        end,
        closed = function()
            state.menu = false
            reveal()
        end,
    })
end

local function hit(box, x, y)
    return box and x >= box.x1 and x <= box.x2 and y >= box.y1 and y <= box.y2
end

local function box(x1, y1, x2, y2, action)
    return {x1 = x1, y1 = y1, x2 = x2, y2 = y2, action = action}
end

local function set_skip(seconds)
    if preferences.skip == seconds then return end
    preferences.skip = seconds
    preferences.save("skip")
end

local function set_scale(percent)
    local step = preferences.scale_step
    preferences.scale = clamp(math.floor(percent / step + 0.5) * step,
        preferences.scale_min, preferences.scale_max)
end

local function finish_scale_drag()
    if not state.scale_drag then return end
    state.scale_drag = nil
    if preferences.scale ~= state.scale_before_drag then preferences.save("scale") end
end

local function toggle_settings()
    if state.menu then return end
    finish_scale_drag()
    state.settings = not state.settings
    state.settings_focus = nil
    state.pressed, state.scrub, state.drag_volume = nil, nil, nil
    reveal()
end

local function move_focus()
    if not state.settings then return end
    state.settings_focus = state.settings_focus == "skip" and "scale" or "skip"
end

local function adjust_skip_or_setting(direction)
    if not state.settings then
        seek(direction * preferences.skip)
    elseif direction == -1 or direction == 1 then
        if state.settings_focus == "scale" then
            local old = preferences.scale
            set_scale(old + direction * preferences.scale_step)
            if preferences.scale ~= old then preferences.save("scale") end
        else
            state.settings_focus = "skip"
            set_skip(direction == -1 and 5 or 10)
        end
    end
end

local function button(name, x, y, width, action)
    local s = layout.s
    local area = box(x - width * s / 2, y - 19 * s, x + width * s / 2, y + 19 * s, action)
    layout.buttons[#layout.buttons + 1] = area
    if hit(area, state.x, state.y) then circle(x, y, 18 * s, color.white, 0.16) end
    icon(name, x, y, (icon_sizes[name] or 21) * s)
end

local function time_string(seconds)
    local whole = math.max(0, math.floor(seconds or 0))
    local hours, minutes = math.floor(whole / 3600), math.floor(whole / 60)
    if hours > 0 then return string.format("%d:%02d:%02d", hours, minutes % 60, whole % 60) end
    return string.format("%d:%02d", minutes, whole % 60)
end

local function open_file()
    mp.commandv("script-message", "open-video")
    reveal()
end

local function draw_idle()
    local w, h, s = layout.w, layout.h, layout.s
    local x, y = w / 2, h / 2
    local area = box(x - 105 * s, y - 68 * s, x + 105 * s, y + 36 * s, open_file)
    layout.open = area
    layout.buttons[#layout.buttons + 1] = area
    circle(x, y - 39 * s, 23 * s, color.white, hit(area, state.x, state.y) and 0.17 or 0.08)
    icon("folder", x, y - 39 * s, 26 * s)
    text("Open video", x, y + 1 * s, 25 * s, 5, color.white, 1)
    text("or drop a file here", x, y + 30 * s, 15 * s, 5, color.soft, 0.72)
end

local function draw_bar()
    local w, h, s = layout.w, layout.h, layout.s
    local edge, row, timeline_y = 35 * s, h - 33 * s, h - 66 * s
    local duration = mp.get_property_number("duration", 0)
    local current = mp.get_property_number("time-pos", 0)
    local position = state.scrub or clamp(duration > 0 and current / duration or 0, 0, 1)
    local start_y = math.max(0, h - 166 * s)
    local band = (h - start_y) / 60
    for i = 0, 59 do
        local first = math.floor(start_y + i * band + 0.5)
        local last = math.floor(start_y + (i + 1) * band + 0.5)
        rect(0, first, w, last - first, color.shadow, 0.79 * (i / 59)^1.28)
    end
    layout.bottom = box(edge - 20 * s, timeline_y - 16 * s, w - edge + 20 * s, h)
    layout.seek = duration > 0 and box(edge, timeline_y - 12 * s, w - edge, timeline_y + 11 * s) or nil
    text(mp.get_property("filename/no-ext", "Video"), edge, timeline_y - 27 * s,
        19 * s, 4, color.white, 1, w - edge - 126 * s)
    text(time_string(state.scrub and position * duration or current) .. "  /  " .. time_string(duration),
        w - edge, timeline_y - 25 * s, 15 * s, 6, color.soft, 1)
    local rail_width = w - 2 * edge
    rect(edge, timeline_y - s, rail_width, 2 * s, color.white, 0.35)
    rect(edge, timeline_y - s, rail_width * position, 2 * s, color.accent, 1)
    circle(edge + rail_width * position, timeline_y,
        (state.scrub or hit(layout.seek, state.x, state.y)) and 5.5 * s or 3.6 * s, color.accent, 1)
    button("back", w / 2 - 53 * s, row, 42, function() seek(-preferences.skip) end)
    button(state.paused and "play" or "pause", w / 2, row, 46, toggle_pause)
    button("forward", w / 2 + 53 * s, row, 42, function() seek(preferences.skip) end)
    button(state.fullscreen and "restore" or "fullscreen", w - edge - 11 * s, row, 38, fullscreen)
    button("tracks", w - edge - 55 * s, row, 38, track_menu)
    local slider_units = clamp((w / s - 505) / 2, 0, 60)
    local slider_width = slider_units >= 24 and slider_units * s or 0
    local slider_x = w - edge - 84 * s - slider_width
    button(state.mute and "mute" or "volume", slider_x - 19 * s, row, 35, toggle_mute)
    if slider_width > 0 then
        layout.volume = box(slider_x, row - 13 * s, slider_x + slider_width, row + 13 * s)
        local value = state.mute and 0 or clamp(state.volume / 100, 0, 1)
        rect(slider_x, row - s, slider_width, 2 * s, color.white, 0.30)
        rect(slider_x, row - s, slider_width * value, 2 * s, color.soft, 1)
        circle(slider_x + slider_width * value, row, 3 * s, color.white, 1)
    end
end

local function draw_top()
    local w, s = layout.w, layout.s
    local y = 25 * s
    if not state.idle then
        layout.open = box(8 * s, 4 * s, 97 * s, 46 * s)
        circle(31 * s, y, 18 * s, color.shadow, 0.58)
        button("folder", 31 * s, y, 44, open_file)
    end
    local settings_x = (state.idle and 31 or 73) * s
    layout.settings_button = box(settings_x - 20 * s, 4 * s, settings_x + 20 * s, 46 * s)
    circle(settings_x, y, 18 * s, color.shadow, 0.58)
    button("settings", settings_x, y, 40, toggle_settings)
    if state.fullscreen then return end
    layout.system = box(w - 136 * s, 4 * s, w - 7 * s, 46 * s)
    for index, name in ipairs({"minimize", state.maximized and "restore" or "maximize", "close"}) do
        local x = w - (4 - index) * 40 * s + 12 * s
        circle(x, y, 16 * s, color.shadow, 0.53)
        button(name, x, y, 39, function()
            if name == "close" then
                mp.commandv("quit")
            elseif name == "minimize" then
                mp.set_property_bool("window-minimized", true)
            else
                mp.commandv("cycle", "window-maximized")
            end
        end)
    end
end

local function draw_settings()
    local w, h = layout.w, layout.h
    local s = math.min(state.scale_drag or layout.s, w / 400, h / 242)
    local x, y = (w - 360 * s) / 2, (h - 200 * s) / 2
    local left, right = x + 23 * s, x + 337 * s
    layout.settings_panel = box(x, y, x + 360 * s, y + 200 * s)
    layout.settings_buttons = {}
    rect(0, 0, w, h, color.shadow, 0.25)
    rounded_rect(x, y, 360 * s, 200 * s, 17 * s, color.white, 0.32)
    rounded_rect(x + s, y + s, 358 * s, 198 * s, 16 * s, color.panel, 0.98)
    text("Settings", left, y + 30 * s, 22 * s, 4, color.white, 1)
    local close = box(right - 15 * s, y + 15 * s, right + 15 * s, y + 45 * s, toggle_settings)
    layout.settings_buttons[#layout.settings_buttons + 1] = close
    if hit(close, state.x, state.y) then circle(right, y + 30 * s, 14 * s, color.white, 0.17) end
    icon("close", right, y + 30 * s, 22 * s)
    rect(left, y + 57 * s, right - left, s, color.white, 0.17)
    text("Skip interval", left, y + 87 * s, 16 * s, 4, color.white, 1)
    for index, seconds in ipairs({5, 10}) do
        local bx = right - (3 - index) * 54 * s
        local selected = seconds == preferences.skip
        local area = box(bx, y + 72 * s, bx + 51 * s, y + 103 * s, function()
            state.settings_focus = "skip"
            set_skip(seconds)
        end)
        layout.settings_buttons[#layout.settings_buttons + 1] = area
        local tint = selected and color.accent or color.white
        local brightness = selected and 0.26 or 0.10
        if hit(area, state.x, state.y) then brightness = brightness + 0.14 end
        rounded_rect(bx, y + 72 * s, 51 * s, 31 * s, 8 * s, tint, brightness)
        if selected then
            rect(bx + 11 * s, y + 100 * s, 29 * s, s, color.accent,
                state.settings_focus == "skip" and 1 or 0.55)
        end
        text(seconds .. " s", bx + 25.5 * s, y + 87 * s, 15 * s, 5, color.white, 1)
    end
    text("UI size", left, y + 135 * s, 16 * s, 4, color.white, 1)
    text(preferences.scale .. "%", right, y + 135 * s, 16 * s, 6, color.accent, 1)
    local rail_y, low, high = y + 167 * s, left + 6 * s, right - 6 * s
    layout.scale = box(low, rail_y - 12 * s, high, rail_y + 12 * s)
    local fraction = (preferences.scale - preferences.scale_min) / (preferences.scale_max - preferences.scale_min)
    local thumb = low + (high - low) * fraction
    rect(low, rail_y - s, high - low, 2 * s, color.white, 0.34)
    rect(low, rail_y - s, thumb - low, 2 * s, color.accent, 1)
    if state.settings_focus == "scale" then circle(thumb, rail_y, 10 * s, color.accent, 0.28) end
    circle(thumb, rail_y, 5 * s, color.accent, 1)
end

local function control_area(name, area)
    if area and not state.menu then
        local previous = active_areas[name]
        if previous and previous.x1 == area.x1 and previous.y1 == area.y1
            and previous.x2 == area.x2 and previous.y2 == area.y2 then return end
        active_areas[name] = area
        mp.set_mouse_area(area.x1, area.y1, area.x2, area.y2, name)
        mp.enable_key_bindings(name, name == "player-settings" and "" or "allow-hide-cursor")
    elseif active_areas[name] then
        active_areas[name] = nil
        mp.disable_key_bindings(name)
    end
end

local function set_subtitle_offset(offset)
    if subtitle_offset == offset then return end
    subtitle_offset = offset
    mp.set_property_number("sub-margin-y-offset", offset)
end

local function tick()
    local w, h = mp.get_osd_size()
    if w < 1 or h < 1 then return end
    local mouse = mp.get_property_native("mouse-pos", {x = -1, y = -1, hover = false})
    local over = mouse.hover and (hit(layout.bottom, mouse.x, mouse.y) or
        hit(layout.system, mouse.x, mouse.y) or hit(layout.open, mouse.x, mouse.y) or
        hit(layout.settings_button, mouse.x, mouse.y))
    if mouse.hover and (mouse.x ~= state.x or mouse.y ~= state.y) then reveal() end
    state.x, state.y = mouse.x, mouse.y
    local awake = state.idle or state.paused or state.menu or state.settings or state.scrub ~= nil or state.drag_volume
        or over or mp.get_time() < state.reveal_until
    state.opacity = clamp(state.opacity + (awake and 0.20 or -0.13), 0, 1)
    if state.opacity == 0 then
        if previous_frame ~= nil then
            overlay:remove()
            previous_frame = nil
            set_subtitle_offset(0)
            for _, name in ipairs(control_sections) do control_area(name) end
        end
        return
    end
    local base_scale = clamp(math.min(w / 900, h / 520), 0.57, 1.85)
    local scale = math.min(base_scale * preferences.scale / 100, w / 500, h / 310)
    layout = {w = w, h = h, s = scale, buttons = {}}
    events = {}
    if state.idle then draw_idle() else draw_bar() end
    draw_top()
    if state.settings then draw_settings() end
    set_subtitle_offset(state.idle and 0 or math.floor(112 * layout.s * 720 / h))
    local frame = table.concat(events, "\n")
    if frame ~= previous_frame then
        overlay.res_x, overlay.res_y, overlay.data = w, h, frame
        overlay:update()
        previous_frame = frame
    end
    if state.settings then
        control_area("player-bottom")
        control_area("player-open")
        control_area("player-system")
        control_area("player-settings-button")
        control_area("player-settings", box(0, 0, w, h))
    else
        control_area("player-settings")
        control_area("player-bottom", layout.bottom)
        control_area("player-open", layout.open)
        control_area("player-system", layout.system)
        control_area("player-settings-button", state.idle and layout.settings_button)
    end
end

local function fraction(area, x)
    return clamp((x - area.x1) / (area.x2 - area.x1), 0, 1)
end

local function set_volume(x)
    if not layout.volume then return end
    mp.set_property_bool("mute", false)
    mp.set_property_number("volume", fraction(layout.volume, x) * 100)
end

local function set_scale_from_pointer(x)
    if not layout.scale then return end
    local minimum, maximum = preferences.scale_min, preferences.scale_max
    set_scale(minimum + fraction(layout.scale, x) * (maximum - minimum))
end

local function capture_button(buttons, x, y)
    for _, area in ipairs(buttons) do
        if hit(area, x, y) then return area end
    end
end

local function press()
    reveal()
    local x, y = mp.get_mouse_pos()
    if state.settings then
        if not layout.settings_panel then return end
        if hit(layout.scale, x, y) then
            state.settings_focus = "scale"
            -- Keep the rail geometry fixed until the new scale is released.
            state.scale_drag = layout.s
            state.scale_before_drag = preferences.scale
            set_scale_from_pointer(x)
        elseif not hit(layout.settings_panel, x, y) then
            toggle_settings()
        else
            state.pressed = capture_button(layout.settings_buttons, x, y)
        end
    elseif hit(layout.seek, x, y) then
        state.scrub = fraction(layout.seek, x)
    elseif hit(layout.volume, x, y) then
        state.drag_volume = true
        set_volume(x)
    else
        state.pressed = capture_button(layout.buttons or {}, x, y)
    end
end

local function release()
    reveal()
    local x, y = mp.get_mouse_pos()
    if state.scale_drag then
        set_scale_from_pointer(x)
        finish_scale_drag()
    elseif state.scrub and layout.seek then
        mp.commandv("no-osd", "seek", fraction(layout.seek, x) * 100, "absolute-percent+exact")
    elseif state.drag_volume then
        set_volume(x)
    elseif hit(state.pressed, x, y) then
        state.pressed.action()
    end
    state.scrub, state.drag_volume, state.pressed = nil, nil, nil
end

for _, name in ipairs(control_sections) do
    mp.set_key_bindings({
        {"MBTN_LEFT", function() press(); release() end, press, release},
        {"MOUSE_MOVE", function()
            local x = mp.get_mouse_pos()
            if state.scrub and layout.seek then state.scrub = fraction(layout.seek, x) end
            if state.drag_volume then set_volume(x) end
            if state.scale_drag then set_scale_from_pointer(x) end
        end},
        {"WHEEL_UP", function() change_volume(5) end},
        {"WHEEL_DOWN", function() change_volume(-5) end},
    }, name, "force")
end

mp.observe_property("idle-active", "bool", function(_, value)
    state.idle = value ~= false
    if state.idle then
        state.scrub, state.drag_volume, state.pressed = nil, nil, nil
        if state.menu then input.terminate() end
    end
    reveal()
end)
mp.observe_property("pause", "bool", function(_, value) state.paused = value; reveal() end)
mp.observe_property("fullscreen", "bool", function(_, value) state.fullscreen = value; reveal() end)
mp.observe_property("window-maximized", "bool", function(_, value) state.maximized = value; reveal() end)
mp.observe_property("volume", "number", function(_, value) state.volume = value or 100 end)
mp.observe_property("mute", "bool", function(_, value) state.mute = value end)
mp.register_script_message("player-pause", toggle_pause)
mp.register_script_message("player-seek", function(value) adjust_skip_or_setting(tonumber(value) or 0) end)
mp.register_script_message("player-volume", function(value) change_volume(tonumber(value) or 0) end)
mp.register_script_message("player-mute", toggle_mute)
mp.register_script_message("player-fullscreen", fullscreen)
mp.register_script_message("player-back", function()
    if state.settings then
        toggle_settings()
    elseif state.fullscreen then
        fullscreen()
    end
end)
mp.register_script_message("player-settings", toggle_settings)
mp.register_script_message("player-settings-focus", move_focus)
mp.register_event("shutdown", finish_scale_drag)
mp.register_script_message("player-tracks", track_menu)
mp.add_periodic_timer(1 / 30, tick)
