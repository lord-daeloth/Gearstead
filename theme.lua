-- Adapted from Daeloth's TravelPlanner ImGui skin for VanaCore.
local imgui = vana.imgui
local theme = {}
local colors = {
    background = {0.035, 0.043, 0.065, 0.98},
    panel = {0.064, 0.075, 0.11, 1},
    card = {0.089, 0.104, 0.15, 1},
    border = {0.17, 0.20, 0.29, 1},
    text = {0.88, 0.91, 0.97, 1},
    muted = {0.49, 0.55, 0.68, 1},
}
local palette = {
    {'Cyan', {0.29, 0.83, 0.96, 1}}, {'Violet', {0.70, 0.60, 1, 1}},
    {'Coral red', {1, 0.46, 0.49, 1}}, {'Gold', {1, 0.77, 0.36, 1}},
    {'Green', {0.30, 0.86, 0.62, 1}}, {'Sky blue', {0.43, 0.70, 1, 1}},
    {'Rose', {1, 0.55, 0.78, 1}}, {'Silver', {0.79, 0.84, 0.94, 1}},
}
local presets = {
    {'Aurora', 'Cyan', 'Violet'}, {'Ember', 'Coral red', 'Gold'},
    {'Forest', 'Green', 'Gold'}, {'Ocean', 'Sky blue', 'Cyan'},
    {'Twilight', 'Violet', 'Rose'}, {'Moonlight', 'Silver', 'Sky blue'},
    {'Gold / Silver', 'Gold', 'Silver'},
}
local accents = {}
for _, entry in ipairs(palette) do accents[entry[1]] = entry[2] end

-- VanaCore's ImGui 1.92 indices.
local col = {
    text = 0, disabled = 1, window = 2, popup = 4, border = 5,
    frame = 7, frameHover = 8, frameActive = 9, check = 18,
    button = 21, hover = 22, active = 23, header = 24,
    headerHover = 25, headerActive = 26, separator = 27,
}
local style = {
    {2, {18, 16}}, -- WindowPadding
    {3, 14},       -- WindowRounding
    {4, 1},        -- WindowBorderSize
    {9, 8},        -- PopupRounding
    {11, {10, 7}}, -- FramePadding
    {12, 6},       -- FrameRounding
    {13, 1},       -- FrameBorderSize
    {14, {8, 8}},  -- ItemSpacing
}
local function tint(color, amount)
    local result = {0, 0, 0, 1}
    for i = 1, 3 do
        result[i] = colors.card[i] * (1 - amount) + color[i] * amount
    end
    return result
end

local function gradient(primary, secondary)
    local line = {}
    for i = 0, 39 do
        local color = {0, 0, 0, 0.9}
        for channel = 1, 3 do
            color[channel] = primary[channel] + (secondary[channel] - primary[channel]) * i / 39
        end
        line[i + 1] = imgui.GetColorU32(color)
    end
    return line
end

local activeTheme
function theme.push(config)
    local primary = accents[config.accent_primary] or accents.Gold
    local secondary = accents[config.accent_secondary] or accents.Silver
    -- Convert the old linked tint to a saved, independent palette color.
    if not accents[config.background_tint] then
        config.background_tint = accents[config.accent_secondary] and config.accent_secondary or 'Silver'
    end
    local background = accents[config.background_tint]
    if not activeTheme or activeTheme.primary ~= primary or activeTheme.secondary ~= secondary then
        activeTheme = {
            primary = primary, secondary = secondary, line = gradient(primary, secondary),
            glow = imgui.GetColorU32(primary),
            colors = {
                {col.text, colors.text}, {col.disabled, colors.muted},
                {col.window, colors.background}, {col.popup, colors.panel},
                {col.border, colors.border}, {col.separator, colors.border},
                {col.frame, colors.background}, {col.frameHover, colors.card},
                {col.frameActive, colors.card}, {col.check, primary},
                {col.button, colors.card}, {col.hover, tint(primary, 0.20)},
                {col.active, tint(primary, 0.30)}, {col.header, colors.card},
                {col.headerHover, tint(secondary, 0.20)}, {col.headerActive, tint(secondary, 0.30)},
            },
        }
    end
    activeTheme.backgroundTint = imgui.GetColorU32(background)
    for _, entry in ipairs(activeTheme.colors) do imgui.PushStyleColor(entry[1], entry[2]) end
    for _, entry in ipairs(style) do imgui.PushStyleVar(entry[1], entry[2]) end
