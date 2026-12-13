local motion = require("./motion.luau")
local motionState = {}
local numberPhase = 0
local animating = false
local timerInterval = 1000
-- Noctalia suspends update() during a panel transition. One that never finishes
-- (its output vanished mid-close) suspends it for good, so track when it is due.
local updateDue = noctalia.nowMs() + 1500
local currentPalette = nil
local rows = {}
local iconCache = {}
local iconJobs = {}
local iconQueued = {}
local freshIcons = 0
-- A snapshot fingerprint is not proof that its UI tree was committed.
local renderPending = true
local hovered = nil
local error = nil
local fingerprint = nil
local busy = false
local pending = false
local options = {
    output = barWidget.outputName(),
    show_empty = noctalia.getConfig("show_empty"),
    empty_count = noctalia.getConfig("empty_count"),
    workspace_names = noctalia.getConfig("workspace_names"),
    scratchpad_label = noctalia.getConfig("scratchpad_label"),
    number_animation_duration = noctalia.getConfig("number_animation_duration"),
}
local optionsJson = noctalia.json.encode(options)
local observer = noctalia.pluginDir() .. "/../target/release/noctalia-workspace-icons"
local style = {
    animation_duration = noctalia.getConfig("animation_duration"),
    pill_height = noctalia.getConfig("pill_height"),
    active_pill_size = noctalia.getConfig("active_pill_size"),
    inactive_pill_size = noctalia.getConfig("inactive_pill_size"),
    pill_radius = noctalia.getConfig("pill_radius"),
    pill_gap = noctalia.getConfig("pill_gap"),
    active_color = noctalia.getConfig("active_color"),
    occupied_color = noctalia.getConfig("occupied_color"),
    empty_color = noctalia.getConfig("empty_color"),
    active_text_color = noctalia.getConfig("active_text_color"),
    text_color = noctalia.getConfig("text_color"),
}
local scratchpadStyle = {
    gap = noctalia.getConfig("scratchpad_gap"),
    icon_size = noctalia.getConfig("scratchpad_icon_size"),
    pill_height = noctalia.getConfig("scratchpad_pill_height"),
    active_pill_size = noctalia.getConfig("scratchpad_active_pill_size"),
    inactive_pill_size = noctalia.getConfig("scratchpad_inactive_pill_size"),
    pill_radius = noctalia.getConfig("scratchpad_pill_radius"),
    active_color = noctalia.getConfig("scratchpad_active_color"),
    inactive_color = noctalia.getConfig("scratchpad_inactive_color"),
    active_text_color = noctalia.getConfig("scratchpad_active_text_color"),
    text_color = noctalia.getConfig("scratchpad_text_color"),
}
local refresh
local render

local function focus(target)
    if not noctalia.runAsync({ observer, "focus", target }, function(result)
        if result.exitCode ~= 0 then
            noctalia.notifyError("Workspace Icons", result.stderr .. result.stdout)
        end
        refresh()
    end) then
        noctalia.notifyError("Workspace Icons", "Could not launch the workspace switch command.")
    end
end

