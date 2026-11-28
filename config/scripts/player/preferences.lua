local mp = require("mp")
local utils = require("mp.utils")
local windows = require("windows")
local borders = require("borders")

local path = mp.command_native({"expand-path", "~~/player-settings.ini"})
local ini = windows.ini(utils.join_path(utils.getcwd(), path):gsub("/", "\\"), "Playback")
local keys = {skip = "SkipSeconds", scale = "InterfaceScale", border = "VideoBorders"}
local preferences = {scale_min = 50, scale_max = 150, scale_step = 5}

local skip = ini.read_int(keys.skip, 10)
local scale = ini.read_int(keys.scale, 100)
local border = ini.read_int(keys.border, 1)
if scale < preferences.scale_min or scale > preferences.scale_max then scale = 100 end
preferences.skip = skip == 5 and 5 or 10
preferences.scale = math.floor(scale / preferences.scale_step + 0.5) * preferences.scale_step
preferences.border = borders[border] and border or 1

function preferences.save(key)
    if not ini.write(keys[key], preferences[key]) then
        mp.msg.warn("Could not save " .. key .. " to the player settings file")
        mp.osd_message("Could not save player settings.", 3)
    end
end

return preferences
