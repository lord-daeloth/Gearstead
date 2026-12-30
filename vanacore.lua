-- YunaGearOpt - Copyright (C) 2026 Yunas (https://github.com/YunasXI) - GPL-3.0 with an author-credit term: see LICENSE and NOTICE
-- Modified by Gearstead contributors (2026-12-26).
-- Adapted inventory, item and resource access from yunagearopt.lua for VanaCore.

local vana = vana
local ffi = require('ffi')

-------------------------------------------------------------------------------
-- The Ashita objects VanaCore hosts, called through their vtables (the slots of Ashita's SDK, interface 4.16)
-------------------------------------------------------------------------------
if not pcall(ffi.typeof, 'gearstead_IItem') then
ffi.cdef[[
    typedef struct { uint16_t AbilityId; int8_t Level; uint8_t Unknown0000; } gearstead_IMonAbility;
    typedef struct { uint16_t Id; uint16_t Index; uint32_t Count; uint32_t Flags; uint32_t Price; uint8_t Extra[28]; } gearstead_item_t;
    typedef struct {
        uint32_t Id; uint16_t Flags; uint16_t StackSize; uint16_t Type; uint16_t ResourceId; uint16_t Targets;
        uint16_t Level; uint16_t Slots; uint16_t Races; uint32_t Jobs; uint16_t SuperiorLevel; uint16_t ShieldSize;
        uint8_t MaxCharges; uint16_t CastTime; uint16_t CastDelay; uint32_t RecastDelay; uint16_t BaseItemId;
        uint16_t ItemLevel; uint16_t Damage; uint16_t Delay; uint16_t DPS; uint8_t Skill; uint8_t JugSize;
        uint32_t WeaponUnknown0000; uint8_t Range; uint8_t AreaRange; uint8_t AreaShapeType; uint8_t AreaCursorTargetType;
        uint16_t Element; uint32_t Storage; uint32_t AttachmentFlags;
        uint16_t InstinctCost;
        uint16_t MonstrosityId; char MonstrosityName[0x20]; uint8_t MonstrosityData[0x0A];
        gearstead_IMonAbility MonstrosityAbilities[0x10];
        uint16_t PuppetSlotId; uint32_t PuppetElements;
        uint8_t SlipData[0x46];
        uint16_t UsableData0000; uint32_t UsableData0001; uint32_t UsableData0002;
        uint32_t Article;
        const char* Name[3]; const char* Description[3]; const char* LogNameSingular[3]; const char* LogNamePlural[3];
        uint32_t ImageSize; uint8_t ImageType; uint8_t ImageName[0x10]; uint8_t Bitmap[0x980];
    } gearstead_IItem;
]]
end

-- object name -> its pointer (looked up again if it wasn't there yet)
local pointers = {}
local function pointer(name)
    local p = pointers[name]
    if p == nil then
        local raw = vana.ashita.object(name)
        if raw ~= nil then
            p = ffi.cast('void*', raw)
            pointers[name] = p
        end
    end
    return p
end

-- A method of an Ashita object: its vtable slot, cast once
local function method(object, slot, signature)
    local fntype = ffi.typeof(signature)
    local cache_vt, cache_fn
    return function (...)
        local p = pointer(object)
        if p == nil then return nil end
        local vt = ffi.cast('void***', p)[0]
        if vt ~= cache_vt then
            cache_vt, cache_fn = vt, ffi.cast(fntype, vt[slot])
        end
        return cache_fn(p, ...)
    end
end

local rm_item_by_id = method('resources', 5, 'void* (__thiscall *)(void*, uint32_t)')
local inv_container_item = method('inventory', 1, 'void* (__thiscall *)(void*, uint32_t, uint32_t)')
local inv_count_max = method('inventory', 3, 'uint32_t (__thiscall *)(void*, uint32_t)')
local item_mt = {
    __index = function (self, key)
        local it = rawget(self, '__s')
        if key == 'Name' or key == 'Description' then
            local list = it[key]
            local function text(i) return list[i] ~= nil and ffi.string(list[i]) or nil end
            local v = { text(0) or text(2), text(1), text(2) }
            rawset(self, key, v)
            return v
        end
        if key == 'Bitmap' then
            local v = ffi.string(it.Bitmap, math.min(tonumber(it.ImageSize) or 0, 0x980))
            rawset(self, key, v)
            return v
        end
        local ok, v = pcall(function () return it[key] end)
        if ok then return v end
        return nil
    end,
}
local items = setmetatable({}, { __mode = 'v' })
local function item_by_id(id)
    id = tonumber(id) or 0
    local cached = items[id]
    if cached ~= nil then return cached end
    local ok, p = pcall(rm_item_by_id, id)
    if not ok or p == nil then return nil end
    local s = ffi.cast('gearstead_IItem*', p)
    if s == nil then return nil end
    local obj = setmetatable({ __s = s }, item_mt)
    items[id] = obj
    return obj
end

-------------------------------------------------------------------------------
local function bag_item(cid, idx)
    local ok, p = pcall(inv_container_item, tonumber(cid) or 0, tonumber(idx) or 0)
    if not ok or p == nil then return nil end
    local s = ffi.cast('gearstead_item_t*', p)
    if s == nil then return nil end
    return { Id = s.Id, Index = s.Index, Count = s.Count, Flags = s.Flags, Price = s.Price, Extra = ffi.string(s.Extra, 28) }
end

local inventory = {
    GetContainerItem = function (_, cid, idx) return bag_item(cid, idx) end,
    GetContainerCountMax = function (_, cid)
        local ok, n = pcall(inv_count_max, tonumber(cid) or 0)
        return ok and tonumber(n) or 0
    end,
}
local function equippedItem(slot, equipment)
    equipment = equipment or vana.game.equipment()
    local location = equipment and equipment[slot]
    if not location or not location.index or location.index == 0 then return nil end
    return bag_item(location.container, location.index)
end

local function race()
    local party = vana.game.party()
    local member = party and party.members and party.members[1]
    local index = member and member.target_index
    if not index or index == 0 then return nil end
    local entity = vana.game.entity(index)
    return entity and entity.race
end

local function ammoSkill()
    local item = equippedItem(3)
    local resource = item and item_by_id(item.Id)
    return resource and resource.Skill
end

return { inventory = inventory, item = item_by_id, ammoSkill = ammoSkill, equippedItem = equippedItem, race = race }
