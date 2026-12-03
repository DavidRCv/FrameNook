local mp = require("mp")
local borders = require("borders")
local preferences = require("preferences")
local geometry = require("geometry")
local view = require("view")
local files = require("local_files")
local menus = require("menus")
local timeline_preview = require("timeline_preview")
local mini_player = require("mini_player")
local clamp, hit, box = geometry.clamp, geometry.hit, geometry.box

local overlay = mp.create_osd_overlay("ass-events")
local control_sections = {"player-bottom", "player-open", "player-system", "player-settings-button", "player-settings"}
local video_section = "player-video"
local state = {
    idle = true, paused = false, fullscreen = false, maximized = false,
    opacity = 1, reveal_until = 0, menu = false, volume = preferences.volume, mute = false,
    filename = "Video", duration = 0, current = 0, x = -1, y = -1,
}
local default_mouse = {x = -1, y = -1, hover = false}
local layout, active_areas = {}, {}
local surface_press = {}
local previous_frame, dirty, subtitle_offset = nil, true, 0
local next_focus = {skip = "scale", scale = "border", border = "playback", playback = "skip"}

local function set_state(key, value)
    if state[key] ~= value then
        state[key] = value
        dirty = true
    end
end

local function reveal()
    state.reveal_until = mp.get_time() + 2.2
end

menus.observe(function(active)
    set_state("menu", active)
    surface_press = {}
    reveal()
end)

local function toggle_pause()
    if not state.idle and not state.settings and not state.menu then mp.commandv("cycle", "pause") end
    reveal()
end

local function seek(seconds)
    if not state.idle and not state.menu then mp.commandv("no-osd", "seek", seconds, "relative+exact") end
    reveal()
end

local function change_volume(step)
    if not state.settings and not state.menu then mp.commandv("no-osd", "add", "volume", step) end
    reveal()
end

local function toggle_mute()
    if not state.settings then mp.commandv("no-osd", "cycle", "mute") end
    reveal()
end

local function toggle_mini_player()
    if not files.current() then return end
    local w, h = mp.get_osd_size()
    local picture = geometry.picture(mp.get_property_native("osd-dimensions"), w, h)
    local aspect = picture and (picture.x2 - picture.x1) / (picture.y2 - picture.y1) or 16 / 9
    mini_player.toggle(aspect > 0 and aspect < math.huge and aspect or 16 / 9)
    reveal()
end

local function fullscreen()
    if mini_player.active() then
        mini_player.leave()
    else
        mp.commandv("cycle", "fullscreen")
    end
    reveal()
end

local function track_menu()
    if state.idle or state.menu or state.settings then return end
    menus.tracks()
end

local function set_skip(seconds)
    set_state("settings_focus", "skip")
    if preferences.skip ~= seconds then
        preferences.skip = seconds
        preferences.save("skip")
        dirty = true
    end
end

local function set_scale(percent)
    local step = preferences.scale_step
    local value = clamp(math.floor(percent / step + 0.5) * step, preferences.scale_min, preferences.scale_max)
    if value ~= preferences.scale then
        preferences.scale = value
        dirty = true
    end
end

local function finish_scale_drag()
    if state.scale_drag then
        set_state("scale_drag", nil)
        if preferences.scale ~= state.scale_before_drag then preferences.save("scale") end
        state.scale_before_drag = nil
    end
end

local function set_border(index)
    set_state("settings_focus", "border")
    if preferences.border ~= index then
        preferences.border = index
        preferences.save("border")
        if not state.idle then borders.apply(index) end
        dirty = true
    end
end

local function toggle_settings()
    if state.menu then return end
    finish_scale_drag()
    set_state("settings", not state.settings)
    set_state("settings_focus", nil)
    set_state("scrub", nil)
    state.pressed, state.drag_volume = nil, nil
    surface_press = {}
    reveal()
end

local function move_focus()
    if state.settings then set_state("settings_focus", next_focus[state.settings_focus] or "skip") end
end

