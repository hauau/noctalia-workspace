local M = {}

local function value(tween, now)
    local progress = tween.duration == 0 and 1 or math.max(0, math.min(1, (now - tween.start) / tween.duration))
    local eased = 1 - (1 - progress) ^ 3 -- Noctalia's native workspace EaseOutCubic.
    return tween.from + (tween.target - tween.from) * eased, progress < 1 and tween.from ~= tween.target
end

local function tween(from, target, now, duration)
    return { from = from, target = target, start = now, duration = duration }
end

local function retargetValue(channel, target, now, duration, force)
    if channel.target == target and not force and duration ~= 0 then return end
    channel.from = value(channel, now)
    channel.target = target
    channel.start = now
    channel.duration = duration
end

function M.retarget(state, rows, hovered, now, duration)
    local first = next(state) == nil
    local activeChanged = false
    for _, row in ipairs(rows) do
        local item = state[tostring(row.id)]
        if (item and item.active.target or 0) ~= (row.active and 1 or 0) then activeChanged = true end
    end
    local present = {}
    for _, row in ipairs(rows) do
        local key = tostring(row.id)
        local active = row.active and 1 or 0
        local hover = hovered == key and 1 or 0
        present[key] = true
        if not state[key] then
            state[key] = {
                active = tween(first and active or 0, active, now, duration),
                hover = tween(0, hover, now, math.min(duration, 100)),
            }
        else
            -- Retarget the whole selection together, preserving its total width during rapid reversals.
            retargetValue(state[key].active, active, now, duration, activeChanged)
            retargetValue(state[key].hover, hover, now, math.min(duration, 100))
        end
    end
    for key in pairs(state) do
        if not present[key] then state[key] = nil end
    end
end

function M.values(state, key, now)
    local item = state[key]
    local active, moving = value(item.active, now)
    local hover, hovering = value(item.hover, now)
    return active, hover, moving or hovering
end

return M
