-- YunaGearOpt - Copyright (C) 2026 Yunas (https://github.com/YunasXI) - GPL-3.0 with an author-credit term: see LICENSE and NOTICE
-- Modified by Gearstead contributors (2026-12-29).
-- Adapted YunaGearOpt's core.lua for manual set selection, slot locks and crafting.
local bit = require("bit")
local bags = { [0]="Inventory", [8]="Wardrobe", [10]="Wardrobe 2", [11]="Wardrobe 3", [12]="Wardrobe 4", [13]="Wardrobe 5", [14]="Wardrobe 6", [15]="Wardrobe 7", [16]="Wardrobe 8" }
local ui = {}
local path, inventory, resource, player, ammoSkill, equippedItem, playerRace
local function base_path() return path end
local function job_level() return player.main_job_level end
local function main_job() return player.main_job end
local function sub_job() return player.sub_job or 0 end
local function msg(message) error(message, 0) end

local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
               'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local SLOTS = {
    { key = 'main',  label = 'Main',   mask = 0x0001, tag = 'main' },
    { key = 'sub',   label = 'Sub',    mask = 0x0002, tag = 'sub' },
    { key = 'range', label = 'Range',  mask = 0x0004, tag = 'range', ranged = true },
    { key = 'ammo',  label = 'Ammo',   mask = 0x0008, tag = 'ammo' },
    { key = 'head',  label = 'Head',   mask = 0x0010, tag = 'head' },
    { key = 'neck',  label = 'Neck',   mask = 0x0200, tag = 'neck' },
    { key = 'ear1',  label = 'Ear 1',  mask = 0x1800, tag = 'lear' },
    { key = 'ear2',  label = 'Ear 2',  mask = 0x1800, tag = 'rear' },
    { key = 'body',  label = 'Body',   mask = 0x0020, tag = 'body' },
    { key = 'hands', label = 'Hands',  mask = 0x0040, tag = 'hands' },
    { key = 'ring1', label = 'Ring 1', mask = 0x6000, tag = 'lring' },
    { key = 'ring2', label = 'Ring 2', mask = 0x6000, tag = 'rring' },
    { key = 'back',  label = 'Back',   mask = 0x8000, tag = 'back' },
    { key = 'waist', label = 'Waist',  mask = 0x0400, tag = 'waist' },
    { key = 'legs',  label = 'Legs',   mask = 0x0080, tag = 'legs' },
    { key = 'feet',  label = 'Feet',   mask = 0x0100, tag = 'feet' },
};

local SLOT_IDS = {
    main = 0, sub = 1, range = 2, ammo = 3, head = 4, body = 5, hands = 6,
    legs = 7, feet = 8, neck = 9, waist = 10, ear1 = 11, ear2 = 12,
    ring1 = 13, ring2 = 14, back = 15,
}
local slotsById = {}
for _, slot in ipairs(SLOTS) do slotsById[SLOT_IDS[slot.key]] = slot end
local actions = {};
local TWO_HANDED = { [4] = true, [6] = true, [7] = true, [8] = true, [10] = true, [12] = true };
local SKILL_H2H, INSTRUMENTS = 1, { [41] = true, [42] = true };
local S, data, AUG = nil, nil, {};
local BIS_REF = {};   -- bis.lua: curated Best in Slot sets per job
local SERVER = {};    -- server_stats.lua: real base stats per item id from the CatsEyeXI server
-- Crafting / gathering gear (Weaver's / Tanner's cuffs, smocks, aprons, synergy gear...) never belongs in a combat set.
-- Names need the possessive ("Miner's") so real gear such as Minerva's Ring is never caught by mistake.
local CRAFT_NAMES = { "^weaver's", "^tanner's", "^boneworker's", "^smithy's", "^goldsmith's", "^alchemist's", "^carpenter's",
                      "^culinarian's", "^chef's", "^fisherman's", "^angler's", "^digger's", "^miner's", "^craftsman's", "^artisan's" };
local CRAFT_WORDS = { 'craft', 'woodworking', 'smithing', 'alchemy', 'cooking', 'fishing', 'synthesis', 'synergy', 'digging' };
local function is_craft_gear(name, desc)
    local n = (name or ''):lower();
    for _, pat in ipairs(CRAFT_NAMES) do if n:find(pat) then return true; end end
    if n:find('smock', 1, true) or n:find('apron', 1, true) or n:find('synergy', 1, true) then return true; end
    local text = ((desc or '') .. ' ' .. n):lower();
    for _, w in ipairs(CRAFT_WORDS) do if text:find(w, 1, true) then return true; end end
    return false;
end
local owned, base_cache = {}, {};
local function in_list(list, value)
    for _, v in ipairs(list or {}) do if v == value then return true; end end
    return false;
end

-- Body pieces that also take up other slots (data.lua: covers). Matched without punctuation, so
-- "Rambler's Cloak" and "Ramblers Cloak" are the same piece.
local function cover_key(n)
    return ((n or ''):lower():gsub('[^%w%+]', ''));
end

-- Slots a set leaves covered (Kupo Suit -> legs). The exports write them as 'displaced' / empty so the
-- profile never equips something there, which would knock the suit off and start a swap loop.
local function covered_slots(assign)
    local out = {};
    for _, c in pairs(assign or {}) do
        for _, slot in ipairs((ui.covers or {})[cover_key(c.item.name)] or {}) do out[slot] = true; end
    end
    return out;
