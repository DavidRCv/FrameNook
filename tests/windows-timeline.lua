-- Run with --pause=yes and a 130-second fixture of red, green, then blue.
local mp = require("mp")
local current

local function check(condition, message)
    assert(condition, message)
    mp.msg.info("PASS " .. message)
end

local function wait(seconds)
    coroutine.yield(seconds or 0.25)
end

local function seek(pos)
    mp.commandv("seek", pos, "absolute+exact")
    wait()
end

local function pos()
    return mp.get_property_number("time-pos", -1)
end

local function keypress(key)
    mp.commandv("keypress", key)
    wait()
end

local function hold(key, backwards)
    local from = pos()
    mp.commandv("keydown", key)
    wait(0.91)
    mp.commandv("keyup", key)
    wait(0.22)
    local released = pos()
    local distance = (released - from) * (backwards and -1 or 1)
    local interval = backwards and 10 or 5
    check(distance >= interval * 2 - 0.1 and math.abs(distance / interval - math.floor(distance / interval + 0.5)) < 0.05,
        "held " .. key .. " repeats " .. interval .. "-second steps")
    wait(0.55)
    check(math.abs(pos() - released) < 0.1, key .. " release stops repeat")
end

local function cursor(target)
    local w, h = mp.get_osd_size()
    local scale = math.min(math.max(0.57, math.min(1.85, w / 900, h / 520)), w / 500, h / 310)
    local edge = 35 * scale
    local x = math.ceil(edge + (w - 2 * edge) * target / mp.get_property_number("duration"))
    local y = math.floor(h - 66 * scale)
    mp.commandv("mouse", x, y)
    return x, y, math.floor(y - 119.5 * scale)
end

local function color(x, y)
    local image = assert(mp.command_native({"screenshot-raw", "window", "bgra"}))
    local blue, green, red = image.data:byte(1 + y * image.stride + 4 * x, 3 + y * image.stride + 4 * x)
    if red < 24 and green < 24 and blue < 24 then return "black" end
    if red > 1.5 * green and red > 1.5 * blue then return "red" end
    if green > 1.5 * red and green > 1.5 * blue then return "green" end
    if blue > 1.5 * red and blue > 1.5 * green then return "blue" end
    return "unknown"
end

local function expect_preview(x, y, expected)
    local start = mp.get_time()
    repeat
        wait(0.12)
        if color(x, y) == expected then
            mp.msg.info(string.format("Preview %s rendered in %.0f ms", expected, 1000 * (mp.get_time() - start)))
            return true
        end
    until mp.get_time() - start > 3
    return false
end

local function run()
    keypress("s")
    keypress("LEFT")
    keypress("s")
    seek(30)
    keypress("RIGHT")
    check(math.abs(pos() - 35) < 0.1, "one tap jumps 5 seconds")
    hold("RIGHT")

    keypress("s")
    keypress("RIGHT")
    keypress("s")
    seek(90)
    hold("LEFT", true)

    seek(8)
    local x, rail, sample = cursor(60)
    check(expect_preview(x, sample, "green"), "hover draws the frame from 1:00")
    check(math.abs(pos() - 8) < 0.1, "hover leaves playback position alone")
    local capture = os.getenv("FRAMENOOK_TIMELINE_CAPTURE")
    if capture then mp.commandv("screenshot-to-file", capture, "window") end
    x, rail, sample = cursor(105)
    check(expect_preview(x, sample, "blue"), "moving along the timeline updates the preview")
    mp.commandv("mouse", x, rail - 220)
    wait()
    check(color(x, sample) == "red", "moving off the timeline clears the frame")
    x, rail, sample = cursor(60)
    wait(0.10)
    check(color(x, sample) == "green", "recent frame returns from memory")
    mp.commandv("mouse", x, rail, 0, "single")
    wait(0.45)
    check(math.abs(pos() - 60) < 0.5, "click still seeks to the timeline position")

    local rotated = os.getenv("FRAMENOOK_ROTATED_FIXTURE")
    if rotated then
        mp.commandv("loadfile", rotated, "replace")
        wait(0.7)
        check(mp.get_property_number("video-params/rotate", 0) ~= 0, "rotation fixture loaded")
        x, rail, sample = cursor(60)
        check(expect_preview(x, sample, "green") and color(x - 35, sample) == "black",
            "rotated portrait frame fits the preview without stretching")
    end
end

-- Use a 24-second fixture showing red, green, and blue for eight seconds each.
local function sweep()
    seek(2)
    local x, _, sample = cursor(10)
    check(expect_preview(x, sample, "green"), "first hover loads the green frame")
    local start = mp.get_time()
    local blue_after
    for i = 0, 19 do
        x, _, sample = cursor(16.5 + i * 0.35)
        wait(0.07)
        local image = color(x, sample)
        assert(image == "green" or image == "blue", "preview blanked during sweep at step " .. i)
        if image == "blue" and not blue_after then blue_after = mp.get_time() - start end
    end
    check(blue_after ~= nil, "the new frame appears while the pointer is still moving")
    mp.msg.info(string.format("Preview caught up during sweep in %.0f ms", 1000 * blue_after))
    check(math.abs(pos() - 2) < 0.1, "sweeping does not seek playback")
end

local function advance()
    local ok, delay = coroutine.resume(current)
    if not ok then
        mp.msg.error(delay)
        mp.commandv("quit", 1)
    elseif coroutine.status(current) == "dead" then
        mp.commandv("quit", 0)
    else
        mp.add_timeout(delay, advance)
    end
end

mp.register_event("file-loaded", function()
    if current then return end
    current = coroutine.create(os.getenv("FRAMENOOK_TIMELINE_SWEEP") == "1" and sweep or run)
    mp.add_timeout(0.8, advance)
end)
mp.add_timeout(25, function() mp.commandv("quit", 2) end)
