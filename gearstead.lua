addon.name = 'gearstead'
addon.author = 'Gearstead contributors'
addon.version = '1.0.0'
addon.desc = 'Manual equipment choices for combat and crafting.'

local imgui = vana.imgui
local path = vana.paths.addon .. '/'
local theme = dofile(path .. 'theme.lua')
local buttons = dofile(path .. 'set_buttons.lua')
local adapter = dofile(path .. 'vanacore.lua')
local gear = dofile(path .. 'optimizer.lua')(path, adapter)
local frame = dofile(path .. 'equipment.lua')(adapter, buttons, gear)
local settings = vana.settings.register({
    scope = 'character',
    defaults = {
        craft = 'cooking', locks = { main = true, sub = true, range = true },
        accent_primary = 'Gold', accent_secondary = 'Silver', echo = true,
        frame_visible = false, frame_background = 'Auto', frame_border = 'Auto', frame_scale = 100,
        background_tint = 'Silver', docked = false, trust_curated = true,
        lock_positions = false, auto_hide_header = false,
    },
})
local visible = true
local settingsOpen, settingsPlacement = false, nil
local lastFrameSize
local lastDockOffset, hideHeaderAt = 0, nil
local settingsWidth = 472
local layoutDirty = false
local previousJob, selectedSet
local pendingSub, report, pendingPick

local function slotLocks()
    if type(settings.data.locks) ~= 'table' then
        settings.data.locks = { main = true, sub = true, range = true }
    end
    return settings.data.locks
end

local primary = {
    MNK = 'TP_MNK', WHM = 'Cure', BLM = 'Nuke', RDM = 'Enfeebling_MND',
    PLD = 'TP_Hybrid', BRD = 'Songs_Buff', RNG = 'Midshot', SMN = 'Idle_Avatar',
    COR = 'Midshot', SCH = 'Nuke', GEO = 'Geomancy', RUN = 'TP_Hybrid',
}
local special = {
    NIN = 'Ninjutsu', WHM = 'Enhancing', BLM = 'Enfeebling_INT', RDM = 'Cure',
    BRD = 'Songs_Debuff', RNG = 'Preshot', SMN = 'BloodPact', BLU = 'BlueMagic',
    COR = 'QuickDraw', SCH = 'Cure', GEO = 'Nuke', PUP = 'PetTank', BST = 'Idle_Pet',
}
local labels = {
    TP = 'Combat', TP_MNK = 'Combat', TP_Hybrid = 'Tank', Cure = 'Healing',
    Nuke = 'Elemental', Enfeebling_MND = 'Enfeebling', Enfeebling_INT = 'Enfeebling',
    Songs_Buff = 'Songs', Songs_Debuff = 'Debuffs', Midshot = 'Ranged',
    Preshot = 'Snapshot', Idle_Avatar = 'Avatar', BloodPact = 'Blood Pact',
    Geomancy = 'Geomancy', Ninjutsu = 'Ninjutsu', Enhancing = 'Enhancing',
    BlueMagic = 'Blue Magic', QuickDraw = 'Quick Draw', PetTank = 'Automaton',
    Idle_Pet = 'Pet', PDT = 'Defense',
    Crafting = 'Crafting',
}

local function echo(message)
    if settings.data.echo ~= false then
        vana.chat.run('/echo ' .. message, 1)
    end
end

local function request(piece)
    vana.chat.run(('/equip %s "%s"'):format(piece.slot, piece.name), 1)
    piece.sent = true
end

local function equipped(piece)
    local item = adapter.equippedItem(piece.slotId)
    return item and item.Id == piece.id
end

