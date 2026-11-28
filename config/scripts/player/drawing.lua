local mp = require("mp")
local assdraw = require("mp.assdraw")
local clamp = require("geometry").clamp

local drawing = {
    color = {white = "FAF7F4", soft = "E8DDD1", accent = "D8DEFC", shadow = "120D09", panel = "211C19"},
}
local font = "Trebuchet MS"

function drawing.new(frame_opacity, height)
    local events = {}
    local function style(tint, opacity)
        local alpha = math.floor(255 * (1 - clamp(opacity * frame_opacity, 0, 1)) + 0.5)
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
        local clip = right and string.format("\\clip(0,0,%d,%d)", right, height) or ""
        events[#events + 1] = string.format(
            "{\\an%d\\pos(%.1f,%.1f)\\fn%s\\fs%.1f\\q2\\bord0\\shad0%s%s}%s",
            anchor, x, y, font, size, clip, style(tint, opacity), mp.command_native({"escape-ass", value}))
    end

    return {
        shape = shape, rect = rect, circle = circle, rounded_rect = rounded_rect, text = text,
        frame = function() return table.concat(events, "\n") end,
    }
end

return drawing
