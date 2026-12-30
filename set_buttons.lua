-- VanaCore exposes the same D3D8 texture handles used by CookBook.
local imgui = vana.imgui
local buttons = {}
local textures, owners = {}, {}
local ffi
local hovered, hoverStart

local function loadTexture(file, bytes)
    if not ffi then
        ffi = require('ffi')
        pcall(ffi.cdef, 'long __stdcall D3DXCreateTextureFromFileA(void* device, const char* file, void** texture);')
        pcall(ffi.cdef, [[
            long __stdcall D3DXCreateTextureFromFileInMemoryEx(
                void* device, const void* data, uint32_t size, uint32_t width, uint32_t height,
                uint32_t levels, uint32_t usage, uint32_t format, uint32_t pool,
                uint32_t filter, uint32_t mipFilter, uint32_t colorKey,
                void* info, void* palette, void** texture);
        ]])
    end
    local device = vana.ashita.object('device')
    if not device then return nil end
    local ptr = ffi.new('void*[1]')
    local hr
    if bytes then
        -- FFXI item bitmaps use opaque black for the transparent background.
        local default, argb, managed = 0xFFFFFFFF, 21, 1
        hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(ffi.cast('void*', device), bytes, #bytes,
            default, default, 1, 0, argb, managed, default, default, 0xFF000000, nil, nil, ptr)
    else
        local path = vana.paths.addon .. '/Images/' .. file .. '.png'
        hr = ffi.C.D3DXCreateTextureFromFileA(ffi.cast('void*', device), path, ptr)
    end
    assert(hr == 0 and ptr[0] ~= nil, 'Cannot load ' .. file)
    owners[file] = ptr[0]
    return tonumber(ffi.cast('uint32_t', ptr[0]))
end

local function texture(file, bytes)
    if textures[file] == nil then
        local ok, handle = pcall(loadTexture, file, bytes)
        if not ok then
            print('[Gearstead] ' .. tostring(handle))
            textures[file] = false
        else
            textures[file] = handle
        end
    end
    return textures[file]
end

buttons.texture = texture

function buttons.itemTexture(id, item)
    local key = 'item:' .. id
    if textures[key] ~= nil then return textures[key] end
    if not item or (item.ImageSize or 0) == 0 then return nil end
    return texture(key, item.Bitmap)
end

function buttons.release()
    for _, owner in pairs(owners) do
        local vtable = ffi.cast('void***', owner)[0]
        ffi.cast('unsigned long (__stdcall *)(void*)', vtable[2])(owner)
    end
    owners, textures = {}, {}
end

local function tooltip(id, label)
    if not imgui.IsItemHovered() then
        if hovered == id then hovered = nil end
        return
    end
    local now = imgui.GetTime()
    if hovered ~= id then
        hovered, hoverStart = id, now
    end
    if now - hoverStart >= 0.4 then
        imgui.BeginTooltip()
        imgui.TextUnformatted(label)
        imgui.EndTooltip()
    end
end

function buttons.control(id, icon, size, label, width, hint)
    local source = 16
    for _, resolution in ipairs({16, 24, 32, 48, 64, 128}) do
        source = resolution
        if source >= size then break end
    end
    local image = texture('Controls/' .. source .. '/' .. icon)
    local x, y = imgui.GetCursorScreenPos()
    local height = label and size + 6 or size
    width = width or size
    if not image then return imgui.Button((label or icon) .. '##' .. id, {width, height}) end
    local clicked = imgui.InvisibleButton('##' .. id, {width, height})
    local hover = imgui.IsItemHovered()
    local dl = imgui.GetWindowDrawList()
    local inset = label and 6 or 0
    if label then
        local background = hover and 22 or 21 -- ButtonHovered / Button
        dl:AddRectFilled({x, y}, {x + width, y + height}, imgui.GetColorU32(background), 6)
        dl:AddText({x + size + 14, y + (height - imgui.GetTextLineHeight()) / 2},
            imgui.GetColorU32(0), label)
    end
    local top = y + (height - size) / 2
    dl:AddImage(image, {x + inset, top}, {x + inset + size, top + size},
        {0, 0}, {1, 1}, hover and 0xFFFFFFFF or 0xE6FFFFFF)
    if not label then tooltip(id, hint or 'Settings') end
    return clicked
end

function buttons.draw(label, hint, selected, width, glow)
    local name = label:gsub(' ', '')
    local normal = texture('Set-Buttons/Normal/' .. name)
    local image = selected and texture('Set-Buttons/Selected/' .. name) or normal
    local height = width / 2
    local id = '##set_' .. name
    local x, y = imgui.GetCursorScreenPos()
    local clicked
    if image then
        clicked = imgui.InvisibleButton(id, {width, height})
        local dl = imgui.GetWindowDrawList()
        local halo = glow and texture('Set-Buttons/glow')
        if halo then
            -- Center the 300 x 150 glow at the same scale as the 256 x 128 button.
            local scale = width / 256
            local dx, dy = 22 * scale, 11 * scale
            dl:AddImage(halo, {x - dx, y - dy}, {x + width + dx, y + height + dy},
                {0, 0}, {1, 1}, glow)
        end
        local tint = imgui.IsItemHovered() and 0xFFFFFFFF or 0xF5FFFFFF
        dl:AddImage(image, {x, y}, {x + width, y + height}, {0, 0}, {1, 1}, tint)
    else
        -- Keep the controls usable if the graphics device is unavailable.
        clicked = imgui.Button(label .. id, {width, height})
    end
    tooltip(id, hint)
    return clicked
end

return buttons
