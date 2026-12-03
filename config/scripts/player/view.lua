local drawing = require("drawing")
local icons = require("icons")
local borders = require("borders")
local geometry = require("geometry")
local clamp, hit, box = geometry.clamp, geometry.hit, geometry.box
local color = drawing.color
local icon_sizes = {play = 32, pause = 32, back = 31, forward = 31}
local view = {}

local function time_string(seconds)
    local whole = math.max(0, math.floor(seconds or 0))
    local hours, minutes = math.floor(whole / 3600), math.floor(whole / 60)
    if hours > 0 then return string.format("%d:%02d:%02d", hours, minutes % 60, whole % 60) end
    return string.format("%d:%02d", minutes, whole % 60)
end

function view.render(w, h, state, preferences)
    local base_scale = clamp(math.min(w / 900, h / 520), 0.57, 1.85)
    local scale = math.min(base_scale * preferences.scale / 100, w / 500, h / 310)
    local layout = {w = w, h = h, s = scale, buttons = {}}
    local canvas = drawing.new(state.opacity, h)
    local rect, circle, text, rounded_rect = canvas.rect, canvas.circle, canvas.text, canvas.rounded_rect
    local shadow = not state.idle and borders[preferences.border].color == "#000000" and "000000" or color.shadow

    local function icon(name, x, y, size)
        icons.draw(canvas, name, x, y, size, state, preferences.skip)
    end

    local function button(name, x, y, width, action)
        local s = layout.s
        local area = box(x - width * s / 2, y - 19 * s, x + width * s / 2, y + 19 * s, action)
        layout.buttons[#layout.buttons + 1] = area
        if hit(area, state.x, state.y) then circle(x, y, 18 * s, color.white, 0.16) end
        icon(name, x, y, (icon_sizes[name] or 21) * s)
    end

    local function draw_idle()
        local w, h, s = layout.w, layout.h, layout.s
        local x, y = w / 2, h / 2
        local area = box(x - 105 * s, y - 68 * s, x + 105 * s, y + 36 * s, "open")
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
        local duration = state.duration
        local current = state.current
        local position = state.scrub or clamp(duration > 0 and current / duration or 0, 0, 1)
        local start_y = math.max(0, h - 166 * s)
        local band = (h - start_y) / 60
        for i = 0, 59 do
            local first = math.floor(start_y + i * band + 0.5)
            local last = math.floor(start_y + (i + 1) * band + 0.5)
            rect(0, first, w, last - first, shadow, 0.79 * (i / 59)^1.28)
        end
        layout.bottom = box(edge - 20 * s, timeline_y - 16 * s, w - edge + 20 * s, h)
        layout.seek = duration > 0 and box(edge, timeline_y - 12 * s, w - edge, timeline_y + 11 * s) or nil
        text(state.filename, edge, timeline_y - 27 * s,
            19 * s, 4, color.white, 1, w - edge - 126 * s)
        text(time_string(state.scrub and position * duration or current) .. "  /  " .. time_string(duration),
            w - edge, timeline_y - 25 * s, 15 * s, 6, color.soft, 1)
        local rail_width = w - 2 * edge
        rect(edge, timeline_y - s, rail_width, 2 * s, color.white, 0.35)
        rect(edge, timeline_y - s, rail_width * position, 2 * s, color.accent, 1)
        circle(edge + rail_width * position, timeline_y,
            (state.scrub or hit(layout.seek, state.x, state.y)) and 5.5 * s or 3.6 * s, color.accent, 1)
        button("back", w / 2 - 53 * s, row, 42, "skip-back")
        button(state.paused and "play" or "pause", w / 2, row, 46, "pause")
        button("forward", w / 2 + 53 * s, row, 42, "skip-forward")
        button(state.fullscreen and "restore" or "fullscreen", w - edge - 11 * s, row, 38, "fullscreen")
        button("tracks", w - edge - 55 * s, row, 38, "tracks")
        local slider_units = clamp((w / s - 505) / 2, 0, 60)
        local slider_width = slider_units >= 24 and slider_units * s or 0
        local slider_x = w - edge - 84 * s - slider_width
        button(state.mute and "mute" or "volume", slider_x - 19 * s, row, 35, "mute")
        if slider_width > 0 then
            layout.volume = box(slider_x, row - 13 * s, slider_x + slider_width, row + 13 * s)
            local value = state.mute and 0 or clamp(state.volume / 100, 0, 1)
            rect(slider_x, row - s, slider_width, 2 * s, color.white, 0.30)
            rect(slider_x, row - s, slider_width * value, 2 * s, color.soft, 1)
            circle(slider_x + slider_width * value, row, 3 * s, color.white, 1)
        end

        local hovering = state.hover and hit(layout.seek, state.x, state.y)
        local target = state.scrub or (hovering and clamp((state.x - edge) / rail_width, 0, 1))
        if target and duration > 0 and not state.settings and not state.menu and not state.drag_volume then
            local pointer_x = edge + rail_width * target
            local label_y = timeline_y - 53 * s
            local stamp = time_string(duration * target)
            local half = (12 + #stamp * 4.1) * s
            local label_x = clamp(pointer_x, half + 5 * s, w - half - 5 * s)
            rect(pointer_x - 0.5 * s, timeline_y - 4 * s, s, 8 * s, color.white, 0.9)
            rounded_rect(label_x - half, label_y - 12 * s, 2 * half, 24 * s, 6 * s, color.panel, 0.96)
            text(stamp, label_x, label_y, 15 * s, 5, color.white, 1)

            local image_width = math.floor(176 * s + 0.5)
            local image_height = math.floor(image_width * 9 / 16 + 0.5)
            if image_width >= 48 then
                layout.preview = {
                    x = math.floor(clamp(pointer_x - image_width / 2, 5 * s, w - image_width - 5 * s) + 0.5),
                    y = math.floor(label_y - 17 * s - image_height + 0.5), w = image_width, h = image_height,
                    seconds = duration * target, duration = duration,
                }
            end
        end
    end

    local function draw_top()
        local w, s = layout.w, layout.s
        local y = 25 * s
        if not state.idle then
            layout.open = box(8 * s, 4 * s, 97 * s, 46 * s)
            circle(31 * s, y, 18 * s, shadow, 0.58)
            button("folder", 31 * s, y, 44, "open")
        end
        local settings_x = (state.idle and 31 or 73) * s
        layout.settings_button = box(settings_x - 20 * s, 4 * s, settings_x + 20 * s, 46 * s)
        circle(settings_x, y, 18 * s, shadow, 0.58)
        button("settings", settings_x, y, 40, "settings")
        if state.fullscreen then return end
        layout.system = box(w - 136 * s, 4 * s, w - 7 * s, 46 * s)
        for index, name in ipairs({"minimize", state.maximized and "restore" or "maximize", "close"}) do
            local x = w - (4 - index) * 40 * s + 12 * s
            circle(x, y, 16 * s, shadow, 0.53)
            button(name, x, y, 39, name == "restore" and "maximize" or name)
        end
    end

    local function draw_mini_player()
        local base = clamp(math.min(w / 320, h / 180), 0.55, 1.1)
        layout.s = math.min(base * preferences.scale / 100, w / 152, h / 96)
        local s = layout.s
        local center = w / 2
        local return_x, return_y = w - 24 * s, 24 * s
        local play_y = h - 24 * s
        layout.system = box(w - 44 * s, 4 * s, w - 4 * s, 44 * s)
        layout.bottom = box(center - 72 * s, h - 44 * s, center + 72 * s, h - 4 * s)
        circle(return_x, return_y, 17 * s, shadow, 0.72)
        circle(center - 48 * s, play_y, 18 * s, shadow, 0.72)
        circle(center, play_y, 18 * s, shadow, 0.72)
        circle(center + 48 * s, play_y, 18 * s, shadow, 0.72)
        button("restore", return_x, return_y, 40, "return-window")
        button("back", center - 48 * s, play_y, 44, "skip-back")
        button(state.paused and "play" or "pause", center, play_y, 46, "pause")
        button("forward", center + 48 * s, play_y, 44, "skip-forward")
    end

    local function draw_settings()
        local s = math.min(state.scale_drag or layout.s, w / 400, h / 310)
        local x, y = (w - 360 * s) / 2, (h - 266 * s) / 2
        local left, right = x + 23 * s, x + 337 * s
        layout.settings_panel = box(x, y, x + 360 * s, y + 266 * s)
        layout.settings_buttons = {}
        rect(0, 0, w, h, shadow, 0.25)
        rounded_rect(x, y, 360 * s, 266 * s, 17 * s, color.white, 0.32)
        rounded_rect(x + s, y + s, 358 * s, 264 * s, 16 * s, color.panel, 0.98)
        text("Settings", left, y + 30 * s, 22 * s, 4, color.white, 1)
        local close = box(right - 15 * s, y + 15 * s, right + 15 * s, y + 45 * s, "settings")
        layout.settings_buttons[#layout.settings_buttons + 1] = close
        if hit(close, state.x, state.y) then circle(right, y + 30 * s, 14 * s, color.white, 0.17) end
        icon("close", right, y + 30 * s, 22 * s)
        rect(left, y + 57 * s, right - left, s, color.white, 0.17)

        local function choice(label, left_x, center_y, width, selected, focused, action)
            local top = center_y - 15.5 * s
            local area = box(left_x, top, left_x + width * s, top + 31 * s, action)
            layout.settings_buttons[#layout.settings_buttons + 1] = area
            local brightness = selected and 0.26 or 0.10
            if hit(area, state.x, state.y) then brightness = brightness + 0.14 end
            rounded_rect(left_x, top, width * s, 31 * s, 8 * s,
                selected and color.accent or color.white, brightness)
            if selected then
                rect(left_x + 10 * s, top + 28 * s, (width - 20) * s, s, color.accent, focused and 1 or 0.55)
            end
            text(label, left_x + width * s / 2, center_y, 15 * s, 5, color.white, 1)
        end

        local playback_focused = state.settings_focus == "playback"
        choice("Playback...", right - 132 * s, y + 30 * s, 94,
            playback_focused, playback_focused, "playback")
        text("Skip interval", left, y + 87 * s, 16 * s, 4, color.white, 1)
        for index, seconds in ipairs({5, 10}) do
            choice(seconds .. " s", right - (3 - index) * 54 * s, y + 87 * s, 51,
                seconds == preferences.skip, state.settings_focus == "skip", "skip-" .. seconds)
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

        rect(left, y + 198 * s, right - left, s, color.white, 0.17)
        text("Borders", left, y + 231 * s, 16 * s, 4, color.white, 1)
        for index, mode in ipairs(borders) do
            choice(mode.label, right - (#borders + 1 - index) * 61 * s, y + 231 * s, 58,
                index == preferences.border, state.settings_focus == "border", "border-" .. index)
        end
    end

    if state.pip then
        draw_mini_player()
    else
        if state.idle then draw_idle() else draw_bar() end
        draw_top()
    end
    if state.settings then draw_settings() end
    return canvas.frame(), layout
end

return view
