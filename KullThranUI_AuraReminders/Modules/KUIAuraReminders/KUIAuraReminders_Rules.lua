-- Aura Reminders, rules shared by both clients: where and when a reminder may appear, how long a buff still has to
-- last, who in the group counts, which hand an imbue belongs to, and the small extras of an icon (badge, tooltip,
-- sound, cursor). The catalogues and the collectors stay in KUIAuraReminders.lua. One text for both clients; the
-- client comes only through Setup.
-- Values read from the client may be secret: they are tested with `open` before any comparison or sum.

local _, ns = ...

local type, ipairs, pairs, pcall = type, ipairs, pairs, pcall
local floor, max, min = math.floor, math.max, math.min

local Rules = {}
ns.AuraRemindersRules = Rules

local ctx, retail
local readByID

local function open(value)
    return not (issecretvalue and issecretvalue(value))
end

-- A yes/no answer of the client that may be secret or missing; `unknown` is returned then.
local function answer(fn, unknown, ...)
    if type(fn) ~= "function" then return unknown end
    local value = fn(...)
    if not open(value) then return unknown end
    return value and true or false
end

-- Place -------------------------------------------------------------------------------------------------------------

local PLACE_OF_TYPE = { raid = "raid", party = "dungeon", scenario = "scenario" }
local MYTHIC_DUNGEON = { [8] = true, [23] = true }
local place, keystoneDungeon
local foughtHere = false       -- a fight took place since the last loading screen

function Rules.SetPlace(instanceType, difficultyID)
    place = PLACE_OF_TYPE[instanceType]
    keystoneDungeon = retail and place == "dungeon" and MYTHIC_DUNGEON[difficultyID] == true
    if keystoneDungeon then place = "mythic" end
end

-- Outside instances the sections keep their own switches, so only the instance kinds are asked here.
function Rules.PlaceAllowed(settings)
    local where = settings and settings.where
    return place == nil or type(where) ~= "table" or where[place] ~= false
end

function Rules.NoteCombat() foughtHere = true end
function Rules.NoteWorld() foughtHere = false end

-- Dead, a ghost, on a flight path or (optional) in a rest area: nothing can be done about a missing buff.
function Rules.PlayerAway(display)
    if answer(UnitIsDeadOrGhost, false, "player") then return true end
    if answer(UnitOnTaxi, false, "player") then return true end
    return (display and display.hideResting and answer(IsResting, false)) or false
end

-- Time left ---------------------------------------------------------------------------------------------------------

-- With a minimum time set, a buff that ends sooner counts as missing. The soonest moment at which a buff will cross
-- the minimum is kept for one single timer.
local nextCross

function Rules.BeginPass() nextCross = nil end
function Rules.NextCross() return nextCross end

function Rules.Threshold(settings)
    local minutes = tonumber(settings.minRemaining) or 0
    if keystoneDungeon and not foughtHere then
        minutes = max(minutes, tonumber(settings.minRemainingKey) or 0)
    end
    return minutes * 60
end

local function lasts(ends, threshold)
    if threshold <= 0 or not open(ends) or type(ends) ~= "number" or ends <= 0 then return true end
    local crossing = ends - threshold
    if crossing <= GetTime() then return false end
    if not nextCross or crossing < nextCross then nextCross = crossing end
    return true
end

function Rules.AuraLasts(aura, threshold)
    if threshold <= 0 or not open(aura) or type(aura) ~= "table" then return true end
    return lasts(aura.expirationTime, threshold)
end

-- remaining is in milliseconds, as the weapon enchant reads give it.
function Rules.EnchantLasts(remaining, threshold)
    if threshold <= 0 or not open(remaining) or type(remaining) ~= "number" or remaining <= 0 then return true end
    return lasts(GetTime() + remaining / 1000, threshold)
end

-- A buff that cannot be read is taken as up.
function Rules.BuffLasts(spellIDs, threshold)
    if threshold <= 0 then return ns.AuraRemindersAuraRead.PlayerHasAuraByID(spellIDs) end
    local unknown = false
    for i = 1, #spellIDs do
        local aura, readable = readByID("player", spellIDs[i])
        if not readable then
            unknown = true
        elseif aura ~= nil and Rules.AuraLasts(aura, threshold) then
            return true
        end
    end
    return unknown
end

-- Group -------------------------------------------------------------------------------------------------------------

