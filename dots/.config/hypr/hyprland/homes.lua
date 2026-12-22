-- Home workspaces (Settings -> Workspaces): every window of a home's apps opens on its workspace.
--
-- The shell resolves the homes (modes, screens, workspace map) into HOMES_FILE and calls
-- ii_homes_refresh() through `hyprctl eval`. Enforcement lives here, inside the compositor, so
-- it runs before the window is placed and keeps working while the shell restarts.
--
-- Facts this relies on (Hyprland 0.57.2, verified in a nested instance):
-- - window.open_early fires after the rules picked the workspace and before the window joins the
--   layout. The window already belongs to that workspace object, so renumbering the workspace
--   takes the new window along: it has to be moved back afterwards.
-- - hl.dsp.window.move ignores `silent`; `follow = false` is the field that keeps the view.
-- - A window rule registered again under the same name replaces the old one.
-- - A workspace emptied inside the callback is only cleaned up after it, and change_id onto a number
--   that is still taken does nothing (no error).

local STATE = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
local HOMES_FILE = STATE .. "/quickshell/user/workspace-homes.lua"
-- Per Hyprland instance, because the shell reloads the config on start and that wipes Lua state:
-- the quiet login period must survive it but not a new session.
local INTENT_FILE = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/ii-homes-intent-"
    .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "none")

local homes = {}
local windowRules = {}
local workspaceRules = {}
local follow = {}
local intent = is_file_exists(INTENT_FILE)

local function notifyError(text)
    hl.notification.create({ text = "Home workspaces: " .. text, duration = 8000 })
end

local function regexEscape(s)
    return (s:gsub("[%.%^%$%(%)%[%]%*%+%?%{%}|\\]", "\\%0"))
end

local function readHomes()
    if not is_file_exists(HOMES_FILE) then return {} end
    local ok, result = pcall(dofile, HOMES_FILE)
    if not ok or type(result) ~= "table" then
        notifyError("can't read " .. HOMES_FILE .. ": " .. tostring(result))
        return {}
    end
    local valid = {}
    for _, h in ipairs(result) do
        if type(h.workspace) == "number" and h.workspace >= 1 and type(h.classes) == "table" and #h.classes > 0 then
            local set = {}
            for _, c in ipairs(h.classes) do set[c] = true end
            valid[#valid + 1] = { workspace = math.floor(h.workspace), monitor = h.monitor or "", classes = h.classes, set = set }
        end
    end
    return valid
end

local function applyRules()
    for i, h in ipairs(homes) do
        local names = {}
        for _, c in ipairs(h.classes) do names[#names + 1] = regexEscape(c) end
        windowRules[i] = hl.window_rule({
            name = "ii-home-" .. i,
            match = { class = "^(" .. table.concat(names, "|") .. ")$" },
            workspace = h.workspace .. " silent",
        })
    end
    for i = #homes + 1, #windowRules do
        windowRules[i]:set_enabled(false)
    end
    for _, r in ipairs(workspaceRules) do r:set_enabled(false) end
    workspaceRules = {}
    for _, h in ipairs(homes) do
        if h.monitor ~= "" then
            workspaceRules[#workspaceRules + 1] = hl.workspace_rule({ workspace = tostring(h.workspace), monitor = h.monitor })
        end
    end
end

local function homeOf(w)
    for _, h in ipairs(homes) do
        if h.set[w.class] or h.set[w.initial_class] then return h end
    end
    return nil
end

local function firstFreeId()
    local id = 1
    while hl.get_workspace(tostring(id)) do id = id + 1 end
    return id
end

-- Frees h.workspace for w. The usual way renumbers the contiguous run of workspaces from it up by
-- one, top down, so every layout survives untouched (the Workspace Arranger's insert). When a
-- named, persistent or other-screen workspace sits in that run, the windows already on the home
-- move together to the first free workspace instead.
local function clearHome(h, w, others)
    local first = hl.get_workspace(tostring(h.workspace))
    local screen = first and first.monitor and first.monitor.name
    local run, id = {}, h.workspace
    local blocked = false
    while true do
        local ws = hl.get_workspace(tostring(id))
        if not ws then break end
        if ws.special or ws.name ~= tostring(id) or ws.is_persistent
            or (ws.monitor and ws.monitor.name) ~= screen then
            blocked = true
            break
        end
        run[#run + 1] = id
        id = id + 1
    end
    if blocked then
        local free = tostring(firstFreeId())
        for _, c in ipairs(others) do
            hl.dispatch(hl.dsp.window.move({ workspace = free, window = "address:" .. c.address, follow = false }))
        end
        return
    end
    for i = #run, 1, -1 do
        hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(run[i]), id = run[i] + 1 }))
    end
end

-- `here` is the empty workspace the user is on, when the new window should come to them: the
-- window stays there and that workspace takes the home's number, so the view does not move. The
-- block of occupied workspaces between the home's number and `here` slides one step toward
-- here's old number to make room. false, and nothing done, when one in that block can't be
-- renumbered (special, named, persistent, on another screen).
local function takeHomeNumber(w, h, here, counts)
    local screen = here.monitor and here.monitor.name
    local dir = here.id > h.workspace and 1 or -1
    local run = {}
    local id = h.workspace
    while id ~= here.id and (counts[id] or 0) > 0 do
        local ws = hl.get_workspace(tostring(id))
        if ws.special or ws.name ~= tostring(id) or ws.is_persistent or (ws.monitor and ws.monitor.name) ~= screen then
            return false
        end
        run[#run + 1] = id
        id = id + dir
    end
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(here.id), window = "address:" .. w.address, follow = false }))
    local temp = 1
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id and ws.id >= temp then temp = ws.id + 1 end
    end
    hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(here.id), id = temp }))
    -- Farthest first, so each lands on a number already freed.
    for i = #run, 1, -1 do
        hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(run[i]), id = run[i] + dir }))
    end
    -- The rule made the home's workspace for the new window, and an emptied workspace outlives
    -- this callback: renumbering onto it fails, so it steps aside and is cleaned up later.
    local stale = hl.get_workspace(tostring(h.workspace))
    if stale and stale.windows == 0 then
        hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(h.workspace), id = temp + 1 }))
    end
    hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(temp), id = h.workspace }))
    return true
