local mp = require("mp")

local borders = {
    {label = "Dark", color = "#101319", renderer = "color"},
    {label = "Black", color = "#000000", renderer = "color"},
    {label = "Ambient", color = "#101319", renderer = "blur"},
}

function borders.apply(index)
    local mode = borders[index]
    mp.set_property("options/background-color", mode.color)
    mp.set_property("options/border-background", mode.renderer)
end

return borders
