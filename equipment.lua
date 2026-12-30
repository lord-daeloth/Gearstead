-- Coordinates are the slot centers in the 512 x 512 Slots.png artwork.
local imgui = vana.imgui
local slotHalf = 40
local iconHalf = 36
local layout = {
    {11, 'Ear 1', 162, 71}, {4, 'Head', 256, 71}, {12, 'Ear 2', 350, 71},
    {15, 'Back', 146, 165}, {5, 'Body', 256, 165}, {9, 'Neck', 366, 165},
    {0, 'Main', 139, 259}, {10, 'Waist', 256, 259}, {1, 'Sub', 374, 259},
    {13, 'Ring 1', 68, 353}, {6, 'Hands', 162, 353}, {7, 'Legs', 256, 353},
    {2, 'Range', 350, 353}, {14, 'Ring 2', 444, 353},
    {8, 'Feet', 256, 447}, {3, 'Ammo', 350, 447},
}
local backgrounds = {
    {'hume_m', 'Hume male'}, {'hume_f', 'Hume female'},
    {'elvaan_m', 'Elvaan male'}, {'elvaan_f', 'Elvaan female'},
    {'tarutaru_m', 'Tarutaru male'}, {'tarutaru_f', 'Tarutaru female'},
    {'mithra', 'Mithra'}, {'galka', 'Galka'},
    {'generic', 'Generic'}, {'gradient', 'Gradient'}, {'crystal', 'Crystal'},
}

local function dropdown(config, key, label, options)
    local selected = config[key] or 'Auto'
    local preview = 'Auto'
    for _, option in ipairs(options) do
        if selected == option[1] then preview = option[2] end
    end
    imgui.SetNextItemWidth(190)
    if not imgui.BeginCombo(label, preview) then return false end
    local choice
    if imgui.Selectable('Auto##' .. key, selected == 'Auto') then choice = 'Auto' end
    for _, option in ipairs(options) do
        if imgui.Selectable(option[2] .. '##' .. key, selected == option[1]) then choice = option[1] end
    end
    imgui.EndCombo()
    if not choice or choice == selected then return false end
    config[key] = choice
    return true
end

