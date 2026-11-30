local mp = require("mp")
local utils = require("mp.utils")
local windows = require("windows")
local borders = require("borders")

local path = mp.command_native({"expand-path", "~~/player-settings.ini"})
local ini = windows.ini(utils.join_path(utils.getcwd(), path):gsub("/", "\\"), "Playback")
local keys = {
    skip = "SkipSeconds", scale = "InterfaceScale", border = "VideoBorders",
    resume = "RememberPositions", audio = "AudioLanguage", subtitles = "SubtitleLanguage", volume = "Volume",
}
local preferences = {scale_min = 50, scale_max = 150, scale_step = 5}
preferences.languages = {
    {label = "Auto"}, {label = "Japanese", code = "ja"},
    {label = "English", code = "en"}, {label = "Spanish", code = "es"},
}
preferences.positions = windows.ini(utils.join_path(utils.getcwd(), path):gsub("/", "\\"), "Resume")

local skip = ini.read_int(keys.skip, 10)
local scale = ini.read_int(keys.scale, 100)
local border = ini.read_int(keys.border, 1)
local volume = ini.read_int(keys.volume, 50)
if scale < preferences.scale_min or scale > preferences.scale_max then scale = 100 end
preferences.skip = skip == 5 and 5 or 10
preferences.scale = math.floor(scale / preferences.scale_step + 0.5) * preferences.scale_step
preferences.border = borders[border] and border or 1
preferences.volume = volume >= 0 and volume <= 100 and volume or 50
preferences.resume = ini.read_int(keys.resume, 1) == 0 and 0 or 1
for _, key in ipairs({"audio", "subtitles"}) do
    local language = ini.read_int(keys[key], 1)
    preferences[key] = preferences.languages[language] and language or 1
end

function preferences.save(key)
    if ini.write(keys[key], preferences[key]) then return true end
    mp.msg.warn("Could not save " .. key .. " to the player settings file")
    mp.osd_message("Could not save player settings.", 3)
    return false
end

return preferences
