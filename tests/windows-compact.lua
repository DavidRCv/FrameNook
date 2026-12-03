-- Run in a disposable package with the Ambient projection fixture and a fresh profile.
local mp = require("mp")
local ffi = require("ffi")
local bit = require("bit")
local output = assert(os.getenv("FRAMENOOK_PICTURE_RESULTS"))
local log = assert(io.open(output .. "/compact.log", "w"))

ffi.cdef[[
    typedef struct { long x, y; } CompactTestPoint;
    typedef struct {
        unsigned long size, flags;
        void *active, *focus, *capture, *menu_owner, *move_size, *caret;
        long caret_rect[4];
    } CompactTestGuiInfo;
    typedef struct {
        unsigned long size;
        long left, top, right, bottom;
        void *menu, *submenu;
        unsigned long focus_bits;
    } CompactTestMenuInfo;
    unsigned long __stdcall GetWindowThreadProcessId(void *window, unsigned long *pid);
    int __stdcall GetGUIThreadInfo(unsigned long thread, CompactTestGuiInfo *info);
    int __stdcall GetCursorPos(CompactTestPoint *point);
    int __stdcall SetCursorPos(int x, int y);
    int __stdcall ClientToScreen(void *window, CompactTestPoint *point);
    int __stdcall PostMessageW(void *window, unsigned int message, uintptr_t keys, intptr_t point);
    int __stdcall SetForegroundWindow(void *window);
    void * __stdcall GetForegroundWindow(void);
    int __stdcall SendNotifyMessageW(void *window, unsigned int message, uintptr_t keys, intptr_t point);
    void * __stdcall FindWindowA(const char *window_class, const char *name);
    int __stdcall GetMenuBarInfo(void *window, long object, long item, CompactTestMenuInfo *info);
    void * __stdcall WindowFromPoint(CompactTestPoint point);
    void * __stdcall GetAncestor(void *window, unsigned int flag);
    void __stdcall mouse_event(unsigned long flags, unsigned long x, unsigned long y,
        unsigned long data, uintptr_t extra);
    void __stdcall keybd_event(unsigned char key, unsigned char scan, unsigned long flags, uintptr_t extra);
]]
local user = ffi.load("user32")
local original_cursor = ffi.new("CompactTestPoint[1]")
local test_cursor

local function step()
    coroutine.yield()
end

local function wait_for(predicate, label)
    for _ = 1, 70 do
        if predicate() then return end
        step()
    end
    error(label .. " timed out")
end

local function check(value, label)
    assert(value, label)
    log:write("PASS ", label, "\n")
    log:flush()
end

local function key(name)
    mp.commandv("keypress", name)
    step()
end

local function click(window, x, y)
    local point = y * 65536 + x
    assert(user.PostMessageW(window, 0x0200, 0, point) ~= 0)
    step()
    assert(user.PostMessageW(window, 0x0201, 1, point) ~= 0)
    step()
    assert(user.PostMessageW(window, 0x0202, 0, point) ~= 0)
    step()
end

local function at_time(seconds)
    return math.abs(mp.get_property_number("time-pos", -1) - seconds) < 0.12
end

local function adjust_size(direction)
    key("s")
    key("TAB")
    key("TAB")
    for _ = 1, 10 do key(direction) end
    key("ESC")
end

local function test_buttons(window, percent, seconds)
    local w, h = mp.get_osd_size()
    local base = math.max(0.55, math.min(w / 320, h / 180, 1.1))
    local scale = math.min(base * percent / 100, w / 152, h / 96)
    local y = math.floor(h - 24 * scale)
    click(window, math.floor(w / 2 + 48 * scale), y)
    wait_for(function() return at_time(2 + seconds) end, "forward button at " .. percent .. "%")
    click(window, math.floor(w / 2 - 48 * scale), y)
    wait_for(function() return at_time(2) end, "back button at " .. percent .. "%")
    check(mp.get_property_bool("pause"), string.format("PiP buttons seek %ds each way at %d%% UI size", seconds, percent))
    mp.commandv("screenshot-to-file", output .. "/compact-" .. percent .. ".png", "window")
end

