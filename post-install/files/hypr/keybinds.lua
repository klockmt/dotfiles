---------------------
---- KEYBINDINGS ----
---------------------

-- Layout follows the COSMIC defaults (Pop!_OS 24.04). Super+S (special workspace) and
-- Super+R (menu) keep their own meaning: COSMIC stacking and resize are not mapped.
-- Not mapped yet: Super+W (workspace overview),
-- Super+X (swap), Super+U/I (tiling tree), Super+Space (input source), Alt+arrows (monitors).

local mainMod = "SUPER"

-- Web browser: whatever xdg says is the default, so changing it needs no edit here.
local browser = "gtk-launch \"$(xdg-settings get default-web-browser)\""

-- Launcher and apps
hl.bind("Super_L", hl.dsp.exec_cmd("pkill wofi || wofi --show drun"), { release = true })
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd("wofi --show drun"))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + F", hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd("hyprlock"))
hl.bind(mainMod .. " + SHIFT + Escape", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind("Print", hl.dsp.exec_cmd("grim -g \"$(slurp)\" - | wl-copy"))

-- Power mode; the border colour shows the active one (hypr-power-border)
hl.bind(mainMod .. " + F5", hl.dsp.exec_cmd("tuned-adm profile Ultra-Saver"))
hl.bind(mainMod .. " + F6", hl.dsp.exec_cmd("tuned-adm profile Balanced"))
hl.bind(mainMod .. " + F7", hl.dsp.exec_cmd("tuned-adm profile Gaming-mode"))
hl.bind(mainMod .. " + F8", hl.dsp.exec_cmd("tuned-adm profile Kernel-comp"))

-- Windows
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + M", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind(mainMod .. " + F11", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mainMod .. " + G", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + O", hl.dsp.layout("togglesplit"))    -- flips the split (dwindle only)
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Super+Y: turn tiling off/on for the current workspace, like COSMIC. With tiling off,
-- every window there floats, and new or moved-in windows float too. The state lives
-- in memory: a config reload forgets it (windows keep their current floating state).
local floatingWorkspaces = {}

local function setFloat(w, on)
    if w.floating ~= on then
        hl.dispatch(hl.dsp.window.float({ action = on and "set" or "unset", window = w }))
    end
end

hl.bind(mainMod .. " + Y", function()
    local ws = hl.get_active_workspace()
    if not ws then return end
    local off = not floatingWorkspaces[ws.name]
    floatingWorkspaces[ws.name] = off or nil
    for _, w in ipairs(hl.get_workspace_windows(ws)) do
        setFloat(w, off)
    end
    -- Tiling off: the active window goes to the monitor center and covers half
    -- of its area: each side is sqrt(0.5) (~71%) of the logical monitor size,
    -- so the monitor scale is respected.
    local aw = hl.get_active_window()
    local mon = aw and aw.monitor
    if off and mon and aw.workspace and aw.workspace.name == ws.name then
        local width  = math.floor(mon.width  / mon.scale * math.sqrt(0.5))
        local height = math.floor(mon.height / mon.scale * math.sqrt(0.5))
        hl.dispatch(hl.dsp.window.resize({ x = width, y = height, window = aw }))
        hl.dispatch(hl.dsp.window.center({ window = aw }))
    end
    hl.notification.create({ text = off and "Tiling off" or "Tiling on", timeout = 1500, icon = "ok" })
end)

hl.on("window.open", function(w)
    if w.workspace and floatingWorkspaces[w.workspace.name] then setFloat(w, true) end
end)

hl.on("window.move_to_workspace", function(w, ws)
    if ws and floatingWorkspaces[ws.name] then setFloat(w, true) end
end)

-- Focus and move windows: arrows or Vim keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))
hl.bind(mainMod .. " + h", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + l", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + k", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + j", hl.dsp.focus({ direction = "down" }))
hl.bind(mainMod .. " + SHIFT + left",  hl.dsp.window.move({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.move({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + up",    hl.dsp.window.move({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + down",  hl.dsp.window.move({ direction = "down" }))
hl.bind(mainMod .. " + SHIFT + h", hl.dsp.window.move({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + l", hl.dsp.window.move({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + k", hl.dsp.window.move({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + j", hl.dsp.window.move({ direction = "down" }))
hl.bind(mainMod .. " + Tab",         hl.dsp.window.cycle_next())
hl.bind(mainMod .. " + SHIFT + Tab", hl.dsp.window.cycle_next({ next = false }))
-- Alt+Tab: back to the window used before this one, switching workspace if needed
hl.bind("ALT + Tab", hl.dsp.focus({ last = true }))
hl.bind("ALT + SHIFT + Tab", function()
    hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top" }))
end)

-- Workspaces: Super+1-9 and Super+Shift+1-9 (Super+0 is workspace 10 here)
for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Workspaces: Super+Ctrl+arrows or Vim keys go to the previous or next one
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + CTRL + up",    hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + CTRL + right", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + CTRL + down",  hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + CTRL + h", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + CTRL + k", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + CTRL + j", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + CTRL + l", hl.dsp.focus({ workspace = "e+1" }))

-- Mouse: Super+wheel changes workspace, Super+LMB/RMB drags and resizes
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
