local _, ns = ...
local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
-- KUI localization helper (resolved at call time; falls back to the raw text)
local function LText(text)
    if type(text) ~= "string" then return text end
    local L = KT and KT.GetLocale and KT:GetLocale()
    if L and L[text] ~= nil then return L[text] end
    return text
end
local Mod = KT:NewModule("PartyFrames")
local LSM = LibStub("LibSharedMedia-3.0", true)
Mod.ArenaDRData = _G.KUI_ARENA_DR_DATA or { spells = {}, categories = {}, categoryOrder = {}, resetTime = 16.5 }

local _G = _G
local UIParent = UIParent
local CreateFrame = _G.CreateFrame
local InCombatLockdown = _G.InCombatLockdown
local UnitExists = _G.UnitExists
local UnitName = _G.UnitName
local UnitClass = _G.UnitClass
local UnitHealth = _G.UnitHealth
local UnitHealthMax = _G.UnitHealthMax
local UnitHealthMissing = _G.UnitHealthMissing
local UnitHealthPercent = _G.UnitHealthPercent
local UnitPower = _G.UnitPower
local UnitPowerMax = _G.UnitPowerMax
local UnitGetTotalAbsorbs = _G.UnitGetTotalAbsorbs
local UnitIsDeadOrGhost = _G.UnitIsDeadOrGhost
local UnitIsConnected = _G.UnitIsConnected
local UnitIsAFK = _G.UnitIsAFK
local UnitGroupRolesAssigned = _G.UnitGroupRolesAssigned
local UnitIsUnit = _G.UnitIsUnit
local UnitInRange = _G.UnitInRange
local UnitPhaseReason = _G.UnitPhaseReason
local CheckInteractDistance = _G.CheckInteractDistance
local UnitClassBase = _G.UnitClassBase
local UnitGUID = _G.UnitGUID
local UnitIsGroupLeader = _G.UnitIsGroupLeader
local UnitIsGroupAssistant = _G.UnitIsGroupAssistant
local GetReadyCheckStatus = _G.GetReadyCheckStatus
local GetRaidTargetIndex = _G.GetRaidTargetIndex
local SetRaidTargetIconTexture = _G.SetRaidTargetIconTexture
local C_Spell = _G.C_Spell
local GetSpecializationInfo = _G.GetSpecializationInfo
local GetNumGroupMembers = _G.GetNumGroupMembers
local GetRaidRosterInfo = _G.GetRaidRosterInfo
local IsInRaid = _G.IsInRaid
local IsInInstance = _G.IsInInstance
local C_Timer = _G.C_Timer
local C_UnitAuras = _G.C_UnitAuras
local AuraUtil = _G.AuraUtil
local C_CurveUtil = _G.C_CurveUtil
local CurveConstants = _G.CurveConstants
local GameTooltip = _G.GameTooltip
local Enum = _G.Enum
local CreateColor = _G.CreateColor
local RegisterUnitWatch = _G.RegisterUnitWatch
local UnregisterUnitWatch = _G.UnregisterUnitWatch
local AbbreviateNumbers = _G.AbbreviateNumbers
local C_StringUtil = _G.C_StringUtil
local issecretvalue = _G.issecretvalue
local canaccessvalue = _G.canaccessvalue

-- C_UI.IsSecret is the 12.x API (see KT.IsSecret in KullThranUI/Core.lua).
-- The lowercase globals (issecretvalue/canaccessvalue) are legacy and are not
-- guaranteed to exist, so they are only used as a fallback here. This helper
-- must stay defined above the first reference to it in this file.
local function IsSecretValue(value)
    if C_UI and C_UI.IsSecret then
        local ok, secret = pcall(C_UI.IsSecret, value)
        if ok and secret == true then return true end
    end
    if _G.IsSecretValue then
        local ok, secret = pcall(_G.IsSecretValue, value)
        if ok and secret == true then return true end
    end
    if issecretvalue then
        -- A value that is not secret is always accessible: no second probe.
        local ok, secret = pcall(issecretvalue, value)
        if ok then return secret == true end
    end
    if canaccessvalue then
        local ok, accessible = pcall(canaccessvalue, value)
        if ok and accessible == false then return true end
    end
    return false
end

-- Health and power changes ease in with the client's native StatusBar
-- interpolation (no per-frame Lua). The first paint after a unit is assigned
-- lands at once, so a reused slot never sweeps from the previous member's
-- value. On by default; db.smoothBars == false turns it off per mode.
-- Kept in ns (not a file local): this chunk is at Lua's 200-local limit.
do
    local interpolation = Enum and Enum.StatusBarInterpolation
        and Enum.StatusBarInterpolation.ExponentialEaseOut
    function ns.PF_SetBarValue(bar, value, db)
        if interpolation and bar._ktSmoothPrimed and not (db and db.smoothBars == false) then
            if pcall(bar.SetValue, bar, value, interpolation) then return end
        end
        bar._ktSmoothPrimed = true
        bar:SetValue(value)
    end
end

local GetPlayerAuraBySpellID = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
local GetUnitAuraBySpellID = C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
local LibRangeCheck = LibStub("LibRangeCheck-3.0", true)
local RAID_CLASS_COLORS = _G.RAID_CLASS_COLORS
local CUSTOM_CLASS_COLORS = _G.CUSTOM_CLASS_COLORS
local MODE_ORDER = { "party", "raid", "raid40", "arena", "arenaEnemy", "boss" }
ns.PF_Portrait = ns.PF_Portrait or {}
ns.PF_Portrait.media = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\portraits\\"
ns.PF_Portrait.classTexture = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
ns.PF_Portrait.classCoords = _G.CLASS_ICON_TCOORDS or {
    WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.496, 0, 0.25 },
    ROGUE = { 0.496, 0.742, 0, 0.25 }, DRUID = { 0.742, 0.988, 0, 0.25 },
    HUNTER = { 0, 0.25, 0.25, 0.496 }, SHAMAN = { 0.25, 0.496, 0.25, 0.496 },
    PRIEST = { 0.496, 0.742, 0.25, 0.496 }, WARLOCK = { 0.742, 0.988, 0.25, 0.496 },
    PALADIN = { 0, 0.25, 0.496, 0.742 }, DEATHKNIGHT = { 0.25, 0.496, 0.496, 0.742 },
    MONK = { 0.496, 0.742, 0.496, 0.742 }, DEMONHUNTER = { 0.742, 0.988, 0.496, 0.742 },
    EVOKER = { 0, 0.25, 0.742, 0.988 },
}
local function GetAuraFitLimits(frameWidth, db, mode)
    db = db or {}
    local width = math.max(0, tonumber(frameWidth) or tonumber(db.frameWidth) or 125)
    local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
    local spacing = math.max(0, math.min(8, tonumber(db.auraIconSpacing) or 0))
    local isRaidMode = mode == "raid" or mode == "raid40"
    local debuffSize = math.max(size, isRaidMode and 22 or 24)
    local availablePerSide = math.max(0, (width - 8) * 0.5)
    local buffFit = math.floor((availablePerSide + spacing) / math.max(1, size + spacing))
    local debuffFit = math.floor((availablePerSide + spacing) / math.max(1, debuffSize + spacing))
    return math.max(0, math.min(5, buffFit)), math.max(0, math.min(5, debuffFit))
end

ns.GetAuraFitLimits = GetAuraFitLimits

-- ---------------------------------------------------------------------------
-- Module-owned event host. Blizzard's addon profiler bills an entire handler
-- call tree to the addon whose execution context CREATED the frame the handler
-- entered through. This host is born here, in the PartyFrames main chunk, so
-- every event KUI Party Frames handles is attributed to KullThranUI_PartyFrames.
-- AceEvent's shared AceEvent30Frame belongs to the parent addon (KullThranUI)
-- and was billing all of this module's work to the root. Mirrors the
-- module-owned shell pattern keeps profiler attribution local.
-- The dispatcher preserves AceEvent's calling convention: fn(Mod, event, ...).
-- Stored on ns (not as file locals) to stay under the 200-local main-chunk cap.
-- ---------------------------------------------------------------------------
ns.PF_EventHandlers = ns.PF_EventHandlers or {}
ns.PF_EventFrame = ns.PF_EventFrame or CreateFrame("Frame")
ns.PF_EventFrame:SetScript("OnEvent", function(_, event, ...)
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.event.dispatch")
    local handler = ns.PF_EventHandlers[event] or event
    local fn = Mod[handler]
    if fn then fn(Mod, event, ...) end
    if profileStarted then profiler:End("party.event.dispatch", profileStarted) end
end)
Mod.eventFrame = ns.PF_EventFrame

function Mod:RegisterModuleEvent(event, handler)
    ns.PF_EventHandlers[event] = handler
    ns.PF_EventFrame:RegisterEvent(event)
end

-- Duration countdown driver. Runs OnUpdate only while at least one unit frame
-- is shown and disarms itself as soon as the last one is hidden, replacing the
-- permanent 0.2s C_Timer ticker. Re-armed on every path that can show frames.
-- The heavy pass keeps the original 0.2s cadence; the frame stays shown (but
-- idle) until the next boundary so hiding disarms within at most one step.
ns.PF_DurationDriver = ns.PF_DurationDriver or CreateFrame("Frame")
ns.PF_DurationDriver:SetScript("OnUpdate", function(self, elapsed)
    Mod._durationDriverElapsed = (Mod._durationDriverElapsed or 0) + elapsed
    if Mod._durationDriverElapsed < 0.25 then return end
    Mod._durationDriverElapsed = 0
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.duration.driver")
    local updated = Mod:CentralAuraUpdate()
    if profileStarted then profiler:End("party.duration.driver", profileStarted) end
    if updated then return end
    Mod._durationDriverArmed = nil
    self:Hide()
end)
Mod._durationIcons = Mod._durationIcons or {}

function Mod:ArmAuraDurationDriver()
    if not Mod._durationIcons or next(Mod._durationIcons) == nil then
        Mod._durationDriverArmed = nil
        ns.PF_DurationDriver:Hide()
        return
    end
    if Mod._durationDriverArmed then return end
    Mod._durationDriverArmed = true
    Mod._durationDriverElapsed = 0
    ns.PF_DurationDriver:Show()
end

-- UNIT_AURA coalescer. In a large raid UNIT_AURA can burst many times per
-- frame (any HoT/DoT/stack change on any member). Batching the flush per
-- distinct unit per rendered frame turns N rescans into at most one scan per
-- unit per frame. The coalescer self-disarms
-- while idle, so it costs nothing between bursts. Stored on ns/Mod (not as
-- file locals) to keep the main chunk under the 200-local cap.
ns.PF_AuraFlushDriver = ns.PF_AuraFlushDriver or CreateFrame("Frame")
ns.PF_AuraFlushDriver:SetScript("OnUpdate", function(self)
    local pending = Mod._pendingAuraUnits
    if not pending or next(pending) == nil then
        Mod._auraFlushQueued = nil
        self:Hide()
        return
    end
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.aura.flush")
    -- Bound the work per frame: with 23-40 man raids the whole roster can tick
    -- HoTs/DoTs in the same frame, and each unit pays a full GetAuraSlots +
    -- GetAuraDataBySlot scan. Spread the backlog over frames instead of
    -- freezes; the driver stays armed until the queue drains.
    local processed = 0
    for unit in pairs(pending) do
        pending[unit] = nil
        Mod:FlushUnitAuras(unit)
        processed = processed + 1
        if processed >= 4 then break end
    end
    if profileStarted then profiler:End("party.aura.flush", profileStarted) end
    if next(pending) == nil then
        Mod._auraFlushQueued = nil
        self:Hide()
    end
end)

-- Shield changes can arrive in large bursts in raids. Keep them independent
-- from the full unit painter and spread the work over frames, matching the
-- bounded dirty-queue model used by the aura path above.
ns.PF_AbsorbFlushDriver = ns.PF_AbsorbFlushDriver or CreateFrame("Frame")
ns.PF_AbsorbFlushDriver:SetScript("OnUpdate", function(self)
    local pending = Mod._pendingAbsorbUnits
    if not pending or next(pending) == nil then
        Mod._absorbFlushQueued = nil
        self:Hide()
        return
    end
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.absorb.flush")
    local processed = 0
    for unit in pairs(pending) do
        pending[unit] = nil
        Mod:FlushUnitAbsorbs(unit)
        processed = processed + 1
        if processed >= 8 then break end
    end
    if profileStarted then profiler:End("party.absorb.flush", profileStarted) end
    if next(pending) == nil then
        Mod._absorbFlushQueued = nil
        self:Hide()
    end
end)

-- UNIT_HEALTH / UNIT_POWER_FREQUENT are the noisiest events in a 23-40 man
-- raid (every healing tick / power gain on every member fires one). Painting
-- the bar synchronously per event per shown frame produced the measured burst
-- (PartyFrames 29% in raid). Coalesce per distinct unit per rendered frame.
ns.PF_HealthPowerFlushDriver = ns.PF_HealthPowerFlushDriver or CreateFrame("Frame")
ns.PF_HealthPowerFlushDriver:SetScript("OnUpdate", function(self)
    local pending = Mod._pendingHealthPowerUnits
    if not pending or next(pending) == nil then
        Mod._healthPowerFlushQueued = nil
        self:Hide()
        return
    end
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.healthpower.flush")
    for unit, flags in pairs(pending) do
        pending[unit] = nil
        Mod:FlushUnitHealthPower(unit, flags)
    end
    if profileStarted then profiler:End("party.healthpower.flush", profileStarted) end
end)

-- ---------------------------------------------------------------------------
-- Roster-scoped UNIT_* dispatcher.
-- RegisterEvent("UNIT_AURA"/"UNIT_HEALTH"/...) is GLOBAL: it fires
-- for every unit token in the game (nameplates, mobs, pets, targets...), a
-- firehose in a 40-man raid. Instead, keep one hidden frame per roster unit
-- (player + party1-4 + raid1-40 + arena1-5), each with a single
-- RegisterUnitEvent(event, unit), so events only arrive for units we display.
-- Per-unit frames are born inside OnEvent dispatch on PartyFrames' own event
-- frame, so all of this work is attributed to KullThranUI_PartyFrames in nap.
-- Stored on ns/Mod (not file locals) to stay under the 200-local main-chunk cap.
-- ---------------------------------------------------------------------------
ns.PF_RosterUnitEvents = {
    "UNIT_AURA", "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_FREQUENT",
    "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_CONNECTION", "UNIT_FLAGS",
    "UNIT_NAME_UPDATE", "UNIT_IN_RANGE_UPDATE", "UNIT_PHASE",
    "UNIT_LEVEL",
    "UNIT_FACTION",
    "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED",
}

-- Power events are registered separately (Mod:SyncPowerEvents): they are the
-- noisiest events in a raid and are pure waste while no mode shows a power bar.
ns.PF_RosterPowerEvents = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }
ns.PF_RosterBaseEvents = {}
do
    local isPower = {}
    for _, evt in ipairs(ns.PF_RosterPowerEvents) do isPower[evt] = true end
    for _, evt in ipairs(ns.PF_RosterUnitEvents) do
        if not isPower[evt] then ns.PF_RosterBaseEvents[#ns.PF_RosterBaseEvents + 1] = evt end
    end
end

function Mod:GetRosterUnitFrame(unit)
    Mod._rosterFrames = Mod._rosterFrames or {}
    local f = Mod._rosterFrames[unit]
    if f then return f end
    f = CreateFrame("Frame")
    f:Hide()
    f._unit = unit
    f:SetScript("OnEvent", function(self, event, unit, ...)
        if event == "UNIT_AURA" then
            local updateInfo = ...
            Mod:OnUnitAura(event, self._unit, updateInfo)
        elseif event == "UNIT_IN_RANGE_UPDATE" or event == "UNIT_PHASE" then
            Mod:OnUnitRange(event, self._unit, event == "UNIT_PHASE")
        elseif event == "UNIT_ABSORB_AMOUNT_CHANGED" then
            Mod:OnUnitAbsorb(event, self._unit)
        else
            Mod:OnUnitEvent(event, self._unit)
        end
    end)
    Mod._rosterFrames[unit] = f
    return f
end

function Mod:BuildRosterUnitSet()
    local set = { player = true }
    if _G.IsInRaid and _G.IsInRaid() then
        local n = _G.GetNumGroupMembers and _G.GetNumGroupMembers() or 0
        for i = 1, n do set["raid" .. i] = true end
    elseif _G.IsInGroup and _G.IsInGroup() then
        local n = _G.GetNumGroupMembers and _G.GetNumGroupMembers() or 0
        for i = 1, n - 1 do set["party" .. i] = true end
    end
    -- Arena enemies only exist in arena; registering them elsewhere is inert.
    for i = 1, 5 do set["arena" .. i] = true end
    for i = 1, 5 do set["boss" .. i] = true end
    return set
end

function Mod:RebuildRosterEvents()
    local newSet = self:BuildRosterUnitSet()
    local oldSet = Mod._rosterUnits or {}
    Mod._rosterUnits = newSet
    -- Units that stay keep their registrations; SyncPowerEvents only walks all
    -- of them when the power bar setting itself changed.
    local wantPower = self:AnyPowerBarShown()
    local powerChanged = self._powerEventsWanted ~= wantPower
    for unit in pairs(oldSet) do
        if not newSet[unit] then
            local f = Mod._rosterFrames and Mod._rosterFrames[unit]
            if f then
                for _, evt in ipairs(ns.PF_RosterUnitEvents) do
                    f:UnregisterEvent(evt)
                end
            end
        end
    end
    for unit in pairs(newSet) do
        if not oldSet[unit] then
            local f = self:GetRosterUnitFrame(unit)
            for _, evt in ipairs(ns.PF_RosterBaseEvents) do
                f:RegisterUnitEvent(evt, unit)
            end
            if wantPower and not powerChanged then
                for _, evt in ipairs(ns.PF_RosterPowerEvents) do
                    f:RegisterUnitEvent(evt, unit)
                end
            end
        end
    end
    self:SyncPowerEvents()
end

function Mod:RegisterModuleEvent(event, handler)
    ns.PF_EventHandlers[event] = handler
    ns.PF_EventFrame:RegisterEvent(event)
end

local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3, NONE = 4 }
local ROLE_COLORS = {
    TANK = { r = 0.24, g = 0.52, b = 1.00 },
    HEALER = { r = 0.20, g = 0.86, b = 0.45 },
    DAMAGER = { r = 0.92, g = 0.34, b = 0.25 },
}
local PF_STATIC = {
    profileAuto = "auto",
    augmentationSpecID = 1473,
    roleCoords = {
        TANK = { 0, 0.296875, 0.296875, 0.65 },
        HEALER = { 0.296875, 0.59375, 0, 0.296875 },
        DAMAGER = { 0.296875, 0.59375, 0.296875, 0.65 },
    },
    testClassColors = {
        WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
        PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
        PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
        MAGE = { r = 0.25, g = 0.78, b = 0.92 },
        ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
    },
    textureBG = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\MelliDark.tga",
    whiteTexture = "Interface\\Buttons\\WHITE8x8",
    partyVerticalNameLeftInset = 24,
}

local TEXTURE_FILL = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\CustomTextures\\MelliReforged.tga"
local ICON_PATH = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\icons\\UnitFramesIcons\\"
local PVP_ICON_PATH = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\icons\\EnhancedFriendList\\"
local ROLE_ICON_PATH = "Interface\\AddOns\\KullThranUI\\Modules\\Tooltip\\Icons\\"
local DEFAULT_FONT_NAME = KT.DEFAULT_FONT_NAME or "AAA_ITC_Avant_Garde"
local DEFAULT_FONT_PATH = KT.DEFAULT_FONT_PATH or "Interface\\AddOns\\KullThranUI\\Libraries\\font\\AAA_ITC_Avant_Garde.ttf"
local DEFAULT_ABSORB_COLOR = { r = 0.11, g = 1.00, b = 0.62, a = 0.82 }
local OFFLINE_HEALTH_COLOR = { r = 0.52, g = 0.54, b = 0.57, a = 0.9 }
local OFFLINE_POWER_COLOR = { r = 0.34, g = 0.35, b = 0.38, a = 0.9 }

local function ResolveStatusbarTexture(value)
    if type(value) == "string" and value ~= "" then
        if value:find("\\", 1, true) or value:find("/", 1, true) then
            return value
        end
        local sharedPath = LSM and LSM:Fetch("statusbar", value, true)
        if sharedPath then return sharedPath end
    end
    return TEXTURE_FILL
end

-- Retail/Forever raid frames wear Blizzard's own untinted unit-frame bar art
-- (the same Status atlas as party frames, resource bars and unit frames) while
-- the texture is still the theme's seeded default; a texture picked by hand
-- is respected. Everything else keeps the shared-media texture.
function ns.ResolveRaidBarTexture(frame, value, kind)
    local path = ResolveStatusbarTexture(value)
    if not (frame and (frame.mode == "raid" or frame.mode == "raid40")) then return path end
    local vt = KT and KT.VisualThemes
    local theme = vt and vt.GetRenderedTheme and vt:GetRenderedTheme()
    local seeded = theme == "retail" and "Blizzard Raid Bar" or theme == "forever" and "Melli Dark" or nil
    if not (seeded and value == seeded and C_Texture and C_Texture.GetAtlasInfo) then return path end
    local atlas = "UI-HUD-UnitFrame-Party-PortraitOn-Bar-" .. kind .. "-Status"
    return C_Texture.GetAtlasInfo(atlas) and atlas or path
end

local AURA_DEFAULTS = {
    showAuras = true,
    showBuffs = false,
    showDebuffs = true,
    showDispelOverlay = true,
    showCrowdControl = true,
    showArenaTrinket = true,
    showArenaDR = true,
    arenaTrinketIconSize = 40,
    arenaDRIconSize = 32,
    arenaTrinketSide = "RIGHT",
    arenaSpecIconSide = "LEFT",
    arenaDRSide = "LEFT",
    showMissingBuffs = true,
    missingBuffsInBattlegrounds = false,
    auraIconSize = 18,
    auraIconSpacing = 0,
    auraMaxBuffs = 5,
    auraMaxDebuffs = 5,
    auraOnlyPlayerBuffs = true,
    auraShowAllDebuffs = true,
    auraAnchor = "BOTTOMRIGHT",
    debuffAnchor = "BOTTOMLEFT",
    debuffGrowthH = "RIGHT",
    debuffGrowthV = "DOWN",
    buffIconsOffsetX = 0,
    buffIconsOffsetY = 0,
    debuffIconsOffsetX = 0,
    debuffIconsOffsetY = 0,
    auraIconOffsetX = 0,
    auraIconOffsetY = 0,
    missingBuffOffsetX = 0,
    missingBuffOffsetY = 0,
    dispelOverlayAlpha = 1.00,
    dispelBorderThickness = 2,
    dispelGradientAlpha = 1.00,
    dispelGradientSize = 0.50,
    missingBuffIconSize = 30,
    auraSpellVisibility = {},
    auraSpellCatalog = {},
    showReadyCheckIcon = true,
    showLeaderIcon = true,
    showRaidTargetIcon = true,
    rangeFadeEnabled = true,
    rangeFadeAlpha = 0.45,
}

local DISPEL_COLORS = {
    Magic = { r = 0.20, g = 0.60, b = 1.00 },
    Curse = { r = 0.60, g = 0.00, b = 1.00 },
    Disease = { r = 0.60, g = 0.40, b = 0.00 },
    Poison = { r = 0.00, g = 0.60, b = 0.00 },
    Enrage = { r = 1.00, g = 0.45, b = 0.00 },
    Bleed = { r = 1.00, g = 0.00, b = 0.00 },
}

local DISPEL_BY_ENUM = {
    [1] = "Magic",
    [2] = "Curse",
    [3] = "Disease",
    [4] = "Poison",
    [9] = "Enrage",
    [11] = "Bleed",
}

local DISPEL_PRIORITY = {
    Bleed = 1,
    Enrage = 2,
    Magic = 3,
    Curse = 4,
    Disease = 5,
    Poison = 6,
}

local DISPEL_ENUM_BY_NAME = {
    Magic = 1,
    Curse = 2,
    Disease = 3,
    Poison = 4,
    Enrage = 9,
    Bleed = 11,
}

local dispelColorCurves = {}

local DEBUFF_FILTERS = {
    "HARMFUL|RAID",
    "HARMFUL|RAID_IN_COMBAT",
    "HARMFUL|CROWD_CONTROL",
    "HARMFUL|IMPORTANT",
}

local BUFF_DISPLAY_FILTERS = {
    "HELPFUL|PLAYER",
    "HELPFUL|RAID",
    "HELPFUL|RAID_IN_COMBAT",
    "HELPFUL|IMPORTANT",
    "HELPFUL|BIG_DEFENSIVE",
    "HELPFUL|EXTERNAL_DEFENSIVE",
}

local MISSING_BUFF_RULES = {
    DRUID = {
        key = "missingBuffCheckMark",
        name = "Mark of the Wild",
        icon = 136078,
        spellIDs = { 1126, 432661 },
    },
    PRIEST = {
        key = "missingBuffCheckStamina",
        name = "Power Word: Fortitude",
        icon = 135987,
        spellIDs = { 21562 },
    },
    MAGE = {
        key = "missingBuffCheckIntellect",
        name = "Arcane Intellect",
        icon = 135932,
        spellIDs = { 1459, 432778 },
    },
    WARRIOR = {
        key = "missingBuffCheckAttackPower",
        name = "Battle Shout",
        icon = 132333,
        spellIDs = { 6673 },
    },
    SHAMAN = {
        key = "missingBuffCheckSkyfury",
        name = "Skyfury",
        icon = 4630367,
        spellIDs = { 462854 },
    },
    EVOKER = {
        key = "missingBuffCheckBronze",
        name = "Blessing of the Bronze",
        icon = 4622448,
        spellIDs = { 381748, 381732, 381741, 381746, 381749, 381750, 381751, 381752, 381753, 381754, 381756, 381757, 381758 },
    },
}
local SAMPLE_AURA_CATALOG = {
    { spellID = 118, auraType = "debuff", name = "Polymorph", icon = 136071 },
    { spellID = 980, auraType = "debuff", name = "Agony", icon = 136139 },
    { spellID = 589, auraType = "debuff", name = "Shadow Word: Pain", icon = 136207 },
    { spellID = 8680, auraType = "debuff", name = "Wound Poison", icon = 134197 },
    { spellID = 388539, auraType = "debuff", name = "Rend", icon = 132155 },
    { spellID = 228318, auraType = "debuff", name = "Enrage", icon = 132152 },
    { spellID = 2094, auraType = "debuff", name = "Blind", icon = 136175 },
}
local BLIZZARD_CLASS_COLORS = {
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
    DRUID = { r = 1.00, g = 0.49, b = 0.04 },
    EVOKER = { r = 0.20, g = 0.58, b = 0.50 },
    HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    MONK = { r = 0.00, g = 1.00, b = 0.60 },
    PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
    PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
    ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
    SHAMAN = { r = 0.00, g = 0.44, b = 0.87 },
    WARLOCK = { r = 0.53, g = 0.53, b = 0.93 },
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
}

local TEST_UNITS = {
    { name = "Tankerino", class = "WARRIOR", role = "TANK", health = 0.98, power = 0.85, maxHealth = 100000, absorb = 0.20 },
    { name = "Healsworth", class = "PRIEST", role = "HEALER", health = 0.92, power = 0.90, maxHealth = 85000, absorb = 0.10 },
    { name = "Player", class = "PALADIN", role = "DAMAGER", health = 0.76, power = 0.65, maxHealth = 90000, absorb = 0.05, isPlayer = true },
    { name = "Alexandros", class = "MAGE", role = "DAMAGER", health = 0, power = 0, maxHealth = 75000, absorb = 0, status = "Dead" },
    { name = "Xx", class = "ROGUE", role = "DAMAGER", health = 0.34, power = 0.55, maxHealth = 70000, absorb = 0.12, status = "Offline" },
}

-- Famous WoW heroes for the test / preview parties: each carries the class it plays, so
-- name, class colour and icon always agree. Rolled again every time a test is started.
ns.PF_HERO_POOL = {
    -- WARRIOR
    { "Varian", "WARRIOR" }, { "Garrosh", "WARRIOR" }, { "Grommash", "WARRIOR" }, { "Orgrim", "WARRIOR" },
    { "Muradin", "WARRIOR" }, { "Saurfang", "WARRIOR" }, { "Cairne", "WARRIOR" }, { "Lothar", "WARRIOR" },
    -- PALADIN
    { "Uther", "PALADIN" }, { "Tirion", "PALADIN" }, { "Turalyon", "PALADIN" }, { "Liadrin", "PALADIN" },
    { "Bolvar", "PALADIN" }, { "Alexandros", "PALADIN" }, { "Arator", "PALADIN" }, { "Saidan", "PALADIN" },
    -- MAGE
    { "Jaina", "MAGE" }, { "Khadgar", "MAGE" }, { "Medivh", "MAGE" }, { "Kael'thas", "MAGE" },
    { "Rhonin", "MAGE" }, { "Antonidas", "MAGE" }, { "Aegwynn", "MAGE" }, { "Modera", "MAGE" },
    -- WARLOCK
    { "Gul'dan", "WARLOCK" }, { "Neeru", "WARLOCK" }, { "Kanrethad", "WARLOCK" }, { "Fizzlebang", "WARLOCK" },
    { "Cho'gall", "WARLOCK" },
    -- PRIEST
    { "Anduin", "PRIEST" }, { "Tyrande", "PRIEST" }, { "Velen", "PRIEST" }, { "Moira", "PRIEST" },
    { "Benedictus", "PRIEST" }, { "Faol", "PRIEST" }, { "Whitemane", "PRIEST" }, { "Alonsus", "PRIEST" },
    -- ROGUE
    { "Valeera", "ROGUE" }, { "Garona", "ROGUE" }, { "VanCleef", "ROGUE" }, { "Mathias", "ROGUE" },
    { "Vanessa", "ROGUE" }, { "Maiev", "ROGUE" }, { "Shaw", "ROGUE" },
    -- HUNTER
    { "Sylvanas", "HUNTER" }, { "Rexxar", "HUNTER" }, { "Alleria", "HUNTER" }, { "Vereesa", "HUNTER" },
    { "Halduron", "HUNTER" }, { "Hemet", "HUNTER" }, { "Nathanos", "HUNTER" },
    -- SHAMAN
    { "Thrall", "SHAMAN" }, { "Nobundo", "SHAMAN" }, { "Rehgar", "SHAMAN" }, { "Durotan", "SHAMAN" },
    { "Drek'Thar", "SHAMAN" }, { "Baine", "SHAMAN" },
    -- DRUID
    { "Malfurion", "DRUID" }, { "Hamuul", "DRUID" }, { "Cenarius", "DRUID" }, { "Fandral", "DRUID" },
    { "Broll", "DRUID" }, { "Naralex", "DRUID" }, { "Ysera", "DRUID" },
    -- DEATHKNIGHT
    { "Arthas", "DEATHKNIGHT" }, { "Darion", "DEATHKNIGHT" }, { "Thassarian", "DEATHKNIGHT" }, { "Koltira", "DEATHKNIGHT" },
    -- DEMONHUNTER
    { "Illidan", "DEMONHUNTER" }, { "Kayn", "DEMONHUNTER" }, { "Altruis", "DEMONHUNTER" }, { "Jace", "DEMONHUNTER" },
    -- MONK
    { "Chen", "MONK" }, { "Li Li", "MONK" }, { "Taran Zhu", "MONK" }, { "Aysa", "MONK" },
    -- EVOKER
    { "Alexstrasza", "EVOKER" }, { "Kalecgos", "EVOKER" }, { "Wrathion", "EVOKER" }, { "Vyranoth", "EVOKER" },
}

-- allowed: list of class tokens the client supports. Returns classes[1..40], names[1..40]
-- (distinct heroes while the pool lasts).
function ns.PF_RollTestHeroes(allowed)
    local ok = {}
    for _, class in ipairs(allowed) do ok[class] = true end
    local pool = {}
    for _, hero in ipairs(ns.PF_HERO_POOL) do
        if ok[hero[2]] then pool[#pool + 1] = hero end
    end
    for index = #pool, 2, -1 do
        local other = math.random(1, index)
        pool[index], pool[other] = pool[other], pool[index]
    end
    local classes, names = {}, {}
    for index = 1, 40 do
        local hero = pool[((index - 1) % #pool) + 1]
        classes[index], names[index] = hero[2], hero[1]
    end
    return classes, names
end

local TEST_AURA_DEBUFFS = {
    { icon = 136071, spellID = 118, dispelType = "Magic" },
    { icon = 136139, spellID = 980, dispelType = "Curse" },
    { icon = 136207, spellID = 589, dispelType = "Magic" },
    { icon = 132155, spellID = 388539, dispelType = "Bleed" },
    { icon = 132140, spellID = 431491, dispelType = "Bleed" },
    { icon = 132152, spellID = 228318, dispelType = "Enrage" },
    { icon = 136066, spellID = 55078, dispelType = "Disease" },
    { icon = 136067, spellID = 8680, dispelType = "Poison" },
    { icon = 135781, spellID = 209858, dispelType = "Poison" },
    { icon = 136182, spellID = 2094, dispelType = "Magic" },
    { icon = 132298, spellID = 339, dispelType = "Magic" },
    { icon = 237514, spellID = 115078, dispelType = "Magic" },
    { icon = 135807, spellID = 2120, dispelType = "Magic" },
    { icon = 236216, spellID = 316099, dispelType = "Magic" },
    { icon = 135945, spellID = 3600, dispelType = "Disease" },
    { icon = 463565, spellID = 25771, dispelType = "Magic" },
}

local PROFILE_PRESETS = {
    dps_tank = {
        label = "DPS / Tank",
        party = {
            showPortrait = false,
            portraitMode = "2d",
            portraitStyle = "circular",
            portraitSide = "left",
            portraitFacing = "normal",
            portraitSize = 0,
            portraitX = 0,
            portraitY = 0,
            frameWidth = 235,
            frameHeight = 41,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 10,
            growDirection = "VERTICAL",
            growthAnchor = "CENTER",
            showPlayer = false,
            colorByClass = true,
            showAbsorbBar = true,
            showPowerBar = true,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "CURRENTMAX",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 15,
            healthTextFontSize = 12,
        },
        raid = {
            frameWidth = 88,
            frameHeight = 48,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 0,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            colorByClass = true,
            raidUseGroups = true,
            raidGroupSpacing = -1,
            raidGroupsPerRow = 8,
            raidPlayersPerRow = 5,
            sortEnabled = true,
            sortByClass = true,
            sortAlphabetical = false,
            sortSeparateMeleeRanged = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "PERCENT",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 11,
            healthTextFontSize = 10,
        },
        raid40 = {
            frameWidth = 73,
            frameHeight = 43,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 0,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            colorByClass = true,
            raidUseGroups = true,
            raidTestFrameCount = 40,
            raidGroupSpacing = -1,
            raidGroupsPerRow = 8,
            raidPlayersPerRow = 5,
            sortEnabled = true,
            sortByClass = true,
            sortAlphabetical = false,
            sortSeparateMeleeRanged = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "PERCENT",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 10,
            healthTextFontSize = 9,
        },
        arena = {
            frameWidth = 235,
            frameHeight = 41,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 10,
            growDirection = "VERTICAL",
            growthAnchor = "CENTER",
            showPlayer = false,
            colorByClass = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "CURRENTMAX",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 15,
            healthTextFontSize = 12,
        },
        boss = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
    },
    positions = {
            party = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 115, y = -230 },
            raid = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 0, y = -354 },
            arena = { point = "CENTER", relativePoint = "CENTER", x = -400, y = 14.58335876464844 },
        },
    },
    heal = {
        label = "Heal",
        party = {
            showPortrait = false,
            portraitMode = "2d",
            portraitStyle = "circular",
            portraitSide = "left",
            portraitFacing = "normal",
            portraitSize = 0,
            portraitX = 0,
            portraitY = 0,
            frameWidth = 138,
            frameHeight = 93,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 1,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            showPlayer = true,
            colorByClass = true,
            showAbsorbBar = true,
            showPowerBar = true,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "CURRENTMAX",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 15,
            healthTextFontSize = 12,
        },
        raid = {
            frameWidth = 88,
            frameHeight = 48,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 0,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            colorByClass = true,
            raidUseGroups = true,
            raidGroupSpacing = -1,
            raidGroupsPerRow = 8,
            raidPlayersPerRow = 5,
            sortEnabled = true,
            sortByClass = true,
            sortAlphabetical = false,
            sortSeparateMeleeRanged = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "PERCENT",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 11,
            healthTextFontSize = 10,
            raidGroupOutline = true,
        },
        raid40 = {
            frameWidth = 73,
            frameHeight = 43,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 0,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            colorByClass = true,
            raidUseGroups = true,
            raidTestFrameCount = 40,
            raidGroupSpacing = -1,
            raidGroupsPerRow = 8,
            raidPlayersPerRow = 5,
            sortEnabled = true,
            sortByClass = true,
            sortAlphabetical = false,
            sortSeparateMeleeRanged = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "PERCENT",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 10,
            healthTextFontSize = 9,
            raidGroupOutline = true,
        },
        arena = {
            frameWidth = 138,
            frameHeight = 93,
            frameScale = 1,
            framePadding = 1,
            frameSpacing = 1,
            growDirection = "HORIZONTAL",
            growthAnchor = "CENTER",
            showPlayer = true,
            colorByClass = true,
            showAbsorbBar = true,
            showPowerBar = false,
            powerBarHeight = 4,
            healthTexture = TEXTURE_FILL,
            absorbBarTexture = TEXTURE_FILL,
            healthTextFormat = "CURRENTMAX",
            healthTextAbbreviate = true,
            textFont = DEFAULT_FONT_NAME,
            textOutline = "OUTLINE",
            nameFontSize = 15,
            healthTextFontSize = 12,
        },
        boss = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
    },
    positions = {
            party = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 115, y = -230 },
            raid = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 0, y = -354 },
            arena = { point = "CENTER", relativePoint = "CENTER", x = 0, y = -260 },
        },
    },
}

local DEFAULTS = {
    enable = true,
    showCharacterLevel = false,
    showPvPIcon = false,
    levelFont = DEFAULT_FONT_NAME,
    levelFontSize = 11,
    levelFontOutline = "OUTLINE",
    levelColor = { r = 1, g = 0.82, b = 0.20, a = 1 },
    levelX = 3,
    levelY = 1,
    party = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = true,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "CURRENTMAX",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
    },
    raid = {
        enabled = true,
        frameWidth = 88,
        frameHeight = 48,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 0,
        growDirection = "HORIZONTAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        colorByClass = true,
        raidUseGroups = true,
        raidPopOutOwnGroup = false,
        raidTestFrameCount = 20,
        raidGroupSpacing = -1,
        raidGroupsPerRow = 8,
        raidPlayersPerRow = 5,
        sortEnabled = true,
        sortByClass = true,
        sortAlphabetical = false,
        sortSeparateMeleeRanged = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 11,
        healthTextFontSize = 10,
    },
    raid40 = {
        enabled = true,
        frameWidth = 73,
        frameHeight = 43,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 0,
        growDirection = "HORIZONTAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        colorByClass = true,
        raidUseGroups = true,
        raidPopOutOwnGroup = false,
        raidTestFrameCount = 40,
        raidGroupSpacing = -1,
        raidGroupsPerRow = 8,
        raidPlayersPerRow = 5,
        sortEnabled = true,
        sortByClass = true,
        sortAlphabetical = false,
        sortSeparateMeleeRanged = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        showAbsorbBar = true,
        showPowerBar = false,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 10,
        healthTextFontSize = 9,
    },
    arena = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
        raidGroupOutline = true,
    },
    arenaEnemy = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
        raidGroupOutline = true,
        showMissingBuffs = false,
    },
    boss = {
        enabled = true,
        frameWidth = 235,
        frameHeight = 41,
        frameScale = 1,
        framePadding = 1,
        frameSpacing = 10,
        growDirection = "VERTICAL",
        growthAnchor = "CENTER",
        pixelPerfect = true,
        showPlayer = false,
        colorByClass = true,
        healthTexture = TEXTURE_FILL,
        absorbBarTexture = TEXTURE_FILL,
        absorbBarColor = DEFAULT_ABSORB_COLOR,
        showAbsorbBar = true,
        showPowerBar = false,
        smoothBars = true,
        powerBarHeight = 4,
        healthTextFormat = "PERCENT",
        healthTextAbbreviate = true,
        textFont = DEFAULT_FONT_NAME,
        textOutline = "OUTLINE",
        nameFontSize = 15,
        healthTextFontSize = 12,
    },
    positions = {
        party = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 115, y = -230 },
        raid = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = -6.666610717773438, y = -25 },
        raidOwnGroup = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = -6.666610717773438, y = -310 },
        raid40OwnGroup = { point = "TOPLEFT", relativePoint = "TOPLEFT", x = -6.666610717773438, y = -310 },
        arena = { point = "CENTER", relativePoint = "CENTER", x = -400, y = 14.58335876464844 },
        arenaEnemy = { point = "CENTER", relativePoint = "CENTER", x = 400, y = 14.58335876464844 },
        boss = { point = "CENTER", relativePoint = "CENTER", x = 0, y = -260 },
    },
    activePreset = "dps_tank",
    autoProfileBySpec = true,
    specProfiles = {},
    profilePositions = {},
}

local function CopyDefaults(src, dst)
    for key, value in pairs(src) do
        if type(value) == "table" then
            if type(dst[key]) ~= "table" then
                dst[key] = {}
            end
            CopyDefaults(value, dst[key])
        elseif dst[key] == nil then
            dst[key] = value
        end
    end
end

local function CopyPosition(pos)
    return {
        point = pos and pos.point or "CENTER",
        relativePoint = pos and pos.relativePoint or (pos and pos.point) or "CENTER",
        x = pos and pos.x or 0,
        y = pos and pos.y or 0,
        scale = pos and pos.scale or nil,
    }
end

local function CopyPositions(src, dst)
    if not (src and dst) then return end
    for _, key in ipairs({ "party", "raid", "raid40", "arena", "arenaEnemy", "boss", "raidOwnGroup", "raid40OwnGroup" }) do
        if src[key] then
            dst[key] = CopyPosition(src[key])
        end
    end
end

-- KUI's per-client, per-resolution defaults (Modules/DefaultLayout.lua), in
-- the defaults and in every preset (a preset copies its positions in).
-- PartyLayout.legacy keeps the single-set values they replace, so a profile
-- still on one moves to the new default once (PartyLayout.Migrate in
-- EnsureDB). It hangs off Mod: this chunk is near Lua's 200-locals limit.
Mod.PartyLayout = { legacy = { party = {}, raid = {}, raid40 = {} } }
-- Raid 40 used to start as a copy of Raid. Collect every legacy value before
-- any default changes.
for key, legacy in pairs(Mod.PartyLayout.legacy) do
    local source = key == "raid40" and "raid" or key
    legacy[#legacy + 1] = DEFAULTS.positions[key] or DEFAULTS.positions[source]
    for _, preset in pairs(PROFILE_PRESETS) do
        if type(preset.positions) == "table" and preset.positions[source] then
            legacy[#legacy + 1] = preset.positions[source]
        end
    end
end
for key in pairs(Mod.PartyLayout.legacy) do
    local pos = KT:GetDefaultLayoutPosition(key)
    if pos then
        DEFAULTS.positions[key] = pos
        for _, preset in pairs(PROFILE_PRESETS) do
            if type(preset.positions) == "table" then
                preset.positions[key] = KT:GetDefaultLayoutPosition(key)
            end
        end
    end
end

function Mod.PartyLayout.Migrate(positions)
    if type(positions) ~= "table" then return end
    for key, legacyList in pairs(Mod.PartyLayout.legacy) do
        for _, legacy in ipairs(legacyList) do
            if DEFAULTS.positions[key] and KT:IsLegacyDefaultPosition(positions[key], legacy) then
                positions[key] = CopyPosition(DEFAULTS.positions[key])
                break
            end
        end
    end
end

local function NormalizeMode(mode)
    if mode == "raid" or mode == "raid40" or mode == "arena" or mode == "arenaEnemy" or mode == "boss" then
        return mode
    end
    return "party"
end

function Mod:GetOwnGroupPositionKey(mode)
    mode = NormalizeMode(mode)
    if mode == "raid40" then return "raid40OwnGroup" end
    if mode == "raid" then return "raidOwnGroup" end
    return nil
end

function Mod:NormalizePositionKey(key)
    if key == "raidOwnGroup" or key == "raid40OwnGroup" then
        return key
    end
    return NormalizeMode(key)
end

local function IsRaidMode(mode)
    return mode == "raid" or mode == "raid40"
end

function Mod:IsArenaContext(ignoreCached)
    local _, instanceType = IsInInstance and IsInInstance()
    -- Battleground clients can retain arena-opponent spec data from a previous
    -- match. The authoritative PvP instance type must clear that stale cache.
    if instanceType == [=[pvp]=] then
        self._arenaContext = nil
        return false
    end
    if instanceType == 'arena' then return true end

    if self.GetAccessibleGroupCount and self:GetAccessibleGroupCount() > 5 then
        self._arenaContext = nil
        return false
    end

    -- IsInInstance can lag behind the battlefield state while zoning. A live
    -- non-arena battlefield is authoritative and must reject stale arenaN/specs.
    if _G.C_PvP and _G.C_PvP.IsActiveBattlefield then
        local activeOK, active = pcall(_G.C_PvP.IsActiveBattlefield)
        if activeOK and active == true then
            local arenaActive = false
            if _G.IsActiveBattlefieldArena then
                local arenaOK, value = pcall(_G.IsActiveBattlefieldArena)
                arenaActive = arenaOK and value == true
            end
            if not arenaActive then
                self._arenaContext = nil
                return false
            end
        end
    end

    if _G.IsActiveBattlefieldArena then
        local ok, active = pcall(_G.IsActiveBattlefieldArena)
        if ok and active == true then return true end
    end

    -- ARENA_PREP_OPPONENT_SPECIALIZATIONS can be more reliable than
    -- IsInInstance during the loading/preparation transition.
    if _G.GetNumArenaOpponentSpecs then
        local ok, count = pcall(_G.GetNumArenaOpponentSpecs)
        local secret = false
        if ok and IsSecretValue(count) then
            secret = true
        end
        if ok and not secret and type(count) == 'number' and count > 0 then
            return true
        end
    end

    return not ignoreCached and self._arenaContext == true
end

function Mod:GetAccessibleGroupCount()
    if not GetNumGroupMembers then return 0 end
    local function ReadCount(category)
        local ok, total = pcall(GetNumGroupMembers, category)
        if not ok then return 0 end
        if IsSecretValue(total) then return 0 end
        if type(total) ~= [=[number]=] then return 0 end
        return math.max(0, math.min(40, total))
    end

    -- Matchmade PvP keeps its full roster in the instance category while the
    -- uncategorized/home query may expose only the player's five-man subgroup.
    local instanceTotal = ReadCount(_G.LE_PARTY_CATEGORY_INSTANCE or 2)
    if instanceTotal > 0 then return instanceTotal end
    return ReadCount(nil)
end

local function GetLiveGroupMode()
    if Mod:IsArenaContext() then
        return "arena"
    end

    local accessibleTotal = Mod:GetAccessibleGroupCount()
    if accessibleTotal > 5 then
        return accessibleTotal > 25 and [=[raid40]=] or [=[raid]=]
    end

    if IsInRaid and IsInRaid() then
        local total = accessibleTotal
        return total > 25 and "raid40" or "raid"
    end

    if UnitExists then
        for i = 1, 4 do
            if UnitExists("party" .. i) then
                return "party"
            end
        end
    end

    return nil
end

local function AuraDebugChat(message)
    if not message then return end
    local text = "|cff66ccff[PF AuraDebug]|r " .. tostring(message)
    local frame = _G.DEFAULT_CHAT_FRAME or _G.ChatFrame1
    if frame and frame.AddMessage then
        frame:AddMessage(text)
    elseif _G.print then
        _G.print(text)
    end
end

local function DebugAuraSpellPrint(db, message, force)
    if not message then return end
    local enabled = db and db.debugAuraSpells == true
    if not enabled and KT and KT.GetModule then
        local mod = KT:GetModule("PartyFrames", true)
        enabled = mod and mod.db and mod.db.debugAuraSpells == true
    end
    if not (enabled or force) then return end
    AuraDebugChat(message)
end

local managedHideDrivers = setmetatable({}, { __mode = "k" })
local function SafeHideManagedFrame(frame)
    if not frame then return end
    if IsSecretValue(frame) then return end
    if frame.IsForbidden then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or forbidden then return end
    end

    -- A constant secure visibility driver cannot be undone by Blizzard
    -- or range updates during arena preparation/combat. Register it only while
    -- unlocked; alpha remains the fallback for frames without state support.
    if RegisterStateDriver and not managedHideDrivers[frame] and not (InCombatLockdown and InCombatLockdown()) then
        local ok = pcall(RegisterStateDriver, frame, "visibility", "hide")
        if ok then managedHideDrivers[frame] = true end
    end
    if frame.SetAlpha then pcall(frame.SetAlpha, frame, 0) end
    if frame.EnableMouse then pcall(frame.EnableMouse, frame, false) end
    if frame.SetMouseClickEnabled then pcall(frame.SetMouseClickEnabled, frame, false) end
    if frame.SetMouseMotionEnabled then pcall(frame.SetMouseMotionEnabled, frame, false) end
end

-- Native party styles draw their debuffs centred just below the frame art, so
-- every row reserves that strip instead of letting it cover the next frame.
local function GetExternalAuraReserve(db, mode)
    if mode == "party" and db and ns.PF_Styles and ns.PF_Styles.Current
        and ns.PF_Styles.Current() ~= "kui"
        and db.showAuras ~= false and db.showDebuffs ~= false
        and (db.debuffAnchor or "CENTER") == "CENTER"
        and (tonumber(db.auraMaxDebuffs) or 3) > 0 then
        local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
        return math.max(size, 24) + 2
    end
    return 0
end

function Mod:CanIterateTable(value)
    if type(value) ~= 'table' or IsSecretValue(value) then return false end
    if _G.issecrettable then
        local ok, secret = pcall(_G.issecrettable, value)
        if not ok or secret == true then return false end
    end
    -- A table can be non-secret itself while its iteration is forbidden in a
    -- tainted PvP execution path. Probe `next` without consuming its contents.
    local ok = pcall(next, value)
    return ok
end

local function IsUsableClassToken(classToken)
    return not IsSecretValue(classToken) and classToken and classToken ~= ""
end

local function GetUnitClassToken(unit)
    if KT and KT.SafeUnitClass then
        -- SafeUnitClass mirrors UnitClass: the localized class name is the
        -- first result and the stable class file token is the second.
        local ok, _, token = pcall(KT.SafeUnitClass, unit)
        if ok and IsUsableClassToken(token) then return token end
    end
    local classToken
    if UnitClass then
        local ok, _, token = pcall(UnitClass, unit)
        if ok and IsUsableClassToken(token) then
            classToken = token
        end
    end
    if not classToken and UnitClassBase then
        -- UnitClassBase returns the class file token as its first result.
        local ok, token = pcall(UnitClassBase, unit)
        if ok and IsUsableClassToken(token) then
            classToken = token
        end
    end
    if not classToken and UnitIsUnit and UnitClass then
        local unitOK, isPlayer = pcall(UnitIsUnit, unit, "player")
        if unitOK and not IsSecretValue(isPlayer) and isPlayer == true then
            local ok, _, token = pcall(UnitClass, "player")
            if ok and IsUsableClassToken(token) then
                classToken = token
            end
        end
    end
    return classToken
end

local function GetClassColor(unit, fallbackR, fallbackG, fallbackB)
    local classToken = GetUnitClassToken(unit)
    local c = classToken and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[classToken]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]) or BLIZZARD_CLASS_COLORS[classToken])
    if c then
        return c.r, c.g, c.b
    end

    -- In PvP the unit can be valid while its class token is protected. Do not
    -- use that token as a Lua key; Blizzard's native class-color API accepts
    -- it and the returned protected RGB values can flow into StatusBar.
    if UnitClass and C_ClassColor and C_ClassColor.GetClassColor then
        local _, rawClass = UnitClass(unit)
        if IsSecretValue(rawClass) then
            local nativeColor = C_ClassColor.GetClassColor(rawClass)
            if nativeColor then return nativeColor:GetRGB() end
        end
    end

    return fallbackR or 0.92, fallbackG or 0.34, fallbackB or 0.25
end

local function GetTestClassColor(classToken, role)
    local c = classToken and PF_STATIC.testClassColors[classToken]
    if c then
        return c.r, c.g, c.b
    end
    c = role and ROLE_COLORS[role]
    if c then
        return c.r, c.g, c.b
    end
    return 0.92, 0.34, 0.25
end

local function GetRoleColor(role)
    local c = role and ROLE_COLORS[role]
    if c then
        return c.r, c.g, c.b
    end
    return 0.92, 0.34, 0.25
end

-- Power type of a group member. It can come back secret (always on Forever),
-- so the class's own resource stands in for it then; druids and the rest
-- fall back to mana. classToken serves the test frames, which have no unit.
local GetPowerColor
do
local CLASS_POWER_TOKEN = { WARRIOR = "RAGE", ROGUE = "ENERGY", DEATHKNIGHT = "RUNIC_POWER", DEMONHUNTER = "FURY" }
function ns.PF_PowerToken(unit, classToken)
    if unit and UnitPowerType then
        local ok, _, token = pcall(UnitPowerType, unit)
        if ok and not IsSecretValue(token) and type(token) == "string" and token ~= "" then return token end
    end
    classToken = classToken or (unit and GetUnitClassToken(unit))
    return classToken and CLASS_POWER_TOKEN[classToken] or "MANA"
end

local FALLBACK_POWER_COLORS = {
    RAGE = { r = 1, g = 0, b = 0 }, ENERGY = { r = 1, g = 1, b = 0 }, FOCUS = { r = 1, g = 0.5, b = 0.25 },
    RUNIC_POWER = { r = 0, g = 0.82, b = 1 }, FURY = { r = 0.79, g = 0.26, b = 0.99 },
}

-- Mana keeps KUI's softer blue; every other resource takes its game colour.
function GetPowerColor(unit, classToken)
    local token = ns.PF_PowerToken(unit, classToken)
    if token ~= "MANA" then
        local c = (PowerBarColor and PowerBarColor[token]) or FALLBACK_POWER_COLORS[token]
        if c and c.r then return c.r, c.g, c.b end
    end
    return 0.22, 0.45, 0.95
end
end

local function ResolveFontPath(fontName)
    if KT.ResolveFontPath then
        return KT:ResolveFontPath(fontName or DEFAULT_FONT_NAME, DEFAULT_FONT_PATH)
    end
    return DEFAULT_FONT_PATH
end

local function ApplyTextStyle(text, db, sizeKey, fallbackSize, maxSize)
    if not text then return end
    local outline = (db and db.textOutline) or "OUTLINE"
    if outline == "NONE" then outline = "" end
    local size = tonumber(db and db[sizeKey]) or fallbackSize
    if maxSize and size > maxSize then
        size = math.max(8, maxSize)
    end
    local fontPath = ResolveFontPath(db and db.textFont)
    text:SetFont(fontPath, size, outline)
    if KT and KT.EnableTextFontFallback then
        KT:EnableTextFontFallback(text, fontPath)
    end
    text:SetTextColor(1, 1, 1, 1)
end

local function ApplyCharacterLevelTextStyle(text, db, anchor)
    if not text then return end
    db = db or DEFAULTS
    local outline = db.levelFontOutline
    if outline == "NONE" then outline = "" end
    if type(outline) ~= "string" then outline = "OUTLINE" end
    local size = math.max(6, math.min(48, tonumber(db.levelFontSize) or 11))
    local fontPath = ResolveFontPath(db.levelFont or DEFAULT_FONT_NAME)
    text:SetFont(fontPath, size, outline)
    if KT and KT.EnableTextFontFallback then KT:EnableTextFontFallback(text, fontPath) end
    local color = db.levelColor or DEFAULTS.levelColor
    text:SetTextColor(color.r or 1, color.g or 1, color.b or 1, color.a or 1)
    if anchor then
        text:ClearAllPoints()
        text:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", tonumber(db.levelX) or 3, tonumber(db.levelY) or 1)
    end
end

local function GetPvPFaction(unit)
    if not unit or type(UnitIsPVP) ~= "function" or type(UnitFactionGroup) ~= "function" then return nil end
    local ok, active = pcall(UnitIsPVP, unit)
    if not ok or IsSecretValue(active) or active ~= true then return nil end
    ok, active = pcall(UnitFactionGroup, unit)
    if not ok or IsSecretValue(active) then return nil end
    return (active == "Horde" or active == "Alliance") and active or nil
end

local function FormatHealthValue(value, abbreviate)
    if abbreviate and AbbreviateNumbers then
        return AbbreviateNumbers(value)
    end
    return tostring(value)
end

local function FitText(value, maxChars)
    -- PvP names can be secret strings. They may be forwarded to a FontString,
    -- but Lua cannot inspect their length or slice them in tainted execution.
    if IsSecretValue(value) then return value end
    value = tostring(value or "")
    maxChars = tonumber(maxChars) or 0
    if maxChars <= 0 or #value <= maxChars then
        return value
    end
    if maxChars <= 3 then
        return value:sub(1, maxChars)
    end
    return value:sub(1, maxChars - 1) .. "."
end

Mod._testArenaSpecIDs = { 70, 63, 259, 71, 258 }

function Mod:GetArenaSpecIcon(unit, fakeIndex)
    local specID
    if fakeIndex then
        local testSpecs = Mod._testArenaSpecIDs
        specID = testSpecs[((fakeIndex - 1) % #testSpecs) + 1]
    elseif type(unit) == 'string' and _G.GetArenaOpponentSpec then
        local arenaIndex = tonumber(string.match(unit, '^arena(%d+)$'))
        if arenaIndex then
            local ok, value = pcall(_G.GetArenaOpponentSpec, arenaIndex)
            if ok and not IsSecretValue(value) and type(value) == 'number' and value > 0 then
                specID = value
            end
        end
    end
    if not (specID and _G.GetSpecializationInfoByID) then return nil end
    local ok, _, specName, _, icon, _, classFile = pcall(_G.GetSpecializationInfoByID, specID)
    if not ok or IsSecretValue(icon) then return nil end
    if IsSecretValue(specName) then specName = nil end
    if IsSecretValue(classFile) then classFile = nil end
    return icon, specName, classFile
end

function Mod:SetArenaSpecIcon(frame, icon, specName)
    local holder = frame and frame.specIconFrame
    if not holder then return end
    if frame.mode ~= 'arenaEnemy' then
        holder:Hide()
        return
    end
    if icon then
        frame._arenaSpecIcon = icon
        frame._arenaSpecName = specName or frame._arenaSpecName
    else
        icon = frame._arenaSpecIcon
    end
    if icon then
        holder.icon:SetTexture(icon)
        holder.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        holder:Show()
    else
        holder:Hide()
    end
end

local function SetTestHealthText(text, data, db, hpPercent)
    if not text then return end
    local format = db and db.healthTextFormat or "CURRENTMAX"
    if format == "NONE" then
        text:SetText("")
        text:Hide()
        return
    end

    local maxHealth = data.maxHealth or 100000
    local current = math.floor((hpPercent or 0) * maxHealth)
    local deficit = maxHealth - current
    local abbreviate = db and db.healthTextAbbreviate

    if format == "PERCENT" then
        text:SetFormattedText("%.0f%%", (hpPercent or 0) * 100)
    elseif format == "CURRENT" then
        text:SetText(FormatHealthValue(current, abbreviate))
    elseif format == "DEFICIT" then
        text:SetText(deficit > 0 and ("-" .. FormatHealthValue(deficit, abbreviate)) or "")
    elseif format == "CURRENTMAX" then
        text:SetText(FormatHealthValue(current, abbreviate) .. "/" .. FormatHealthValue(maxHealth, abbreviate))
    else
        text:SetFormattedText("%.0f%%", (hpPercent or 0) * 100)
    end
    text:Show()
end

local function MakeUnitLabel(unit)
    if not unit then return "" end
    local name = UnitName and UnitName(unit)
    return name or unit
end

local function SafeUnitBoolean(func, unit)
    if type(func) ~= "function" then return nil end
    local ok, value = pcall(func, unit)
    if not ok or IsSecretValue(value) then
        return nil
    end
    return value and true or false
end

local function BuildHealthText(unit, db, hpPercent)
    local format = db and db.healthTextFormat or "CURRENTMAX"
    if format == "NONE" then
        return ""
    elseif format == "CURRENTMAX" then
        local curr = UnitHealth and UnitHealth(unit, true)
        local maxHP = UnitHealthMax and UnitHealthMax(unit, true)
        if curr and maxHP then
            return string.format("%s/%s", FormatHealthValue(curr, db and db.healthTextAbbreviate), FormatHealthValue(maxHP, db and db.healthTextAbbreviate))
        end
        return ""
    elseif format == "CURRENT" then
        local curr = UnitHealth and UnitHealth(unit, true)
        if curr then
            return FormatHealthValue(curr, db and db.healthTextAbbreviate)
        end
        return ""
    elseif format == "DEFICIT" then
        local deficit = UnitHealthMissing and UnitHealthMissing(unit, true)
        if deficit then
            if db and db.healthTextAbbreviate and AbbreviateNumbers then
                return "-" .. AbbreviateNumbers(deficit)
            end
            return "-" .. tostring(deficit)
        end
        return ""
    else
        return string.format("%.0f%%", hpPercent or 0)
    end
end

local function SetHealthText(text, unit, db, hpPercent)
    if not text then return end
    local out = BuildHealthText(unit, db, hpPercent)
    -- Secret strings (PvP/restricted content) can never be compared in Lua --
    -- they must be passed straight through. When readable, keep the
    -- state-stamped paint: skip SetText/Show when the rendered text did not
    -- change, which avoids the per-event repaint cost in large raids.
    local outSecret = issecretvalue and issecretvalue(out)
    if outSecret then
        text._ktLastText = nil
        text:SetText(out)
        text:Show()
        return
    end
    if text._ktLastText ~= nil and text._ktLastText == out then return end
    text._ktLastText = out
    if out == "" then
        text:SetText("")
        text:Hide()
    else
        text:SetText(out)
        text:Show()
    end
end

local function IsUnitUsable(unit)
    if not (unit and UnitExists) then return false end
    local ok, exists = pcall(UnitExists, unit)
    return ok and not IsSecretValue(exists) and exists == true
end

-- Raid tokens are sorted and rebound by the custom raid/raid40 layout. The
-- direct UnitIsGroup* queries can be temporarily unavailable while the roster
-- is rebuilt (and can be protected in combat), whereas GetRaidRosterInfo
-- exposes the authoritative rank for that raid slot. The second return value
-- distinguishes an ordinary member from an unreadable result.
local function ReadGroupLeaderState(unit)
    if type(unit) == "string" then
        local raidIndex = unit:match("^raid(%d+)$")
        if raidIndex and GetRaidRosterInfo then
            local ok, _, rank = pcall(GetRaidRosterInfo, tonumber(raidIndex))
            if ok and not IsSecretValue(rank) and type(rank) == "number" then
                if rank == 2 then return "assistant", true end
                if rank == 1 then return "leader", true end
                return nil, true
            end
        end
    end

    local ok, value = false, nil
    if UnitIsGroupLeader then
        ok, value = pcall(UnitIsGroupLeader, unit)
        if ok and not IsSecretValue(value) then
            if value then return "leader", true end
        else
            ok = false
        end
    end

    if UnitIsGroupAssistant then
        local assistantOK, assistant = pcall(UnitIsGroupAssistant, unit)
        if assistantOK and not IsSecretValue(assistant) then
            if assistant then return "assistant", true end
            return nil, ok == true
        end
    end

    return nil, false
end

local function ShowUnitTooltip(frame)
    if not frame or frame.fakeUnit or not frame.unit then return end
    if InCombatLockdown and InCombatLockdown() then
        if GameTooltip then GameTooltip:Hide() end
        return
    end
    if not (GameTooltip and IsUnitUsable(frame.unit)) then return end
    if GameTooltip:IsForbidden() then return end

    if _G.GameTooltip_SetDefaultAnchor then
        _G.GameTooltip_SetDefaultAnchor(GameTooltip, frame)
    else
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    end
    GameTooltip:SetUnit(frame.unit)
    GameTooltip:Show()
end

local function HideUnitTooltip(frame)
    if not GameTooltip or GameTooltip:IsForbidden() then return end
    local owner = GameTooltip:GetOwner()
    if owner == frame then
        GameTooltip:Hide()
    end
end

local EMPTY_AURA_STATE = {
    buffs = {},
    debuffs = {},
    cc = nil,
    missingBuff = nil,
    dispelType = nil,
    dispelAuraInstanceID = nil,
    dispelAura = nil,
}

local function SafeUnitInRange(unit)
    if not unit then return true end
    if UnitIsUnit then
        local ok, isPlayer = pcall(UnitIsUnit, unit, "player")
        if ok and not IsSecretValue(isPlayer) and isPlayer == true then
            return true
        end
    end
    if not IsUnitUsable(unit) then
        return true
    end
    if SafeUnitBoolean(UnitIsConnected, unit) == false then
        return false
    end
    if UnitPhaseReason then
        local ok, phaseReason = pcall(UnitPhaseReason, unit)
        if ok and not IsSecretValue(phaseReason) and phaseReason ~= nil and phaseReason ~= 0 then
            return false
        end
    end

    local visibilityKnown, visibleResult = false, nil
    if UnitIsVisible then
        local ok, visible = pcall(UnitIsVisible, unit)
        if ok and not IsSecretValue(visible) then
            visibilityKnown = true
            visibleResult = visible and true or false
            if visibleResult == false then
                return false
            end
        end
    end

    local rc = LibRangeCheck
    if not rc and LibStub then
        rc = LibStub("LibRangeCheck-3.0", true)
        LibRangeCheck = rc
    end
    if rc and rc.GetRange then
        local ok, minRange, maxRange = pcall(rc.GetRange, rc, unit, false, false)
        if ok then
            local minReadable = not IsSecretValue(minRange) and type(minRange) == "number"
            local maxReadable = not IsSecretValue(maxRange) and type(maxRange) == "number"
            if maxReadable and maxRange <= 45 then
                return true
            end
            if minReadable and minRange > 45 then
                return false
            end
        end
    end

    if UnitInRange then
        local ok, inRange = pcall(UnitInRange, unit)
        if ok then
            if IsSecretValue(inRange) then return inRange end
            if inRange ~= nil then return inRange and true or false end
        end
    end
    if CheckInteractDistance and not (InCombatLockdown and InCombatLockdown()) then
        local ok, inRange = pcall(CheckInteractDistance, unit, 4)
        if ok then
            if IsSecretValue(inRange) then return inRange end
            if inRange then return true end
        end
    end

    if visibilityKnown then return visibleResult end
    return true
end

local function ApplyFrameRangeAlpha(frame, inRange, alpha)
    if not frame then return end
    alpha = tonumber(alpha) or 0.45
    if frame.SetAlphaFromBoolean then
        frame:SetAlphaFromBoolean(inRange, 1, alpha)
    elseif not IsSecretValue(inRange) then
        frame:SetAlpha(inRange and 1 or alpha)
    end
end

local function MovePlayerToMiddle(units)
    if not UnitIsUnit then return end

    local playerIndex
    for i, unit in ipairs(units) do
        if type(unit) == "string" then
            local ok, isPlayer = pcall(UnitIsUnit, unit, "player")
            if ok and not IsSecretValue(isPlayer) and isPlayer == true then
                playerIndex = i
                break
            end
        end
    end
    if not playerIndex then return end

    local total = #units
    local middle = math.floor(total / 2) + 1
    if playerIndex == middle then return end

    local playerUnit = table.remove(units, playerIndex)
    table.insert(units, math.min(middle, #units + 1), playerUnit)
end

local function GetUnitTokenSortIndex(unit)
    if unit == "player" then return 0 end
    local index = tonumber(tostring(unit or ""):match("%d+")) or 99
    return index
end

local function GetAccessibleUnitRole(unit)
    if not (UnitGroupRolesAssigned and unit) then return "NONE" end
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if not ok or IsSecretValue(role) or type(role) ~= "string" or not ROLE_ORDER[role] then
        return "NONE"
    end
    return role
end

local function GetAccessibleUnitNameForSort(unit)
    if not (UnitName and unit) then return tostring(unit or "") end
    local ok, name = pcall(UnitName, unit)
    if not ok or IsSecretValue(name) or type(name) ~= "string" then
        return tostring(unit or "")
    end
    return name
end

local function SortGroupUnitsByRole(units)
    table.sort(units, function(a, b)
        local unitA = type(a) == "table" and a.unit or a
        local unitB = type(b) == "table" and b.unit or b
        local roleA = GetAccessibleUnitRole(unitA)
        local roleB = GetAccessibleUnitRole(unitB)
        local orderA = ROLE_ORDER[roleA] or ROLE_ORDER.NONE or 9
        local orderB = ROLE_ORDER[roleB] or ROLE_ORDER.NONE or 9
        if orderA ~= orderB then
            return orderA < orderB
        end
        return GetUnitTokenSortIndex(unitA) < GetUnitTokenSortIndex(unitB)
    end)
end

local function GetTestUnitData(fakeUnit, mode)
    local index = fakeUnit.index or 1
    local data = TEST_UNITS[((index - 1) % #TEST_UNITS) + 1]
    local result = {}
    for key, value in pairs(data) do
        result[key] = value
    end
    result.name = fakeUnit.isPlayer and "Player"
        or (ns.PF_TestNameOverrides and ns.PF_TestNameOverrides[index]) or data.name
    result.isPlayer = fakeUnit.isPlayer == true
    result.role = fakeUnit.isPlayer and "DAMAGER" or result.role
    local testStatusOverrides = ns.PF_TestStatusOverrides
    if fakeUnit.isPlayer then
        result.status = nil
    elseif testStatusOverrides then
        result.status = testStatusOverrides[index]
        if result.status == "Dead" then
            result.health = 0
            result.power = 0
            result.absorb = 0
        end
    end
    local testClasses = {"HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR", "DRUID", "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER"}
    result.class = (ns.PF_TestClassOverrides and ns.PF_TestClassOverrides[index]) or testClasses[((index - 1) % #testClasses) + 1]
    if fakeUnit.isPlayer then
        local _, playerClass = UnitClass("player")
        result.class = playerClass or result.class
        result.name = (UnitName and UnitName("player")) or "Player"
    end
    return result
end

local function GetSpecInfo(specIndex)
    if not (GetSpecializationInfo and specIndex) then return nil end
    local specID, name, _, icon, role = GetSpecializationInfo(specIndex)
    if not specID then return nil end
    return {
        index = specIndex,
        id = specID,
        name = name or tostring(specID),
        icon = icon,
        role = role or "DAMAGER",
    }
end

local function GetAutoProfileForSpec(specID, role)
    if specID == PF_STATIC.augmentationSpecID then
        return "heal"
    end
    if role == "HEALER" then
        return "heal"
    end
    return "dps_tank"
end

local function ApplyAuraDefaults(db)
    if not db then return end
    CopyDefaults(AURA_DEFAULTS, db)
end

function Mod:EnsureDB()
    KT.db.profile.partyFrames = KT.db.profile.partyFrames or {}
    CopyDefaults(DEFAULTS, KT.db.profile.partyFrames)
    self.db = KT.db.profile.partyFrames
    if not self.db._kuiForeverLevelPvpOptionsReset then
        self.db.showCharacterLevel = false
        self.db.showPvPIcon = false
        self.db._kuiForeverLevelPvpOptionsReset = true
    end
    self.db.raid40 = self.db.raid40 or {}
    CopyDefaults(DEFAULTS.raid, self.db.raid40)
    for _, mode in ipairs(MODE_ORDER) do
        ApplyAuraDefaults(self.db[mode])
    end
    -- Party power (mana) bars ON by default in every visual theme. CopyDefaults
    -- stored the old false in every profile, so turn it on once; the user can
    -- switch it off afterwards.
    if not self.db.partyPowerBarDefaultMigrated then
        self.db.party = type(self.db.party) == "table" and self.db.party or {}
        self.db.party.showPowerBar = true
        self.db.partyPowerBarDefaultMigrated = true
    end
    if not self.db.arenaTrackerSplitSizesMigrated then
        local arenaEnemy = self.db.arenaEnemy
        if arenaEnemy then
            arenaEnemy.arenaTrinketIconSize = 40
            arenaEnemy.arenaDRIconSize = tonumber(arenaEnemy.arenaTrackerIconSize) or 28
        end
        self.db.arenaTrackerSplitSizesMigrated = true
    end
    if not self.db.missingBuffIconSizeMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] and (tonumber(self.db[mode].missingBuffIconSize) or 0) <= 18 then
                self.db[mode].missingBuffIconSize = AURA_DEFAULTS.missingBuffIconSize
            end
        end
        self.db.missingBuffIconSizeMigrated = true
    end
    if not self.db.dispelBorderMigrated or not self.db.dispelGradientStrengthMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                if (tonumber(self.db[mode].dispelOverlayAlpha) or 0) <= 0.34 then
                    self.db[mode].dispelOverlayAlpha = AURA_DEFAULTS.dispelOverlayAlpha
                end
                self.db[mode].dispelBorderThickness = tonumber(self.db[mode].dispelBorderThickness) or AURA_DEFAULTS.dispelBorderThickness
                if (tonumber(self.db[mode].dispelGradientAlpha) or 0) <= 0.34 then
                    self.db[mode].dispelGradientAlpha = AURA_DEFAULTS.dispelGradientAlpha
                end
                if (tonumber(self.db[mode].dispelGradientSize) or 0) <= 0.35 then
                    self.db[mode].dispelGradientSize = AURA_DEFAULTS.dispelGradientSize
                end
            end
        end
        self.db.dispelBorderMigrated = true
        self.db.dispelGradientStrengthMigrated = true
    end
    if not self.db.debuffVisibilityMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                if (tonumber(self.db[mode].auraMaxDebuffs) or 0) < 5 then
                    self.db[mode].auraMaxDebuffs = 5
                end
                if (tonumber(self.db[mode].auraIconSize) or 0) < 20 then
                    self.db[mode].auraIconSize = 20
                end
            end
        end
        self.db.debuffVisibilityMigrated = true
    end
    if not self.db.kuiModernAuraSpacingMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                self.db[mode].auraIconSpacing = 0
            end
        end
        self.db.kuiModernAuraSpacingMigrated = true
    end
    if not self.db.auraIconVisibilityDefaultsMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                self.db[mode].showBuffs = false
                self.db[mode].showDebuffs = false
            end
        end
        self.db.auraIconVisibilityDefaultsMigrated = true
    end
    if not self.db.auraShowAllDebuffsDirectDefaultMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                if self.db[mode].showDispelOverlay ~= false then
                    self.db[mode].showDebuffs = true
                end
                self.db[mode].auraShowAllDebuffs = true
            end
        end
        self.db.auraShowAllDebuffsDirectDefaultMigrated = true
    end
    if not self.db.auraDebuffIconRenderMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] and self.db[mode].showDispelOverlay ~= false then
                self.db[mode].showAuras = true
                self.db[mode].showDebuffs = true
                self.db[mode].auraShowAllDebuffs = true
                if (tonumber(self.db[mode].auraMaxDebuffs) or 0) < 1 then
                    self.db[mode].auraMaxDebuffs = AURA_DEFAULTS.auraMaxDebuffs
                end
            end
        end
        self.db.auraDebuffIconRenderMigrated = true
    end
    
    if not self.db.auraDebuffLayoutMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                self.db[mode].debuffAnchor = IsRaidMode(mode) and "BOTTOMLEFT" or "CENTER"
                self.db[mode].debuffGrowthH = "RIGHT"
                self.db[mode].debuffGrowthV = "DOWN"
            end
        end
        self.db.auraDebuffLayoutMigrated = true
    end

    if not self.db.healthFormatMigrated then
        if self.db.raid and self.db.raid.healthTextFormat == "CURRENTMAX" then
            self.db.raid.healthTextFormat = "PERCENT"
        end
        if self.db.raid40 and self.db.raid40.healthTextFormat == "CURRENTMAX" then
            self.db.raid40.healthTextFormat = "PERCENT"
        end
        self.db.healthFormatMigrated = true
    end

    if not self.db.roleIconBlizzardDefaultMigrated then
        for _, mode in ipairs(MODE_ORDER) do
            if self.db[mode] then
                self.db[mode].roleIconStyle = "BLIZZARD"
            end
        end
        self.db.roleIconBlizzardDefaultMigrated = true
    end

    if self.db.raid40.raidTestFrameCount == nil then
        self.db.raid40.raidTestFrameCount = 40
    end
    self.db.positions = self.db.positions or {}
    if not self.db._defaultLayout20261030 then
        Mod.PartyLayout.Migrate(self.db.positions)
        for _, saved in pairs(self.db.profilePositions or {}) do
            Mod.PartyLayout.Migrate(saved)
        end
        self.db._defaultLayout20261030 = true
    end
    if not self.db.positions.raid40 then
        self.db.positions.raid40 = CopyPosition(self.db.positions.raid or DEFAULTS.positions.raid)
    end
    if not self.db.positions.raidOwnGroup then
        self.db.positions.raidOwnGroup = CopyPosition(DEFAULTS.positions.raidOwnGroup)
    end
    if not self.db.positions.raid40OwnGroup then
        self.db.positions.raid40OwnGroup = CopyPosition(self.db.positions.raidOwnGroup or DEFAULTS.positions.raid40OwnGroup)
    end
    self.db.profilePositions = self.db.profilePositions or {}
    if self.db.activePreset and not self.db.profilePositions[self.db.activePreset] then
        self.db.profilePositions[self.db.activePreset] = {}
        CopyPositions(self.db.positions, self.db.profilePositions[self.db.activePreset])
    end
    return self.db
end

local externalFrameCallbacks = {}

local function GetExternalPartyFramesAPI()
    local api = _G.KullThranUI_PartyFrames
    if type(api) ~= "table" then
        api = {}
        _G.KullThranUI_PartyFrames = api
    end
    return api
end

local function FireExternalPartyFramesEvent(event)
    local callbacks = externalFrameCallbacks[event]
    if not callbacks then return end
    for owner, callback in pairs(callbacks) do
        if type(callback) == "function" then
            pcall(callback, owner, event)
        elseif owner and type(callback) == "string" and type(owner[callback]) == "function" then
            pcall(owner[callback], owner, event)
        end
    end
end

local function ScheduleExternalPartyFramesRefresh()
    if Mod._externalFramesRefreshQueued then return end
    Mod._externalFramesRefreshQueued = true
    local function fire()
        Mod._externalFramesRefreshQueued = nil
        FireExternalPartyFramesEvent("OnFramesSorted")
        FireExternalPartyFramesEvent("OnFramesChanged")
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, fire)
    else
        fire()
    end
end

-- ── BliZzi_Interrupts integration ───────────────────────────────────────────
-- BliZzi exposes a public resolver BIT.UnitFrames:GetPartyFrame(unit, provider)
-- and BIT.UnitFrames:GetAvailableProviders(). We hook those functions so KUI
-- frames appear under the name "KullThranUI" in BliZzi's provider dropdown,
-- and AUTO mode resolves KUI frames correctly.
-- The hook is idempotent (_kuiHooked guard) and fires either immediately (if
-- BliZzi loaded before KUI) or from OnAddonLoaded (if it loads after KUI).
local function InstallBliZziHook()
    if not (BIT and BIT.UnitFrames and BIT.UnitFrames.GetPartyFrame) then return end
    if BIT.UnitFrames._kuiHooked then return end
    BIT.UnitFrames._kuiHooked = true

    -- Returns the first visible KUI frame whose .unit matches the given token.
    local kuiModes = { "party", "raid", "raid40", "arena" }
    local function FindKUI(unit)
        if not (Mod and Mod.frames) then return nil end
        for _, mode in ipairs(kuiModes) do
            for _, frame in ipairs(Mod.frames[mode] or {}) do
                if frame.unit == unit and not frame.fakeUnit and frame:IsShown() then
                    return frame
                end
            end
        end
        if Mod.ownGroupFrames then
            for _, mode in ipairs({ "raid", "raid40" }) do
                for _, frame in ipairs(Mod.ownGroupFrames[mode] or {}) do
                    if frame.unit == unit and not frame.fakeUnit and frame:IsShown() then
                        return frame
                    end
                end
            end
        end
        return nil
    end

    -- Hook GetPartyFrame: handle "KULLTHRANUI" provider and inject into AUTO.
    local _origGetPartyFrame = BIT.UnitFrames.GetPartyFrame
    BIT.UnitFrames.GetPartyFrame = function(self, unit, providerOverride)
        if providerOverride == "KULLTHRANUI" then
            return FindKUI(unit)
        end
        if not providerOverride or providerOverride == "AUTO" then
            local f = FindKUI(unit)
            if f then return f end
        end
        return _origGetPartyFrame(self, unit, providerOverride)
    end

    -- Hook GetAvailableProviders: inject "KullThranUI" after AUTO.
    local _origGetProviders = BIT.UnitFrames.GetAvailableProviders
    BIT.UnitFrames.GetAvailableProviders = function(self)
        local list = _origGetProviders(self)
        table.insert(list, 2, { value = "KULLTHRANUI", label = "KullThranUI" })
        return list
    end

    -- Hook CountFrameAddons: KUI counts as one detected 3rd-party provider.
    local _origCount = BIT.UnitFrames.CountFrameAddons
    BIT.UnitFrames.CountFrameAddons = function(self)
        return (_origCount(self) or 0) + 1
    end
end

local function InstallExternalPartyFramesAPI()
    local api = GetExternalPartyFramesAPI()

    api.GetAllFrames = function(visibleOnly)
        if Mod and Mod.GetExternalAnchorFrames then
            return Mod:GetExternalAnchorFrames(visibleOnly)
        end
        return {}
    end

    api.RegisterCallback = function(owner, event, callback)
        if type(event) ~= "string" then return end
        if type(callback) ~= "function" and type(callback) ~= "string" then return end
        externalFrameCallbacks[event] = externalFrameCallbacks[event] or {}
        externalFrameCallbacks[event][owner or callback] = callback
    end

    api.UnregisterCallback = function(owner, event)
        if event then
            if externalFrameCallbacks[event] then
                externalFrameCallbacks[event][owner] = nil
            end
            return
        end
        for _, callbacks in pairs(externalFrameCallbacks) do
            callbacks[owner] = nil
        end
    end

    api.RefreshCallbacks = ScheduleExternalPartyFramesRefresh
    _G.KullThranUI_PartyFrames_GetAllFrames = api.GetAllFrames

    -- ── BliZzi_Interrupts integration ────────────────────────────────────────
    -- Try immediately in case BliZzi_Interrupts already loaded before KUI.
    -- If not, OnAddonLoaded will call InstallBliZziHook() when it fires.
    InstallBliZziHook()
end

function Mod:GetExternalAnchorFrames(visibleOnly)
    local result = {}
    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
            if frame and frame.unit and not frame.fakeUnit and (frame:IsShown() or not visibleOnly) then
                result[#result + 1] = frame
            end
        end
    end
    return result
end

function Mod:OnInitialize()
    InstallExternalPartyFramesAPI()
    self:EnsureDB()
    self.containers = {}
    self.ownGroupContainers = {}
    self.frames = {}
    self.ownGroupFrames = {}
    self.auraCache = {}
    self.testMode = {}
    self.testAuraSeeds = {}
    self.testAnimationPhase = 0
    self.pendingLayout = {}
    self.elementsRegistered = false
    self.arenaDRState = {}
    self.arenaDRScan = {}
    self.arenaTrinketIcons = {}
end

SLASH_KTPFDEBUG1 = "/ktpfdebug"
SlashCmdList.KTPFDEBUG = function(msg)
    local mod = KT and KT.GetModule and KT:GetModule("PartyFrames", true)
    if not mod then
        AuraDebugChat("PartyFrames module not loaded.")
        return
    end
    msg = string.lower(tostring(msg or ""))
    if msg == "on" or msg == "1" or msg == "true" then
        mod:SetAuraSpellDebug(true)
    elseif msg == "off" or msg == "0" or msg == "false" then
        mod:SetAuraSpellDebug(false)
    elseif msg:match("^dump") then
        local mode = msg:match("^dump%s+(%S+)") or "party"
        mod:SetAuraSpellDebug(true)
        mod:DumpAuraSpellDebug(mode)
    else
        AuraDebugChat("/ktpfdebug on | off | dump [party|raid|raid40|arena]")
    end
end

function Mod:OnEnable()
    self:EnsureDB()
    if self.db.enable == false then return end

    self:CreateContainers()
    self:CreateUnitFrames()
    self:RegisterUnlockElements()
    self:EnforceSinglePartyFrameSystem()

    self:RegisterModuleEvent("PLAYER_ENTERING_WORLD", "OnPlayerEnteringWorld")
    self:RegisterModuleEvent('ZONE_CHANGED_NEW_AREA', 'OnPlayerEnteringWorld')
    self:RegisterModuleEvent("ENCOUNTER_START", "OnEncounterStateChanged")
    self:RegisterModuleEvent("ENCOUNTER_END", "OnEncounterStateChanged")
    -- Boss units appear/change during the encounter; repaint them as they do.
    pcall(self.RegisterModuleEvent, self, "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "OnEncounterStateChanged")
    self:RegisterModuleEvent("GROUP_ROSTER_UPDATE", "OnGroupRosterUpdate")
    -- PARTY_LEADER_CHANGED covers leadership changes GROUP_ROSTER_UPDATE does
    -- not always fire for, and runs out of combat so leader reads stay untainted.
    self:RegisterModuleEvent("PARTY_LEADER_CHANGED", "OnGroupRosterUpdate")
    self:RegisterModuleEvent("RAID_ROSTER_UPDATE", "OnGroupRosterUpdate")
    self:RegisterModuleEvent("PLAYER_FLAGS_CHANGED", "OnPlayerFlagsChanged")
    self:RegisterModuleEvent('ARENA_OPPONENT_UPDATE', 'OnArenaRosterUpdate')
    self:RegisterModuleEvent('ARENA_PREP_OPPONENT_SPECIALIZATIONS', 'OnArenaRosterUpdate')
    self:RegisterModuleEvent('ARENA_COOLDOWNS_UPDATE', 'OnArenaCooldownUpdate')
    -- This legacy event is absent on some Retail builds. Keep the richer icon
    -- information when available without preventing the module from loading.
    pcall(self.RegisterModuleEvent, self, 'ARENA_CROWD_CONTROL_SPELL_UPDATE', 'OnArenaCrowdControlSpellUpdate')
    self:RegisterModuleEvent('PVP_MATCH_STATE_CHANGED', 'OnArenaCooldownUpdate')
    -- Deliberately NOT registered globally: UNIT_AURA / UNIT_HEALTH /
    -- UNIT_POWER_FREQUENT / UNIT_MAXHEALTH / UNIT_MAXPOWER / UNIT_DISPLAYPOWER /
    -- UNIT_CONNECTION / UNIT_NAME_UPDATE / UNIT_IN_RANGE_UPDATE fire for EVERY
    -- unit token in the game (nameplates, mobs, pets, targets...), a firehose
    -- in a 40-man raid. They are registered per-roster-unit via
    -- RegisterUnitEvent by RebuildRosterEvents,
    -- so events only arrive for units this addon actually displays.
    self:RegisterModuleEvent("READY_CHECK", "RefreshAllIndicators")
    self:RegisterModuleEvent("READY_CHECK_CONFIRM", "RefreshAllIndicators")
    self:RegisterModuleEvent("READY_CHECK_FINISHED", "RefreshAllIndicators")
    self:RegisterModuleEvent("RAID_TARGET_UPDATE", "OnRaidTargetUpdate")
    -- Deliberately NOT registered: NAME_PLATE_UNIT_ADDED/REMOVED fire for every
    -- nameplate spawn/despawn (dozens of mobs in a raid) and each one refreshed
    -- the raid-target lookup for all 40 frames. Marker changes are covered by
    -- RAID_TARGET_UPDATE alone.
    self:RegisterModuleEvent("PLAYER_SPECIALIZATION_CHANGED", "OnSpecChanged")
    self:RegisterModuleEvent("ACTIVE_TALENT_GROUP_CHANGED", "OnSpecChanged")
    self:RegisterModuleEvent("PLAYER_TALENT_UPDATE", "OnSpecChanged")
    self:RegisterModuleEvent("ADDON_LOADED", "OnAddonLoaded")
    self:RegisterModuleEvent("PLAYER_REGEN_DISABLED")
    self:RegisterModuleEvent("PLAYER_REGEN_ENABLED")
    -- Range is fully event-driven (UNIT_IN_RANGE_UPDATE); no repeating poll.
    self:ArmAuraDurationDriver()

    -- Roster-scoped UNIT_* registrations are NOT built here: OnEnable runs in
    -- the root addon's context, so frames created here would be billed to
    -- KullThranUI in nap (the attribution bug we fixed). They are built by
    -- RebuildRosterEvents from PLAYER_ENTERING_WORLD / GROUP_ROSTER_UPDATE,
    -- which fire through our own event frame (PartyFrames context).

    C_Timer.After(0, function()
        self:ApplyCurrentSpecProfile()
        self:EnforceSinglePartyFrameSystem()
        self:RefreshWorldRosterIfChanged(nil, false)
    end)
    C_Timer.After(1, function()
        self:EnforceSinglePartyFrameSystem()
    end)
end

function Mod:OnPlayerFlagsChanged()
    self:RefreshAllIndicators()
end

function Mod:OnDisable()
    if ns.PF_EventFrame then ns.PF_EventFrame:UnregisterAllEvents() end
    if ns.PF_DurationDriver then ns.PF_DurationDriver:Hide() end
    if ns.PF_AuraFlushDriver then ns.PF_AuraFlushDriver:Hide() end
    for _, frame in pairs(self._rosterFrames or {}) do
        for _, event in ipairs(ns.PF_RosterUnitEvents or {}) do
            frame:UnregisterEvent(event)
        end
    end
    -- The per-unit events were just dropped: forget the registered set so the
    -- next RebuildRosterEvents after a live re-enable registers every unit again.
    Mod._rosterUnits = nil
    self:HideFramesForDisable()
end

-- Unit frames are secure: they cannot be hidden in combat. Fade the containers
-- now and hide everything once combat ends (unless re-enabled meanwhile; the
-- next layout restores the alpha).
function Mod:HideFramesForDisable()
    if InCombatLockdown and InCombatLockdown() then
        for _, mode in ipairs(MODE_ORDER) do
            local container = self.containers and self.containers[mode]
            if container then container:SetAlpha(0) end
            local ownContainer = self.ownGroupContainers and self.ownGroupContainers[mode]
            if ownContainer then ownContainer:SetAlpha(0) end
        end
        ns.PF_DisableDeferFrame = ns.PF_DisableDeferFrame or CreateFrame("Frame")
        ns.PF_DisableDeferFrame:SetScript("OnEvent", function(deferFrame)
            deferFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if not Mod:IsEnabled() then Mod:HideFramesForDisable() end
        end)
        ns.PF_DisableDeferFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
            if frame and frame.Hide then frame:Hide() end
        end
        for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
            if frame and frame.Hide then frame:Hide() end
        end
        -- Hidden now, so a combat fade can be undone for the next enable.
        local container = self.containers and self.containers[mode]
        if container and container.Hide then container:Hide(); container:SetAlpha(1) end
        local ownContainer = self.ownGroupContainers and self.ownGroupContainers[mode]
        if ownContainer and ownContainer.Hide then ownContainer:Hide(); ownContainer:SetAlpha(1) end
    end
end

-- EnsureDB walks every default of every mode (several hundred keys). The two
-- getters below used to run it on each read, about ten times per frame paint,
-- so a raid repaint spent most of its time there. The pass is only needed
-- again when the profile or one of its mode tables was replaced, or a setting
-- was cleared; layout and profile changes still call EnsureDB themselves.
function Mod:EnsureDBOnce(mode)
    local ready = self._ktDBReady
    local root = KT.db.profile.partyFrames
    mode = mode or "party"
    if ready and root and ready.root == root and self.db == root
        and root[mode] ~= nil and ready[mode] == root[mode] then
        return
    end
    self:EnsureDB()
    ready = ready or {}
    ready.root = self.db
    for _, name in ipairs(MODE_ORDER) do ready[name] = self.db[name] end
    self._ktDBReady = ready
end

function Mod:GetModeDB(mode)
    mode = NormalizeMode(mode)
    self:EnsureDBOnce(mode)
    return self.db[mode]
end

function Mod:UpdateFrameRange(frame, updateAurasOnChange)
    if not (frame and frame.unit) or frame.fakeUnit then return true end
    if frame._portraitModelActive then ns.PF_Portrait.RefreshModel(frame) end
    if SafeUnitBoolean(UnitIsDeadOrGhost, frame.unit) or SafeUnitBoolean(UnitIsConnected, frame.unit) == false then
        return true
    end
    local db = self:GetModeDB(frame.mode or "party")
    if not db or db.rangeFadeEnabled == false then
        frame._ktInRange = true
        frame._ktOutOfRange = false
        frame:SetAlpha(1)
        return true
    end

    local inRange = SafeUnitInRange(frame.unit)
    local isSecret = IsSecretValue(inRange) or IsSecretValue(frame._ktInRange)
    local changed = isSecret or frame._ktInRange == nil or frame._ktInRange ~= inRange
    if changed then
        local wasOut = frame._ktOutOfRange == true
        frame._ktInRange = inRange
        if not IsSecretValue(inRange) then
            frame._ktOutOfRange = inRange == false
            if frame._ktOutOfRange then
                -- Out of range: aura data is unavailable, so the engine stops
                -- delivering UNIT_AURA and the AuraContainer would keep the stale
                -- buttons from the previous occupant of this frame (duplicate-looking
                -- debuffs on out-of-sight raid frames). Unbind so the engine drops
                -- them; rebind when the unit comes back into range.
                if ns.PF_UnbindAuraContainers then ns.PF_UnbindAuraContainers(frame) end
            elseif wasOut then
                if ns.PF_BindAuraContainers then ns.PF_BindAuraContainers(frame, frame.unit) end
                -- Unbinding also hid the containers: show them again now, not
                -- at the next full repaint of the member.
                if frame.ktAuraContainers and ns.PF_UpdateAuraContainers then
                    ns.PF_UpdateAuraContainers(frame, db)
                end
                if self.auraCache then
                    self.auraCache[frame.unit] = nil
                end
            end
        else
            frame._ktOutOfRange = false
        end
        if updateAurasOnChange then
            self:UpdateFrameAuras(frame)
        end
    end

    ApplyFrameRangeAlpha(frame, inRange, db.rangeFadeAlpha)
    if not IsSecretValue(inRange) and inRange == true and SafeUnitBoolean(UnitIsAFK, frame.unit) then
        frame:SetAlpha(0.80)
    end
    return inRange
end

-- Pools of other modes keep their unit tokens while their container is hidden
-- (the raid pool names raid1..25 inside a 40-man raid, the party pool names
-- the subgroup). Painting them again for every event of the visible pool is
-- wasted work: HideRosterMode forgets their occupants, so the whole pool is
-- painted when it returns.
function Mod:IsPoolHidden(mode)
    local container = self.containers and self.containers[mode or "party"]
    return container ~= nil and container._ktPoolHidden == true
end

function Mod:IsFrameLive(frame)
    return frame ~= nil and frame:IsShown() and not self:IsPoolHidden(frame.mode)
end

function Mod:RefreshRangeAll()
    if not self.frames then return end
    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs(not self:IsPoolHidden(mode) and self.frames[mode] or {}) do
            if frame:IsShown() and frame.unit and not frame.fakeUnit then
                self:UpdateFrameRange(frame, true)
            end
        end
    end
    for _, mode in ipairs({ "raid", "raid40" }) do
        for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
            if frame:IsShown() and frame.unit and not frame.fakeUnit then
                self:UpdateFrameRange(frame, true)
            end
        end
    end
end

function Mod:OnUnitRange(_, unit, forceReseed)
    if not unit then return end
    -- SetFrameUnit keeps this index current for every live/duplicate frame.
    -- Walking every mode here made a single range event inspect the whole
    -- party/raid frame pool, so dispatch directly from unit -> button.
    -- dispatch model.
    local frames = self._auraUnitFrames and self._auraUnitFrames[unit]
    if not frames then return end
    for i = 1, #frames do
        local frame = frames[i]
        if self:IsFrameLive(frame) then
            if forceReseed then frame._ktInRange = nil end
            self:UpdateFrameRange(frame, true)
        end
    end
end

function Mod:GetLayoutConfig(mode)
    return self:GetModeDB(mode)
end

function Mod:GetConfigValue(mode, key, fallback)
    local db = self:GetModeDB(mode)
    if db and db[key] ~= nil then
        return db[key]
    end
    return fallback
end

function Mod:SetConfigValue(mode, key, value)
    local db = self:GetModeDB(mode)
    if not db then return false end
    db[key] = value
    if value == nil then self._ktDBReady = nil end
    self.auraCache = {}
    local ok, reason = self:ApplyLayout(mode)
    -- Dispel/aura toggles are not secure layout: apply them right away in combat too,
    -- instead of waiting for the deferred layout.
    if not ok and reason == "combat" and type(key) == "string"
        and (key == "showDispelOverlay" or key:find("^dispel")) then
        for _, frame in ipairs((self.frames and self.frames[NormalizeMode(mode)]) or {}) do
            if frame and frame.unit and frame:IsShown() then
                pcall(function()
                    if ns.PF_UpdateAuraContainers then ns.PF_UpdateAuraContainers(frame, db) end
                    self:UpdateFrameAuras(frame)
                end)
            end
        end
    end
    return ok, reason
end

function Mod:HideBlizzardPartyFrames()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingExternalFrameHide = true
        return
    end

    SafeHideManagedFrame(_G.PartyFrame)

    for i = 1, 5 do
        SafeHideManagedFrame(_G["PartyMemberFrame" .. i])
        SafeHideManagedFrame(_G["PartyMemberFrame" .. i .. "PetFrame"])
        SafeHideManagedFrame(_G["PartyMemberFrame" .. i .. "BuffFrame"])
        SafeHideManagedFrame(_G["PartyMemberFrame" .. i .. "DebuffFrame"])
        SafeHideManagedFrame(_G["CompactPartyFrameMember" .. i])
        SafeHideManagedFrame(_G["ArenaEnemyFrame" .. i])
    end

    SafeHideManagedFrame(_G.ArenaEnemyFrames)
    SafeHideManagedFrame(_G.ArenaEnemyFramesContainer)
    SafeHideManagedFrame(_G.CompactArenaFrame)
    -- Retail stores the allied arena buttons in a child array. Suppress each
    -- fixed slot without iterating the Blizzard-owned collection.
    local compactArenaMembers = _G.CompactArenaFrame and _G.CompactArenaFrame.memberUnitFrames
    local canReadCompactArenaMembers = compactArenaMembers ~= nil
    if canReadCompactArenaMembers and issecrettable then
        local ok, secret = pcall(issecrettable, compactArenaMembers)
        canReadCompactArenaMembers = ok and not secret
    end
    if canReadCompactArenaMembers then
        for i = 1, 5 do
            local ok, member = pcall(function() return compactArenaMembers[i] end)
            if ok then SafeHideManagedFrame(member) end
        end
    end

    SafeHideManagedFrame(_G.CompactPartyFrame)
    if _G.CompactPartyFrame then
        SafeHideManagedFrame(_G.CompactPartyFrame.title)
        SafeHideManagedFrame(_G.CompactPartyFrame.borderFrame)
        SafeHideManagedFrame(_G.CompactPartyFrame.dropdown)
        SafeHideManagedFrame(_G.CompactPartyFrame.menuButton)
    end

    SafeHideManagedFrame(_G.CompactRaidFrameContainer)
    if _G.CompactRaidFrameContainer and _G.CompactRaidFrameContainer.SetScale and not (InCombatLockdown and InCombatLockdown()) then
        pcall(_G.CompactRaidFrameContainer.SetScale, _G.CompactRaidFrameContainer, 0.001)
    end
    for i = 1, 40 do
        SafeHideManagedFrame(_G["CompactRaidFrame" .. i])
    end
    for group = 1, 8 do
        SafeHideManagedFrame(_G["CompactRaidGroup" .. group])
        for member = 1, 5 do
            SafeHideManagedFrame(_G["CompactRaidGroup" .. group .. "Member" .. member])
        end
    end
end

function Mod:HideLegacyKUIUnitFramesParty()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingExternalFrameHide = true
        return
    end

    for i = 1, 4 do
        SafeHideManagedFrame(_G["KullThranUI_UF_Party" .. i])
    end
end

function Mod:EnforceSinglePartyFrameSystem()
    if not (self.db and self.db.enable ~= false) then return end
    self:HideBlizzardPartyFrames()
    self:HideLegacyKUIUnitFramesParty()
end

function Mod:GetRootConfigValue(key, fallback)
    self:EnsureDBOnce()
    if self.db[key] ~= nil then
        return self.db[key]
    end
    return fallback
end

function Mod:SetRootConfigValue(key, value)
    self:EnsureDB()
    self.db[key] = value
    if value == nil then self._ktDBReady = nil end
    if key == "autoProfileBySpec" and value then
        return self:ApplyCurrentSpecProfile(true)
    end
    if key == "showPvPIcon" then
        self:RefreshAllIndicators()
    elseif key == "showCharacterLevel" or key == "levelFont" or key == "levelFontSize"
        or key == "levelFontOutline" or key == "levelColor" or key == "levelX" or key == "levelY" then
        self:RefreshAll()
    end
    return true
end

local function CopyPresetSection(src, dst)
    if not (src and dst) then return end
    for key, value in pairs(src) do
        if type(value) == "table" then
            dst[key] = dst[key] or {}
            CopyPresetSection(value, dst[key])
        else
            dst[key] = value
        end
    end
end

function Mod:GetPresetDefinitions()
    return PROFILE_PRESETS
end

function Mod:GetPlayerSpecs()
    local specs = {}
    if not (_G.GetNumSpecializations and GetSpecializationInfo) then return specs end
    local count = _G.GetNumSpecializations(false, false) or 0
    for i = 1, count do
        local info = GetSpecInfo(i)
        if info then
            specs[#specs + 1] = info
        end
    end
    return specs
end

function Mod:GetCurrentSpecInfo()
    if not _G.GetSpecialization then return nil end
    return GetSpecInfo(_G.GetSpecialization())
end

function Mod:GetSpecProfileAssignment(specID)
    self:EnsureDB()
    specID = tonumber(specID)
    if not specID then return PF_STATIC.profileAuto end
    local value = self.db.specProfiles and self.db.specProfiles[specID]
    if value == "dps_tank" or value == "heal" then
        return value
    end
    return PF_STATIC.profileAuto
end

function Mod:SetSpecProfileAssignment(specID, presetKey)
    self:EnsureDB()
    specID = tonumber(specID)
    if not specID then return false end
    self.db.specProfiles = self.db.specProfiles or {}
    if presetKey == "dps_tank" or presetKey == "heal" then
        self.db.specProfiles[specID] = presetKey
    else
        self.db.specProfiles[specID] = nil
    end
    local current = self:GetCurrentSpecInfo()
    if current and current.id == specID and self.db.autoProfileBySpec ~= false then
        return self:ApplyCurrentSpecProfile(true)
    end
    return true
end

function Mod:ResolveSpecProfile(specInfo)
    if not specInfo then return self.db and self.db.activePreset or "dps_tank" end
    local assigned = self:GetSpecProfileAssignment(specInfo.id)
    if assigned ~= PF_STATIC.profileAuto then
        return assigned
    end
    return GetAutoProfileForSpec(specInfo.id, specInfo.role)
end

function Mod:ApplyCurrentSpecProfile(force)
    self:EnsureDB()
    if self.db.autoProfileBySpec == false then return true end
    local specInfo = self:GetCurrentSpecInfo()
    if not specInfo then return true end
    local presetKey = self:ResolveSpecProfile(specInfo)
    if not force and self.db.activePreset == presetKey then
        self._lastSpecProfileID = specInfo.id
        return true
    end
    self._lastSpecProfileID = specInfo.id
    return self:ApplyPreset(presetKey, true)
end

function Mod:ApplyPreset(presetKey, fromSpecAuto)
    local preset = PROFILE_PRESETS[presetKey]
    if not preset then return false, "missing" end
    if InCombatLockdown and InCombatLockdown() then
        self.pendingPresetKey = presetKey
        return false, "combat"
    end

    self:EnsureDB()
    for _, mode in ipairs(MODE_ORDER) do
        CopyPresetSection(preset[mode] or (mode == "raid40" and preset.raid), self.db[mode])
        if mode == "raid40" then
            self.db[mode].raidTestFrameCount = 40
        end
    end
    self.db.profilePositions = self.db.profilePositions or {}
    if self.db.profilePositions[presetKey] then
        CopyPositions(self.db.profilePositions[presetKey], self.db.positions)
    else
        CopyPositions(preset.positions, self.db.positions)
        self.db.profilePositions[presetKey] = {}
        CopyPositions(self.db.positions, self.db.profilePositions[presetKey])
    end
    self.db.activePreset = presetKey
    if not fromSpecAuto then
        self._lastSpecProfileID = nil
    end
    self:RefreshAll()
    return true
end

function Mod:CreateContainers()
    for _, mode in ipairs(MODE_ORDER) do
        if not self.containers[mode] then
            local name = "KUIPartyFrames" .. mode:gsub("^%l", string.upper) .. "Container"
            local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
            frame:SetSize(260, 120)
            frame:SetClampedToScreen(true)
            frame:Hide()
            self.containers[mode] = frame
            self:ApplyPosition(mode)
        end
    end
    self.ownGroupContainers = self.ownGroupContainers or {}
    for _, mode in ipairs({ "raid", "raid40" }) do
        if not self.ownGroupContainers[mode] then
            local name = "KUIPartyFrames" .. mode:gsub("^%l", string.upper) .. "OwnGroupContainer"
            local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
            frame:SetSize(120, 260)
            frame:SetClampedToScreen(true)
            frame:Hide()
            self.ownGroupContainers[mode] = frame
            self:ApplyOwnGroupPosition(mode)
        end
    end
end

local function CreateAuraIcon(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(18, 18)
    if parent and parent.GetFrameLevel then
        holder:SetFrameLevel((parent:GetFrameLevel() or 0) + 5)
    end
    holder.bg = holder:CreateTexture(nil, "BACKGROUND")
    holder.bg:SetAllPoints()
    holder.bg:SetColorTexture(0, 0, 0, 0.86)
    holder.icon = holder:CreateTexture(nil, "ARTWORK")
    holder.icon:SetPoint("TOPLEFT", 2, -2)
    holder.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    holder.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.cooldown = CreateFrame("Cooldown", nil, holder, "CooldownFrameTemplate")
    holder.cooldown:SetAllPoints(holder.icon)
    holder.cooldown.noCooldownCount = true
    holder.cooldown.noOCC = true
    holder.cooldown.noCooldownText = true
    holder.cooldown:SetDrawEdge(false)
    holder.cooldown:SetDrawSwipe(true)
    holder.cooldown:SetReverse(true)
    if holder.cooldown.SetHideCountdownNumbers then
        holder.cooldown:SetHideCountdownNumbers(true)
    end
    holder.cooldown:Hide()
    holder.duration = holder.cooldown:CreateFontString(nil, "OVERLAY")
    holder.duration:SetFont(ResolveFontPath(), 9, "OUTLINE")
    holder.duration:SetPoint("CENTER", holder, "CENTER", 0, 0)
    holder.duration:SetTextColor(1, 1, 1, 1)
    holder.duration:SetShadowColor(0, 0, 0, 1)
    holder.duration:SetShadowOffset(1, -1)
    holder.duration:Hide()
    holder.count = holder.cooldown:CreateFontString(nil, "OVERLAY")
    holder.count:SetFont(ResolveFontPath(), 11, "OUTLINE")
    holder.count:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -1, -1)
    holder.count:SetTextColor(1, 1, 1, 1)
    holder.count:SetShadowColor(0, 0, 0, 1)
    holder.count:SetShadowOffset(1, -1)
    -- OnUpdate removed, handled by centralized ticker
    local top = holder:CreateTexture(nil, "OVERLAY")
    top:SetTexture([[Interface\Buttons\WHITE8X8]])
    top:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    top:SetPoint("BOTTOMRIGHT", holder, "TOPRIGHT", 0, -2)

    local bottom = holder:CreateTexture(nil, "OVERLAY")
    bottom:SetTexture([[Interface\Buttons\WHITE8X8]])
    bottom:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 0, 2)

    local left = holder:CreateTexture(nil, "OVERLAY")
    left:SetTexture([[Interface\Buttons\WHITE8X8]])
    left:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -2)
    left:SetPoint("BOTTOMRIGHT", holder, "BOTTOMLEFT", 2, 2)

    local right = holder:CreateTexture(nil, "OVERLAY")
    right:SetTexture([[Interface\Buttons\WHITE8X8]])
    right:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -2)
    right:SetPoint("BOTTOMLEFT", holder, "BOTTOMRIGHT", -2, 2)

    holder.border = { top, bottom, left, right }
    holder:Hide()
    return holder
end

local function CreateDispelFrameBorder(parent)
    local border = {}
    for i = 1, 4 do
        border[i] = parent:CreateTexture(nil, "OVERLAY", nil, 7)
        border[i]:SetColorTexture(0, 0, 0, 0)
        border[i]:Hide()
    end
    border[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    border[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    border[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    border[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    border[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    border[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    border[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    border[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    border.gradientTop = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    border.gradientTop:SetTexture(PF_STATIC.whiteTexture)
    border.gradientTop:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    border.gradientTop:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    border.gradientTop:Hide()
    border.gradientBottom = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    border.gradientBottom:SetTexture(PF_STATIC.whiteTexture)
    border.gradientBottom:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    border.gradientBottom:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    border.gradientBottom:Hide()
    border.gradientLeft = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    border.gradientLeft:SetTexture(PF_STATIC.whiteTexture)
    border.gradientLeft:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    border.gradientLeft:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    border.gradientLeft:Hide()
    border.gradientRight = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    border.gradientRight:SetTexture(PF_STATIC.whiteTexture)
    border.gradientRight:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    border.gradientRight:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    border.gradientRight:Hide()
    return border
end

local function CreateOverlayIcon(parent, size)
    local holder = CreateFrame("Frame", nil, parent)
    if parent then holder:SetFrameStrata(parent:GetFrameStrata()) end
    holder:SetSize(size or 16, size or 16)
    if parent and parent.GetFrameLevel then
        holder:SetFrameLevel((parent:GetFrameLevel() or 0) + 20)
    end
    holder.texture = holder:CreateTexture(nil, "OVERLAY")
    holder.texture:SetAllPoints()
    holder:Hide()
    return holder
end

local function SetBlizzardRoleIconCoords(texture, role)
    if not texture then return end
    local coords = PF_STATIC.roleCoords[role]
    if coords then
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    else
        texture:SetTexCoord(0, 1, 0, 1)
    end
end

local function Clamp01(value, fallback)
    value = tonumber(value)
    if value == nil then return fallback end
    if IsSecretValue(value) then return fallback end
    if value < 0 then return 0 end
    if value > 1 then return 1 end
    return value
end

local function ResetReusableTexture(texture, alpha)
    if not texture then return end
    if texture.SetTexture then texture:SetTexture(PF_STATIC.whiteTexture) end
    if texture.SetTexCoord then texture:SetTexCoord(0, 1, 0, 1) end
    if texture.SetBlendMode then texture:SetBlendMode("BLEND") end
    if texture.SetVertexColor then texture:SetVertexColor(1, 1, 1, alpha == nil and 1 or alpha) end
end

local function HideDispelTexture(texture)
    if not texture then return end
    ResetReusableTexture(texture, 0)
    texture:Hide()
end

local function HideDispelFrameBorder(border)
    if not border then return end
    for _, edge in ipairs(border) do
        if edge then
            edge:SetColorTexture(0, 0, 0, 0)
            edge:Hide()
        end
    end
    HideDispelTexture(border.gradientTop)
    HideDispelTexture(border.gradientBottom)
    HideDispelTexture(border.gradientLeft)
    HideDispelTexture(border.gradientRight)
end

local function SetDispelFrameBorder(frame, color, alpha, thickness, gradientAlpha, gradientSize)
    local border = frame and frame.dispelBorder
    if not border then return end
    if not color then
        HideDispelFrameBorder(border)
        return
    end
    
    thickness = math.max(1, math.min(4, tonumber(thickness) or 2))
    alpha = math.max(0, math.min(1, tonumber(alpha) or 1.0))
    gradientAlpha = math.max(0, math.min(1, tonumber(gradientAlpha) or 1.0))
    gradientSize = math.max(0.12, math.min(0.60, tonumber(gradientSize) or 0.5))
    
    -- Extract color dynamically without touching secret values
    local function SafeSetColor(tex, colorObj, overrideAlpha)
        if colorObj.GetRGBA then
            local r, g, b, a = colorObj:GetRGBA()
            if overrideAlpha ~= nil then
                tex:SetVertexColor(r, g, b, overrideAlpha)
            else
                tex:SetVertexColor(r, g, b, a)
            end
        else
            tex:SetVertexColor(colorObj.r or 1, colorObj.g or 1, colorObj.b or 1, overrideAlpha or colorObj.a or 1)
        end
    end
    
    border[1]:SetHeight(thickness)
    border[2]:SetHeight(thickness)
    border[3]:SetWidth(thickness)
    border[4]:SetWidth(thickness)
    for _, edge in ipairs(border) do
        edge:SetTexture("Interface\\Buttons\\WHITE8X8")
        SafeSetColor(edge, color, alpha)
        edge:Show()
    end
    
    local width = tonumber(frame._layoutWidth) or 1
    local height = tonumber(frame._layoutHeight) or 1
    local edgeH = math.max(thickness + 3, math.floor(height * gradientSize))
    local edgeW = math.max(thickness + 3, math.floor(width * gradientSize))
    local fadeAlpha = math.min(gradientAlpha, alpha * 0.9)
    
    if border.gradientTop then
        border.gradientTop:SetTexture("Interface\\AddOns\\KullThranUI\\Media\\DF_Gradient_V")
        border.gradientTop:SetHeight(edgeH)
        SafeSetColor(border.gradientTop, color, fadeAlpha)
        border.gradientTop:SetBlendMode("BLEND")
        border.gradientTop:Show()
    end
    if border.gradientBottom then
        border.gradientBottom:SetTexture("Interface\\AddOns\\KullThranUI\\Media\\DF_Gradient_V_Rev")
        border.gradientBottom:SetHeight(edgeH)
        SafeSetColor(border.gradientBottom, color, fadeAlpha)
        border.gradientBottom:SetBlendMode("BLEND")
        border.gradientBottom:Show()
    end
    if border.gradientLeft then
        border.gradientLeft:SetTexture("Interface\\AddOns\\KullThranUI\\Media\\DF_Gradient_H")
        border.gradientLeft:SetWidth(edgeW)
        SafeSetColor(border.gradientLeft, color, fadeAlpha)
        border.gradientLeft:SetBlendMode("BLEND")
        border.gradientLeft:Show()
    end
    if border.gradientRight then
        border.gradientRight:SetTexture("Interface\\AddOns\\KullThranUI\\Media\\DF_Gradient_H_Rev")
        border.gradientRight:SetWidth(edgeW)
        SafeSetColor(border.gradientRight, color, fadeAlpha)
        border.gradientRight:SetBlendMode("BLEND")
        border.gradientRight:Show()
    end
end

local function GetDispelColorCurve(alpha)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum and Enum.LuaCurveType and CreateColor) then
        return nil
    end
    alpha = tonumber(alpha) or 1
    local key = string.format("%.2f", alpha)
    if dispelColorCurves[key] then
        return dispelColorCurves[key]
    end
    local curve = C_CurveUtil.CreateColorCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, CreateColor(0, 0, 0, 0))
    for name, enumValue in pairs(DISPEL_ENUM_BY_NAME) do
        local c = DISPEL_COLORS[name]
        if c then
            curve:AddPoint(enumValue, CreateColor(c.r, c.g, c.b, alpha))
        end
    end
    dispelColorCurves[key] = curve
    return curve
end

local function GetAuraDispelColor(unit, auraInstanceID, alpha)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDispelTypeColor and unit and auraInstanceID) then
        return nil
    end
    local curve = GetDispelColorCurve(alpha)
    if not curve then return nil end
    local ok, color = pcall(C_UnitAuras.GetAuraDispelTypeColor, unit, auraInstanceID, curve)
    if ok and color then
        return color
    end
    return nil
end

ns.PF_Portrait.GetClassToken = function(unit, fakeData)
    if fakeData and type(fakeData.class) == "string" then
        return fakeData.class
    end
    if not (unit and UnitClass) then return nil end
    local ok, _, classToken = pcall(UnitClass, unit)
    return ok and type(classToken) == "string" and classToken or nil
end

ns.PF_Portrait.GetMetrics = function(db, height)
    db = db or {}
    local style = db.portraitStyle or "circular"
    local show = db.showPortrait == true and style ~= "none"
    local side = db.portraitSide == "right" and "right" or "left"
    local size = math.max(16, (tonumber(height) or 40) + (tonumber(db.portraitSize) or 0))
    if style == "circular" or style == "detached" then size = size + 10 end
    local overlap = style == "circular" and (size * 0.5) or 0
    local inset = style == "attached" and size or 0
    return {
        show = show,
        style = style,
        side = side,
        size = size,
        overlap = overlap,
        inset = inset,
        x = tonumber(db.portraitX) or 0,
        y = tonumber(db.portraitY) or 0,
        facing = db.portraitFacing == "flipped" and "flipped" or "normal",
    }
end

ns.PF_Portrait.ApplyClassTexture = function(texture, classToken)
    local coords = classToken and ns.PF_Portrait.classCoords[classToken]
    if not (texture and coords) then return false end
    texture:SetTexture(ns.PF_Portrait.classTexture)
    texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    return true
end

ns.PF_Portrait.Point = function(region, point, relativeTo, relativePoint, x, y)
    if KT.PP and KT.PP.Point then
        KT.PP.Point(region, point, relativeTo, relativePoint, x, y)
    else
        region:SetPoint(point, relativeTo, relativePoint, x or 0, y or 0)
    end
end

ns.PF_Portrait.Size = function(region, width, height)
    if KT.PP and KT.PP.Size then
        KT.PP.Size(region, width, height)
    else
        region:SetSize(width, height)
    end
end

ns.PF_Portrait.strataAbove = {
    BACKGROUND = "LOW",
    LOW = "MEDIUM",
    MEDIUM = "HIGH",
    HIGH = "DIALOG",
    DIALOG = "FULLSCREEN",
    FULLSCREEN = "FULLSCREEN_DIALOG",
    FULLSCREEN_DIALOG = "TOOLTIP",
    TOOLTIP = "TOOLTIP",
}

ns.PF_Portrait.GetStrataAbove = function(frame)
    local strata = frame and frame.GetFrameStrata and frame:GetFrameStrata() or "MEDIUM"
    return ns.PF_Portrait.strataAbove[strata] or "HIGH"
end

ns.PF_Portrait.GetBorderColor = function(frame, fakeData, db)
    local custom = db and db.portraitBorderColor
    if db and db.portraitBorderUseCustomColor == true and type(custom) == "table" then
        return custom.r or 1, custom.g or 1, custom.b or 1, custom.a or 1
    end

    -- Circular Unit Frames use an opaque class-colored ring. Role-colored
    -- layouts fall back to the final health color, but never inherit its alpha.
    if db and db.colorByClass ~= false then
        local r, g, b
        if fakeData then
            r, g, b = GetTestClassColor(fakeData.class, fakeData.role)
        elseif frame and frame.unit then
            r, g, b = GetClassColor(frame.unit)
        end
        if IsSecretValue(r) then return r, g, b, 1 end
        if type(r) == "number" then return r, g, b, 1 end
    end

    local health = frame and frame.health
    if health and health.GetStatusBarColor then
        local r, g, b = health:GetStatusBarColor()
        if IsSecretValue(r) then return r, g, b, 1 end
        if type(r) == "number" then return r, g, b, 1 end
    end

    if KT.GetStyleAccentRGB then
        local r, g, b = KT:GetStyleAccentRGB()
        return r, g, b, 1
    end
    return KT.C_R or 1, KT.C_G or 0, KT.C_B or 0.3333333333, 1
end

ns.PF_Portrait.UpdateBorder = function(frame, db, fakeData)
    if not (frame and frame.portraitBorder) then return end
    local r, g, b, a = ns.PF_Portrait.GetBorderColor(frame, fakeData, db)
    frame.portraitBorder:SetVertexColor(r, g, b, a)
end

-- 3D portraits use a PlayerModel. The model is only re-applied when something
-- that changes it happens (another unit or character in the slot, a model or
-- portrait event, the unit going offline or out of view). Routine repaints for
-- flags, range or roster updates leave it alone so the idle animation keeps
-- playing instead of restarting.
ns.PF_Portrait.questionMarkModel = "Interface\\Buttons\\TalkToMeQuestionMark.m2"

ns.PF_Portrait.Call = function(object, method, ...)
    local fn = object and object[method]
    if not fn then return false end
    return pcall(fn, object, ...)
end

ns.PF_Portrait.SafeUnitFlag = function(fn, unit)
    if not fn then return true end
    local ok, value = pcall(fn, unit)
    if not ok or IsSecretValue(value) then return true end
    return value and true or false
end

ns.PF_Portrait.IsModelAvailable = function(unit)
    if unit == "player" then return true end
    return ns.PF_Portrait.SafeUnitFlag(_G.UnitIsConnected, unit)
        and ns.PF_Portrait.SafeUnitFlag(_G.UnitIsVisible, unit)
end

ns.PF_Portrait.GetModelGUID = function(unit)
    if not (unit and UnitGUID) then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or IsSecretValue(guid) or type(guid) ~= "string" then return nil end
    return guid
end

-- Zoom, rotation and offsets come from the user's settings; the defaults leave
-- the camera untouched. Positive rotation turns toward the right, mirrored when
-- the portrait faces the other way.
ns.PF_Portrait.GetModelLook = function(db, facing, unit)
    db = db or {}
    local rotation, formZoom, formShift, viewShift = KT.Portrait3DYaw(unit, db.portraitSide == "right" and "right" or "left", nil,
        facing == "flipped", db.portrait3DRotation)
    return {
        zoom = math.max(0.25, (tonumber(db.portrait3DZoom) or 125) / 100) * formZoom,
        rotation = rotation,
        viewShift = viewShift,
        x = (tonumber(db.portrait3DX) or 0) / 100 + formShift,
        y = (tonumber(db.portrait3DY) or 0) / 100,
    }
end

ns.PF_Portrait.ApplyCamera = function(model, look)
    KT.ApplyPortrait3DCamera(model, look and look.rotation or 0,
        look and look.zoom or 1, look and look.x or 0, look and look.y or 0, look and look.viewShift)
end

ns.PF_Portrait.ApplyModel = function(model, unit, force, look)
    local available = ns.PF_Portrait.IsModelAvailable(unit)
    local guid = ns.PF_Portrait.GetModelGUID(unit)
    local guidChanged = guid ~= nil and model._kuiGUID ~= nil and guid ~= model._kuiGUID
    local lookKey = look and (look.zoom .. ":" .. look.rotation .. ":" .. look.x .. ":" .. look.y) or ""
    if not force and not guidChanged and model._kuiUnit == unit and model._kuiAvailable == available
        and model._kuiLook == lookKey then
        return true
    end

    local call = ns.PF_Portrait.Call
    if available then
        call(model, "SetCamDistanceScale", look and (1 / look.zoom) or 1)
        call(model, "SetPortraitZoom", 1)
        call(model, "SetPosition", 0, look and look.x or 0, look and look.y or 0)
        call(model, "ClearModel")
        if not call(model, "SetUnit", unit) then
            model._kuiUnit = nil
            return false
        end
        model._kuiCamLook = look or false
        ns.PF_Portrait.ApplyCamera(model, look)
    else
        model._kuiCamLook = nil
        call(model, "SetCamDistanceScale", 0.25)
        call(model, "SetPortraitZoom", 0)
        call(model, "SetPosition", 0, 0, 0.25)
        call(model, "ClearModel")
        call(model, "SetModel", ns.PF_Portrait.questionMarkModel)
    end
    model._kuiUnit = unit
    model._kuiGUID = guid
    model._kuiAvailable = available
    model._kuiLook = lookKey
    return true
end

-- Models cannot be masked, so a circular portrait shrinks the model until its
-- corners end under the ring, which is drawn above it. Other styles fill the
-- whole portrait slot.
ns.PF_Portrait.AnchorModel = function(button, metrics)
    local model = button.portraitModel
    if not model then return end
    local inset = 0
    if metrics.style == "circular" then
        inset = math.floor(metrics.size * 0.18 + 0.5)
    end
    model:ClearAllPoints()
    ns.PF_Portrait.Point(model, "TOPLEFT", button.portraitFrame, "TOPLEFT", inset, -inset)
    ns.PF_Portrait.Point(model, "BOTTOMRIGHT", button.portraitFrame, "BOTTOMRIGHT", -inset, inset)
end

-- Cheap re-check used by range updates: a member walking into view swaps the
-- placeholder for the real model without waiting for another repaint.
ns.PF_Portrait.RefreshModel = function(frame)
    local model = frame and frame.portraitModel
    if not (model and model:IsShown() and frame.unit and not frame.fakeUnit) then return end
    local db = Mod:GetModeDB(frame.mode or "party")
    ns.PF_Portrait.ApplyModel(model, frame.unit, false, ns.PF_Portrait.GetModelLook(db, db and db.portraitFacing, frame.unit))
end

ns.PF_Portrait.EnsureModel = function(button)
    if button.portraitModel then return button.portraitModel end
    local ok, model = pcall(CreateFrame, "PlayerModel", nil, button.portraitFrame)
    if not ok or not model then return nil end
    model:SetAllPoints(button.portraitFrame)
    model:SetFrameLevel(button.portraitFrame:GetFrameLevel() + 1)
    ns.PF_Portrait.Call(model, "SetCamera", 0)
    model:SetScript("OnModelLoaded", function(self)
        if self._kuiCamLook ~= nil then ns.PF_Portrait.ApplyCamera(self, self._kuiCamLook or nil) end
    end)
    model:Hide()
    button.portraitModel = model
    return model
end

ns.PF_Portrait.SetMask = function(button, style)
    local useMask = style == "circular" or style == "detached"
    if useMask then
        local maskName = style == "circular" and "circle_mask.tga" or "portrait_mask.tga"
        local maskPath = ns.PF_Portrait.media .. maskName
        button._portraitMaskPath = maskPath

        -- Unit Frames inset the masks by one pixel so portrait art cannot leak
        -- through the transparent edge of the border.
        button.portraitMask:ClearAllPoints()
        ns.PF_Portrait.Point(button.portraitMask, "TOPLEFT", button.portraitFrame, "TOPLEFT", 1, -1)
        ns.PF_Portrait.Point(button.portraitMask, "BOTTOMRIGHT", button.portraitFrame, "BOTTOMRIGHT", -1, 1)
        button.portraitMask:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")

        button.portraitClassMask:ClearAllPoints()
        ns.PF_Portrait.Point(button.portraitClassMask, "TOPLEFT", button.portraitFrame, "TOPLEFT", 1, -1)
        ns.PF_Portrait.Point(button.portraitClassMask, "BOTTOMRIGHT", button.portraitFrame, "BOTTOMRIGHT", -1, 1)
        button.portraitClassMask:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")

        if not button._portraitMaskAdded then
            button.portrait:AddMaskTexture(button.portraitMask)
            if button.portraitBG then button.portraitBG:AddMaskTexture(button.portraitMask) end
            button._portraitMaskAdded = true
        end
        if not button._portraitClassMaskAdded then
            button.portraitClass:AddMaskTexture(button.portraitClassMask)
            button._portraitClassMaskAdded = true
        end
    else
        button._portraitMaskPath = nil
        if button._portraitMaskAdded and button.portrait.RemoveMaskTexture then
            button.portrait:RemoveMaskTexture(button.portraitMask)
            if button.portraitBG and button.portraitBG.RemoveMaskTexture then
                button.portraitBG:RemoveMaskTexture(button.portraitMask)
            end
            button._portraitMaskAdded = false
        end
        if button._portraitClassMaskAdded and button.portraitClass.RemoveMaskTexture then
            button.portraitClass:RemoveMaskTexture(button.portraitClassMask)
            button._portraitClassMaskAdded = false
        end
    end
end
function Mod:UpdatePartyPortrait(frame, db, fakeData, forceModel, isRetry)
    local portraitFrame = frame and frame.portraitFrame
    if not portraitFrame then return end
    local metrics = ns.PF_Portrait.GetMetrics(db, frame._layoutHeight)
    local unit = frame.unit
    if not metrics.show or not unit and not fakeData then
        portraitFrame:Hide()
        if frame.portraitModel then frame.portraitModel:Hide() end
        frame._portraitModelActive = nil
        if ns.PF_PortraitAuras then ns.PF_PortraitAuras.Sync(frame, db, false) end
        return
    end

    local mode = db.portraitMode or "2d"
    local classToken = ns.PF_Portrait.GetClassToken(unit, fakeData)
    local portrait = frame.portrait
    local classTexture = frame.portraitClass
    portraitFrame:Show()
    ns.PF_Portrait.SetMask(frame, metrics.style)
    portrait:SetTexCoord(metrics.facing == "flipped" and 1 or 0, metrics.facing == "flipped" and 0 or 1, 0, 1)
    classTexture:SetTexCoord(metrics.facing == "flipped" and 1 or 0, metrics.facing == "flipped" and 0 or 1, 0, 1)
    frame.portraitBorder:SetTexture(ns.PF_Portrait.media .. (metrics.style == "circular" and "circle_border.tga" or "portrait_border.tga"))
    frame.portraitBorder:SetShown(db.portraitBorder ~= false)
    ns.PF_Portrait.UpdateBorder(frame, db, fakeData)

    local show2D, showClass, showModel = false, false, false
    if mode == "class" then
        showClass = ns.PF_Portrait.ApplyClassTexture(classTexture, classToken)
    elseif mode == "3d" then
        -- Test frames have no real unit, so they preview the player's own model.
        local modelUnit = fakeData and "player" or unit
        local model = ns.PF_Portrait.EnsureModel(frame)
        if model then
            ns.PF_Portrait.AnchorModel(frame, metrics)
            local wasShown = model:IsShown()
            model:Show()
            showModel = ns.PF_Portrait.ApplyModel(model, modelUnit, forceModel or not wasShown, ns.PF_Portrait.GetModelLook(db, metrics.facing, modelUnit))
        end
    end
    if not (showClass or showModel) then
        if fakeData then
            showClass = ns.PF_Portrait.ApplyClassTexture(classTexture, classToken)
        elseif unit and _G.SetPortraitTexture then
            show2D = pcall(_G.SetPortraitTexture, portrait, unit)
        end
    end

    portrait:SetShown(show2D)
    classTexture:SetShown(showClass)
    if frame.portraitModel then frame.portraitModel:SetShown(showModel) end
    frame._portraitModelActive = showModel or nil
    if not (show2D or showClass or showModel) then
        portraitFrame:Hide()
    end

    if portraitFrame:IsShown() then
        portrait:ClearAllPoints()
        ns.PF_Portrait.Point(portrait, "TOPLEFT", portraitFrame, "TOPLEFT", 0, 0)
        ns.PF_Portrait.Point(portrait, "BOTTOMRIGHT", portraitFrame, "BOTTOMRIGHT", 0, 0)
        portrait:SetTexCoord(metrics.facing == "flipped" and 1 or 0, metrics.facing == "flipped" and 0 or 1, 0, 1)
        if KT.PP and KT.PP.DisablePixelSnap then KT.PP.DisablePixelSnap(portrait) end

        local classInset = math.floor((portraitFrame:GetHeight() or metrics.size) * 0.08)
        classTexture:ClearAllPoints()
        ns.PF_Portrait.Point(classTexture, "TOPLEFT", portraitFrame, "TOPLEFT", classInset, -classInset)
        ns.PF_Portrait.Point(classTexture, "BOTTOMRIGHT", portraitFrame, "BOTTOMRIGHT", -classInset, classInset)
    end
    if ns.PF_PortraitAuras then ns.PF_PortraitAuras.Sync(frame, db, portraitFrame:IsShown()) end

    -- NPC companions (follower dungeons) report their portrait late and the 2D texture stays
    -- empty until then: look again a few times.
    if not isRetry then frame._portraitRetries = 0 end
    if unit and not fakeData and (frame._portraitRetries or 0) < 4 and _G.UnitIsPlayer
        and not ns.PF_Portrait.SafeUnitFlag(_G.UnitIsPlayer, unit) and C_Timer and C_Timer.After then
        frame._portraitRetries = (frame._portraitRetries or 0) + 1
        C_Timer.After(1, function()
            if frame:IsShown() and frame.unit == unit then
                Mod:UpdatePartyPortrait(frame, Mod:GetModeDB(frame.mode or "party"), nil, true, true)
            end
        end)
    end
end

ns.PF_Portrait.SyncLevels = function(frame)
    local health = frame and frame.health
    local portrait = frame and frame.portraitFrame
    if not (health and portrait and frame.GetFrameLevel) then return end
    -- Same strata as Health; frame levels are re-derived on every refresh
    -- because raising the parent can collapse child levels onto one value.
    -- The KUI style keeps the portrait under the health bar, like the Unit
    -- Frames; the other styles draw it on top.
    local strata = health:GetFrameStrata()
    portrait:SetFrameStrata(strata)
    local top
    -- The portrait auras need a level per tier between the model and the ring.
    local auras = ns.PF_PortraitAuras
    local gap = auras and auras.LevelGap(frame) or 0
    if ns.PF_Portrait.IsBelowHealth() then
        local root = (frame:GetFrameLevel() or 0) + 1
        portrait:SetFrameLevel(root)
        if frame.portraitModel then frame.portraitModel:SetFrameLevel(root + 1) end
        if frame.portraitBorderFrame then frame.portraitBorderFrame:SetFrameLevel(root + 2 + gap) end
        if gap > 0 then auras.Raise(frame, root + 2) end
        local healthLevel = math.max(health:GetFrameLevel() or 0, root + 3 + gap)
        health:SetFrameLevel(healthLevel)
        if frame.absorb then frame.absorb:SetFrameLevel(healthLevel + 2) end
        top = healthLevel + 2
    else
        local base = math.max(health:GetFrameLevel() or 0, (frame:GetFrameLevel() or 0) + 1)
        if frame.absorb and frame.absorb.GetFrameLevel then
            base = math.max(base, frame.absorb:GetFrameLevel() or 0)
        end
        portrait:SetFrameLevel(base + 4)
        if frame.portraitModel then frame.portraitModel:SetFrameLevel(base + 5) end
        if frame.portraitBorderFrame then frame.portraitBorderFrame:SetFrameLevel(base + 7 + gap) end
        if gap > 0 then auras.Raise(frame, base + 6) end
        top = base + 7 + gap
    end
    if frame.overlayFrame then
        frame.overlayFrame:SetFrameStrata(strata)
        frame.overlayFrame:SetFrameLevel(top + 1)
    end
    if frame.auraFrame and frame.auraFrame.GetFrameLevel then
        frame.auraFrame:SetFrameLevel(math.max(frame.auraFrame:GetFrameLevel() or 0, top + 3))
    end
    -- A circular portrait overlaps the frame border on its own side: leave that
    -- edge out so the border does not cut across the portrait.
    local borderFrame = frame.borderKT
    if borderFrame and borderFrame._edges then
        local edge = frame._portraitCircular and (frame._portraitSide == "right" and 4 or 3) or nil
        for i = 3, 4 do
            if borderFrame._edges[i] then borderFrame._edges[i]:SetShown(i ~= edge) end
        end
    end
end

ns.PF_Portrait.IsBelowHealth = function()
    local vt = KT and KT.VisualThemes
    if not (vt and vt.GetRenderedTheme) then return true end
    local ok, theme = pcall(vt.GetRenderedTheme, vt)
    return not ok or theme == nil or theme == "kui"
end

-- With a portrait shown, the level sits on the portrait's lower edge and the
-- PvP badge moves outside the portrait instead of covering it.
ns.PF_Portrait.PlaceBadges = function(frame, opts)
    local portrait = frame and frame.portraitFrame
    if not portrait then return end
    opts = opts or {}
    local shown = frame._portraitShown
    if shown == nil then shown = portrait:IsShown() end
    local level = frame.levelText
    local levelAuto = opts.levelAnchor == nil or opts.levelAnchor == "AUTO"
    if level then
        level:SetJustifyH(shown and levelAuto and "CENTER" or "LEFT")
    end
    if not shown then return end
    if level and levelAuto then
        level:ClearAllPoints()
        level:SetPoint("BOTTOM", portrait, "BOTTOM",
            (tonumber(opts.levelX) or 3) - 3, (tonumber(opts.levelY) or 1) - 1)
    end
    local pvp = frame.pvpIcon
    local side = opts.side or frame._portraitSide
    if pvp and side ~= "right" and (opts.pvpAnchor == nil or opts.pvpAnchor == "AUTO") then
        pvp:ClearAllPoints()
        pvp:SetPoint("RIGHT", portrait, "LEFT", tonumber(opts.pvpX) or -2, tonumber(opts.pvpY) or 0)
    end
end

ns.PF_Portrait.ApplyLayout = function(frame, db, width, height, padding)
    local metrics = ns.PF_Portrait.GetMetrics(db, height)
    frame._portraitLeftInset = metrics.show and metrics.side == "left" and metrics.inset or 0
    frame._portraitRightInset = metrics.show and metrics.side == "right" and metrics.inset or 0
    frame._portraitShown = metrics.show
    if not (frame.portraitFrame and metrics.show) then
        if frame.portraitFrame then frame.portraitFrame:Hide() end
        return
    end

    ns.PF_Portrait.Size(frame.portraitFrame, metrics.size, metrics.size)
    frame.portraitFrame:ClearAllPoints()
    local overlap = math.max(0, (frame.portraitFrame:GetWidth() or metrics.size) * 0.5)
    if metrics.style == "attached" then
        if metrics.side == "right" then
            ns.PF_Portrait.Point(frame.portraitFrame, "TOPRIGHT", frame, "TOPRIGHT", -padding + metrics.x, -padding + metrics.y)
        else
            ns.PF_Portrait.Point(frame.portraitFrame, "TOPLEFT", frame, "TOPLEFT", padding + metrics.x, -padding + metrics.y)
        end
    elseif metrics.style == "circular" then
        if metrics.side == "right" then
            ns.PF_Portrait.Point(frame.portraitFrame, "LEFT", frame.health, "RIGHT", -overlap + metrics.x, metrics.y)
        else
            ns.PF_Portrait.Point(frame.portraitFrame, "RIGHT", frame.health, "LEFT", overlap + metrics.x, metrics.y)
        end
    elseif metrics.side == "right" then
        ns.PF_Portrait.Point(frame.portraitFrame, "LEFT", frame.health, "RIGHT", 4 + metrics.x, metrics.y)
    else
        ns.PF_Portrait.Point(frame.portraitFrame, "RIGHT", frame.health, "LEFT", -4 + metrics.x, metrics.y)
    end
    frame._portraitSide = metrics.side
    frame._portraitCircular = metrics.show and metrics.style == "circular" or nil
    ns.PF_Portrait.SyncLevels(frame)
end

function Mod:CreateUnitButton(parent, name)
    local button = CreateFrame("Button", name, parent, "SecureUnitButtonTemplate")
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("*type1", "target")
    button:SetAttribute("type1", "target")
    button:SetAttribute("*type2", "togglemenu")
    button:SetAttribute("type2", "togglemenu")
    button:SetHighlightTexture("")
    button:EnableMouse(true)
    button._ktPartyFrame = true

    if KT.AddBackdrop then
        KT:AddBackdrop(button, 0.03, 0.035, 0.045, 0.95)
    end
    if KT.AddBorder then
        KT:AddBorder(button, 0, 0, 0, 1)
    end

    button.portraitFrame = CreateFrame("Frame", nil, button)
    button.portraitFrame:SetFrameStrata("MEDIUM")
    button.portraitFrame:SetFrameLevel(50)
    button.portraitFrame:EnableMouse(false)
    if button.portraitFrame.SetIgnoreParentAlpha then
        button.portraitFrame:SetIgnoreParentAlpha(false)
    end
    if button.portraitFrame.SetClipsChildren then
        button.portraitFrame:SetClipsChildren(true)
    end
    button.portraitFrame:Hide()
    button.portraitBG = button.portraitFrame:CreateTexture(nil, "BACKGROUND")
    button.portraitBG:SetAllPoints()
    button.portraitBG:SetColorTexture(0.10, 0.10, 0.10, 1)
    button.portrait = button.portraitFrame:CreateTexture(nil, "ARTWORK")
    button.portrait:SetAllPoints()
    button.portrait:SetColorTexture(0.20, 0.20, 0.20, 1)
    button.portraitMask = button.portraitFrame:CreateMaskTexture()
    button.portraitMask:SetTexture(ns.PF_Portrait.media .. "circle_mask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    button.portraitClass = button.portraitFrame:CreateTexture(nil, "ARTWORK")
    button.portraitClassMask = button.portraitFrame:CreateMaskTexture()
    button.portraitClassMask:SetTexture(ns.PF_Portrait.media .. "circle_mask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    button.portraitClass:SetPoint("TOPLEFT", 2, -2)
    button.portraitClass:SetPoint("BOTTOMRIGHT", -2, 2)
    button.portraitClass:SetAlpha(0.8)
    button.portraitClass:Hide()
    -- The ring sits on its own frame above the portrait so it also covers 3D
    -- models, which draw above every texture of the portrait frame.
    button.portraitBorderFrame = CreateFrame("Frame", nil, button.portraitFrame)
    button.portraitBorderFrame:SetAllPoints(button.portraitFrame)
    button.portraitBorderFrame:SetFrameLevel(button.portraitFrame:GetFrameLevel() + 3)
    button.portraitBorder = button.portraitBorderFrame:CreateTexture(nil, "OVERLAY")
    button.portraitBorder:SetTexture(ns.PF_Portrait.media .. "circle_border.tga")
    button.portraitBorder:SetAllPoints()
    button.portraitBorder:Hide()

    button.health = CreateFrame("StatusBar", nil, button)
    button.health:SetPoint("TOPLEFT", 3, -3)
    button.health:SetPoint("TOPRIGHT", -3, -3)
    button.health:SetHeight(34)
    button.health:SetMinMaxValues(0, 1)
    button.health:SetValue(1)
    button.health:SetStatusBarTexture(TEXTURE_FILL)
    button.health.bg = button.health:CreateTexture(nil, "BACKGROUND")
    button.health.bg:SetAllPoints()
    button.health.bg:SetTexture(PF_STATIC.textureBG)
    button.health.bg:SetVertexColor(0.05, 0.05, 0.06, 1)

    button.absorb = CreateFrame("StatusBar", nil, button.health)
    button.absorb:SetMinMaxValues(0, 100)
    button.absorb:SetReverseFill(true)
    button.absorb:SetFrameLevel(button.health:GetFrameLevel() + 2)
    button.absorb:SetStatusBarTexture(TEXTURE_FILL)
    button.absorb:Hide()

    button.power = CreateFrame("StatusBar", nil, button)
    button.power:SetPoint("TOPLEFT", button.health, "BOTTOMLEFT", 0, -2)
    button.power:SetPoint("TOPRIGHT", button.health, "BOTTOMRIGHT", 0, -2)
    button.power:SetHeight(6)
    button.power:SetMinMaxValues(0, 1)
    button.power:SetValue(1)
    button.power:SetStatusBarTexture(TEXTURE_FILL)
    button.power.bg = button.power:CreateTexture(nil, "BACKGROUND")
    button.power.bg:SetAllPoints()
    button.power.bg:SetTexture(PF_STATIC.textureBG)
    button.power.bg:SetVertexColor(0.04, 0.04, 0.05, 1)

    button.overlayFrame = CreateFrame("Frame", nil, button)
    button.overlayFrame:SetAllPoints(button.health)
    button.overlayFrame:SetFrameLevel(button.health:GetFrameLevel() + 5)

    button.dispelOverlay = button.health:CreateTexture(nil, "ARTWORK", nil, 5)
    button.dispelOverlay:SetAllPoints(button.health)
    button.dispelOverlay:SetTexture(PF_STATIC.whiteTexture)
    button.dispelOverlay:SetBlendMode("ADD")
    button.dispelOverlay:Hide()

    button.dispelBorderFrame = CreateFrame("Frame", nil, button)
    button.dispelBorderFrame:SetAllPoints(button)
    button.dispelBorderFrame:SetFrameLevel(button:GetFrameLevel() + 16)
    button.dispelBorder = CreateDispelFrameBorder(button.dispelBorderFrame)

    button.statusIconFrame = CreateFrame("Frame", nil, button)
    button.statusIconFrame:SetAllPoints(button.health)
    button.statusIconFrame:SetFrameLevel(button.dispelBorderFrame:GetFrameLevel() + 2)
    button.statusIcon = button.statusIconFrame:CreateTexture(nil, "OVERLAY", nil, 7)
    button.statusIcon:SetSize(20, 20)
    button.statusIcon:SetPoint("CENTER", button.health, "CENTER", 0, 0)
    button.statusIcon:Hide()

    button.nameText = button.overlayFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.nameText:SetJustifyH("LEFT")
    button.nameText:SetWordWrap(false)
    if button.nameText.SetNonSpaceWrap then button.nameText:SetNonSpaceWrap(false) end
    ApplyTextStyle(button.nameText, DEFAULTS.party, "nameFontSize", 15)

    button.levelText = button.overlayFrame:CreateFontString(nil, "OVERLAY")
    button.levelText:SetJustifyH("LEFT")
    button.levelText:SetWordWrap(false)
    button.levelText:SetWidth(38)
    button.levelText:SetHeight(14)
    ApplyCharacterLevelTextStyle(button.levelText, DEFAULTS, button)
    button.levelText:Hide()

    button.valueText = button.overlayFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    button.valueText:SetJustifyH("RIGHT")
    button.valueText:SetWordWrap(false)
    if button.valueText.SetNonSpaceWrap then button.valueText:SetNonSpaceWrap(false) end
    ApplyTextStyle(button.valueText, DEFAULTS.party, "healthTextFontSize", 12)

    button.roleIcon = button.overlayFrame:CreateTexture(nil, "OVERLAY", nil, 7)
    button.roleIcon:SetSize(18, 18)
    button.roleIcon:Hide()

    button.specIconFrame = CreateFrame('Frame', nil, button, 'BackdropTemplate')
    button.specIconFrame:SetFrameLevel(button:GetFrameLevel() + 2)
    button.specIconFrame:SetFrameStrata(button:GetFrameStrata())
    button.specIconFrame.bg = button.specIconFrame:CreateTexture(nil, 'BACKGROUND')
    button.specIconFrame.bg:SetAllPoints()
    button.specIconFrame.bg:SetColorTexture(0.015, 0.015, 0.02, 0.98)
    button.specIconFrame.icon = button.specIconFrame:CreateTexture(nil, 'ARTWORK')
    button.specIconFrame.icon:SetPoint('TOPLEFT', 2, -2)
    button.specIconFrame.icon:SetPoint('BOTTOMRIGHT', -2, 2)
    if KT.AddBorder then
        KT:AddBorder(button.specIconFrame, 0.85, 0.42, 0.04, 1)
    end
    button.specIconFrame:Hide()

    button.leaderIcon = CreateOverlayIcon(button.overlayFrame, 12)
    button.raidTargetIcon = CreateOverlayIcon(button, 16)
    button.readyCheckIcon = CreateOverlayIcon(button.overlayFrame, 16)
    button.pvpIcon = CreateOverlayIcon(button, 16)

    button.statusText = button.overlayFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.statusText:SetJustifyH("CENTER")
    button.statusText:SetWordWrap(false)
    if button.statusText.SetNonSpaceWrap then button.statusText:SetNonSpaceWrap(false) end
    ApplyTextStyle(button.statusText, DEFAULTS.party, "healthTextFontSize", 12)
    button.statusText:Hide()

    button.auraFrame = CreateFrame("Frame", nil, button)
    button.auraFrame:SetAllPoints(button)
    button.auraFrame:SetFrameLevel(button.overlayFrame:GetFrameLevel() + 2)
    button.auraFrame:SetFrameStrata(button:GetFrameStrata())
    button.buffIcons = {}
    button.debuffIcons = {}
    for i = 1, 5 do
        button.buffIcons[i] = CreateAuraIcon(button.auraFrame)
        button.debuffIcons[i] = CreateAuraIcon(button.auraFrame)
    end

    button.ccIcon = CreateAuraIcon(button.auraFrame)
    button.ccIcon.ccText = button.ccIcon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.ccIcon.ccText:SetPoint("CENTER")
    button.ccIcon.ccText:SetText(LText("CC"))
    button.ccIcon.ccText:SetTextColor(1, 0.20, 0.20, 1)
    button.ccIcon.ccText:SetShadowColor(0, 0, 0, 1)
    button.ccIcon.ccText:SetShadowOffset(1, -1)

    button.trinketIcon = CreateAuraIcon(button.auraFrame)
    button.trinketIcon.cooldown.noCooldownCount = nil
    button.trinketIcon.cooldown.noOCC = nil
    if button.trinketIcon.cooldown.SetHideCountdownNumbers then
        button.trinketIcon.cooldown:SetHideCountdownNumbers(false)
    end
    button.trinketIcon.trinketText = button.trinketIcon:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    button.trinketIcon.trinketText:SetPoint('BOTTOM', 0, 1)
    button.trinketIcon.trinketText:SetText('')
    button.trinketIcon.trinketText:SetFont(ResolveFontPath(), 7, 'OUTLINE')
    button.trinketIcon.trinketText:SetTextColor(1, 1, 1, 1)

    button.drIcons = {}
    for i = 1, 4 do
        local icon = CreateAuraIcon(button.auraFrame)
        icon.drLevel = icon:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
        icon.drLevel:SetPoint('TOPLEFT', 2, -1)
        icon.drLevel:SetFont(ResolveFontPath(), 9, 'OUTLINE')
        icon.drLevel:SetTextColor(1, 1, 1, 1)
        button.drIcons[i] = icon
    end

    button.missingBuffIcon = CreateAuraIcon(button.auraFrame)
    button.missingBuffIcon.missingText = button.missingBuffIcon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.missingBuffIcon.missingText:SetPoint("BOTTOM", 0, -1)
    button.missingBuffIcon.missingText:SetText("!")
    button.missingBuffIcon.missingText:SetTextColor(1, 0.15, 0.15, 1)
    button.missingBuffIcon.missingText:SetShadowColor(0, 0, 0, 1)
    button.missingBuffIcon.missingText:SetShadowOffset(1, -1)
    button.missingBuffIcon.missingText:Hide()

    button.hover = button:CreateTexture(nil, "HIGHLIGHT")
    button.hover:SetAllPoints()
    button.hover:SetColorTexture(1, 1, 1, 0.08)

    button:SetScript("OnEnter", ShowUnitTooltip)
    button:SetScript("OnLeave", HideUnitTooltip)

    return button
end

function Mod:CreateUnitFrames()
    for _, mode in ipairs(MODE_ORDER) do
        self.frames[mode] = self.frames[mode] or {}
        local maxFrames = IsRaidMode(mode) and 40 or 5
        for i = 1, maxFrames do
            if not self.frames[mode][i] then
                self.frames[mode][i] = self:CreateUnitButton(self.containers[mode], "KUIPartyFrames" .. mode .. i)
            end
        end
    end
    self.ownGroupFrames = self.ownGroupFrames or {}
    for _, mode in ipairs({ "raid", "raid40" }) do
        self.ownGroupFrames[mode] = self.ownGroupFrames[mode] or {}
        for i = 1, 5 do
            if not self.ownGroupFrames[mode][i] then
                self.ownGroupFrames[mode][i] = self:CreateUnitButton(self.ownGroupContainers[mode], "KUIPartyFrames" .. mode .. "OwnGroup" .. i)
            end
        end
    end
    ScheduleExternalPartyFramesRefresh()
end

local function SetAuraIconBorderColor(icon, r, g, b, alpha)
    if not icon then return end
    r, g, b = Clamp01(r, 0), Clamp01(g, 0), Clamp01(b, 0)
    alpha = Clamp01(alpha, 0.8)
    
    if icon.bg then
        local bgAlpha = (r == 0 and g == 0 and b == 0) and 0.86 or 1
        icon.bg:SetColorTexture(r, g, b, bgAlpha)
    end

    if icon.border then
        local top, bottom, left, right = unpack(icon.border)
        if top and bottom and left and right then
            local dr, dg, db = r * 0.35, g * 0.35, b * 0.35
            top:SetVertexColor(r, g, b, alpha)
            bottom:SetVertexColor(dr, dg, db, alpha)
if left.SetGradientAlpha then
                left:SetGradientAlpha("VERTICAL", dr, dg, db, alpha, r, g, b, alpha)
                right:SetGradientAlpha("VERTICAL", dr, dg, db, alpha, r, g, b, alpha)
            elseif left.SetGradient then
                -- Pool or reuse ColorMixin objects to avoid GC pressure
                if not Mod._tempColor1 then Mod._tempColor1 = CreateColor(0,0,0,1) end
                if not Mod._tempColor2 then Mod._tempColor2 = CreateColor(0,0,0,1) end
                Mod._tempColor1:SetRGBA(dr, dg, db, alpha)
                Mod._tempColor2:SetRGBA(r, g, b, alpha)
                left:SetGradient("VERTICAL", Mod._tempColor1, Mod._tempColor2)
                right:SetGradient("VERTICAL", Mod._tempColor1, Mod._tempColor2)
            end
            top:Show()
            bottom:Show()
            left:Show()
            right:Show()
        else
            for _, edge in ipairs(icon.border) do
                if edge then
                    edge:SetVertexColor(r, g, b, alpha)
                    edge:Show()
                end
            end
        end
    end
end

local function HideAuraIcon(icon)
    if not icon then return end
    if Mod._durationIcons then
        Mod._durationIcons[icon] = nil
    end
    -- ApplyLayout visits every preallocated party/raid/arena frame. Most of
    -- those icons are already empty, especially while switching into a BG.
    if icon._ktAuraCleared and not icon:IsShown() then return end
    icon.icon:SetTexture(nil)
    if icon.bg then icon.bg:SetTexture(nil) end
    if icon.cooldown then icon.cooldown:Hide() end
    if icon.duration then
        icon.duration:SetText("")
        icon.duration:Hide()
    end
    icon._auraExpirationTime = nil
    icon._durationElapsed = 0
    if icon.count then icon.count:SetText("") end
    if icon.border then
        for _, edge in ipairs(icon.border) do
            if edge then edge:Hide() end
        end
    end
    -- RenderAuraIcon always assigns the next visible border colour.
    icon._ktAuraCleared = true
    icon:Hide()
end

local function HideAuraIconSet(icons)
    if not icons then return end
    for _, icon in ipairs(icons) do
        HideAuraIcon(icon)
    end
end

local function ReadAuraIcon(auraData)
    if not auraData then return nil end
    return auraData.icon or auraData.texture
end

local function SetAuraTextureSafe(texture, value)
    if not (texture and value) then return false end
    local ok = pcall(texture.SetTexture, texture, value)
    return ok == true
end

local function FormatAuraDuration(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds <= 0 then return nil end
    if seconds >= 3600 then
        return tostring(math.floor((seconds / 3600) + 0.5)) .. "h"
    elseif seconds >= 60 then
        return tostring(math.floor((seconds / 60) + 0.5)) .. "m"
    elseif seconds >= 10 then
        return tostring(math.floor(seconds + 0.5))
    end
    return tostring(math.max(1, math.floor(seconds + 0.5)))
end

local function UpdateAuraDurationText(icon)
    if not (icon and icon.duration and icon._auraExpirationTime and _G.GetTime) then
        if icon and icon.duration then
            icon.duration:SetText("")
            icon.duration:Hide()
        end
        return
    end
    local remaining = icon._auraExpirationTime - _G.GetTime()
    local text = FormatAuraDuration(remaining)
    if text then
        icon.duration:SetText(text)
        icon.duration:Show()
    else
        icon.duration:SetText("")
        icon.duration:Hide()
    end
end

local function SetAuraDurationTextState(icon, aura)
    if not icon then return end
    Mod._durationIcons = Mod._durationIcons or {}
    Mod._durationIcons[icon] = nil
    icon._auraExpirationTime = nil
    icon._durationElapsed = 0
    if icon.duration then
        icon.duration:SetText("")
        icon.duration:Hide()
    end
    local expirationTime = aura and aura.expirationTime
    if expirationTime
        and not IsSecretValue(expirationTime)
        and type(expirationTime) == "number"
        and expirationTime > 0 then
        icon._auraExpirationTime = expirationTime
        icon._updateDurationText = UpdateAuraDurationText
        Mod._durationIcons[icon] = true
        Mod:ArmAuraDurationDriver()
        UpdateAuraDurationText(icon)
    end
end

local function SetAuraCooldownSafe(cooldown, aura)
    if not cooldown then return end
    cooldown:Hide()
    if not aura then return end

    if aura.durationObject and cooldown.SetCooldownFromDurationObject then
        local ok = pcall(cooldown.SetCooldownFromDurationObject, cooldown, aura.durationObject)
        if ok then
            cooldown:Show()
            return
        end
    end

    local duration, expirationTime = aura.duration, aura.expirationTime
    if duration and expirationTime
        and not IsSecretValue(duration)
        and not IsSecretValue(expirationTime)
        and type(duration) == "number"
        and type(expirationTime) == "number"
        and duration > 0
        and expirationTime > 0 then
        local ok = false
        if cooldown.SetCooldownFromExpirationTime then
            ok = pcall(cooldown.SetCooldownFromExpirationTime, cooldown, expirationTime, duration)
        end
        if not ok and cooldown.SetCooldown then
            ok = pcall(cooldown.SetCooldown, cooldown, expirationTime - duration, duration)
        end
        if ok then cooldown:Show() end
    end
end

local function GetSpellNameSafe(spellID, fallback)
    spellID = tonumber(spellID)
    if spellID and C_Spell then
        if C_Spell.GetSpellInfo then
            local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
            if ok and type(info) == "table" and info.name and not IsSecretValue(info.name) then
                return info.name
            end
        end
        if C_Spell.GetSpellName then
            local ok, name = pcall(C_Spell.GetSpellName, spellID)
            if ok and name and not IsSecretValue(name) then
                return name
            end
        end
    end
    return fallback or ("Spell " .. tostring(spellID or ""))
end

local function GetSpellIconSafe(spellID, fallback)
    spellID = tonumber(spellID)
    if spellID and C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and icon and not IsSecretValue(icon) then
            return icon
        end
    end
    return fallback
end

local function ReadAuraSpellID(auraData)
    if not auraData then return nil end
    local spellID = auraData.spellId or auraData.spellID
    if IsSecretValue(spellID) then return nil end
    return tonumber(spellID)
end

local function ReadAuraName(auraData)
    if not auraData then return nil end
    local name = auraData.name
    if IsSecretValue(name) then return nil end
    return name
end

local function EnsureAuraSpellCatalog(db)
    if not db then return nil end
    if type(db.auraSpellCatalog) ~= "table" then
        db.auraSpellCatalog = {}
    end
    return db.auraSpellCatalog
end

local function RegisterAuraCatalogEntry(db, spellID, auraType, name, icon)
    spellID = tonumber(spellID)
    if not spellID then return end
    local catalog = EnsureAuraSpellCatalog(db)
    if not catalog then return end
    local key = tostring(spellID)
    local entry = catalog[key]
    if type(entry) == "table" and entry.name and entry.icon and (not auraType or entry.auraType == auraType) then
        return
    end
    local resolvedName = (name and not IsSecretValue(name) and name) or (type(entry) == "table" and entry.name) or GetSpellNameSafe(spellID)
    local resolvedIcon = (icon and not IsSecretValue(icon) and icon) or (type(entry) == "table" and entry.icon) or GetSpellIconSafe(spellID)
    if type(entry) ~= "table" then
        catalog[key] = {
            spellID = spellID,
            name = resolvedName,
            icon = resolvedIcon,
            auraType = auraType or "aura",
        }
        return
    end
    entry.spellID = spellID
    if resolvedName and entry.name ~= resolvedName then entry.name = resolvedName end
    if resolvedIcon and entry.icon ~= resolvedIcon then entry.icon = resolvedIcon end
    if auraType and entry.auraType ~= auraType then entry.auraType = auraType end
end

local function AuraSpellIsVisible(db, spellID)
    spellID = tonumber(spellID)
    if not spellID or not db or type(db.auraSpellVisibility) ~= "table" then return true end
    return db.auraSpellVisibility[tostring(spellID)] ~= false
end

local function AuraTypeMatchesCatalog(auraType, entryType)
    if not auraType or not entryType then return true end
    return auraType == entryType or (auraType == "debuff" and entryType == "aura")
end

local function NormalizeAuraName(name)
    if type(name) ~= "string" or name == "" then return nil end
    return string.lower(name)
end

local function AuraHiddenEntryMatches(entry, auraType, auraName, auraIcon)
    if type(entry) ~= "table" or not AuraTypeMatchesCatalog(auraType, entry.auraType) then
        return false
    end
    local entryName = NormalizeAuraName(entry.name)
    if auraName and entryName and auraName == entryName then
        return true
    end
    if auraIcon and entry.icon and not IsSecretValue(auraIcon) and auraIcon == entry.icon then
        return true
    end
    return false
end

local function AuraHiddenSpellMatches(db, hiddenSpellID, auraType, auraName, auraIcon)
    hiddenSpellID = tonumber(hiddenSpellID)
    if not hiddenSpellID then return false end

    local catalog = db and db.auraSpellCatalog
    local entry = type(catalog) == "table" and catalog[tostring(hiddenSpellID)] or nil
    if AuraHiddenEntryMatches(entry, auraType, auraName, auraIcon) then
        return true
    end
    for _, sample in ipairs(SAMPLE_AURA_CATALOG) do
        if tonumber(sample.spellID) == hiddenSpellID and AuraHiddenEntryMatches(sample, auraType, auraName, auraIcon) then
            return true
        end
    end
    for _, rule in pairs(MISSING_BUFF_RULES) do
        local spellID = rule.spellIDs and rule.spellIDs[1]
        if tonumber(spellID) == hiddenSpellID and AuraHiddenEntryMatches({ auraType = "missing", name = rule.name, icon = rule.icon }, auraType, auraName, auraIcon) then
            return true
        end
    end
    return false
end

local function AuraDisplayIsVisible(db, spellID, auraData, auraType)
    if AuraSpellIsVisible(db, spellID) == false then
        DebugAuraSpellPrint(db, string.format("hide exact %s spellID=%s name=%s", tostring(auraType), tostring(spellID), tostring(ReadAuraName(auraData) or "")))
        return false
    end
    if not (db and type(db.auraSpellVisibility) == "table" and auraData) then return true end

    local auraName = NormalizeAuraName(ReadAuraName(auraData))
    local auraIcon = ReadAuraIcon(auraData)
    if IsSecretValue(auraIcon) then auraIcon = nil end
    if not auraName and not auraIcon then return true end

    for hiddenSpellID, visible in pairs(db.auraSpellVisibility) do
        if visible == false and AuraHiddenSpellMatches(db, hiddenSpellID, auraType, auraName, auraIcon) then
            DebugAuraSpellPrint(db, string.format("hide catalog %s hiddenSpellID=%s auraSpellID=%s name=%s icon=%s", tostring(auraType), tostring(hiddenSpellID), tostring(spellID), tostring(auraName), tostring(auraIcon)))
            return false
        end
    end
    DebugAuraSpellPrint(db, string.format("show %s spellID=%s name=%s icon=%s hiddenCount=%s", tostring(auraType), tostring(spellID), tostring(auraName), tostring(auraIcon), tostring(db.auraSpellVisibility and "table" or "none")))
    return true
end

local function ReadAuraInstanceID(auraData)
    if not auraData then return nil end
    local auraInstanceID = auraData.auraInstanceID
    if IsSecretValue(auraInstanceID) then return nil end
    return auraInstanceID
end

local AuraMatchesFilter

local function GetAuraStackText(unit, auraInstanceID, auraData)
    if unit and auraInstanceID and C_UnitAuras and C_UnitAuras.GetAuraApplicationDisplayCount then
        local ok, stackText = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, unit, auraInstanceID, 2, 99)
        if ok and stackText then
            return stackText
        end
    end
    local ok, count = pcall(function()
        local applications = auraData and auraData.applications
        if applications and applications > 1 then
            return applications
        end
        return nil
    end)
    if ok and count then
        return count
    end
    return nil
end

local function GetAuraDurationObject(unit, auraInstanceID)
    if unit and auraInstanceID and C_UnitAuras and C_UnitAuras.GetAuraDuration then
        local ok, durationObject = pcall(C_UnitAuras.GetAuraDuration, unit, auraInstanceID)
        if ok and durationObject then return durationObject end
    end
    return nil
end

local function GetAuraDispelType(auraData)
    if not auraData then return nil end
    local dispelName = auraData.dispelName
    if not IsSecretValue(dispelName) and DISPEL_COLORS[dispelName] then
        return dispelName
    end
    local dispelType = auraData.dispelType
    if not IsSecretValue(dispelType) and type(dispelType) == "number" then
        return DISPEL_BY_ENUM[dispelType]
    end
    return nil
end

local function GetAuraDispelDisplayType(unit, auraInstanceID, auraData)
    local dispelType = GetAuraDispelType(auraData)
    if dispelType then return dispelType end
    return nil
end

function AuraMatchesFilter(unit, auraInstanceID, filter)
    if not (C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID and unit and auraInstanceID and filter) then
        return false
    end
    local ok, filteredOut = pcall(C_UnitAuras.IsAuraFilteredOutByInstanceID, unit, auraInstanceID, filter)
    if not ok or IsSecretValue(filteredOut) then
        return false
    end
    return filteredOut == false
end

local function GetAuraFilterMatches(unit, auraInstanceID)
    if not (C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID and unit and auraInstanceID) then
        return nil
    end
    local ok, matches = pcall(function()
        local out = {}
        for _, filter in ipairs(DEBUFF_FILTERS) do
            out[filter] = C_UnitAuras.IsAuraFilteredOutByInstanceID(unit, auraInstanceID, filter) == false
        end
        out.dispellable = C_UnitAuras.IsAuraFilteredOutByInstanceID(unit, auraInstanceID, "HARMFUL|RAID_PLAYER_DISPELLABLE") == false
        out.cc = C_UnitAuras.IsAuraFilteredOutByInstanceID(unit, auraInstanceID, "HARMFUL|CROWD_CONTROL") == false
        return out
    end)
    if not ok then return nil end
    return matches
end

local function AuraIsFromPlayer(auraData)
    if not auraData then return false end
    local sourceUnit = auraData.sourceUnit
    if not sourceUnit or IsSecretValue(sourceUnit) then return false end
    if sourceUnit == "player" then return true end
    if UnitIsUnit then
        local ok, same = pcall(UnitIsUnit, sourceUnit, "player")
        return ok and not IsSecretValue(same) and same == true
    end
    return false
end


Mod._auraDisplayPool = {}
Mod.GetPooledAuraDisplay = function()
    local t = table.remove(Mod._auraDisplayPool)
    if not t then return {} end
    wipe(t)
    return t
end
Mod.ReleaseAuraDisplay = function(t)
    if type(t) == "table" then
        Mod._auraDisplayPool[#Mod._auraDisplayPool + 1] = t
    end
end
local function BuildAuraDisplay(auraData, dispelType, unit)
    local auraInstanceID = ReadAuraInstanceID(auraData)
    return {
        icon = ReadAuraIcon(auraData),
        spellID = ReadAuraSpellID(auraData),
        auraInstanceID = auraInstanceID,
        dispelType = dispelType or GetAuraDispelType(auraData),
        stackText = GetAuraStackText(unit, auraInstanceID, auraData),
        durationObject = GetAuraDurationObject(unit, auraInstanceID),
        duration = not IsSecretValue(auraData and auraData.duration) and auraData.duration or 0,
        expirationTime = not IsSecretValue(auraData and auraData.expirationTime) and auraData.expirationTime or 0,
        isBossDebuff = not IsSecretValue(auraData and auraData.isBossDebuff) and auraData.isBossDebuff,
        isCastByPlayer = not IsSecretValue(auraData and auraData.isCastByPlayer) and auraData.isCastByPlayer,
    }
end

local function AddAuraIcon(result, listName, auraData, maxCount, dispelType, unit)
    local list = result[listName]
    if not list or #list >= maxCount then return end
    local display = BuildAuraDisplay(auraData, dispelType, unit)
    if display.icon then
        list[#list + 1] = display
    end
end

local function AddHelpfulAuraIconFiltered(result, unit, db, auraData, maxBuffs, seenBuffs)
    if not (result and unit and db and auraData and maxBuffs and maxBuffs > 0) then return end
    if #result.buffs >= maxBuffs then return end

    local spellID = ReadAuraSpellID(auraData)
    if not AuraDisplayIsVisible(db, spellID, auraData, "buff") then return end

    local auraInstanceID = ReadAuraInstanceID(auraData)
    local iconKey = ReadAuraIcon(auraData)
    if IsSecretValue(iconKey) then iconKey = nil end
    local key = auraInstanceID or spellID or iconKey
    if key and seenBuffs and seenBuffs[key] then return end

    local show = false
    if db.auraOnlyPlayerBuffs ~= false then
        show = AuraIsFromPlayer(auraData)
    else
        for _, filter in ipairs(BUFF_DISPLAY_FILTERS) do
            if AuraMatchesFilter(unit, auraInstanceID, filter) then
                show = true
                break
            end
        end
    end
    if not show then return end

    AddAuraIcon(result, "buffs", auraData, maxBuffs, nil, unit)
    if key and seenBuffs then
        seenBuffs[key] = true
    end
end

local function TrackDispel(result, dispelType, auraInstanceID, auraDisplay)
    if auraInstanceID and not result.dispelAuraInstanceID then
        result.dispelAuraInstanceID = auraInstanceID
    end
    if auraDisplay and auraDisplay.icon and not result.dispelAura then
        result.dispelAura = auraDisplay
    end
    if not dispelType then return end
    local current = result.dispelType
    if not current or (DISPEL_PRIORITY[dispelType] or 99) < (DISPEL_PRIORITY[current] or 99) then
        result.dispelType = dispelType
        result.dispelAuraInstanceID = auraInstanceID or result.dispelAuraInstanceID
        if auraDisplay and auraDisplay.icon then
            result.dispelAura = auraDisplay
        end
    end
end

local function RuleIsPresent(rule, presentSpellIDs)
    if not (rule and presentSpellIDs) then return true end
    for _, spellID in ipairs(rule.spellIDs or {}) do
        if presentSpellIDs[spellID] then
            return true
        end
    end
    return false
end

local function UnitHasBuffBySpellID(unit, spellID)
    if not spellID then return false end
    local isPlayerUnit = unit == "player"
    if not isPlayerUnit and UnitIsUnit then
        local ok, same = pcall(UnitIsUnit, unit, "player")
        isPlayerUnit = ok and not IsSecretValue(same) and same == true
    end
    local api = isPlayerUnit and GetPlayerAuraBySpellID or GetUnitAuraBySpellID
    if not api then return false end
    local ok, aura
    if api == GetPlayerAuraBySpellID then
        ok, aura = pcall(api, spellID)
    else
        ok, aura = pcall(api, unit, spellID)
    end
    return ok and aura ~= nil
end

-- Aura names are localized: the name fallback compares the client's own
-- spell names for the tracked IDs, never the English rule.name literal.
-- (A namespace function, not a file-level local: the main chunk is at the 200-local cap.)
function ns.PF_GetRuleLocalizedNames(rule)
    if rule._ktLocalizedNames then return rule._ktLocalizedNames end
    local names, seen = {}, {}
    for _, spellID in ipairs(rule.spellIDs or {}) do
        local name = GetSpellNameSafe(spellID, "")
        if type(name) == "string" and name ~= "" and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    -- Spell data can still be loading at login; cache only a resolved list.
    if #names > 0 then rule._ktLocalizedNames = names end
    return names
end

-- A battleground raid is up to 40 players spread over the map: someone always
-- lacks the buff, so the reminder is off there unless the option asks for it.
function ns.PF_MissingBuffHiddenInBattleground(db)
    if db and db.missingBuffsInBattlegrounds then return false end
    if not IsInInstance then return false end
    local _, instanceType = IsInInstance()
    return instanceType == "pvp"
end

-- The party-frame buff reminder is an out-of-combat check: hidden from the
-- first PLAYER_REGEN_DISABLED until PLAYER_REGEN_ENABLED.
function ns.PF_MissingBuffHiddenByCombat()
    if Mod._ktMissingBuffCombat then return true end
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

-- Out of spell range the reminder still shows: the client keeps a member's
-- auras readable while it can see them. Beyond that (far away, another zone)
-- nothing can be read, so the last answer seen for that member stands.
function ns.PF_ResolveMissingBuff(frame, missing)
    if not frame or frame.fakeUnit then return missing end
    local unit = frame.unit
    local guid = unit and UnitGUID and UnitGUID(unit)
    if IsSecretValue(guid) then guid = nil end
    if frame._ktMissingBuffGUID ~= guid then
        frame._ktMissingBuffGUID, frame._ktLastMissingBuff = guid, nil
    end
    if not unit or ns.PF_MissingBuffHiddenByCombat() then return nil end
    if ns.PF_MissingBuffHiddenInBattleground(Mod.GetModeDB and Mod:GetModeDB(frame.mode or "party")) then
        return nil
    end
    if SafeUnitBoolean(UnitIsDeadOrGhost, unit) or SafeUnitBoolean(UnitIsConnected, unit) == false then
        return nil
    end
    if SafeUnitBoolean(_G.UnitIsVisible, unit) == false then
        return frame._ktLastMissingBuff
    end
    if missing then
        local last = frame._ktLastMissingBuff or {}
        last.icon, last.spellID, last.name = missing.icon, missing.spellID, missing.name
        frame._ktLastMissingBuff = last
    else
        frame._ktLastMissingBuff = nil
    end
    return missing
end

local function UnitHasMissingBuffRule(unit, rule)
    if not (unit and rule) then return false end
    for _, spellID in ipairs(rule.spellIDs or {}) do
        if UnitHasBuffBySpellID(unit, spellID) then
            return true
        end
    end

    if AuraUtil and AuraUtil.FindAuraByName then
        for _, name in ipairs(ns.PF_GetRuleLocalizedNames(rule)) do
            local ok, auraData = pcall(AuraUtil.FindAuraByName, name, unit, "HELPFUL")
            if ok and auraData then
                return true
            end
        end
    end

    if AuraUtil and AuraUtil.ForEachAura then
        local found = false
        pcall(AuraUtil.ForEachAura, unit, "HELPFUL", nil, function(auraData)
            local spellID = ReadAuraSpellID(auraData)
            if spellID then
                for _, trackedID in ipairs(rule.spellIDs or {}) do
                    if spellID == trackedID then
                        found = true
                        return true
                    end
                end
            end
        end, true)
        if found then return true end
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
            if not ok or not auraData then break end
            local spellID = ReadAuraSpellID(auraData)
            if spellID then
                for _, trackedID in ipairs(rule.spellIDs or {}) do
                    if spellID == trackedID then
                        return true
                    end
                end
            end
        end
    end

    return false
end

local function UnitCanHaveMissingBuffReminder(unit)
    -- Group-wide class buffs are only actionable for player units. Delve
    -- companions and other friendly scenario NPCs can occupy party tokens but
    -- cannot reliably receive these buffs, so never flag them as missing one.
    return SafeUnitBoolean(UnitIsPlayer, unit) == true
end

local function GetPlayerMissingBuffRule(db)
    if not (db and db.showMissingBuffs ~= false) then return nil end
    if ns.PF_MissingBuffHiddenInBattleground(db) then return nil end
    local rule
    if UnitClass then
        local _, classToken = UnitClass("player")
        if not IsSecretValue(classToken) then
            rule = classToken and MISSING_BUFF_RULES[classToken]
        end
    end
    if not rule or db[rule.key] == false then return nil end
    return rule
end

function Mod:GetDirectMissingBuffDisplay(unit, db)
    if ns.PF_MissingBuffHiddenByCombat() then return nil end
    local rule = GetPlayerMissingBuffRule(db)
    if not (unit and rule and GetUnitAuraBySpellID and UnitCanHaveMissingBuffReminder(unit)) then
        return nil
    end

    -- Long-term class buffs are non-secret spell IDs in 12.1. Query only the
    -- known IDs directly; never fall back to enumerating protected aura lists.
    for _, spellID in ipairs(rule.spellIDs or {}) do
        if UnitHasBuffBySpellID(unit, spellID) then
            return nil
        end
    end

    local isDead = SafeUnitBoolean(UnitIsDeadOrGhost, unit)
    local isConnected = SafeUnitBoolean(UnitIsConnected, unit)
    local spellID = rule.spellIDs and rule.spellIDs[1]
    if isDead or isConnected == false or not AuraSpellIsVisible(db, spellID) then
        return nil
    end

    RegisterAuraCatalogEntry(db, spellID, 'missing', rule.name, rule.icon)
    return {
        icon = rule.icon,
        spellID = spellID,
        name = rule.name,
    }
end

local function ScanUnitAuraState(unit, db)
    -- Reuse previous result table if exists
    local result = Mod.auraCache[unit] or { buffs = {}, debuffs = {} }
    for _, aura in ipairs(result.buffs) do Mod.ReleaseAuraDisplay(aura) end
    for _, aura in ipairs(result.debuffs) do Mod.ReleaseAuraDisplay(aura) end
    if result.cc then Mod.ReleaseAuraDisplay(result.cc) end
    if result.missingBuff then Mod.ReleaseAuraDisplay(result.missingBuff) end
    if result.dispelAura then Mod.ReleaseAuraDisplay(result.dispelAura) end
    wipe(result.buffs)
    wipe(result.debuffs)
    result.cc = nil
    result.missingBuff = nil
    result.dispelType = nil
    result.dispelAuraInstanceID = nil
    result.dispelAura = nil
    local arenaDRScanID = Mod:BeginArenaDRScan(unit)
    if not (db and C_UnitAuras and C_UnitAuras.GetAuraSlots and C_UnitAuras.GetAuraDataBySlot and IsUnitUsable(unit)) then
        Mod:EndArenaDRScan(unit, arenaDRScanID)
        return result
    end

    local maxBuffs = math.max(0, math.min(5, tonumber(db.auraMaxBuffs) or 3))
    local maxDebuffs = math.max(0, math.min(5, tonumber(db.auraMaxDebuffs) or 3))
    local missingRule = not ns.PF_MissingBuffHiddenByCombat() and UnitCanHaveMissingBuffReminder(unit)
        and GetPlayerMissingBuffRule(db) or nil
    local presentHelpful = missingRule and {} or nil

    if db.showBuffs ~= false or missingRule then
        local ok, helpfulData = pcall(function()
            -- maxRestore caps the slots Blizzard returns. We only display a few
            -- buffs; scanning every player aura per unit per flit was the raid-
            -- wide cost of the aura flush (40 units x N auras per frame).
            local slots = { C_UnitAuras.GetAuraSlots(unit, "HELPFUL", maxBuffs + 4) }
            local data = {}
            for i = 2, #slots do
                local auraData = C_UnitAuras.GetAuraDataBySlot(unit, slots[i])
                if auraData then
                    data[#data + 1] = auraData
                end
            end
            return data
        end)
        if ok and Mod:CanIterateTable(helpfulData) then
            for i = 1, #helpfulData do
                local auraData = helpfulData[i]
                local spellID = ReadAuraSpellID(auraData)
                local buffFromPlayer = AuraIsFromPlayer(auraData)
                if spellID and presentHelpful then
                    presentHelpful[spellID] = true
                end
                if db.auraOnlyPlayerBuffs == false or buffFromPlayer then
                    RegisterAuraCatalogEntry(db, spellID, "buff", ReadAuraName(auraData), ReadAuraIcon(auraData))
                end
            end
        end
    end

    if db.showBuffs ~= false and maxBuffs > 0 then
        local seenBuffs = {}
        for _, filter in ipairs(db.auraOnlyPlayerBuffs == false and BUFF_DISPLAY_FILTERS or { "HELPFUL|PLAYER" }) do
            local ok, helpfulData = pcall(function()
                local slots = { C_UnitAuras.GetAuraSlots(unit, filter, maxBuffs + 2) }
                local data = {}
                for i = 2, #slots do
                    local auraData = C_UnitAuras.GetAuraDataBySlot(unit, slots[i])
                    if auraData then
                        data[#data + 1] = auraData
                    end
                end
                return data
            end)
            if ok and Mod:CanIterateTable(helpfulData) then
                for i = 1, #helpfulData do
                    AddHelpfulAuraIconFiltered(result, unit, db, helpfulData[i], maxBuffs, seenBuffs)
                    if #result.buffs >= maxBuffs then break end
                end
            end
            if #result.buffs >= maxBuffs then break end
        end
    end

    if db.showDebuffs ~= false or db.showDispelOverlay ~= false or db.showCrowdControl ~= false
        or (arenaDRScanID and db.showArenaDR ~= false) then
        local harmfulSeen = 0
        local function ProcessHarmfulAura(auraData)
            if not auraData then return end
            harmfulSeen = harmfulSeen + 1
            local spellID = ReadAuraSpellID(auraData)
            local auraInstanceID = ReadAuraInstanceID(auraData)
            Mod:ObserveArenaDRAura(unit, spellID, auraInstanceID, arenaDRScanID)
            local matches = GetAuraFilterMatches(unit, auraInstanceID)
            local dispelType = GetAuraDispelDisplayType(unit, auraInstanceID, auraData)
            local hasDispelOverlayAura = dispelType or (auraData.dispelName ~= nil)
                or (matches and matches.dispellable)
                or (auraData and auraData.isBossDebuff)
            local spellVisible = AuraDisplayIsVisible(db, spellID, auraData, "debuff")
            local auraDisplay = nil
            RegisterAuraCatalogEntry(db, spellID, "debuff", ReadAuraName(auraData), ReadAuraIcon(auraData))
            if db.showDispelOverlay ~= false and hasDispelOverlayAura then
                auraDisplay = BuildAuraDisplay(auraData, dispelType, unit)
                TrackDispel(result, dispelType, auraInstanceID, spellVisible and auraDisplay or nil)
            end
            local passesFilter = false
            if matches then
                for _, filter in ipairs(DEBUFF_FILTERS) do
                    if matches[filter] then
                        passesFilter = true
                        break
                    end
                end
            end
            local isCC = (matches and matches.cc) or Mod:GetArenaDRCategory(spellID) ~= nil
            if spellVisible and isCC and db.showCrowdControl ~= false and not result.cc then
                result.cc = auraDisplay or BuildAuraDisplay(auraData, dispelType, unit)
            end
            if spellVisible and db.showDebuffs ~= false and maxDebuffs > 0 and (db.auraShowAllDebuffs == true or dispelType or passesFilter) then
                if auraDisplay and auraDisplay.icon and #result.debuffs < maxDebuffs then
                    result.debuffs[#result.debuffs + 1] = auraDisplay
                else
                    AddAuraIcon(result, "debuffs", auraData, maxDebuffs, dispelType, unit)
                end
            end
        end

        local ok, harmfulData = pcall(function()
            -- maxRestore: the user-visible ceiling is maxDebuffs (plus slack for
            -- CC/dispel borders). Restricting the slots returned skips reading
            -- every aura on every unit in raid-speed combat.
            local slots = { C_UnitAuras.GetAuraSlots(unit, "HARMFUL", maxDebuffs + 4) }
            local data = {}
            for i = 2, #slots do
                local auraData = C_UnitAuras.GetAuraDataBySlot(unit, slots[i])
                if auraData then
                    data[#data + 1] = auraData
                end
            end
            return data
        end)
        if ok and Mod:CanIterateTable(harmfulData) then
            for i = 1, #harmfulData do
                ProcessHarmfulAura(harmfulData[i])
            end
        end
        if harmfulSeen == 0 and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local scanLimit = math.min(40, maxDebuffs + 6)
            for i = 1, scanLimit do
                local okIndex, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
                if not okIndex or not auraData then break end
                ProcessHarmfulAura(auraData)
            end
        end
    end

    if missingRule and not RuleIsPresent(missingRule, presentHelpful) and not UnitHasMissingBuffRule(unit, missingRule) then
        local isDead = SafeUnitBoolean(UnitIsDeadOrGhost, unit)
        local isConnected = SafeUnitBoolean(UnitIsConnected, unit)
        local spellID = (missingRule.spellIDs and missingRule.spellIDs[1]) or nil
        RegisterAuraCatalogEntry(db, spellID, "missing", missingRule.name, missingRule.icon)
        if not isDead and isConnected ~= false and AuraSpellIsVisible(db, spellID) then
            result.missingBuff = {
                icon = missingRule.icon,
                spellID = spellID,
                name = missingRule.name,
            }
        end
    end

    Mod:EndArenaDRScan(unit, arenaDRScanID)
    return result
end

local function GetTestAuraState(fakeUnit, mode, db, seed)
    local index = fakeUnit and fakeUnit.index or 1
    local result = { buffs = {}, debuffs = {}, cc = nil, missingBuff = nil, dispelType = nil, dispelAuraInstanceID = nil }
    local noDispelOverlay = ns.PF_TestNoDispelOverlay
    -- Demonstrate the overlay on a single member; keep debuff icons on others.
    result.suppressDispelOverlay = index ~= 1 or (noDispelOverlay and noDispelOverlay[index]) == true
    if not db or db.showAuras == false then return result end

    local maxBuffs = math.max(0, math.min(5, tonumber(db.auraMaxBuffs) or 3))
    local maxDebuffs = math.max(0, math.min(5, tonumber(db.auraMaxDebuffs) or 3))
    -- Enemies only show harmful auras they apply to us: no friendly buffs and no
    -- "missing friendly buff" marker. This keeps the Arena Enemies test distinct
    -- from the allied Arena test.
    local isEnemy = mode == "arenaEnemy"
    if not isEnemy and maxBuffs > 0 then
        local buffIcons = {
            { icon = 136078, spellID = 1126 },
            { icon = 135932, spellID = 1459 },
            { icon = 132333, spellID = 6673 },
            { icon = 4622448, spellID = 381748 },
            { icon = 4630367, spellID = 462854 },
        }
        local wanted = math.min(maxBuffs, 2 + (index % 2))
        for i = 1, #buffIcons do
            local sample = buffIcons[((index + i - 2) % #buffIcons) + 1]
            if AuraSpellIsVisible(db, sample.spellID) then
                result.buffs[#result.buffs + 1] = sample
                if #result.buffs >= wanted then break end
            end
        end
    end
    if maxDebuffs > 0 then
        local seedOffset = tonumber(seed) or 0
        for i = 1, #TEST_AURA_DEBUFFS do
            local sample = TEST_AURA_DEBUFFS[(((index * 7) + (i * 11) + seedOffset) % #TEST_AURA_DEBUFFS) + 1]
            if db.showDispelOverlay ~= false and not result.suppressDispelOverlay then
                TrackDispel(result, sample.dispelType, sample.spellID)
            end
            if AuraSpellIsVisible(db, sample.spellID) then
                result.debuffs[#result.debuffs + 1] = sample
                if #result.debuffs >= maxDebuffs then break end
            end
        end
    end
    -- Test mode demos crowd control on a guaranteed sample. The real index%4
    -- gate never fires within a 3-frame arena group, so arena/arenaEnemy tests
    -- showed no CC icon at all.
    if db.showCrowdControl ~= false and index % 3 == 1 and AuraSpellIsVisible(db, 118) then
        result.cc = { icon = 136071, spellID = 118, dispelType = "Magic" }
        if db.showDispelOverlay ~= false and not result.suppressDispelOverlay then
            TrackDispel(result, "Magic")
        end
    end
    local missingRule = GetPlayerMissingBuffRule(db)
    local missingSpellID = missingRule and missingRule.spellIDs and missingRule.spellIDs[1]
    if missingRule and index % 5 == 2 and AuraSpellIsVisible(db, missingSpellID) then
        result.missingBuff = { icon = missingRule.icon, spellID = missingSpellID, name = missingRule.name }
    end
    return result
end

local function LayoutAuraIconSet(icons, anchorFrame, point, relativePoint, x, y, size, spacing, direction)
    for i, icon in ipairs(icons or {}) do
        icon:ClearAllPoints()
        icon:SetSize(size, size)
        if icon.count then
            icon.count:SetFont(ResolveFontPath(), math.max(10, math.min(14, math.floor(size * 0.55 + 0.5))), "OUTLINE")
        end
        if icon.duration then
            icon.duration:SetFont(ResolveFontPath(), math.max(8, math.min(11, math.floor(size * 0.42 + 0.5))), "OUTLINE")
        end
        if i == 1 then
            icon:SetPoint(point, anchorFrame, relativePoint or point, x or 0, y or 0)
        elseif direction == "LEFT" then
            icon:SetPoint("RIGHT", icons[i - 1], "LEFT", -spacing, 0)
        else
            icon:SetPoint("LEFT", icons[i - 1], "RIGHT", spacing, 0)
        end
    end
end

-- Anchors the first DR icon so it never overlaps the arena spec portrait.
-- The spec icon (larger, ~frame height) sits on the configured arenaSpecIconSide;
-- when the DR icons share that side, offset the first DR icon past the spec icon
-- instead of anchoring to the raw frame edge. When the trinket uses "LEFT" it is
-- the outermost element on the left, so DR icons chain inward from there.
local function GetArenaDRFirstAnchor(frame, db)
    local drSide = (db and db.arenaDRSide) or "LEFT"
    local specSide = (db and db.arenaSpecIconSide) or "LEFT"
    local trinketSide = (db and db.arenaTrinketSide) or "RIGHT"

    if drSide == "LEFT" then
        if trinketSide == "LEFT" and frame.trinketIcon then
            -- Trinket outermost on the left, DR icons chain inward from it.
            return frame.trinketIcon, "RIGHT", "LEFT", -3
        end
        if specSide == "LEFT" and frame.specIconFrame and frame.specIconFrame:IsShown() then
            -- Spec portrait sits on the left; put the first DR icon to its left.
            return frame.specIconFrame, "RIGHT", "LEFT", -3
        end
        return frame, "RIGHT", "LEFT", -5
    else
        if trinketSide == "RIGHT" and frame.trinketIcon then
            return frame.trinketIcon, "LEFT", "RIGHT", 3
        end
        if specSide == "RIGHT" and frame.specIconFrame and frame.specIconFrame:IsShown() then
            return frame.specIconFrame, "LEFT", "RIGHT", 3
        end
        return frame, "LEFT", "RIGHT", 5
    end
end

local function LayoutFrameAuras(frame, db, mode)
    if not (frame and db) then return end
    local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
    local spacing = math.max(0, math.min(8, tonumber(db.auraIconSpacing) or 0))
    local missingSize = math.max(14, math.min(44, tonumber(db.missingBuffIconSize) or 30))
    local isRaidMode = IsRaidMode(mode or frame.mode)
    local auraX = tonumber(db.auraIconOffsetX) or 0
    local auraY = tonumber(db.auraIconOffsetY) or 0
    local missingX = tonumber(db.missingBuffOffsetX) or 0
    local missingY = tonumber(db.missingBuffOffsetY) or 0

    -- Forever card: icons centred on the health band must fit it (see PF_Styles).
    local bandFit
    if not isRaidMode and frame._pfNativeStyle == "forever" and frame._pfNativeGeometry and frame._pfNativeScale then
        bandFit = math.max(8, frame._pfNativeGeometry.health[4] * frame._pfNativeScale)
    end
    local ccSize = bandFit or (isRaidMode and math.max(size, 16) or math.max(size + 2, 18))
    frame.ccIcon:ClearAllPoints()
    frame.ccIcon:SetSize(ccSize, ccSize)
    frame.ccIcon:SetPoint("CENTER", frame.health, "CENTER", auraX, auraY)

    if frame.trinketIcon then
        local trinketSize = math.max(28, math.min(52, tonumber(db.arenaTrinketIconSize) or 40))
        local drSize = math.max(20, math.min(40, tonumber(db.arenaDRIconSize) or 32))
        local trinketSide = db.arenaTrinketSide or "RIGHT"
        local drSide = db.arenaDRSide or "LEFT"
        
        frame.trinketIcon:ClearAllPoints()
        frame.trinketIcon:SetSize(trinketSize, trinketSize)
        
        if trinketSide == "LEFT" then
            frame.trinketIcon:SetPoint('RIGHT', frame, 'LEFT', -5, 0)
        else
            frame.trinketIcon:SetPoint('LEFT', frame, 'RIGHT', 5, 0)
        end

        for i = 1, 4 do
            local icon = frame.drIcons and frame.drIcons[i]
            if icon then
                icon:ClearAllPoints()
                icon:SetSize(drSize, drSize)
                if i == 1 then
                    local anchor, point, relPoint, offX = GetArenaDRFirstAnchor(frame, db)
                    icon:SetPoint(point, anchor, relPoint, offX, 0)
                else
                    if drSide == "LEFT" then
                        icon:SetPoint('RIGHT', frame.drIcons[i - 1], 'LEFT', -2, 0)
                    else
                        icon:SetPoint('LEFT', frame.drIcons[i - 1], 'RIGHT', 2, 0)
                    end
                end
            end
        end
    end

    frame.missingBuffIcon:ClearAllPoints()
    if isRaidMode then
        frame.missingBuffIcon:SetSize(missingSize, missingSize)
        frame.missingBuffIcon:SetPoint("CENTER", frame.health, "CENTER", missingX, missingY)
    else
        local partyMissingSize = bandFit or math.min(missingSize, 29)
        frame.missingBuffIcon:SetSize(partyMissingSize, partyMissingSize)
        frame.missingBuffIcon:SetPoint("CENTER", frame.health, "CENTER", missingX, missingY)
    end
end

local function LayoutCenteredAuraIcons(frame, db, buffCount, debuffCount)
    if not (frame and frame.health and db) then return end
    local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
    local spacing = math.max(0, math.min(8, tonumber(db.auraIconSpacing) or 0))
    local isRaidMode = IsRaidMode(frame.mode)
    local buffSize = size
    local debuffSize = math.max(size, isRaidMode and 22 or 24)
    local buffX = tonumber(db.buffIconsOffsetX) or 0
    local buffY = tonumber(db.buffIconsOffsetY) or 0
    local debuffX = tonumber(db.debuffIconsOffsetX) or 0
    local debuffY = tonumber(db.debuffIconsOffsetY) or 0
    buffCount = math.max(0, math.min(5, tonumber(buffCount) or 0))
    debuffCount = math.max(0, math.min(5, tonumber(debuffCount) or 0))
    local stepB = buffSize + spacing
    local stepD = debuffSize + spacing
    local gap = (buffCount > 0 and debuffCount > 0) and spacing or 0
    local totalW = math.max(0, (buffCount - 1) * stepB) + math.max(0, (debuffCount - 1) * stepD)
        + (buffCount > 0 and buffSize or 0) + (debuffCount > 0 and debuffSize or 0) + gap
    -- Native party styles draw the bar as a small strip inside the frame art:
    -- debuffs go centred just below the art (same as live frames), not over it.
    local nativeHost = frame.mode == "party" and frame._pfNativeStyle and frame._pfNativeArt
    if nativeHost and (not nativeHost:IsShown() or (db.debuffAnchor or "CENTER") ~= "CENTER") then
        nativeHost = nil
    end
    if nativeHost then
        local buffOnlyW = buffCount > 0 and (math.max(0, (buffCount - 1) * stepB) + buffSize) or 0
        local halfBuffs = buffOnlyW / 2
        local shift = math.max(0, (debuffCount - 1) * stepD) / 2
        LayoutAuraIconSet(frame.debuffIcons, nativeHost, "TOP", "BOTTOM", debuffX - shift, debuffY - 2, debuffSize, spacing, "RIGHT")
        if frame._pfNativeStyle == "forever" then
            -- Beside the plate, like the live frame, so the thin health band stays clear.
            LayoutAuraIconSet(frame.buffIcons, nativeHost, "LEFT", "RIGHT", 3 + buffX, buffY, buffSize, spacing, "RIGHT")
            return
        end
        LayoutAuraIconSet(frame.buffIcons, frame.health, "CENTER", "CENTER", halfBuffs - math.max(0, (buffCount - 1) * stepB) - buffSize / 2 + buffX, buffY, buffSize, spacing, "LEFT")
        return
    end
    local half = totalW / 2
    LayoutAuraIconSet(frame.debuffIcons, frame.health, "CENTER", "CENTER", -half + debuffSize / 2 + debuffX, debuffY, debuffSize, spacing, "RIGHT")
    LayoutAuraIconSet(frame.buffIcons, frame.health, "CENTER", "CENTER", half - math.max(0, (buffCount - 1) * stepB) - buffSize / 2 + buffX, buffY, buffSize, spacing, "LEFT")
end

local function RenderAuraIcon(icon, aura, tintFallback)
    if not icon then return end
    if not (aura and aura.icon) then
        HideAuraIcon(icon)
        return
    end
    if not SetAuraTextureSafe(icon.icon, aura.icon) then
        HideAuraIcon(icon)
        return
    end
    icon._ktAuraCleared = nil
    SetAuraCooldownSafe(icon.cooldown, aura)
    SetAuraDurationTextState(icon, aura)
    if icon.count then
        icon.count:SetText("")
        if aura.stackText then
            pcall(icon.count.SetText, icon.count, aura.stackText)
        end
    end
    local tint = aura.dispelType and DISPEL_COLORS[aura.dispelType] or tintFallback
    local r, g, b = 0, 0, 0
    if tint then
        r, g, b = tint.r or tint[1] or 0, tint.g or tint[2] or 0, tint.b or tint[3] or 0
    end
    SetAuraIconBorderColor(icon, r, g, b, 1.0)
    icon:Show()
end

function Mod:GetArenaDRCategory(spellID)
    if not spellID or IsSecretValue(spellID) then return nil end
    local data = self.ArenaDRData
    local category = data and data.spells and data.spells[tonumber(spellID)]
    if type(category) == 'table' then
        return category[1], category
    end
    return category, nil
end

function Mod:BeginArenaDRScan(unit)
    if type(unit) ~= 'string' or IsSecretValue(unit) or not unit:match('^arena%d+$') then return nil end
    self._arenaDRScanSerial = (self._arenaDRScanSerial or 0) + 1
    self.arenaDRScan = self.arenaDRScan or {}
    self.arenaDRScan[unit] = self._arenaDRScanSerial
    return self._arenaDRScanSerial
end

function Mod:ObserveArenaDRCategory(unit, category, spellID, auraInstanceID, scanID)
    local data = self.ArenaDRData
    local categoryInfo = data and data.categories and data.categories[category]
    if not categoryInfo or category == 'taunt' then return end
    self.arenaDRState = self.arenaDRState or {}
    local unitState = self.arenaDRState[unit]
    if not unitState then
        unitState = {}
        self.arenaDRState[unit] = unitState
    end
    local state = unitState[category]
    if not state then
        state = { activeKeys = {} }
        unitState[category] = state
    end

    -- Never use an AuraInstanceID as a Lua table key in PvP. Blizzard may
    -- protect it after combat begins, making the table forbidden to iterate.
    -- DR only needs one active marker per spell/category.
    local auraKey = 'spell:' .. tostring(spellID)
    state.activeKeys = state.activeKeys or {}
    local now = GetTime()
    if state.activeKeys[auraKey] == nil then
        if not state.level or (not state.activeKey and (not state.expirationTime or now >= state.expirationTime)) then
            state.level = categoryInfo.immediateImmune and 2 or 1
        else
            state.level = math.min(2, state.level + 1)
        end
        state.expirationTime = nil
        state.startTime = nil
        state.spellID = spellID
        state.icon = GetSpellIconSafe(spellID, categoryInfo.icon)
    end
    state.activeKeys[auraKey] = scanID
    state.activeKey = true
    state.seenScan = scanID
end

function Mod:ObserveArenaDRAura(unit, spellID, auraInstanceID, scanID)
    local category, shared = self:GetArenaDRCategory(spellID)
    if not category then return end
    self:ObserveArenaDRCategory(unit, category, spellID, auraInstanceID, scanID)
    if type(shared) == 'table' then
        for i = 1, #shared do
            if shared[i] ~= category then
                self:ObserveArenaDRCategory(unit, shared[i], spellID, auraInstanceID, scanID)
            end
        end
    end
end

function Mod:EndArenaDRScan(unit, scanID)
    if not scanID then return end
    local unitState = self.arenaDRState and self.arenaDRState[unit]
    local order = self.ArenaDRData and self.ArenaDRData.categoryOrder
    if not (unitState and order) then return end
    local now = GetTime()
    for i = 1, #order do
        local category = order[i]
        local state = unitState[category]
        if state then
            local wasActive = state.activeKey == true
            local activeCount = 0
            -- Guard the iteration: a PvP-secret spellID can taint the 'spell:..'
            -- key and make activeKeys forbidden to iterate while tainted.
            if self:CanIterateTable(state.activeKeys) then
                for auraKey, seenScan in pairs(state.activeKeys or {}) do
                    if seenScan ~= scanID then
                        state.activeKeys[auraKey] = nil
                    else
                        activeCount = activeCount + 1
                    end
                end
            end
            state.activeKey = activeCount > 0 and true or nil
            if wasActive and activeCount == 0 then
                local categoryInfo = self.ArenaDRData.categories and self.ArenaDRData.categories[category]
                local resetTime = tonumber(categoryInfo and categoryInfo.resetTime) or tonumber(self.ArenaDRData.resetTime) or 16.5
                state.activeKey = nil
                state.startTime = now
                state.expirationTime = now + resetTime
            elseif not state.activeKey and state.expirationTime and now >= state.expirationTime then
                unitState[category] = nil
            end
        end
    end
end

function Mod:UpdateArenaDR(frame)
    if not frame or not frame.drIcons then return end
    local db = self:GetModeDB(frame.mode or 'party')
    if frame.mode ~= 'arenaEnemy' or not db or db.showArenaDR == false then
        HideAuraIconSet(frame.drIcons)
        return
    end

    local data = self.ArenaDRData
    local order = data and data.categoryOrder
    if not order then
        HideAuraIconSet(frame.drIcons)
        return
    end

    if frame.fakeUnit then
        -- Test mode: paint a representative DR cluster (stun, incapacitate,
        -- disorient, etc.) so the DR layout can be inspected without a real
        -- arena session. Category/level pick is deterministic per frame index.
        local order = data.categoryOrder
        local shown = 0
        if order then
            local off = (frame.fakeUnit.index or 1) - 1
            for i = 1, math.min(#frame.drIcons, #order) do
                local category = order[((i - 1 + off) % #order) + 1]
                local info = data.categories and data.categories[category]
                local icon = frame.drIcons[i]
                if info and icon then
                    icon.icon:SetTexture(info.icon)
                    icon.cooldown:Hide()
                    icon.duration:Hide()
                    local lvl = (i + off) % 3 == 0 and 2 or 1
                    icon.drLevel:SetText(lvl >= 2 and LText('IMM') or '1/2')
                    SetAuraIconBorderColor(icon, info.color[1], info.color[2], info.color[3], 1)
                    icon:ClearAllPoints()
                    if i == 1 then
                        local anchor, point, relPoint, offX = GetArenaDRFirstAnchor(frame, db)
                        icon:SetPoint(point, anchor, relPoint, offX, 0)
                    else
                        icon:SetPoint("RIGHT", frame.drIcons[i - 1], "LEFT", -2, 0)
                    end
                    icon:Show()
                    shown = shown + 1
                end
            end
        end
        for i = shown + 1, #frame.drIcons do HideAuraIcon(frame.drIcons[i]) end
        return
    end

    local unitState = self.arenaDRState and self.arenaDRState[frame.unit]
    local now = GetTime()
    local shown = 0
    if unitState then
        for i = 1, #order do
            local category = order[i]
            local state = unitState[category]
            if state and state.activeKey then
                shown = shown + 1
                local icon = frame.drIcons[shown]
                local info = data.categories[category]
                if not icon or not info then break end
                icon.icon:SetTexture(state.icon or info.icon)
                if Mod._durationIcons then
                    Mod._durationIcons[icon] = nil
                end
                icon._auraExpirationTime = nil
                icon.cooldown:Hide()
                icon.duration:Hide()
                icon.drLevel:SetText((state.level or 1) >= 2 and LText('IMM') or '1/2')
                SetAuraIconBorderColor(icon, info.color[1], info.color[2], info.color[3], 1)
                icon:ClearAllPoints()
                if shown == 1 then
                    local anchor, point, relPoint, offX = GetArenaDRFirstAnchor(frame, db)
                    icon:SetPoint(point, anchor, relPoint, offX, 0)
                else
                    icon:SetPoint("RIGHT", frame.drIcons[shown-1], "LEFT", -2, 0)
                end
                icon:Show()
                if shown >= #frame.drIcons then break end
            elseif state and state.expirationTime and state.expirationTime > now then
                shown = shown + 1
                local icon = frame.drIcons[shown]
                local info = data.categories[category]
                if not icon or not info then break end
                icon.icon:SetTexture(state.icon or info.icon)
                icon._auraExpirationTime = state.expirationTime
                icon._updateDurationText = UpdateAuraDurationText
                Mod._durationIcons = Mod._durationIcons or {}
                Mod._durationIcons[icon] = true
                Mod:ArmAuraDurationDriver()
                UpdateAuraDurationText(icon)
                local resetTime = tonumber(info.resetTime) or tonumber(data.resetTime) or 16.5
                icon.cooldown:SetCooldown(state.startTime or (state.expirationTime - resetTime), resetTime)
                icon.cooldown:Show()
                icon.drLevel:SetText((state.level or 1) >= 2 and LText('IMM') or '1/2')
                SetAuraIconBorderColor(icon, info.color[1], info.color[2], info.color[3], 1)
                icon:ClearAllPoints()
                if shown == 1 then
                    local anchor, point, relPoint, offX = GetArenaDRFirstAnchor(frame, db)
                    icon:SetPoint(point, anchor, relPoint, offX, 0)
                else
                    icon:SetPoint("RIGHT", frame.drIcons[shown-1], "LEFT", -2, 0)
                end
                icon:Show()
                if shown >= #frame.drIcons then break end
            elseif state and not state.activeKey and state.expirationTime and state.expirationTime <= now then
                unitState[category] = nil
            end
        end
    end
    for i = shown + 1, #frame.drIcons do HideAuraIcon(frame.drIcons[i]) end
end

function Mod:UpdateArenaTrinket(frame)
    if not frame or not frame.trinketIcon then return end
    local db = self:GetModeDB(frame.mode or 'party')
    if (frame.mode ~= 'arenaEnemy' and frame.mode ~= 'arena') or not db or db.showArenaTrinket == false then
        HideAuraIcon(frame.trinketIcon)
        return
    end

    local icon = self.arenaTrinketIcons and self.arenaTrinketIcons[frame.unit]
    if frame.fakeUnit then
        icon = 'Interface\\Icons\\INV_Jewelry_TrinketPVP_02'
    end
    if not icon then
        HideAuraIcon(frame.trinketIcon)
        return
    end
    frame.trinketIcon.icon:SetTexture(icon)
    frame.trinketIcon.duration:Hide()
    frame.trinketIcon.count:SetText('')
    frame.trinketIcon.cooldown:Hide()
    SetAuraIconBorderColor(frame.trinketIcon, 0, 0, 0, 1)

    if not frame.fakeUnit and frame.unit and _G.C_PvP then
        local durationObject
        if _G.C_PvP.GetArenaCrowdControlDuration then
            local ok, value = pcall(_G.C_PvP.GetArenaCrowdControlDuration, frame.unit)
            if ok then durationObject = value end
        end
        if durationObject and frame.trinketIcon.cooldown.SetCooldownFromDurationObject then
            local ok = pcall(frame.trinketIcon.cooldown.SetCooldownFromDurationObject, frame.trinketIcon.cooldown, durationObject)
            if ok then frame.trinketIcon.cooldown:Show() end
        elseif _G.C_PvP.GetArenaCrowdControlInfo then
            local ok, spellID, itemID, startTime, duration = pcall(_G.C_PvP.GetArenaCrowdControlInfo, frame.unit)
            if ok then
                if itemID and not IsSecretValue(itemID) and _G.C_Item and _G.C_Item.GetItemIconByID then
                    local iconOK, itemIcon = pcall(_G.C_Item.GetItemIconByID, itemID)
                    if iconOK and itemIcon and not IsSecretValue(itemIcon) then
                        frame.trinketIcon.icon:SetTexture(itemIcon)
                    end
                elseif spellID and not IsSecretValue(spellID) then
                    frame.trinketIcon.icon:SetTexture(GetSpellIconSafe(spellID, icon))
                end
                if not IsSecretValue(startTime) and not IsSecretValue(duration)
                    and type(startTime) == 'number' and type(duration) == 'number' and duration > 0 then
                    if duration > 1000 then
                        startTime, duration = startTime / 1000, duration / 1000
                    end
                    frame.trinketIcon.cooldown:SetCooldown(startTime, duration)
                    frame.trinketIcon.cooldown:Show()
                    SetAuraIconBorderColor(frame.trinketIcon, 0, 0, 0, 1)
                end
            end
        end
    end
    frame.trinketIcon:Show()
end

function Mod:UpdateArenaTrackers(frame)
    if not frame then return end
    self:UpdateArenaTrinket(frame)
    self:UpdateArenaDR(frame)
end

function Mod:ResetArenaTrackers()
    self.arenaDRState = {}
    self.arenaDRScan = {}
    self.arenaTrinketIcons = {}
    for i = 1, 5 do
        local frame = self.frames and self.frames.arenaEnemy and self.frames.arenaEnemy[i]
        if frame then
            HideAuraIcon(frame.trinketIcon)
            HideAuraIconSet(frame.drIcons)
        end
    end
end

function Mod:OnArenaCooldownUpdate(_, unit)
    if unit and (IsSecretValue(unit) or type(unit) ~= 'string' or not unit:match('^arena%d+$')) then
        unit = nil
    end
    for i = 1, 5 do
        local frame = self.frames and self.frames.arenaEnemy and self.frames.arenaEnemy[i]
        if frame and (not unit or frame.unit == unit) then
            self:UpdateArenaTrinket(frame)
        end
    end
end

function Mod:OnArenaCrowdControlSpellUpdate(_, unit, spellID, itemID)
    if IsSecretValue(unit) or type(unit) ~= 'string' or not unit:match('^arena%d+$') then return end
    local icon
    if itemID and not IsSecretValue(itemID) and _G.C_Item and _G.C_Item.GetItemIconByID then
        local ok, value = pcall(_G.C_Item.GetItemIconByID, itemID)
        if ok and value and not IsSecretValue(value) then icon = value end
    end
    if not icon and spellID and not IsSecretValue(spellID) then
        icon = GetSpellIconSafe(spellID)
    end
    if icon then
        self.arenaTrinketIcons = self.arenaTrinketIcons or {}
        self.arenaTrinketIcons[unit] = icon
    end
    self:OnArenaCooldownUpdate(nil, unit)
end

function Mod:ClearFrameAuras(frame)
    if not frame then return end
    HideAuraIconSet(frame.buffIcons)
    HideAuraIconSet(frame.debuffIcons)
    HideAuraIcon(frame.ccIcon)
    HideAuraIcon(frame.missingBuffIcon)
    HideAuraIcon(frame.trinketIcon)
    HideAuraIconSet(frame.drIcons)
    if ns.PF_UnbindAuraContainers then ns.PF_UnbindAuraContainers(frame) end
    if frame.ktAuraContainers then
        frame.ktAuraContainers.buffs:Hide()
        frame.ktAuraContainers.debuffs:Hide()
        frame.ktAuraContainers.cc:Hide()
    end
    if frame.dispelOverlay then frame.dispelOverlay:Hide() end
    SetDispelFrameBorder(frame, nil)
end

function Mod:GetAuraState(frame, db)
    if not frame then return nil end
    if frame.fakeUnit then
        local mode = frame.mode or "party"
        local seed = self.testAuraSeeds and self.testAuraSeeds[mode] or 0
        return GetTestAuraState(frame.fakeUnit, mode, db, seed)
    end
    if not frame.unit then return nil end
    self.auraCache = self.auraCache or {}
    local cacheMode = frame.mode or "party"
    local cached = self.auraCache[frame.unit]
    -- FIX: Removed frame._ktOutOfRange early return so auras update out of range!
    if cached and cached._ktAuraMode == cacheMode then
        return cached
    end
    local state = ScanUnitAuraState(frame.unit, db)
    state._ktAuraMode = cacheMode
    self.auraCache[frame.unit] = state
    return state
end

function Mod:UpdateFrameAuras(frame)
    if not frame then return end
    
    local db = self:GetModeDB(frame.mode or "party")
    if db and frame.ktAuraContainers then
        if frame._ktOutOfRange then
            if ns.PF_UnbindAuraContainers then ns.PF_UnbindAuraContainers(frame) end
        end

        -- AuraKit/Blizzard owns the live buff, debuff and CC buttons here. The
        -- old Lua icon pools must not be cleared on every UNIT_AURA. Keep the
        -- native container intact and only update its custom extras.
        local missingBuff = db.showAuras ~= false
            and frame.mode ~= "arenaEnemy"
            and ns.PF_ResolveMissingBuff(frame, self:GetDirectMissingBuffDisplay(frame.unit, db))
            or nil
        RenderAuraIcon(frame.missingBuffIcon, missingBuff, { r = 1, g = 0.08, b = 0.08 })
        if frame.dispelOverlay then frame.dispelOverlay:Hide() end
        SetDispelFrameBorder(frame, nil)
        if frame.mode == "arena" or frame.mode == "arenaEnemy" then
            self:UpdateArenaTrackers(frame)
        end
        return
    end
    if db then
        local showsBuffs = db.showAuras ~= false and db.showBuffs ~= false
        local showsDebuffs = db.showAuras ~= false and db.showDebuffs ~= false
        local showsCC = db.showAuras ~= false and db.showCrowdControl ~= false
        local showsMissing = db.showAuras ~= false and db.showMissingBuffs ~= false and frame.mode ~= "arenaEnemy"
        local showsDispel = db.showDispelOverlay ~= false
        local arenaMode = frame.mode == "arena" or frame.mode == "arenaEnemy"
        local tracksArena = arenaMode and (db.showArenaDR ~= false or db.showArenaTrinket ~= false)
        if not (showsBuffs or showsDebuffs or showsCC or showsMissing or showsDispel or tracksArena) then
            self:ClearFrameAuras(frame)
            self:UpdateArenaTrackers(frame)
            return
        end
        local c1 = db.dispelColorMagic or {r=0.2, g=0.6, b=1.0}
        local c2 = db.dispelColorCurse or {r=0.6, g=0.0, b=1.0}
        local c3 = db.dispelColorDisease or {r=0.6, g=0.4, b=0.0}
        local c4 = db.dispelColorPoison or {r=0.0, g=0.6, b=0.0}
        local c9 = db.dispelColorEnrage or {r=1.0, g=0.0, b=0.0}
        local c11 = db.dispelColorBleed or {r=0.8, g=0.0, b=0.0}
        
        -- Update the local DISPEL_COLORS table used throughout the file
        DISPEL_COLORS["Magic"] = c1
        DISPEL_COLORS["Curse"] = c2
        DISPEL_COLORS["Disease"] = c3
        DISPEL_COLORS["Poison"] = c4
        DISPEL_COLORS["Enrage"] = c9
        DISPEL_COLORS["Bleed"] = c11
        
        local rebuildCurve = false
        if not self._lastDispelColors then
            rebuildCurve = true
        else
            local l = self._lastDispelColors
            if l[1].r ~= c1.r or l[1].g ~= c1.g or l[1].b ~= c1.b or
               l[2].r ~= c2.r or l[2].g ~= c2.g or l[2].b ~= c2.b or
               l[3].r ~= c3.r or l[3].g ~= c3.g or l[3].b ~= c3.b or
               l[4].r ~= c4.r or l[4].g ~= c4.g or l[4].b ~= c4.b or
               l[9].r ~= c9.r or l[9].g ~= c9.g or l[9].b ~= c9.b or
               l[11].r ~= c11.r or l[11].g ~= c11.g or l[11].b ~= c11.b then
               rebuildCurve = true
            end
        end

        if rebuildCurve then
            self.DF_DispelCurve = nil
            self._lastDispelColors = {
                [1] = {r=c1.r, g=c1.g, b=c1.b},
                [2] = {r=c2.r, g=c2.g, b=c2.b},
                [3] = {r=c3.r, g=c3.g, b=c3.b},
                [4] = {r=c4.r, g=c4.g, b=c4.b},
                [9] = {r=c9.r, g=c9.g, b=c9.b},
                [11] = {r=c11.r, g=c11.g, b=c11.b}
            }
        end
        
        if self.DF_DispelCurve == nil then
            if C_CurveUtil and C_CurveUtil.CreateColorCurve then
                local curve = C_CurveUtil.CreateColorCurve()
                curve:SetType(Enum.LuaCurveType.Step)
                curve:AddPoint(0, CreateColor(0, 0, 0, 0))
                curve:AddPoint(1, CreateColor(c1.r, c1.g, c1.b, 0.8))
                curve:AddPoint(2, CreateColor(c2.r, c2.g, c2.b, 0.8))
                curve:AddPoint(3, CreateColor(c3.r, c3.g, c3.b, 0.8))
                curve:AddPoint(4, CreateColor(c4.r, c4.g, c4.b, 0.8))
                curve:AddPoint(9, CreateColor(c9.r, c9.g, c9.b, 0.8))
                curve:AddPoint(11, CreateColor(c11.r, c11.g, c11.b, 0.8))
                self.DF_DispelCurve = curve
            else
                self.DF_DispelCurve = false
            end
        end
    end
    
    LayoutFrameAuras(frame, db, frame.mode)
    if not db then
        self:ClearFrameAuras(frame)
        return
    end
    local state = self:GetAuraState(frame, db)
    if not state then
        self:ClearFrameAuras(frame)
        self:UpdateArenaTrackers(frame)
        return
    end

    -- Arena trinket/DR indicators are independent of the normal aura toggles.
    self:UpdateArenaTrackers(frame)

    if db.showAuras == false then
        HideAuraIconSet(frame.buffIcons)
        HideAuraIconSet(frame.debuffIcons)
        HideAuraIcon(frame.ccIcon)
        HideAuraIcon(frame.missingBuffIcon)
        if frame.dispelOverlay then frame.dispelOverlay:Hide() end
        local borderColor = nil
        if db.showDispelOverlay ~= false and not state.suppressDispelOverlay then
            borderColor = (state.dispelType and DISPEL_COLORS[state.dispelType]) or GetAuraDispelColor(frame.unit, state.dispelAuraInstanceID, tonumber(db.dispelOverlayAlpha) or 1.0)
        end
        SetDispelFrameBorder(frame, borderColor, tonumber(db.dispelOverlayAlpha) or 1.0, tonumber(db.dispelBorderThickness) or 2, tonumber(db.dispelGradientAlpha) or 1.0, tonumber(db.dispelGradientSize) or 0.5)
        return
    end

    local auraFitBuffs, auraFitDebuffs = 5, 5
    if ns.GetAuraFitLimits then
        auraFitBuffs, auraFitDebuffs = ns.GetAuraFitLimits(frame.GetWidth and frame:GetWidth() or nil, db, frame.mode)
    end
    for i, icon in ipairs(frame.buffIcons or {}) do
        if i <= auraFitBuffs then
            RenderAuraIcon(icon, state.buffs and state.buffs[i])
        else
            HideAuraIcon(icon)
        end
    end
    for i, icon in ipairs(frame.debuffIcons or {}) do
        if i <= auraFitDebuffs then
            local aura = state.debuffs and state.debuffs[i]
            if i == 1 and not aura and state.dispelAura and db.showDispelOverlay ~= false then
                aura = state.dispelAura
            end
            RenderAuraIcon(icon, aura, { r = 0.8, g = 0, b = 0 })
        else
            HideAuraIcon(icon)
        end
    end
    RenderAuraIcon(frame.ccIcon, db.showCrowdControl ~= false and state.cc or nil, { r = 1, g = 0.12, b = 0.12 })
    -- The cached state can predate combat; ResolveMissingBuff hides it there
    -- and keeps it for members out of range.
    RenderAuraIcon(frame.missingBuffIcon, db.showMissingBuffs ~= false
        and ns.PF_ResolveMissingBuff(frame, state.missingBuff) or nil, { r = 1, g = 0.08, b = 0.08 })

    local buffCount = math.min(auraFitBuffs, state.buffs and #state.buffs or 0)
    local debuffCount = math.min(auraFitDebuffs, state.debuffs and #state.debuffs or 0)
    if debuffCount == 0 and auraFitDebuffs > 0 and state.dispelAura and db.showDispelOverlay ~= false then
        debuffCount = 1
    end
    LayoutCenteredAuraIcons(frame, db, buffCount, debuffCount)

    if frame.dispelOverlay then frame.dispelOverlay:Hide() end
    local borderColor = nil
    if db.showDispelOverlay ~= false and not state.suppressDispelOverlay then
        borderColor = (state.dispelType and DISPEL_COLORS[state.dispelType]) or GetAuraDispelColor(frame.unit, state.dispelAuraInstanceID, tonumber(db.dispelOverlayAlpha) or 1.0)
        
        -- 255 loop removed, relying on GetAuraDispelColor logic or state.dispelType

        if not borderColor and state.debuffs and #state.debuffs > 0 then
            for _, aura in ipairs(state.debuffs) do
                if aura.isBossDebuff then
                    borderColor = { r = 0.8, g = 0.1, b = 0.1, a = tonumber(db.dispelOverlayAlpha) or 1.0 }
                    break
                end
            end
        end
        -- GetAuraSlots fallback removed
    end
    SetDispelFrameBorder(frame, borderColor, tonumber(db.dispelOverlayAlpha) or 1.0, tonumber(db.dispelBorderThickness) or 2, tonumber(db.dispelGradientAlpha) or 1.0, tonumber(db.dispelGradientSize) or 0.5)
end

-- The incremental AuraKit builder temporarily leaves a fresh roster frame on
-- the manual aura renderer. Once the native bundle is complete, retire only
-- those legacy icons and refresh the custom extras; ClearFrameAuras cannot be
-- used here because it would also unbind the newly finished native containers.
function ns.PF_OnAuraContainersReady(frame)
    if not frame then return end
    HideAuraIconSet(frame.buffIcons)
    HideAuraIconSet(frame.debuffIcons)
    HideAuraIcon(frame.ccIcon)
    Mod:UpdateFrameAuras(frame)
end

function Mod:GetAuraSpellCatalog(mode)
    local db = self:GetModeDB(mode or "party")
    local entries = {}
    local seen = {}

    local function AddEntry(spellID, auraType, name, icon)
        spellID = tonumber(spellID)
        if not spellID or seen[spellID] then return end
        seen[spellID] = true
        entries[#entries + 1] = {
            spellID = spellID,
            auraType = auraType or "aura",
            name = GetSpellNameSafe(spellID, name),
            icon = GetSpellIconSafe(spellID, icon),
        }
    end

    for _, rule in pairs(MISSING_BUFF_RULES) do
        AddEntry((rule.spellIDs and rule.spellIDs[1]) or nil, "missing", rule.name, rule.icon)
    end
    for _, entry in ipairs(SAMPLE_AURA_CATALOG) do
        AddEntry(entry.spellID, entry.auraType, entry.name, entry.icon)
    end
    if db and type(db.auraSpellCatalog) == "table" then
        for _, entry in pairs(db.auraSpellCatalog) do
            if type(entry) == "table" then
                AddEntry(entry.spellID, entry.auraType, entry.name, entry.icon)
            end
        end
    end

    table.sort(entries, function(a, b)
        local an = a.name or ""
        local bn = b.name or ""
        if an == bn then return (a.spellID or 0) < (b.spellID or 0) end
        return an < bn
    end)
    return entries
end

function Mod:IsAuraSpellVisible(mode, spellID)
    return AuraSpellIsVisible(self:GetModeDB(mode or "party"), spellID)
end

function Mod:DebugAuraSpellClick(mode, spellID, enabled, source)
    self:EnsureDB()
    DebugAuraSpellPrint(self.db, string.format("ui click source=%s mode=%s spellID=%s enabled=%s currentlyVisible=%s", tostring(source), tostring(mode), tostring(spellID), tostring(enabled), tostring(self:IsAuraSpellVisible(mode, spellID))))
end

function Mod:SetAuraSpellVisible(mode, spellID, visible)
    mode = NormalizeMode(mode or "party")
    local db = self:GetModeDB(mode)
    if not db then return false end
    if type(db.auraSpellVisibility) ~= "table" then
        db.auraSpellVisibility = {}
    end
    spellID = tonumber(spellID)
    if not spellID then return false end
    local key = tostring(spellID)
    local before = db.auraSpellVisibility[key]
    if visible == false then
        db.auraSpellVisibility[key] = false
    else
        db.auraSpellVisibility[key] = nil
    end
    DebugAuraSpellPrint(self.db, string.format("set mode=%s spellID=%s visible=%s before=%s after=%s", tostring(mode), tostring(spellID), tostring(visible), tostring(before), tostring(db.auraSpellVisibility[key])))
    self.auraCache = {}
    local ok, reason = self:ApplyLayout(mode)
    DebugAuraSpellPrint(self.db, string.format("apply mode=%s ok=%s reason=%s cacheCleared=true", tostring(mode), tostring(ok), tostring(reason)))
    return ok, reason
end

function Mod:ResetAuraSpellVisibility(mode)
    mode = NormalizeMode(mode or "party")
    local db = self:GetModeDB(mode)
    if not db then return false end
    db.auraSpellVisibility = {}
    DebugAuraSpellPrint(self.db, "reset mode=" .. tostring(mode))
    self.auraCache = {}
    return self:ApplyLayout(mode)
end

function Mod:DumpAuraSpellDebug(mode)
    mode = NormalizeMode(mode or "party")
    self:EnsureDB()
    local modeDB = self:GetModeDB(mode)
    local hidden = {}
    if modeDB and type(modeDB.auraSpellVisibility) == "table" then
        for spellID, visible in pairs(modeDB.auraSpellVisibility) do
            if visible == false then
                hidden[#hidden + 1] = tostring(spellID)
            end
        end
    end
    table.sort(hidden)
    DebugAuraSpellPrint(self.db, string.format("dump mode=%s hidden=%s", tostring(mode), (#hidden > 0 and table.concat(hidden, ", ") or "none")))
    for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
        if frame:IsShown() and frame.unit then
            local state = self:GetAuraState(frame, modeDB)
            DebugAuraSpellPrint(self.db, string.format("frame unit=%s buffs=%d debuffs=%d cc=%s missing=%s", tostring(frame.unit), #(state and state.buffs or {}), #(state and state.debuffs or {}), tostring(state and state.cc and state.cc.spellID), tostring(state and state.missingBuff and state.missingBuff.spellID)))
            local border = frame.dispelBorder
            local borderShown = border and border[1] and border[1]:IsShown() and "shown" or "hidden"
            local gradientShown = border and border.gradientTop and border.gradientTop:IsShown() and "shown" or "hidden"
            DebugAuraSpellPrint(self.db, string.format("  dispelBorder type=%s auraID=%s edge=%s gradient=%s outOfRange=%s layout=%sx%s", tostring(state and state.dispelType), tostring(state and state.dispelAuraInstanceID), borderShown, gradientShown, tostring(frame._ktOutOfRange == true), tostring(frame._layoutWidth), tostring(frame._layoutHeight)))
            for i, aura in ipairs((state and state.buffs) or {}) do
                DebugAuraSpellPrint(self.db, string.format("  buff[%d] spellID=%s icon=%s", i, tostring(aura.spellID), tostring(aura.icon)))
            end
            for i, aura in ipairs((state and state.debuffs) or {}) do
                DebugAuraSpellPrint(self.db, string.format("  debuff[%d] spellID=%s icon=%s dispel=%s", i, tostring(aura.spellID), tostring(aura.icon), tostring(aura.dispelType)))
            end
        end
    end
end

function Mod:SetAuraSpellDebug(enabled)
    self:EnsureDB()
    self.db.debugAuraSpells = enabled == true
    DebugAuraSpellPrint(self.db, self.db.debugAuraSpells and "enabled" or "disabled", true)
end

ns.SetRaidTargetIcon = function(texture, index)
    if not texture or not index then return false end
    texture:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    if SetRaidTargetIconTexture then
        SetRaidTargetIconTexture(texture, index)
        return true
    end
    if IsSecretValue(index) then return false end
    local col = ((index - 1) % 4) / 4
    local row = math.floor((index - 1) / 4) / 4
    texture:SetTexCoord(col, col + 0.25, row, row + 0.25)
    return true
end

ns.GetUnitNameKey = function(unit)
    if not (unit and UnitName) then return nil end
    local ok, name, realm = pcall(UnitName, unit)
    if not (ok and name and not IsSecretValue(name)) then return nil end
    if realm and realm ~= "" and not IsSecretValue(realm) then
        return string.lower(tostring(name) .. "-" .. tostring(realm)), string.lower(tostring(name))
    end
    return string.lower(tostring(name)), nil
end

ns.SafePublicEquals = function(left, right)
    if IsSecretValue(left) or IsSecretValue(right) then return false end
    if left and right then
        local ok, same = pcall(function()
            return left == right
        end)
        return ok and same == true
    end
    return false
end

ns.UnitTokenMatches = function(unit, token, guid, unitNameKey, shortNameKey)
    if UnitIsUnit then
        local ok, same = pcall(UnitIsUnit, unit, token)
        if ok and not IsSecretValue(same) and same == true then
            return true
        end
    end

    if guid and UnitGUID then
        local okTokenGuid, tokenGuid = pcall(UnitGUID, token)
        if okTokenGuid and ns.SafePublicEquals(tokenGuid, guid) then
            return true
        end
    end

    if unitNameKey then
        local tokenNameKey, tokenShortNameKey = ns.GetUnitNameKey(token)
        return ns.SafePublicEquals(tokenNameKey, unitNameKey)
            or (shortNameKey and ns.SafePublicEquals(tokenShortNameKey, shortNameKey))
            or (shortNameKey and ns.SafePublicEquals(tokenNameKey, shortNameKey))
            or ns.SafePublicEquals(tokenShortNameKey, unitNameKey)
    end

    return false
end

ns.GetUnitRaidTargetIndex = function(unit)
    if not (unit and GetRaidTargetIndex) then return nil end

    local ok, index = pcall(GetRaidTargetIndex, unit)
    if ok and index then
        return index
    end

    -- Group-unit frames use standard tokens (partyN/raidN/player/arenaN). A
    -- marker set on them is always reported by the direct call above, so the
    -- nameplate enumeration below can never find them and is pure overhead
    -- (43 token lookups with pcalls per frame per refresh, 40+ frames in raid).
    if unit == "player"
        or unit:match("^party%d+$")
        or unit:match("^raid%d+$")
        or unit:match("^arena%d+$") then
        return nil
    end

    local guid
    if UnitGUID then
        local okGuid, value = pcall(UnitGUID, unit)
        if okGuid and value and not IsSecretValue(value) then
            guid = value
        end
    end
    local unitNameKey, shortNameKey = ns.GetUnitNameKey(unit)

    local candidates = { "target", "focus", "mouseover" }
    for _, token in ipairs(candidates) do
        if ns.UnitTokenMatches(unit, token, guid, unitNameKey, shortNameKey) then
            ok, index = pcall(GetRaidTargetIndex, token)
            if ok and index then
                return index
            end
        end
    end

    -- Never enumerate C_NamePlate.GetNamePlates() here. Its returned table may
    -- be restricted during PvP. Fixed unit tokens provide the same lookup while
    -- keeping all iteration on a KUI-owned numeric range.
    for i = 1, 40 do
        local token = "nameplate" .. i
        if UnitExists and UnitExists(token)
            and ns.UnitTokenMatches(unit, token, guid, unitNameKey, shortNameKey) then
            ok, index = pcall(GetRaidTargetIndex, token)
            if ok and index then
                return index
            end
        end
    end

    return nil
end

ns.SetLeaderIcon = function(icon, state)
    if not icon then return end
    if state == "leader" then
        icon.texture:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
        icon.texture:SetTexCoord(0, 1, 0, 1)
        icon:Show()
    elseif state == "assistant" then
        icon.texture:SetTexture("Interface\\GroupFrame\\UI-Group-AssistantIcon")
        icon.texture:SetTexCoord(0, 1, 0, 1)
        icon:Show()
    else
        icon:Hide()
    end
end

ns.SetReadyCheckIcon = function(icon, status)
    if not icon then return end
    local texture
    if status == "ready" then
        texture = "Interface\\RaidFrame\\ReadyCheck-Ready"
    elseif status == "notready" then
        texture = "Interface\\RaidFrame\\ReadyCheck-NotReady"
    elseif status == "waiting" then
        texture = "Interface\\RaidFrame\\ReadyCheck-Waiting"
    end
    if texture then
        icon.texture:SetTexture(texture)
        icon.texture:SetTexCoord(0, 1, 0, 1)
        icon:Show()
    else
        icon:Hide()
    end
end

ns.SetPvPIcon = function(icon, faction)
    if not icon then return end
    if faction == "Horde" or faction == "Alliance" then
        icon.texture:SetTexture(PVP_ICON_PATH .. faction .. ".png")
        icon.texture:SetTexCoord(0, 1, 0, 1)
        icon:Show()
    else
        icon:Hide()
    end
end

function Mod:UpdateFrameIndicators(frame, data)
    if not frame then return end
    local db = self:GetModeDB(frame.mode or "party")
    if data then
        local index = frame.fakeUnit and frame.fakeUnit.index or 1
        ns.SetLeaderIcon(frame.leaderIcon, db.showLeaderIcon ~= false and (index == 1 and "leader" or (index == 2 and "assistant" or nil)) or nil)
        if db.showRaidTargetIcon ~= false and index % 5 == 0 then
            ns.SetRaidTargetIcon(frame.raidTargetIcon.texture, ((index - 1) % 8) + 1)
            frame.raidTargetIcon:Show()
        else
            frame.raidTargetIcon:Hide()
        end
        if db.showReadyCheckIcon ~= false and not data.status and index % 6 == 0 then
            local status = index % 12 == 0 and "notready" or "ready"
            ns.SetReadyCheckIcon(frame.readyCheckIcon, status)
        else
            frame.readyCheckIcon:Hide()
        end
        ns.SetPvPIcon(frame.pvpIcon, nil)
        return
    end

    local unit = frame.unit
    if not IsUnitUsable(unit) then
        frame._lastLeaderState = nil
        ns.SetLeaderIcon(frame.leaderIcon, nil)
        frame.raidTargetIcon:Hide()
        frame.readyCheckIcon:Hide()
        ns.SetPvPIcon(frame.pvpIcon, nil)
        return
    end

    local leaderState
    if db.showLeaderIcon ~= false then
        local readable
        leaderState, readable = ReadGroupLeaderState(unit)
        if readable then
            frame._lastLeaderState = leaderState
        else
            -- Tainted execution (typically in combat) makes leader queries return
            -- secret values. Keep the last readable state instead of blanking the
            -- icon, matching the last state read out of combat.
            leaderState = frame._lastLeaderState
            if not leaderState and not frame._leaderReadPending then
                -- The update path can be tainted (PvP/in-combat identity reads).
                -- Re-query in a fresh, untainted C_Timer context so plain booleans
                -- come back and the icon can finally be populated.
                frame._leaderReadPending = true
                local pendingUnit = unit
                C_Timer.After(0, function()
                    frame._leaderReadPending = nil
                    if frame.unit ~= pendingUnit then return end
                    local pendingState, pendingReadable = ReadGroupLeaderState(pendingUnit)
                    if pendingReadable then
                        frame._lastLeaderState = pendingState
                        ns.SetLeaderIcon(frame.leaderIcon, pendingState)
                        return
                    end
                    -- Keep a valid icon during a transient protected read.
                    ns.SetLeaderIcon(frame.leaderIcon, frame._lastLeaderState)
                end)
            end
        end
    else
        frame._lastLeaderState = nil
    end
    ns.SetLeaderIcon(frame.leaderIcon, leaderState)

    if db.showRaidTargetIcon ~= false and GetRaidTargetIndex then
        local index = ns.GetUnitRaidTargetIndex(unit)
        if index then
            ns.SetRaidTargetIcon(frame.raidTargetIcon.texture, index)
            frame.raidTargetIcon:Show()
        else
            frame.raidTargetIcon:Hide()
        end
    else
        frame.raidTargetIcon:Hide()
    end

    if db.showReadyCheckIcon ~= false and GetReadyCheckStatus then
        local ok, status = pcall(GetReadyCheckStatus, unit)
        if ok and not IsSecretValue(status) then
            ns.SetReadyCheckIcon(frame.readyCheckIcon, status)
        else
            frame.readyCheckIcon:Hide()
        end
    else
        frame.readyCheckIcon:Hide()
    end
    ns.SetPvPIcon(frame.pvpIcon, self.db.showPvPIcon == true and GetPvPFaction(unit) or nil)
end

function Mod:GetUnits(mode)
    mode = NormalizeMode(mode)
    local units = {}

    if self.testMode[mode] then
        local db = self:GetModeDB(mode)
        local includePlayer = not IsRaidMode(mode) and db.showPlayer ~= false
        local isArenaMode = mode == "arena" or mode == "arenaEnemy"
        local count = IsRaidMode(mode) and (tonumber(db.raidTestFrameCount) or (mode == "raid40" and 40 or 20)) or (isArenaMode and 3 or (mode == "boss" and 5 or (includePlayer and 5 or 4)))
        count = math.max(1, math.min(IsRaidMode(mode) and 40 or 5, count))
        local middle = math.floor(count / 2) + 1
        units.layoutCount = count
        for i = 1, count do
            units[#units + 1] = { fake = true, index = i, slot = i, isPlayer = includePlayer and i == middle }
        end
        return units
    end

    if mode == "boss" then
        -- Bind every boss token out of combat (like arenaEnemy): encounters
        -- usually start in combat, when unit attributes can no longer change.
        -- UnitWatch reveals each frame as soon as its bossN exists.
        for i = 1, 5 do
            units[#units + 1] = "boss" .. i
        end
        units.layoutCount = 5
    elseif mode == "arenaEnemy" then
        for i = 1, 5 do
            local unit = 'arena' .. i
            -- Opponent tokens are disclosed asynchronously after entering arena.
            -- Bind all secure tokens before combat so UnitWatch can reveal them.
            units[#units + 1] = unit
        end
        local opponentCount = 3
        if GetNumArenaOpponentSpecs then
            local ok, count = pcall(GetNumArenaOpponentSpecs)
            count = ok and not IsSecretValue(count) and tonumber(count) or nil
            if count and count > 0 then
                opponentCount = math.max(1, math.min(5, count))
            end
        end
        units.layoutCount = opponentCount
    elseif mode == 'arena' and IsInRaid and IsInRaid() then
        -- Some arena types expose the allied roster through raidN rather than
        -- partyN. Still render those units with the dedicated Arena profile.
        local db = self:GetModeDB(mode)
        local total = math.min(5, self:GetAccessibleGroupCount())
        for i = 1, total do
            local unit = 'raid' .. i
            if IsUnitUsable(unit) then
                local isPlayer = false
                if UnitIsUnit then
                    local ok, same = pcall(UnitIsUnit, unit, 'player')
                    isPlayer = ok and not IsSecretValue(same) and same == true
                end
                if db.showPlayer ~= false or not isPlayer then
                    units[#units + 1] = unit
                end
            end
        end
        SortGroupUnitsByRole(units)
        units.roleSorted = true
        if db.growDirection == 'HORIZONTAL' and db.growthAnchor == 'CENTER' then
            units.layoutCount = db.showPlayer ~= false and 3 or 2
            units.visibleLayoutCount = #units
        end
    elseif IsRaidMode(mode) then
        local total = self:GetAccessibleGroupCount()
        local db = self:GetModeDB(mode)
        if db and db.raidUseGroups ~= false and GetRaidRosterInfo then
            local ppg = tonumber(db.raidPlayersPerRow) or 5
            local subgroupCounts = {}
            local maxSlot = 0
            for i = 1, math.min(total, 40) do
                local unit = "raid" .. i
                if IsUnitUsable(unit) then
                    local subgroup = self:GetRosterSubgroup(i, math.ceil(i / ppg))
                    if subgroup < 1 or subgroup > 8 then
                        subgroup = math.ceil(i / ppg)
                    end
                    subgroupCounts[subgroup] = (subgroupCounts[subgroup] or 0) + 1
                    local slot = ((subgroup - 1) * ppg) + subgroupCounts[subgroup]
                    maxSlot = math.max(maxSlot, slot)
                    units[#units + 1] = { unit = unit, slot = slot, subgroup = subgroup }
                end
            end
            units.layoutCount = maxSlot
            return units
        else
            for i = 1, math.min(total, 40) do
                local unit = "raid" .. i
                if IsUnitUsable(unit) then
                    units[#units + 1] = unit
                end
            end
        end
    else
        local db = self:GetModeDB(mode)
        if db.showPlayer ~= false then
            for i = 1, 4 do
                local unit = "party" .. i
                if IsUnitUsable(unit) then
                    units[#units + 1] = unit
                end
            end
            if IsUnitUsable("player") then
                units[#units + 1] = "player"
            end
            SortGroupUnitsByRole(units)
            units.roleSorted = true
            if db.growDirection == "HORIZONTAL" and db.growthAnchor == "CENTER" then
                units.layoutCount = mode == "arena" and 3 or 5
                units.visibleLayoutCount = mode == "arena" and 3 or 5
                
                local playerUnit = nil
                local others = {}
                for i=1, #units do
                    local u = units[i]
                    if u then
                        local unitToken = type(u) == "table" and u.unit or u
                        local isP = false
                        if UnitIsUnit then
                            local ok, same = pcall(UnitIsUnit, unitToken, 'player')
                            isP = ok and same == true
                        end
                        if isP then
                            playerUnit = u
                        else
                            table.insert(others, u)
                        end
                    end
                end
                
                for i = 1, #units do units[i] = nil end
                
                if mode == "arena" then
                    units[2] = playerUnit or "player"
                    local pattern = {1, 3}
                    for i, u in ipairs(others) do
                        if pattern[i] then units[pattern[i]] = u end
                    end
                else
                    units[3] = playerUnit or "player"
                    local pattern = {2, 4, 1, 5}
                    for i, u in ipairs(others) do
                        if pattern[i] then units[pattern[i]] = u end
                    end
                end
            end
        else
            for i = 1, 4 do
                local unit = "party" .. i
                if IsUnitUsable(unit) then
                    units[#units + 1] = unit
                end
            end
            SortGroupUnitsByRole(units)
            units.roleSorted = true
            if db.growDirection == "HORIZONTAL" and db.growthAnchor == "CENTER" then
                units.layoutCount = mode == "arena" and 3 or 4
                units.visibleLayoutCount = mode == "arena" and 3 or 4
                
                local others = {}
                for i=1, #units do
                    if units[i] then table.insert(others, units[i]) end
                end
                for i = 1, #units do units[i] = nil end
                
                if mode == "arena" then
                    local pattern = {2, 1, 3}
                    for i, u in ipairs(others) do
                        if pattern[i] then units[pattern[i]] = u end
                    end
                else
                    local pattern = {2, 3, 1, 4}
                    for i, u in ipairs(others) do
                        if pattern[i] then units[pattern[i]] = u end
                    end
                end
            end
        end
    end

    -- Arena/PvP exposes the same player through both the party and player tokens
    -- (and sometimes raid tokens during a skirmish). Drop any duplicate occupant
    -- so one player can never occupy two frames and "eat" another member's slot.
    -- This is what caused two identical nameplates until a /reload. Runs before
    -- role-sort / MovePlayerToMiddle so the surviving token still participates in
    -- that ordering (the "player" token is deliberately preferred when present).
    do
        local function RosterKey(u)
            if type(u) == "table" and u.fake then
                return "fake:" .. tostring(u.index or u.slot or 0)
            end
            local token = type(u) == "table" and u.unit or u
            if type(token) ~= "string" then return nil end
            -- PvP secrecy: UnitGUID/UnitName can return secret values. Gate with
            -- IsSecretValue BEFORE any boolean test, so the resulting table key is
            -- always a clean string and the sets here stay iterable while tainted.
            if UnitGUID then
                local ok, guid = pcall(UnitGUID, token)
                if ok and guid and not IsSecretValue(guid) then
                    return "guid:" .. tostring(guid)
                end
            end
            if UnitName then
                local ok, name, realm = pcall(UnitName, token)
                if ok and name and not IsSecretValue(name) then
                    local realmSuffix
                    if realm and not IsSecretValue(realm) then
                        realmSuffix = tostring(realm)
                    else
                        realmSuffix = ""
                    end
                    return "name:" .. tostring(name) .. ":" .. realmSuffix
                end
            end
            return "unit:" .. token
        end
        local seen = {}
        local uniq = {}
        for _, u in ipairs(units) do
            local k = RosterKey(u)
            if not k or not seen[k] then
                seen[k] = true
                uniq[#uniq + 1] = u
            end
        end
        if #uniq ~= #units then
            for i = 1, #units do units[i] = nil end
            for i, u in ipairs(uniq) do units[i] = u end
        end
    end

    if IsRaidMode(mode) and self.db[mode].sortEnabled ~= false then
        -- Read each member once: the comparator runs a few hundred times for a
        -- full raid and used to query role, class and name on every call.
        local byClass, byName = self.db[mode].sortByClass, self.db[mode].sortAlphabetical
        local rank, class, label = {}, {}, {}
        for _, entry in ipairs(units) do
            local unit = type(entry) == "table" and entry.unit or entry
            if unit ~= nil and rank[unit] == nil then
                rank[unit] = ROLE_ORDER[GetAccessibleUnitRole(unit)] or 9
                if byClass then class[unit] = tostring(GetUnitClassToken(unit) or "") end
                if byName then label[unit] = GetAccessibleUnitNameForSort(unit) end
            end
        end
        table.sort(units, function(a, b)
            local unitA = type(a) == "table" and a.unit or a
            local unitB = type(b) == "table" and b.unit or b
            if unitA == nil or unitB == nil then return tostring(unitA) < tostring(unitB) end
            if rank[unitA] ~= rank[unitB] then return rank[unitA] < rank[unitB] end
            if byClass and class[unitA] ~= class[unitB] then return class[unitA] < class[unitB] end
            if byName then return label[unitA] < label[unitB] end
            return tostring(unitA) < tostring(unitB)
        end)
    end

    if not units.layoutCount and not units.roleSorted then
        MovePlayerToMiddle(units)
    end

    return units
end

function Mod:GetRosterSubgroup(index, fallback)
    if not GetRaidRosterInfo then return fallback end
    local ok, _, _, subgroup = pcall(GetRaidRosterInfo, index)
    if not ok or IsSecretValue(subgroup) then return fallback end
    subgroup = tonumber(subgroup)
    if subgroup and subgroup >= 1 and subgroup <= 8 then
        return subgroup
    end
    return fallback
end

function Mod:GetPlayerRaidSubgroup(total, ppg)
    if not UnitGUID then return nil end
    local playerOK, playerGUID = pcall(UnitGUID, "player")
    if not playerOK or not playerGUID or IsSecretValue(playerGUID) then return nil end

    for i = 1, math.min(total or 0, 40) do
        local unit = "raid" .. i
        local guidOK, guid = pcall(UnitGUID, unit)
        if guidOK and guid and not IsSecretValue(guid) and guid == playerGUID then
            return self:GetRosterSubgroup(i, math.ceil(i / (ppg or 5)))
        end
    end
    return nil
end

function Mod:GetOwnGroupUnits(mode)
    mode = NormalizeMode(mode)
    local units = {}
    if not IsRaidMode(mode) then return units end

    local db = self:GetModeDB(mode)
    if not (db and db.raidPopOutOwnGroup == true and db.raidUseGroups ~= false) then
        return units
    end

    local ppg = math.max(1, math.min(5, tonumber(db.raidPlayersPerRow) or 5))
    units.layoutCount = ppg

    if self.testMode[mode] then
        for i = 1, ppg do
            units[#units + 1] = { fake = true, index = i, slot = i, isPlayer = i == math.ceil(ppg / 2), ownGroup = true, subgroup = 1 }
        end
        units.subgroup = 1
        return units
    end

    local total = self:GetAccessibleGroupCount()
    local playerSubgroup = self:GetPlayerRaidSubgroup(total, ppg)
    if not playerSubgroup then return units end

    for i = 1, math.min(total, 40) do
        local unit = "raid" .. i
        if IsUnitUsable(unit) then
            local subgroup = self:GetRosterSubgroup(i, math.ceil(i / ppg))
            if subgroup == playerSubgroup then
                units[#units + 1] = { unit = unit, slot = #units + 1, subgroup = subgroup, ownGroup = true }
            end
        end
    end

    units.subgroup = playerSubgroup
    units.layoutCount = math.max(ppg, #units)
    return units
end

function Mod:GetLayoutCount(mode, units)
    local count = units and (units.layoutCount or #units) or 0
    for _, unit in ipairs(units or {}) do
        if type(unit) == "table" and unit.slot and unit.slot > count then
            count = unit.slot
        end
    end
    return count
end

-- The unit frames module spawns KullThranUI_UF_Boss1..5 and clears their
-- unit attribute when its boss frames are disabled, so a bound unit means
-- those frames own the encounter bosses.
function Mod:IsUnitFramesBossActive()
    local frame = _G.KullThranUI_UF_Boss1
    if not (frame and frame.GetAttribute) then return false end
    local ok, unit = pcall(frame.GetAttribute, frame, "unit")
    return ok and unit ~= nil
end

-- The boss pool keeps boss1..boss5 bound with UnitWatch outside encounters so
-- an encounter that starts in combat still shows its frames.
function Mod:IsBossPoolReserved()
    if self.testMode and self.testMode.boss then return false end
    local db = self:GetModeDB("boss")
    if not db or db.enable == false then return false end
    if self:HasActiveTestMode() then return false end
    return not self:IsUnitFramesBossActive()
end

function Mod:GetModeVisibility(mode)
    local db = self:GetModeDB(mode)
    if self.testMode and self.testMode[mode] then return true end
    if not db or db.enable == false then return false end
    if self:HasActiveTestMode() then return false end
    local inArena = self:IsArenaContext()
    if mode == "arenaEnemy" then
        return inArena
    end
    if mode == "boss" then
        -- KullThranUI_UnitFrames already draws boss1..boss5; showing this
        -- pool as well renders every encounter boss twice.
        if self:IsUnitFramesBossActive() then return false end
        return IsEncounterInProgress and IsEncounterInProgress() == true
    end
    local liveMode = GetLiveGroupMode()
    if liveMode then
        return mode == liveMode
    end
    if IsRaidMode(mode) then
        local total = self:GetAccessibleGroupCount()
        return mode == "raid40" and total > 25 or (total > 0 and total <= 25)
    end
    if mode == "arena" then
        return inArena
    end
    return not (IsInRaid and IsInRaid()) and not inArena
end

function Mod:GetContainerSize(mode, count)
    local db = self:GetModeDB(mode)
    count = count or #self:GetUnits(mode)
    if count <= 0 then
        count = IsRaidMode(mode) and (mode == "raid40" and 40 or 20)
            or ((mode == "arena" or mode == "arenaEnemy") and 3 or 5)
    end

    local w = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local h = (tonumber(db.frameHeight) or 64) * (tonumber(db.frameScale) or 1)
    local spacing = tonumber(db.frameSpacing) or 2
    local cols
    local groupHeaderH = 0
    if IsRaidMode(mode) then
        if db.raidUseGroups ~= false then
            local ppg = tonumber(db.raidPlayersPerRow) or 5
            cols = math.ceil(count / ppg)
            local maxGroups = tonumber(db.raidGroupsPerRow) or 8
            if cols > maxGroups then cols = maxGroups end
            groupHeaderH = 18
        else
            cols = math.max(1, math.min(count, tonumber(db.raidGroupsPerRow) or 5))
        end
    elseif db.growDirection == "VERTICAL" then
        cols = 1
    else
        cols = count
    end
    cols = math.max(1, math.min(cols, count))
    local rows = math.ceil(count / cols)
    if IsRaidMode(mode) and db.raidUseGroups ~= false then
        local ppg = tonumber(db.raidPlayersPerRow) or 5
        rows = ppg
    end
    local auraReserve = GetExternalAuraReserve(db, mode)
    local layoutSpacing = spacing
    if mode == "party" and auraReserve > 0 then
        layoutSpacing = math.max(spacing, 6)
    end
    return (cols * w) + ((cols - 1) * spacing), (rows * (h + auraReserve)) + ((rows - 1) * layoutSpacing) + groupHeaderH, cols, rows
end

-- Grid cell of a slot. This is the only part of PositionFrame that depends on
-- the roster: everything else comes from the settings.
function Mod:GetSlotPlacement(index, count, mode, visibleCount, layoutKind)
    local db = self:GetModeDB(mode)
    local width = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local spacing = tonumber(db.frameSpacing) or 2
    local _, _, cols = self:GetContainerSize(mode, count)
    local col, row
    local groupHeaderH = 0
    local centerOffsetX = 0
    if layoutKind == "ownGroup" then
        col = 0
        row = math.max(0, index - 1)
        groupHeaderH = 18
    elseif IsRaidMode(mode) and db.raidUseGroups ~= false then
        local ppg = tonumber(db.raidPlayersPerRow) or 5
        local maxGroups = tonumber(db.raidGroupsPerRow) or 8
        local groupIndex = math.floor((index - 1) / ppg)
        local memberIndex = (index - 1) % ppg
        col = groupIndex % maxGroups
        row = memberIndex + math.floor(groupIndex / maxGroups) * ppg
        groupHeaderH = 18
    else
        col = (index - 1) % cols
        row = math.floor((index - 1) / cols)
        if not IsRaidMode(mode) and db.growDirection == "HORIZONTAL" and db.growthAnchor == "CENTER" then
            visibleCount = math.max(1, math.min(tonumber(visibleCount) or count or 1, count or 1))
            if visibleCount < count then
                centerOffsetX = ((count - visibleCount) * (width + spacing)) * 0.5
            end
        end
    end
    return col, row, groupHeaderH, centerOffsetX
end

-- Identifies a frame's current placement. ApplyLayout (settings, profile and
-- style changes) bumps the generation, which outdates every frame at once.
function Mod:GetPlacementKey(container, index, count, mode, visibleCount, layoutKind)
    local col, row, _, centerOffsetX = self:GetSlotPlacement(index, count, mode, visibleCount, layoutKind)
    return table.concat({ container and container._ktLayoutGen or 0, col, row, centerOffsetX }, ":")
end

function Mod:PositionFrame(frame, parent, index, count, mode, visibleCount, layoutKind)
    local db = self:GetModeDB(mode)
    local width = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local height = (tonumber(db.frameHeight) or 64) * (tonumber(db.frameScale) or 1)
    local spacing = tonumber(db.frameSpacing) or 2
    local padding = math.max(0, tonumber(db.framePadding) or 0)
    local powerHeight = math.max(4, math.min(8, tonumber(db.powerBarHeight) or (height * 0.12)))
    local showPower = db.showPowerBar == true
    local col, row, groupHeaderH, centerOffsetX = self:GetSlotPlacement(index, count, mode, visibleCount, layoutKind)
    frame._ktPlacement = self:GetPlacementKey(parent, index, count, mode, visibleCount, layoutKind)

    frame:ClearAllPoints()
    local auraReserve = GetExternalAuraReserve(db, mode)
    local compactPartySpacing = spacing
    if mode == "party" and auraReserve > 0 then
        compactPartySpacing = math.max(spacing, 6)
    end
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", centerOffsetX + (col * (width + spacing)), -(row * (height + auraReserve + compactPartySpacing)) - groupHeaderH)
    frame:SetSize(width, height)
    frame._layoutWidth = width
    frame._layoutHeight = height

    if frame.specIconFrame then
        frame.specIconFrame:ClearAllPoints()
        local specIconSize = math.max(36, height)
        local specSide = db and db.arenaSpecIconSide or "LEFT"
        frame.specIconFrame:SetSize(specIconSize, specIconSize)
        if specSide == "LEFT" then
            frame.specIconFrame:SetPoint('RIGHT', frame, 'LEFT', -4, 0)
        else
            frame.specIconFrame:SetPoint('LEFT', frame, 'RIGHT', 4, 0)
        end
        if mode ~= 'arenaEnemy' then
            frame.specIconFrame:Hide()
        end
    end

    frame.health:ClearAllPoints()
    frame.power:ClearAllPoints()
    local portraitLeftInset = 0
    local portraitRightInset = 0
    local portraitMetrics = ns.PF_Portrait.GetMetrics(db, height)
    if portraitMetrics.show and portraitMetrics.side == "left" then
        portraitLeftInset = portraitMetrics.inset
    elseif portraitMetrics.show then
        portraitRightInset = portraitMetrics.inset
    end
    frame.health:SetPoint("TOPLEFT", frame, "TOPLEFT", padding + portraitLeftInset, -padding)
    frame.health:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -padding - portraitRightInset, -padding)
    if showPower then
        frame.power:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", padding + portraitLeftInset, padding)
        frame.power:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -padding - portraitRightInset, padding)
        frame.power:SetHeight(powerHeight)
        frame.health:SetPoint("BOTTOMRIGHT", frame.power, "TOPRIGHT", 0, 1)
    else
        frame.health:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -padding, padding)
        frame.power:SetHeight(powerHeight)
    end
    ns.PF_Portrait.ApplyLayout(frame, db, width, height, padding)

    local maxName = IsRaidMode(mode) and math.floor(height * 0.40) or nil
    local maxValue = IsRaidMode(mode) and math.floor(height * 0.35) or nil

    ApplyTextStyle(frame.nameText, db, "nameFontSize", 15, maxName)
    ApplyTextStyle(frame.valueText, db, "healthTextFontSize", 12, maxValue)
    ApplyTextStyle(frame.statusText, db, "healthTextFontSize", 12, maxValue)

    local innerWidth = math.max(1, width - (padding * 2) - portraitLeftInset - portraitRightInset)
    local roleIconAtRight = portraitMetrics.show
    local roleIconRightReserve = roleIconAtRight and 28 or 0
    local textInnerWidth = math.max(1, innerWidth - roleIconRightReserve)
    frame.nameText:ClearAllPoints()
    frame.valueText:ClearAllPoints()
    local nx = tonumber(db.nameOffsetX) or 0
    local ny = tonumber(db.nameOffsetY) or 0
    local hx = tonumber(db.healthOffsetX) or 0
    local hy = tonumber(db.healthOffsetY) or 0

    local statusValueWidth = math.min(70, textInnerWidth)
    if height >= 70 or (width < 140 and height >= 40) then
        local textCenterX = -(roleIconRightReserve * 0.5)
        frame._nameMaxChars = math.max(3, math.floor(textInnerWidth / ((tonumber(db.nameFontSize) or 15) * 0.58)))
        frame.nameText:SetJustifyH("CENTER")
        frame.nameText:SetPoint("CENTER", frame.health, "CENTER", textCenterX + nx, 10 + ny)
        frame.nameText:SetWidth(math.max(1, textInnerWidth - 12))
        frame.nameText:SetHeight(18)
        frame.valueText:SetJustifyH("CENTER")
        frame.valueText:SetPoint("CENTER", frame.health, "CENTER", textCenterX + hx, -10 + hy)
        frame.valueText:SetWidth(math.max(1, textInnerWidth - 12))
        frame.valueText:SetHeight(16)
    else
        local format = db.healthTextFormat or "CURRENTMAX"
        local valueWidth
        if format == "NONE" then
            valueWidth = 1
        elseif format == "PERCENT" then
            valueWidth = 38
        else
            valueWidth = math.min(math.max(72, math.floor(textInnerWidth * 0.44)), math.max(44, textInnerWidth - 34))
        end
        statusValueWidth = valueWidth
        -- The lower-left reservation is only needed without portraits. With a
        -- portrait active, the role icon owns the far-right interior slot.
        local reserveRoleIcon = not roleIconAtRight and (mode == "arena" or mode == "arenaEnemy"
            or (mode == "party" and db.growDirection == "VERTICAL"))
        local nameLeftInset = reserveRoleIcon and PF_STATIC.partyVerticalNameLeftInset or 6
        if roleIconAtRight and portraitMetrics.style == "circular" and portraitMetrics.side == "left" then
            nameLeftInset = math.max(nameLeftInset, math.ceil(math.max(0, portraitMetrics.overlap + portraitMetrics.x)) + 4)
        end
        local nameWidth = math.max(24, textInnerWidth - valueWidth - 16 - (nameLeftInset - 6))
        frame._nameMaxChars = math.max(3, math.floor(nameWidth / ((tonumber(db.nameFontSize) or 15) * 0.58)))
        frame.nameText:SetJustifyH("LEFT")
        frame.nameText:SetPoint("LEFT", frame.health, "LEFT", nameLeftInset + nx, 0 + ny)
        frame.nameText:SetWidth(nameWidth)
        frame.nameText:SetHeight(math.max(12, height - (padding * 2)))
        frame.valueText:SetJustifyH("RIGHT")
        frame.valueText:SetPoint("RIGHT", frame.health, "RIGHT", -6 - roleIconRightReserve + hx, 0 + hy)
        frame.valueText:SetWidth(valueWidth)
        frame.valueText:SetHeight(math.max(12, height - (padding * 2)))
    end

    -- Anchor statusIcon
    frame.statusIcon:ClearAllPoints()
    local isRaidMode = (mode == "raid" or mode == "raid40")
    local isCenteredStatus = height >= 70 or (width < 140 and height >= 40)
    local isHorizontalCenteredStatus = isCenteredStatus and db.growDirection == "HORIZONTAL"
    if isRaidMode then
        frame.statusIcon:SetSize(20, 20)
        frame.statusIcon:SetPoint("CENTER", frame.health, "CENTER", 0, 5)
        frame.statusIcon:SetAlpha(1)
    elseif isCenteredStatus then
        local iconSize = height >= 70 and 22 or 18
        frame.statusIcon:SetSize(iconSize, iconSize)
        frame.statusIcon:SetAlpha(1)
    else
        frame.statusIcon:SetSize(14, 14)
        frame.statusIcon:SetAlpha(1)
    end
    
    frame.statusText:ClearAllPoints()
    frame.statusText:SetJustifyH("CENTER")
    local statusCenterX = -(roleIconRightReserve * 0.5)
    if isRaidMode and (height >= 70 or (width < 140 and height >= 40)) then
        frame.statusText:SetWidth(math.max(1, textInnerWidth - 12))
        frame.statusText:SetHeight(14)
        frame.statusText:SetPoint("CENTER", frame.health, "CENTER", statusCenterX, -12)
    elseif isCenteredStatus then
        frame.statusText:SetJustifyH(isHorizontalCenteredStatus and "CENTER" or "LEFT")
        frame.statusText:SetWidth(isHorizontalCenteredStatus and math.min(90, textInnerWidth - 12) or math.min(70, textInnerWidth - 24))
        frame.statusText:SetHeight(16)
        frame.statusText:SetPoint("CENTER", frame.health, "CENTER", (isHorizontalCenteredStatus and 0 or 12) + statusCenterX, isHorizontalCenteredStatus and -3 or 0)
    else
        frame.statusText:SetJustifyH("LEFT")
        frame.statusText:SetWidth(math.max(34, math.min(statusValueWidth, textInnerWidth - 24)))
        frame.statusText:SetHeight(math.max(12, height - (padding * 2)))
        frame.statusText:SetPoint("RIGHT", frame.health, "RIGHT", -6 - roleIconRightReserve, 0)
    end
    if not isRaidMode then
        frame.statusIcon:ClearAllPoints()
        if isHorizontalCenteredStatus then
            frame.statusIcon:SetPoint("TOP", frame.statusText, "BOTTOM", 0, -1)
        else
            frame.statusIcon:SetPoint("RIGHT", frame.statusText, "LEFT", -3, 0)
        end
    end

    frame.roleIcon:ClearAllPoints()
    frame.roleIcon:SetSize(18, 18)
    if roleIconAtRight then
        frame.roleIcon:SetPoint("RIGHT", frame, "RIGHT", -6, -4)
    else
        frame.roleIcon:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 2, 2)
    end
    frame.roleIcon:SetShown(true)

    frame.leaderIcon:ClearAllPoints()
    frame.leaderIcon:SetSize(12, 12)
    frame.leaderIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 1)

    frame.raidTargetIcon:ClearAllPoints()
    frame.raidTargetIcon:SetSize(16, 16)
    frame.raidTargetIcon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", roleIconAtRight and -28 or -2, 2)

    frame.readyCheckIcon:ClearAllPoints()
    frame.readyCheckIcon:SetSize(16, 16)
    frame.readyCheckIcon:SetScale(1.6)
    frame.readyCheckIcon:SetPoint("CENTER", frame, "CENTER", 0, 0)

    frame.levelText:ClearAllPoints()
    frame.levelText:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", self:GetRootConfigValue("levelX", 3), self:GetRootConfigValue("levelY", 1))
    frame.pvpIcon:ClearAllPoints()
    frame.pvpIcon:SetSize(16, 16)
    frame.pvpIcon:SetPoint("RIGHT", frame, "LEFT", -2, 0)
    ns.PF_Portrait.PlaceBadges(frame, self.db)

    frame.absorb:ClearAllPoints()
    frame.absorb:SetPoint("TOPRIGHT", frame.health:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    frame.absorb:SetPoint("BOTTOMRIGHT", frame.health:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
    frame.absorb:SetWidth(math.max(1, width - (padding * 2)))
end

function Mod:SetFrameUnit(frame, unit)
    if InCombatLockdown and InCombatLockdown() then
        self.pendingAll = true
        return false
    end
    if UnregisterUnitWatch then
        pcall(UnregisterUnitWatch, frame)
    end
    local oldUnit = frame.unit
    frame.unit = type(unit) == "string" and unit or (type(unit) == "table" and unit.unit) or nil
    frame.fakeUnit = type(unit) == "table" and unit.fake and unit or nil
    frame._lastLeaderState = nil
    frame._ktInRange = nil
    frame._ktOutOfRange = false
    frame._ktEventDead = nil
    frame._ktEventConnected = nil
    frame._ktPowerMax = nil
    frame._ktAbsorbMax = nil
    frame._ktAbsorbValue = nil
    -- A new or reassigned unit paints its first value without easing.
    if frame.health then frame.health._ktSmoothPrimed = nil end
    if frame.power then frame.power._ktSmoothPrimed = nil end
    frame:SetAttribute("unit", frame.unit)
    if not frame.unit and frame.portraitFrame then frame.portraitFrame:Hide() end
    if frame.unit ~= oldUnit then
        -- A new unit in the slot reloads the 3D model on the next paint.
        if frame.portraitModel then frame.portraitModel._kuiUnit = nil end
        self._auraUnitFrames = self._auraUnitFrames or {}
        local list = self._auraUnitFrames[oldUnit]
        if list then
            for i = #list, 1, -1 do
                if list[i] == frame then
                    table.remove(list, i)
                end
            end
            if #list == 0 then
                self._auraUnitFrames[oldUnit] = nil
            end
        end
        if frame.unit then
            list = self._auraUnitFrames[frame.unit]
            if not list then
                list = {}
                self._auraUnitFrames[frame.unit] = list
            end
            list[#list + 1] = frame
        end
    end
    if ns.PF_BindAuraContainers then ns.PF_BindAuraContainers(frame, frame.unit) end
    -- Enemy arena slots must remain visible during preparation, before
    -- UnitExists(arenaN) becomes true. Their visibility is managed by ApplyLayout.
    if frame.unit and RegisterUnitWatch and frame.mode ~= 'arenaEnemy' then
        pcall(RegisterUnitWatch, frame)
    end
    return true
end

-- The AFK texture is wider than the others: put the state icon back to its
-- regular square size before a Dead/Offline texture is applied.
function Mod:RestoreStatusIconGeometry(frame)
    if not frame or not frame.statusIcon then return end
    local width = tonumber(frame._ktStatusIconBaseWidth)
    local height = tonumber(frame._ktStatusIconBaseHeight)
    if not width then
        local currentWidth, currentHeight = frame.statusIcon:GetSize()
        width = tonumber(currentHeight) or tonumber(currentWidth) or 14
        height = width
        frame._ktStatusIconBaseWidth, frame._ktStatusIconBaseHeight = width, height
    end
    frame.statusIcon:SetSize(width, height or width)
    frame.statusIcon:SetTexCoord(0, 1, 0, 1)
end

function Mod:UpdateFrameVisual(frame, refreshAuras)
    if not frame then return end

    -- Portrait contents (class art for Party Test, unit portrait or model live).
    local portraitDB = self:GetModeDB(frame.mode or "party")
    local portraitData = frame.fakeUnit and GetTestUnitData(frame.fakeUnit, frame.mode or "party") or nil
    self:UpdatePartyPortrait(frame, portraitDB, portraitData)
    local showPartyLevel = self:GetRootConfigValue("showCharacterLevel", false) == true and frame.mode == "party"
    -- Only party frames show the level; it stays hidden everywhere else.
    if showPartyLevel and frame.mode == "party" then
        ApplyCharacterLevelTextStyle(frame.levelText, self.db, frame)
    end
    ns.PF_Portrait.SyncLevels(frame)
    ns.PF_Portrait.PlaceBadges(frame, self.db)
    if showPartyLevel then
        local levelText
        if frame.fakeUnit then
            local fakeIndex = frame.fakeUnit.index or 1
            levelText = tostring(70 + ((fakeIndex - 1) % 10))
        elseif frame.unit and UnitLevel then
            local ok, level = pcall(UnitLevel, frame.unit)
            if ok and not IsSecretValue(level) and type(level) == "number" and level > 0 then levelText = tostring(level) end
        end
        if levelText then
            frame.levelText:SetText(levelText)
            frame.levelText:Show()
        else
            frame.levelText:SetText("")
            frame.levelText:Hide()
        end
    else
        frame.levelText:SetText("")
        frame.levelText:Hide()
    end

    if frame.fakeUnit then
        local db = self:GetModeDB(frame.mode or "party")
        local data = GetTestUnitData(frame.fakeUnit, frame.mode or "party")
        local index = frame.fakeUnit.index or 1
        local specIcon, specName
        if frame.mode == 'arenaEnemy' then
            specIcon, specName = Mod:GetArenaSpecIcon(nil, index)
        end
        Mod:SetArenaSpecIcon(frame, specIcon, specName)
        local phase = self.testAnimationPhase or 0
        local role = data.role or "DAMAGER"
        local health = data.health or 0.75
        if not data.status then
            local wave = math.sin((phase * math.pi * 2) + index) * 0.16
            health = math.max(0.08, math.min(1, health + wave))
        end
        local power = math.max(0, math.min(1, (data.power or 0.7) + (math.sin((phase * math.pi * 2) + (index * 0.6)) * 0.10)))
        frame.health:SetMinMaxValues(0, 100)
        frame.health:SetStatusBarTexture(ns.ResolveRaidBarTexture(frame, db.healthTexture, "Health"))
        ns.PF_SetBarValue(frame.health, health * 100, db)
        local cr, cg, cb
        if db.colorByClass ~= false then
            cr, cg, cb = GetTestClassColor(data.class, role)
        elseif db.customHealthColor then
            local c = db.customHealthColor
            cr, cg, cb = c.r, c.g, c.b
        else
            cr, cg, cb = GetRoleColor(role)
        end
        frame.health:SetStatusBarColor(cr, cg, cb, 1)
        if data.status == "Offline" then
            frame.health:SetStatusBarColor(OFFLINE_HEALTH_COLOR.r, OFFLINE_HEALTH_COLOR.g, OFFLINE_HEALTH_COLOR.b, OFFLINE_HEALTH_COLOR.a)
            frame.health.bg:SetVertexColor(0.09, 0.10, 0.11, 1)
        else
            frame.health.bg:SetVertexColor(0.05, 0.05, 0.06, 1)
        end
        ns.PF_Portrait.UpdateBorder(frame, db, data)
        frame.power:SetMinMaxValues(0, 100)
        frame.power:SetStatusBarTexture(ns.ResolveRaidBarTexture(frame, db.healthTexture, "Mana"))
        ns.PF_SetBarValue(frame.power, power * 100, db)
        if data.status == "Offline" then
            frame.power:SetStatusBarColor(OFFLINE_POWER_COLOR.r, OFFLINE_POWER_COLOR.g, OFFLINE_POWER_COLOR.b, OFFLINE_POWER_COLOR.a)
            frame.power.bg:SetVertexColor(0.06, 0.07, 0.08, 1)
        else
            frame.power:SetStatusBarColor(GetPowerColor(nil, data.class))
            frame.power.bg:SetVertexColor(0.04, 0.04, 0.05, 1)
        end
        frame.power:SetShown(db.showPowerBar == true)
        frame.absorb:SetStatusBarTexture(ResolveStatusbarTexture(db.absorbBarTexture))
        local absorbColor = db.absorbBarColor or DEFAULT_ABSORB_COLOR
        frame.absorb:SetStatusBarColor(absorbColor.r or DEFAULT_ABSORB_COLOR.r,
            absorbColor.g or DEFAULT_ABSORB_COLOR.g, absorbColor.b or DEFAULT_ABSORB_COLOR.b,
            absorbColor.a or DEFAULT_ABSORB_COLOR.a)
        frame.absorb:SetMinMaxValues(0, 100)
        frame.absorb:SetValue((data.absorb or 0) * 100)
        frame.absorb:SetShown(db.showAbsorbBar ~= false and (data.absorb or 0) > 0)
        local isRaidMode = (frame.mode == "raid" or frame.mode == "raid40")
        if data.status == "Dead" then
            self:RestoreStatusIconGeometry(frame)
            frame.statusIcon:SetTexture(ICON_PATH .. "Dead.png")
            frame.statusIcon:Show()
            frame.nameText:SetAlpha(isRaidMode and 0.3 or 1)
        elseif data.status == "Offline" then
            self:RestoreStatusIconGeometry(frame)
            frame.statusIcon:SetTexture(ICON_PATH .. "Offline.png")
            frame.statusIcon:Show()
            frame.nameText:SetAlpha(isRaidMode and 0.3 or 1)
        else
            frame.statusIcon:Hide()
            frame.nameText:SetAlpha(1)
        end
        frame.nameText:SetText(FitText(data.name, frame._nameMaxChars))
        frame.nameText:Show()
        local frameH = tonumber(db.frameHeight) or 64
        local frameW = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
        local centeredStatus = frameH >= 70 or (frameW < 140 and frameH >= 40)
        if data.status then
            local statusLabel = data.status == "Offline" and "Offline" or "Dead"
            frame.valueText:SetText("")
            frame.valueText:Hide()
            frame.statusText:SetText(statusLabel)
            frame.statusText:Show()
        else
            frame.statusText:Hide()
            SetTestHealthText(frame.valueText, data, db, health)
        end
        local style = db.roleIconStyle or "BLIZZARD"
        if role == "DAMAGER" or role == "HEALER" or role == "TANK" then
            if style == "KT" then
                frame.roleIcon:SetTexture(ROLE_ICON_PATH .. (role == "DAMAGER" and "DPS" or (role == "HEALER" and "Healer" or "Tank")) .. ".png")
                frame.roleIcon:SetTexCoord(0, 1, 0, 1)
            else
                frame.roleIcon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
                SetBlizzardRoleIconCoords(frame.roleIcon, role)
            end
            frame.roleIcon:Show()
        else
            frame.roleIcon:Hide()
        end
        self:UpdateFrameIndicators(frame, data)
        frame:SetAlpha(data.status == "Offline" and 0.50 or (data.status == "Dead" and 0.62 or 1))
        if data.status then
            if refreshAuras ~= false then
                self:ClearFrameAuras(frame)
            end
            self:UpdateArenaTrackers(frame)
        elseif refreshAuras ~= false then
            self:UpdateFrameAuras(frame)
        end
        return
    end

    local unit = frame.unit
    local specIcon, specName, classFile
    if frame.mode == 'arenaEnemy' then
        specIcon, specName, classFile = Mod:GetArenaSpecIcon(unit)
    end
    Mod:SetArenaSpecIcon(frame, specIcon, specName)
    if not IsUnitUsable(unit) then
        frame.levelText:SetText("")
        frame.levelText:Hide()
        local arenaIndex = frame.mode == 'arenaEnemy' and type(unit) == 'string'
            and tonumber(string.match(unit, '^arena(%d+)$')) or nil
        frame.nameText:SetText(arenaIndex and FitText(frame._arenaSpecName or ('Enemy ' .. arenaIndex), frame._nameMaxChars) or '')
        frame.nameText:SetShown(arenaIndex ~= nil)
        frame.valueText:SetText("")
        frame.valueText._ktLastText = nil
        frame.roleIcon:Hide()
        frame.statusText:SetText("")
        frame.statusText:Hide()
        frame._ktInRange = true
        frame._ktOutOfRange = false
        frame:SetAlpha(arenaIndex and 1 or 0.35)
        frame.health:SetMinMaxValues(0, 100)
        frame.health:SetValue(arenaIndex and 100 or 0)
        if arenaIndex then
            local r, g, b = 0.20, 0.20, 0.24
            local db = self:GetModeDB(frame.mode or "party")
            if classFile and db and db.colorByClass ~= false then
                local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
                if c then
                    r, g, b = c.r, c.g, c.b
                end
            end
            frame.health:SetStatusBarColor(r, g, b, 0.92)
        end
        frame.power:SetValue(0)
        frame.health._ktSmoothPrimed, frame.power._ktSmoothPrimed = nil, nil
        frame.absorb:Hide()
        frame.statusIcon:Hide()
        self:ClearFrameAuras(frame)
        self:UpdateArenaTrackers(frame)
        self:UpdateFrameIndicators(frame)
        return
    end

    local role = GetAccessibleUnitRole(unit)
    local db = self:GetModeDB(frame.mode or "party")
    local frameH = tonumber(db and db.frameHeight) or 64
    local frameW = ((tonumber(db and db.frameWidth) or 125) * (tonumber(db and db.frameScale) or 1))
    local centeredStatus = frameH >= 70 or (frameW < 140 and frameH >= 40)
    local r, g, b
    if db.colorByClass ~= false then
        r, g, b = GetClassColor(unit)
    elseif db.customHealthColor then
        local c = db.customHealthColor
        r, g, b = c.r, c.g, c.b
    else
        r, g, b = GetRoleColor(role)
    end
    local pr, pg, pb = GetPowerColor(unit)

    frame.health:SetMinMaxValues(0, 100)
    frame.health:SetStatusBarTexture(ns.ResolveRaidBarTexture(frame, db.healthTexture, "Health"))
    local hpPercent = UnitHealthPercent(unit, true, CurveConstants.ScaleTo100)
    ns.PF_SetBarValue(frame.health, hpPercent, db)
    SetHealthText(frame.valueText, unit, db, hpPercent)
    frame.health:SetStatusBarColor(r, g, b, 0.9)
    frame.health.bg:SetVertexColor(0.05, 0.05, 0.06, 1)
    ns.PF_Portrait.UpdateBorder(frame, db)

    if db.showAbsorbBar ~= false and frame.absorb and UnitGetTotalAbsorbs and UnitHealthMax then
        local c = db.absorbBarColor or DEFAULT_ABSORB_COLOR
        frame.absorb:SetStatusBarTexture(ResolveStatusbarTexture(db.absorbBarTexture))
        frame.absorb:SetStatusBarColor(c.r or DEFAULT_ABSORB_COLOR.r, c.g or DEFAULT_ABSORB_COLOR.g, c.b or DEFAULT_ABSORB_COLOR.b, c.a or DEFAULT_ABSORB_COLOR.a)
        frame.absorb:SetMinMaxValues(0, UnitHealthMax(unit, true))
        frame.absorb:SetValue(UnitGetTotalAbsorbs(unit))
        frame.absorb:Show()
    elseif frame.absorb then
        frame.absorb:Hide()
    end

    local power = UnitPower and UnitPower(unit)
    local maxPower = UnitPowerMax and UnitPowerMax(unit)
    -- A group member's power comes back secret (always on Forever, in restricted
    -- content on Retail). Lua cannot read it, but the bar takes it as it is, as
    -- Blizzard's own compact frames do, so the bar shows instead of hiding.
    local powerSecret = IsSecretValue(power) or IsSecretValue(maxPower)
    if db.showPowerBar == false or (not powerSecret and (type(power) ~= "number" or type(maxPower) ~= "number")) then
        frame.power:Hide()
    else
        frame.power:SetStatusBarTexture(ns.ResolveRaidBarTexture(frame, db.healthTexture, "Mana"))
        frame.power:SetMinMaxValues(0, maxPower)
        ns.PF_SetBarValue(frame.power, power, db)
        frame.power:Show()
    end
    frame.power:SetStatusBarColor(pr, pg, pb, 0.9)
    frame.power.bg:SetVertexColor(0.04, 0.04, 0.05, 1)
    frame.nameText:SetText(FitText(MakeUnitLabel(unit), frame._nameMaxChars))
    
    local style = db.roleIconStyle or "BLIZZARD"
    if role and not IsSecretValue(role) and (role == "DAMAGER" or role == "HEALER" or role == "TANK") then
        if style == "KT" then
            frame.roleIcon:SetTexture(ROLE_ICON_PATH .. (role == "DAMAGER" and "DPS" or (role == "HEALER" and "Healer" or "Tank")) .. ".png")
            frame.roleIcon:SetTexCoord(0, 1, 0, 1)
        else
            frame.roleIcon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
            SetBlizzardRoleIconCoords(frame.roleIcon, role)
        end
        frame.roleIcon:Show()
    else
        frame.roleIcon:Hide()
    end
    self:UpdateFrameIndicators(frame)

    local isDead = SafeUnitBoolean(UnitIsDeadOrGhost, unit)
    local isConnected = SafeUnitBoolean(UnitIsConnected, unit)
    frame._ktEventDead = isDead
    frame._ktEventConnected = isConnected
    local isAFK = SafeUnitBoolean(UnitIsAFK, unit)
    if isDead then
        frame.nameText:Show()
        frame.valueText:SetText("")
        frame.valueText:Hide()
        frame.valueText._ktLastText = nil -- repaint it even if the health comes back equal
        frame.statusText:SetText(LText("Dead"))
        frame.statusText:Show()
        self:RestoreStatusIconGeometry(frame)
        frame.statusIcon:SetTexture(ICON_PATH .. "Dead.png")
        frame.statusIcon:Show()
        frame.nameText:SetAlpha((frame.mode == "raid" or frame.mode == "raid40") and 0.3 or 1)
        frame._ktInRange = true
        frame._ktOutOfRange = false
        frame:SetAlpha(0.62)
        self:ClearFrameAuras(frame)
        return
    elseif isConnected == false then
        frame.health:SetStatusBarColor(OFFLINE_HEALTH_COLOR.r, OFFLINE_HEALTH_COLOR.g, OFFLINE_HEALTH_COLOR.b, OFFLINE_HEALTH_COLOR.a)
        frame.health.bg:SetVertexColor(0.09, 0.10, 0.11, 1)
        ns.PF_Portrait.UpdateBorder(frame, db)
        frame.power:SetStatusBarColor(OFFLINE_POWER_COLOR.r, OFFLINE_POWER_COLOR.g, OFFLINE_POWER_COLOR.b, OFFLINE_POWER_COLOR.a)
        frame.power.bg:SetVertexColor(0.06, 0.07, 0.08, 1)
        frame.nameText:Show()
        frame.valueText:SetText("")
        frame.valueText:Hide()
        frame.valueText._ktLastText = nil -- repaint it even if the health comes back equal
        frame.statusText:SetText(LText("Offline"))
        frame.statusText:Show()
        self:RestoreStatusIconGeometry(frame)
        frame.statusIcon:SetTexture(ICON_PATH .. "Offline.png")
        frame.statusIcon:Show()
        frame.nameText:SetAlpha((frame.mode == "raid" or frame.mode == "raid40") and 0.3 or 1)
        frame._ktInRange = true
        frame._ktOutOfRange = false
        frame:SetAlpha(0.50)
        self:ClearFrameAuras(frame)
        return
    elseif isAFK then
        frame.nameText:Show()
        if centeredStatus or (frame.mode == "party" and frame._pfNativeStyle) then
            frame.valueText:SetJustifyH("CENTER")
        else
            frame.valueText:SetJustifyH("RIGHT")
        end
        frame.statusText:Hide()
        frame.statusIcon:SetTexture(ICON_PATH .. "AFK.png")
        -- Keep the AFK label a little more compact in party frames without
        -- changing the indicator sizing used by the other frame modes.
        if frame.mode == "party" then
            frame.statusIcon:SetSize(28, 14)
        else
            frame.statusIcon:SetSize(32, 16)
        end
        frame.statusIcon:Show()
        frame.nameText:SetAlpha((frame.mode == "raid" or frame.mode == "raid40") and 0.3 or 1)
        local inRange = self:UpdateFrameRange(frame, false)
        if not IsSecretValue(inRange) and inRange == true then
            frame:SetAlpha(0.80)
        end
        self:ClearFrameAuras(frame)
        return
    else
        frame.nameText:Show()
        if centeredStatus or (frame.mode == "party" and frame._pfNativeStyle) then
            frame.valueText:SetJustifyH("CENTER")
        else
            frame.valueText:SetJustifyH("RIGHT")
        end
        frame.statusText:Hide()
        frame.statusIcon:Hide()
        frame.nameText:SetAlpha(1)
        self:UpdateFrameRange(frame, false)
    end
    
    if refreshAuras ~= false then
        local db = self:GetModeDB(frame.mode or "party")
        if db and ns.PF_UpdateAuraContainers then
            if ns.PF_UpdateAuraContainers(frame, db) then
                LayoutFrameAuras(frame, db, frame.mode)
            end
        end
        self:UpdateFrameAuras(frame)
    end
end

function Mod:UpdateGroupHeaders(container, mode, count)
    container.groupHeaders = container.groupHeaders or {}
    local db = self:GetModeDB(mode)
    local useGroups = IsRaidMode(mode) and db.raidUseGroups ~= false
    
    if (mode == "arena" or mode == "arenaEnemy") and db.enable == false and not (self.testMode and self.testMode[mode]) then
        for _, header in ipairs(container.groupHeaders) do header:Hide() end
        container:Hide()
        return
    end
    
    if not useGroups then
        for _, header in ipairs(container.groupHeaders) do header:Hide() end
        return
    end
    
    local ppg = tonumber(db.raidPlayersPerRow) or 5
    local maxGroups = tonumber(db.raidGroupsPerRow) or 8
    local numGroups = math.ceil(count / ppg)
    
    local width = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local spacing = tonumber(db.frameSpacing) or 2
    local height = (tonumber(db.frameHeight) or 64) * (tonumber(db.frameScale) or 1)
    
    for i = 1, math.max(numGroups, #container.groupHeaders) do
        local header = container.groupHeaders[i]
        if i <= numGroups then
            if not header then
                header = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                header:SetJustifyH("CENTER")
                container.groupHeaders[i] = header
            end
            local outline = (db.raidGroupOutline ~= false) and "OUTLINE" or ""
            local fontFile, fontSize = header:GetFont()
            if db.textFont then
                fontFile = ResolveFontPath(db.textFont)
                fontSize = 12
            end
            header:SetFont(fontFile, fontSize, outline)
            local groupIndex = i - 1
            local col = groupIndex % maxGroups
            local rowOffset = math.floor(groupIndex / maxGroups) * ppg
            
            header:SetText(string.format(LText("Group %d"), i))
            header:ClearAllPoints()
            header:SetPoint("BOTTOM", container, "TOPLEFT", (col * (width + spacing)) + (width / 2), -(rowOffset * (height + spacing)) - 6)
            header:Show()
        elseif header then
            header:Hide()
        end
    end
end

function Mod:GetOwnGroupContainerSize(mode, count)
    local db = self:GetModeDB(mode)
    local rows = math.max(1, tonumber(count) or tonumber(db.raidPlayersPerRow) or 5)
    local w = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local h = (tonumber(db.frameHeight) or 64) * (tonumber(db.frameScale) or 1)
    local spacing = tonumber(db.frameSpacing) or 2
    local auraReserve = GetExternalAuraReserve(db, mode)
    return w, (rows * (h + auraReserve)) + ((rows - 1) * spacing) + 18
end

function Mod:UpdateOwnGroupHeader(container, mode, units)
    if not container then return end
    container.ownGroupHeader = container.ownGroupHeader or container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local header = container.ownGroupHeader
    local db = self:GetModeDB(mode)
    local width = (tonumber(db.frameWidth) or 125) * (tonumber(db.frameScale) or 1)
    local outline = (db.raidGroupOutline ~= false) and "OUTLINE" or ""
    local fontFile, fontSize = header:GetFont()
    if db.textFont then
        fontFile = ResolveFontPath(db.textFont)
        fontSize = 12
    end
    header:SetFont(fontFile, fontSize, outline)
    header:SetJustifyH("CENTER")
    header:SetText(units and units.subgroup and string.format(LText("Your Group %d"), units.subgroup) or LText("Your Group"))
    header:ClearAllPoints()
    header:SetPoint("BOTTOM", container, "TOPLEFT", width / 2, -6)
    header:Show()
end

function Mod:ApplyOwnGroupLayout(mode, units, visible)
    mode = NormalizeMode(mode)
    if not IsRaidMode(mode) then return end

    local container = self.ownGroupContainers and self.ownGroupContainers[mode]
    local frames = self.ownGroupFrames and self.ownGroupFrames[mode]
    if not (container and frames) then return end

    units = units or {}
    local shouldShow = visible and #units > 0
    local layoutCount = math.max(tonumber(units.layoutCount) or 0, #units)
    if shouldShow then
        local width, height = self:GetOwnGroupContainerSize(mode, layoutCount)
        container:SetSize(math.max(40, width), math.max(24, height))
        self:ApplyOwnGroupPosition(mode)
        self:UpdateOwnGroupHeader(container, mode, units)
    elseif container.ownGroupHeader then
        container.ownGroupHeader:Hide()
    end

    for index, frame in ipairs(frames) do
        local unit = units[index]
        if shouldShow and unit then
            local slot = type(unit) == "table" and unit.slot or index
            self:PositionFrame(frame, container, slot, layoutCount, mode, nil, "ownGroup")
            frame.mode = mode
            self:SetFrameUnit(frame, unit)
            frame:Show()
            self:UpdateFrameVisual(frame)
        else
            self:SetFrameUnit(frame, nil)
            self:ClearFrameAuras(frame)
            frame:Hide()
        end
    end

    container:SetShown(shouldShow)
end

function Mod:ApplyLayout(mode)
    mode = NormalizeMode(mode)
    if InCombatLockdown and InCombatLockdown() then
        self.pendingLayout[mode] = true
        return false, "combat"
    end

    self:EnsureDB()
    self:CreateContainers()
    self:CreateUnitFrames()

    local units = self:GetUnits(mode)
    local ownGroupUnits = self:GetOwnGroupUnits(mode)
    local container = self.containers[mode]
    local frames = self.frames[mode]
    local layoutCount = self:GetLayoutCount(mode, units)
    local visibleLayoutCount = units.visibleLayoutCount or #units
    container._ktLayoutGen = (container._ktLayoutGen or 0) + 1
    container._ktPoolHidden = nil
    local width, height = self:GetContainerSize(mode, layoutCount)
    container:SetSize(math.max(40, width), math.max(24, height))
    self:ApplyPosition(mode)

    local visible = self:GetModeVisibility(mode)
    -- Restore an arena container hidden defensively during a previous BG.
    container:SetAlpha(1)
    local reserveSecureUnits = (mode == 'arenaEnemy'
        and not self.testMode[mode]
        and self:GetModeDB(mode).enable ~= false)
        or (mode == "boss" and self:IsBossPoolReserved())
    for index, frame in ipairs(frames) do
        local unit = units[index]
        if (visible or reserveSecureUnits) and unit then
            local slot = type(unit) == "table" and unit.slot or index
            self:PositionFrame(frame, container, slot, layoutCount, mode, visibleLayoutCount)
            frame._ktRosterSlot = slot
            frame._ktStandby = nil
            frame.mode = mode
            self:SetFrameUnit(frame, unit)
            if mode == 'arenaEnemy' and not frame.fakeUnit then
                -- During arena preparation specs are public before arenaN exists.
                -- Keep the announced slots visible; unit data fills in at the gate.
                frame:SetShown(visible and index <= layoutCount)
            elseif mode == "boss" and not frame.fakeUnit then
                -- UnitWatch owns boss visibility; match it now (no empty flash).
                frame:SetShown(IsUnitUsable(frame.unit))
            else
                frame:Show()
            end
            self:UpdateFrameVisual(frame)
        else
            self:SetFrameUnit(frame, nil)
            frame._ktStandby = nil
            self:ClearFrameAuras(frame)
            frame:Hide()
        end
    end

    self:UpdateGroupHeaders(container, mode, layoutCount)
    container._ktRosterLayoutKey = table.concat({ tostring(layoutCount), tostring(visibleLayoutCount), visible and "1" or "0" }, ":")
    for _, frame in ipairs(frames) do
        frame._ktRosterUnitKey = self:GetRosterUnitKey(frame.fakeUnit or frame.unit)
    end
    local hasStandby = self:BindPartyStandbyFrames(mode, container, frames, units, layoutCount, visible)
    -- Keep the enemy container prepared outside arenas; its children remain hidden
    -- until arena visibility is active, then show throughout the preparation phase.
    container:SetShown((visible and (self:CountRosterUnits(units) > 0 or hasStandby)) or reserveSecureUnits)
    self:ApplyOwnGroupLayout(mode, ownGroupUnits, visible)
    self:ArmAuraDurationDriver()
    ScheduleExternalPartyFramesRefresh()
    return true
end

-- GROUP_ROSTER_UPDATE is emitted in bursts and does not mean that every frame
-- system changed. Keep the expensive full rebuild for options/profile changes;
-- this path only touches the live mode and slots whose occupant changed.
function Mod:GetLiveRosterModes()
    if self:HasActiveTestMode() then
        for _, mode in ipairs(MODE_ORDER) do
            if self.testMode[mode] then return { mode } end
        end
    end
    local modes
    if self:IsArenaContext() then
        modes = { "arena", "arenaEnemy" }
    elseif IsInRaid and IsInRaid() then
        modes = { self:GetAccessibleGroupCount() > 25 and "raid40" or "raid" }
    else
        modes = { "party" }
    end
    if (IsEncounterInProgress and IsEncounterInProgress() == true) or self:IsBossPoolReserved() then
        modes[#modes + 1] = "boss"
    end
    return modes
end

function Mod:GetRosterUnitKey(unit)
    if type(unit) == "table" and unit.fake then
        return "fake:" .. tostring(unit.index or unit.slot or 0)
    end
    local token = type(unit) == "table" and unit.unit or unit
    if type(token) ~= "string" then return nil end
    if UnitGUID then
        local ok, guid = pcall(UnitGUID, token)
        if ok and guid and not IsSecretValue(guid) then return "guid:" .. tostring(guid) end
    end
    -- Unit tokens are a safe fallback while a PvP unit remains secret.
    return "unit:" .. token
end

function Mod:HideRosterMode(mode)
    local container = self.containers and self.containers[mode]
    if container then
        container:Hide()
        container._ktPoolHidden = true
    end
    local ownGroup = self.ownGroupContainers and self.ownGroupContainers[mode]
    if ownGroup then ownGroup:Hide() end
    -- A hidden pool keeps its unit tokens, and those can name somebody else
    -- meanwhile (party1 is a subgroup member while in a raid), so a unit event
    -- may paint that player. Forget the occupants: the pool is painted again
    -- when it returns, even for the same members as before.
    for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
        frame._ktRosterUnitKey = nil
    end
    if InCombatLockdown and InCombatLockdown() then return end
    for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
        if frame._ktStandby then
            self:SetFrameUnit(frame, nil)
            frame._ktStandby = nil
            frame._ktRosterUnitKey = nil
            frame._ktRosterSlot = nil
        end
    end
end

-- Centered layouts place units at fixed slots ({ [2] = party1, [3] = player }),
-- so the list has holes and #units may legally return 0 for a duo. That hid
-- the whole party container until a third member joined.
function Mod:CountRosterUnits(units)
    local count = 0
    if type(units) ~= "table" then return 0 end
    for key in pairs(units) do
        if type(key) == "number" then count = count + 1 end
    end
    return count
end

-- Unit attributes cannot change during combat lockdown, so a group joined in
-- combat had no frame to show until PLAYER_REGEN_ENABLED. Out of combat, bind
-- every free party slot to a party token that is not present yet; UnitWatch
-- (secure, combat-safe) reveals the frame as soon as that member exists, and
-- the regular roster refresh re-sorts the slots once combat ends.
function Mod:BindPartyStandbyFrames(mode, container, frames, units, layoutCount, visible)
    if mode ~= "party" or not visible then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    if self.testMode and self.testMode[mode] then return false end
    if self:IsArenaContext() or (IsInRaid and IsInRaid()) then return false end

    local used = {}
    for _, unit in pairs(units or {}) do
        local token = type(unit) == "table" and unit.unit or unit
        if type(token) == "string" then used[token] = true end
    end
    local free = {}
    for i = 1, 4 do
        if not used["party" .. i] then free[#free + 1] = "party" .. i end
    end

    local bound = false
    local nextToken = 1
    for index, frame in ipairs(frames or {}) do
        if not free[nextToken] then break end
        if not units[index] and not frame.fakeUnit then
            local count = math.max(tonumber(layoutCount) or 0, index)
            self:PositionFrame(frame, container, index, count, mode, count)
            frame.mode = mode
            self:SetFrameUnit(frame, free[nextToken])
            frame._ktStandby = true
            frame._ktRosterUnitKey = nil
            frame._ktRosterSlot = nil
            nextToken = nextToken + 1
            bound = true
        end
    end
    return bound
end

-- Paint standby frames whose member appeared during combat. Only visual
-- (non-protected) work happens here; UnitWatch already handles visibility.
function Mod:PaintStandbyFrames()
    for _, frame in ipairs((self.frames and self.frames.party) or {}) do
        if frame._ktStandby and frame.unit and IsUnitUsable(frame.unit) then
            self:UpdateFrameVisual(frame)
            self:UpdateFrameRange(frame, true)
        end
    end
end

function Mod:RefreshRosterLayout(mode)
    mode = NormalizeMode(mode)
    if InCombatLockdown and InCombatLockdown() then
        self.pendingLayout[mode] = true
        return false, "combat"
    end
    local container = self.containers and self.containers[mode]
    local frames = self.frames and self.frames[mode]
    if not (container and frames) then return self:ApplyLayout(mode) end
    container._ktPoolHidden = nil

    local units = self:GetUnits(mode)
    if self._ktRefreshUnits then self._ktRefreshUnits[mode] = units end
    local visible = self:GetModeVisibility(mode)
    local layoutCount = self:GetLayoutCount(mode, units)
    local visibleLayoutCount = units.visibleLayoutCount or #units
    local layoutKey = table.concat({ tostring(layoutCount), tostring(visibleLayoutCount), visible and "1" or "0" }, ":")
    local layoutChanged = container._ktRosterLayoutKey ~= layoutKey
    local reserveSecureUnits = (mode == "arenaEnemy" and not self.testMode[mode] and self:GetModeDB(mode).enable ~= false)
        or (mode == "boss" and self:IsBossPoolReserved())

    if layoutChanged then
        local width, height = self:GetContainerSize(mode, layoutCount)
        container:SetSize(math.max(40, width), math.max(24, height))
        self:ApplyPosition(mode)
        container._ktRosterLayoutKey = layoutKey
    end
    container:SetAlpha(1)

    for index, frame in ipairs(frames) do
        local unit = units[index]
        if (visible or reserveSecureUnits) and unit then
            local slot = type(unit) == "table" and unit.slot or index
            local unitKey = self:GetRosterUnitKey(unit)
            local occupantChanged = frame._ktRosterUnitKey ~= unitKey
            -- A slot filled for the first time (or after a standby binding) needs
            -- its anchor even when the layout key did not change: centered
            -- layouts keep the same key for a duo and a full party.
            -- A new layout key alone (one more member joined) moves nobody in a
            -- grouped raid: only frames whose own cell changed are laid out again.
            if frame._ktRosterSlot ~= slot or frame:GetNumPoints() == 0 or (layoutChanged
                and frame._ktPlacement ~= self:GetPlacementKey(container, slot, layoutCount, mode, visibleLayoutCount)) then
                self:PositionFrame(frame, container, slot, layoutCount, mode, visibleLayoutCount)
                frame._ktRosterSlot = slot
            end
            frame._ktStandby = nil
            frame.mode = mode
            local token = type(unit) == "table" and unit.unit or unit
            if frame.unit ~= token or frame.fakeUnit ~= (type(unit) == "table" and unit.fake and unit or nil) then
                self:SetFrameUnit(frame, unit)
            end
            frame._ktRosterUnitKey = unitKey
            if occupantChanged and type(token) == "string" and self.auraCache then
                self.auraCache[token] = nil
            end
            if mode == "arenaEnemy" and not frame.fakeUnit then
                frame:SetShown(visible and index <= layoutCount)
            elseif mode == "boss" and not frame.fakeUnit then
                frame:SetShown(IsUnitUsable(frame.unit))
            else
                frame:Show()
            end
            -- Existing occupants are updated by UNIT_* and UNIT_AURA; avoid
            -- re-styling every visible raid button on a roster notification.
            -- New occupants (roster pop-in) paint the whole frame: stagger that
            -- work in batches so a 30-man roster entry does not consume one
            -- long frame (the observed ~130ms hook on raid entrance).
            if occupantChanged then self:QueueFramePaint(frame) end
        elseif frame.unit or frame.fakeUnit or frame:IsShown() then
            self:SetFrameUnit(frame, nil)
            frame._ktRosterUnitKey = nil
            frame._ktStandby = nil
            self:ClearFrameAuras(frame)
            frame:Hide()
        end
    end
    if layoutChanged then self:UpdateGroupHeaders(container, mode, layoutCount) end
    local hasStandby = self:BindPartyStandbyFrames(mode, container, frames, units, layoutCount, visible)
    container:SetShown((visible and (self:CountRosterUnits(units) > 0 or hasStandby)) or reserveSecureUnits)
    self:ApplyOwnGroupLayout(mode, self:GetOwnGroupUnits(mode), visible)
    return true
end

-- Full paints wait here and run 6 per rendered frame, so neither a raid entry
-- nor a burst of identity events (UNIT_FLAGS for every member when a fight
-- starts or ends) lands in one long frame. A frame waits only once, whatever
-- the number of events it got meanwhile.
function Mod:QueueFramePaint(frame)
    if not frame or frame._ktPaintQueued then return end
    frame._ktPaintQueued = true
    local queue = self._ktStaggeredPaintQueue
    if not queue then
        queue = {}
        self._ktStaggeredPaintQueue = queue
    end
    queue[#queue + 1] = frame
    if self._ktStaggeredPaintScheduled then return end
    self._ktStaggeredPaintScheduled = true
    local function drain()
        if not self._ktStaggeredPaintScheduled then return end
        local work = self._ktStaggeredPaintQueue or {}
        local total = #work
        -- Paints below may queue again: collect those in a fresh list.
        self._ktStaggeredPaintQueue = {}
        local batch = math.min(6, total)
        for i = 1, batch do
            local f = work[i]
            f._ktPaintQueued = nil
            if f.unit and f:IsShown() then self:UpdateFrameVisual(f) end
        end
        local waiting = {}
        for i = batch + 1, total do waiting[#waiting + 1] = work[i] end
        for _, f in ipairs(self._ktStaggeredPaintQueue) do waiting[#waiting + 1] = f end
        self._ktStaggeredPaintQueue = waiting
        if #waiting > 0 then
            C_Timer.After(0, drain)
        else
            self._ktStaggeredPaintScheduled = nil
        end
    end
    C_Timer.After(0, drain)
end

function Mod:RefreshLiveRoster()
    if self.db and self.db.enable == false then return end
    if InCombatLockdown and InCombatLockdown() then
        self.pendingRoster = true
        self:PaintStandbyFrames()
        return false, "combat"
    end
    self:EnsureDB()
    if not self.containers or not self.frames then
        self:CreateContainers()
        self:CreateUnitFrames()
    end
    local active = {}
    for _, mode in ipairs(self:GetLiveRosterModes()) do
        active[mode] = true
        self:RefreshRosterLayout(mode)
    end
    for _, mode in ipairs(MODE_ORDER) do
        if not active[mode] then self:HideRosterMode(mode) end
    end
    -- Seed range in the same pass (events alone are not guaranteed for freshly
    -- joined members), then keep the aura duration countdown alive.
    self:RefreshRangeAll()
    self:ArmAuraDurationDriver()
    self:EnforceSinglePartyFrameSystem()
    ScheduleExternalPartyFramesRefresh()
end

function Mod:GetLiveRosterSignature()
    -- Rosters read by the refresh that just ran: not read and sorted again.
    local knownUnits = self._ktRefreshUnits
    local signature = {}
    local inInstance, instanceType = false, "none"
    if IsInInstance then
        inInstance, instanceType = IsInInstance()
    end
    signature[#signature + 1] = inInstance and "1" or "0"
    signature[#signature + 1] = tostring(instanceType or "none")
    signature[#signature + 1] = self._arenaContext and "arena" or "world"
    for _, mode in ipairs(self:GetLiveRosterModes()) do
        local units = knownUnits and knownUnits[mode] or self:GetUnits(mode)
        signature[#signature + 1] = mode
        signature[#signature + 1] = tostring(units.layoutCount or #units)
        signature[#signature + 1] = tostring(units.visibleLayoutCount or #units)
        -- Walk by slot: centered layouts leave holes that stop ipairs early.
        for index = 1, math.max(tonumber(units.layoutCount) or 0, #units) do
            local unit = units[index]
            if unit then
                signature[#signature + 1] = tostring(index)
                signature[#signature + 1] = self:GetRosterUnitKey(unit) or "-"
            end
        end
    end
    return table.concat(signature, "|")
end

function Mod:RefreshWorldRosterIfChanged(refreshToken, force)
    if refreshToken and refreshToken ~= self._worldRefreshToken then return false end
    local signature = self:GetLiveRosterSignature()
    if not force and signature == self._worldRosterSignature then return false end
    self._worldRosterSignature = signature
    self._ktRefreshUnits = {}
    local refreshed = self:RefreshLiveRoster()
    if refreshed ~= false then
        self._worldRosterSignature = self:GetLiveRosterSignature()
    end
    self._ktRefreshUnits = nil
    return refreshed ~= false
end

function Mod:RefreshAll()
    if self.db and self.db.enable == false then return end
    self.auraCache = {}
    self:EnforceSinglePartyFrameSystem()
    for _, mode in ipairs(MODE_ORDER) do
        self:ApplyLayout(mode)
    end
    self:UpdateTestAnimationState()
end

function Mod:OnEncounterStateChanged()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingRosterModes = self.pendingRosterModes or {}
        self.pendingRosterModes.boss = true
        -- boss1..boss5 were bound out of combat and UnitWatch shows them;
        -- only repaint here (no protected changes in combat).
        for _, frame in ipairs((self.frames and self.frames.boss) or {}) do
            if frame.unit and not frame.fakeUnit and IsUnitUsable(frame.unit) then
                self:UpdateFrameVisual(frame)
            end
        end
        return
    end
    self:RefreshRosterLayout("boss")
end

function Mod:OnGroupRosterUpdate()
    -- Rebuild the per-unit event registrations immediately so UNIT_* events are
    -- not missed between the roster change and the coalesced UI refresh below.
    self:RebuildRosterEvents()
    -- Coalesce the burst, then update only the pool used by the current mode.
    self._rosterRefreshToken = (self._rosterRefreshToken or 0) + 1
    local token = self._rosterRefreshToken
    C_Timer.After(0.08, function()
        if token ~= self._rosterRefreshToken then return end
        self._ktRefreshUnits = {}
        self:RefreshLiveRoster()
        self._worldRosterSignature = self:GetLiveRosterSignature()
        self._ktRefreshUnits = nil
    end)
    -- Rank data can settle after the unit tokens/layout. Re-read indicators
    -- after both phases so raid and raid40 do not miss assistant promotions.
    C_Timer.After(0.20, function()
        if token ~= self._rosterRefreshToken then return end
        self:RefreshAllIndicators()
    end)
    C_Timer.After(0.75, function()
        if token ~= self._rosterRefreshToken then return end
        self:RefreshAllIndicators()
        -- Names/classes of a member joined in combat can settle late.
        if InCombatLockdown and InCombatLockdown() then self:PaintStandbyFrames() end
    end)
end

function Mod:OnPlayerEnteringWorld()
    self:RebuildRosterEvents()
    self._worldRefreshToken = (self._worldRefreshToken or 0) + 1
    local refreshToken = self._worldRefreshToken
    local inArena = self:IsArenaContext(true)
    self._arenaContext = inArena and true or nil
    self:ResetArenaTrackers()
    local inInstance = IsInInstance and IsInInstance()
    local hasInstanceGroup = false
    if _G.IsInGroup then
        local groupOK, grouped = pcall(_G.IsInGroup, _G.LE_PARTY_CATEGORY_INSTANCE or 2)
        hasInstanceGroup = groupOK and grouped == true
    end
    if inInstance or hasInstanceGroup then
        -- Never carry preview/test rosters into live PvP or instance content.
        for _, mode in ipairs(MODE_ORDER) do
            self.testMode[mode] = nil
        end
    end
    if inArena then
        for _, frame in ipairs((self.frames and self.frames.arenaEnemy) or {}) do
            frame._arenaSpecIcon = nil
            frame._arenaSpecName = nil
        end
    end
    self:ApplyCurrentSpecProfile()
    self:RefreshWorldRosterIfChanged(refreshToken, false)
    if C_Timer and C_Timer.After then
        -- Instance-category rosters are populated asynchronously while zoning.
        C_Timer.After(0.25, function()
            self:RefreshWorldRosterIfChanged(refreshToken, false)
        end)
        C_Timer.After(1.00, function()
            self:RefreshWorldRosterIfChanged(refreshToken, false)
        end)
    end
    if inArena and C_Timer and C_Timer.After then
        -- Opponent units arrive during preparation; retry before secure combat lock.
        C_Timer.After(0.10, function() self:OnArenaRosterUpdate() end)
        C_Timer.After(0.50, function() self:OnArenaRosterUpdate() end)
        C_Timer.After(1.00, function() self:OnArenaRosterUpdate() end)
    end
end

function Mod:OnArenaRosterUpdate(event)
    if event == 'ARENA_PREP_OPPONENT_SPECIALIZATIONS' or event == 'ARENA_OPPONENT_UPDATE' then
        local confirmedArena = self:IsArenaContext(true)
        self._arenaContext = confirmedArena and true or nil
        if not confirmedArena then
            if not (InCombatLockdown and InCombatLockdown()) then
                self:RefreshLiveRoster()
            elseif self.containers and self.containers.arenaEnemy then
                self.containers.arenaEnemy:SetAlpha(0)
            end
            return
        end
        for _, mode in ipairs(MODE_ORDER) do
            self.testMode[mode] = nil
        end
    end
    if InCombatLockdown and InCombatLockdown() then
        -- Unit attributes were prepared on entry. During combat only repaint;
        -- protected layout changes would otherwise be delayed until match end.
        for _, mode in ipairs({ 'arena', 'arenaEnemy' }) do
            for _, frame in ipairs((self.frames and self.frames[mode]) or {}) do
                if frame.unit then
                    self:UpdateFrameVisual(frame)
                end
            end
        end
        self:OnArenaCooldownUpdate()
        return
    end
    -- Re-evaluate the live pools so layouts from the previous context are
    -- hidden as soon as arena preparation establishes the final roster.
    self:RefreshLiveRoster()
    self:OnArenaCooldownUpdate()
    -- Blizzard and external frame providers process the same preparation event.
    -- Reassert suppression after their handlers have had a chance to Show().
    if self._arenaContext and C_Timer and C_Timer.After then
        C_Timer.After(0, function() self:EnforceSinglePartyFrameSystem() end)
        C_Timer.After(0.20, function() self:EnforceSinglePartyFrameSystem() end)
    end
end

function Mod:OnAddonLoaded(_, addonName)
    if addonName == "KullThranUI_UnitFrames"
        or addonName == "Blizzard_CompactRaidFrames" then
        C_Timer.After(0, function()
            self:EnforceSinglePartyFrameSystem()
        end)
        C_Timer.After(1, function()
            self:EnforceSinglePartyFrameSystem()
        end)
    end
    -- Hook BliZzi when it finishes loading (handles the case where BliZzi loads
    -- after KUI; the immediate call in InstallExternalPartyFramesAPI handles the
    -- reverse load order).
    if addonName == "BliZzi_Interrupts" then
        InstallBliZziHook()
    end
end

-- PLAYER_SPECIALIZATION_CHANGED also fires for group members, and the player's
-- own spec change arrives with ACTIVE_TALENT_GROUP_CHANGED and a burst of
-- PLAYER_TALENT_UPDATE: one coalesced reset covers the whole burst.
function Mod:OnSpecChanged(event, unit)
    if event == "PLAYER_SPECIALIZATION_CHANGED" and unit and unit ~= "player" then return end
    if self._ktSpecChangePending then return end
    self._ktSpecChangePending = true
    C_Timer.After(0.1, function()
        self._ktSpecChangePending = nil
        self:ApplySpecChange()
    end)
end

function Mod:ApplySpecChange()
    self.auraCache = {}
    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs(self.frames[mode] or {}) do
            frame._ktInRange = nil
            frame._ktOutOfRange = false
        end
    end
    for _, mode in ipairs({ "raid", "raid40" }) do
        for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
            frame._ktInRange = nil
            frame._ktOutOfRange = false
        end
    end
    self:ApplyCurrentSpecProfile()
    self:RefreshRangeAll()
end

function Mod:UpdateFrameHealthEvent(frame)
    local unit = frame and frame.unit
    if not unit or frame.fakeUnit or not IsUnitUsable(unit) then
        self:UpdateFrameVisual(frame, false)
        return
    end

    -- Death and reconnect transitions also affect alpha, status text, auras
    -- and colors. Escalate only those transitions to the complete painter.
    local isDead = SafeUnitBoolean(UnitIsDeadOrGhost, unit)
    local isConnected = SafeUnitBoolean(UnitIsConnected, unit)
    if frame._ktEventDead == nil
        or frame._ktEventDead ~= isDead
        or frame._ktEventConnected ~= isConnected then
        frame._ktEventDead = isDead
        frame._ktEventConnected = isConnected
        self:UpdateFrameVisual(frame, false)
        return
    end
    if isDead or isConnected == false then return end

    local db = self:GetModeDB(frame.mode or "party")
    local hpPercent = UnitHealthPercent(unit, true, CurveConstants.ScaleTo100)
    -- The text layout is repaired on every health event, even when the value did not
    -- change: native frames lose their text anchors in combat (see party_frame_styles).
    if ns.PF_Styles and frame._pfNativeStyle then
        ns.PF_Styles.UpdateHealthText(frame, db)
    end
    -- State-stamped paint: an event that arrives without a
    -- real value change (idle aura/range refresh, duplicate fires) must not write
    -- the bar. Avoids the sustained idle PartyFrames cost in large raids.
    local hpSecret = IsSecretValue(hpPercent)
    if not hpSecret and frame._ktHealthPct ~= nil and frame._ktHealthPct == hpPercent then return end
    if hpSecret then
        frame._ktHealthPct = nil
    else
        frame._ktHealthPct = hpPercent
    end
    ns.PF_SetBarValue(frame.health, hpPercent, db)
    SetHealthText(frame.valueText, unit, db, hpPercent)
end

function Mod:UpdateFramePowerEvent(frame, event)
    local unit = frame and frame.unit
    if not unit or frame.fakeUnit or not IsUnitUsable(unit) then
        self:UpdateFrameVisual(frame, false)
        return
    end
    local db = self:GetModeDB(frame.mode or "party")
    if db.showPowerBar == false then
        -- The events stay registered while another mode shows the bar.
        if frame.power:IsShown() then frame.power:Hide() end
        frame._ktPowerMax = nil
        return
    end
    if SafeUnitBoolean(UnitIsDeadOrGhost, unit)
        or SafeUnitBoolean(UnitIsConnected, unit) == false then
        return
    end
    local power = UnitPower and UnitPower(unit)
    local maxPower = UnitPowerMax and UnitPowerMax(unit)
    -- A group member's power comes back secret (always on Forever, in restricted
    -- content on Retail). Lua cannot read it, but the bar takes it as it is, as
    -- Blizzard's own compact frames do, so the bar shows instead of hiding.
    local powerSecret = IsSecretValue(power) or IsSecretValue(maxPower)
    if db.showPowerBar == false
        or (not powerSecret and (type(power) ~= "number" or type(maxPower) ~= "number")) then
        frame.power:Hide()
        frame._ktPowerMax = nil
        return
    end
    if powerSecret then
        -- Secret values cannot be compared: no state stamp, paint every event.
        frame._ktPowerMax, frame._ktPowerValue = nil, nil
        frame.power:SetMinMaxValues(0, maxPower)
        ns.PF_SetBarValue(frame.power, power, db)
        frame.power:Show()
        if event == "UNIT_DISPLAYPOWER" then
            local pr, pg, pb = GetPowerColor(unit)
            frame.power:SetStatusBarColor(pr, pg, pb, 0.9)
        end
        return
    end
    if event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" or frame._ktPowerMax ~= maxPower then
        frame.power:SetMinMaxValues(0, maxPower)
        frame._ktPowerMax = maxPower
    end
    -- State-stamped paint: skip duplicate SetValue when power did not change.
    if frame._ktPowerValue ~= nil and frame._ktPowerValue == power then return end
    frame._ktPowerValue = power
    ns.PF_SetBarValue(frame.power, power, db)
    frame.power:Show()
    if event == "UNIT_DISPLAYPOWER" then
        local pr, pg, pb = GetPowerColor(unit)
        frame.power:SetStatusBarColor(pr, pg, pb, 0.9)
    end
end

function Mod:UpdateFrameAbsorbEvent(frame)
    local unit = frame and frame.unit
    if not unit or frame.fakeUnit or not IsUnitUsable(unit) then
        self:UpdateFrameVisual(frame, false)
        return
    end
    local db = self:GetModeDB(frame.mode or "party")
    if db.showAbsorbBar == false or not frame.absorb or not UnitGetTotalAbsorbs or not UnitHealthMax then
        if frame.absorb then frame.absorb:Hide() end
        frame._ktAbsorbMax = nil
        frame._ktAbsorbValue = nil
        return
    end

    local maxHealth = UnitHealthMax(unit, true)
    local amount = UnitGetTotalAbsorbs(unit)
    local maxSecret = IsSecretValue(maxHealth)
    local amountSecret = IsSecretValue(amount)
    if maxSecret or frame._ktAbsorbMax ~= maxHealth then
        frame.absorb:SetMinMaxValues(0, maxHealth)
        if maxSecret then frame._ktAbsorbMax = nil else frame._ktAbsorbMax = maxHealth end
    end
    if amountSecret or frame._ktAbsorbValue ~= amount then
        frame.absorb:SetValue(amount)
        if amountSecret then frame._ktAbsorbValue = nil else frame._ktAbsorbValue = amount end
    end
    frame.absorb:Show()
end

function Mod:OnUnitEvent(event, unit)
    if not unit then return end
    -- The unit event frame already tells us the exact token. Do not scan all
    -- mode pools to rediscover it, and do not repaint unrelated elements for
    -- high-frequency health/power events.
    local frames = self._auraUnitFrames and self._auraUnitFrames[unit]
    if not frames then return end
    -- Batch per unit per frame. Painting health/power inline per event was the
    -- sustained PartyFrames burst in 23-40 man raid content (every heal tick /
    -- power gain fires UNIT_HEALTH / UNIT_POWER_FREQUENT for every member).
    -- All non-health/power/identity events still paint inline (rare).
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH"
        or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER"
        or event == "UNIT_DISPLAYPOWER" then
        local flag
        if event == "UNIT_HEALTH" then
            flag = 1
        elseif event == "UNIT_MAXHEALTH" then
            flag = 5 -- health + absorb bar range (depends on max health)
        else
            -- Power events: nothing to paint while no mode shows a power bar.
            if self._powerEventsWanted == false then return end
            flag = 2
        end
        local pending = self._pendingHealthPowerUnits
        if not pending then pending = {} self._pendingHealthPowerUnits = pending end
        pending[unit] = bit.bor(pending[unit] or 0, flag)
        if not self._healthPowerFlushQueued then
            self._healthPowerFlushQueued = true
            ns.PF_HealthPowerFlushDriver:Show()
        end
        return
    end
    if event == "UNIT_PORTRAIT_UPDATE" or event == "UNIT_MODEL_CHANGED" then
        -- Only portraits care about these; reload the 3D model when it changed.
        for i = 1, #frames do
            local frame = frames[i]
            if self:IsFrameLive(frame) and frame._portraitShown then
                self:UpdatePartyPortrait(frame, self:GetModeDB(frame.mode or "party"), nil, true)
            end
        end
        return
    end
    local profiler = _G.KT and _G.KT.CombatProfiler
    local profileStarted = profiler and profiler:Begin("party.identity.paint")
    for i = 1, #frames do
        local frame = frames[i]
        if self:IsFrameLive(frame) then
            if event == "UNIT_NAME_UPDATE" and frame.unit and IsUnitUsable(frame.unit) then
                frame.nameText:SetText(FitText(MakeUnitLabel(frame.unit), frame._nameMaxChars))
            else
                self:QueueFramePaint(frame)
            end
        end
    end
    if profileStarted then profiler:End("party.identity.paint", profileStarted) end
end

-- flags: 1 = health, 2 = power, 4 = absorb range. nil = everything.
function Mod:FlushUnitHealthPower(unit, flags)
    local frames = self._auraUnitFrames and self._auraUnitFrames[unit]
    if not frames then return end
    flags = flags or 7
    local band = bit.band
    local doHealth, doPower, doAbsorb = band(flags, 1) ~= 0, band(flags, 2) ~= 0, band(flags, 4) ~= 0
    for i = 1, #frames do
        local frame = frames[i]
        if self:IsFrameLive(frame) then
            if doHealth then self:UpdateFrameHealthEvent(frame) end
            if doPower then self:UpdateFramePowerEvent(frame, "UNIT_POWER_FREQUENT") end
            if doAbsorb and frame.unit and self.UpdateFrameAbsorbEvent then
                self:UpdateFrameAbsorbEvent(frame)
            end
        end
    end
end

-- True when any mode can display a power bar. Mirrors the check in
-- UpdateFramePowerEvent (`showPowerBar == false` hides it), so a nil setting
-- keeps the old behaviour.
function Mod:AnyPowerBarShown()
    for _, mode in ipairs(MODE_ORDER) do
        local db = self:GetModeDB(mode)
        if db and db.showPowerBar ~= false then return true end
    end
    return false
end

-- Register/unregister the power events on every roster unit frame according to
-- AnyPowerBarShown. Cheap when nothing changed (single boolean compare).
function Mod:SyncPowerEvents(force)
    local want = self:AnyPowerBarShown()
    if not force and self._powerEventsWanted == want then return end
    self._powerEventsWanted = want
    local frames, units = Mod._rosterFrames, Mod._rosterUnits
    if not (frames and units) then return end
    for unit in pairs(units) do
        local f = frames[unit]
        if f then
            for _, evt in ipairs(ns.PF_RosterPowerEvents) do
                if want then f:RegisterUnitEvent(evt, unit) else f:UnregisterEvent(evt) end
            end
        end
    end
end

-- Settings can flip showPowerBar from the options panel or a layout/profile
-- change: re-sync after the entry points that apply them.
-- A method (not a bare `do` block) so no file-level local is added: the main
-- chunk sits at the 200-local cap.
function Mod:InstallPowerSyncWrappers()
    if self._powerSyncWrapped then return end
    self._powerSyncWrapped = true
    for _, name in ipairs({ "ApplyLayout", "RefreshAll", "SetConfigValue" }) do
        local original = self[name]
        if type(original) == "function" then
            self[name] = function(this, ...)
                local a, b, c = original(this, ...)
                this:SyncPowerEvents()
                return a, b, c
            end
        end
    end
end
Mod:InstallPowerSyncWrappers()

function Mod:FlushUnitAbsorbs(unit)
    local frames = self._auraUnitFrames and self._auraUnitFrames[unit]
    if not frames then return end
    for i = 1, #frames do
        local frame = frames[i]
        if self:IsFrameLive(frame) then
            self:UpdateFrameAbsorbEvent(frame)
        end
    end
end

function Mod:OnUnitAbsorb(event, unit)
    if not unit then return end
    self._pendingAbsorbUnits = self._pendingAbsorbUnits or {}
    self._pendingAbsorbUnits[unit] = true
    if not self._absorbFlushQueued then
        self._absorbFlushQueued = true
        ns.PF_AbsorbFlushDriver:Show()
    end
end

function Mod:FlushUnitAuras(unit)
    if self.auraCache then
        self.auraCache[unit] = nil
    end
    local frames = self._auraUnitFrames and self._auraUnitFrames[unit]
    if frames then
        for i = 1, #frames do
            local frame = frames[i]
            if self:IsFrameLive(frame) then
                self:UpdateFrameAuras(frame)
            end
        end
    end
end

function Mod:OnUnitAura(event, unit, updateInfo)
    if not unit then return end

    -- The UNIT_AURA updateInfo payload and its nested lists can be protected in
    -- PvP/instance secrecy: only inspect them when readable, gate every field
    -- with issecretvalue, and when unreadable assume composition churn (one
    -- coalesced rescan is cheaper than an error). Duration/stack-only renewals
    -- (constant in a 40-man raid, idle or in combat) skip the rescan entirely:
    -- the native containers update themselves, and the custom flush is only
    -- needed for added/removed/full-composition edges.
    local okToResolve = true
    if type(updateInfo) == "table" and issecretvalue and not issecretvalue(updateInfo) then
        local isFull = updateInfo.isFullUpdate
        local added = updateInfo.addedAuras
        local removed = updateInfo.removedAuraInstanceIDs
        local anySecret = (issecretvalue and (issecretvalue(isFull) or issecretvalue(added) or issecretvalue(removed))) or false
        if not anySecret then
            okToResolve = isFull == true
                or (type(added) == "table" and next(added) ~= nil)
                or (type(removed) == "table" and next(removed) ~= nil)
        end
    end
    if not okToResolve then return end

    if not Mod._pendingAuraUnits then Mod._pendingAuraUnits = {} end
    Mod._pendingAuraUnits[unit] = true
    if not Mod._auraFlushQueued then
        Mod._auraFlushQueued = true
        ns.PF_AuraFlushDriver:Show()
    end
end

function Mod:RefreshAllIndicators()
    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs(not self:IsPoolHidden(mode) and self.frames[mode] or {}) do
            if frame:IsShown() then
                self:UpdateFrameIndicators(frame, frame.fakeUnit and GetTestUnitData(frame.fakeUnit, frame.mode or mode) or nil)
            end
        end
    end
    for _, mode in ipairs({ "raid", "raid40" }) do
        for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
            if frame:IsShown() then
                self:UpdateFrameIndicators(frame, frame.fakeUnit and GetTestUnitData(frame.fakeUnit, frame.mode or mode) or nil)
            end
        end
    end
end

function Mod:OnRaidTargetUpdate()
    self:RefreshAllIndicators()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, function()
            self:RefreshAllIndicators()
        end)
    end
end

function Mod:SyncMissingBuffCombat(inCombat)
    self._ktMissingBuffCombat = inCombat or nil
    local byUnit = self._auraUnitFrames
    if not self:CanIterateTable(byUnit) then return end
    for unit, frames in pairs(byUnit) do
        if inCombat then
            for i = 1, #frames do
                HideAuraIcon(frames[i].missingBuffIcon)
            end
        else
            self._pendingAuraUnits = self._pendingAuraUnits or {}
            self._pendingAuraUnits[unit] = true
        end
    end
    if not inCombat and not self._auraFlushQueued and self._pendingAuraUnits and next(self._pendingAuraUnits) then
        self._auraFlushQueued = true
        ns.PF_AuraFlushDriver:Show()
    end
end

function Mod:PLAYER_REGEN_ENABLED()
    self:SyncMissingBuffCombat(false)
    if self.pendingExternalFrameHide then
        self.pendingExternalFrameHide = nil
        self:EnforceSinglePartyFrameSystem()
    end
    if self.pendingPresetKey then
        local presetKey = self.pendingPresetKey
        self.pendingPresetKey = nil
        self:ApplyPreset(presetKey, true)
        return
    end
    if self.pendingAll then
        self.pendingAll = nil
        self:RefreshAll()
        return
    end
    if self.pendingRoster then
        self.pendingRoster = nil
        self:RefreshLiveRoster()
    end
    if self:CanIterateTable(self.pendingRosterModes) then
        for mode in pairs(self.pendingRosterModes) do
            self.pendingRosterModes[mode] = nil
            self:RefreshRosterLayout(mode)
        end
    end
    if not self:CanIterateTable(self.pendingLayout) then return end
    for mode in pairs(self.pendingLayout) do
        self.pendingLayout[mode] = nil
        self:ApplyLayout(mode)
    end
end

function Mod:PLAYER_REGEN_DISABLED()
    self:SyncMissingBuffCombat(true)
    if not GameTooltip or GameTooltip:IsForbidden() then return end
    local owner = GameTooltip:GetOwner()
    if owner and owner._ktPartyFrame then
        GameTooltip:Hide()
    end
end

function Mod:RandomizeTestClasses()
    local classes = IS_FOREVER_CLIENT and {"DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR"}
        or {"HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR", "DRUID", "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER"}
    ns.PF_TestClassOverrides, ns.PF_TestNameOverrides = ns.PF_RollTestHeroes(classes)
end
function Mod:SetTestMode(mode, enabled)
    mode = NormalizeMode(mode)
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    self.testAuraSeeds = self.testAuraSeeds or {}
    if enabled then
        -- Test layouts are mutually exclusive; otherwise raid samples can remain
        -- visible over an arena preview and look like the live arena layout.
        for _, otherMode in ipairs(MODE_ORDER) do
            self.testMode[otherMode] = nil
        end
        self.testAuraSeeds[mode] = math.random(1, 100000)
        self:RandomizeTestClasses()
    end
    self.testMode[mode] = enabled and true or nil
    self.auraCache = {}
    self:RefreshAll()
    self:UpdateTestAnimationState()
    return true
end

function Mod:RandomizeTestAuras(mode)
    mode = NormalizeMode(mode)
    self.testAuraSeeds = self.testAuraSeeds or {}
    self.testAuraSeeds[mode] = math.random(1, 100000)
    self.auraCache = {}
    if self.testMode and self.testMode[mode] then
        self:ApplyLayout(mode)
    end
    return true
end

function Mod:IsTestMode(mode)
    mode = NormalizeMode(mode)
    return self.testMode and self.testMode[mode] == true
end

function Mod:ToggleTestMode(mode)
    mode = NormalizeMode(mode)
    return self:SetTestMode(mode, not self:IsTestMode(mode))
end

function Mod:HideAllTests()
    if InCombatLockdown and InCombatLockdown() then return false, "combat" end
    for _, mode in ipairs(MODE_ORDER) do
        self.testMode[mode] = nil
    end
    self:RefreshAll()
    self:UpdateTestAnimationState()
    return true
end

function Mod:HasActiveTestMode()
    for _, mode in ipairs(MODE_ORDER) do
        if self.testMode and self.testMode[mode] then
            return true
        end
    end
    return false
end

function Mod:UpdateTestFrames()
    for _, mode in ipairs(MODE_ORDER) do
        if self.testMode and self.testMode[mode] then
            for _, frame in ipairs(self.frames[mode] or {}) do
                if frame:IsShown() and frame.fakeUnit then
                    self:UpdateFrameVisual(frame, false)
                end
            end
            for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
                if frame:IsShown() and frame.fakeUnit then
                    self:UpdateFrameVisual(frame, false)
                end
            end
        end
    end
end

function Mod:UpdateTestAnimationState()
    if self:HasActiveTestMode() then
        if self.testAnimationTicker or not C_Timer then return end
        self.testAnimationPhase = 0
        self.testAnimationTicker = C_Timer.NewTicker(0.05, function()
            self.testAnimationPhase = ((self.testAnimationPhase or 0) + 0.02) % 1
            self:UpdateTestFrames()
        end)
    elseif self.testAnimationTicker then
        self.testAnimationTicker:Cancel()
        self.testAnimationTicker = nil
        self.testAnimationPhase = 0
    end
end

function Mod:HighlightVisibleFrames()
    local function HighlightFrame(frame)
        if frame:IsShown() then
            frame:SetAlpha(1)
            if frame.hover then
                if frame._pfNativeStyle then
                    frame.hover:SetVertexColor(1, 1, 1, 0.24)
                else
                    frame.hover:SetColorTexture(1, 1, 1, 0.24)
                end
                frame.hover:Show()
                C_Timer.After(0.35, function()
                    if frame and frame.hover then
                        if frame._pfNativeStyle then
                            frame.hover:SetVertexColor(1, 1, 1, 0.16)
                        else
                            frame.hover:SetColorTexture(1, 1, 1, 0.08)
                        end
                    end
                end)
            end
        end
    end

    for _, mode in ipairs(MODE_ORDER) do
        for _, frame in ipairs(self.frames[mode] or {}) do
            HighlightFrame(frame)
        end
    end
    for _, mode in ipairs({ "raid", "raid40" }) do
        for _, frame in ipairs((self.ownGroupFrames and self.ownGroupFrames[mode]) or {}) do
            HighlightFrame(frame)
        end
    end
    return true
end

function Mod:GetRosterSnapshot(mode)
    mode = NormalizeMode(mode)
    local rows = {}
    local units = self:GetUnits(mode)
    for _, unit in ipairs(units) do
        if type(unit) == "table" then
            if unit.fake then
                local data = GetTestUnitData(unit, mode)
                rows[#rows + 1] = {
                    unit = unit.isPlayer and "player" or (mode .. tostring(unit.index or 1)),
                    name = data.name or "",
                    role = data.role or "",
                }
            elseif IsUnitUsable(unit.unit) then
                local role = GetAccessibleUnitRole(unit.unit)
                rows[#rows + 1] = {
                    unit = unit.unit,
                    name = MakeUnitLabel(unit.unit),
                    role = role ~= "NONE" and role or "",
                }
            end
        elseif IsUnitUsable(unit) then
            local role = GetAccessibleUnitRole(unit)
            rows[#rows + 1] = {
                unit = unit,
                name = MakeUnitLabel(unit),
                role = role ~= "NONE" and role or "",
            }
        end
    end
    return rows
end

function Mod:LoadPosition(mode)
    self:EnsureDB()
    local modeKey = self:NormalizePositionKey(mode)
    local pos = CopyPosition(self.db.positions[modeKey])
    if modeKey == "party" and self.db.party and self.db.party.growDirection == "HORIZONTAL" then
        if pos and pos.point == "TOPLEFT" and pos.x == 115 and pos.y == -230 then
            return { point = "BOTTOM", relativePoint = "BOTTOM", x = 0, y = 240, scale = pos.scale or 1 }
        end
    end
    return pos
end

function Mod:SavePosition(mode, point, relativePoint, x, y, scale)
    self:EnsureDB()
    mode = self:NormalizePositionKey(mode)
    self.db.positions[mode] = self.db.positions[mode] or {}
    self.db.positions[mode].point = point
    self.db.positions[mode].relativePoint = relativePoint
    self.db.positions[mode].x = x
    self.db.positions[mode].y = y
    self.db.positions[mode].scale = scale
    local presetKey = self.db.activePreset
    if presetKey then
        self.db.profilePositions = self.db.profilePositions or {}
        self.db.profilePositions[presetKey] = self.db.profilePositions[presetKey] or {}
        self.db.profilePositions[presetKey][mode] = CopyPosition(self.db.positions[mode])
    end
end

function Mod:ApplyPosition(mode)
    if InCombatLockdown and InCombatLockdown() then return end
    mode = NormalizeMode(mode)
    local frame = self.containers and self.containers[mode]
    if not frame then return end
    local pos = self:LoadPosition(mode)
    frame:ClearAllPoints()
    frame:SetPoint(pos.point or "CENTER", UIParent, pos.relativePoint or pos.point or "CENTER", pos.x or 0, pos.y or 0)
end

function Mod:ApplyOwnGroupPosition(mode)
    if InCombatLockdown and InCombatLockdown() then return end
    mode = NormalizeMode(mode)
    local frame = self.ownGroupContainers and self.ownGroupContainers[mode]
    local positionKey = self:GetOwnGroupPositionKey(mode)
    if not (frame and positionKey) then return end
    local pos = self:LoadPosition(positionKey)
    frame:ClearAllPoints()
    frame:SetPoint(pos.point or "CENTER", UIParent, pos.relativePoint or pos.point or "CENTER", pos.x or 0, pos.y or 0)
end

function Mod:RegisterUnlockElements()
    if self.elementsRegistered or not KT.RegisterMovableElements then return end

    local labels = {
        party = "Party Frames - Party",
        raid = "Party Frames - Raid",
        raid40 = "Party Frames - Raid 40",
        boss = "Party Frames - Boss",
        raidOwnGroup = "Party Frames - Own Group",
        arena = "Party Frames - Arena",
        arenaEnemy = "Party Frames - Arena Enemies",
    }
    local elements = {}
    for index, mode in ipairs(MODE_ORDER) do
        elements[#elements + 1] = {
            key = "PARTYFRAMES_" .. mode:upper(),
            label = labels[mode],
            group = "Party Frames",
            order = 20 + index,
            getFrame = function()
                return self.containers[mode]
            end,
            getSize = function()
                local frame = self.containers[mode]
                if frame and frame:IsShown() then return frame:GetSize() end
                return self:GetContainerSize(mode)
            end,
            -- Tamano de cada marco del modo (mismos ajustes que el panel).
            sizeLabels = { width = "Frame Width", height = "Frame Height" },
            getEditableSize = function()
                return tonumber(self:GetConfigValue(mode, "frameWidth", 125)) or 125,
                    tonumber(self:GetConfigValue(mode, "frameHeight", 40)) or 40
            end,
            setEditableSize = function(_, width, height)
                if tonumber(self:GetConfigValue(mode, "frameWidth", 125)) ~= width then
                    self:SetConfigValue(mode, "frameWidth", width)
                end
                if tonumber(self:GetConfigValue(mode, "frameHeight", 40)) ~= height then
                    self:SetConfigValue(mode, "frameHeight", height)
                end
            end,
            isHidden = function()
                local frame = self.containers[mode]
                if IsRaidMode(mode) and KT._unlockActive then
                    local db = self:GetModeDB(mode)
                    return not frame or self.db.enable == false or db.enable == false
                end
                return not (frame and frame:IsShown())
            end,
            loadPosition = function()
                return self:LoadPosition(mode)
            end,
            clearPosition = function(key)
                local pf = KT.db and KT.db.profile and KT.db.profile.partyFrames
                local positionKey = ({
                    PARTYFRAMES_PARTY = "party", PARTYFRAMES_RAID = "raid", PARTYFRAMES_RAID40 = "raid40",
                    PARTYFRAMES_ARENA = "arena", PARTYFRAMES_ARENAENEMY = "arenaEnemy", PARTYFRAMES_BOSS = "boss",
                    PARTYFRAMES_RAID_OWN_GROUP = "raidOwnGroup", PARTYFRAMES_RAID40_OWN_GROUP = "raid40OwnGroup",
                })[key]
                if type(pf) == "table" and positionKey then
                    if type(pf.positions) == "table" then pf.positions[positionKey] = nil end
                    -- Each preset keeps its own copy, restored on a spec switch.
                    if type(pf.profilePositions) == "table" then
                        for preset, saved in pairs(pf.profilePositions) do
                            if type(saved) == "table" then
                                saved[positionKey] = nil
                                if next(saved) == nil then pf.profilePositions[preset] = nil end
                            end
                        end
                    end
                end
            end,
            savePosition = function(_, point, relativePoint, x, y, scale)
                self:SavePosition(mode, point, relativePoint, x, y, scale)
            end,
            applyPosition = function()
                self:ApplyPosition(mode)
            end,
        }
    end
    for index, mode in ipairs({ "raid", "raid40" }) do
        local positionKey = self:GetOwnGroupPositionKey(mode)
        elements[#elements + 1] = {
            key = "PARTYFRAMES_" .. mode:upper() .. "_OWN_GROUP",
            label = mode == "raid40" and "Party Frames - Own Group (Raid 40)" or labels.raidOwnGroup,
            group = "Party Frames",
            order = 30 + index,
            getFrame = function()
                return self.ownGroupContainers and self.ownGroupContainers[mode]
            end,
            getSize = function()
                local frame = self.ownGroupContainers and self.ownGroupContainers[mode]
                if frame and frame:IsShown() then return frame:GetSize() end
                return self:GetOwnGroupContainerSize(mode)
            end,
            isHidden = function()
                local frame = self.ownGroupContainers and self.ownGroupContainers[mode]
                if KT._unlockActive then
                    local db = self:GetModeDB(mode)
                    return not frame or self.db.enable == false or db.enable == false
                        or db.raidPopOutOwnGroup ~= true or db.raidUseGroups == false
                end
                return not (frame and frame:IsShown())
            end,
            loadPosition = function()
                return self:LoadPosition(positionKey)
            end,
            clearPosition = function(key)
                local pf = KT.db and KT.db.profile and KT.db.profile.partyFrames
                local positionKey = ({
                    PARTYFRAMES_PARTY = "party", PARTYFRAMES_RAID = "raid", PARTYFRAMES_RAID40 = "raid40",
                    PARTYFRAMES_ARENA = "arena", PARTYFRAMES_ARENAENEMY = "arenaEnemy", PARTYFRAMES_BOSS = "boss",
                    PARTYFRAMES_RAID_OWN_GROUP = "raidOwnGroup", PARTYFRAMES_RAID40_OWN_GROUP = "raid40OwnGroup",
                })[key]
                if type(pf) == "table" and positionKey then
                    if type(pf.positions) == "table" then pf.positions[positionKey] = nil end
                    -- Each preset keeps its own copy, restored on a spec switch.
                    if type(pf.profilePositions) == "table" then
                        for preset, saved in pairs(pf.profilePositions) do
                            if type(saved) == "table" then
                                saved[positionKey] = nil
                                if next(saved) == nil then pf.profilePositions[preset] = nil end
                            end
                        end
                    end
                end
            end,
            savePosition = function(_, point, relativePoint, x, y, scale)
                self:SavePosition(positionKey, point, relativePoint, x, y, scale)
            end,
            applyPosition = function()
                self:ApplyOwnGroupPosition(mode)
            end,
        }
    end

    KT:RegisterMovableElements(elements)
    self.elementsRegistered = true
end


-- Centralized Aura Duration Update.
-- Driven by Mod:ArmAuraDurationDriver(): an OnUpdate that runs only while at
-- least one unit frame is shown and disarms itself once the last one hides,
-- replacing the permanent 0.2s C_Timer.NewTicker. Returns whether any frame is
-- still visible so the driver can keep itself alive.
Mod.CentralAuraUpdate = function()
    local active = Mod._durationIcons
    if not active then return false end

    local anyActive = false
    local now = _G.GetTime and _G.GetTime() or 0
    for icon in pairs(active) do
        local expirationTime = icon._auraExpirationTime
        if icon:IsShown() and icon._updateDurationText
            and expirationTime and expirationTime > 0 then
            icon:_updateDurationText()
            if expirationTime > now then
                anyActive = true
            else
                active[icon] = nil
            end
        else
            active[icon] = nil
        end
    end
    return anyActive
end