local function test()
    wait_for(function() return mp.get_property_number("window-id") and mp.get_property_number("duration", 0) > 0 end,
        "video window")
    local window = ffi.cast("void *", mp.get_property_number("window-id"))
    local picker_open = function() return mp.get_property_bool("user-data/mpv/console/open") end
    local gui = ffi.new("CompactTestGuiInfo[1]")
    gui[0].size = ffi.sizeof("CompactTestGuiInfo")
    local thread = user.GetWindowThreadProcessId(window, nil)
    local function popup_window()
        local menu = user.FindWindowA("#32768", nil)
        if menu ~= nil and user.GetWindowThreadProcessId(menu, nil) == thread then return menu end
    end
    local function native_open()
        if user.GetGUIThreadInfo(thread, gui) ~= 0 and gui[0].menu_owner == window
            and bit.band(gui[0].flags, 0x14) ~= 0 then return true end
        return popup_window() ~= nil
    end
    local function open_native_menu()
        local cursor = ffi.new("CompactTestPoint[1]")
        assert(user.GetCursorPos(cursor) ~= 0 and user.GetAncestor(user.WindowFromPoint(cursor[0]), 2) == window,
            "the test cursor did not reach the mini-player")
        user.mouse_event(0x0008, 0, 0, 0, 0) -- RIGHTDOWN
        user.mouse_event(0x0010, 0, 0, 0, 0) -- RIGHTUP
    end
    local function native_key(code)
        local foreground = user.GetForegroundWindow()
        assert(native_open() and user.GetWindowThreadProcessId(foreground, nil) == thread,
            "the test popup lost keyboard focus")
        user.keybd_event(code, 0, 0, 0)
        user.keybd_event(code, 0, 2, 0)
        step()
    end
    local function place_cursor(x, y, client_window)
        local point = ffi.new("CompactTestPoint[1]")
        point[0].x, point[0].y = x, y
        if client_window then assert(user.ClientToScreen(client_window, point) ~= 0) end
        assert(user.SetCursorPos(point[0].x, point[0].y) ~= 0)
        test_cursor = point
        step()
        return user.WindowFromPoint(point[0])
    end
    local function select_popup_item(index)
        local menu = assert(popup_window(), "Windows popup window missing")
        local info = ffi.new("CompactTestMenuInfo[1]")
        info[0].size = ffi.sizeof("CompactTestMenuInfo")
        assert(user.GetMenuBarInfo(menu, -4, index, info) ~= 0, "could not measure the Windows menu item")
        local item = info[0]
        check(item.bottom - item.top >= 16, "Windows popup uses a desktop-sized menu row")
        local hit = place_cursor(math.floor((item.left + item.right) / 2), math.floor((item.top + item.bottom) / 2))
        assert(hit == menu, "menu item click was outside the test popup")
        user.mouse_event(0x0002, 0, 0, 0, 0) -- LEFTDOWN
        user.mouse_event(0x0004, 0, 0, 0, 0) -- LEFTUP
        step()
    end

    mp.set_property_bool("pause", true)
    mp.commandv("seek", 2, "absolute+exact")
    wait_for(function() return at_time(2) end, "fixed sample time")
    key("p")
    for _ = 1, 7 do key("DOWN") end
    key("ENTER")
    wait_for(function() local w = mp.get_osd_size(); return mp.get_property_bool("ontop") and w < 500 end,
        "mini-player")
    test_buttons(window, 100, 10)
    adjust_size("LEFT")
    key("s")
    key("TAB")
    key("LEFT")
    key("ESC")
    test_buttons(window, 50, 5)
    adjust_size("RIGHT")
    adjust_size("RIGHT")
    test_buttons(window, 150, 5)

    key("s")
    for _ = 1, 3 do key("TAB") end
    for _ = 1, 3 do key("RIGHT") end
    key("ESC")
    wait_for(function() return mp.get_property_number("video-zoom", 0) < 0 end, "Ambient margin in PiP")
    local w, h = mp.get_osd_size()
    local x, y = math.floor(w * 0.08), math.floor(h * 0.28)
    assert(user.GetCursorPos(original_cursor) ~= 0)
    place_cursor(x, y, window)
    user.SetForegroundWindow(window)
    step()
    open_native_menu()
    wait_for(native_open, "Windows shortcut menu over the Ambient margin")
    check(not picker_open(), "PiP right-click opened the Windows popup over the Ambient margin")
    native_key(0x1B)
    wait_for(function() return not native_open() end, "dismissal with Escape")
    check(mp.get_property_bool("pause") and at_time(2), "Escape dismissed the Windows popup and kept the playback state")

    open_native_menu()
    wait_for(native_open, "reopen Windows popup")
    local hit = place_cursor(w - 6, 6, window)
    assert(user.GetAncestor(hit, 2) == window, "outside-click test would hit another window")
    user.mouse_event(0x0002, 0, 0, 0, 0)
    user.mouse_event(0x0004, 0, 0, 0, 0)
    wait_for(function() return not native_open() end, "dismissal with an outside click")
    check(mp.get_property_bool("pause") and at_time(2), "outside click dismissed the popup without toggling playback")

    place_cursor(x, y, window)
    open_native_menu()
    wait_for(native_open, "reopen Windows popup for Playback speed")
    select_popup_item(1)
    wait_for(picker_open, "Playback speed picker selected from the popup")
    check(not native_open() and at_time(2), "native Playback speed item opened the in-video picker")
    mp.commandv("screenshot-to-file", output .. "/compact-picker.png", "window")
    key("ESC")
    place_cursor(x, y, window)
    open_native_menu()
    wait_for(native_open, "reopen Windows popup for restore")
    select_popup_item(8)
    wait_for(function() return not mp.get_property_bool("ontop") end, "restore window selected from the popup")
    check(mp.get_property_bool("pause") and at_time(2), "native Exit Picture-in-Picture restored the window and playback state")
end

local runner = coroutine.create(test)
mp.register_event("file-loaded", function()
    local timer
    timer = mp.add_periodic_timer(0.09, function()
        local ok, failure = coroutine.resume(runner)
        if not ok or coroutine.status(runner) == "dead" then
            timer:kill()
            if test_cursor then
                local cursor = ffi.new("CompactTestPoint[1]")
                if user.GetCursorPos(cursor) ~= 0 and cursor[0].x == test_cursor[0].x and cursor[0].y == test_cursor[0].y then
                    user.SetCursorPos(original_cursor[0].x, original_cursor[0].y)
                end
            end
            if not ok then
                local id = mp.get_property_number("window-id")
                if id then user.SendNotifyMessageW(ffi.cast("void *", id), 0x001F, 0, 0) end -- WM_CANCELMODE
            end
            log:write(ok and "DONE\n" or "FAIL " .. tostring(failure) .. "\n")
            log:close()
            mp.commandv("quit", ok and 0 or 1)
        end
    end)
end)