-- Who gets nothing from a buff. Only what class and role settle is listed; anyone in doubt counts.
local NO_USE = {
    retail = {
        intellect = { WARRIOR = "ANY", ROGUE = "ANY", HUNTER = "ANY", DEATHKNIGHT = "ANY",
            PALADIN = "TANK DAMAGER", MONK = "TANK DAMAGER", DRUID = "TANK", DEMONHUNTER = "TANK" },
        attack = { MAGE = "ANY", WARLOCK = "ANY", PRIEST = "ANY", EVOKER = "ANY",
            DRUID = "HEALER", SHAMAN = "HEALER", PALADIN = "HEALER", MONK = "HEALER" },
    },
    forever = {
        intellect = { WARRIOR = "ANY", ROGUE = "ANY" },
        spirit    = { WARRIOR = "ANY", ROGUE = "ANY" },
        attack    = { MAGE = "ANY", WARLOCK = "ANY", PRIEST = "ANY" },
    },
}

function Rules.Benefits(kind, unit)
    local table_ = kind and NO_USE[retail and "retail" or "forever"][kind]
    if not table_ then return true end
    local _, class = UnitClass(unit)
    if not open(class) or class == nil then return true end
    local roles = table_[class]
    if not roles then return true end
    if roles == "ANY" then return false end
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    if not open(role) or not role or role == "NONE" then return true end
    return roles:find(role, 1, true) == nil
end

-- Calls visit(unit) for every other living, connected player nearby. Stops when visit returns true.
local function eachAlly(visit)
    local prefix, count
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    elseif IsInGroup() then
        prefix, count = "party", GetNumSubgroupMembers()
    else
        return
    end
    for i = 1, count do
        local unit = prefix .. i
        if UnitExists(unit) and not answer(UnitIsUnit, false, unit, "player") and answer(UnitIsConnected, true, unit)
            and not answer(UnitIsDeadOrGhost, false, unit) and answer(UnitIsPlayer, true, unit)
            and answer(UnitIsVisible, true, unit) and visit(unit, i) then
            return
        end
    end
end

-- true, false, or nil when a read could not answer.
local function memberHas(unit, spellIDs)
    local unknown = false
    for i = 1, #spellIDs do
        local aura, readable = readByID(unit, spellIDs[i])
        if not readable then
            unknown = true
        elseif aura ~= nil then
            return true
        end
    end
    if unknown then return nil end
    return false
end

local function subgroupOf(index)
    local info = GetRaidRosterInfo
    if type(info) ~= "function" then return nil end
    local _, _, subgroup = info(index)
    return subgroup
end

local function ownSubgroup()
    if not IsInRaid() then return nil end
    for i = 1, GetNumGroupMembers() do
        if answer(UnitIsUnit, false, "raid" .. i, "player") then return subgroupOf(i) end
    end
end

-- How many of those who count have the buff: have, total, first unit without it, how many lack it. A member whose
-- auras cannot be read is left out of both numbers.
function Rules.Coverage(buff, onlyBeneficiaries)
    local have, total, lacking, first = 0, 1, 0, nil
    if ns.AuraRemindersAuraRead.PlayerHasAuraByID(buff.buffIDs) then
        have = 1
    else
        first, lacking = "player", 1
    end
    local subgroup = buff.partyOnly and ownSubgroup()
    eachAlly(function(unit, index)
        if subgroup and subgroupOf(index) ~= subgroup then return end
        if onlyBeneficiaries and not Rules.Benefits(buff.benefit, unit) then return end
        if buff.minTargetLevel then
            local level = UnitLevel(unit)
            if open(level) and type(level) == "number" and level > 0 and level < buff.minTargetLevel then return end
        end
        local has = memberHas(unit, buff.buffIDs)
        if has == nil then return end
        total = total + 1
        if has then
            have = have + 1
        else
            lacking = lacking + 1
            first = first or unit
        end
    end)
    return have, total, first, lacking
end

-- The group member an ally buff goes to when its icon is clicked: the current target if it is one, else the first
-- one of the preferred role, else anyone nearby. nil when nobody can take it.
function Rules.PickAlly(role)
    local targeted, preferred, anyone
    eachAlly(function(unit)
        if answer(UnitIsUnit, false, unit, "target") then
            targeted = unit
            return true
        end
        anyone = anyone or unit
        if role and not preferred then
            local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
            if open(assigned) and assigned == role then preferred = unit end
        end
    end)
    return targeted or preferred or anyone
end

-- Weapon imbues -----------------------------------------------------------------------------------------------------

-- A spell row may say which hand it is for: hand = "shield", mainFor / offFor = spec IDs that want it there.
local function wantedBy(specs, specID)
    if not specs then return false end
    for _, id in ipairs(specs) do
        if id == specID then return true end
    end
    return false
end

local function fitsHand(spell, handKind)
    return (spell.hand == "shield") == (handKind == "shield")
end

local function hasEnchantID(spell, enchantID)
    for _, id in ipairs(spell.wepEnchID or {}) do
        if id == enchantID then return true end
    end
    return false
