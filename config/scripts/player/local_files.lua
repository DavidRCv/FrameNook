local mp = require("mp")
local utils = require("mp.utils")
local windows = require("windows")

local video_extensions = {"avi", "m2ts", "m4v", "mkv", "mov", "mp4", "mpeg", "mpg", "ts", "vid", "webm", "wmv"}
local extensions, patterns = {}, {}
for _, extension in ipairs(video_extensions) do
    extensions[extension] = true
    patterns[#patterns + 1] = "*." .. extension
end
local filter = "Video files|" .. table.concat(patterns, ";")
local subtitle_extensions = {srt = true, ass = true, ssa = true, vtt = true}
local subtitle_filter = "Subtitle files|*.srt;*.ass;*.ssa;*.vtt"
local picker_open = false
local rejection, source, loaded, finished
local files = {}

local function notice(message)
    mp.osd_message(message, 3)
end

local function file_path(path, allowed)
    local local_file_required = "Choose a file on a local drive."
    if type(path) ~= "string" or path == "" or path:find("://", 1, true) then
        return nil, nil, local_file_required
    end
    local full_path = utils.join_path(utils.getcwd(), path)
    local drive = full_path:match("^(%a:)[/\\]")
    if not drive or full_path:sub(3):find(":", 1, true) or not windows.is_local_drive(drive .. "\\") then
        return nil, nil, local_file_required
    end
    local extension = full_path:lower():match("%.([%a%d]+)$")
    if not allowed[extension] then
        return nil, nil, "This file extension is not supported."
    end
    local info = utils.file_info(full_path)
    if info and info.is_file then return full_path, info end
    return nil, nil, "The selected file could not be opened."
end

local function open_video(path)
    local filename, _, problem = file_path(path, extensions)
    if filename then
        mp.commandv("loadfile", filename, "replace")
    else
        notice(problem)
    end
end

mp.register_script_message("launcher-open-videos", function(...)
    local mode, first_problem = "replace", nil
    for _, path in ipairs({...}) do
        local filename, _, problem = file_path(path, extensions)
        if filename then
            mp.commandv("loadfile", filename, mode)
            mode = "append"
        else
            first_problem = first_problem or problem
        end
    end
    if mode == "replace" and first_problem then notice(first_problem) end
end)

mp.add_hook("on_load", 45, function()
    finished = nil
    local filename, info, problem = file_path(mp.get_property("path"), extensions)
    source = filename and {path = filename, info = info} or nil
    rejection = problem
    if rejection then
        -- Keep invalid inputs from reaching a file or network stream handler.
        mp.set_property("stream-open-filename", "null://")
    end
end)

mp.register_event("file-loaded", function()
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        if track.type == "video" and not track.image and not track.albumart then
            loaded = source
            return
        end
    end
    mp.commandv("stop")
    notice("This file has no video track.")
end)

local previous
mp.add_hook("on_unload", 45, function()
    previous, loaded = loaded, nil
end)

function files.current()
    return loaded
end

mp.register_event("end-file", function(event)
    if previous and event.reason == "eof" then finished = previous end
    previous = nil
    if rejection then
        notice(rejection)
        rejection = nil
    elseif event.reason == "error" then
        notice("This video could not be played.")
    end
end)

mp.observe_property("dropped-files", "native", function(_, drop)
    if drop and drop.files and drop.files[1] then
        open_video(drop.files[1])
    end
end)

local function pick_file(title, pattern, on_pick)
    if picker_open then return end
    picker_open = true
    local command = ([[
        $ErrorActionPreference = 'Stop'
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = [Windows.Forms.OpenFileDialog]::new()
        $dialog.Title = '%s'
        $dialog.Filter = '%s'
        $dialog.CheckFileExists = $true
        try {
            $choice = $dialog.ShowDialog()
            if ($choice -eq [Windows.Forms.DialogResult]::OK) {
                [Console]::WriteLine($dialog.FileName)
            }
        } finally {
            $dialog.Dispose()
        }
    ]]):format(title, pattern)
    mp.command_native_async({
        name = "subprocess",
        args = {"powershell.exe", "-NoProfile", "-STA", "-WindowStyle", "Hidden", "-Command", command},
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, result)
        picker_open = false
        if not success or result.status ~= 0 then
            mp.msg.error("File picker failed: " .. (result and result.stderr or "unknown error"))
            notice("Could not open the file picker.")
            return
        end
        local filename = (result.stdout or ""):gsub("[\r\n]+$", "")
        if filename ~= "" then on_pick(filename) end
    end)
end

mp.register_script_message("open-video", function()
    pick_file("Open video", filter, open_video)
end)

function files.pick_subtitle()
    local video = loaded
    if not video then return end
    pick_file("Add subtitle file", subtitle_filter, function(path)
        if loaded ~= video then return end
        local filename = file_path(path, subtitle_extensions)
        if not filename then
            notice("Choose an SRT, ASS, SSA, or VTT file on this PC.")
        else
            mp.commandv("sub-add", filename, "cached")
        end
    end)
end

-- Compare digit runs by length and then by text, without converting long numbers to doubles.
local function sort_key(name)
    return name:lower():gsub("%d+", function(digits)
        digits = digits:gsub("^0+", "")
        return string.format("%03d%s", #digits, digits)
    end)
end

function files.folder_videos()
    local video = loaded or finished
    if not video then return end
    local directory, current = utils.split_path(video.path)
    local entries, current_index = {}, nil
    for _, name in ipairs(utils.readdir(directory, "files") or {}) do
        if extensions[name:lower():match("%.([%a%d]+)$")] then
            entries[#entries + 1] = {name = name, key = sort_key(name)}
        end
    end
    table.sort(entries, function(left, right)
        if left.key ~= right.key then return left.key < right.key end
        return left.name < right.name
    end)
    for index, entry in ipairs(entries) do
        if entry.name == current then current_index = index end
    end
    return entries, current_index, function(index)
        if (loaded or finished) == video and entries[index] then
            open_video(utils.join_path(directory, entries[index].name))
        end
    end
end

function files.next_video()
    local video = loaded or finished
    if not video then return end
    local _, current = utils.split_path(video.path)
    local current_key = sort_key(current)
    local entries, _, open = files.folder_videos()
    for index, entry in ipairs(entries) do
        if entry.key > current_key or (entry.key == current_key and entry.name > current) then
            open(index)
            return
        end
    end
    notice("No next video in this folder.")
end

function files.can_advance()
    return loaded ~= nil or finished ~= nil
end

return files