end
local function load_data()
    local okS, st = pcall(dofile, base_path() .. 'stats.lua');
    if not okS or type(st) ~= 'table' then msg('Could not load stats.lua: ' .. tostring(st)); return false; end
    local ok, d = pcall(dofile, base_path() .. 'data.lua');
    if not ok or type(d) ~= 'table' then msg('Could not load data.lua: ' .. tostring(d)); return false; end
    local ok2, a = pcall(dofile, base_path() .. 'augments.lua');
    if not ok2 or type(a) ~= 'table' then msg('Could not load augments.lua: ' .. tostring(a)); return false; end
    S, data, AUG = st, d, a;
    local okB, b = pcall(dofile, base_path() .. 'bis.lua');
    BIS_REF = (okB and type(b) == 'table') and b or {};
    local okV, v = pcall(dofile, base_path() .. 'server_stats.lua');
    SERVER = (okV and type(v) == 'table') and v or {};
    for _, sets in pairs(BIS_REF) do                       -- crafting gear is never a BiS piece
        for _, slots in pairs(sets) do
            for slot, v in pairs(slots) do
                local names = type(v) == 'table' and v or { v };
                for _, n in ipairs(names) do
                    if is_craft_gear(n, '') then slots[slot] = nil; break; end
                end
            end
        end
    end
    ui.data_excl, ui.overrides = {}, {};
    for _, name in ipairs(d.exclude or {}) do ui.data_excl[name:lower()] = true; end
    for name, stats in pairs(d.overrides or {}) do ui.overrides[name:lower()] = stats; end
    ui.job_restrict, ui.set_restrict = {}, {};
    for name, jobs in pairs(d.job_restrict or {}) do ui.job_restrict[name:lower()] = jobs; end
    -- Adept pieces count only for the job whose augment they carry
    for name, a in pairs(d.adept_augments or {}) do
        if a.job and ui.job_restrict[name:lower()] == nil then ui.job_restrict[name:lower()] = { a.job }; end
    end
    for name, sets in pairs(d.set_restrict or {}) do ui.set_restrict[name:lower()] = sets; end
    ui.stat_fix = {};
    for name, fix in pairs(d.stat_fix or {}) do ui.stat_fix[name:lower()] = fix; end
    ui.stat_remove = {};
    for name, keys in pairs(d.stat_remove or {}) do ui.stat_remove[name:lower()] = keys; end
    ui.covers = {};
    for name, slots in pairs(d.covers or {}) do ui.covers[cover_key(name)] = slots; end
    ui.no_stack = nil;                                         -- rebuilt from d.no_stack on first use
    ui.dirty = true;
    return true;
end

local function dw_active(job_id)
    -- Only jobs with one-handed melee weapons can dual wield: MNK / PUP (hand-to-hand), SAM, DRG, DRK (two-handed only)
    -- get nothing from Dual Wield, whatever the subjob (no Suppanomimi / Shukuyu Ring for them)
    do
        local one = { Axe = true, Sword = true, Dagger = true, Club = true, Katana = true };
        local ok = false;
        for _, w in ipairs((data.job_weapons or {})[JOBS[job_id]] or {}) do if one[w] then ok = true; end end
        if not ok then return false; end
    end
    if JOBS[job_id] == "NIN" and job_level() >= 10 then return true end
    if JOBS[job_id] == "DNC" and job_level() >= 20 then return true end
    if JOBS[job_id] == "THF" and job_level() >= 83 then return true end
    if job_id == main_job() then
        local sj = sub_job();
        return (JOBS[sj] == "NIN" and (player.sub_job_level or 0) >= 10) or (JOBS[sj] == "DNC" and (player.sub_job_level or 0) >= 20);
    end
    return false;
end
local STOP_WORDS = {
    'latent effect', 'set:', 'unity ranking', 'pet:', 'avatar:', 'automaton:', 'wyvern:', 'luopan:',
    'night:', 'daytime:', 'dynamis', 'aftermath', 'occasionally', 'additional effect', 'enchantment',
    'weather:', 'campaign', 'besieged', 'assault:', 'salvage', 'abyssea:', 'reives:',
    'when ', 'during ', 'vs. ', 'in areas outside',
    -- Zone-only effects
    'lumoria', 'al\'taieu', 'temenos', 'apollyon', 'limbus', 'nyzul', 'einherjar', 'voidwatch',
    'walk of echoes', 'sortie', 'odyssey', 'escha', 'reisenjima', 'ambuscade',
};

local ZONE_WORDS = { 'lumoria', 'al\'taieu', 'temenos', 'apollyon', 'limbus', 'nyzul', 'einherjar', 'voidwatch',
                     'walk of echoes', 'sortie', 'odyssey', 'escha', 'reisenjima', 'ambuscade', 'dynamis', 'abyssea',
                     'salvage', 'assault', 'besieged', 'campaign' };

local function parse_stats(desc)
    local stats = {};
    if desc == nil or desc == '' then return stats; end
    local text = desc:gsub('[\r\n]', ' '):lower();
    -- Hyphenated stat names ("Hand-to-Hand skill +9", "H-to-H"): the stat reader below stops at a hyphen
    text = text:gsub('hand%-to%-hand', 'hand to hand'):gsub('h%-to%-h', 'hand to hand');

    -- Stats followed by a zone condition ("Double Attack+2% while in Lumoria") don't count
    for _, z in ipairs(ZONE_WORDS) do
        local zp = z:gsub('(%W)', '%%%1');
        text = text:gsub('[%a"%.][%a%s"%.]-%s*[%+%-]%d+%%?%s*,?%s*while in ' .. zp, ' ');
        text = text:gsub('[%a"%.][%a%s"%.]-%s*[%+%-]%d+%%?%s*,?%s*in ' .. zp, ' ');
    end

    -- Everything after a conditional keyword (latent, set bonus, pet, zone, ...) doesn't count
    local cut = #text + 1;
    for _, word in ipairs(STOP_WORDS) do
        local p = text:find(word, 1, true);
        if p and p < cut then cut = p; end
    end
    text = text:sub(1, cut - 1);
    -- Any other "Label:" is a condition too ("Paralysis: Accuracy+20", "Dusk to dawn: ..."): only DEF / DMG / Delay are
    -- stats written with a colon. Everything from such a label on doesn't count.
    do
        local from = 1;
        while true do
            local p = text:find(':', from, true);
            if p == nil then break; end
            local word = text:sub(1, p - 1):match('([%a%.]+)%s*$');
            if word ~= 'def' and word ~= 'dmg' and word ~= 'delay' then
                local head = text:sub(1, p - 1):match('^(.-)[%a%.%s]*$') or '';
                text = head;
                break;
            end
            from = p + 1;
        end
    end

    local function add(k, v) stats[k] = (stats[k] or 0) + v; end

    local def = text:match('def:%s*(%d+)');
    if def then add('def', tonumber(def)); end
    for n in text:gmatch('spell interruption rate down%s*(%d+)') do add('sird', tonumber(n)); end
    for chunk, val in text:gmatch('([%a"%.][%a%s"%.]-)%s*([%+%-]%d+)') do
        local key = S.normalize(chunk);
        local n = tonumber((val:gsub('^%+', '')));
        if key and n then
            if S.ABS[key] then n = math.abs(n); end
            add(key, n);
        end
    end
    if stats.refresh == nil and text:find('adds "refresh" effect', 1, true) then add('refresh', 1); end
    if stats.regain == nil and text:find('adds "regain" effect', 1, true) then add('regain', 1); end
    if stats.regen == nil and text:find('adds "regen" effect', 1, true) then add('regen', 1); end
    for _, k in ipairs({ 'sublimation', 'berserk', 'warcry', 'aggressor', 'meditate', 'boost' }) do
        if stats[k] == nil and (text:find('enhances "' .. k .. '" effect', 1, true) or text:find('augments "' .. k .. '"', 1, true)) then
            add(k, 1);
        end
    end
    return stats;
