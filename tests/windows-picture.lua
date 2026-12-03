-- Copy into config/scripts in a disposable package extraction and open the fixture with FrameNook.exe.
local mp = require("mp")
local ffi = require("ffi")
local bit = require("bit")
local output = assert(os.getenv("FRAMENOOK_PICTURE_RESULTS"))
local log = assert(io.open(output .. "/picture.log", "w"))

ffi.cdef[[
    typedef struct { long left, top, right, bottom; } TestPictureRect;
    int __stdcall GetWindowRect(void *window, TestPictureRect *rect);
    intptr_t __stdcall GetWindowLongPtrW(void *window, int index);
    int __stdcall PostMessageW(void *window, unsigned int message, uintptr_t keys, intptr_t point);
    int __stdcall IsZoomed(void *window);
    void * __stdcall CreateWindowExA(unsigned long exstyle, const char *class_name, const char *title,
        unsigned long style, int x, int y, int width, int height, void *owner, void *menu, void *module, void *param);
    int __stdcall ShowWindow(void *window, int command);
    int __stdcall SetForegroundWindow(void *window);
    void * __stdcall GetForegroundWindow(void);
    void * __stdcall GetWindow(void *window, unsigned int command);
    int __stdcall DestroyWindow(void *window);
]]
local user = ffi.load("user32")

local function step()
    coroutine.yield()
end

local function check(value, label)
    assert(value, label)
    log:write("PASS ", label, "\n")
    log:flush()
end

local function wait_for(predicate, label)
    for _ = 1, 100 do
        if predicate() then return end
        step()
    end
    error(label .. " timed out")
end

local function bounds(window)
    local rect = ffi.new("TestPictureRect[1]")
    assert(user.GetWindowRect(window, rect) ~= 0)
    return {rect[0].left, rect[0].top, rect[0].right, rect[0].bottom}
end

local function same_bounds(first, second)
    for i = 1, 4 do
        if math.abs(first[i] - second[i]) > 1 then return false end
    end
    return true
end

local function check_foreground(window)
    local rect = bounds(window)
    local backdrop = user.CreateWindowExA(0x80, "STATIC", "FrameNook borderless focus check",
        0x80000000, rect[1], rect[2], rect[3] - rect[1], rect[4] - rect[2], nil, nil, nil, nil)
    assert(backdrop ~= nil, "could not create the borderless focus fixture")
    user.ShowWindow(backdrop, 5)
    user.SetForegroundWindow(backdrop)
    local focused = user.GetForegroundWindow() == backdrop
    local below = user.GetWindow(window, 2) -- GW_HWNDNEXT walks toward the back of the Z order.
    while below ~= nil and below ~= backdrop do below = user.GetWindow(below, 2) end
    user.DestroyWindow(backdrop)
    check(focused and below == backdrop, "PiP stayed above the borderless fixture while it held keyboard focus")
end

local function key(key_name)
    mp.commandv("keypress", key_name)
    step()
end

local function screenshot(name)
    assert(mp.commandv("screenshot-to-file", output .. "/" .. name .. ".png", "window"))
end

local function ambient_pixels()
    local image = assert(mp.command_native({"screenshot-raw", "window", "bgra"}))
    local function pixel(x, y)
        local at = 1 + math.floor(image.h * y) * image.stride + math.floor(image.w * x) * 4
        local b, g, r = image.data:byte(at, at + 2)
        return {r, g, b}
    end
    return pixel(0.5, 0.5), pixel(0.5, 0.105), pixel(0.5, 0.02), pixel(0.105, 0.5)
end

local function pick_last()
    -- Speed, timing, two folder actions, and three preferences precede PiP in this fixture.
    for _ = 1, 7 do key("DOWN") end
    key("ENTER")
end

local function picture_click(window, button, x, y)
    local point = y * 65536 + x
    assert(user.PostMessageW(window, 0x0200, 0, point) ~= 0)
    step()
    local down, up, mask = 0x0201, 0x0202, 1
    if button == "right" then down, up, mask = 0x0204, 0x0205, 2 end
    assert(user.PostMessageW(window, down, mask, point) ~= 0)
    step()
    assert(user.PostMessageW(window, up, 0, point) ~= 0)
    step()
end

