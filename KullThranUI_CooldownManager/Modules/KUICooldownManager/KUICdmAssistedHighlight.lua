--------------------------------------------------------------------------------
--  KUICdmAssistedHighlight.lua
--  "Assisted Combat Highlight" option of the CDM bars: marks the icon of the
--  spell that Blizzard's Assisted Combat recommends casting next, with the same
--  rotation-helper ants the action bars use.
--
--  Only clients that ship Blizzard's AssistedCombatManager offer the feature
--  (Retail). Forever does not load it, so there the option stays hidden and
--  nothing here runs.
--
--  The recommendation is read directly from C_AssistedCombat with
--  checkForVisibleButton = false, so it works with Blizzard's own highlight
--  turned off and with the action bars hidden.
--------------------------------------------------------------------------------
local _, ns = ...

local UPDATE_INTERVAL = 0.1
local FLIPBOOK_ATLAS = "RotationHelper_Ants_Flipbook"
local FLIPBOOK_SCALE = 66 / 45            -- Blizzard's ants texture over a 45 px button
local SHAPED_COLOR = { 0.35, 0.75, 1.0 }  -- trace colour on icons with a custom shape

local issecretvalue = issecretvalue or function() return false end

local shownIcons = {}   -- icon -> true while its highlight is showing
local driver            -- OnUpdate frame, created on first use
local elapsedSinceTick = 0
local lastSpellID

-- True on clients where Blizzard offers Assisted Combat at all.
function ns.CDMAssistedHighlightSupported()
    return AssistedCombatManager ~= nil
        and C_AssistedCombat ~= nil
        and C_AssistedCombat.GetNextCastSpell ~= nil
end

local function AnyBarWantsHighlight()
    local bars = ns.barDataByKey
    if not bars then return false end
    for _, bd in pairs(bars) do
        if bd and bd.assistedCombatHighlight then return true end
    end
    return false
end

local function NextCastSpell()
    if C_AssistedCombat.IsAvailable then
        local ok, available = pcall(C_AssistedCombat.IsAvailable)
        if not ok or not available then return nil end
    end
    local ok, spellID = pcall(C_AssistedCombat.GetNextCastSpell, false)
    if not ok or spellID == nil or issecretvalue(spellID) then return nil end
    return spellID
end

local function IsShaped(icon)
    return icon._shapeApplied and icon._shapeName and icon._shapeName ~= "none"
end

local function GetHighlightFrame(icon)
    local frame = icon._kuiAssistHighlight
    if frame then return frame end
    frame = CreateFrame("Frame", nil, icon)
    frame:SetPoint("CENTER", icon, "CENTER")
    frame:EnableMouse(false)
    local tex = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetPoint("CENTER", frame, "CENTER")
    tex:SetAtlas(FLIPBOOK_ATLAS)
    local group = tex:CreateAnimationGroup()
    group:SetLooping("REPEAT")
    local anim = group:CreateAnimation("FlipBook")
    anim:SetFlipBookRows(6)
    anim:SetFlipBookColumns(5)
    anim:SetFlipBookFrames(30)
    anim:SetDuration(1)
    anim:SetFlipBookFrameWidth(0)
    anim:SetFlipBookFrameHeight(0)
    -- Playing and stopping once leaves a single cell of the flipbook showing
    -- instead of the whole sheet.
    group:Play()
    group:Stop()
    frame.tex, frame.group = tex, group
    icon._kuiAssistHighlight = frame
    return frame
end

local function ShowHighlight(icon, inCombat)
    local frame = GetHighlightFrame(icon)
    local w, h = icon:GetWidth() or 0, icon:GetHeight() or 0
    if w < 4 then w = 36 end
    if h < 4 then h = w end
    frame:SetSize(w, h)
    frame:SetFrameStrata(icon:GetFrameStrata() or "MEDIUM")
    frame:SetFrameLevel((icon:GetFrameLevel() or 0) + 10)
    frame:Show()

    if IsShaped(icon) and ns.CDMStartExtraGlow then
        -- Follow the custom outline with the GCD trace.
        frame.tex:Hide()
        frame.group:Stop()
        if not frame._traceOn then
            ns.CDMStartExtraGlow(frame, "gcd", SHAPED_COLOR[1], SHAPED_COLOR[2], SHAPED_COLOR[3])
            frame._traceOn = true
        end
    else
        if frame._traceOn and ns.CDMStopExtraGlows then
            ns.CDMStopExtraGlows(frame)
            frame._traceOn = nil
        end
        frame.tex:SetSize(w * FLIPBOOK_SCALE, h * FLIPBOOK_SCALE)
        frame.tex:Show()
        -- Like the action bars: animated in combat, still outside it.
        if inCombat then
            if not frame.group:IsPlaying() then frame.group:Play() end
        elseif frame.group:IsPlaying() then
            frame.group:Stop()
        end
    end
    shownIcons[icon] = true
end

local function HideHighlight(icon)
    local frame = icon._kuiAssistHighlight
    if frame then
        if frame._traceOn and ns.CDMStopExtraGlows then
            ns.CDMStopExtraGlows(frame)
            frame._traceOn = nil
        end
        frame.group:Stop()
        frame:Hide()
    end
    shownIcons[icon] = nil
end

local function HideAll()
    for icon in pairs(shownIcons) do HideHighlight(icon) end
end

local function IconMatches(icon, spellID)
    local sid, base = icon._spellID, icon._baseSpellID
    if sid == spellID or base == spellID then return true end
    -- The recommendation can name the talent override of the tracked spell.
    if base and C_Spell and C_Spell.GetOverrideSpell then
        local ok, override = pcall(C_Spell.GetOverrideSpell, base)
        if ok and not issecretvalue(override) and override == spellID then return true end
    end
    return false
end

local function Refresh(spellID)
    local wanted = {}
    local bars, iconsByBar = ns.barDataByKey, ns.cdmBarIcons
    if spellID and bars and iconsByBar then
        for barKey, icons in pairs(iconsByBar) do
            local bd = bars[barKey]
            if bd and bd.assistedCombatHighlight then
                for _, icon in ipairs(icons) do
                    if icon:IsShown() and IconMatches(icon, spellID) then
                        wanted[icon] = true
                    end
                end
            end
        end
    end
    for icon in pairs(shownIcons) do
        if not wanted[icon] then HideHighlight(icon) end
    end
    local inCombat = UnitAffectingCombat("player") and true or false
    for icon in pairs(wanted) do ShowHighlight(icon, inCombat) end
end

local function OnUpdate(_, elapsed)
    elapsedSinceTick = elapsedSinceTick + elapsed
    if elapsedSinceTick < UPDATE_INTERVAL then return end
    elapsedSinceTick = 0
    lastSpellID = NextCastSpell()
    Refresh(lastSpellID)
end

-- Starts or stops the updates after a load or an options change.
function ns.CDMUpdateAssistedHighlightDriver()
    local active = ns.CDMAssistedHighlightSupported() and AnyBarWantsHighlight()
    if active then
        if not driver then
            driver = CreateFrame("Frame")
            driver:SetScript("OnEvent", function()
                Refresh(lastSpellID) -- switch the ants between animated and still
            end)
        end
        driver:RegisterEvent("PLAYER_REGEN_DISABLED")
        driver:RegisterEvent("PLAYER_REGEN_ENABLED")
        elapsedSinceTick = UPDATE_INTERVAL
        driver:SetScript("OnUpdate", OnUpdate)
        driver:Show()
    elseif driver then
        driver:UnregisterAllEvents()
        driver:SetScript("OnUpdate", nil)
        driver:Hide()
        lastSpellID = nil
        HideAll()
    end
end