end

function theme.pop()
    imgui.PopStyleVar(#style)
    imgui.PopStyleColor(#activeTheme.colors)
end

function theme.header(width, main, sub, dock)
    if dock then
        local x, y = imgui.GetCursorScreenPos()
        imgui.SetWindowFontScale(dock.scale)
        local lineHeight = imgui.GetTextLineHeight()
        imgui.SetCursorScreenPos({x + dock.inset, y + (dock.header - lineHeight) / 2})
        imgui.TextColored(activeTheme.primary, main)
        if sub then
            imgui.SameLine(0, 5 * dock.scale)
            imgui.TextColored(activeTheme.secondary, sub)
        end
        imgui.SetWindowFontScale(1)
        local controls = dock.control * 3 + dock.gap * 2
        imgui.SetCursorScreenPos({x + width - dock.inset - controls, y + (dock.header - dock.control) / 2})
        return
    end
    imgui.AlignTextToFramePadding()
    imgui.TextColored(activeTheme.primary, main)
    if sub then
        imgui.SameLine(0, 5)
        imgui.TextColored(activeTheme.secondary, sub)
    end
    imgui.SameLine(18 + width - 112, 0)
end

function theme.settingsHeader(width)
    imgui.AlignTextToFramePadding()
    imgui.TextColored(activeTheme.primary, 'GEARSTEAD')
    imgui.SameLine(0, 5)
    imgui.TextColored(activeTheme.secondary, 'SETTINGS')
    local size = imgui.CalcTextSize('Done') + 20
    local helpSize = imgui.CalcTextSize('?') + 20
    imgui.SameLine(18 + width - size - helpSize - 8, 0)
    if imgui.Button('?##help', {helpSize, 0}) then
        imgui.OpenPopup('Gearstead Help')
    end
    imgui.SameLine(0, 8)
    return imgui.Button('Done', {size, 0})
end

function theme.divider(width)
    local x, y = imgui.GetCursorScreenPos()
    local dl = imgui.GetWindowDrawList()
    for i, color in ipairs(activeTheme.line) do
        local left = math.floor((i - 1) * width / 40)
        local right = math.floor(i * width / 40)
        dl:AddRectFilled({x + left, y}, {x + right, y + 2}, color)
    end
    imgui.Dummy({width, 2})
end

function theme.primaryGlow()
    return activeTheme.glow
end

function theme.backgroundTint()
    return activeTheme.backgroundTint
end

function theme.appearance(config)
    imgui.TextColored(activeTheme.secondary, 'APPEARANCE')
    local selected = 'Custom'
    for _, preset in ipairs(presets) do
        if config.accent_primary == preset[2] and config.accent_secondary == preset[3]
            and config.background_tint == preset[3] then
            selected = preset[1]
        end
    end
    local changed = false
    imgui.SetNextItemWidth(160)
    if imgui.BeginCombo('Palette', selected) then
        for _, preset in ipairs(presets) do
            if imgui.Selectable(preset[1] .. '##palette', selected == preset[1]) then
                config.accent_primary, config.accent_secondary = preset[2], preset[3]
                config.background_tint = preset[3]
                changed = true
            end
        end
        imgui.EndCombo()
    end
    for _, option in ipairs({
        {'accent_primary', 'Primary accent'}, {'accent_secondary', 'Secondary accent'},
        {'background_tint', 'Background tint'},
    }) do
        local field, label = option[1], option[2]
        local value = config[field]
        imgui.SetNextItemWidth(160)
        if imgui.BeginCombo(label, value) then
            for _, entry in ipairs(palette) do
                imgui.PushStyleColor(col.text, entry[2])
                if imgui.Selectable(entry[1] .. '##' .. field, config[field] == entry[1]) then
                    config[field] = entry[1]
                    changed = true
                end
                imgui.PopStyleColor()
            end
            imgui.EndCombo()
        end
    end
    return changed
end

return theme