local function icon(app)
    if not app or app == "" then return nil end
    -- Rendering must remain cache-only: filesystem/theme lookup can exceed the
    -- host's 25 ms callback budget before even the first UI tree is submitted.
    if iconCache[app] == nil and not iconQueued[app] then
        iconQueued[app] = true
        iconJobs[#iconJobs + 1] = { app = app, fresh = true, due = 0 }
        freshIcons = freshIcons + 1
    end
    return iconCache[app]
end

local function resolveIcon(now)
    for index, job in ipairs(iconJobs) do
        if now >= job.due then
            job.due = now + 1000
            if job.fresh then
                job.fresh = false
                freshIcons = freshIcons - 1
            end
            -- One lookup per update, after the pills have already been submitted.
            local path = noctalia.appIconPath(job.app, 24)
            table.remove(iconJobs, index)
            if path then
                iconCache[job.app] = path
                iconQueued[job.app] = nil
                renderPending = true
            else
                -- Desktop entries can still be loading; keep the visible glyph
                -- and revisit unresolved icons on the ordinary one-second tick.
                iconJobs[#iconJobs + 1] = job
            end
            return
        end
    end
end
-- The host fires within 1.5 intervals of a restart and retries a deferral after 50 ms.
local function starved(now)
    return now > updateDue + 100
end

local function setTimer(moving)
    local interval = moving and 16 or 1000
    if timerInterval ~= interval then
        timerInterval = interval
        noctalia.setUpdateInterval(interval)
        -- A missed deadline stays missed: asking for a faster timer is not an update.
        local now = noctalia.nowMs()
        if not starved(now) then updateDue = now + interval * 1.5 end
    end
end

local function rgba(token, opacity)
    local base, alpha = token:match("^([^/]+)/([%d.]+)$")
    base = base or token
    local hex = base:sub(1, 1) == "#" and base or noctalia.getColor(base)
    assert(hex, "Unknown workspace pill color: " .. base)
    return {
        tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16),
        (tonumber(hex:sub(8, 9), 16) or 255) * (tonumber(alpha) or 1) * (opacity or 1),
    }
end

local function blend(from, target, progress)
    return string.format("#%02x%02x%02x%02x",
        math.floor(from[1] + (target[1] - from[1]) * progress + 0.5),
        math.floor(from[2] + (target[2] - from[2]) * progress + 0.5),
        math.floor(from[3] + (target[3] - from[3]) * progress + 0.5),
        math.floor(from[4] + (target[4] - from[4]) * progress + 0.5))
end

local function palette()
    local colors = {
        active = rgba(style.active_color), occupied = rgba(style.occupied_color),
        empty = rgba(style.empty_color), activeText = rgba(style.active_text_color),
        text = rgba(style.text_color), emptyText = rgba(style.text_color, 0.55),
    }
    local inactive = rgba(scratchpadStyle.inactive_color)
    local text = rgba(scratchpadStyle.text_color)
    colors.scratchpad = {
        active = rgba(scratchpadStyle.active_color), occupied = inactive, empty = inactive,
        activeText = rgba(scratchpadStyle.active_text_color), text = text, emptyText = text,
    }
    colors.numberBackground = noctalia.getColor("surface")
    colors.numberText = noctalia.getColor("on_surface")
    colors.fingerprint = noctalia.json.encode(colors)
    return colors
end

render = function(now, colors)
    renderPending = true
    if error then
        animating = false
        setTimer(false)
        barWidget.render(ui.label({ text = "Workspace data unavailable", color = "error" }))
        renderPending = false
        barWidget.setTooltip(error)
        return
    end
    now = now or noctalia.nowMs()
    colors = colors or currentPalette or palette()
    currentPalette = colors
    barWidget.clearTooltip()
    local numberProgress = numberPhase * numberPhase * (3 - 2 * numberPhase)
    animating = false
    local emptyFill = string.format("surface/%.4f", numberProgress)
    local emptyBorder = string.format("on_surface/%.4f", 0.25 * numberProgress)
    local chips = {}
    local scratchpadChip = nil
    local container = barWidget.isVertical() and ui.column or ui.row
    for _, workspace in ipairs(rows) do
        local scratchpad = workspace.target == "special:special"
        local pillStyle = scratchpad and scratchpadStyle or style
        local pillColors = scratchpad and colors.scratchpad or colors
        local height = pillStyle.pill_height
        local iconSize = math.min(scratchpad and scratchpadStyle.icon_size or 18, height - 6)
        local key = tostring(workspace.id)
        local active, hover, moving = motion.values(motionState, key, now)
        animating = animating or moving
        local base = workspace.occupied and pillColors.occupied or pillColors.empty
        local fill = blend(base, pillColors.active, active + (1 - active) * hover * 0.18)
        local color = blend(workspace.occupied and pillColors.text or pillColors.emptyText, pillColors.activeText, active)
        local size = pillStyle.inactive_pill_size + (pillStyle.active_pill_size - pillStyle.inactive_pill_size) * active
        local numbered = workspace.id > 0 and not scratchpad
        local progress = numbered and numberProgress or 0
        local paddingH = 6 + math.max(0, size - 1) * height / 2
        local number = numbered and tostring(workspace.id)
        local badgeWidth = numbered and math.max(12, #number * 6 + 4)
        local iconWidth = numbered and math.max(iconSize, badgeWidth) or iconSize
        local content = {}
        local path = workspace.occupied and icon(workspace.app)
        if workspace.occupied or scratchpad then
            local props = { key = "icon", width = iconSize, height = iconSize }
            if numbered then
                props.scale = 1 - 0.36 * progress
                -- Noctalia snaps image origins to pixels. Keep the top-left texel
                -- fixed rather than translating it across a rounding boundary.
                props.translateX = (props.scale - 1) * iconSize / 2
                props.translateY = props.translateX
            end
            if path then
                props.path, props.fit = path, "contain"
                content[#content + 1] = ui.image(props)
            else
                props.name, props.size, props.color = "app-window", iconSize, color
                content[#content + 1] = ui.glyph(props)
            end
        end
        if numbered then
            local persistent = not workspace.occupied and workspace.label == ""
            local numberColor = colors.numberText
            if persistent and progress < 1 then
                numberColor = progress == 0 and color or blend(rgba(color), rgba(colors.numberText), progress)
            end
            -- The icon and number share one fixed tile; names remain outside it.
            -- Keep the positive-size overlay anchor even while hidden to avoid reflow.
            content = {
                ui.row({
                    key = "icon-space", width = iconWidth + 1, height = height, gap = 0,
                    align = "center", justify = "center", clip = false,
                }, {
                    ui.row({
                        key = "icon-content", width = iconWidth, height = height, gap = 0,
                        align = "center", justify = "center",
                    }, content),
                    ui.row({
                        key = "number-anchor", width = 1, height = 1, gap = 0, clip = false,
                        align = "center", justify = "end", opacity = persistent and 1 or progress,
                        translateX = -badgeWidth - (persistent and (iconWidth - badgeWidth) / 2 * (1 - progress) or 0),
                        translateY = (height / 2 - 7.5) * (persistent and progress or 1),
                    }, {
                        ui.row({
                            key = "number-badge", width = badgeWidth, height = 13, radius = 3,
                            fill = persistent and emptyFill or colors.numberBackground,
                            border = persistent and emptyBorder or "on_surface/0.25", borderWidth = 1,
                            align = "center", justify = "center",
                        }, {
                            ui.label({
                                key = "number", text = number, color = numberColor, maxLines = 1,
                                fontSize = persistent and 14 or 10, fontWeight = not persistent and "bold" or nil,
                                baseline = "inkCentered", scale = persistent and 1 - (4 / 14) * progress or 1,
                            }),
                        }),
                    }),
                }),
            }
        end
        local label = workspace.label
        if label == "" and not workspace.occupied and not numbered and not scratchpad then label = workspace.name end
        if label ~= "" then
            content[#content + 1] = ui.label({ key = "label", text = label, color = color, maxWidth = 120, maxLines = 1 })
        end
        local tooltip = scratchpad and (workspace.active and "Scratchpad · click to hide" or "Scratchpad · click to show") or
            "Workspace " .. workspace.name
        if workspace.label ~= "" and not scratchpad then tooltip = tooltip .. " · " .. workspace.label end
        if workspace.app and workspace.app ~= "" then tooltip = tooltip .. "\n" .. workspace.app end
        local chip = ui.row({
            key = key, gap = 4, paddingH = paddingH, paddingV = 0,
            minWidth = height * size, height = height, align = "center", justify = "center",
            radius = math.min(pillStyle.pill_radius, height / 2), fill = fill, tooltip = tooltip,
            onClick = function() focus(workspace.target) end,
            onHover = "onWorkspaceHover",
        }, content)
        if scratchpad then scratchpadChip = chip else chips[#chips + 1] = chip end
    end
    local tree = container({ gap = style.pill_gap, align = "center" }, chips)
    if scratchpadChip then
        if #chips > 0 then
            tree = container({ gap = scratchpadStyle.gap, align = "center" }, { tree, scratchpadChip })
        else
            tree = scratchpadChip
        end
    end
    barWidget.render(tree)
    renderPending = false
    setTimer(animating or freshIcons > 0)
end

local function step(now)
    local animationFrame = animating
    local colors = animationFrame and currentPalette or palette()
    if renderPending or animating or not currentPalette or colors.fingerprint ~= currentPalette.fingerprint then render(now, colors) end
    if not error then
        if not animationFrame and not animating and (numberPhase == 0 or numberPhase == 1) then resolveIcon(now) end
        setTimer(animating or renderPending or freshIcons > 0)
    end
end

local function accept(data)
    -- Frame packets remain deliverable while a launcher transition suspends update().
    if type(data) == "number" then
        numberPhase = data
        if not error then render() end
        return
    end
    -- Ticks follow each state. They stand in for update() only while it is overdue.
    if data == true then
        local now = noctalia.nowMs()
        if starved(now) then step(now) end
        return
    end
    if type(data) ~= "table" or type(data.rows) ~= "table" then
        error = "Could not decode Rust workspace data."
        render()
        return
    end
    if data.error then
        if error ~= data.error then noctalia.log(data.error) end
        error = data.error
        render()
        return
    end
    local nextFingerprint = noctalia.json.encode(data.rows)
    if error or fingerprint ~= nextFingerprint or renderPending then
        renderPending = true
        rows = data.rows
        fingerprint = nextFingerprint
        error = nil
        local now = noctalia.nowMs()
        motion.retarget(motionState, rows, hovered, now, style.animation_duration)
        render(now)
    end
end

-- Explicit refreshes use the same Rust backend; the long-lived observer handles
-- events and bounded resize snapshots without spawning periodic child processes.
refresh = function()
    if busy then pending = true; return end
    busy = true
    if not noctalia.runAsync({ observer, "snapshot", optionsJson }, function(result)
        busy = false
        if result.exitCode == 0 then
            accept(noctalia.json.decode(result.stdout))
        else
            error = "Could not read workspace data: " .. result.stderr
            render()
        end
        if pending then pending = false; refresh() end
    end) then
        busy = false
        error = "Could not launch the Rust workspace snapshot."
        render()
    end
end

function update()
    local now = noctalia.nowMs()
    updateDue = now + timerInterval * 1.5
    step(now)
end

function onScroll(axis, steps)
    if (axis == "vertical" or axis == "horizontal") and steps ~= 0 then
        focus("r" .. (steps > 0 and "+" or "") .. tostring(steps))
    end
end

function onRightClick()
    noctalia.openSettings()
end

function onWorkspaceHover(entered, key)
    local previous = hovered
    if entered == "true" then hovered = key elseif hovered == key then hovered = nil end
    if previous == hovered then return end
    local now = noctalia.nowMs()
    -- Hover has no ticks to ease on; without update() it must apply at once.
    motion.retarget(motionState, rows, hovered, now, starved(now) and 0 or style.animation_duration)
    render(now)
end

function onIpc(event, payload)
    if event == "focus" then
        for _, workspace in ipairs(rows) do
            if tostring(workspace.id) == payload then focus(workspace.target); return end
        end
        noctalia.notifyError("Workspace Icons", "Workspace not shown: " .. tostring(payload))
    elseif event == "next" then
        onScroll("vertical", 1)
    elseif event == "prev" then
        onScroll("vertical", -1)
    elseif event == "refresh" then
        refresh()
    else
        noctalia.notifyError("Workspace Icons", "Unknown action: " .. event)
    end
end

noctalia.setUpdateInterval(1000)

-- Noctalia owns this stream's lifetime. Build the binary at the repository root.
local function quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
if not noctalia.fileExists(observer) then
    error = "Workspace observer not built: run `cargo build --release` in the repository."
    render()
elseif not noctalia.runStream("exec " .. quote(observer) .. " observe " .. quote(optionsJson), function(line)
    accept(noctalia.json.decode(line))
end) then
    error = "Could not start the Rust workspace observer."
    render()
end