end

----------------------------------------------------------------------------------------------------
-- Augments: read from each item, decoded with the server table + the client's augment list
----------------------------------------------------------------------------------------------------
local function byte_reader(item)
    local e = item.Extra;
    if e == nil then return nil; end
    local t = type(e);
    if t == 'string' then return function(i) return e:byte(i + 1) or 0; end; end
    if t == 'table' then return function(i) return tonumber(e[i + 1]) or 0; end; end
    return function(i)
        local ok, v = pcall(function() return e[i]; end);
        return (ok and tonumber(v)) or 0;
    end;
end

local function decode_augments(rd)
    local stats, unknown = {}, {};
    if rd == nil then return stats, unknown, false; end
    local kind, sub = rd(0), rd(1);
    if bit.band(kind, 0x02) == 0 then return stats, unknown, false; end
    if bit.band(sub, 0x08 + 0x10 + 0x20 + 0x80) ~= 0 then return stats, unknown, false; end
    local count = bit.band(sub, 0x40) ~= 0 and 4 or 5;
    local any = false;
    for k = 0, count - 1 do
        local raw = rd(2 + k * 2) + rd(3 + k * 2) * 256;
        local id, v = bit.band(raw, 0x7FF), bit.rshift(raw, 11);
        if id ~= 0 then
            any = true;
            local defs = AUG[id];
            if defs then
                for _, d in ipairs(defs) do
                    local key, a, b, c, src = d[1], d[2], d[3], d[4], d[5];
                    local val;
                    if src == 'w' then
                        val = (v + a) * b;
                    else
                        val = (a > 0 and a + v or a - v) * math.max(b, 1) / c;
                    end
                    if S.ABS[key] then val = math.abs(val); end
                    stats[key] = (stats[key] or 0) + val;
                end
            else
                table.insert(unknown, id);
            end
        end
    end
    return stats, unknown, any;
end

----------------------------------------------------------------------------------------------------
-- Scanning
----------------------------------------------------------------------------------------------------
-- Job ability effects ("Enhances Berserk") are often scripted on the server rather than stored as a stat,
-- so for these the description is still read when the server data has nothing.
local SCRIPTED = { 'berserk', 'warcry', 'aggressor', 'meditate', 'boost', 'sublimation', 'roll', 'rolldur', 'rolldelay', 'rollaoe', 'regain' };

-- Base stats for an item: overrides > server stats (server_stats.lua) > parsed description,
-- then stat_fix / stat_remove from data.lua
local function compute_base(id, name, desc)
    local lname = name:lower();
    local base = ui.overrides[lname];
    if base == nil then
        base = base_cache[id];
        if base == nil then
            local server = SERVER[id];
            if server then
                base = {};
                for k, v in pairs(server) do base[k] = v; end
                local parsed = parse_stats(desc);
                for _, k in ipairs(SCRIPTED) do
                    if base[k] == nil and parsed[k] ~= nil then base[k] = parsed[k]; end
                end
            else
                base = parse_stats(desc);
            end
            base_cache[id] = base;
        end
    end
    local fix = ui.stat_fix[lname];
    if fix then
        local fixed = {};
        for k, v in pairs(base) do fixed[k] = v; end
        for k, v in pairs(fix) do fixed[k] = v; end
        base = fixed;
    end
    local remove = ui.stat_remove[lname];
    if remove then
        local trimmed = {};
        for k, v in pairs(base) do trimmed[k] = v; end
        for _, k in ipairs(remove) do trimmed[k] = nil; end
        base = trimmed;
    end
    return base;
end

-- DMG and Delay are available on the resource even when the server stat
-- table only contains the weapon's bonuses. H2H delay is an addition.
local function weaponStats(resource, description, stats)
    local skill = resource.Skill or 0
    if skill < 1 or (skill > 12 and (skill < 25 or skill > 27)) then return end
    local damage = resource.Damage or 0
    local delay = resource.Delay or 0
    if damage == 0 then damage = tonumber(description:match('DMG:%s*%+?(%d+)')) or 0 end
    if delay == 0 then delay = tonumber(description:match('Delay:%s*%+?(%d+)')) or 0 end
    if skill == SKILL_H2H then delay = delay + 480 end
    if skill >= 25 then
        stats.rangedDamage = damage
        if delay > 0 then stats.rangedDps = damage * 60 / delay end
    else
        stats.weaponDamage = damage
        if delay > 0 then stats.weaponDps = damage * 60 / delay end
    end
end

local function scan()
    owned, ui.augmented = {}, 0;
    actions.craft_owned = {};
    local ok, err = pcall(function()
        local inv = inventory;
        local res = resource;
        for cid, cname in pairs(bags) do
            local max = inv:GetContainerCountMax(cid) or 0;
            for i = 1, max do
                local it = inv:GetContainerItem(cid, i);
                if it ~= nil and it.Id ~= 0 and it.Id ~= 65535 then
                    local r = res(it.Id);
                    if r ~= nil and r.Slots ~= nil and r.Slots ~= 0 then
                        local name = r.Name[1] or '';
                        local desc = r.Description and r.Description[1] or '';
                      -- (gear with its own stat entry in data.lua is never craft gear: Chocobo Shirt mentions digging)
                      if ui.stat_fix[name:lower()] or not (is_craft_gear(name, desc) or actions.craft_of(name, desc)) then
                        local base = compute_base(it.Id, name, desc);
                        local rd = byte_reader(it);
                        local aug, unknown, augmented = decode_augments(rd);
                        local stats = {};
                        for k, v in pairs(base) do stats[k] = v; end
                        for k, v in pairs(aug) do stats[k] = (stats[k] or 0) + v; end
                        if bit.band(r.Slots, 0x07) ~= 0 or r.Skill == 27 then weaponStats(r, desc, stats) end
                        if augmented then ui.augmented = ui.augmented + 1; end
                        table.insert(owned, {
                            id = it.Id, name = name, where = cname, desc = desc, rd = rd, races = r.Races,
                            extra = it.Extra,
                            slots = r.Slots, jobs = r.Jobs or 0, level = r.Level or 0,
                            skill = r.Skill or 0, shield = r.ShieldSize or 0,
                            base = base, aug = aug, unknown = unknown, augmented = augmented, stats = stats,
                        });
                      else                                       -- (crafting gear: only the Crafting set uses it)
                        table.insert(actions.craft_owned, {
                            id = it.Id, name = name, where = cname, desc = desc, slots = r.Slots, jobs = r.Jobs or 0,
                            races = r.Races,
                            level = r.Level or 0, skill = r.Skill or 0, shield = r.ShieldSize or 0,
                            base = {}, aug = {}, unknown = {}, augmented = false, stats = {}, craft = true,
                        });
                      end
                    end
                end
            end
        end
    end);
    if not ok then msg('Scan error: ' .. tostring(err)); end
    ui.last_scan = os.date('%H:%M:%S');
    ui.dirty = true;
    return #owned;
