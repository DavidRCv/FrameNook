-- This driver belongs in the scripts directory of a disposable extracted package.
local mp = require("mp")
local utils = require("mp.utils")
local stage = assert(os.getenv("FRAMENOOK_TEST_STAGE"))
local fixtures = os.getenv("FRAMENOOK_TEST_FIXTURES") or "."
local log = assert(io.open(utils.join_path(fixtures, stage .. ".log"), "w"))
local episode = utils.join_path(fixtures, "Episode 2.mkv")

local function record(message)
    log:write(message .. "\n")
    log:flush()
end

local function finish(code)
    record(code == 0 and "COMPLETE" or "FAILED")
    log:close()
    mp.commandv("quit", code)
end

local flow
local function advance()
    local ok, delay = coroutine.resume(flow)
    if not ok then
        record(tostring(delay))
        finish(1)
    elseif coroutine.status(flow) == "dead" then
        finish(0)
    else
        mp.add_timeout(delay, advance)
    end
end

local function wait(seconds)
    coroutine.yield(seconds or 0.24)
end

local function message(name)
    mp.commandv("script-message", name)
    wait()
end

local function key(name)
    mp.commandv("keypress", name)
    wait()
end

local function pick(row)
    for _ = 2, row do key("DOWN") end
    key("ENTER")
end

local function number(name)
    return mp.get_property_number(name, -1)
end

local function load(path)
    mp.commandv("loadfile", path, "replace")
    wait(1.1)
end

local function check(condition, label)
    assert(condition, label)
    record("PASS " .. label)
end

local function select_languages()
    message("player-playback")
    pick(1)  -- Preferred audio
    pick(2)  -- Japanese
    message("player-playback")
    pick(2)  -- Preferred subtitles
    pick(3)  -- English
end

local function primary()
    select_languages()
    load(episode)
    check(number("aid") == 2 and number("sid") == 1, "preferred Japanese audio and English subtitles")
    local output = mp.get_property("current-ao")
    check(output == "wasapi", "Windows audio output WASAPI active")
    mp.set_property_bool("pause", true)

    message("player-playback")
    pick(1)  -- Playback speed
    key("DOWN") -- 1.25x from the preselected 1x
    key("ENTER")
    check(number("speed") == 1.25, "speed changes to 1.25x")
    message("player-playback")
    pick(1)
    key("UP")
    key("ENTER")
    check(number("speed") == 1, "speed returns to 1x")
    message("player-playback")
    pick(1)
    key("DOWN")
    key("ENTER")

    message("player-playback")
    pick(2) -- Subtitle timing
    key("ENTER")
    check(math.abs(number("sub-delay") - 0.1) < .001, "subtitles delayed by 100 ms")
    message("player-playback")
    pick(2)
    key("DOWN")
    key("ENTER")
    check(number("sub-delay") == 0, "subtitle delay reset")
    message("player-playback")
    pick(2)
    key("UP")
    key("ENTER")
    check(math.abs(number("sub-delay") + 0.1) < .001, "subtitles advanced by 100 ms")

    message("player-playback")
    pick(3)  -- Chapters
    pick(2)
    check(number("chapter") == 1 and math.abs(number("time-pos") - 10) < 0.5, "chapter jump at 0:10")
    message("player-tracks")
    pick(1)
    check(number("aid") == 1, "manual audio selection overrides preferred language")
    mp.commandv("sub-add", utils.join_path(fixtures, "Separate captions.srt"), "cached")
    wait()
    local found = false
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        if track.type == "sub" and track.external and track.selected then found = true end
    end
    check(found, "native engine loads and selects the separate subtitle file")

    message("player-next-video")
    wait()
    check(mp.get_property("filename") == "Episode 10.mkv", "Next opens Episode 10 after Episode 2")
    check(number("speed") == 1 and number("sub-delay") == 0, "speed and timing reset on file change")
    check(number("aid") == 2 and number("sid") == 1, "preferred tracks return on file change")
end

local function resume(choice)
    wait(1.2)
    check(mp.get_property("filename") == "Episode 2.mkv", "opens the requested video from an absolute path")
    check(mp.get_property_native("pause") == true, "resume prompt pauses playback")
    check(number("aid") == 2 and number("sid") == 1, "language preferences survive restart")
    if choice == "skip" then
        key("DOWN")
        key("ENTER")
        check(number("time-pos") < 2, "Start over resumes playback from the beginning")
    else
        key("ENTER")
        check(number("time-pos") >= 9.8 and number("time-pos") < 12, "Resume jumps to saved position")
        mp.commandv("seek", 22.4, "absolute+exact")
        wait(2.4)
        check(mp.get_property_native("idle-active"), "completed video returns to idle")
        message("player-next-video")
        wait(.6)
        check(mp.get_property("filename") == "Episode 10.mkv", "Next still works after the previous video finishes")
    end
end

flow = coroutine.create(function()
    wait(.35)
    if stage == "primary" then
        primary()
    elseif stage == "resume" then
        resume()
    elseif stage == "seed" then
        wait(1.2)
        check(number("time-pos") < 3 and not mp.get_property_native("pause"), "completed video opens without a prompt")
        mp.commandv("seek", 13, "absolute+exact")
        wait(.3)
    elseif stage == "start-over" then
        resume("skip")
    end
end)
mp.add_timeout(.5, advance)
