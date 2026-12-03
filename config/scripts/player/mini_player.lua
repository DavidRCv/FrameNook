local mp = require("mp")
local windows = require("windows")

local mini_player = {}
local session

local function same_bounds(first, second)
    return first.x == second.x and first.y == second.y and first.w == second.w and first.h == second.h
end

local function compact_bounds(area, aspect)
    local margin = math.floor(16 * area.scale)
    local height_limit = math.min(400 * area.scale, area.bottom - area.top - margin * 2)
    local width_limit = math.min(384 * area.scale, area.right - area.left - margin * 2)
    local w = math.max(1, math.floor(math.min(width_limit, height_limit * aspect)))
    local h = math.max(1, math.floor(w / aspect))
    return {x = area.right - margin - w, y = area.bottom - margin - h, w = w, h = h}
end

local function next_phase(phase)
    session.phase, session.deadline = phase, mp.get_time() + 1.5
end

local function set_bool(name, value)
    mp.set_property_bool(name, value)
end

function mini_player.active()
    return session ~= nil and session.phase ~= "restore" and session.phase ~= "restore-mode"
end

function mini_player.leave()
    if not mini_player.active() then return end
    set_bool("border", session.framed)
    set_bool("ontop", session.topmost)
    next_phase("restore")
end

function mini_player.toggle(aspect)
    if session then
        mini_player.leave()
        return
    end
    local id = mp.get_property_number("window-id")
    local window = windows.window_state(id)
    local area = window and windows.work_area(id)
    if not area then
        mp.osd_message("Picture-in-Picture could not find the player window.")
        return
    end
    session = {
        id = id, target = compact_bounds(area, aspect),
        fullscreen = window.fullscreen, maximized = window.maximized or mp.get_property_bool("window-maximized", false),
        framed = mp.get_property_bool("border", true), topmost = window.topmost,
        autoresize = mp.get_property_bool("auto-window-resize", true),
    }
    if not window.fullscreen and not window.maximized then session.normal = window end
    set_bool("auto-window-resize", false)
    if window.fullscreen then set_bool("fullscreen", false) end
    next_phase("unmaximize")
end

function mini_player.update()
    if not session or session.phase == "active" then return end
    local window = windows.window_state(session.id)
    if not window then session = nil; return end
    local phase = session.phase
    if mp.get_time() > session.deadline then
        mp.osd_message("Picture-in-Picture could not change the window placement.")
        if mini_player.active() then
            mini_player.leave()
        else
            set_bool("auto-window-resize", session.autoresize)
            session = nil
        end
    elseif phase == "unmaximize" and not window.fullscreen then
        if window.maximized then set_bool("window-maximized", false) end
        next_phase("prepare")
    elseif phase == "prepare" and not window.maximized then
        session.normal = session.normal or window
        set_bool("border", false)
        set_bool("ontop", true)
        next_phase("compact")
    elseif phase == "compact" and not window.framed and window.topmost then
        if same_bounds(window, session.target) then
            next_phase("active")
        else
            windows.place_window(session.id, session.target)
        end
    elseif phase == "restore" and window.framed == session.framed and window.topmost == session.topmost then
        if not session.normal or same_bounds(window, session.normal) then
            if session.maximized then set_bool("window-maximized", true) end
            next_phase("restore-mode")
        else
            windows.place_window(session.id, session.normal)
        end
    elseif phase == "restore-mode" and (not session.maximized or window.maximized) then
        if session.fullscreen then set_bool("fullscreen", true) end
        set_bool("auto-window-resize", session.autoresize)
        session = nil
    end
end

return mini_player
