-- Run all three stages against one fresh, writable portable profile.
local mp = require("mp")
local stage = assert(os.getenv("FRAMENOOK_VOLUME_STAGE"))
local flow

local function check(condition, message)
    assert(condition, message)
    mp.msg.info("PASS " .. message)
end

local function wait(seconds)
    coroutine.yield(seconds)
end

local function volume()
    return mp.get_property_number("volume", -1)
end

local function hold(key, direction)
    local start = volume()
    mp.commandv("keydown", key)
    wait(0.91)
    mp.commandv("keyup", key)
    wait(0.10)
    local released = volume()
    local change = (released - start) * direction
    check(change >= 10 and change % 5 == 0, key .. " repeats in five-point steps")
    wait(0.48)
    check(volume() == released, key .. " stops on release")
end

local function run()
    if stage == "first" then
        check(volume() == 50, "missing volume starts at 50%")
        mp.commandv("keypress", "UP")
        wait(0.15)
        check(volume() == 55, "UP tap adds five points")
        hold("DOWN", -1)
        hold("UP", 1)
        mp.set_property_number("volume", 2)
        mp.commandv("keypress", "DOWN")
        wait(0.15)
        check(volume() == 0, "volume stops at zero")
        mp.set_property_number("volume", 98)
        mp.commandv("keypress", "UP")
        wait(0.15)
        check(volume() == 100, "volume stops at 100")
        mp.set_property_number("volume", 37)
    elseif stage == "second" then
        check(volume() == 37, "restart restores 37%")
        mp.set_property_number("volume", 0)
    elseif stage == "third" then
        check(volume() == 0, "restart restores zero")
    else
        error("Unknown test stage " .. stage)
    end
end

local function advance()
    local ok, delay = coroutine.resume(flow)
    if not ok then
        mp.msg.error(delay)
        mp.commandv("quit", 1)
    elseif coroutine.status(flow) == "dead" then
        mp.commandv("quit", 0)
    else
        mp.add_timeout(delay, advance)
    end
end

mp.register_event("file-loaded", function()
    flow = coroutine.create(run)
    mp.add_timeout(0.5, advance)
end)
mp.add_timeout(15, function() mp.commandv("quit", 2) end)