local function test()
    wait_for(function() return mp.get_property_number("window-id") and mp.get_property_number("duration", 0) > 0 end,
        "video window")
    local id = mp.get_property_number("window-id")
    local window = ffi.cast("void *", id)
    local original = bounds(window)
    local w, h = mp.get_osd_size()
    local x, y = math.floor(w / 2), math.floor(h / 2)
    local playing = function() return not mp.get_property_bool("pause") end
    local menu_open = function() return mp.get_property_bool("user-data/mpv/console/open") end
    local topmost = function() return bit.band(tonumber(user.GetWindowLongPtrW(window, -20)), 8) ~= 0 end
    local framed = function() return bit.band(tonumber(user.GetWindowLongPtrW(window, -16)), 0x10000) ~= 0 end

    -- Let the transport fade before exercising native Windows mouse messages.
    for _ = 1, 30 do step() end
    picture_click(window, "left", x, y)
    wait_for(function() return not playing() end, "left-click pause")
    picture_click(window, "left", x, y)
    wait_for(playing, "left-click resume")
    check(playing(), "native picture click paused and resumed")

    picture_click(window, "right", x, y)
    wait_for(menu_open, "right-click menu while playing")
    key("ESC")
    check(playing() and not menu_open(), "opening and dismissing Playback while playing preserved pause state")
    key("SPACE")
    mp.set_property_number("speed", 1.25)
    mp.commandv("seek", 2, "absolute+exact")
    wait_for(function() return math.abs(mp.get_property_number("time-pos", -1) - 2) < 0.12 end, "seek before PiP")
    picture_click(window, "right", x, y)
    wait_for(menu_open, "right-click menu while paused")
    pick_last()
    wait_for(function() return topmost() and not framed() and bounds(window)[3] - bounds(window)[1] < original[3] - original[1] end,
        "borderless PiP from right-click Playback")
    check(mp.get_property_number("window-id") == id and not playing() and mp.get_property_number("speed") == 1.25,
        "PiP reused the same window and preserved pause and playback speed")
    check(math.abs(mp.get_property_number("time-pos") - 2) < 0.12, "PiP preserved playback position")
    screenshot("picture-in-picture")
    check_foreground(window)
    key("ESC")
    wait_for(function() return framed() and not topmost() and same_bounds(original, bounds(window)) end, "previous normal window")
    check(mp.get_property_number("window-id") == id and not playing() and
        mp.get_property_number("speed") == 1.25 and math.abs(mp.get_property_number("time-pos") - 2) < 0.12,
        "PiP preserved the same window, pause, speed, and position when restoring")

    key("f")
    wait_for(function() return mp.get_property_bool("fullscreen") and not framed() end, "fullscreen")
    key("p")
    pick_last()
    wait_for(function() return topmost() and not mp.get_property_bool("fullscreen") end, "PiP from fullscreen")
    key("ESC")
    wait_for(function() return mp.get_property_bool("fullscreen") and not topmost() end, "restored fullscreen")
    key("f")
    wait_for(function() return framed() and same_bounds(original, bounds(window)) end, "normal bounds after fullscreen")
    check(true, "PiP restored fullscreen and original normal bounds")

    mp.set_property_bool("window-maximized", true)
    wait_for(function() return user.IsZoomed(window) ~= 0 end, "maximized window")
    key("p")
    pick_last()
    wait_for(function() return topmost() and user.IsZoomed(window) == 0 end, "PiP from maximized")
    key("ESC")
    wait_for(function() return user.IsZoomed(window) ~= 0 and not topmost() end, "restored maximized")
    mp.set_property_bool("window-maximized", false)
    wait_for(function() return framed() and same_bounds(original, bounds(window)) end, "normal bounds after maximizing")
    check(true, "PiP restored maximized and original normal bounds")

    key("s")
    key("TAB")
    key("TAB")
    key("TAB")
    key("RIGHT")
    key("RIGHT")
    key("ESC")
    screenshot("blur")
    check(mp.get_property_number("video-zoom") == 0, "Blur retained the normal video viewport")
    key("s")
    key("TAB")
    key("TAB")
    key("TAB")
    key("RIGHT")
    key("ESC")
    wait_for(function()
        local d = mp.get_property_native("osd-dimensions", {})
        return d.ml and d.ml > 20 and d.mr > 20 and d.mt > 20 and d.mb > 20
    end, "four Ambient margins")
    screenshot("ambient-red")
    local picture, glow, edge, left_glow = ambient_pixels()
    check(picture[1] > 230 and glow[1] > 120 and edge[1] < glow[1] - 30 and left_glow[1] > 120,
        "Ambient left the red picture bright and faded the top and side glow toward the perimeter")
    mp.commandv("seek", 11, "absolute+exact")
    wait_for(function() return math.abs(mp.get_property_number("time-pos", -1) - 11) < 0.12 end, "paused seek")
    step()
    screenshot("ambient-blue")
    picture, glow = ambient_pixels()
    check(not playing() and picture[3] > 230 and glow[3] > 120 and glow[1] < 60,
        "Ambient switched to blue immediately after a paused seek")
end

local runner = coroutine.create(test)
mp.register_event("file-loaded", function()
    local timer
    timer = mp.add_periodic_timer(0.10, function()
        local ok, failure = coroutine.resume(runner)
        if not ok or coroutine.status(runner) == "dead" then
            timer:kill()
            log:write(ok and "DONE\n" or "FAIL " .. tostring(failure) .. "\n")
            log:close()
            mp.commandv("quit", ok and 0 or 1)
        end
    end)
end)
