-- Run from workspace-icons/: lua tests/super.lua
local function bridge(initialLeft, initialRight)
    local callback, events
    events = {}
    local environment = { hl = {
        is_key_down = function(key) return key == "Super_L" and initialLeft or key == "Super_R" and initialRight end,
        dsp = { event = function(payload) return payload end },
        dispatch = function(payload) events[#events + 1] = payload end,
        on = function(name, handler) assert(name == "input.keyboard.key"); callback = handler end,
    } }
    assert(loadfile("../hyprland.lua", "t", environment))()
    return function(key, state) callback(key, 0, state) end, events
end

local key, events = bridge(false, false)
assert(events[1] == "workspace-icons:super:0")
key(38, 1) -- Ordinary keys must not be forwarded.
key(133, 1)
assert(events[#events] == "workspace-icons:super:1")
local before = #events
key(133, 2)
key(134, 1)
key(133, 0)
assert(#events == before, "repeats and releasing only one of two held Super keys must not hide numbers")
key(134, 0)
assert(events[#events] == "workspace-icons:super:0" and #events == before + 1)
local release, restarted = bridge(true, false)
assert(restarted[1] == "workspace-icons:super:1", "reloading while Super is down must retain the held state")
release(133, 0)
assert(restarted[2] == "workspace-icons:super:0")
print("Super bridge: both keys, release ordering, repeats, unrelated keys, and reload while held passed")
