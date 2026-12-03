local ffi = require("ffi")
local bit = require("bit")

ffi.cdef[[
    int __stdcall MultiByteToWideChar(unsigned int code_page, unsigned long flags,
        const char *text, int length, wchar_t *wide, int capacity);
    int __stdcall WideCharToMultiByte(unsigned int code_page, unsigned long flags,
        const wchar_t *wide, int length, char *text, int capacity,
        const char *default_char, int *used_default);
    unsigned long __stdcall GetModuleFileNameW(void *module, wchar_t *buffer, unsigned long capacity);
    unsigned int __stdcall GetDriveTypeW(const wchar_t *root);
    unsigned int __stdcall GetPrivateProfileIntW(const wchar_t *section, const wchar_t *key,
        int fallback, const wchar_t *filename);
    int __stdcall WritePrivateProfileStringW(const wchar_t *section, const wchar_t *key,
        const wchar_t *value, const wchar_t *filename);
    typedef struct { long left, top, right, bottom; } FrameNookRect;
    typedef struct {
        unsigned long size;
        FrameNookRect monitor, work;
        unsigned long flags;
    } FrameNookMonitorInfo;
    int __stdcall GetWindowRect(void *window, FrameNookRect *rect);
    intptr_t __stdcall GetWindowLongPtrW(void *window, int index);
    int __stdcall IsZoomed(void *window);
    unsigned int __stdcall GetDpiForWindow(void *window);
    void * __stdcall MonitorFromWindow(void *window, unsigned long flags);
    int __stdcall GetMonitorInfoW(void *monitor, FrameNookMonitorInfo *info);
    int __stdcall SetWindowPos(void *window, void *insert_after, int x, int y,
        int width, int height, unsigned int flags);
]]

local kernel = ffi.load("kernel32")
local windows = {}
local local_drive_types = {
    [2] = true, -- Removable
    [3] = true, -- Fixed
    [5] = true, -- Optical
    [6] = true, -- RAM disk
}

local function wide(text)
    local length = kernel.MultiByteToWideChar(65001, 0, text, -1, nil, 0)
    assert(length > 0, "Could not encode a Windows string")
    local buffer = ffi.new("wchar_t[?]", length)
    kernel.MultiByteToWideChar(65001, 0, text, -1, buffer, length)
    return buffer
end

function windows.is_local_drive(root)
    return local_drive_types[kernel.GetDriveTypeW(wide(root))] == true
end

function windows.executable()
    local capacity = 32768
    local buffer = ffi.new("wchar_t[?]", capacity)
    local length = kernel.GetModuleFileNameW(nil, buffer, capacity)
    if length == 0 or length >= capacity then return end
    local size = kernel.WideCharToMultiByte(65001, 0, buffer, length, nil, 0, nil, nil)
    if size == 0 then return end
    local text = ffi.new("char[?]", size)
    if kernel.WideCharToMultiByte(65001, 0, buffer, length, text, size, nil, nil) == size then
        return ffi.string(text, size)
    end
end

function windows.ini(path, section)
    local filename, section_name = wide(path), wide(section)
    return {
        read_int = function(key, fallback)
            return kernel.GetPrivateProfileIntW(section_name, wide(key), fallback, filename)
        end,
        write = function(key, value)
            local key_name = key and wide(key) or nil
            local contents = value ~= nil and wide(tostring(value)) or nil
            return kernel.WritePrivateProfileStringW(section_name, key_name, contents, filename) ~= 0
        end,
    }
end

local user = ffi.load("user32")

function windows.window_state(id)
    if not id then return end
    local window = ffi.cast("void *", id)
    local rect = ffi.new("FrameNookRect[1]")
    if user.GetWindowRect(window, rect) == 0 then return end
    local style = tonumber(user.GetWindowLongPtrW(window, -16))
    local exstyle = tonumber(user.GetWindowLongPtrW(window, -20))
    return {
        x = rect[0].left, y = rect[0].top,
        w = rect[0].right - rect[0].left, h = rect[0].bottom - rect[0].top,
        fullscreen = bit.band(style, 0x40000) == 0, -- mpv drops WS_THICKFRAME in fullscreen.
        framed = bit.band(style, 0x10000) ~= 0, -- WS_MAXIMIZEBOX also survives high contrast.
        maximized = user.IsZoomed(window) ~= 0,
        topmost = bit.band(exstyle, 8) ~= 0,
    }
end

function windows.work_area(id)
    local window = ffi.cast("void *", id)
    local info = ffi.new("FrameNookMonitorInfo[1]")
    info[0].size = ffi.sizeof("FrameNookMonitorInfo")
    if user.GetMonitorInfoW(user.MonitorFromWindow(window, 2), info) == 0 then return end
    local work = info[0].work
    return {left = work.left, top = work.top, right = work.right, bottom = work.bottom,
        scale = math.max(96, user.GetDpiForWindow(window)) / 96}
end

function windows.place_window(id, bounds)
    -- mpv's window lives on its own thread. Post the placement without changing focus or Z order.
    local flags = 0x4000 + 0x10 + 0x4
    return user.SetWindowPos(ffi.cast("void *", id), nil, bounds.x, bounds.y, bounds.w, bounds.h, flags) ~= 0
end

return windows
