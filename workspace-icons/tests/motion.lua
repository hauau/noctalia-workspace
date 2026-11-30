local motion = dofile("motion.luau")
local state = {}
local rows = { { id = 1, active = true }, { id = 2, active = false }, { id = 3, active = false } }
local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.000001, tostring(actual) .. " ~= " .. tostring(expected))
end
local function target(now, hover, duration) motion.retarget(state, rows, hover, now, duration or 200) end

target(0)
near(motion.values(state, "1", 0), 1)
rows[1].active, rows[2].active = false, true
target(100)
near(motion.values(state, "1", 100), 1)
near(motion.values(state, "2", 100), 0)
near(motion.values(state, "1", 200), 0.125)
near(motion.values(state, "2", 200), 0.875)

-- A repeated snapshot must not keep restarting an otherwise finished transition.
target(220)
local active, _, moving = motion.values(state, "2", 300)
near(active, 1)
assert(not moving)

-- Reverse a transition before completion: its first frame must match the previous frame.
rows[2].active, rows[3].active = false, true
target(400)
local before2 = motion.values(state, "2", 440)
local before3 = motion.values(state, "3", 440)
rows[1].active, rows[3].active = true, false
target(440)
near(motion.values(state, "2", 440), before2)
near(motion.values(state, "3", 440), before3)
for now = 440, 640, 10 do
    local sum = 0
    for key in pairs(state) do
        local weight = motion.values(state, key, now)
        assert(weight >= 0 and weight <= 1)
        sum = sum + weight
    end
    near(sum, 1)
end
near(motion.values(state, "1", 640), 1)

-- Hover has native 100 ms easing, independent of workspace movement.
target(700, "2")
local _, hover = motion.values(state, "2", 750)
near(hover, 0.875)
target(750, nil)
local _, leaving = motion.values(state, "2", 750)
near(leaving, hover)

rows[1].active, rows[2].active = false, true
target(800, nil, 0)
local immediate, _, stillMoving = motion.values(state, "2", 800)
near(immediate, 1)
assert(not stillMoving, "zero duration must disable animation")
rows[3] = nil
target(900)
assert(state["3"] == nil, "removed workspaces must not retain stale motion")

print("workspace motion: sizing, reversals, hover, and reduced motion passed")
