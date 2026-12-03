local geometry = {}

function geometry.clamp(value, first, last)
    return math.min(last, math.max(first, value))
end

function geometry.hit(area, x, y)
    return area and x >= area.x1 and x <= area.x2 and y >= area.y1 and y <= area.y2
end

function geometry.box(x1, y1, x2, y2, action)
    return {x1 = x1, y1 = y1, x2 = x2, y2 = y2, action = action}
end

function geometry.picture(margins, w, h)
    if not margins or margins.w ~= w or margins.h ~= h then return end
    return geometry.box(math.max(0, margins.ml), math.max(0, margins.mt),
        math.min(w, w - margins.mr), math.min(h, h - margins.mb))
end

return geometry
