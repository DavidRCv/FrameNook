local mp = require("mp")
local utils = require("mp.utils")
local windows = require("windows")

local extensions = {
    avi = true, m2ts = true, m4v = true, mkv = true, mov = true, mp4 = true,
    mpeg = true, mpg = true, ts = true, webm = true, wmv = true,
}
local filter = "Video files|*.avi;*.m2ts;*.m4v;*.mkv;*.mov;*.mp4;*.mpeg;*.mpg;*.ts;*.webm;*.wmv"
local picker_open = false
local rejected = false

local function notice(message)
    mp.osd_message(message, 3)
end

local function video_path(path)
    if type(path) ~= "string" or path == "" or path:find("://", 1, true) then
        return nil
    end
    local full_path = utils.join_path(utils.getcwd(), path)
    local drive = full_path:match("^(%a:)[/\\]")
    if not drive or full_path:sub(3):find(":", 1, true) then
        return nil
    end
    local extension = full_path:lower():match("%.([%a%d]+)$")
    if not extensions[extension] or not windows.is_local_drive(drive .. "\\") then return nil end
    local info = utils.file_info(full_path)
    return info and info.is_file and full_path or nil
end

local function open_video(path)
    local filename = video_path(path)
    if filename then
        mp.commandv("loadfile", filename, "replace")
    else
        notice("Choose a video file on this PC.")
    end
end

mp.add_hook("on_load", 45, function()
    rejected = not video_path(mp.get_property("path"))
    if rejected then
        -- Keep invalid inputs from reaching a file or network stream handler.
        mp.set_property("stream-open-filename", "null://")
    end
end)

mp.register_event("file-loaded", function()
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        if track.type == "video" and not track.image and not track.albumart then
            return
        end
    end
    mp.commandv("stop")
    notice("This file has no video track.")
end)

mp.register_event("end-file", function(event)
    if rejected then
        notice("Choose a video file on this PC.")
    elseif event.reason == "error" then
        notice("This video could not be played.")
    end
end)

mp.observe_property("dropped-files", "native", function(_, drop)
    if drop and drop.files and drop.files[1] then
        open_video(drop.files[1])
    end
end)

mp.register_script_message("open-video", function()
    if picker_open then return end
    picker_open = true
    local command = ([[
        $ErrorActionPreference = 'Stop'
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = [Windows.Forms.OpenFileDialog]::new()
        $dialog.Title = 'Open video'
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
    ]]):format(filter)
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
            notice("Could not open the file picker. You can drop a video here.")
            return
        end
        local filename = result.stdout:gsub("[\r\n]+$", "")
        if filename ~= "" then open_video(filename) end
    end)
end)
