local mp = require("mp")
local geometry = require("geometry")

local borders = {
    {label = "Dark", color = "#101319", renderer = "color"},
    {label = "Black", color = "#000000", renderer = "color"},
    {label = "Blur", color = "#101319", renderer = "blur"},
    {label = "Ambient", color = "#101319", renderer = "blur", ambient = true},
}

local previous_zoom, previous_radius, radius
local foreground_scale = math.log(0.60) / math.log(2)

function borders.apply(index)
    local mode = borders[index]
    mp.set_property("options/background-color", mode.color)
    mp.set_property("options/border-background", mode.renderer)
    if mode.ambient and previous_zoom == nil then
        previous_zoom = mp.get_property_number("options/video-zoom", 0)
        previous_radius = mp.get_property_number("options/background-blur-radius", 36)
        -- gpu-next covers the window with a second projection of the current frame.
        -- The zoom controls the sharp foreground without changing that projection.
        mp.set_property_number("options/video-zoom", previous_zoom + foreground_scale)
        local w, h = mp.get_osd_size()
        borders.update(w, h)
    elseif not mode.ambient and previous_zoom ~= nil then
        mp.set_property_number("options/video-zoom", previous_zoom)
        mp.set_property_number("options/background-blur-radius", previous_radius)
        previous_zoom, previous_radius, radius = nil, nil, nil
    end
end

function borders.update(w, h)
    if previous_zoom == nil then return end
    -- Keep scene shapes recognizable after the background is enlarged.
    local next_radius = geometry.clamp(math.floor(math.min(w, h) * 0.0065 + 0.5), 2, 12)
    if radius ~= next_radius then
        mp.set_property_number("options/background-blur-radius", next_radius)
        radius = next_radius
    end
end

return borders
