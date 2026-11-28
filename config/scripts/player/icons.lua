local clamp = require("geometry").clamp
local color = require("drawing").color
local icons = {}

function icons.draw(canvas, name, x, y, size, state, skip)
    local shape, text = canvas.shape, canvas.text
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
        text(tostring(skip), x, y + 0.025 * size, size * 0.47, 5, color.white, 1)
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

return icons
