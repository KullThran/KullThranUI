local _, ns = ...
local AK = _G.KTAuraKit
if not AK then return end

ns.NPC_OwnsAuras = true

local function Profile()
    return _G.KullThranUINameplatesDB or {}
end

local function Flow(token)
    local fd = AnchorUtil and AnchorUtil.FlowDirection
    if not fd then return nil end
    if token == "LEFT" then return fd.Left end
    if token == "UP" then return fd.Up end
    if token == "DOWN" then return fd.Down end
    return fd.Right
end

local function IsAuraTargetAllowed(unit)
    if not unit then return false end
    local function Known(ok, value)
        return ok and not (issecretvalue and issecretvalue(value))
    end
    local okAttack, canAttack = pcall(UnitCanAttack, "player", unit)
    -- A secret answer is left to the plate: it only exists for hostile plates.
    if not okAttack or (Known(okAttack, canAttack) and canAttack ~= true) then return false end
    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if Known(okPlayer, isPlayer) and isPlayer then return true end
    local okReaction, reaction = pcall(UnitReaction, unit, "player")
    if Known(okReaction, reaction) and type(reaction) == "number" and reaction >= 5 then
        return false
    end
    return true
end

local function ClearAuraBundle(bundle)
    if not bundle then return end
    for _, container in pairs(bundle) do
        container:SetUnit("none")
        container:Hide()
    end
end

local DURATION_ANCHORS = {
    center = { point = 'CENTER', x = 0, y = 0 },
    topleft = { point = 'TOPLEFT', x = -3, y = 4 },
    topright = { point = 'TOPRIGHT', x = 3, y = 4 },
}

local function GetDurationPosition(kind, profile)
    local key = kind == 'debuffs' and 'debuffTimerPosition'
        or kind == 'buffs' and 'buffTimerPosition' or 'ccTimerPosition'
    local position = profile[key] or profile.auraTextPosition or 'topleft'
    local anchor = DURATION_ANCHORS[position] or DURATION_ANCHORS.topleft
    return position, anchor
end