end
local function name_key(n)
    return (n or ''):lower():gsub("'s%f[%W]", ''):gsub('[^%w%+]', '');
end

-- data.lua no_stack: "Brutal Earring" and "Brutal Earring +1" share one family key; nil for every other item
function actions.stack_family(name)
    if ui.no_stack == nil then
        ui.no_stack = {};
        for _, n in ipairs((data and data.no_stack) or {}) do ui.no_stack[name_key(n)] = true; end
    end
    local base = name_key(((name or ''):gsub('%s*%+%d+$', '')));
    return ui.no_stack[base] and base or nil;
end

local function weights_for(job_id, desc)
    local w = {};
    if desc.kind == 'ws' then
        w = ws_weights(desc.ws);
    else
        for k, v in pairs(desc.base_weights or {}) do w[k] = v; end
        if desc.kind == 'tp' and dw_active(job_id) then w.dw = data.dual_wield_weight or 5; end
    end
    -- "Polearm skill +7" etc. count like Combat Skill, but only for the weapon types this job uses
    if w.combatskill and w.combatskill > 0 and S and S.SKILL_KEY then
        for _, sn in ipairs((data.job_weapons or {})[JOBS[job_id]] or {}) do
            local k = S.SKILL_KEY[sn];
            if k and w[k] == nil then w[k] = w.combatskill; end
        end
    end
    -- Jobs with no MP of their own: MP / Refresh are worth nothing (no Royal Cloak, Wivre Hairpin on MNK).
    -- Magic accuracy, MAB and Fast Cast stay: NIN Ninjutsu / Utsusemi and COR Quick Draw use them.
    if in_list(data.no_mp_jobs, JOBS[job_id]) and not desc.mp_sub then
        for _, k in ipairs({ 'mp', 'refresh', 'hmp', 'cmp' }) do w[k] = nil; end
    end
    return w;
end
local function is_excluded(name)
    local n = (name or ''):lower();
    return ui.data_excl[n];
end

local function set_excluded(job_id, desc, name)
    local by_set = (data.set_exclude or {})[JOBS[job_id]] or {};
    for _, list in ipairs({ by_set[desc.id] or {}, by_set['*'] or {} }) do   -- '*' = every set of the job
        for _, n in ipairs(list) do
            if name_key(n) == name_key(name) then return true; end
        end
    end
    return false;
end

local function score_of(stats, w)
    local total = 0;
    for k, v in pairs(stats) do
        local wk = w[k];
        if wk then total = total + v * wk; end
    end
    return total;
end

