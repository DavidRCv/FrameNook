local ffi = require("ffi")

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

return windows
