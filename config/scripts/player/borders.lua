local mp = require("mp")
local geometry = require("geometry")

local borders = {
    {label = "Dark", color = "#101319", renderer = "color"},
    {label = "Black", color = "#000000", renderer = "color"},
    {label = "Blur", color = "#101319", renderer = "blur"},
    {label = "Ambient", color = "#101319", renderer = "blur", ambient = true},
}

local ambient_overlay, previous_zoom, radius, mask_bounds
local blur_radius = 36

function borders.apply(index)
    local mode = borders[index]
    mp.set_property("options/background-color", mode.color)
    mp.set_property("options/border-background", mode.renderer)
    if mode.ambient and previous_zoom == nil then
        previous_zoom = mp.get_property_number("options/video-zoom", 0)
        -- Leave room on every side even when the picture and window have the same aspect ratio.
        mp.set_property_number("options/video-zoom", previous_zoom + math.log(0.75) / math.log(2))
    elseif not mode.ambient and previous_zoom ~= nil then
        mp.set_property_number("options/video-zoom", previous_zoom)
        mp.set_property_number("options/background-blur-radius", blur_radius)
        previous_zoom, radius, mask_bounds = nil, nil, nil
        if ambient_overlay then ambient_overlay:remove() end
    end
end

local function ambient_mask(w, h, x1, y1, x2, y2)
    local clip = string.format("\\iclip(%d,%d,%d,%d)", x1, y1, x2, y2)
    local style = "{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H000000&" .. clip
    local tint = style .. string.format("\\1a&HBF&}m 0 0 l %d 0 %d %d 0 %d", w, w, h, h)
    local blur = geometry.clamp(math.floor(math.min(w, h) * 0.052), 2, 48)
    local pad = blur * 4
    local left, top = math.floor(x1 * 0.48), math.floor(y1 * 0.48)
    local right = w - math.floor((w - x2) * 0.48)
    local bottom = h - math.floor((h - y2) * 0.48)
    -- Reverse the inner path to leave a hole. Blur the ring before clipping it away from the picture.
    local falloff = style .. string.format("\\1a&H55&\\blur%d}m %d %d l %d %d %d %d %d %d " ..
        "m %d %d l %d %d %d %d %d %d", blur, -pad, -pad, w + pad, -pad, w + pad, h + pad,
        -pad, h + pad, left, top, left, bottom, right, bottom, right, top)
    return tint .. "\n" .. falloff
end

function borders.update(w, h)
    if previous_zoom == nil then return end
    local next_radius = geometry.clamp(math.floor(math.min(w, h) * 0.10), blur_radius, 120)
    if radius ~= next_radius then
        mp.set_property_number("options/background-blur-radius", next_radius)
        radius = next_radius
    end
    local picture = geometry.picture(mp.get_property_native("osd-dimensions"), w, h)
    if not picture then
        if mask_bounds then ambient_overlay:remove(); mask_bounds = nil end
        return
    end
    local x1, y1, x2, y2 = picture.x1, picture.y1, picture.x2, picture.y2
    local bounds = table.concat({w, h, x1, y1, x2, y2}, ":")
    if bounds == mask_bounds then return end

    ambient_overlay = ambient_overlay or mp.create_osd_overlay("ass-events")
    ambient_overlay.z = -10
    ambient_overlay.res_x, ambient_overlay.res_y = w, h
    ambient_overlay.data = ambient_mask(w, h, x1, y1, x2, y2)
    ambient_overlay:update()
    mask_bounds = bounds
end

return borders
