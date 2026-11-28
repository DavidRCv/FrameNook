local modules_path = arg[1] or "config/scripts/player"
package.path = modules_path .. "/?.lua;" .. package.path
local module_names = {"main", "controller", "local_files", "view", "drawing", "icons", "borders", "geometry", "preferences", "windows"}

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
        files = {}, saved = {}, bindings = {}, drives = {["C:\\"] = 3, ["M:\\"] = 4},
    }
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
    mp.set_property = function(key, value) ctx.props[key] = value end
    mp.set_property_number = mp.set_property
    mp.set_property_bool = mp.set_property
    mp.osd_message = function(message) ctx.notice = message end
    mp.msg = {warn = function() end, error = function() end}
    mp.add_hook = function(name, _, fn) ctx.hooks[name] = fn end
    mp.register_event = function(name, fn) ctx.events[name] = fn end
    mp.observe_property = function(name, _, fn) ctx.observations[name] = fn end
    mp.register_script_message = function(name, fn) ctx.messages[name] = fn end
    mp.commandv = function(...) ctx.commands[#ctx.commands + 1] = {...}; return true end
    mp.command_native = function(command)
        if command[1] == "escape-ass" then
            ctx.escapes = ctx.escapes + 1
            return command[2]
        end
        if command[1] == "expand-path" then return "C:/audit/player-settings.ini" end
    end
    mp.command_native_async = function(command, callback)
        ctx.picker_requests = (ctx.picker_requests or 0) + 1
        ctx.callback = callback
    end
    mp.create_osd_overlay = function() return overlay end
    mp.set_key_bindings = function(bindings, name) ctx.bindings[name] = bindings end
    mp.set_mouse_area = function(x, y, right, bottom, name) ctx.areas[name] = {x, y, right, bottom} end
    mp.enable_key_bindings = function(name) ctx.enabled[name] = true end
    mp.disable_key_bindings = function(name) ctx.enabled[name] = nil end
    mp.add_periodic_timer = function(interval, fn) ctx.interval, ctx.tick = interval, fn end

    local utils = {
        getenv = os.getenv,
        getcwd = function() return "C:\\audit" end,
        join_path = function(root, path)
            if path:match("^%a:[/\\]") or path:sub(1, 2) == "\\\\" then return path end
            return root .. "\\" .. path
        end,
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
        GetPrivateProfileIntW = function(_, key, fallback)
            return ctx.saved[key.value] or fallback
        end,
        WritePrivateProfileStringW = function(_, key, value)
            ctx.writes[key.value] = tonumber(value.value)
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
    package.loaded["mp.input"] = {select = function(spec) ctx.track_menu = spec end, terminate = function() end}
    package.loaded["ffi"] = {
        cdef = function() end,
        new = function() return {} end,
        load = function() return windows end,
    }
    return ctx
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
    c.files["C:\\audit\\Example.mp4"] = {is_dir = true}
    c.files["C:\\audit\\Music.mp3"] = {is_file = true}
    local inputs = {
        {path = "Example.MKV", accepted = true, looked_up = true},
        {path = "Example.mp4", looked_up = true},
        {path = "Absent.webm", looked_up = true},
        {path = "Music.mp3", looked_up = false},
        {path = "https://example.invalid/file.mp4", looked_up = false},
        {path = "\\\\example.invalid\\share\\file.mp4", looked_up = false},
    }
    for _, row in ipairs(inputs) do
        c.props.path, c.props["stream-open-filename"] = row.path, nil
        c.lookups = {}
        c.hooks.on_load()
        check((c.props["stream-open-filename"] == nil) == (row.accepted == true), row.path)
        check((#c.lookups > 0) == row.looked_up, "lookup policy: " .. row.path)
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
    c.callback(true, {status = 0, stdout = ""})
    check(#c.commands == 0, "cancel must not open a file")
    c.messages["open-video"]()
    c.callback(false, nil)
    check(c.notice and c.notice:find("Could not open", 1, true), "missing failure notice")
    c.messages["open-video"]()
    check(c.picker_requests == 3, "picker did not recover")
end)

run("drop dispatch checks the first generated path", function()
    local c = fresh()
    load_source("local_files")
    c.files["C:\\audit\\clip.mkv"] = {is_file = true}
    local observe = c.observations["dropped-files"]
    observe(nil, {files = {"clip.mkv"}})
    check(c.commands[1] and c.commands[1][1] == "loadfile", "drop did not request playback")
    local count = #c.commands
    observe(nil, {files = {"notes.txt"}})
    check(#c.commands == count, "invalid dropped file was opened")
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
    check(c.props["options/border-background"] == "blur" and c.writes.VideoBorders == 3, "Ambient failed")
    check(c.writes.SkipSeconds == nil, "border option wrote another preference")
    c.observations["idle-active"](nil, true)
    check(c.props["options/border-background"] == "color", "idle background did not restore")
end)