end

-- The imbue already on a hand, or true when something is there that cannot be told apart from one.
local function imbueOn(spells, handKind, on, enchantID)
    if not on then return nil end
    if not open(enchantID) or enchantID == nil then return true end
    if ctx.KnownEnchants and ctx.KnownEnchants[enchantID] == nil then return true end
    for _, spell in ipairs(spells) do
        if fitsHand(spell, handKind) and hasEnchantID(spell, enchantID) then return spell end
    end
    -- An ID the list does not know: the imbue's own aura decides, where the client gives it one.
    for _, spell in ipairs(spells) do
        if fitsHand(spell, handKind) and spell.auraTells and ns.AuraRemindersAuraRead.PlayerHasAuraByID(spell.buffIDs) then
            return spell
        end
    end
    return nil
end

local function chooseImbue(spells, handKind, isMain, enabled, specID, lastKey, taken)
    local last, any
    for _, spell in ipairs(spells) do
        if spell ~= taken and fitsHand(spell, handKind) and enabled[spell.key] and ctx.Known(spell.castSpell) then
            if wantedBy(isMain and spell.mainFor or not isMain and spell.offFor or nil, specID) then return spell end
            if spell.key == lastKey then last = spell end
            any = any or spell
        end
    end
    return last or any
end

-- Kinds of the two hands: "weapon", "shield" (off hand only) or nil.
function Rules.Hands()
    local mainHand = ctx.WeaponCategory(16) and "weapon" or nil
    local offHand = ctx.WeaponCategory(17) and "weapon" or (ctx.HasShield() and "shield") or nil
    return mainHand, offHand
end

-- One spell per hand that lacks its imbue, main hand first. lastKey is the imbue the character cast last.
function Rules.MissingImbues(spells, enabled, specID, lastKey, threshold)
    local mainOn, mainTime, _, mainID, offOn, offTime, _, offID = ctx.WeaponEnchants()
    local mainHand, offHand = Rules.Hands()
    local onMain = mainHand and imbueOn(spells, mainHand, mainOn, mainID)
    local onOff = offHand and imbueOn(spells, offHand, offOn, offID)
    local missing = {}
    if mainHand and not (onMain and Rules.EnchantLasts(mainTime, threshold)) then
        local spell = (type(onMain) == "table" and enabled[onMain.key] and onMain)
            or chooseImbue(spells, mainHand, true, enabled, specID, lastKey, onOff)
        if spell then missing[#missing + 1] = spell end
    end
    if offHand and not (onOff and Rules.EnchantLasts(offTime, threshold)) then
        local spell = (type(onOff) == "table" and enabled[onOff.key] and onOff)
            or chooseImbue(spells, offHand, false, enabled, specID, nil, onMain or missing[1])
        if spell and spell ~= missing[1] then missing[#missing + 1] = spell end
    end
    return missing
end

-- Whether the character puts its own imbues on this hand, so no oil or stone is offered for it.
function Rules.UsesOwnImbue(spells, enabled, handKind)
    for _, spell in ipairs(spells) do
        if fitsHand(spell, handKind) and enabled[spell.key] and ctx.Known(spell.castSpell) then return true end
    end
    return false
end

-- Talent reminders --------------------------------------------------------------------------------------------------

-- Spells of the character's own talent tree; nil when the client cannot list them.
local ownTalents
local function buildOwnTalents()
    if not (retail and C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits) then return nil end
    local ok, found = pcall(function()
        local configID = C_ClassTalents.GetActiveConfigID()
        local config = configID and C_Traits.GetConfigInfo(configID)
        if not (config and config.treeIDs) then return nil end
        local set, any = {}, false
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                for _, entryID in ipairs(node and node.entryIDs or {}) do
                    local entry = C_Traits.GetEntryInfo(configID, entryID)
                    local definition = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                    if definition and definition.spellID then
                        set[definition.spellID], any = true, true
                    end
                end
            end
        end
        return any and set or nil
    end)
    return ok and found or nil
end

function Rules.ForgetTalents() ownTalents = nil end

-- Reminders saved with a class (and spec) belong to it. Older ones have neither: they count when the talent is in
-- this character's tree, or when the tree cannot be read.
function Rules.TalentForMe(reminder, class, specID)
    if reminder.class then
        return reminder.class == class and (reminder.specID == nil or reminder.specID == specID)
    end
    if ownTalents == nil then ownTalents = buildOwnTalents() or false end
    return ownTalents == false or ownTalents[reminder.spellID] == true
end

-- Icon extras -------------------------------------------------------------------------------------------------------

-- Corner text (item count, or how many of the group have the buff) and quality mark.
function Rules.DressBadge(frame)
    local badge = frame:CreateFontString(nil, "OVERLAY")
    badge:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 1)
    ctx.SetCaptionFont(badge, ctx.FontPath(), 12)
    badge:SetTextColor(1, 1, 1, 1)
    frame._badge = badge
    local quality = frame:CreateTexture(nil, "OVERLAY")
    quality:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 4)
    quality:SetSize(18, 18)
    quality:Hide()
    frame._quality = quality