local function echoChanges(finish)
    if not report or (pendingSub and not finish) then return end
    local changed, missing = {}, {}
    for _, piece in ipairs(report.pieces) do
        if piece.sent then
            if equipped(piece) then
                changed[#changed + 1] = piece
            else
                missing[#missing + 1] = piece.label
            end
        end
    end
    if not finish and #missing > 0 and imgui.GetTime() < report.deadline then return end
    report = nil
    if #changed == 0 then
        if #missing > 0 and not finish then echo('[Gearstead] No equipment changes confirmed.') end
        return
    end
    echo('++Equipped++')
    for _, piece in ipairs(changed) do
        echo(('%-4s > %s'):format(piece.label, piece.name))
    end
    if not finish and #missing > 0 then
        echo('[Gearstead] Unconfirmed: ' .. table.concat(missing, ', '))
    end
end

local function finishSub()
    local pending = pendingSub
    if not pending then return end
    local player = vana.game.player()
    if not player or player.main_job ~= pending.job or player.sub_job ~= pending.subjob
        or player.main_job_level ~= pending.level or player.sub_job_level ~= pending.sublevel then
        pendingSub, report = nil, nil
        echo('[Gearstead] Sub cancelled.')
        return
    end
    local now = imgui.GetTime()
    if now >= pending.deadline then
        pendingSub = nil
        echo('[Gearstead] Main unconfirmed. Sub skipped.')
        return
    end
    if not equipped(pending.main) then
        pending.readyAt = nil
        return
    end
    -- Give the client time to settle after the new Main becomes visible.
    pending.readyAt = pending.readyAt or now + 0.15
    if now < pending.readyAt then return end
    pendingSub = nil
    if not equipped(pending.sub) then
        request(pending.sub)
        if report then report.deadline = now + 4 end
    end
end

local function equip(player, id, craft)
    if pendingPick then
        echo('[Gearstead] Waiting for the selected item.')
        return
    end
    echoChanges(true)
    pendingSub = nil
    local ok, result, mainId = pcall(gear.selectGear, player, id, craft, slotLocks(), settings.data.trust_curated)
    if not ok then
        echo('[Gearstead] Could not scan gear.')
        print('[Gearstead] ' .. tostring(result))
        return
    end
    frame.setSelections(result, craft or labels[id])
    if #result == 0 then
        echo('[Gearstead] No matching gear.')
        return
    end
    selectedSet = id
    -- Capture every slot before sending any commands, including the delayed Sub.
    for _, piece in ipairs(result) do
        piece.alreadyWorn = equipped(piece)
    end
    local main, sub, changed
    for _, piece in ipairs(result) do
        if piece.slot == 'main' then
            main = piece
        elseif piece.slot == 'sub' then
            sub = piece
        end
        if not piece.alreadyWorn then
            changed = true
            if piece.slot ~= 'sub' then request(piece) end
        end
    end
    if not changed then
        echo('[Gearstead] Already equipped.')
        return
    end
    if settings.data.echo ~= false then
        report = { pieces = result, deadline = imgui.GetTime() + 4 }
    end
    if sub and not main then
        -- A locked Main is a prerequisite for Sub, never an equip request.
        main = { slotId = 0, id = mainId, alreadyWorn = true }
    end
    if main and sub and (not main.alreadyWorn or not sub.alreadyWorn) then
        pendingSub = {
            main = main, sub = sub, deadline = imgui.GetTime() + 4,
            job = player.main_job, subjob = player.sub_job,
            level = player.main_job_level, sublevel = player.sub_job_level,
        }
    end
end

local function weaponsLocked(locks)
    return locks.main and locks.sub and locks.range
end

local function toggleWeapons(locks)
    local lock = not weaponsLocked(locks)
    locks.main, locks.sub, locks.range = lock, lock, lock
end

local function saveLocks(locks)
    if pendingSub and (locks.sub or locks.main) then
        pendingSub = nil
        echo('[Gearstead] Sub cancelled.')
    end
    settings:save()
end

local function confirmPick()
    if not pendingPick then return end
    local player = vana.game.player()
    local pick = pendingPick
    if not player or player.main_job ~= pick.job or player.main_job_level ~= pick.level
        or player.sub_job ~= pick.sub then
        pendingPick = nil
        return
    end
    if equipped(pick.piece) then
        pendingPick = nil
        frame.clearSelection(pick.piece.slotId)
        local locks = slotLocks()
        locks[pick.piece.slot] = true
        saveLocks(locks)
        if pick.piece.sent then echo('++Equipped++') end
        echo(('%s > %s (locked)'):format(pick.piece.label, pick.piece.name))
    elseif imgui.GetTime() >= pick.deadline then
        pendingPick = nil
        echo('[Gearstead] Could not confirm ' .. pick.piece.name .. '.')
    end
end

local function equipAndLock(piece)
    local player = vana.game.player()
    if not player then return end
    echoChanges(true)
    pendingSub = nil
    pendingPick = {
        piece = piece, deadline = imgui.GetTime() + 4,
        job = player.main_job, level = player.main_job_level, sub = player.sub_job,
    }
    if not equipped(piece) then request(piece) end
    confirmPick()
end

local function drawLocks(width)
    local locks = slotLocks()
    local count = 0
    for _, slot in ipairs(gear.slots) do
        if locks[slot.key] then count = count + 1 end
    end
    imgui.AlignTextToFramePadding()
    imgui.Text(('Locks (%d)'):format(count))
    imgui.SameLine(18 + width - 160, 0)
    local changed = imgui.Button(weaponsLocked(locks) and 'Unlock weapons' or 'Lock weapons', {160, 0})
    if changed then toggleWeapons(locks) end
    local cellWidth = (width - 3 * 8) / 4
    for index, slot in ipairs(gear.slots) do
        if (index - 1) % 4 ~= 0 then imgui.SameLine() end
        local icon = locks[slot.key] and 'Locked' or 'Unlocked'
        if buttons.control('lock_' .. slot.key, icon, 24, slot.label, cellWidth) then
            locks[slot.key] = not locks[slot.key]
            changed = true
        end
    end
    if changed then saveLocks(locks) end
end

local function drawCraft(width)
    local key = settings.data.craft
    imgui.SetNextItemWidth(width - imgui.CalcTextSize('Craft') - 8)
    if imgui.BeginCombo('Craft', key:gsub('^%l', string.upper)) then
        for _, craft in ipairs(gear.crafts) do
            if not craft.gather and imgui.Selectable(craft.key:gsub('^%l', string.upper), key == craft.key) then
                settings.data.craft = craft.key
                if selectedSet == 'Crafting' then selectedSet = nil end
                settings:save()
            end
        end
        imgui.EndCombo()
    end
end

local function drawSets(player, width, best, secondary, third, gap)
    local size = math.floor((width - 3 * gap) / 4)
    for index, id in ipairs({best, secondary, third, 'Crafting'}) do
        if index > 1 then imgui.SameLine(0, gap) end
        local hint = labels[id]
        local craft, glow
        if index == 1 then
            hint = 'Equip Best  /  ' .. hint
            glow = theme.primaryGlow()
        elseif id == 'Crafting' then
            craft = settings.data.craft
            hint = 'Crafting  /  ' .. craft:gsub('^%l', string.upper)
        end
        if buttons.draw(labels[id], hint, selectedSet == id, size, glow) then
            equip(player, id, craft)
        end
    end
end

local function saveLayout()
    if layoutDirty then
        settings:save()
        layoutDirty = false
    end
end

local function rememberPosition(key, offset)
    local x, y = imgui.GetWindowPos()
    y = y - (offset or 0)
    local pos = settings.data[key]
    if not pos or pos.x ~= x or pos.y ~= y then
        settings.data[key] = {x = x, y = y}
        layoutDirty = true
    end
    if layoutDirty and not imgui.IsMouseDown(0) then saveLayout() end
end

local function settingsPosition(windowWidth)
    local display = imgui.GetIO().DisplaySize
    local pos = settings.data.settings_position
    local x, y
    if pos and type(pos.x) == 'number' and type(pos.y) == 'number' then
        x, y = pos.x, pos.y
    else
        local mainX, mainY = imgui.GetWindowPos()
        local right = mainX + windowWidth + 12
        x = right + settingsWidth + 36 <= display.x and right or mainX - settingsWidth - 48
        y = math.min(mainY, display.y - 600)
    end
    -- Keep the header reachable after a resolution change.
    x = math.max(0, math.min(x, display.x - settingsWidth - 36))
    y = math.max(0, math.min(y, display.y - 48))
    return {x, y}
end

local function drawHelp()
    if not imgui.BeginPopup('Gearstead Help') then return end
    imgui.TextUnformatted('Gearstead Help')
    imgui.Separator()
    imgui.PushTextWrapPos(imgui.GetCursorPosX() + 390)
    imgui.TextUnformatted([[Hover over a set button for its name. Click to equip that set once. The glowing button is your default role. Crafting uses the craft selected in Settings.

The eye toggles the equipment frame. Click a slot to search for a piece to equip and lock. Ctrl+click toggles its lock without changing gear.

Hover over an item for stats and augments. Hold Shift to see how the last set scored that piece, including caps and priority rules.

Locks apply to every set, even Crafting. The top padlock toggles Main, Sub and Range together. Unlock them to change weapons. Swapping weapons can reset TP.

Prioritize curated gear puts preferred items and Best in Slot picks ahead of scoring. Turn it off to give them a small score bonus instead.

Docked combines the windows. Hover over the panel to restore an auto-hidden header. Lock window positions keeps Settings movable.

/gsd toggles Gearstead. /gsd gear toggles the frame.]])
    imgui.PopTextWrapPos()
    if imgui.Button('Close') then imgui.CloseCurrentPopup() end
    imgui.EndPopup()
end

local function drawSettings()
    rememberPosition('settings_position')
    if theme.settingsHeader(settingsWidth) then
        settingsOpen = false
        saveLayout()
        return
    end
    drawHelp()
    theme.divider(settingsWidth)
    drawCraft(settingsWidth)
    local enabled = { settings.data.echo ~= false }
    if imgui.Checkbox('Echo messages', enabled) then
        settings.data.echo = enabled[1]
        if not enabled[1] then report = nil end
        settings:save()
    end
    local lockPositions = {settings.data.lock_positions == true}
    if imgui.Checkbox('Lock window positions', lockPositions) then
        settings.data.lock_positions = lockPositions[1]
        settings:save()
    end
    local trust = {settings.data.trust_curated ~= false}
    if imgui.Checkbox('Prioritize curated gear', trust) then
        settings.data.trust_curated = trust[1]
        settings:save()
    end
    if imgui.IsItemHovered() then
        imgui.BeginTooltip()
        imgui.TextUnformatted('On: use eligible preferred and Best in Slot items first.\nOff: score them with a small bonus.')
        imgui.EndTooltip()
    end
    imgui.Separator()
    drawLocks(settingsWidth)
    imgui.Separator()
    imgui.Text('Equipment frame')
    local docked = {settings.data.docked == true}
    if imgui.Checkbox('Docked', docked) then
        settings.data.docked = docked[1]
        if docked[1] then settings.data.frame_visible = true end
        lastFrameSize = nil
        hideHeaderAt = nil
        settings:save()
    end
    if docked[1] then
        imgui.SameLine()
        local autoHide = {settings.data.auto_hide_header == true}
        if imgui.Checkbox('Auto-hide top bar', autoHide) then
            settings.data.auto_hide_header = autoHide[1]
            hideHeaderAt = nil
            settings:save()
        end
    end
    if frame.settings(settings.data) then
        layoutDirty = true
        if not imgui.IsMouseDown(0) then saveLayout() end
    end
    imgui.Separator()
    if theme.appearance(settings.data) then settings:save() end
end

local function toggleFrame()
    settings.data.frame_visible = not settings.data.frame_visible
    frame.resetFlashes()
    lastFrameSize = nil
    hideHeaderAt = nil
    settings:save()
    layoutDirty = false
end

local function placeEquipment(key, width, height, display, offset)
    offset = offset or 0
    if width ~= lastFrameSize or offset ~= lastDockOffset then
        local pos = settings.data[key]
        local x = pos and pos.x or (display.x - width) / 2
        local y = pos and pos.y or (display.y - height) / 2
        imgui.SetNextWindowPos({
            math.max(0, math.min(x, display.x - width)),
            math.max(0, math.min(y, display.y - height)) + offset,
        }, 1)
        lastFrameSize, lastDockOffset = width, offset
    end
    imgui.SetNextWindowSize({width, height - offset}, 1)
end

local function drawEquipment(size)
    local choice, toggle = frame.draw(settings.data, size, theme.backgroundTint())
    if toggle then
        local locks = slotLocks()
        locks[toggle] = not locks[toggle]
        if pendingPick and pendingPick.piece.slot == toggle then pendingPick = nil end
        saveLocks(locks)
    end
    if choice then equipAndLock(choice) end
end

local function movableFlags(flags)
    return settings.data.lock_positions and flags + 4 or flags -- NoMove
end

local function drawFrame()
    local display = imgui.GetIO().DisplaySize
    local size = frame.size(settings.data, display)
    if size <= 0 then return end
    placeEquipment('frame_position', size, size, display)
    imgui.PushStyleVar(2, {0, 0}) -- WindowPadding
    imgui.PushStyleVar(3, 0) -- WindowRounding
    imgui.PushStyleVar(4, 0) -- WindowBorderSize
    -- NoTitleBar, NoResize, NoScrollbar, NoScrollWithMouse, NoCollapse
    if imgui.Begin('Gearstead Equipment', nil, movableFlags(1 + 2 + 8 + 16 + 32)) then
        rememberPosition('frame_position')
        drawEquipment(size)
    end
    imgui.End()
    imgui.PopStyleVar(3)
end

local function draw(width, dock)
    local x, y = imgui.GetCursorScreenPos()
    local control = dock and dock.control or 32
    local gap = dock and dock.gap or 8
    local player = vana.game.player()
    local job = player and gear.jobs[player.main_job]
    local ready = job and (player.main_job_level or 0) > 0
    local sub = ready and gear.jobs[player.sub_job]
    local mainText = ready and ('%s %d'):format(job, player.main_job_level) or 'Waiting for character'
    local subText = sub and ('/ %s %d'):format(sub, player.sub_job_level or 0)
    if not dock or dock.header > 0 then
        theme.header(width, mainText, subText, dock)
        local frameOpen = settings.data.frame_visible
        if buttons.control('gear_frame', frameOpen and 'FrameVisible' or 'FrameHidden', control, nil, nil,
            frameOpen and 'Hide equipment' or 'Show equipment') then toggleFrame() end
        imgui.SameLine(0, gap)
        local locks = slotLocks()
        local locked = weaponsLocked(locks)
        if buttons.control('weapon_lock', locked and 'Locked' or 'Unlocked', control, nil, nil,
            locked and 'Unlock weapons' or 'Lock weapons') then
            toggleWeapons(locks)
            saveLocks(locks)
        end
        imgui.SameLine(0, gap)
        if buttons.control('settings', 'Settings', control) then
            settingsOpen = not settingsOpen
            if settingsOpen then
                settingsPlacement = settingsPosition(dock and width or width + 36)
            else
                saveLayout()
            end
        end
    end
    local title = mainText .. (subText or '')
    if title ~= previousJob then
        previousJob, selectedSet = title, nil
        frame.setSelections({})
    end
    if dock then
        imgui.SetCursorScreenPos({x + dock.margin, y + dock.header})
        drawEquipment(dock.size)
    end
    if not ready then return end
    if dock then
        width = width - 2 * dock.inset
        local buttonHeight = math.floor((width - 3 * gap) / 4) / 2
        imgui.SetCursorScreenPos({x + dock.inset, y + dock.header + dock.size + (dock.footer - buttonHeight) / 2})
    else
        theme.divider(width)
    end
    local best = primary[job] or 'TP'
    local secondary = best == 'TP_Hybrid' and 'TP' or 'TP_Hybrid'
    if best ~= 'TP' and best ~= 'TP_MNK' and best ~= 'TP_Hybrid' then secondary = 'TP' end
    local third = special[job] or special[sub] or 'PDT'
    if third == best or third == secondary then third = 'PDT' end
    drawSets(player, width, best, secondary, third, gap)
end

local function drawDocked()
    local display = imgui.GetIO().DisplaySize
    local dock = frame.dockLayout(settings.data, display)
    if dock.size <= 0 then return end
    local now = imgui.GetTime()
    local autoHide = settings.data.auto_hide_header
    if not autoHide or not hideHeaderAt then hideHeaderAt = now + 3 end
    local offset = autoHide and now >= hideHeaderAt and dock.header or 0
    placeEquipment('docked_position', dock.width, dock.header + dock.size + dock.footer, display, offset)
    dock.header = dock.header - offset
    imgui.PushStyleVar(2, {0, 0}) -- WindowPadding
    imgui.PushStyleVar(3, 14 * dock.scale) -- WindowRounding
    local open = imgui.Begin('Gearstead Docked', nil, movableFlags(1 + 2 + 8 + 16 + 32))
    imgui.PopStyleVar(2)
    if open then
        if imgui.IsWindowHovered() then hideHeaderAt = now + 3 end
        rememberPosition('docked_position', offset)
        draw(dock.width, dock)
    end
    imgui.End()
end

vana.events.on('command', function(event)
    local command, arg = event.command:lower():match('^%s*(%S+)%s*(.-)%s*$')
    if command == '/gearstead' or command == '/gsd' then
        event.blocked = true
        if arg == 'gear' then
            visible = true
            toggleFrame()
            return
        end
        visible = not visible
        if not visible then
            frame.resetFlashes()
            hideHeaderAt = nil
            settingsOpen = false
            saveLayout()
        end
    end
end)

vana.events.on('unload', function()
    saveLayout()
    buttons.release()
end)

vana.events.on('packet_in', function(event)
    if event.id == 0x00A or event.id == 0x00B then
        frame.resetFlashes()
        frame.setSelections({})
        pendingSub, report, pendingPick = nil, nil, nil
        previousJob = nil
    end
end)

vana.events.on('present', function()
    if visible then
        local width = math.max(280, imgui.CalcTextSize('Waiting for character') + 144)
        theme.push(settings.data)
        -- NoTitleBar, NoCollapse, AlwaysAutoResize
        local flags = 1 + 32 + 64
        if settings.data.docked and settings.data.frame_visible then
            drawDocked()
        else
            imgui.SetNextWindowSize({width + 36, 0}, 1)
            if imgui.Begin('Gearstead', nil, movableFlags(flags)) then draw(width) end
            imgui.End()
            if settings.data.frame_visible then drawFrame() end
        end
        if settingsOpen then
            local maxHeight = imgui.GetIO().DisplaySize.y - 16
            imgui.SetNextWindowSizeConstraints({settingsWidth + 36, 0}, {settingsWidth + 36, maxHeight})
            imgui.SetNextWindowSize({settingsWidth + 36, 0}, 1)
            -- ImGui applies the next position to the very next Begin call.
            if settingsPlacement then
                imgui.SetNextWindowPos(settingsPlacement, 1)
                settingsPlacement = nil
            end
            if imgui.Begin('Gearstead Settings', nil, flags) then drawSettings() end
            imgui.End()
        end
        theme.pop()
    end
    finishSub()
    confirmPick()
    echoChanges()
end)
