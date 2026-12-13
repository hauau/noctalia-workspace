-- Run from workspace-icons/: lua tests/widget.lua
-- Native icon resolution and frame submission can be interrupted by Noctalia's
-- callback budget. A slow icon must not prevent pills or newer snapshots painting.
local function encode(value)
    if type(value) ~= "table" then return tostring(value) end
    local keys, parts = {}, {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. encode(value[key]) end
    return "{" .. table.concat(parts, ";") .. "}"
end

local function find(tree, key)
    if tree.props.key == key then return tree end
    for _, child in ipairs(tree.children or {}) do
        local result = find(child, key)
        if result then return result end
    end
end

local function findVisible(tree, key)
    if tree.props.opacity == 0 or tree.props.visible == false then return nil end
    if tree.props.key == key then return tree end
    for _, child in ipairs(tree.children or {}) do
        local result = findVisible(child, key)
        if result then return result end
    end
end

local function visibleTextCount(tree, text)
    if tree.props.opacity == 0 or tree.props.visible == false then return 0 end
    local count = tree.props.text == text and 1 or 0
    for _, child in ipairs(tree.children or {}) do count = count + visibleTextCount(child, text) end
    return count
end

local function widget(overrides, vertical)
    local state = { now = 0, lookupCount = 0, phase = "load", paths = {}, abortLookup = false, abortPaint = false }
    local config = {
        show_empty = true, empty_count = 3, workspace_names = {}, animation_duration = 0,
        number_animation_duration = 0,
        pill_height = 24, active_pill_size = 1.5, inactive_pill_size = 1, pill_radius = 12, pill_gap = 4,
        active_color = "primary", occupied_color = "surface/0.35", empty_color = "surface/0.15",
        active_text_color = "on_primary", text_color = "on_surface",
        scratchpad_label = "Scratchpad", scratchpad_gap = 8, scratchpad_icon_size = 14,
        scratchpad_pill_height = 22, scratchpad_active_pill_size = 1, scratchpad_inactive_pill_size = 1,
        scratchpad_pill_radius = 11, scratchpad_active_color = "primary", scratchpad_inactive_color = "surface/0.35",
        scratchpad_active_text_color = "on_primary", scratchpad_text_color = "on_surface",
    }
    for key, value in pairs(overrides or {}) do config[key] = value end
    local ui = {}
    for _, kind in ipairs({ "row", "column", "label", "image", "glyph" }) do
        ui[kind] = function(props, children) return { kind = kind, props = props, children = children } end
    end
    local environment = setmetatable({
        ui = ui,
        require = function(path) assert(path == "./motion.luau"); return dofile("motion.luau") end,
        noctalia = {
            getConfig = function(key) return config[key] end,
            getColor = function(role)
                return ({ primary = "#d9a441", surface = "#202020", on_surface = "#eeeeee" })[role] or "#787878"
            end,
            pluginDir = function() return "/plugin" end,
            nowMs = function() return state.now end,
            setUpdateInterval = function(ms) state.interval = ms end,
            fileExists = function() return true end,
            json = { encode = encode, decode = function(value) return value end },
            runStream = function(_, callback) state.stream = callback; return true end,
            appIconPath = function(app)
                assert(state.phase == "update" or state.phase == "tick", "icon resolution interrupted snapshot rendering")
                assert(state.tree and find(state.tree, "1"), "pills must already be visible before icon lookup")
                state.lookupCount = state.lookupCount + 1
                if state.abortLookup then state.abortLookup = false; error("simulated native icon timeout") end
                return state.paths[app]
            end,
        },
        barWidget = {
            outputName = function() return "DP-2" end,
            isVertical = function() return vertical == true end,
            clearTooltip = function() end,
            setTooltip = function() end,
            render = function(tree)
                if state.abortPaint then state.abortPaint = false; error("simulated frame interruption") end
                state.tree = tree
            end,
        },
    }, { __index = _G })
    assert(loadfile("widget.luau", "t", environment))()
    function state.emit(rows)
        state.phase = "stream"
        state.stream({ rows = rows })
    end
    function state.frame(phase)
        state.phase = "stream"
        state.stream(phase)
    end
    function state.tick(now)
        state.phase = "update"
        state.now = now
        local before = state.lookupCount
        environment.update()
        assert(state.lookupCount - before <= 1, "cold icon lookups must not be batched in one callback")
    end
    function state.pulse(now)
        state.phase = "tick"
        state.now = now
        local before = state.lookupCount
        state.stream(true)
        assert(state.lookupCount - before <= 1, "cold icon lookups must not be batched in one callback")
    end
    function state.hover(key)
        environment.onWorkspaceHover("true", key)
    end
    return state
end

local function rows(label)
    return {
        { id = 1, name = "1", target = "1", label = label or "Web", active = true, occupied = true, app = "browser" },
        { id = 2, name = "2", target = "2", label = "Term", active = false, occupied = true, app = "terminal" },
        { id = 3, name = "3", target = "3", label = "Chat", active = false, occupied = true, app = "chat" },
    }
end

local function label(state, index)
    return find(state.tree.children[index], "label").props.text
end

local state = widget()
state.emit(rows())
assert(#state.tree.children == 3 and label(state, 1) == "Web")
assert(find(state.tree.children[1], "icon").kind == "glyph", "a cold cache must still paint occupied workspace pills")
state.abortLookup = true
local ok = pcall(function() state.tick(0) end)
assert(not ok and #state.tree.children == 3 and label(state, 1) == "Web", "icon interruption must not erase the bar")
state.emit(rows("Docs"))
assert(label(state, 1) == "Docs", "fresh snapshots must paint while icons are still unresolved")
state.paths = { browser = "/icons/browser.svg", terminal = "/icons/terminal.svg", chat = "/icons/chat.svg" }
for now = 20, 1100, 20 do state.tick(now) end
for index, app in ipairs({ "browser", "terminal", "chat" }) do
    local icon = find(state.tree.children[index], "icon")
    assert(icon.kind == "image" and icon.props.path == state.paths[app], "resolved artwork must replace the temporary glyph")
end

-- A frame aborted after accepting/fingerprinting the initial snapshot must still
-- be painted by update(), even if the observer never sends that unchanged state again.
local interrupted = widget()
interrupted.abortPaint = true
assert(not pcall(function() interrupted.emit(rows()) end))
interrupted.tick(0)
assert(#interrupted.tree.children == 3 and label(interrupted, 1) == "Web", "an interrupted initial frame must not leave an empty widget")

-- A missing desktop entry may become available after startup without any new snapshot.
local late = widget()
late.emit(rows())
late.tick(0)
late.paths.browser = "/icons/new-browser.svg"
for now = 100, 1400, 100 do late.tick(now) end
local icon = find(late.tree.children[1], "icon")
assert(icon.kind == "image" and icon.props.path == late.paths.browser, "late desktop entries must appear without a workspace change")

-- A panel close that never finishes (its output vanished) stops update() for good.
-- The observer's ticks must then load icons and finish a switch on their own.
local stalled = widget({ animation_duration = 200 })
stalled.paths = { browser = "/icons/browser.svg", terminal = "/icons/terminal.svg", chat = "/icons/chat.svg" }
stalled.emit(rows())
stalled.pulse(16)
assert(stalled.lookupCount == 0, "ticks must leave a merely late update() alone")
for now = 160, 256, 16 do stalled.pulse(now) end
for index, app in ipairs({ "browser", "terminal", "chat" }) do
    local artwork = find(stalled.tree.children[index], "icon")
    assert(artwork.kind == "image" and artwork.props.path == stalled.paths[app], "icons must load without update()")
end
local switched = rows()
switched[1].active, switched[2].active = false, true
stalled.now = 1000
stalled.emit(switched)
stalled.pulse(1100)
local midWidth = find(stalled.tree, "2").props.minWidth
assert(midWidth > 24 and midWidth < 36, "a switch must keep moving on ticks alone")
stalled.pulse(1216)
assert(find(stalled.tree, "2").props.minWidth == 36 and find(stalled.tree, "1").props.minWidth == 24,
    "a switch must reach the new workspace without update()")
local restingFill = find(stalled.tree, "3").props.fill
stalled.hover("3")
assert(find(stalled.tree, "3").props.fill ~= restingFill, "hover must show at once when nothing will ease it")
stalled.tick(1300)
switched[3].app = "mail"
stalled.emit(switched)
local lookups = stalled.lookupCount
stalled.pulse(1316)
assert(stalled.lookupCount == lookups, "a returning update() must take the clock back from ticks")

-- Scratchpad geometry, artwork, and palette must not inherit numbered pill settings.
local customized = widget({
    scratchpad_label = "Hidden", scratchpad_gap = 9, scratchpad_icon_size = 12,
    scratchpad_pill_height = 20, scratchpad_pill_radius = 4,
    scratchpad_active_pill_size = 2, scratchpad_inactive_pill_size = 0.75,
    scratchpad_active_color = "#aabbcc", scratchpad_inactive_color = "#334455",
    scratchpad_active_text_color = "#121212", scratchpad_text_color = "#fefefe",
    active_color = "#778899", occupied_color = "#101010",
})
local scratchRows = rows()
scratchRows[#scratchRows + 1] = {
    id = 0, name = "special:special", target = "special:special",
    label = "Hidden", active = false, occupied = true, app = "browser",
}
customized.emit(scratchRows)
local numbered = find(customized.tree, "1")
local scratch = find(customized.tree, "0")
assert(customized.tree.props.gap == 9 and customized.tree.children[1].props.gap == 4,
    "scratchpad separation must not change spacing inside the numbered group")
assert(scratch.props.height == 20 and scratch.props.radius == 4 and numbered.props.height == 24 and numbered.props.radius == 12,
    "scratchpad height and rounding must be independent")
assert(scratch.props.minWidth == 15 and numbered.props.minWidth == 36, "each capsule must use its own width multiplier")
assert(scratch.props.fill == "#334455ff" and numbered.props.fill == "#778899ff", "inactive scratchpad color must not leak into numbered pills")
customized.paths.browser = "/icons/browser.svg"
customized.tick(0)
customized.tick(16)
assert(find(find(customized.tree, "0"), "icon").props.width == 12 and find(find(customized.tree, "1"), "icon").props.width == 18,
    "resolved scratchpad artwork must stay smaller without shrinking numbered icons")

scratchRows[1].active = false
scratchRows[#scratchRows].active = true
customized.emit(scratchRows)
scratch = find(customized.tree, "0")
assert(scratch.props.minWidth == 40 and scratch.props.fill == "#aabbccff" and scratch.children[2].props.color == "#121212ff",
    "opening scratchpad must use its own active capsule and text colors")
assert(find(customized.tree, "1").props.fill == "#101010ff", "numbered pills must retain their own inactive color")

-- Hiding the label must not expose the Hyprland address, including an empty open pad.
scratchRows[#scratchRows].label = ""
scratchRows[#scratchRows].occupied = false
scratchRows[#scratchRows].app = nil
customized.emit(scratchRows)
scratch = find(customized.tree, "0")
assert(#scratch.children == 1 and scratch.children[1].kind == "glyph",
    "an empty scratchpad with a hidden label must remain an icon-only toggle")
local vertical = widget({ scratchpad_gap = 11 }, true)
vertical.emit(scratchRows)
assert(vertical.tree.kind == "column" and vertical.tree.children[1].kind == "column" and vertical.tree.props.gap == 11,
    "scratchpad separation must also follow vertical bar layout")

-- Noctalia pauses update() while the launcher opens. Press and release must
-- still paint every hint frame through the observer, not the polling callback.
local hints = widget()
local hintRows = rows()
hintRows[#hintRows + 1] = { id = 10, name = "10", target = "10", label = "", active = false, occupied = false }
hintRows[#hintRows + 1] = { id = 11, name = "11", target = "11", label = "Named empty", active = false, occupied = false }
hints.emit(hintRows)
hints.paths = { browser = "/icons/browser.svg", terminal = "/icons/terminal.svg", chat = "/icons/chat.svg" }
for now = 0, 64, 16 do hints.tick(now) end
local beforePill = find(hints.tree, "1")
local beforeWidth = beforePill.props.minWidth
local beforeAnchorWidth = find(beforePill, "number-anchor").props.width
local beforeLabel = encode(find(beforePill, "label").props)
local beforeIconSpaceWidth = find(beforePill, "icon-space").props.width
assert(not findVisible(beforePill, "number"), "occupied workspace numbers must be hidden without Super")
local restingEmpty = find(hints.tree, "10")
local restingAnchor = find(restingEmpty, "number-anchor").props
assert(findVisible(restingEmpty, "number").props.text == "10" and restingAnchor.translateY == 0,
    "an empty unnamed workspace must keep its centered number without Super")
assert(not findVisible(find(hints.tree, "11"), "number") and find(find(hints.tree, "11"), "label").props.text == "Named empty",
    "an empty named workspace must retain its name without a duplicate centered number")
hints.frame(0.25)
local quarter = find(find(hints.tree, "1"), "number-anchor").props.opacity
assert(quarter > 0 and quarter < 0.25, "the first quarter must ease in rather than jump ahead")
hints.frame(0.5)
local halfwayIcon = find(find(hints.tree, "1"), "icon").props
local halfwayBadge = find(find(hints.tree, "1"), "number-anchor").props
assert(halfwayIcon.scale < 1 and halfwayIcon.scale > 0.64 and halfwayIcon.translateX < 0 and halfwayIcon.translateY < 0,
    "the app icon must shrink and move toward the top-left")
assert(math.abs(halfwayBadge.opacity - 0.5) < 1e-6, "halfway through a full reveal the badge must be halfway faded")
local originOffset = (1 - halfwayIcon.scale) * halfwayIcon.width / 2
assert(math.abs(originOffset + halfwayIcon.translateX) < 1e-6 and math.abs(originOffset + halfwayIcon.translateY) < 1e-6,
    "scaling must not drag the native image origin across pixel boundaries")
assert(find(find(hints.tree, "10"), "number").props.text == "10", "empty and double-digit workspaces must receive number hints")
local badge = find(find(hints.tree, "1"), "number-badge")
assert(badge.props.fill == "#202020" and find(badge, "number").props.color == "#eeeeee", "badges need an opaque theme background and contrasting text")
local iconSpace = find(find(hints.tree, "1"), "icon-space")
local iconContent = find(iconSpace, "icon-content")
local numberAnchor = find(iconSpace, "number-anchor")
assert(iconSpace and find(iconSpace, "number") and not find(iconSpace, "label"),
    "the number must belong to the icon space, not the workspace-name region")
assert(iconContent.props.width + numberAnchor.props.translateX + badge.props.width <= iconSpace.props.width,
    "the number backplate must stay inside the icon space's right edge")
assert(iconSpace.props.height / 2 + numberAnchor.props.translateY + badge.props.height / 2 <= iconSpace.props.height,
    "the number backplate must stay inside the icon space's bottom edge")
assert(encode(find(find(hints.tree, "1"), "label").props) == beforeLabel,
    "holding Super must not transform, restyle, or hide the workspace name")
assert(iconSpace.props.width == beforeIconSpaceWidth, "the icon space must not resize when numbers appear")
local emptyMoving = find(hints.tree, "10")
local movingAnchor = find(emptyMoving, "number-anchor").props
assert(movingAnchor.translateX > restingAnchor.translateX and movingAnchor.translateY > restingAnchor.translateY
    and visibleTextCount(emptyMoving, "10") == 1 and movingAnchor.opacity == 1,
    "the same legible number must travel toward the corner, without crossfading two glyphs")
assert(find(hints.tree, "1").props.minWidth == beforeWidth and find(find(hints.tree, "1"), "number-anchor").props.width == beforeAnchorWidth,
    "revealing hints must not resize workspaces")
hints.frame(1)
local heldScale = find(find(hints.tree, "1"), "icon").props.scale
hints.frame(0.75)
local releasingScale = find(find(hints.tree, "1"), "icon").props.scale
assert(heldScale < releasingScale and releasingScale < 1, "the return must paint intermediate sizes without a bar tick")
hints.frame(0.25)
assert(math.abs(find(find(hints.tree, "1"), "number-anchor").props.opacity - quarter) < 1e-6,
    "release during a reveal must retrace it at the same speed")
hints.frame(0)
assert(not findVisible(find(hints.tree, "1"), "number") and find(find(hints.tree, "1"), "icon").props.scale == 1,
    "release must remove occupied-workspace hints and restore the icon")
assert(findVisible(find(hints.tree, "10"), "number") and find(find(hints.tree, "10"), "number-anchor").props.translateY == 0,
    "release must restore the ordinary centered number for an empty unnamed workspace")
assert(hints.interval == 1000, "settled hints must not leave the bar refreshing at animation speed")

-- A synchronous cold icon lookup can exhaust a frame's native callback budget.
local coldHints = widget()
coldHints.emit(hintRows)
coldHints.frame(0.75)
assert(math.abs(find(find(coldHints.tree, "1"), "number-anchor").props.opacity - (1 - quarter)) < 1e-6,
    "the final quarter must mirror the start instead of going visually idle")
coldHints.tick(75)
coldHints.frame(1)
assert(find(find(coldHints.tree, "1"), "number-anchor").props.opacity == 1 and coldHints.lookupCount == 0,
    "even the final animation frame must paint without waiting for a filesystem lookup")
coldHints.tick(116)
assert(coldHints.lookupCount == 1, "deferred icons must resume loading after the final frame")

local immediate = widget()
immediate.emit(hintRows)
immediate.frame(1)
assert(find(immediate.tree, "number-anchor").props.opacity == 1, "zero duration must reveal immediately")
immediate.emit(rows("Updated"))
assert(findVisible(immediate.tree, "number"), "workspace refreshes must not cancel a held Super state")
immediate.frame(0)
assert(not findVisible(immediate.tree, "number"), "zero duration must hide immediately on release")
assert(findVisible(find(immediate.tree, "1"), "label").props.text == "Updated", "number hints must leave workspace names intact")
local longNames = widget()
longNames.emit(rows("A much longer workspace name"))
longNames.frame(1)
assert(find(find(longNames.tree, "1"), "icon-space").props.width == beforeIconSpaceWidth
    and find(find(longNames.tree, "1"), "number-anchor").props.translateX == numberAnchor.props.translateX,
    "changing name length must not move or resize the icon-local number badge")
local compact = widget({ pill_height = 18 })
compact.emit(hintRows)
compact.frame(1)
local compactSpace = find(find(compact.tree, "10"), "icon-space")
assert(find(compactSpace, "number-badge").props.width < compactSpace.props.width,
    "double-digit numbers must fit even when the configured pill and icon are small")
customized.emit(scratchRows)
customized.frame(1)
assert(not find(find(customized.tree, "0"), "number") and find(find(customized.tree, "0"), "icon").props.scale == nil,
    "scratchpad must retain its independent appearance while Super is held")
print("workspace widget: icon recovery, scratchpad, icon-local hints, unchanged names, persistent empty numbers, reversal, and scheduling passed")
