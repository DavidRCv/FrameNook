local mp = require("mp")
local input = require("mp.input")
local files = require("local_files")
local preferences = require("preferences")
local menus = {}

local active, on_change

function menus.observe(callback)
    on_change = callback
end

function menus.show(prompt, items, default_item, submit, dismiss)
    if active then return false end
    local selection, request = nil, {}
    active = request
    on_change(true)
    input.select({
        prompt = prompt, items = items, default_item = default_item,
        console_opt_overrides = {
            font_size = math.max(13, math.floor(21 * preferences.scale / 100 + 0.5)),
            background_alpha = 65,
        },
        submit = function(index) selection = index end,
        closed = function()
            if active ~= request then return end
            active = nil
            on_change(false)
            if selection then submit(selection) elseif dismiss then dismiss() end
        end,
    })
    return true
end

function menus.cancel()
    if active then input.terminate() end
end

function menus.folder()
    local entries, current, open = files.folder_videos()
    if not entries or #entries == 0 then
        mp.osd_message("Open a video to browse its folder.", 3)
        return
    end
    local items = {}
    for index, entry in ipairs(entries) do
        items[index] = entry.name .. (index == current and "  (current video)" or "")
    end
    menus.show("Videos in this folder", items, current or 1, open)
end

mp.add_hook("on_unload", 50, menus.cancel)

function menus.tracks()
    local video = files.current()
    if not video then return end
    local names, choices = {}, {}
    local tracks = mp.get_property_native("track-list", {})
    for _, kind in ipairs({"audio", "sub"}) do
        local prefix = kind == "audio" and "Audio" or "Subtitles"
        local property = kind == "audio" and "aid" or "sid"
        if kind == "sub" then
            local selected = mp.get_property(property) == "no"
            names[#names + 1] = prefix .. "  /  Off" .. (selected and "  (selected)" or "")
            choices[#choices + 1] = {property = property, id = "no"}
        end
        for _, track in ipairs(tracks) do
            if track.type == kind then
                local label = track.title or track.lang or ("Track " .. track.id)
                names[#names + 1] = prefix .. "  /  " .. label .. (track.selected and "  (selected)" or "")
                choices[#choices + 1] = {property = property, id = tostring(track.id)}
            end
        end
    end
    names[#names + 1] = "Add subtitle file..."
    menus.show("Audio and subtitles", names, 1, function(index)
        if files.current() ~= video then return end
        local choice = choices[index]
        if choice then mp.set_property(choice.property, choice.id) else files.pick_subtitle() end
    end)
end

local function language_menu(title, key, option)
    local items = {}
    for i, language in ipairs(preferences.languages) do items[i] = language.label end
    menus.show(title, items, preferences[key], function(index)
        preferences[key] = index
        preferences.save(key)
        local language = preferences.languages[index]
        mp.set_property_native("options/" .. option, language.code and {language.code} or {})
        if files.current() then mp.osd_message("Language preference applies to the next video.", 3) end
    end)
end

for key, option in pairs({audio = "alang", subtitles = "slang"}) do
    local language = preferences.languages[preferences[key]]
    if language.code then mp.set_property_native("options/" .. option, {language.code}) end
end

local function speed_menu(video)
    local speeds = {0.5, 0.75, 1, 1.25, 1.5, 1.75, 2}
    local items, current = {}, 3
    local speed = mp.get_property_number("speed", 1)
    for i, value in ipairs(speeds) do
        items[i] = value == 1 and "1x (Normal)" or (value .. "x")
        if speed == value then current = i end
    end
    menus.show("Playback speed", items, current, function(index)
        if files.current() == video then mp.set_property_number("file-local-options/speed", speeds[index]) end
    end)
end

local function timing_menu(video)
    local delay = mp.get_property_number("sub-delay", 0)
    local items = {"Show 100 ms earlier", "Show 100 ms later", "Reset to 0 ms"}
    menus.show(string.format("Subtitle timing (%+.0f ms)", delay * 1000), items, 2, function(index)
        if files.current() ~= video then return end
        local step = ({-0.1, 0.1})[index]
        local value = step and math.max(-60, math.min(60, delay + step)) or 0
        mp.set_property_number("file-local-options/sub-delay", value)
        mp.osd_message(string.format("Subtitle timing %+.0f ms", value * 1000), 2)
    end)
end

local function chapter_menu(video, chapters)
    local names = {}
    for i, chapter in ipairs(chapters) do
        local time = math.max(0, math.floor(chapter.time or 0))
        local stamp = string.format("%d:%02d", math.floor(time / 60), time % 60)
        names[i] = stamp .. "  " .. (chapter.title or ("Chapter " .. i))
    end
    menus.show("Chapters", names, math.max(1, mp.get_property_number("chapter", -1) + 1), function(index)
        if files.current() == video then mp.set_property_number("chapter", index - 1) end
    end)
end

function menus.playback(picture_in_picture, toggle_picture_in_picture)
    local video = files.current()
    local items, actions = {}, {}
    local function add(label, action)
        items[#items + 1], actions[#actions + 1] = label, action
    end
    if video then
        add("Playback speed", function() speed_menu(video) end)
        add("Subtitle timing", function() timing_menu(video) end)
        local chapters = mp.get_property_native("chapter-list", {})
        if #chapters > 0 then add("Chapters", function() chapter_menu(video, chapters) end) end
    end
    if files.can_advance() then
        add("Browse videos in this folder", menus.folder)
        add("Next video in this folder", files.next_video)
    end
    add("Preferred audio  /  " .. preferences.languages[preferences.audio].label, function()
        language_menu("Preferred audio", "audio", "alang")
    end)
    add("Preferred subtitles  /  " .. preferences.languages[preferences.subtitles].label, function()
        language_menu("Preferred subtitles", "subtitles", "slang")
    end)
    add("Remember positions  /  " .. (preferences.resume == 1 and "On" or "Off"), function()
        menus.show("Remember playback positions", {"On", "Off (clear saved positions)"}, 2 - preferences.resume,
            function(index)
                preferences.resume = 2 - index
                preferences.save("resume")
                if preferences.resume == 0 and not preferences.positions.write(nil, nil) then
                    mp.osd_message("Could not clear saved playback positions.", 3)
                end
            end)
    end)
    if video then
        add(picture_in_picture and "Exit Picture-in-Picture" or "Picture-in-Picture", toggle_picture_in_picture)
    end
    menus.show("Playback", items, 1, function(index)
        if files.current() == video then actions[index]() end
    end)
end

return menus
