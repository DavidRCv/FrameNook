local modules_path = arg[1] or "config/scripts/player"
package.path = modules_path .. "/?.lua;" .. package.path
local module_names = {
    "main", "controller", "local_files", "menus", "resume", "view", "drawing",
    "icons", "borders", "geometry", "preferences", "windows", "timeline_preview", "mini_player",
}

local function check(condition, message)
    if not condition then error(message, 2) end
end

local function run(label, test)
    local ok, why = pcall(test)
    if not ok then
        io.stderr:write("FAIL " .. label .. ": " .. tostring(why) .. "\n")
        os.exit(1)
    end
    print("PASS " .. label)
end

local function fresh()
    for _, name in ipairs(module_names) do package.loaded[name] = nil end
    local ctx = {
        commands = {}, hooks = {}, events = {}, props = {}, observations = {}, messages = {},
        writes = {}, lookups = {}, overlay_updates = 0, escapes = 0, enabled = {}, areas = {},
        w = 1120, h = 630, time = 0, mouse = {x = -1, y = -1, hover = false},
        files = {}, saved = {}, positions = {}, bindings = {}, drives = {["C:\\"] = 3, ["M:\\"] = 4},
        thumbnails = {}, drawn = {}, aborted = {}, copies = {}, timers = {}, named_bindings = {},
    }
    local callbacks, event_order = {}, 0
    local mp = {}
    local overlay = {update = function() ctx.overlay_updates = ctx.overlay_updates + 1 end,
        remove = function() ctx.overlay_removed = true end}
    ctx.overlay = overlay
    mp.get_osd_size = function() return ctx.w, ctx.h end
    mp.get_time = function() return ctx.time end
    mp.get_mouse_pos = function() return ctx.mouse.x, ctx.mouse.y end
    mp.get_property = function(key, default)
        if ctx.props[key] ~= nil then return ctx.props[key] end
        return default
    end
    mp.get_property_native = function(key, default)
        if key == "mouse-pos" then return ctx.mouse end
        return mp.get_property(key, default)
    end
    mp.get_property_number = mp.get_property
    mp.get_property_bool = mp.get_property
    mp.set_property = function(key, value) ctx.props[key] = value; return true end
    mp.set_property_number = mp.set_property
    mp.set_property_bool = mp.set_property
    mp.set_property_native = mp.set_property
    mp.osd_message = function(message) ctx.notice = message end
    mp.msg = {warn = function() end, error = function() end}
    local function register(handlers, name, priority, fn)
        callbacks[handlers] = callbacks[handlers] or {}
        local group = callbacks[handlers]
        group[name] = group[name] or {}
        local list = group[name]
        list[#list + 1] = {priority = priority, run = fn}
        table.sort(list, function(a, b) return a.priority < b.priority end)
        handlers[name] = function(...)
            for _, callback in ipairs(list) do callback.run(...) end
        end
    end
    mp.add_hook = function(name, priority, fn) register(ctx.hooks, name, priority, fn) end
    mp.register_event = function(name, fn)
        event_order = event_order + 1
        register(ctx.events, name, event_order, fn)
    end
    mp.observe_property = function(name, _, fn) ctx.observations[name] = fn end
    mp.register_script_message = function(name, fn) ctx.messages[name] = fn end
    mp.commandv = function(...) ctx.commands[#ctx.commands + 1] = {...}; return true end
    mp.command_native = function(command)
        if command[1] == "escape-ass" then
            ctx.escapes = ctx.escapes + 1
            return command[2]
        end
        if command[1] == "expand-path" then return "C:/audit/player-settings.ini" end
        if command[1] == "overlay-add" then ctx.drawn[#ctx.drawn + 1] = command end
    end
    mp.command_native_async = function(command, callback)
        if command.capture_size then
            local id = #ctx.thumbnails + 1
            ctx.thumbnails[id] = {command = command, done = callback}
            return id
        end
        ctx.picker_command = command.args[#command.args]
        ctx.picker_requests = (ctx.picker_requests or 0) + 1
        ctx.callback = callback
    end
    mp.abort_async_command = function(id) ctx.aborted[#ctx.aborted + 1] = id end
    mp.create_osd_overlay = function() return overlay end
    mp.set_key_bindings = function(bindings, name) ctx.bindings[name] = bindings end
    mp.add_key_binding = function(_, name, callback) ctx.named_bindings[name] = callback end
    mp.set_mouse_area = function(x, y, right, bottom, name) ctx.areas[name] = {x, y, right, bottom} end
    mp.enable_key_bindings = function(name) ctx.enabled[name] = true end
    mp.disable_key_bindings = function(name) ctx.enabled[name] = nil end
    mp.add_periodic_timer = function(interval, fn) ctx.interval, ctx.tick = interval, fn end
    mp.add_timeout = function(interval, fn)
        local timer = {active = true, interval = interval}
        function timer:kill() self.active = false end
        function timer:resume() self.active = true end
        function timer:fire()
            if self.active then self.active = false; fn() end
        end
        ctx.timers[#ctx.timers + 1] = timer
        return timer
    end

    local utils = {
        getenv = os.getenv,
        getcwd = function() return "C:\\audit" end,
        join_path = function(root, path)
            if path:match("^%a:[/\\]") or path:sub(1, 2) == "\\\\" then return path end
            return root:gsub("[/\\]+$", "") .. "\\" .. path
        end,
        split_path = function(path) return path:match("^(.*[/\\])([^/\\]+)$") end,
        readdir = function() return ctx.directory end,
        file_info = function(path)
            ctx.lookups[#ctx.lookups + 1] = path
            return ctx.files[path]
        end,
    }
    local windows = {
        MultiByteToWideChar = function(_, _, value, _, result)
            if result then result.value = value end
            return #value + 1
        end,
        GetDriveTypeW = function(root) return ctx.drives[root.value] or 1 end,
        GetModuleFileNameW = function(_, result)
            result.value = "C:\\audit\\runtime\\mpv.exe"
            return #result.value
        end,
        WideCharToMultiByte = function(_, _, value, length, result)
            if result then result.value = value.value end
            return length
        end,
        GetPrivateProfileIntW = function(section, key, fallback)
            local store = section.value == "Resume" and ctx.positions or ctx.saved
            return store[key.value] or fallback
        end,
        WritePrivateProfileStringW = function(section, key, value)
            local number = value and tonumber(value.value)
            if section.value == "Resume" then
                if key then ctx.positions[key.value] = number else ctx.positions = {} end
            else
                ctx.writes[key.value], ctx.saved[key.value] = number, number
            end
            return 1
        end,
    }
    package.loaded["mp"] = mp
    package.loaded["mp.utils"] = utils
    package.loaded["mp.assdraw"] = {ass_new = function()
        return {scale = 1, text = "", round_rect_cw = function(self, x, y, right, bottom)
            self.text = string.format("m %d %d l %d %d", x, y, right, bottom)
        end}
    end}
    function ctx.choose(index)
        local menu = assert(ctx.track_menu, "no active menu")
        ctx.track_menu = nil
        if index then menu.submit(index) end
        menu.closed()
    end
    package.loaded["mp.input"] = {
        select = function(spec) ctx.track_menu = spec end,
        terminate = function() if ctx.track_menu then ctx.choose() end end,
    }
    package.loaded["ffi"] = {
        cdef = function() end,
        new = function() return {} end,
        load = function() return windows end,
        string = function(buffer) return buffer.value end,
        copy = function(_, bytes) ctx.copies[#ctx.copies + 1] = bytes:sub(1, 1) end,
        cast = function() return "cdata<void *>: 0x1000" end,
    }
    return ctx
end

local function start_video(ctx, filename)
    ctx.props.path = "C:\\audit\\" .. filename
    ctx.files[ctx.props.path] = {is_file = true, size = 100, mtime = 1680}
    ctx.props["track-list"] = {{type = "video"}}
    ctx.props.duration, ctx.props["time-pos"], ctx.props.pause = 24, 0, false
    ctx.hooks.on_load()
    ctx.events["file-loaded"]()
    if ctx.observations["idle-active"] then ctx.observations["idle-active"](nil, false) end
end

local function end_video(ctx, reason)
    ctx.hooks.on_unload()
    ctx.events["end-file"]({reason = reason})
end

local function load_source(name)
    local entry, why = loadfile(modules_path .. "/" .. name .. ".lua")
    check(entry, why)
    entry()
end

run("all player modules compile in LuaJIT", function()
    for _, name in ipairs(module_names) do
        check(loadfile(modules_path .. "/" .. name .. ".lua"), "invalid module: " .. name)
    end
end)

run("local input filters missing, directories, nonvideo suffixes, URL and UNC", function()
    local c = fresh()
    load_source("local_files")
    c.files["C:\\audit\\Example.MKV"] = {is_file = true}
    c.files["C:\\audit\\Example.VID"] = {is_file = true}
    c.files["C:\\audit\\Example.mp4"] = {is_dir = true}
    c.files["C:\\audit\\Music.mp3"] = {is_file = true}
    local inputs = {
        {path = "Example.MKV", accepted = true, looked_up = true},
        {path = "Example.VID", accepted = true, looked_up = true},
        {path = "Example.mp4", looked_up = true},
        {path = "Absent.webm", looked_up = true, notice = "The selected file could not be opened."},
        {path = "Music.mp3", looked_up = false, notice = "This file extension is not supported."},
        {path = "https://example.invalid/file.mp4", looked_up = false},
        {path = "\\\\example.invalid\\share\\file.mp4", looked_up = false},
    }
    for _, row in ipairs(inputs) do
        c.props.path, c.props["stream-open-filename"] = row.path, nil
        c.lookups = {}
        c.hooks.on_load()
        check((c.props["stream-open-filename"] == nil) == (row.accepted == true), row.path)
        check((#c.lookups > 0) == row.looked_up, "lookup policy: " .. row.path)
        if row.notice then
            c.events["end-file"]({reason = "error"})
            check(c.notice == row.notice, "incorrect open error: " .. row.path)
        end
    end
end)

run("audio-only, cover-art-only and image-only inputs are stopped", function()
    local c = fresh()
    load_source("local_files")
    for _, tracks in ipairs({
        {{type = "audio"}}, {{type = "video", albumart = true}}, {{type = "video", image = true}},
    }) do
        c.props["track-list"], c.commands = tracks, {}
        c.events["file-loaded"]()
        check(c.commands[1] and c.commands[1][1] == "stop", "non-video file was not stopped")
    end
    c.props["track-list"], c.commands = {{type = "video"}}, {}
    c.events["file-loaded"]()
    check(#c.commands == 0, "video should continue")
end)

run("file picker suppresses duplicates and recovers on cancel and error", function()
    local c = fresh()
    load_source("local_files")
    c.messages["open-video"]()
    c.messages["open-video"]()
    check(c.picker_requests == 1, "duplicate picker request")
    check(c.picker_command:find("*.vid", 1, true), "VID missing from the video picker")
    c.callback(true, {status = 0, stdout = ""})
    check(#c.commands == 0, "cancel must not open a file")
    c.messages["open-video"]()
    c.callback(false, nil)
    check(c.notice and c.notice:find("Could not open", 1, true), "missing failure notice")
    c.messages["open-video"]()
    check(c.picker_requests == 3, "picker did not recover")
    c.files["C:\\audit\\clip.vid"] = {is_file = true}
    c.callback(true, {status = 0, stdout = "clip.vid\r\n"})
    check(c.commands[1] and c.commands[1][2] == "C:\\audit\\clip.vid", "picker did not open VID")
end)

run("drop dispatch checks the first generated path", function()
    local c = fresh()
    load_source("local_files")
    c.files["C:\\audit\\clip.vid"] = {is_file = true}
    local observe = c.observations["dropped-files"]
    observe(nil, {files = {"clip.vid"}})
    check(c.commands[1] and c.commands[1][1] == "loadfile", "drop did not request playback")
    local count = #c.commands
    observe(nil, {files = {"notes.txt"}})
    check(#c.commands == count, "invalid dropped file was opened")
    check(c.notice == "This file extension is not supported.", "incorrect drop error")
end)

run("mapped and unknown drives are rejected before looking up a file", function()
    local c = fresh()
    load_source("local_files")
    for _, drive in ipairs({"M", "Z"}) do
        c.props.path = drive .. ":\\audit\\clip.mkv"
        c.files[c.props.path] = {is_file = true}
        c.hooks.on_load()
        check(#c.lookups == 0 and c.props["stream-open-filename"] == "null://", "non-local lookup")
    end
end)

run("out-of-range profile values revert to defaults and settings clamp at 50–150", function()
    local c = fresh()
    c.saved = {InterfaceScale = 9001, SkipSeconds = 17}
    load_source("controller")
    c.observations["idle-active"](nil, false)
    c.observations.pause(nil, true)
    c.observations.duration(nil, 24)
    c.observations["time-pos"](nil, 12)
    c.tick()
    check(c.overlay.data:find("}10", 1, true), "default skip was not restored")
    c.messages["player-settings"]()
    c.tick()
    check(c.overlay.data:find("}100%", 1, true), "default UI size was not restored")
    c.messages["player-settings-focus"]()
    c.messages["player-settings-focus"]()
    for _ = 1, 30 do c.messages["player-seek"]("-1") end
    c.tick()
    check(c.writes.InterfaceScale == 50 and c.overlay.data:find("}50%", 1, true), "lower bound did not clamp")
    for _ = 1, 40 do c.messages["player-seek"]("1") end
    c.tick()
    check(c.writes.InterfaceScale == 150 and c.overlay.data:find("}150%", 1, true), "upper bound did not clamp")
end)

run("viewport sweep, including narrow and extreme aspect ratios", function()
    local c = fresh()
    c.saved = {InterfaceScale = 50}
    load_source("controller")
    c.observations["idle-active"](nil, false)
    c.observations.pause(nil, true)
    c.observations.duration(nil, 24)
    c.observations["time-pos"](nil, 12)
    local widths, heights = {1, 242, 320, 450, 768, 1120, 1920, 3840}, {1, 140, 180, 330, 630, 1080, 2160}
    for _, w in ipairs(widths) do
        for _, h in ipairs(heights) do
            c.w, c.h = w, h
            c.tick()
            check(c.overlay.res_x == w and c.overlay.res_y == h, "stale viewport")
            for _, box in pairs(c.areas) do
                check(box[1] >= 0 and box[2] >= 0 and box[3] <= w and box[4] <= h,
                    "hit area extends beyond viewport")
            end
        end
    end
    print("Sweep:", #widths * #heights, "dimensions")
end)

run("paused overlay skips all drawing and still redraws when state changes", function()
    local c = fresh()
    load_source("controller")
    c.observations["idle-active"](nil, false)
    c.observations.pause(nil, true)
    c.observations.duration(nil, 24)
    c.observations["time-pos"](nil, 12)
    c.tick()
    local before_updates, before_escapes = c.overlay_updates, c.escapes
    for _ = 1, 900 do c.tick() end
    check(c.overlay_updates == before_updates and c.escapes == before_escapes, "steady state rebuilt drawing")
    c.observations.volume(nil, 22)
    c.tick()
    check(c.overlay_updates == before_updates + 1 and c.escapes > before_escapes, "state change did not redraw")
    print("Paused steady state: 900 ticks, 0 text escapes, 0 submitted frames")
end)

run("video border mode changes and persists independently of audio and seek preferences", function()
    local c = fresh()
    c.saved.SkipSeconds = 5
    load_source("controller")
    c.observations["idle-active"](nil, false)
    check(c.props["options/background-color"] == "#101319", "default border color")
    c.messages["player-settings"]()
    for _ = 1, 3 do c.messages["player-settings-focus"]() end
    c.messages["player-seek"]("1")
    check(c.props["options/background-color"] == "#000000" and c.writes.VideoBorders == 2, "Black failed")
    c.messages["player-seek"]("1")
    check(c.props["options/border-background"] == "blur" and c.writes.VideoBorders == 3, "Blur failed")
    check(c.props["options/video-zoom"] == nil, "Blur resized the picture")
    c.messages["player-seek"]("1")
    check(c.writes.VideoBorders == 4 and c.props["options/video-zoom"] < 0, "Ambient did not inset the picture")
    c.props["osd-dimensions"] = {w = c.w, h = c.h, ml = 140, mr = 140, mt = 79, mb = 79}
    c.tick()
    check(c.props["options/background-blur-radius"] == 4, "Ambient did not use the softer projection radius")
    check(c.writes.SkipSeconds == nil, "border option wrote another preference")
    c.observations["idle-active"](nil, true)
    check(c.props["options/border-background"] == "color", "idle background did not restore")
    check(c.props["options/video-zoom"] == 0 and c.props["options/background-blur-radius"] == 36,
        "idle kept the Ambient renderer settings")
end)

run("compact controls follow UI size and stay inside the window", function()
    fresh()
    local view = require("view")
    local state = {pip = true, paused = true, opacity = 1, x = -1, y = -1}
    for _, size in ipairs({{384, 216}, {224, 398}, {100, 160}}) do
        local hit_width = 0
        for _, percent in ipairs({50, 100, 150}) do
            local _, layout = view.render(size[1], size[2], state, {scale = percent, border = 1, skip = 5})
            local previous
            for index, name in ipairs({"skip-back", "pause", "skip-forward"}) do
                local button = layout.buttons[index + 1]
                check(button.action == name and button.x1 >= layout.bottom.x1 and button.x2 <= layout.bottom.x2,
                    "compact button is missing or outside its mouse area")
                if previous then check(previous.x2 < button.x1, "compact button hitboxes overlap") end
                previous = button
            end
            local width = layout.buttons[3].x2 - layout.buttons[3].x1
            check(width >= hit_width and (size[1] < 200 or width > hit_width), "compact UI size was ignored")
            hit_width = width
        end
    end
end)

run("compact right-click routes to native Playback and uses readable follow-up menus", function()
    local c = fresh()
    package.loaded.mini_player = {active = function() return true end, update = function() end}
    load_source("main")
    start_video(c, "Compact click.mkv")
    c.tick()
    c.mouse = {x = 2, y = 2, hover = true}
    local right = c.named_bindings["player-video-MBTN_RIGHT"]
    right({event = "down"})
    right({event = "up"})
    local entries = c.props["menu-data"]
    check(c.commands[#c.commands][1] == "context-menu" and entries[#entries].title == "Exit Picture-in-Picture",
        "right-click did not open the native menu from the window margin")
    local id, index = entries[1].cmd:match("(%d+) (%d+)$")
    c.messages["player-playback-popup"](id, index)
    check(c.track_menu.prompt == "Playback speed" and c.track_menu.console_opt_overrides.scale_with_window == "no",
        "native item did not open the readable in-video speed picker")
    c.choose()
    c.messages["player-playback-popup"](id, index)
    check(not c.track_menu, "native menu command could be applied twice")
end)

run("video click respects controls, cancellation, and modal selection", function()
    local c = fresh()
    c.props["osd-dimensions"] = {w = c.w, h = c.h, ml = 0, mr = 0, mt = 0, mb = 0}
    load_source("main")
    start_video(c, "Click test.mkv")
    c.tick()
    local left = c.named_bindings["player-video-MBTN_LEFT"]
    local right = c.named_bindings["player-video-MBTN_RIGHT"]
    c.mouse = {x = c.w / 2, y = c.h / 2, hover = true}
    left({event = "down"})
    left({event = "up", canceled = true})
    check(#c.commands == 0, "native drag canceled but changed pause")
    left({event = "down"})
    left({event = "up"})
    check(#c.commands == 1 and table.concat(c.commands[1], " ") == "cycle pause", "picture did not toggle once")
    c.mouse.y = c.h - 15
    left({event = "press"})
    check(#c.commands == 1, "video binding took a click from the transport")
    c.mouse.y = c.h / 2
    right({event = "down"})
    right({event = "up"})
    check(c.track_menu and c.track_menu.prompt == "Playback", "right-click did not open Playback")
    check(c.track_menu.items[#c.track_menu.items] == "Picture-in-Picture", "missing Picture-in-Picture action")
    left({event = "press"})
    check(#c.commands == 1, "input leaked through the Playback menu")
end)

run("subtitle picker rejects network paths and ignores results for a closed video", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Current.mkv")
    c.messages["player-tracks"]()
    c.choose(#c.track_menu.items)
    local lookups = #c.lookups
    c.callback(true, {status = 0, stdout = "M:\\outside.srt\r\n"})
    check(#c.lookups == lookups and #c.commands == 0, "looked up a subtitle on a mapped drive")
    c.messages["player-tracks"]()
    c.choose(#c.track_menu.items)
    end_video(c, "stop")
    start_video(c, "Another.mkv")
    c.files["C:\\audit\\Captions.srt"] = {is_file = true}
    c.callback(true, {status = 0, stdout = "C:\\audit\\Captions.srt\r\n"})
    check(#c.commands == 0, "added subtitles after changing video")
    c.messages["player-tracks"]()
    c.choose(#c.track_menu.items)
    c.callback(true, {status = 0, stdout = "C:\\audit\\Captions.srt\r\n"})
    check(c.commands[1][1] == "sub-add" and c.commands[1][3] == "cached", "local subtitles did not load")
end)

run("next video uses numerical ordering and only eligible local media", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Episode 2.mkv")
    c.directory = {"Episode 50.mkv", "Episode 3.txt", "Episode 10.vid", "Episode 2.mkv", "Episode 1.mkv"}
    c.files["C:\\audit\\Episode 10.vid"] = {is_file = true}
    c.messages["player-next-video"]()
    check(c.commands[1][2] == "C:\\audit\\Episode 10.vid", "incorrect next episode")
    end_video(c, "eof")
    c.messages["player-next-video"]()
    check(c.commands[2][2] == "C:\\audit\\Episode 10.vid", "cannot advance after finishing an episode")
end)

run("folder picker keeps the current episode selected and reopens after EOF", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Episode 2.mkv")
    c.directory = {"Episode 10.mkv", "notes.txt", "Episode 2.mkv", "Episode 1.mp4"}
    c.files["C:\\audit\\Episode 10.mkv"] = {is_file = true}
    c.messages["player-browse-folder"]()
    check(c.track_menu.default_item == 2, "the current episode is not selected")
    check(#c.track_menu.items == 3 and c.track_menu.items[1] == "Episode 1.mp4" and
        c.track_menu.items[2] == "Episode 2.mkv  (current video)" and
        c.track_menu.items[3] == "Episode 10.mkv", "wrong eligible episode order")
    end_video(c, "eof")
    check(#c.commands == 0, "a closing menu opened a video")
    c.messages["player-browse-folder"]()
    c.choose(3)
    check(c.commands[1][2] == "C:\\audit\\Episode 10.mkv", "cannot select an episode after EOF")
end)

run("another launch replaces playback with the first valid local file", function()
    local c = fresh()
    load_source("main")
    c.files["C:\\audit\\Episode 10.vid"] = {is_file = true}
    c.files["C:\\audit\\Episode 20.mkv"] = {is_file = true}
    c.messages["launcher-open-videos"]("M:\\outside.mkv", "https://example.org/movie.mp4")
    check(#c.commands == 0 and #c.lookups == 0, "a disallowed path interrupted playback")
    c.messages["launcher-open-videos"]("M:\\outside.mkv", "C:\\audit\\Episode 10.vid",
        "C:\\audit\\Episode 20.mkv")
    check(#c.commands == 2 and c.commands[1][2] == "C:\\audit\\Episode 10.vid" and
        c.commands[1][3] == "replace" and c.commands[2][3] == "append", "wrong launch order")
end)

run("resume survives an unopened prompt and clears after completion or opt-out", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Episode 2.mkv")
    c.props["time-pos"] = 12.75
    end_video(c, "quit")
    local key, timestamp = next(c.positions)
    check(key and #key == 16 and timestamp == 12750, "resume position was not recorded")

    start_video(c, "Episode 2.mkv")
    check(c.props.pause and c.track_menu.items[1] == "Resume at 0:12", "resume choice not shown")
    end_video(c, "quit")
    check(c.positions[key] == timestamp and c.props.pause == false, "abandoned prompt changed position or pause")

    start_video(c, "Episode 2.mkv")
    c.choose(1)
    check(c.commands[1][3] == 12.75 and not c.props.pause, "resume did not seek and restore playback")
    c.props["time-pos"] = 24
    end_video(c, "eof")
    check(next(c.positions) == nil, "finished video remained in resume history")

    start_video(c, "Episode 2.mkv")
    c.props["time-pos"] = 13
    end_video(c, "stop")
    c.messages["player-playback"]()
    c.choose(3)
    c.choose(2)
    start_video(c, "Episode 2.mkv")
    check(c.writes.RememberPositions == 0 and next(c.positions) == nil and not c.track_menu, "opt-out failed")
end)

run("timeline hover shows the timestamp and starts the first request immediately", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Scene.mkv")
    c.props.vid = 1
    c.observations.duration(nil, 24)
    c.mouse = {x = 560, y = 550, hover = true}
    c.tick()
    check(c.overlay.data:find("}0:12", 1, true), "preview timestamp was not visible")
    local request = c.thumbnails[1]
    check(request and request.command.playback_only, "no immediate thumbnail request")
    local args = request.command.args
    check(args[1] == "C:\\audit\\runtime\\mpv.exe" and args[#args - 1] == "--"
        and args[#args] == c.props.path, "wrong engine or media path")
    check(table.concat(args, " "):find("--start=12", 1, true), "hover mapped to the wrong frame")
    request.done(true, {status = 0, stdout = string.rep("\0", 192 * 108 * 4)})
    c.tick()
    check(#c.drawn == 1 and c.drawn[1][6] == 0, "valid frame not rendered")
    c.tick()
    check(#c.drawn == 1, "unchanged preview was resubmitted")
    c.mouse.hover = false
    c.tick()
    check(c.commands[#c.commands][1] == "overlay-remove", "frame remained after losing hover")
    check(not c.overlay.data:find("}0:12", 1, true), "timestamp remained after losing hover")
end)

run("moving hover keeps the current image and decodes the newest target with no backlog", function()
    local c = fresh()
    load_source("main")
    start_video(c, "Moving.mkv")
    c.props.vid = 1
    local preview = require("timeline_preview")
    local region = {x = 20, y = 20, w = 176, h = 99, seconds = 6, duration = 24}
    local function move(time, seconds)
        c.time, region.seconds, region.x = time, seconds, seconds * 8
        preview.update(region)
    end
    local function deliver(index, marker)
        c.thumbnails[index].done(true, {status = 0, stdout = marker:rep(192 * 108 * 4)})
    end
    local function requested(index, seconds)
        return table.concat(c.thumbnails[index].command.args, " "):find("--start=" .. seconds .. " ", 1, true)
    end
    move(0, 6)
    deliver(1, "a")
    move(.05, 7)
    check(#c.thumbnails == 1 and #c.drawn == 1 and c.drawn[1][3] == 56, "fallback missing or worker not rate limited")
    move(.13, 9)
    move(.15, 12)
    move(.25, 16)
    check(#c.thumbnails == 2 and requested(2, 9), "pointer movement queued old targets")
    deliver(2, "b")
    move(.28, 18)
    check(#c.thumbnails == 3 and requested(3, 18) and c.copies[#c.copies] == "b", "preview did not refresh during movement")
    move(.30, 6)
    deliver(3, "c")
    preview.update(region)
    check(c.copies[#c.copies] == "a", "late decode displaced the cached cursor match")
    check(#c.commands == 0, "moving pointer removed the bitmap")
    preview.update(nil)
    check(c.commands[1][1] == "overlay-remove", "leaving the rail kept the bitmap")
end)

run("volume restores zero, defaults to 50, and debounces and flushes real changes", function()
    local c = fresh()
    load_source("main")
    check(c.props.volume == 50, "missing volume should start at 50")
    c = fresh()
    c.saved.Volume = 0
    load_source("main")
    check(c.props.volume == 0, "zero was not restored")
    local timer = c.timers[1]
    check(not timer.active and c.writes.Volume == nil, "startup tried to save the profile")
    c.observations.volume(nil, 42)
    c.observations.volume(nil, 37.2)
    check(timer.active and c.writes.Volume == nil, "volume writes were not delayed")
    timer:fire()
    check(c.writes.Volume == 37, "settled volume was not saved")
    c.props.volume = 0
    c.observations.volume(nil, 0)
    c.events.shutdown()
    check(c.writes.Volume == 0 and not timer.active, "shutdown did not flush changed volume")
end)

run("timeline requests are bounded, stale jobs are discarded, and malformed frames fall back", function()
    local c = fresh()
    load_source("main")
    start_video(c, "First.mkv")
    c.props.vid = 1
    local preview = require("timeline_preview")
    local region = {x = 20, y = 20, w = 176, h = 99, seconds = 6, duration = 24}
    preview.update(region)
    c.time = .2
    preview.update(region)
    region.seconds = 15
    c.time = .5
    preview.update(region)
    check(#c.thumbnails == 1, "more than one process in flight")
    c.time = 3
    preview.update(region)
    check(#c.aborted == 1 and c.aborted[1] == 1, "timed-out job did not stop")
    end_video(c, "stop")
    check(#c.aborted == 1, "already canceled job was canceled twice")
    start_video(c, "Second.mkv")
    c.thumbnails[1].done(true, {status = 0, stdout = string.rep("\0", 192 * 108 * 4)})
    preview.update(region)
    c.time = 3.2
    preview.update(region)
    local latest = c.thumbnails[2]
    check(latest and latest.command.args[#latest.command.args] == c.props.path, "wrong media on retry")
    latest.done(true, {status = 0, stdout = "short frame"})
    c.time = 4
    preview.update(region)
    check(#c.drawn == 0 and #c.thumbnails == 2, "unexpected render or keep retrying on bad data")
end)
