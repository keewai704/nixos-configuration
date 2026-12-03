local scratchpad = "special:scratchpad"

local function rebind(combination, action, options)
    hl.unbind(combination)
    hl.bind(combination, action, options)
end

local function toggle_floating()
    local window = hl.get_active_window()
    if not window then
        return
    end
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
    if not window.floating then
        hl.dispatch(hl.dsp.window.center())
    end
end

local function switch_floating_focus()
    local window = hl.get_active_window()
    local floating = window ~= nil and window.floating
    hl.dispatch(hl.dsp.window.cycle_next({ tiled = floating, floating = not floating }))
end

local function restore_from_scratchpad()
    local window = hl.get_active_window()
    local monitor = hl.get_active_monitor()
    if window and window.workspace and window.workspace.name == scratchpad
        and monitor and monitor.active_workspace then
        hl.dispatch(hl.dsp.window.move({ workspace = monitor.active_workspace.id }))
    end
end

local function screen_base(monitor)
    if not monitor then
        return 0
    end
    local state = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
    local file = io.open(state .. "/quickshell/workspaces")
    if not file then
        return 0
    end
    local lines = {}
    for line in file:lines() do
        if line ~= "" and line:sub(1, 1) ~= "#" then
            lines[#lines + 1] = line
        end
    end
    file:close()
    if lines[1] ~= "screen" then
        return 0
    end
    for position = 2, #lines do
        if lines[position] == monitor.name then
            return (position - 2) * 10
        end
    end
    return 0
end

local function move_to_workspace(index)
    return function()
        local monitor = hl.get_active_monitor()
        hl.dispatch(hl.dsp.window.move({ workspace = screen_base(monitor) + index }))
    end
end

local function resize(axis, fraction)
    return function()
        local monitor = hl.get_active_monitor()
        if not monitor then
            return
        end
        local scale = monitor.scale or 1
        local x = axis == "x" and math.floor(monitor.width / scale * fraction) or 0
        local y = axis == "y" and math.floor(monitor.height / scale * fraction) or 0
        hl.dispatch(hl.dsp.window.resize({ x = x, y = y, relative = true }))
    end
end

rebind("SUPER + Escape", hl.dsp.exec_cmd("hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"),
       { description = "Session · Quit the session" })

rebind("SUPER + H", hl.dsp.focus({ direction = "l" }), { description = "Windows · Focus the window left (H)" })
rebind("SUPER + J", hl.dsp.focus({ direction = "d" }), { description = "Windows · Focus the window down (J)" })
rebind("SUPER + K", hl.dsp.focus({ direction = "u" }), { description = "Windows · Focus the window up (K)" })
rebind("SUPER + L", hl.dsp.focus({ direction = "r" }), { description = "Windows · Focus the window right (L)" })
rebind("SUPER + F1", hl.dsp.window.cycle_next(), { description = "Windows · Focus the next window" })

rebind("SUPER + T", toggle_floating, { description = "Windows · Float or tile the window (T)" })
rebind("SUPER + SHIFT + T", switch_floating_focus, { description = "Windows · Switch focus between floating and tiled" })
rebind("SUPER + P", hl.dsp.window.pin({ action = "toggle" }), { description = "Windows · Pin the window" })
rebind("SUPER + M", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }),
       { description = "Windows · Maximise to the edges" })
rebind("SUPER + CTRL + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }),
       { description = "Windows · Maximise" })
rebind("SUPER + minus", resize("x", -0.02), { repeating = true, description = "Windows · Narrow the window" })
rebind("SUPER + equal", resize("x", 0.02), { repeating = true, description = "Windows · Widen the window" })
rebind("SUPER + CTRL + minus", resize("y", -0.02), { repeating = true, description = "Windows · Shorten the window" })
rebind("SUPER + CTRL + equal", resize("y", 0.02), { repeating = true, description = "Windows · Heighten the window" })

rebind("SUPER + W", hl.dsp.group.toggle(), { description = "Windows · Tab the window" })
rebind("SUPER + ALT + right", hl.dsp.group.next(), { description = "Windows · Next tab" })
rebind("SUPER + ALT + left", hl.dsp.group.prev(), { description = "Windows · Previous tab" })

rebind("SUPER + Space", hl.dsp.workspace.toggle_special("scratchpad"), { description = "Workspaces · Show or hide the scratchpad (Space)" })
rebind("SUPER + SHIFT + Space", hl.dsp.window.move({ workspace = scratchpad, follow = false }),
       { description = "Workspaces · Send the window to the scratchpad" })
rebind("SUPER + CTRL + Space", restore_from_scratchpad, { description = "Workspaces · Bring the window back from the scratchpad" })
for i = 1, 10 do
    local key = i % 10
    hl.unbind("SUPER + ALT + " .. key)
    rebind("SUPER + SHIFT + " .. key, move_to_workspace(i),
           { description = "Workspaces · Move the window to workspace " .. i })
end
rebind("SUPER + TAB", hl.dsp.window.cycle_next(), { description = "Workspaces · Focus the next window (Tab)" })
rebind("SUPER + O", hl.dsp.global("quickshell:overview"), { description = "Shell · Open the workspace overview (O)" })

rebind("SUPER + B", hl.dsp.global("quickshell:vault"), { description = "Applications · Open the Bitwarden vault (B)" })
rebind("ALT + bracketleft", hl.dsp.global("quickshell:brightnessDown"), { repeating = true, description = "Media · Brightness down, from Alt" })
rebind("ALT + bracketright", hl.dsp.global("quickshell:brightnessUp"), { repeating = true, description = "Media · Brightness up, from Alt" })

rebind("SUPER + SHIFT + C", hl.dsp.global("quickshell:palette"), { description = "Shell · Open the palette, from C" })

rebind("Print", hl.dsp.global("quickshell:captureScreen"), { description = "Shell · Capture the whole screen, from Print" })
rebind("ALT + Print", hl.dsp.global("quickshell:captureWindow"), { description = "Shell · Capture a window, from Print" })
rebind("ALT + Sys_Req", hl.dsp.global("quickshell:captureWindow"), { description = "Shell · Capture a window, from Sys_Req" })
rebind("SUPER + SHIFT + S", hl.dsp.global("quickshell:captureRegion"), { description = "Shell · Capture a region, from S" })

rebind("SUPER + CTRL + R", hl.dsp.exec_cmd("while qs kill >/dev/null 2>&1; do :; done; qs -d"), { description = "Utilities · Restart the shell" })
rebind("CTRL + F12", hl.dsp.exec_cmd('touch "$XDG_RUNTIME_DIR/lumine2-stop"'), { description = "Utilities · Stop the Lumine 2 game agent" })