return function(adapter, textures, gear)
    local frame = {}
    local jobs = gear.jobs
    local picker
    local selections = {}

    function frame.setSelections(pieces, role)
        selections = {}
        for _, piece in ipairs(pieces) do
            selections[piece.slotId] = {piece = piece, role = role}
        end
    end

    function frame.clearSelection(slotId)
        selections[slotId] = nil
    end
    local previous, flashes = {}, {}
    local flashDuration = 0.24

    function frame.resetFlashes()
        previous, flashes = {}, {}
    end

    local function flashSlot(dl, slotId, worn, location, now, cx, cy, scale)
        -- Distinguish two copies of the same item by their inventory locations.
        local identity = worn and ('%d:%d:%d'):format(worn.Id, location.container or 0, location.index or 0) or false
        if previous[slotId] ~= nil and previous[slotId] ~= identity then
            flashes[slotId] = now
        end
        previous[slotId] = identity
        local start = flashes[slotId]
        if not start then return end
        local progress = (now - start) / flashDuration
        if progress >= 1 then
            flashes[slotId] = nil
            return
        end
        local brightness = (1 - progress) ^ 2
        local edge = slotHalf * scale
        local topLeft, bottomRight = {cx - edge, cy - edge}, {cx + edge, cy + edge}
        dl:AddRectFilled(topLeft, bottomRight, imgui.GetColorU32({1, 1, 1, 0.85 * brightness}), 9 * scale)
        dl:AddRect(topLeft, bottomRight, imgui.GetColorU32({1, 1, 1, brightness}), 9 * scale, 0, math.max(1, 3 * scale))
    end
    local borders = {{'Basic', 'Basic'}, {'Classic', 'Classic'}}
    for _, job in ipairs(jobs) do borders[#borders + 1] = {job, job} end

    local function percent(config)
        return math.max(25, math.min(200, tonumber(config.frame_scale) or 100))
    end

    function frame.size(config, display)
        return math.floor(math.min(512 * percent(config) / 100, display.x - 16, display.y - 16))
    end

    function frame.dockLayout(config, display)
        -- The reference panel has a 360 px frame, a 54 px header and a 58 px footer.
        local size = math.floor(math.min(frame.size(config, display),
            (display.x - 16) * 360 / 368, (display.y - 16) * 360 / 472))
        local scale = size / 360
        local function scaled(value) return math.floor(value * scale + 0.5) end
        local margin = scaled(4)
        return {
            size = size, scale = scale, margin = margin, width = size + margin * 2,
            header = scaled(54), footer = scaled(58), inset = scaled(16),
            control = scaled(32), gap = scaled(8),
        }
    end

    function frame.settings(config)
        local scale = {percent(config)}
        imgui.SetNextItemWidth(190)
        local resized = imgui.SliderInt('Scale (%)', scale, 25, 200)
        if resized then config.frame_scale = scale[1] end
        local background = dropdown(config, 'frame_background', 'Background', backgrounds)
        local border = dropdown(config, 'frame_border', 'Border', borders)
        return resized or background or border
    end

    local function layers(config)
        local background = config.frame_background
        if not background or background == 'Auto' then
            local race = backgrounds[adapter.race() or 0]
            background = race and race[1] or 'generic'
        end
        local border = config.frame_border
        if not border or border == 'Auto' then
            local player = vana.game.player()
            border = player and jobs[player.main_job] or 'Basic'
        end
        return {
            'Equip-Frame/Backgrounds/' .. background,
            'Equip-Frame/Borders/' .. border,
            'Equip-Frame/Slots',
        }
    end

    local function openPicker(slotId, locks)
        local player = vana.game.player()
        if not player or not jobs[player.main_job] or (player.main_job_level or 0) < 1 then return end
        local ok, choices = pcall(gear.slotChoices, player, slotId, locks)
        if not ok then
            print('[Gearstead] ' .. tostring(choices))
            return
        end
        picker = {slot = gear.slotsById[slotId], choices = choices, search = {''},
            job = player.main_job, level = player.main_job_level, sub = player.sub_job}
        imgui.OpenPopup('##gearstead_picker')
    end

    local function drawPicker()
        if not picker then return end
        local player = vana.game.player()
        if not player or player.main_job ~= picker.job or player.main_job_level ~= picker.level
            or player.sub_job ~= picker.sub then
            picker = nil
            return
        end
        if not imgui.BeginPopup('##gearstead_picker') then
            picker = nil
            return
        end
        imgui.TextUnformatted(picker.slot.label .. '  /  Equip and lock')
        imgui.SetNextItemWidth(330)
        imgui.InputTextWithHint('##gear_search', 'Search equipment', picker.search, 64)
        local query = picker.search[1]:lower()
        local selected, count = nil, 0
        local height = math.min(320, math.max(50, #picker.choices * 36))
        if imgui.BeginChild('##gear_choices', {330, height}, false) then
            for _, piece in ipairs(picker.choices) do
                if piece.name:lower():find(query, 1, true) then
                    count = count + 1
                    local name = piece.name:gsub('%%', '%%%%')
                    local label = ('      %s   Lv.%d##item%d'):format(name, piece.level, piece.id)
                    local x, y = imgui.GetCursorScreenPos()
                    if imgui.Selectable(label, piece.current, 0, {0, 32}) then selected = piece end
                    local icon = textures.itemTexture(piece.id, adapter.item(piece.id))
                    if icon then
                        imgui.GetWindowDrawList():AddImage(icon, {x, y + 2}, {x + 28, y + 30})
                    end
                    if imgui.IsItemHovered() and piece.desc ~= '' then
                        imgui.BeginTooltip()
                        imgui.TextUnformatted(piece.desc)
                        imgui.EndTooltip()
                    end
                end
            end
            if count == 0 then imgui.TextUnformatted('No matching equipment') end
        end
        imgui.EndChild()
        if selected then
            picker = nil
            imgui.CloseCurrentPopup()
        end
        imgui.EndPopup()
        return selected
    end

    local function explain(slotId, worn)
        local choice = selections[slotId]
        imgui.Separator()
        if not choice or choice.piece.id ~= worn.Id
            or (choice.piece.extra and choice.piece.extra ~= worn.Extra) then
            imgui.TextUnformatted('No matching choice from the last set.')
            return
        end
        local details = choice.piece.explanation
        imgui.TextUnformatted(('%s  |  Score contribution %.1f'):format(choice.role, details.score))
        if details.priority then
            imgui.TextUnformatted('Priority: ' .. details.priority)
        elseif details.fallback then
            imgui.TextUnformatted('Defense fallback')
        elseif details.bonus > 0 then
            imgui.TextUnformatted(('Preference bonus +%d'):format(details.bonus))
        end
        if #details.contributions > 0 then imgui.TextUnformatted(table.concat(details.contributions, '\n')) end
        if #details.caps > 0 then imgui.TextUnformatted(table.concat(details.caps, '\n')) end
    end

    local function slotTooltip(slotId, label, worn, item)
        imgui.BeginTooltip()
        if item then
            imgui.TextUnformatted(item.Name[1] or '')
            local level = (item.Level or 0) > 0 and ('  |  Lv. %d'):format(item.Level) or ''
            imgui.TextUnformatted(label .. level)
            local description, stats, augments = gear.itemDetails(worn, item)
            if description ~= '' or #stats > 0 then
                imgui.Separator()
                imgui.PushTextWrapPos(imgui.GetCursorPosX() + 320)
                imgui.TextUnformatted(description ~= '' and description or table.concat(stats, '\n'))
                imgui.PopTextWrapPos()
            end
            if #augments > 0 then
                imgui.Separator()
                imgui.TextColored({0.70, 0.60, 1, 1}, 'Augments')
                imgui.TextUnformatted(table.concat(augments, '\n'))
            end
            if imgui.GetIO().KeyShift then explain(slotId, worn) end
        else
            imgui.TextUnformatted(label)
        end
        imgui.EndTooltip()
    end

    function frame.draw(config, size, backgroundTint)
        local x, y = imgui.GetCursorScreenPos()
        local dl = imgui.GetWindowDrawList()
        local scale = size / 512
        for index, layer in ipairs(layers(config)) do
            local image = textures.texture(layer)
            if image then
                local tint = index == 1 and backgroundTint or 0xFFFFFFFF
                dl:AddImage(image, {x, y}, {x + size, y + size}, {0, 0}, {1, 1}, tint)
            end
        end

        local equipment = vana.game.equipment()
        if not equipment then frame.resetFlashes() end
        local now = imgui.GetTime()
        local mx, my = imgui.GetMousePos()
        local hovered = imgui.IsWindowHovered()
        local toggle
        for _, slot in ipairs(layout) do
            local cx, cy = x + slot[3] * scale, y + slot[4] * scale
            local worn = equipment and adapter.equippedItem(slot[1], equipment)
            local item = worn and adapter.item(worn.Id)
            local icon = item and textures.itemTexture(worn.Id, item)
            if icon then
                local half = iconHalf * scale
                dl:AddImage(icon, {cx - half, cy - half}, {cx + half, cy + half})
            end
            if equipment then
                flashSlot(dl, slot[1], worn, equipment[slot[1]] or {}, now, cx, cy, scale)
            end
            local slotInfo = gear.slotsById[slot[1]]
            if config.locks[slotInfo.key] then
                local lock = textures.texture('Controls/32/Locked')
                local side = math.max(16, math.min(48, 32 * scale))
                local edge = iconHalf * scale + side * 0.2
                if lock then
                    dl:AddImage(lock, {cx + edge - side, cy - edge}, {cx + edge, cy - edge + side})
                end
            end
            if hovered and math.abs(mx - cx) <= slotHalf * scale and math.abs(my - cy) <= slotHalf * scale then
                if imgui.IsMouseClicked(0) then
                    if imgui.GetIO().KeyCtrl then
                        toggle = slotInfo.key
                    else
                        openPicker(slot[1], config.locks)
                    end
                end
                slotTooltip(slot[1], slot[2], worn, item)
            end
        end
        imgui.Dummy({size, size})
        return drawPicker(), toggle
    end

    return frame
end