end

local function qualityAtlas(itemID)
    local api = C_TradeSkillUI
    if not (retail and itemID and api) then return nil end
    local info = api.GetItemReagentQualityInfo and api.GetItemReagentQualityInfo(itemID)
    local atlas = type(info) == "table" and (info.iconInventory or info.iconSmall) or nil
    if not atlas then
        local tier = api.GetItemReagentQualityByItemInfo and api.GetItemReagentQualityByItemInfo(itemID)
        atlas = tier and ("Professions-Icon-Quality-Tier" .. tier .. "-Inv") or nil
    end
    if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then return atlas end
    return nil
end

function Rules.PaintBadge(frame, text, itemID, grey, size)
    local badge = frame._badge
    if not badge then return end
    badge:SetText(text or "")
    if text and size then ctx.SetCaptionFont(badge, ctx.FontPath(), max(9, floor(size * 0.32))) end
    local atlas = text and qualityAtlas(itemID)
    if atlas then
        frame._quality:SetAtlas(atlas)
        frame._quality:SetSize(max(12, floor((size or 40) * 0.45)), max(12, floor((size or 40) * 0.45)))
        frame._quality:Show()
    else
        frame._quality:Hide()
    end
    frame._icon:SetDesaturated(grey and true or false)
end

function Rules.AttachTooltip(button)
    button:HookScript("OnEnter", function(self)
        local db = ctx.GetDB()
        if db and db.profile.display.showTooltips == false then return end
        if not (self._tooltipSpell or self._tooltipItem) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        if self._tooltipItem then
            GameTooltip:SetItemByID(self._tooltipItem)
        else
            GameTooltip:SetSpellByID(self._tooltipSpell)
        end
        if self._tooltipNote then GameTooltip:AddLine(self._tooltipNote, 1, 0.82, 0) end
        if self._dismissKey then
            GameTooltip:AddLine(ctx.LText("Middle click: hide until the next loading screen"), 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
end

-- Keeps a frame next to the pointer. The script only runs while the frame is shown, and the frame is shown only
-- while it has icons.
function Rules.FollowCursor(frame)
    local lastX, lastY
    local function follow(self)
        local x, y = GetCursorPosition()
        if x == lastX and y == lastY then return end
        lastX, lastY = x, y
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale + 44)
    end
    frame:SetScript("OnShow", function(self)
        lastX = nil
        follow(self)
    end)
    frame:SetScript("OnUpdate", follow)
end

-- Sound when a reminder that was not there appears. Quiet for the first seconds after a loading screen: everything
-- is new then.
local heard, soundReady = {}, false

function Rules.HoldSound()
    soundReady = false
    C_Timer.After(4, function() soundReady = true end)
end

-- partial: the combat row, which leaves some reminders out; they are not new when they come back.
function Rules.NoteShown(keys, partial)
    local fresh = false
    for key in pairs(keys) do
        if not heard[key] then fresh = true break end
    end
    if partial then
        for key in pairs(keys) do heard[key] = true end
    else
        heard = keys
    end
    if not (fresh and soundReady) then return end
    local db = ctx.GetDB()
    local name = db and db.profile.display.sound
    if type(name) ~= "string" or name == "" then return end
    local media = LibStub and LibStub("LibSharedMedia-3.0", true)
    local file = media and media:Fetch("sound", name, true)
    if file then PlaySoundFile(file, "Master") end
end

-- Layout ------------------------------------------------------------------------------------------------------------

-- Offset of the first icon and step between icons for a growth direction.
function Rules.RowSteps(growth, count, pitch)
    if growth == "RIGHT" then return 0, pitch end
    if growth == "LEFT" then return 0, -pitch end
    return -(count - 1) * pitch / 2, pitch
end

-- How far the middle of a row of this width is from the anchor.
function Rules.RowShift(growth, width, size)
    if growth == "RIGHT" then return (width - size) / 2 end
    if growth == "LEFT" then return -(width - size) / 2 end
    return 0
end

-- Setup -------------------------------------------------------------------------------------------------------------

function Rules.Setup(context)
    ctx = context
    retail = context.client == "retail"
    readByID = ns.AuraRemindersAuraRead.GetHelpfulAuraBySpellID
end
