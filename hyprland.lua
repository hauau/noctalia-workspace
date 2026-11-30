-- Loaded by the Hyprland config. Forward only Super transitions over the existing
-- IPC event socket: no key grabs, subprocesses, polling, or other key data.
local left = hl.is_key_down("Super_L")
local right = hl.is_key_down("Super_R")
local held = left or right
local function publish()
    hl.dispatch(hl.dsp.event("workspace-icons:super:" .. (held and "1" or "0")))
end
hl.on("input.keyboard.key", function(key, _, state)
    if state == 2 then return end -- Ignore repeats.
    -- Hyprland reports XKB keycodes (evdev KEY_LEFTMETA/KEY_RIGHTMETA + 8).
    if key == 133 then left = state == 1 elseif key == 134 then right = state == 1 else return end
    local nextHeld = left or right
    if nextHeld == held then return end
    held = nextHeld
    publish()
end)
publish()