end

local function placeOnHome(w, h, here)
    local member, others, counts = false, {}, {}
    for _, c in ipairs(hl.get_windows()) do
        -- Special workspaces have no id (nil).
        if c.address ~= w.address and not c.pinned and c.workspace and c.workspace.id then
            counts[c.workspace.id] = (counts[c.workspace.id] or 0) + 1
            if c.workspace.id == h.workspace then
                if homeOf(c) == h then member = true else others[#others + 1] = c end
            end
        end
    end
    if not member and here and here.id ~= h.workspace and takeHomeNumber(w, h, here, counts) then return end
    if not member and #others > 0 then clearHome(h, w, others) end
    if not (w.workspace and w.workspace.id == h.workspace) then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(h.workspace), window = "address:" .. w.address, follow = false }))
    end
end

local function markIntent()
    if intent then return end
    intent = true
    local f = io.open(INTENT_FILE, "w")
    if f then f:close() end
end

-- An app launched from a keybind (or `hyprctl dispatch hl.dsp.exec_cmd`, which the shell's own
-- apps use) ends the quiet login period. Most exec binds start no window at all (brightness,
-- volume, hyprpicker), so a launch only counts once a window opens soon after it. Autostart goes
-- through hl.exec_cmd and is not wrapped.
local LAUNCH_WINDOW_S = 5
local lastExec = nil
local execCmd = hl.dsp.exec_cmd
hl.dsp.exec_cmd = function(...)
    local d = execCmd(...)
    return function()
        lastExec = os.time()
        return hl.dispatch(d)
    end
end

hl.on("window.open_early", function(w)
    if not intent and lastExec and os.time() - lastExec <= LAUNCH_WINDOW_S then markIntent() end
    local h = homeOf(w)
    if not h then return end
    -- Read before the new window takes focus: is the user in a fullscreen app right now?
    -- Mode 1 is only maximized; 2 and up is real fullscreen.
    local active = hl.get_active_window()
    local inFullscreen = active ~= nil and (active.fullscreen or 0) >= 2
    follow[w.address] = intent and not inFullscreen
    local here = follow[w.address] and hl.get_active_workspace() or nil
    if here and (here.special or (here.id or 0) < 1 or here.windows > 0
        or (h.monitor ~= "" and (here.monitor and here.monitor.name) ~= h.monitor)) then
        here = nil
    end
    placeOnHome(w, h, here)
end)

hl.on("window.open", function(w)
    local f = follow[w.address]
    follow[w.address] = nil
    if f then hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address })) end
end)

-- Called by the shell through `hyprctl eval`.
function ii_homes_refresh()
    homes = readHomes()
    applyRules()
end

function ii_homes_intent()
    markIntent()
end

-- "Move it now" from the shell's notification: an already-open window goes to its home.
function ii_homes_place(address)
    local w = hl.get_window("address:" .. address)
    local h = w and homeOf(w)
    if not h then return end
    placeOnHome(w, h)
    hl.dispatch(hl.dsp.focus({ window = "address:" .. address }))
end

ii_homes_refresh()