---------------------------------------------------------------------------------------
-- Glows. The client decides when each one shows (AuraKit's SyncGlow): the state of an enemy aura is
-- secret for Lua, so KUI only says which art to use and with which colour.
---------------------------------------------------------------------------------------

-- Forever's spells have no pandemic window: refreshing one restarts it and never carries time over, so
-- the client would never light this glow there.
ns.HasPandemicWindow = not (_G.KullThranUI and _G.KullThranUI.IS_FOREVER)

local function GlowEntry(index)
    local styles = ns.PANDEMIC_GLOW_STYLES
    return styles[index] or styles[1], styles[index] and index or 1
end

local function GlowLook(size, r, g, b)
    return { size = size, r = r, g = g, b = b, lines = ns.GetPandemicGlowLines(),
        thickness = ns.GetPandemicGlowThickness(), speed = ns.GetPandemicGlowSpeed() }
end

local function GlowStamp(mode, index, look, ...)
    local parts = { mode, index, look.size, look.lines, look.thickness, look.speed, ... }
    for i = 1, #parts do parts[i] = tostring(parts[i]) end
    return table.concat(parts, ",")
end

local function PandemicGlow(size)
    if not ns.HasPandemicWindow or not ns.GetPandemicGlow() then return nil end
    local entry, index = GlowEntry(ns.GetPandemicGlowStyle())
    local r, g, b = ns.GetPandemicGlowColor()
    local look = GlowLook(size, r, g, b)
    return { mode = "pandemic", entry = entry, look = look, stamp = GlowStamp("pandemic", index, look, r, g, b) }
end

-- Spell dispel types: 1 Magic, 2 Curse, 3 Disease, 4 Poison, 9 Enrage.
local function DispelCurve(magic, enrage)
    local util, kinds = C_CurveUtil, Enum and Enum.LuaCurveType
    if not (util and util.CreateColorCurve and kinds) then return nil end
    local curve = util.CreateColorCurve()
    curve:SetType(kinds.Step)
    local clear = CreateColor(0, 0, 0, 0)
    curve:AddPoint(0, clear)
    curve:AddPoint(1, magic and CreateColor(magic[1], magic[2], magic[3], 1) or clear)
    curve:AddPoint(2, clear)
    curve:AddPoint(9, enrage and CreateColor(enrage[1], enrage[2], enrage[3], 1) or clear)
    curve:AddPoint(10, clear)
    return curve
end

local function DispelGlow(size)
    if not ns.GetDispelGlow() then return nil end
    local magic, enrage = ns.GetDispelGlowColors()
    if not magic and not enrage then return nil end
    local entry, index = GlowEntry(ns.GetDispelGlowStyle())
    local look = GlowLook(size)
    local stamp = GlowStamp("dispel", index, look, magic and table.concat(magic, "/") or "-",
        enrage and table.concat(enrage, "/") or "-")
    return { mode = "dispel", entry = entry, look = look, stamp = stamp, magic = magic, enrage = enrage }
end

local function BuildStyle(kind)
    local p = Profile()
    local size = kind == "debuffs" and ns.GetDebuffIconSize()
        or kind == "buffs" and ns.GetBuffIconSize() or ns.GetCCIconSize()
    local durationPosition, durationAnchor = GetDurationPosition(kind, p)
    return {
        width = size, height = size,
        texCoord = { 0.08, 0.92, 0.08, 0.92 },
        border = { 0, 0, 0, 1, size = 1 },
        cooldownReverse = true,
        noTooltips = true,
        noDispelRing = true,
        glow = kind == "debuffs" and PandemicGlow(size) or kind == "buffs" and DispelGlow(size) or nil,
        durationFontSize = p.auraDurationTextSize or 15,
        durationColor = p.auraDurationTextColor or { r = 1, g = 1, b = 1 },
        durationPoint = durationAnchor.point,
        durationRelPoint = durationAnchor.point,
        durationX = durationAnchor.x + (tonumber(p.auraDurationXOffset) or 0),
        durationY = durationAnchor.y + (tonumber(p.auraDurationYOffset) or 0),
        hideDurationText = durationPosition == 'none',
        stackFontSize = p.auraStackTextSize or 11,
        stackColor = p.auraStackTextColor or { r = 1, g = 1, b = 1 },
        -- Keep application counts inside the icon. AuraKit's generic default
        -- places them two pixels below it, which overlaps a top-slot health bar.
        stackPoint = 'BOTTOMRIGHT',
        stackX = 1 + (tonumber(p.auraStackXOffset) or 0),
        stackY = 1 + (tonumber(p.auraStackYOffset) or 0),
    }
end

local KINDS = { "debuffs", "buffs", "cc" }
local anyContainer = false
local styleStamp = {}

local function StyleStamp(style)
    local duration, stack = style.durationColor, style.stackColor
    local parts = {
        style.width, style.durationFontSize, duration.r or duration[1], duration.g or duration[2], duration.b or duration[3],
        style.durationPoint, style.durationX, style.durationY, style.hideDurationText,
        style.stackFontSize, stack.r or stack[1], stack.g or stack[2], stack.b or stack[3], style.stackX, style.stackY,
        _G.KT and _G.KT.FONT_PATH or false, style.glow and style.glow.stamp or false,
    }
    for i = 1, 17 do parts[i] = tostring(parts[i]) end
    return table.concat(parts, "|")
end

-- A style is shared by the icons of every plate, so restyling it walks all of
-- them. This runs each time a plate appears: only a real change restyles.
local function RefreshStyles()
    for _, kind in ipairs(KINDS) do
        local style = BuildStyle(kind)
        local stamp = StyleStamp(style)
        if styleStamp[kind] ~= stamp then
            styleStamp[kind] = stamp
            local glow = style.glow
            if glow and glow.mode == "dispel" then
                glow.curve = DispelCurve(glow.magic, glow.enrage)
                if not glow.curve then style.glow = nil end
            end
            AK.styles["ktnp:" .. kind] = style
            -- The first icons are created with this style already: there is nothing to go over yet.
            if anyContainer then AK.RestyleSoon("ktnp:" .. kind) end
        end
    end
end
-- Before the first container there is nothing to restyle, and the profile may not be loaded yet.
function ns.NPC_RefreshStyles()
    if anyContainer then RefreshStyles() end
end

local function MakeContainer(plate, kind, filter, maxCount, candidateFilters)
    local size = kind == "debuffs" and ns.GetDebuffIconSize()
        or kind == "buffs" and ns.GetBuffIconSize() or ns.GetCCIconSize()
    return AK.CreateContainer(plate, "none", {
        point = { "CENTER", plate, "CENTER" },
        groups = {{
            key = "np", filter = filter, maxFrameCount = maxCount,
            candidateFilters = candidateFilters,
            style = "ktnp:" .. kind,
            layout = { elementWidth = size, elementHeight = size,
                elementSpacing = ns.GetAuraSpacing(), lineSpacing = ns.GetAuraSpacing() },
        }},
    })
end

-- One container per aura kind, made the first time its slot is in use: each brings ten icons.
local MAKE = {
    debuffs = function(plate, p)
        return MakeContainer(plate, "debuffs",
            { "HARMFUL", "PLAYER", "INCLUDE_NAME_PLATE_ONLY", "!CROWD_CONTROL" }, 4,
            p.showAllDebuffs and {} or { nameplateShowPersonal = true })
    end,
    buffs = function(plate, p)
        return MakeContainer(plate, "buffs",
            { "HELPFUL", "INCLUDE_NAME_PLATE_ONLY" }, 4,
            p.showAllEnemyBuffs and {} or { isStealable = true })
    end,
    cc = function(plate)
        return MakeContainer(plate, "cc", { "HARMFUL", "CROWD_CONTROL" }, 2)
    end,
}

local function Ensure(plate)
    local bundle = plate.ktAuraContainers
    if not bundle then
        bundle = {}
        plate.ktAuraContainers = bundle
    end
    local slots, missing = { ns.GetAuraSlots() }, false
    for i, kind in ipairs(KINDS) do
        if not bundle[kind] and slots[i] ~= "none" then missing = true end
    end
    if missing then
        RefreshStyles()
        anyContainer = true
        local p = Profile()
        for i, kind in ipairs(KINDS) do
            if not bundle[kind] and slots[i] ~= "none" then
                bundle[kind] = MAKE[kind](plate, p)
            end
        end
    end
    return bundle
end

-- The icons of a plate that nobody uses yet, left as NPC_Unbind leaves them.
function ns.NPC_Prepare(plate)
    Ensure(plate)
    ns.NPC_Unbind(plate)
end

local function Anchor(container, kind, plate, slot)
    if not container then return end
    if not slot or slot == "none" then
        container._ktAnchor = nil
        container:ClearAllPoints()
        container:Hide()
        return
    end
    local p = Profile()
    local x, y = 0, 0
    if ns._AuraLayout and ns._AuraLayout.ResolveOffsets then
        x, y = ns._AuraLayout.ResolveOffsets(kind == "debuffs" and "debuffSlot"
            or kind == "buffs" and "buffSlot" or "ccSlot")
    end
    -- Los slots superiores se anclan por Y encima de la barra de vida, pero el
    -- nombre/top-text ocupa esa misma franja. El path legado de iconos despeja
    -- el texto superior con GetTopTextVerticalLift; los contenedores deben
    -- replicarlo o los iconos caen encima del nombre.
    local lift = 0
    if kind == "debuffs" and (slot == "top" or slot == "topleft" or slot == "topright")
        and ns.GetTopTextVerticalLift and ns.GetTextSlot then
        lift = ns.GetTopTextVerticalLift(plate, ns.GetTextSlot("textSlotTop"))
    end
    local size = kind == "debuffs" and ns.GetDebuffIconSize()
        or kind == "buffs" and ns.GetBuffIconSize() or ns.GetCCIconSize()
    local side = (slot == "left" or slot == "right") and ns.SideAuraXOffsetFor(plate, slot) or 0
    -- The level, the badge and the name ask for this several times per plate:
    -- the engine lays the group out again only when something moved.
    local stamp = slot .. "|" .. x .. "|" .. y .. "|" .. (lift + ns.GetDebuffYOffset()) .. "|" .. side
        .. "|" .. size .. "|" .. ns.GetAuraSpacing()
    if container._ktAnchor == stamp then
        container:Show()
        return
    end
    container._ktAnchor = stamp
    container:ClearAllPoints()
    local anchorPoint, gh, gv = "BOTTOMLEFT", "RIGHT", "UP"
    if slot == "top" then
        container:SetPoint("BOTTOM", plate.health, "TOP", x, ns.GetDebuffYOffset() + lift + y)
        anchorPoint, gv = "TOPLEFT", "DOWN"
    elseif slot == "left" then
        container:SetPoint("BOTTOMRIGHT", plate.health, "BOTTOMLEFT", -side + x, y)
        anchorPoint, gh = "BOTTOMRIGHT", "LEFT"
    elseif slot == "right" then
        container:SetPoint("BOTTOMLEFT", plate.health, "BOTTOMRIGHT", side + x, y)
    elseif slot == "topleft" then
        container:SetPoint("BOTTOMLEFT", plate.health, "TOPLEFT", x, ns.GetDebuffYOffset() + lift + y)
    elseif slot == "topright" then
        container:SetPoint("BOTTOMRIGHT", plate.health, "TOPRIGHT", x, ns.GetDebuffYOffset() + lift + y)
        anchorPoint, gh = "BOTTOMRIGHT", "LEFT"
    else
        container._ktAnchor = nil
        container:Hide()
        return
    end
    AK.SetContainerAnchor(container, anchorPoint)
    local h, v = Flow(gh), Flow(gv)
    if h and v then AK.SetContainerGrowth(container, h, v) end
    container:SetAuraGroupLayout("np", {
        elementWidth = size, elementHeight = size,
        elementSpacing = ns.GetAuraSpacing(), lineSpacing = ns.GetAuraSpacing(),
    })
    container:Show()
end

function ns.NPC_ApplyVisualSettings(plate)
    if not plate.ktAuraContainers then return end
    if not IsAuraTargetAllowed(plate.unit) then
        ClearAuraBundle(plate.ktAuraContainers)
        plate._ktAuraContainerUnit = nil
        return
    end
    local p = Profile()
    local b = Ensure(plate) -- a slot just switched on needs its container
    local allDebuffs, allBuffs = p.showAllDebuffs and true or false, p.showAllEnemyBuffs and true or false
    if plate._ktAllDebuffs ~= allDebuffs or plate._ktAllBuffs ~= allBuffs then
        plate._ktAllDebuffs, plate._ktAllBuffs = allDebuffs, allBuffs
        if b.debuffs then
            b.debuffs:SetAuraGroupCandidateFilters("np", allDebuffs and {} or { nameplateShowPersonal = true })
        end
        if b.buffs then
            b.buffs:SetAuraGroupCandidateFilters("np", allBuffs and {} or { isStealable = true })
        end
    end
    RefreshStyles()
    local ds, bs, cs = ns.GetAuraSlots()
    -- A slot switched on or off in the options takes or drops the unit right away.
    local unit = plate._ktAuraContainerUnit
    if unit then
        local rows = { { b.debuffs, ds }, { b.buffs, bs }, { b.cc, cs } }
        for i = 1, #rows do
            local c, slot = rows[i][1], rows[i][2]
            local want = slot == "none" and "none" or unit
            if c and c._ktBoundUnit ~= want then
                c:SetUnit(want)
                c._ktBoundUnit = want
                if want ~= "none" then c:UpdateAllAuras() end
            end
        end
    end
    Anchor(b.debuffs, "debuffs", plate, ds)
    Anchor(b.buffs, "buffs", plate, bs)
    Anchor(b.cc, "cc", plate, cs)
end

-- Re-anchors only the side containers of a bound plate (level badge or quest icon changed).
function ns.NPC_AnchorSides(plate)
    local b = plate and plate.ktAuraContainers
    if not (b and plate._ktAuraContainerUnit) then return end
    local ds, bs, cs = ns.GetAuraSlots()
    local rows = { { b.debuffs, "debuffs", ds }, { b.buffs, "buffs", bs }, { b.cc, "cc", cs } }
    for i = 1, #rows do
        local slot = rows[i][3]
        if slot == "left" or slot == "right" then Anchor(rows[i][1], rows[i][2], plate, slot) end
    end
end

function ns.NPC_Bind(plate, unit)
    local b = Ensure(plate)
    if not IsAuraTargetAllowed(unit) then
        ClearAuraBundle(b)
        plate._ktAuraContainerUnit = nil
        return
    end
    local ds, bs, cs = ns.GetAuraSlots()
    local rows = { { b.debuffs, ds }, { b.buffs, bs }, { b.cc, cs } }
    for i = 1, #rows do
        local c, slot = rows[i][1], rows[i][2]
        if c then
            c:SetUnit(slot == "none" and "none" or unit)
            c._ktBoundUnit = slot == "none" and "none" or unit
            if slot ~= "none" then c:UpdateAllAuras() end
        end
    end
    plate._ktAuraContainerUnit = unit
    ns.NPC_ApplyVisualSettings(plate)
end

function ns.NPC_Update(plate)
    if not IsAuraTargetAllowed(plate.unit) then
        ClearAuraBundle(plate.ktAuraContainers)
        plate._ktAuraContainerUnit = nil
        return
    end
    for _, container in pairs(plate.ktAuraContainers or Ensure(plate)) do container:UpdateAllAuras() end
end

function ns.NPC_Unbind(plate)
    local b = plate.ktAuraContainers
    if not b then return end
    for _, c in pairs(b) do
        c:SetUnit("none")
        c._ktBoundUnit = "none"
        c:Hide()
    end
    plate._ktAuraContainerUnit = nil
end
