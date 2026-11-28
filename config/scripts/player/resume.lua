local mp = require("mp")
local files = require("local_files")
local menus = require("menus")
local preferences = require("preferences")

local minimum_progress, ending_margin = 5, 5
local positions = preferences.positions
local session

local function file_key(video)
    local path = video.path:lower()
    local parts = {}
    for part in path:gmatch("[^/\\]+") do
        if part == ".." then
            if #parts > 1 then parts[#parts] = nil end
        elseif part ~= "." then
            parts[#parts + 1] = part
        end
    end
    local identity = table.concat(parts, "\\") .. "\0" .. tostring(video.info.size) .. "\0" .. tostring(video.info.mtime)
    -- Fixed-length INI keys keep filenames out of the settings file.
    local first, second = 5381, 11
    for i = 1, #identity do
        local byte = identity:byte(i)
        first = (first * 33 + byte) % 4294967291
        second = (second * 131 + byte) % 4294967279
    end
    return string.format("%08x%08x", first, second)
end

local function update(key, position)
    if not positions.write(key, position) then mp.msg.warn("Could not write playback position") end
end

mp.register_event("file-loaded", function()
    local video = files.current()
    local duration = mp.get_property_number("duration", 0)
    if not video or duration <= minimum_progress + ending_margin or preferences.resume == 0 then return end
    local current = {key = file_key(video), duration = duration, video = video}
    session = current
    local saved = positions.read_int(current.key, 0) / 1000
    if saved < minimum_progress or saved >= duration - ending_margin then return end

    local paused = mp.get_property_native("pause", false)
    local function finish(resume)
        if session ~= current or current.closing or files.current() ~= video then return end
        current.prompt = false
        if resume then
            mp.commandv("no-osd", "seek", saved, "absolute+exact")
        else
            update(current.key, nil)
        end
        mp.set_property_bool("pause", paused)
    end
    local time = math.floor(saved)
    current.prompt = menus.show("Continue watching?", {
        string.format("Resume at %d:%02d", math.floor(time / 60), time % 60), "Start over",
    }, 1, function(index) finish(index == 1) end, function() finish(false) end)
    if current.prompt then
        mp.set_property_bool("pause", true)
        current.restore_pause = paused
    end
end)

mp.add_hook("on_unload", 40, function()
    if not session then return end
    session.progress = mp.get_property_number("time-pos")
    if session.prompt then
        session.closing = true
        mp.set_property_bool("pause", session.restore_pause)
    end
end)

mp.register_event("end-file", function(event)
    local current = session
    session = nil
    if not current or current.prompt or preferences.resume == 0 then return end
    local progress = current.progress
    if event.reason == "eof" or (progress and progress >= current.duration - ending_margin) then
        update(current.key, nil)
    elseif event.reason ~= "error" and progress and progress >= minimum_progress then
        update(current.key, math.floor(progress * 1000))
    elseif event.reason ~= "error" and progress then
        update(current.key, nil)
    end
end)