local function playback_menu(native_popup)
    if state.menu then return end
    if state.settings then toggle_settings() end
    local compact = mini_player.active()
    menus.playback(compact, toggle_mini_player, compact and native_popup == true)
end

local function adjust_skip_or_setting(direction)
    if not state.settings then
        seek(direction * preferences.skip)
    elseif direction == -1 or direction == 1 then
        if state.settings_focus == "scale" then
            local old = preferences.scale
            set_scale(old + direction * preferences.scale_step)
            if preferences.scale ~= old then preferences.save("scale") end
        elseif state.settings_focus == "border" then
            set_border(clamp(preferences.border + direction, 1, #borders))
        elseif state.settings_focus == "playback" then
            playback_menu()
        else
            set_skip(direction == -1 and 5 or 10)
        end
    end
end

local actions = {
    open = function() mp.commandv("script-message", "open-video") end,
    settings = toggle_settings,
    playback = playback_menu,
    pause = toggle_pause,
    ["skip-back"] = function() seek(-preferences.skip) end,
    ["skip-forward"] = function() seek(preferences.skip) end,
    ["skip-5"] = function() set_skip(5) end,
    ["skip-10"] = function() set_skip(10) end,
    mute = toggle_mute,
    tracks = track_menu,
    fullscreen = fullscreen,
    ["return-window"] = mini_player.leave,
    close = function() mp.commandv("quit") end,
    minimize = function() mp.set_property_bool("window-minimized", true) end,
    maximize = function() mp.commandv("cycle", "window-maximized") end,
}

for index in ipairs(borders) do
    actions["border-" .. index] = function() set_border(index) end
end

local function control_area(name, area)
    if area and not state.menu then
        local previous = active_areas[name]
        if previous and previous.x1 == area.x1 and previous.y1 == area.y1
            and previous.x2 == area.x2 and previous.y2 == area.y2 then return end
        active_areas[name] = area
        mp.set_mouse_area(area.x1, area.y1, area.x2, area.y2, name)
        mp.enable_key_bindings(name, name == "player-settings" and "" or "allow-hide-cursor")
    elseif active_areas[name] then
        active_areas[name] = nil
        mp.disable_key_bindings(name)
    end
end

local function set_subtitle_offset(offset)
    if subtitle_offset == offset then return end
    subtitle_offset = offset
    mp.set_property_number("sub-margin-y-offset", offset)
end

local input_width, input_height
local function tick()
    mini_player.update()
    set_state("pip", mini_player.active())
    local w, h = mp.get_osd_size()
    if w < 1 or h < 1 then
        timeline_preview.update(nil)
        return
    end
    borders.update(w, h)
    if w ~= input_width or h ~= input_height then
        mp.set_mouse_area(0, 0, w, h, video_section)
        input_width, input_height = w, h
    end
    local mouse = mp.get_property_native("mouse-pos", default_mouse)
    local over = mouse.hover and (hit(layout.bottom, mouse.x, mouse.y) or
        hit(layout.system, mouse.x, mouse.y) or hit(layout.open, mouse.x, mouse.y) or
        hit(layout.settings_button, mouse.x, mouse.y))
    if mouse.hover and (mouse.x ~= state.x or mouse.y ~= state.y) then reveal() end
    set_state("x", mouse.x)
    set_state("y", mouse.y)
    set_state("hover", mouse.hover)
    local awake = state.idle or state.paused or state.menu or state.settings or state.scrub ~= nil or state.drag_volume
        or over or mp.get_time() < state.reveal_until
    set_state("opacity", clamp(state.opacity + (awake and 0.20 or -0.13), 0, 1))
    if state.opacity == 0 then
        timeline_preview.update(nil)
        if previous_frame ~= nil then
            overlay:remove()
            previous_frame = nil
            set_subtitle_offset(0)
            for _, name in ipairs(control_sections) do control_area(name) end
        end
        return
    end

    local resized = layout.w ~= w or layout.h ~= h
    -- Input and fade timing still use the regular tick. An unchanged scene never rebuilds its drawing.
    if not dirty and not resized then
        timeline_preview.update(layout.preview)
        return
    end
    dirty = false
    local frame
    frame, layout = view.render(w, h, state, preferences)
    timeline_preview.update(layout.preview)
    if resized or frame ~= previous_frame then
        overlay.res_x, overlay.res_y, overlay.data = w, h, frame
        overlay:update()
        previous_frame = frame
    end
    set_subtitle_offset((state.idle or state.pip) and 0 or math.floor(112 * layout.s * 720 / h))
    if state.settings then
        control_area("player-bottom")
        control_area("player-open")
        control_area("player-system")
        control_area("player-settings-button")
        control_area("player-settings", box(0, 0, w, h))
    else
        control_area("player-settings")
        control_area("player-bottom", layout.bottom)
        control_area("player-open", layout.open)
        control_area("player-system", layout.system)
        control_area("player-settings-button", state.idle and layout.settings_button)
    end
end

local function fraction(area, x)
    return clamp((x - area.x1) / (area.x2 - area.x1), 0, 1)
end

local function set_volume(x)
    if not layout.volume then return end
    mp.set_property_bool("mute", false)
    mp.set_property_number("volume", fraction(layout.volume, x) * 100)
end

local function set_scale_from_pointer(x)
    if not layout.scale then return end
    local minimum, maximum = preferences.scale_min, preferences.scale_max
    set_scale(minimum + fraction(layout.scale, x) * (maximum - minimum))
end

local function capture_button(buttons, x, y)
    for _, area in ipairs(buttons) do
        if hit(area, x, y) then return area end
    end
end

local function press()
    reveal()
    local x, y = mp.get_mouse_pos()
    if state.settings then
        if not layout.settings_panel then return end
        if hit(layout.scale, x, y) then
            set_state("settings_focus", "scale")
            -- Keep the rail geometry fixed until the new scale is released.
            set_state("scale_drag", layout.s)
            state.scale_before_drag = preferences.scale
            set_scale_from_pointer(x)
        elseif not hit(layout.settings_panel, x, y) then
            toggle_settings()
        else
            state.pressed = capture_button(layout.settings_buttons, x, y)
        end
    elseif hit(layout.seek, x, y) then
        set_state("scrub", fraction(layout.seek, x))
    elseif hit(layout.volume, x, y) then
        state.drag_volume = true
        set_volume(x)
    else
        state.pressed = capture_button(layout.buttons or {}, x, y)
    end
end

local function release()
    reveal()
    local x, y = mp.get_mouse_pos()
    if state.scale_drag then
        set_scale_from_pointer(x)
        finish_scale_drag()
    elseif state.scrub and layout.seek then
        mp.commandv("no-osd", "seek", fraction(layout.seek, x) * 100, "absolute-percent+exact")
    elseif state.drag_volume then
        set_volume(x)
    elseif hit(state.pressed, x, y) then
        actions[state.pressed.action]()
    end
    set_state("scrub", nil)
    state.drag_volume, state.pressed = nil, nil
end

local function video_under_pointer(use_client_area)
    if state.idle or state.menu or state.settings then return end
    local x, y = mp.get_mouse_pos()
    local w, h = mp.get_osd_size()
    if use_client_area and mini_player.active() then
        if x >= 0 and x < w and y >= 0 and y < h then return files.current() end
        return
    end
    for _, area in pairs(active_areas) do
        if hit(area, x, y) then return end
    end
    local picture = geometry.picture(mp.get_property_native("osd-dimensions"), w, h)
    if hit(picture, x, y) then return files.current() end
end

local function bind_video_button(button, action, use_client_area)
    local binding = video_section .. "-" .. button
    mp.add_key_binding(nil, binding, function(event)
        if event.event == "down" then
            surface_press[button] = video_under_pointer(use_client_area)
        elseif event.event == "up" or event.event == "press" then
            local started = surface_press[button]
            surface_press[button] = nil
            if event.canceled then return end -- mpv cancels the click when native window dragging starts.
            local video = video_under_pointer(use_client_area)
            if video and (video == started or event.event == "press") then action() end
        end
    end, {complex = true})
    return {button, "script-binding " .. binding}
end

mp.set_key_bindings({bind_video_button("MBTN_LEFT", toggle_pause),
    bind_video_button("MBTN_RIGHT", function() playback_menu(true) end, true)}, video_section, "force")
mp.enable_key_bindings(video_section, "allow-hide-cursor+allow-vo-dragging")

for _, name in ipairs(control_sections) do
    mp.set_key_bindings({
        {"MBTN_LEFT", function() press(); release() end, press, release},
        {"MOUSE_MOVE", function()
            local x = mp.get_mouse_pos()
            if state.scrub and layout.seek then set_state("scrub", fraction(layout.seek, x)) end
            if state.drag_volume then set_volume(x) end
            if state.scale_drag then set_scale_from_pointer(x) end
        end},
        {"WHEEL_UP", function() change_volume(5) end},
        {"WHEEL_DOWN", function() change_volume(-5) end},
    }, name, "force")
end

mp.observe_property("idle-active", "bool", function(_, value)
    set_state("idle", value ~= false)
    borders.apply(state.idle and 1 or preferences.border)
    if state.idle then
        mini_player.leave()
        set_state("scrub", nil)
        state.drag_volume, state.pressed = nil, nil
    end
    reveal()
end)
mp.add_hook("on_unload", 55, function() surface_press = {} end)

local function observe(name, kind, key, default, wake)
    mp.observe_property(name, kind, function(_, value)
        if value == nil then value = default end
        set_state(key, value)
        if wake then reveal() end
    end)
end

observe("pause", "bool", "paused", false, true)
observe("fullscreen", "bool", "fullscreen", false, true)
observe("window-maximized", "bool", "maximized", false, true)
observe("mute", "bool", "mute", false)
observe("duration", "number", "duration", 0)
observe("time-pos", "number", "current", 0)
observe("filename/no-ext", "string", "filename", "Video")

mp.register_script_message("player-pause", toggle_pause)
mp.register_script_message("player-seek", function(value) adjust_skip_or_setting(tonumber(value) or 0) end)
mp.register_script_message("player-volume", function(value) change_volume(tonumber(value) or 0) end)
mp.register_script_message("player-mute", toggle_mute)
mp.register_script_message("player-fullscreen", fullscreen)
mp.register_script_message("player-back", function()
    if state.settings then
        toggle_settings()
    elseif mini_player.active() and not state.menu then
        mini_player.leave()
    elseif state.fullscreen then
        fullscreen()
    end
end)
mp.register_script_message("player-settings", toggle_settings)
mp.register_script_message("player-settings-focus", move_focus)
mp.register_script_message("player-settings-enter", function()
    if state.settings and state.settings_focus == "playback" then playback_menu() end
end)
mp.register_script_message("player-playback", playback_menu)
mp.register_script_message("player-browse-folder", function()
    if not state.menu and not state.settings then menus.folder() end
end)
mp.register_script_message("player-next-video", function()
    if not state.menu and not state.settings then files.next_video() end
end)
local function volume_percent(value)
    return math.floor(clamp(value, 0, 100) + 0.5)
end

local function save_volume()
    local percent = volume_percent(state.volume)
    local saved = preferences.volume
    if percent == saved then return end
    preferences.volume = percent
    if not preferences.save("volume") then preferences.volume = saved end
end

mp.set_property_number("volume", preferences.volume)
local volume_timer = mp.add_timeout(0.4, save_volume)
volume_timer:kill()
mp.observe_property("volume", "number", function(_, value)
    if value == nil or state.volume == value then return end
    set_state("volume", value)
    volume_timer:kill()
    if volume_percent(value) ~= preferences.volume then volume_timer:resume() end
end)

mp.register_event("shutdown", function()
    finish_scale_drag()
    volume_timer:kill()
    state.volume = mp.get_property_number("volume", state.volume)
    save_volume()
end)
mp.register_script_message("player-tracks", track_menu)
mp.add_periodic_timer(1 / 30, tick)
