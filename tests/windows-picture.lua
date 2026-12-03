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
    for _ = 1, 8 do
        if user.GetForegroundWindow() == backdrop then break end
        step()
    end
    local focused = user.GetForegroundWindow() == backdrop
    local below = user.GetWindow(window, 2) -- GW_HWNDNEXT walks toward the back of the Z order.
    while below ~= nil and below ~= backdrop do below = user.GetWindow(below, 2) end
    user.DestroyWindow(backdrop)
    check(below == backdrop, "PiP stayed above the borderless fixture")
    if focused then
        check(true, "borderless fixture kept keyboard focus below PiP")
    else
        log:write("SKIP Windows did not move keyboard focus to the synthetic window\n")
        log:flush()
    end
end

local function key(key_name)
    mp.commandv("keypress", key_name)
    step()
end

local function screenshot(name)
    assert(mp.commandv("screenshot-to-file", output .. "/" .. name .. ".png", "window"))
end

local function screenshot_pixels()
    local image = assert(mp.command_native({"screenshot-raw", "window", "bgra"}))
    local function pixel(x, y)
        local at = 1 + math.floor(image.h * y) * image.stride + math.floor(image.w * x) * 4
        local b, g, r = image.data:byte(at, at + 2)
        return {r, g, b}
    end
    return pixel
end

local function color_distance(a, b)
    return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3])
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
    local reference = screenshot_pixels()
    key("s")
    key("TAB")
    key("TAB")
    key("TAB")
    key("RIGHT")
    key("ESC")
    wait_for(function()
        local d = mp.get_property_native("osd-dimensions", {})
        return d.ml and math.abs(d.ml / d.w - 0.20) < 0.015 and math.abs(d.mr / d.w - 0.20) < 0.015
            and math.abs(d.mt / d.h - 0.20) < 0.015 and math.abs(d.mb / d.h - 0.20) < 0.015
    end, "centered sharp foreground inset")
    screenshot("ambient-first")
    local projection = screenshot_pixels()
    for _, point in ipairs({{0.13, 0.14}, {0.88, 0.16}, {0.10, 0.52}, {0.91, 0.43}, {0.88, 0.84}}) do
        local px, py = point[1], point[2]
        assert(color_distance(projection(px, py), reference(px, py)) < 65,
            string.format("scene landmark did not extend to the expected point %.2f, %.2f", px, py))
    end
    check(color_distance(projection(0.13, 0.14), projection(0.25, 0.14)) > 150,
        "Ambient preserved the cloud silhouette and scene landmarks in the enlarged projection")
    for _, point in ipairs({{0.01, 0.01}, {0.99, 0.01}, {0.01, 0.99}, {0.99, 0.99}}) do
        local px, py = point[1], point[2]
        assert(color_distance(projection(px, py), reference(px, py)) < 32, "Ambient darkened a corner")
    end
    check(color_distance(projection(0.50, 0.50), reference(0.50, 0.50)) < 25,
        "Ambient retained the sharp foreground and dropped the corner mask")
    mp.commandv("seek", 11, "absolute+exact")
    wait_for(function() return math.abs(mp.get_property_number("time-pos", -1) - 11) < 0.12 end, "paused seek")
    step()
    screenshot("ambient-second")
    local after_seek = screenshot_pixels()
    check(not playing() and color_distance(after_seek(0.91, 0.43), projection(0.91, 0.43)) > 120,
        "Ambient updated the projected landmark after a paused seek")
    mp.commandv("seek", 2, "absolute+exact")
    wait_for(function() return math.abs(mp.get_property_number("time-pos", -1) - 2) < 0.12 end, "return to first scene")
    mp.set_property_bool("pause", false)
    for _ = 1, 28 do step() end
    screenshot("ambient-with-controls-hidden")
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