-- Armor set bonuses (data.set_bonuses): pieces of one Salvage / Assault family in head / body / hands / legs / feet
actions.ARMOR_SLOTS = { head = true, body = true, hands = true, legs = true, feet = true };
function actions.add_set_bonuses(assign, w, totals)
    local list = data and data.set_bonuses;
    if list == nil then return; end
    for _, sb in ipairs(list) do
        if w[sb.stat] then
            local n = 0;
            for slot, c in pairs(assign) do
                if actions.ARMOR_SLOTS[slot] and c.item and c.item.name then
                    local k = c.item._sbkey;
                    if k == nil then k = c.item.name:lower():gsub('[^%w]', ''); c.item._sbkey = k; end
                    for _, pre in ipairs(sb.prefixes) do
                        if k:sub(1, #pre) == pre then n = n + 1; break; end
                    end
                end
            end
            local v = n > 0 and (sb.values[math.min(n, #sb.values)] or 0) or 0;
            if v ~= 0 then totals[sb.stat] = (totals[sb.stat] or 0) + v; end
        end
    end
end

local function set_totals(assign, w)
    local totals = {};
    for _, c in pairs(assign) do
        for k, v in pairs(c.item.stats) do
            if w[k] then totals[k] = (totals[k] or 0) + v; end
        end
    end
    actions.add_set_bonuses(assign, w, totals);
    return totals;
end

local function capped(k, v, caps)
    local cap = caps[k];
    if cap == nil then return v; end
    if cap >= 0 then return math.min(v, cap); end
    return math.max(v, cap);
end

local function set_score(assign, w, caps)
    local sc = 0
    -- Preferences count once per piece, outside the caps on equipment stats.
    for _, piece in pairs(assign) do sc = sc + (piece.bonus or 0) end
    for k, v in pairs(set_totals(assign, w)) do sc = sc + capped(k, v, caps) * w[k]; end
    return sc;
end

local function can_wear(item, job_id, lvl, race)
    if race > 0 and item.races and item.races ~= 0 and bit.band(item.races, bit.lshift(1, race)) == 0 then
        return false
    end
    local only = ui.job_restrict[item.name:lower()];
    if only then
        if not in_list(only, JOBS[job_id]) then return false; end
    elseif bit.band(item.jobs, bit.lshift(1, job_id)) == 0 then
        return false;
    end
    if item.level > lvl then return false; end
    return true;
end

local function sub_ok(main, sub, dw)
    if sub == nil then return true; end
    local mi = main and main.item;
    if mi and mi.skill == SKILL_H2H then return false; end
    if mi and TWO_HANDED[mi.skill] then return sub.item.skill == 0 and sub.item.shield == 0; end   -- grip
    if sub.item.shield > 0 then return true; end                                                    -- shield
    if sub.item.skill > 0 and not TWO_HANDED[sub.item.skill] then return dw; end                   -- off-hand weapon
    return false;                                                                                   -- grip without 2H
end
local function rangedWeapon(item, desc)
    if item.skill ~= 25 and item.skill ~= 26 and item.skill ~= 27 then return false end
    if desc.abbr == 'COR' and item.skill ~= 26 then return false end
    if desc.ammoSkill and item.skill ~= desc.ammoSkill then return false end
    return true
end

local function active_slots(desc)
    local list = {}
    if desc.crafting then
        for _, def in ipairs(SLOTS) do
            if not def.ranged and def.key ~= "ammo" then table.insert(list, def) end
        end
        return list
    end
    for _, def in ipairs(SLOTS) do
        local use = true
        if def.ranged then use = desc.range ~= nil end
        if def.key == "ammo" then use = not desc.no_ammo and not desc.range end
        if use then table.insert(list, def) end
    end
    return list
end
local function slot_candidate_ok(def, item, desc)
    local sets = ui.set_restrict[item.name:lower()];
    if sets and not in_list(sets, desc.id) then return false; end
    if def.key == 'ammo' then
        if desc.throwing then
            return item.skill == 27 and (not desc.shuriken or item.name:lower():find('shuriken', 1, true))
        end
        if item.skill > 0 then return false end
    end
    if def.key == 'range' and desc.range == 'weapon' then
        return rangedWeapon(item, desc)
    end
    if def.key == 'main' and item.skill == 0 then return false; end
    if def.key == 'range' and desc.range == 'instrument' and not INSTRUMENTS[item.skill] then return false; end
    return true;
end


-- Explicit preferences take precedence over the curated reference.
local explicitBonus, curatedBonus = 5, 3

local function preferred_for(job_id, desc)
    local bonuses, counts = {}, {}
    if desc.throwing then
        for _, name in ipairs((data.keep_ammo or {})[desc.abbr] or {}) do
            local key = name_key(name)
            bonuses[key], counts[key] = explicitBonus, 1
        end
    end
    local reference = (BIS_REF[JOBS[job_id]] or {})[desc.id] or {}
    for _, entry in pairs(reference) do
        local names = type(entry) == 'table' and entry or {entry}
        for _, name in ipairs(names) do
            local key = name_key(name)
            bonuses[key] = curatedBonus
            counts[key] = (counts[key] or 0) + 1
        end
    end
    for _, rule in ipairs(data.preferred or {}) do
        local ok = true;
        if rule.jobs and not in_list(rule.jobs, JOBS[job_id]) then ok = false; end
        if ok and rule.sets and not in_list(rule.sets, desc.id) then ok = false; end
        if ok and rule.ws then
            if desc.kind ~= 'ws' or desc.ws == nil then
                ok = false;
            elseif rule.ws == 'single' then
                ok = (desc.ws.hits or 1) == 1;
            elseif rule.ws == 'multi' then
                ok = (desc.ws.hits or 1) > 1;
            end
        end
        if ok and rule.ws_stat then
            ok = desc.kind == 'ws' and desc.ws ~= nil and ((desc.ws.mods or {})[rule.ws_stat] or 0) > 0;
        end
        -- ws_names = only these weaponskills (e.g. Fotia on the fTP-replicating ones)
        if ok and rule.ws_names then
            ok = desc.kind == 'ws' and desc.ws ~= nil and in_list(rule.ws_names, desc.ws.name);
        end
        if ok and not rule.sets and not rule.ws and not rule.ws_stat and not rule.ws_names then ok = false; end
        if ok then
            for _, name in ipairs(rule.items or {}) do
                local key = name_key(name)
                bonuses[key] = explicitBonus
                counts[key] = counts[key] or 1
            end
        end
    end
    return bonuses, counts
end

-- Fill only eligible, unlocked slots. An item listed once can claim just
-- one copy even when it fits both rings or both ears.
local function prioritize(slots, candidates, assign, used, locked, counts)
    local families = {}
    for _, piece in pairs(assign) do
        local family = actions.stack_family(piece.item.name)
        if family then families[family] = true end
        local key = name_key(piece.item.name)
        if counts[key] then counts[key] = counts[key] - 1 end
    end
    for _, priority in ipairs({explicitBonus, curatedBonus}) do
        for _, slot in ipairs(slots) do
            if not locked[slot.key] then
                for _, piece in ipairs(candidates[slot.key]) do
                    if piece.bonus == priority and not used[piece.idx] then
                        local key = name_key(piece.item.name)
                        local family = actions.stack_family(piece.item.name)
                        if counts[key] > 0 and not families[family] then
                            assign[slot.key], used[piece.idx], locked[slot.key] = piece, true, true
                            piece.priority = priority == explicitBonus and 'Explicit preference' or 'Curated Best in Slot'
                            counts[key] = counts[key] - 1
                            if family then families[family] = true end
                            break
                        end
                    end
                end
            end
        end
    end
end

-- Compare complete pairs against the selected armor. A two-handed weapon
-- with a grip can beat a one-handed weapon even if its own score is lower.
local function chooseWeapons(assign, candidates, weights, caps, dualWield, locks)
    if locks.main and locks.sub then return end
    local fixedMain, fixedSub = assign.main, assign.sub
    local mains = locks.main and { fixedMain } or candidates.main
    local subs = locks.sub and {} or candidates.sub
    local best = set_score(assign, weights, caps)
    local bestMain, bestSub = fixedMain, fixedSub
    for _, main in ipairs(mains) do
        assign.main, assign.sub = main, fixedSub
        local score = set_score(assign, weights, caps)
        if score > best and sub_ok(main, fixedSub, dualWield) then
            best, bestMain, bestSub = score, main, fixedSub
        end
        for _, sub in ipairs(subs) do
            if main.idx ~= sub.idx and sub_ok(main, sub, dualWield) then
                assign.sub = sub
                score = set_score(assign, weights, caps)
                if score > best then
                    best, bestMain, bestSub = score, main, sub
                end
            end
        end
    end
    assign.main, assign.sub = bestMain, bestSub
end

-- Reserve the worn pieces before scoring. This also prevents a locked ring
-- or earring from being picked for the other slot.
local function reserveLocked(locks, pool)
    local assign, reserved, blocked = {}, {}, {}
    for _, slot in ipairs(SLOTS) do
        if locks[slot.key] then
            blocked[slot.key] = true
            local worn = equippedItem(SLOT_IDS[slot.key])
            if worn then
                reserved[worn.Id] = true
                for idx, item in ipairs(pool) do
                    if item.id == worn.Id and bit.band(item.slots, slot.mask) ~= 0 then
                        assign[slot.key] = { idx = idx, item = item }
                        break
                    end
                end
            end
        end
    end
    for key in pairs(covered_slots(assign)) do blocked[key] = true end
    return assign, reserved, blocked
end

-- A throwing item in Ammo can be used on its own. Bows and guns use
-- matching ammunition, so preserve that pairing when picking a launcher.
local function rangedOptions(desc, job_id, race)
    if desc.crafting or desc.range == 'instrument' then return end
    local skill = ammoSkill and ammoSkill()
    if skill == 25 or skill == 26 or (skill == 27 and desc.locks.ammo) then
        desc.ammoSkill, desc.no_ammo = skill, true
    end
    if desc.range or (desc.kind ~= 'tp' and not data.keep_ammo[desc.abbr]) then return end
    local range = equippedItem(SLOT_IDS.range)
    local current = range and resource(range.Id)
    local hasLauncher = current and (current.Skill == 25 or current.Skill == 26)
    if hasLauncher then desc.no_ammo = true end
    local hasRange, hasThrowing, hasShuriken = false, false, false
    for _, item in ipairs(owned) do
        if can_wear(item, job_id, job_level(), race) and not is_excluded(item.name)
            and not set_excluded(job_id, desc, item.name) then
            if bit.band(item.slots, 0x04) ~= 0 and rangedWeapon(item, desc) then
                hasRange = true
            elseif bit.band(item.slots, 0x08) ~= 0 and item.skill == 27 then
                hasThrowing = true
                if item.name:lower():find('shuriken', 1, true) then hasShuriken = true end
            end
        end
    end
    if not desc.no_ammo and not desc.locks.ammo and hasThrowing
        and desc.abbr ~= 'RNG' and desc.abbr ~= 'COR'
        and (hasShuriken or not hasRange or desc.locks.range) then
        desc.throwing, desc.shuriken = true, hasShuriken
    elseif hasRange and not desc.locks.range and desc.kind == 'tp' then
        desc.range = 'weapon'
    end
end

function actions.opt0(job_id, desc)
    local w, caps = weights_for(job_id, desc), desc.caps or {};
    local lvl, dw = job_level(), dw_active(job_id)
    local race = playerRace and playerRace() or 0
    rangedOptions(desc, job_id, race)
    if desc.crafting then
        -- Use the same craft score for individual pieces and weapon pairs.
        w.craft = 1
    elseif desc.kind == 'tp' then
        w.weaponDamage, w.weaponDps = 2, 8
    end
    if desc.range == 'weapon' or desc.throwing then
        w.rangedDamage, w.rangedDps = 2, 8
    end
    if lvl <= 30 then w = actions.fold30(w) end
    local slots = active_slots(desc)
    local pool = desc.crafting and actions.craft_owned or owned
    if desc.crafting then
        for _, item in ipairs(pool) do
            item.stats.craft = item.skill ~= 48 and actions.craft_score(desc.craft, item.name, item.desc) or 0
        end
    end
    local preferences, counts = preferred_for(job_id, desc)
    local assign, reserved, blocked = reserveLocked(desc.locks, pool)
    local full, cands = {}, {};
    -- The sets you stand in (Idle, PDT, MDT, Evasion, Resting, Refresh): between two close pieces the higher-level one
    -- wins (+0.004 a level, so a level 20 piece needs a real edge to beat a level 75 one); only pieces that score at all
    local lv_tie = desc.kind ~= 'tp' and desc.kind ~= 'ws' and actions.base_set(desc);
    for _, def in ipairs(slots) do
        local all, list = {}, {};
        for idx, item in ipairs(pool) do
            local conflicts = reserved[item.id] or blocked[def.key]
            if not conflicts and bit.band(item.slots, def.mask) ~= 0 then
                for _, covered in ipairs(ui.covers[cover_key(item.name)] or {}) do
                    if blocked[covered] then conflicts = true end
                end
            end
            if not conflicts and bit.band(item.slots, def.mask) ~= 0 and can_wear(item, job_id, lvl, race) then
                local bonus = preferences[name_key(item.name)] or 0
                local c = { idx = idx, item = item, bonus = bonus, score = score_of(item.stats, w) + bonus }
                if lv_tie and c.score > 0 then c.score = c.score + (tonumber(item.level) or 0) * 0.004; end
                table.insert(all, c);
                if (c.score > 0 or (desc.trust_curated and bonus > 0))
                        and not is_excluded(item.name) and not set_excluded(job_id, desc, item.name)
                        and slot_candidate_ok(def, item, desc) then
                    table.insert(list, c);
                end
            end
        end
        table.sort(all, function(x, y) return x.score > y.score; end);
        table.sort(list, function(x, y) return x.score > y.score; end);
        full[def.key], cands[def.key] = all, list;
    end

    -- Reserve the hands for the paired search after armor selection.
    local used, locked = {}, blocked
    locked.main, locked.sub = true, true
    if JOBS[job_id] == "RNG" or JOBS[job_id] == "COR" then locked.ammo = true end
    if desc.trust_curated then prioritize(slots, cands, assign, used, locked, counts) end
    for _, def in ipairs(slots) do
        if not locked[def.key] then
            for _, c in ipairs(cands[def.key]) do
                if not used[c.idx] then
                    assign[def.key], used[c.idx] = c, true;
                    break;
                end
            end
        end
    end

    -- Normal + HQ versions that don't work together (data.lua no_stack, e.g. Brutal Earring + Brutal Earring +1):
    -- keep the better one (a slot you picked by hand wins), the other slot takes its next best piece
    local fam = actions.stack_family;
    do
        local keep = {};
        for _, def in ipairs(slots) do
            local c = assign[def.key];
            local f = c and fam(c.item.name);
            if f then
                local k = keep[f];
                if k == nil or (locked[def.key] and not locked[k]) or (not locked[k] and c.score > assign[k].score) then keep[f] = def.key; end
            end
        end
        for _, def in ipairs(slots) do
            local c = assign[def.key];
            local f = c and fam(c.item.name);
            if f and keep[f] ~= def.key and not locked[def.key] then
                used[c.idx] = nil; assign[def.key] = nil;
                for _, alt in ipairs(cands[def.key]) do
                    local af = fam(alt.item.name);
                    if not used[alt.idx] and (af == nil or keep[af] == nil) then
                        assign[def.key], used[alt.idx] = alt, true;
                        if af then keep[af] = def.key; end
                        break;
                    end
                end
            end
        end
    end


    local best = set_score(assign, w, caps);
    for _ = 1, 10 do
        local improved = false;
        for _, def in ipairs(slots) do
            if not locked[def.key] then
                local cur, options = assign[def.key], cands[def.key];
                for i = 0, #options do
                    local c = options[i];
                    local valid = c ~= cur and (c == nil or not used[c.idx]);
                    if valid and c and fam(c.item.name) then         -- never swap in the other half of a no_stack pair
                        local cf = fam(c.item.name);
                        for k2, other in pairs(assign) do
                            if k2 ~= def.key and other and fam(other.item.name) == cf then valid = false; end
                        end
                    end
                    if valid then
                        assign[def.key] = c;
                        local sc = set_score(assign, w, caps);
                        if sc > best + 1e-6 then
                            best = sc;
                            if cur then used[cur.idx] = nil; end
                            if c then used[c.idx] = true; end
                            cur, improved = c, true;
                        else
                            assign[def.key] = cur;
                        end
                    end
                end
            end
        end
        if not improved then break; end
    end
    -- The sets you stand / fight in never leave an armor slot bare: a slot nothing scores in gets the piece with the
    -- most DEF you can wear (a suit like Kupo Suit takes the legs off while running; the Idle legs must come back on).
    -- A slot you set to "Leave empty" stays empty.
    if actions.base_set(desc) then
        local covers, hidden = data.covers or {}, {};
        for _, c in pairs(assign) do
            for _, hs in ipairs(covers[c.item.name] or {}) do hidden[hs] = true; end   -- a slot a worn piece covers
        end
        for _, def in ipairs(slots) do
            local k = def.key;
            if assign[k] == nil and not hidden[k] and not locked[k] and k ~= 'range' and k ~= 'ammo' then
                local pick = nil;
                for _, c in ipairs(full[k]) do
                    local d0 = c.item.stats and c.item.stats.def or 0;
                    if not used[c.idx] and d0 > 0 and covers[c.item.name] == nil and not is_excluded(c.item.name) and not set_excluded(job_id, desc, c.item.name)
                            and slot_candidate_ok(def, c.item, desc) then
                        local pd = pick and (pick.item.stats.def or 0) or -1;
                        if pick == nil or d0 > pd or (d0 == pd and (c.item.level or 0) > (pick.item.level or 0)) then pick = c; end
                    end
                end
                if pick then
                    pick.defenseFallback = true
                    assign[k], used[pick.idx] = pick, true
                end
            end
        end
    end
    chooseWeapons(assign, cands, w, caps, dw, desc.locks)
    return assign, w, caps
end
-- data.time_stats: gear whose stats depend on the time of day (Serpentes Cuffs: Regen by day, Refresh at night). A set
-- marked with a time (desc.tod = 'day' / 'night': the Idle set and its night twin) is worked out with that time's stats
function actions.base_set(desc)
    local id = desc.id or '';
    if desc.kind == 'tp' or id:find('^Idle') or id:find('^TP') then return true; end
    return id == 'Resting' or id == 'PDT' or id == 'MDT' or id == 'Evasion' or id == 'Refresh';
end

actions.FOLD30 = { acc30 = { 'acc', 'racc', 'macc' }, str30 = { 'str' }, dex30 = { 'dex' }, vit30 = { 'vit' }, agi30 = { 'agi' },
    int30 = { 'int' }, mnd30 = { 'mnd' }, chr30 = { 'chr' }, move30 = { 'move' }, refresh30 = { 'refresh' }, regen30 = { 'regen' },
    reraise30 = { 'reraise' } };
function actions.fold30(w)
    local out = {};
    for k, v in pairs(w) do out[k] = v; end
    for k30, keys in pairs(actions.FOLD30) do
        local sum = 0;
        for _, k in ipairs(keys) do sum = sum + (tonumber(w[k]) or 0); end
        if sum ~= 0 then out[k30] = (tonumber(out[k30]) or 0) + sum; end
    end
    return out;
end
actions.CRAFTS = {
    { key = 'woodworking',  words = { 'woodworking', '%(ww only%)' }, names = { "^carpenter's", "^carver's", "^joiner's", '^jo%. ' } },
    { key = 'goldsmithing', words = { 'goldsmithing', '%(gs only%)' }, names = { "^goldsmith's", '^goldsm%. ', '^toreutic', '^tr%. ', '^shaded' } },
    { key = 'smithing',     words = { '%f[%a]smithing', '%(bs only%)' }, names = { '^blksmith', '^blacksmith', "^smithy's", "^smith's", "^smythe's", '^sm%. ' } },
    { key = 'clothcraft',   words = { 'clothcraft', '%(cc only%)' }, names = { "^weaver's", "^tailor's", "^plaiter's", '^pl%. ', '^magnifying' } },
    { key = 'leathercraft', words = { 'leathercraft', '%(lc only%)' }, names = { "^tanner's", "^beveler's", '^bv%. ' } },
    { key = 'bonecraft',    words = { 'bonecraft', '%(bc only%)' }, names = { '^bonewrk', "^boneworker's", '^bone%. ', "^bonecrafter's", "^ossifier's", '^os%. ', '^protective' } },
    { key = 'alchemy',      words = { 'alchemy', '%(al only%)' }, names = { "^alchemist's", '^alchemst', "^brewer's", '^br%. ' } },
    { key = 'cooking',      words = { 'cooking', '%(co only%)' }, names = { "^culinarian's", '^culin%. ', "^chef's" } },
    { key = 'fishing',      words = { 'fishing', 'fish stamina' }, names = { "^fisher", '^fsh%. ', "^angler's", '^waders', "^mariner's", '^tlahtlamah', '^kachina' } },


};
function actions.craft_of(name, desc)                                -- which craft a piece is for ('' = every craft, nil = none)
    local n, d = name:lower(), desc:lower();
    for _, c in ipairs(actions.CRAFTS) do
        for _, w in ipairs(c.words) do if d:find(w) then return c.key; end end
        for _, w in ipairs(c.names) do if n:find(w) then return c.key; end end
    end
    if d:find('synthesis') or d:find('synth%.') then return ''; end
    return nil;
end
function actions.craft_score(craft, name, desc)
    local d = desc:lower();
    if name == 'Chocobo Shirt' or name == 'Portafurnace' then return nil; end
    if d:find('cannot synthesize high') then return nil; end         -- (success rings that stop HQ: left to you)
    local of = actions.craft_of(name, desc);
    if of == nil or (of ~= '' and of ~= craft) or (of == '' and craft == 'fishing') then return nil; end
    local sc = 1;
    for v in d:gmatch('skill%s*%+(%d+)') do sc = sc + 100 * tonumber(v); end
    if d:find('high.quality') then sc = sc + 30; end
    if d:find('success') then sc = sc + 20; end
    if d:find('material loss') then sc = sc + 10; end
    if d:find('skill gain') or d:find('skill is gained') then sc = sc + 5; end
    if d:find('synergy') or d:find('stamina') or d:find('large prey') then sc = sc + 2; end
    return sc;
end
actions.AMMO_OFF_DEFAULT = { RNG = true, COR = true };
local function statLines(stats)
    local lines = {}
    for key, value in pairs(stats) do
        local label = S.LABELS[key] or key
        local percent = label:sub(-1) == '%'
        if percent then label = label:sub(1, -2) end
        if label:sub(-1) == '-' then
            label, value = label:sub(1, -2), -math.abs(value)
        elseif label:sub(-1) == '+' then
            label = label:sub(1, -2)
        end
        local number = value % 1 == 0 and ('%+d'):format(value) or ('%+.2f'):format(value)
        lines[#lines + 1] = label .. ' ' .. number .. (percent and '%' or '')
    end
    table.sort(lines)
    return lines
end

-- The resource describes a type of item. Extra belongs to the specific
-- equipped copy, so it must be decoded separately even for matching IDs.
local function itemDetails(worn, item)
    local description = (item.Description and item.Description[1] or ''):gsub('\r', '')
    local stats = {}
    if description == '' then
        stats = statLines(compute_base(worn.Id, item.Name[1] or '', description))
        if (item.Damage or 0) > 0 then
            table.insert(stats, 1, ('DMG: %d   Delay: %d'):format(item.Damage, item.Delay or 0))
        end
    end
    local augments, unknown = decode_augments(byte_reader(worn))
    local lines = statLines(augments)
    for _, id in ipairs(unknown) do
        lines[#lines + 1] = 'Unknown augment #' .. id
    end
    return description, stats, lines
end

local function slotChoices(character, slotId, locks)
    player = character
    scan()
    local slot = slotsById[slotId]
    local race = playerRace and playerRace() or 0
    local worn, unavailable, blocked = {}, {}, {}
    local copies = {}
    local function countItems(pool)
        for _, item in ipairs(pool) do copies[item.id] = (copies[item.id] or 0) + 1 end
    end
    countItems(owned)
    countItems(actions.craft_owned)
    for _, other in ipairs(SLOTS) do
        local current = equippedItem(SLOT_IDS[other.key])
        if current then
            local r = resource(current.Id)
            if r then
                worn[other.key] = { id = current.Id, name = r.Name[1], skill = r.Skill or 0, shield = r.ShieldSize or 0 }
                if other.key ~= slot.key then
                    unavailable[current.Id] = (unavailable[current.Id] or 0) + 1
                    if locks[other.key] then
                        for _, covered in ipairs(ui.covers[cover_key(r.Name[1])] or {}) do blocked[covered] = true end
                    end
                end
            end
        end
    end
    local function compatible(item)
        if blocked[slot.key] or (unavailable[item.id] or 0) >= copies[item.id] then return false end
        for _, covered in ipairs(ui.covers[cover_key(item.name)] or {}) do
            if locks[covered] then return false end
        end
        if slot.key == 'sub' then
            return worn.main and sub_ok({item = worn.main}, {item = item}, dw_active(main_job()))
        end
        if slot.key == 'main' and locks.sub and worn.sub then
            return sub_ok({item = item}, {item = worn.sub}, dw_active(main_job()))
        end
        if slot.key == 'ammo' and item.skill > 0 and item.skill ~= 27 then
            return worn.range and worn.range.skill == item.skill
        end
        if slot.key == 'range' and locks.ammo and worn.ammo and worn.ammo.skill > 0 then
            return item.skill == worn.ammo.skill
        end
        return true
    end
    local choices, seen = {}, {}
    local function add(pool)
        for _, item in ipairs(pool) do
            if not seen[item.id] and bit.band(item.slots, slot.mask) ~= 0
                and can_wear(item, main_job(), job_level(), race) and compatible(item) then
                seen[item.id] = true
                choices[#choices + 1] = {
                    slot = slot.key, slotId = slotId, label = slot.label, id = item.id,
                    name = item.name, desc = item.desc, level = item.level,
                    current = worn[slot.key] and worn[slot.key].id == item.id,
                }
            end
        end
    end
    add(owned)
    add(actions.craft_owned)
    table.sort(choices, function(a, b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    return choices
end

local scoreLabels = {
    weaponDamage = 'Weapon damage', weaponDps = 'Weapon DPS',
    rangedDamage = 'Ranged damage', rangedDps = 'Ranged DPS', craft = 'Crafting',
}

-- Compare the finished outfit with and without this piece. This accounts
-- for shared caps and armor set bonuses without rescanning on hover.
local function explainSelection(selected, slot, weights, caps, totals)
    local piece = selected[slot]
    selected[slot] = nil
    local without = set_totals(selected, weights)
    selected[slot] = piece
    local details = {score = piece.bonus or 0, priority = piece.priority,
        bonus = piece.bonus, fallback = piece.defenseFallback, contributions = {}, caps = {}}
    for key, value in pairs(totals) do
        local before = without[key] or 0
        local contribution = (capped(key, value, caps) - capped(key, before, caps)) * weights[key]
        details.score = details.score + contribution
        local label = S.LABELS[key] or scoreLabels[key] or key
        if contribution ~= 0 then
            details.contributions[#details.contributions + 1] = ('%s %+.1f'):format(label, contribution)
        end
        if caps[key] and value ~= before and capped(key, value, caps) == caps[key] then
            details.caps[#details.caps + 1] = ('%s cap %g (set %g)'):format(label, caps[key], value)
        end
    end
    table.sort(details.contributions)
    table.sort(details.caps)
    return details
end

local function selectGear(character, id, craft, locks, trustCurated)
    player = character
    scan()
    local job = JOBS[main_job()]
    local def = craft and {} or assert(data.sets[id], id)
    local desc = {
        id = id, abbr = job, kind = def.kind, caps = def.caps,
        base_weights = (def.weights_by_job or {})[job] or def.weights or {},
        range = def.ranged and 'weapon' or def.range, no_ammo = def.ranged or def.no_ammo,
        crafting = craft ~= nil, craft = craft,
        locks = locks or {},
        trust_curated = not craft and trustCurated ~= false,
        mp_sub = not in_list(data.no_mp_jobs, JOBS[sub_job()]) and sub_job() > 0,
    }
    local selected, weights, caps = actions.opt0(main_job(), desc)
    local totals = set_totals(selected, weights)
    local result = {}
    for _, slot in ipairs(SLOTS) do
        local piece = selected[slot.key]
        if piece and not desc.locks[slot.key] then
            result[#result + 1] = {
                slot = slot.key, slotId = SLOT_IDS[slot.key], label = slot.label,
                name = piece.item.name, id = piece.item.id, extra = piece.item.extra,
                explanation = explainSelection(selected, slot.key, weights, caps, totals),
            }
        end
    end
    return result, selected.main and selected.main.item.id
end

return function(directory, adapter)
    path, inventory, resource = directory, adapter.inventory, adapter.item
    ammoSkill = adapter.ammoSkill
    equippedItem = adapter.equippedItem
    playerRace = adapter.race
    load_data()
    return { jobs = JOBS, crafts = actions.CRAFTS, slots = SLOTS, selectGear = selectGear,
        slotChoices = slotChoices, slotsById = slotsById, itemDetails = itemDetails }
end
