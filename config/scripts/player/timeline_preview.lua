local mp = require("mp")
local ffi = require("ffi")
local files = require("local_files")
local windows = require("windows")

local preview = {}
local width, height, overlay_id = 192, 108, 31
local byte_count = width * height * 4
local request_interval, timeout = 0.12, 2.5
local fit = "scale=192:108:force_original_aspect_ratio=decrease:force_divisible_by=2:reset_sar=1," ..
    "pad=192:108:(ow-iw)/2:(oh-ih)/2,drawbox=color=white@0.7:t=1,format=bgr24,format=bgra"
local rotations = {[90] = "transpose=clock,", [180] = "hflip,vflip,", [270] = "transpose=cclock,"}

local executable, pixels, uploaded_frame
local video, track, rotation, wanted, requested
local next_request_at = 0
local job, visible
local cache = {}
local cache_order = {}

local function hide()
    if visible then
        mp.commandv("overlay-remove", overlay_id)
        visible = nil
    end
end

local function abort()
    if job and not job.aborted then
        job.aborted = true
        mp.abort_async_command(job.id)
    end
end

function preview.reset()
    hide()
    abort()
    video, track, rotation, wanted, requested = nil, nil, nil, nil, nil
    next_request_at, uploaded_frame = 0, nil
    cache, cache_order = {}, {}
end

local function start(path, key, now)
    requested = key
    next_request_at = now + request_interval
    executable = executable or windows.executable()
    if not executable then return end

    local running = {deadline = now + timeout}
    job = running
    -- Apply display rotation before fitting the fixed-size bitmap.
    local filter = "lavfi=[" .. (rotations[rotation] or "") .. fit .. "]"
    running.id = mp.command_native_async({
        name = "subprocess", capture_stdout = true, capture_size = byte_count + 1, playback_only = true,
        args = {
            executable, "--no-config", "--no-load-scripts", "--no-terminal",
            "--no-audio", "--no-sub", "--no-sub-auto", "--no-audio-file-auto", "--no-cover-art-auto",
            "--access-references=no", "--load-unsafe-playlists=no", "--ytdl=no",
            "--hwdec=no", "--vd-lavc-threads=2", "--cache=no", "--demuxer-readahead-secs=0",
            "--vid=" .. track, "--video-rotate=no", "--start=" .. key, "--hr-seek=yes", "--frames=1",
            "--of=rawvideo", "--ovc=rawvideo", "--vf=" .. filter, "--o=pipe:1", "--", path,
        },
    }, function(success, result)
        job = nil
        if running.aborted or not success or not result or result.status ~= 0 then return end
        local frame = result.stdout
        if type(frame) ~= "string" or #frame ~= byte_count then return end
        cache[key] = {data = frame}
        cache_order[#cache_order + 1] = key
        if #cache_order > 6 then cache[table.remove(cache_order, 1)] = nil end
    end)
    if not running.id then job = nil end
end

local function draw(region, frame)
    if visible and visible.frame == frame and visible.x == region.x and visible.y == region.y
        and visible.w == region.w and visible.h == region.h then return end
    pixels = pixels or ffi.new("uint8_t[?]", byte_count)
    if uploaded_frame ~= frame then
        ffi.copy(pixels, frame.data, byte_count)
        uploaded_frame = frame
    end
    -- overlay-add copies this fixed-size buffer before returning.
    local address = tostring(ffi.cast("void *", pixels)):match("0x[%da-fA-F]+")
    local _, why = mp.command_native({
        "overlay-add", overlay_id, region.x, region.y, "&" .. address,
        0, "bgra", width, height, width * 4, region.w, region.h,
    })
    if not why then
        visible = {frame = frame, x = region.x, y = region.y, w = region.w, h = region.h}
    end
end

local function nearest_frame(key)
    if cache[key] then return cache[key] end
    local frame, distance = nil, math.huge
    -- Keep the closest available image while the decoder catches up to the cursor.
    for _, time in ipairs(cache_order) do
        local gap = math.abs(key - time)
        if gap <= distance then frame, distance = cache[time], gap end
    end
    return frame
end

function preview.update(region)
    local current = files.current()
    if not region or not current then
        hide()
        abort()
        wanted, requested = nil, nil
        return
    end
    local active_track = mp.get_property_number("vid")
    local active_rotation = mp.get_property_number("video-params/rotate", 0)
    if current ~= video or active_track ~= track or active_rotation ~= rotation then
        preview.reset()
        video, track, rotation = current, active_track, active_rotation
    end
    if not track then return end

    local now = mp.get_time()
    -- Sample every half-second and stop shy of EOF, where there may be no frame to decode.
    local seconds = math.min(region.seconds, math.max(0, region.duration - 0.15))
    local key = math.floor(seconds * 2) / 2
    if wanted ~= key then
        wanted, requested = key, nil
    end
    if job and now >= job.deadline then abort() end
    local frame = nearest_frame(key)
    if frame then draw(region, frame) end
    if not cache[key] and not job and requested ~= key and now >= next_request_at then
        start(current.path, key, now)
    end
end

mp.add_hook("on_unload", 35, preview.reset)

return preview
