local mp = require("mp")
local input = require("mp.input")

local overlay = mp.create_osd_overlay("ass-events")
local color = {white = "FAF7F4", soft = "E8DDD1", accent = "D8DEFC", shadow = "120D09"}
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

local function shape(path, tint, opacity)
    events[#events + 1] = "{\\an7\\pos(0,0)\\bord0\\shad0\\blur0\\p1" ..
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

local function text(value, x, y, size, anchor, tint, opacity, right)
    local clip = right and string.format("\\clip(0,0,%d,%d)", right, layout.h) or ""
    events[#events + 1] = string.format(
        "{\\an%d\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%.1f\\q2\\bord0\\shad0%s%s}%s",
        anchor, x, y, size, clip, style(tint, opacity), mp.command_native({"escape-ass", value}))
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
    if name == "play" then
        polygon({-0.28,-0.46, 0.44,0, -0.28,0.46})
    elseif name == "pause" then
        polygon({-0.34,-0.43, -0.12,-0.43, -0.12,0.43, -0.34,0.43})
        polygon({0.12,-0.43, 0.34,-0.43, 0.34,0.43, 0.12,0.43})
    elseif name == "back" or name == "forward" then
        local d = name == "back" and -1 or 1
        stroke(-0.12*d, -0.42, 0.08*d, -0.21, 0.08)
        stroke(0.08*d, -0.21, -0.12*d, 0, 0.08)
        stroke(-0.36*d, -0.21, 0.08*d, -0.21, 0.08)
        text("10", x + 0.05 * size, y + 0.18 * size, size * 0.54, 5, color.white, 1)
    elseif name == "volume" or name == "mute" then
        polygon({-0.44,-0.15, -0.27,-0.15, -0.05,-0.35, -0.05,0.35, -0.27,0.15, -0.44,0.15})
        if name == "volume" then
            stroke(0.13, -0.18, 0.25, 0, 0.07)
            stroke(0.25, 0, 0.13, 0.18, 0.07)
            stroke(0.30, -0.30, 0.48, 0, 0.07)
            stroke(0.48, 0, 0.30, 0.30, 0.07)
        else
            stroke(0.12, -0.13, 0.39, 0.13, 0.07)
            stroke(0.39, -0.13, 0.12, 0.13, 0.07)
        end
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
    if not state.idle then mp.commandv("cycle", "pause") end
    reveal()
end

local function seek(seconds)
    if not state.idle then mp.commandv("no-osd", "seek", seconds, "relative+exact") end
    reveal()
end

local function change_volume(step)
    mp.commandv("no-osd", "add", "volume", step)
    reveal()
end

local function toggle_mute()
    mp.commandv("no-osd", "cycle", "mute")
    reveal()
end

local function fullscreen()
    mp.commandv("cycle", "fullscreen")
    reveal()
end

local function track_menu()
    if state.idle or state.menu then return end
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
        console_opt_overrides = {font_size = 21, background_alpha = 65},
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

local function button(name, x, y, width, action)
    local s = layout.s
    local area = box(x - width * s / 2, y - 19 * s, x + width * s / 2, y + 19 * s, action)
    layout.buttons[#layout.buttons + 1] = area
    if hit(area, state.x, state.y) then circle(x, y, 18 * s, color.white, 0.16) end
    icon(name, x, y, (name == "play" or name == "pause") and 27 * s or 21 * s)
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
    button(state.paused and "play" or "pause", edge + 15 * s, row, 37, toggle_pause)
    button("back", edge + 59 * s, row, 37, function() seek(-10) end)
    button("forward", edge + 102 * s, row, 37, function() seek(10) end)
    button(state.fullscreen and "restore" or "fullscreen", w - edge - 11 * s, row, 38, fullscreen)
    button("tracks", w - edge - 55 * s, row, 38, track_menu)
    local slider_width = w > 540 and 60 * s or 0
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
        layout.open = box(8 * s, 4 * s, 57 * s, 46 * s)
        circle(31 * s, y, 18 * s, color.shadow, 0.58)
        button("folder", 31 * s, y, 44, open_file)
    end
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

local function control_area(name, area)
    if area and not state.menu then
        local previous = active_areas[name]
        if previous and previous.x1 == area.x1 and previous.y1 == area.y1
            and previous.x2 == area.x2 and previous.y2 == area.y2 then return end
        active_areas[name] = area
        mp.set_mouse_area(area.x1, area.y1, area.x2, area.y2, name)
        mp.enable_key_bindings(name, "allow-hide-cursor")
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
        hit(layout.system, mouse.x, mouse.y) or hit(layout.open, mouse.x, mouse.y))
    if mouse.hover and (mouse.x ~= state.x or mouse.y ~= state.y) then reveal() end
    state.x, state.y = mouse.x, mouse.y
    local awake = state.idle or state.paused or state.menu or state.scrub ~= nil or state.drag_volume
        or over or mp.get_time() < state.reveal_until
    state.opacity = clamp(state.opacity + (awake and 0.20 or -0.13), 0, 1)
    if state.opacity == 0 then
        if previous_frame ~= nil then
            overlay:remove()
            previous_frame = nil
            set_subtitle_offset(0)
            for _, name in ipairs({"player-bottom", "player-open", "player-system"}) do
                control_area(name)
            end
        end
        return
    end
    layout = {w = w, h = h, s = clamp(math.min(w / 900, h / 520), 0.57, 1.85), buttons = {}}
    events = {}
    if state.idle then draw_idle() else draw_bar() end
    draw_top()
    set_subtitle_offset(state.idle and 0 or math.floor(112 * layout.s * 720 / h))
    local frame = table.concat(events, "\n")
    if frame ~= previous_frame then
        overlay.res_x, overlay.res_y, overlay.data = w, h, frame
        overlay:update()
        previous_frame = frame
    end
    control_area("player-bottom", layout.bottom)
    control_area("player-open", layout.open)
    control_area("player-system", layout.system)
end

local function fraction(area, x)
    return clamp((x - area.x1) / (area.x2 - area.x1), 0, 1)
end

local function set_volume(x)
    if not layout.volume then return end
    mp.set_property_bool("mute", false)
    mp.set_property_number("volume", fraction(layout.volume, x) * 100)
end

local function press()
    reveal()
    local x, y = mp.get_mouse_pos()
    if hit(layout.seek, x, y) then
        state.scrub = fraction(layout.seek, x)
    elseif hit(layout.volume, x, y) then
        state.drag_volume = true
        set_volume(x)
    else
        for _, area in ipairs(layout.buttons or {}) do
            if hit(area, x, y) then
                state.pressed = area
                break
            end
        end
    end
end

local function release()
    reveal()
    local x, y = mp.get_mouse_pos()
    if state.scrub and layout.seek then
        mp.commandv("no-osd", "seek", fraction(layout.seek, x) * 100, "absolute-percent+exact")
    elseif state.drag_volume then
        set_volume(x)
    elseif hit(state.pressed, x, y) then
        state.pressed.action()
    end
    state.scrub, state.drag_volume, state.pressed = nil, nil, nil
end

for _, name in ipairs({"player-bottom", "player-open", "player-system"}) do
    mp.set_key_bindings({
        {"MBTN_LEFT", function() press(); release() end, press, release},
        {"MOUSE_MOVE", function()
            local x = mp.get_mouse_pos()
            if state.scrub and layout.seek then state.scrub = fraction(layout.seek, x) end
            if state.drag_volume then set_volume(x) end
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
mp.register_script_message("player-seek", function(value) seek(tonumber(value) or 0) end)
mp.register_script_message("player-volume", function(value) change_volume(tonumber(value) or 0) end)
mp.register_script_message("player-mute", toggle_mute)
mp.register_script_message("player-fullscreen", fullscreen)
mp.register_script_message("player-exit-fullscreen", function()
    if state.fullscreen then fullscreen() end
end)
mp.register_script_message("player-tracks", track_menu)
mp.add_periodic_timer(1 / 30, tick)
