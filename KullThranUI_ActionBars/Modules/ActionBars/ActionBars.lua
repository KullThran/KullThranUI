-- Modules/ActionBars/ActionBars.lua (moved from Modules/ActionBars.lua)
local _, ns = ...
local KT = _G.KT
local Mod = KT:NewModule("ActionBars", "AceEvent-3.0", "AceHook-3.0")
local LSM = LibStub("LibSharedMedia-3.0", true)

-- Cache globals
local _G = _G
local pairs, ipairs = pairs, ipairs
local wipe = wipe
local pcall = pcall
local hooksecurefunc = hooksecurefunc
local C_Timer = C_Timer
local RANGE_INDICATOR = _G.RANGE_INDICATOR
local UIFrameFadeIn, UIFrameFadeOut = UIFrameFadeIn, UIFrameFadeOut
local ActionButton_HideOverlayGlow = ActionButton_HideOverlayGlow
local ActionButton_ShowOverlayGlow = ActionButton_ShowOverlayGlow

local SMP = "Interface\\AddOns\\KullThranUI\\Modules\\SimplicityTextures\\"
local SHAPE_MEDIA = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\portraits\\"

local function IsSecureActionButtonSafeMode()
    -- Secret-value clients require the native action-button cooldown pipeline
    -- to remain completely unhooked. Feature detection also covers PTR/beta
    -- builds whose TOC number may not yet match the retail threshold.
    if type(_G.issecretvalue) == "function" or type(_G.canaccessvalue) == "function" then
        return true
    end
    local interfaceVersion = _G.GetBuildInfo and select(4, _G.GetBuildInfo())
    interfaceVersion = tonumber(interfaceVersion) or 0
    return interfaceVersion >= 120000
end

local function IsBlizzardActionButton(button)
    local name = button and button.GetName and button:GetName()
    if type(name) ~= "string" then return false end
    return name:find("^ActionButton%d+$") ~= nil
        or name:find("^MultiBarBottomLeftButton%d+$") ~= nil
        or name:find("^MultiBarBottomRightButton%d+$") ~= nil
        or name:find("^MultiBarRightButton%d+$") ~= nil
        or name:find("^MultiBarLeftButton%d+$") ~= nil
        or name:find("^MultiBar5Button%d+$") ~= nil
        or name:find("^MultiBar6Button%d+$") ~= nil
        or name:find("^MultiBar7Button%d+$") ~= nil
        or name:find("^PetActionButton%d+$") ~= nil
        or name:find("^StanceButton%d+$") ~= nil
end

local function CanMutateActionButtonCooldown(button)
    if not IsSecureActionButtonSafeMode() then
        return true
    end

    -- On secret-value clients Blizzard must be the only code that mutates the
    -- native cooldown widgets of secure action buttons. Even a visual-only
    -- change (mask, swipe texture, anchors, alpha or a Lua field) can make the
    -- later SetCooldown(secret, secret, secret) call run through a tainted
    -- object path.
    if IsBlizzardActionButton(button) then
        return false
    end

    if button and button.IsProtected then
        local ok, isProtected = pcall(button.IsProtected, button)
        if ok and isProtected then
            return false
        end
    end

    return true
end

-- Diccionarios de texturas para cada forma
local SHAPE_MASKS = {
    ["CIRCLE"]  = SHAPE_MEDIA .. "circle_mask.tga",
    ["CSQUARE"] = SHAPE_MEDIA .. "csquare_mask.tga",
    ["HEXAGON"] = SHAPE_MEDIA .. "hexagon_mask.tga",
    ["DIAMOND"] = SHAPE_MEDIA .. "diamond_mask.tga",
    ["SHIELD"]  = SHAPE_MEDIA .. "shield_mask.tga",
}

local SHAPE_BORDERS = {
    ["CIRCLE"]  = SHAPE_MEDIA .. "circle_border.tga",
    ["CSQUARE"] = SHAPE_MEDIA .. "csquare_border.tga",
    ["HEXAGON"] = SHAPE_MEDIA .. "hexagon_border.tga",
    ["DIAMOND"] = SHAPE_MEDIA .. "diamond_border.tga",
    ["SHIELD"]  = SHAPE_MEDIA .. "shield_border.tga",
}

-- ============================================================================
-- LÓGICA DE DETECCIÓN DE FORMA POR BARRA
-- ============================================================================
local function GetShapeForButton(name)
    if not name then return "NONE" end
    local db = KT.db.profile.actionbars
    if not db or db.buttonStyle == "BLIZZARD" then return "NONE" end

    local specific = "GLOBAL"
    if name:find("^ActionButton") then
        specific = db.shapeBar1
    elseif name:find("^MultiBarBottomLeft") then
        specific = db.shapeBar2
    elseif name:find("^MultiBarBottomRight") then
        specific = db.shapeBar3
    elseif name:find("^MultiBarRight") then
        specific = db.shapeBar4
    elseif name:find("^MultiBarLeft") then
        specific = db.shapeBar5
    elseif name:find("^MultiBar5") then
        specific = db.shapeBar6
    elseif name:find("^MultiBar6") then
        specific = db.shapeBar7
    elseif name:find("^MultiBar7") then
        specific = db.shapeBar8
    elseif name:find("^PetActionButton") then
        specific = db.shapePet
    elseif name:find("^StanceButton") then
        specific = db.shapeStance
    end

    if not specific or specific == "GLOBAL" then
        return db.buttonShape or "NONE"
    end
    return specific
end

function Mod:GetButtonShape(btn)
    return GetShapeForButton(btn and btn.GetName and btn:GetName())
end

-- ============================================================================
-- INIT & ENABLE
-- ============================================================================

function Mod:OnInitialize()
    if KT.db and KT.db.profile then
        if KT.db.profile.actionbars and KT.db.profile.actionbars.bars then
            KT.db.profile.actionbars = nil
        end
        if not KT.db.profile.actionbars then
            KT.db.profile.actionbars = {
                enable = true,
                buttonStyle = "BLIZZARD",
                frameArtKit = "default",
                buttonShape = "NONE",

                -- Per Bar shapes defaults
                shapeBar1 = "GLOBAL",
                shapeBar2 = "GLOBAL",
                shapeBar3 = "GLOBAL",
                shapeBar4 = "GLOBAL",
                shapeBar5 = "GLOBAL",
                shapeBar6 = "GLOBAL",
                shapeBar7 = "GLOBAL",
                shapeBar8 = "GLOBAL",
                shapePet = "GLOBAL",
                shapeStance = "GLOBAL",

                hideHotkeys = false,
                hideMacroText = false,
                font = "AAA_ITC_Avant_Garde",
                fontSize = 16,
                fontOutline = "OUTLINE",
                fontColor = { r = 1, g = 1, b = 1, a = 1 },

                fadeBar1 = false,
                fadeBar2 = false,
                fadeBar3 = false,
                fadeBar4 = false,
                fadeBar5 = false,
                fadeBar6 = false,
                fadeBar7 = false,
                fadeBar8 = false,
                fadePet = false,
                fadeStance = false,

                hotkeyFont = "KullThran Font",
                showKeypressIndicator = true,
                hotkeyFontSize = 12,
                hotkeyFontOutline = "OUTLINE",
                hotkeyFontColor = { r = 1, g = 1, b = 1, a = 1 },
                macroFont = "KullThran Font",
                macroFontSize = 12,
                macroFontOutline = "OUTLINE",
                macroFontColor = { r = 1, g = 1, b = 1, a = 1 },

                buttonSpacing = 0,
                buttonPadding = 0,
                buttonBackdropColor = { r = 0, g = 0, b = 0, a = 1 },
            }
        end
        if KT.VisualThemes and KT.VisualThemes.ApplyCurrentThemeToModule then
            KT.VisualThemes:ApplyCurrentThemeToModule("actionbars")
        end
    end
end

function Mod:OnEnable()
    if not KT.db.profile.actionbars or not KT.db.profile.actionbars.enable then return end

    self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnPlayerEnteringWorld")
    self:RegisterEvent("UPDATE_BINDINGS", "RestyleBarsForEvent")
    self:RegisterEvent("ACTIONBAR_PAGE_CHANGED", "OnActionBarPageChanged")
    self:RegisterEvent("UPDATE_BONUS_ACTIONBAR", "OnActionBarPageChanged")
    self:RegisterEvent("UPDATE_SHAPESHIFT_FORM", "OnActionBarPageChanged")
    self:RegisterEvent("ACTIONBAR_SLOT_CHANGED", "OnActionBarSlotChanged")

    if _G.ActionButton_UpdateHotkeys then
        self:SecureHook("ActionButton_UpdateHotkeys", "UpdateHotkeys")
    end
    -- Modern clients update hotkeys through each button's UpdateHotkeys method
    -- (hooked per button in StyleButton) and re-show the HotKey from the range check.
    if _G.ActionButton_UpdateRangeIndicator then
        self:SecureHook("ActionButton_UpdateRangeIndicator", "OnUpdateRangeIndicator")
    end

    self:StyleAllBars()
    self:UpdateMouseoverState()

    if _G.ActionButton_ShowOverlayGlow then
        self:SecureHook("ActionButton_ShowOverlayGlow", "OnShowOverlayGlow")
    end
    if _G.ActionButton_UpdateOverlayGlow then
        self:SecureHook("ActionButton_UpdateOverlayGlow", "OnUpdateOverlayGlow")
    end
    local alertManager = _G.ActionButtonSpellAlertManager
    if alertManager and alertManager.ShowAlert and alertManager.HideAlert and not self._ktAlertHooked then
        self._ktAlertHooked = true
        hooksecurefunc(alertManager, "ShowAlert", function(_, button) Mod:OnSpellAlertShown(button) end)
        hooksecurefunc(alertManager, "HideAlert", function(_, button) Mod:OnSpellAlertHidden(button) end)
    end
    if self.InitGlows then self:InitGlows() end -- ActionBars_Glows.lua
end

function Mod:OnPlayerEnteringWorld()
    C_Timer.After(1, function()
        self:StyleAllBars()
        self:UpdateMouseoverState()
        end)
end

-- ============================================================================
-- COOLDOWN BATCHING (Optimización de Rendimiento)
-- ============================================================================
local _cdPending = {}
local _cdPendingCount = 0
local _cdTimerScheduled = false
local function ConfigureCooldownSwipe(cooldown, shape, maskTex)
    if not cooldown then
        return
    end

    if cooldown.SetSwipeColor then
        pcall(cooldown.SetSwipeColor, cooldown, 0, 0, 0, 0.82)
    end
    if cooldown.SetDrawEdge then
        pcall(cooldown.SetDrawEdge, cooldown, false)
    end
    if cooldown.SetDrawBling then
        pcall(cooldown.SetDrawBling, cooldown, false)
    end
    if cooldown.SetDrawSwipe then
        pcall(cooldown.SetDrawSwipe, cooldown, true)
    end
    if cooldown.SetUseCircularEdge then
        pcall(cooldown.SetUseCircularEdge, cooldown, shape == "CIRCLE")
    end

    local swipeTexture = maskTex or "Interface\\Buttons\\WHITE8x8"
    if cooldown.SetSwipeTexture then
        pcall(cooldown.SetSwipeTexture, cooldown, swipeTexture)
        cooldown.KT_KUISwipeTexture = swipeTexture
    end
end


local function _FlushCDPatch()
    _cdTimerScheduled = false

    for cdFrame, btn in pairs(_cdPending) do
        if cdFrame and not cdFrame:IsForbidden() then
            local shape = GetShapeForButton(btn:GetName())

            if shape ~= "NONE" and btn.KT_ShapeMask then
                if cdFrame.RemoveMaskTexture then pcall(cdFrame.RemoveMaskTexture, cdFrame, btn.KT_ShapeMask) end
                if cdFrame.AddMaskTexture then pcall(cdFrame.AddMaskTexture, cdFrame, btn.KT_ShapeMask) end

                if cdFrame.SetDrawSwipe then pcall(cdFrame.SetDrawSwipe, cdFrame, true) end
                if cdFrame.SetUseCircularEdge then pcall(cdFrame.SetUseCircularEdge, cdFrame, shape == "CIRCLE") end
                if cdFrame.SetSwipeTexture and SHAPE_MASKS[shape] and cdFrame.KT_KUISwipeTexture ~= SHAPE_MASKS[shape] then
                    pcall(cdFrame.SetSwipeTexture, cdFrame, SHAPE_MASKS[shape])
                    cdFrame.KT_KUISwipeTexture = SHAPE_MASKS[shape]
                end
            else
                if btn.KT_ShapeMask and cdFrame.RemoveMaskTexture then
                    pcall(cdFrame.RemoveMaskTexture, cdFrame, btn.KT_ShapeMask)
                end
                if cdFrame.SetDrawSwipe then pcall(cdFrame.SetDrawSwipe, cdFrame, false) end
                if cdFrame.SetUseCircularEdge then pcall(cdFrame.SetUseCircularEdge, cdFrame, false) end
                if cdFrame.SetSwipeTexture then pcall(cdFrame.SetSwipeTexture, cdFrame, "") end
                cdFrame.KT_KUISwipeTexture = nil
            end
            ConfigureCooldownSwipe(cdFrame, shape, shape ~= "NONE" and SHAPE_MASKS[shape] or nil)
        end
    end
    wipe(_cdPending)
    _cdPendingCount = 0
end

local function HookButtonCooldownEdge(btn)
    if not btn or btn.KT_CDHooked then return end
    -- Midnight can pass secret start/duration/modRate values to SetCooldown.
    -- Never hook that method or mutate the associated native widget on a
    -- Blizzard secure action button; the surrounding KUI skin remains safe.
    if not CanMutateActionButtonCooldown(btn) then
        return
    end

    local name = btn:GetName()
    local cooldown = btn.cooldown or _G[name .. "Cooldown"]
    local chargeCooldown = btn.chargeCooldown or _G[name .. "ChargeCooldown"]
    if not cooldown and not chargeCooldown then
        return
    end

    btn.KT_CDHooked = true
    btn.KT_CooldownFrame = cooldown
    btn.KT_ChargeCooldownFrame = chargeCooldown

    local function OnSetCooldown(cdFrame)
        if not cdFrame then
            return
        end
        if not _cdPending[cdFrame] then
            _cdPendingCount = _cdPendingCount + 1
        end
        cdFrame.KT_KUISwipeTexture = nil
        _cdPending[cdFrame] = btn
        if not _cdTimerScheduled then
            _cdTimerScheduled = true
            C_Timer.After(0, _FlushCDPatch)
        end
    end

    if cooldown and cooldown.SetCooldown then
        hooksecurefunc(cooldown, "SetCooldown", OnSetCooldown)
    end
    if chargeCooldown and chargeCooldown.SetCooldown then
        hooksecurefunc(chargeCooldown, "SetCooldown", OnSetCooldown)
    end
end
-- ============================================================================
-- UTILIDADES (Protegido contra Taint)
-- ============================================================================

local function StripBlizzardArt(btn)
    local name = btn:GetName()
    local icon = _G[name .. "Icon"] or btn.icon
    local border = _G[name .. "Border"] or btn.Border
    local floatBg = _G[name .. "FloatingBG"]

    local slotBg = _G[name .. "SlotBackground"] or btn.SlotBackground
    local slotArt = btn.SlotArt

    -- Hook Diferido para NormalTexture, Border y Backgrounds nativos.
    -- On secret-value clients the automatic border-strip helpers run while
    -- Blizzard repaints the button (Show/UpdateButtonArt), which taints the
    -- widget and re-triggers ADDON_ACTION_BLOCKED on SetShown plus the
    -- SetCooldown secret-value rejection. Keep only the initial static pass;
    -- never re-run mutations from Blizzard's own update callbacks.
    if not btn.KT_HookedNormal then
        local hideBorderFn = function()
            if btn and not btn:IsForbidden() then
                local nt = btn:GetNormalTexture()
                if nt then nt:SetAlpha(0) end
                if border then
                    border:SetTexture(nil)
                    border:Hide()
                    border:SetAlpha(0)
                end
                if slotBg then
                    slotBg:Hide()
                    slotBg:SetAlpha(0)
                    slotBg:SetTexture(nil)
                end
                if slotArt then
                    slotArt:Hide()
                    slotArt:SetAlpha(0)
                end
            end
        end
        if CanMutateActionButtonCooldown(btn) then
            btn:HookScript("OnShow", function() C_Timer.After(0, hideBorderFn) end)
            if btn.UpdateButtonArt then
                hooksecurefunc(btn, "UpdateButtonArt", hideBorderFn)
            end
        end
        C_Timer.After(0, hideBorderFn)
        btn.KT_HookedNormal = true
    end

    if floatBg then floatBg:Hide() end

    -- Desvincular máscara nativa circular de Blizzard antes de destruirla
    if btn.IconMask then
        if icon and icon.RemoveMaskTexture then
            pcall(icon.RemoveMaskTexture, icon, btn.IconMask)
        end
        btn.IconMask:Hide()
        btn.IconMask:SetTexture(nil)
    end
end

local function ResetButtonStyle(btn)
    if btn.KT_KUI_Backdrop then btn.KT_KUI_Backdrop:Hide() end
    if btn.KT_BG then btn.KT_BG:Hide() end
    if btn.KT_BorderLines then
        for i = 1, 4 do btn.KT_BorderLines[i]:Hide() end
    end
    if btn.KT_SMP_Normal then btn.KT_SMP_Normal:Hide() end
    if btn.KT_SMP_Gloss then btn.KT_SMP_Gloss:Hide() end
    if btn.KT_SMP_Disabled then btn.KT_SMP_Disabled:Hide() end
    if btn.KT_ShapeBorder then btn.KT_ShapeBorder:Hide() end

end

-- Classic theme only decorates the ends of the action bar (the
-- gargoyle/gryphon end-caps below), never the individual buttons:
-- per-button texture swaps (the "normal"/border art) rendered as a
-- diamond-shaped overlay obscuring many icons across the bar. Button
-- styling for Classic is intentionally a no-op now;
-- ApplyClassicActionBarCaps (below) is the only Classic-specific action
-- bar art.

local CLASSIC_ACTIONBAR_CAP = "Interface\\MainMenuBar\\UI-MainMenuBar-EndCap-Dwarf"

local function SetClassicCapTexture(texture, mirrored)
    if not texture then return end
    if texture.SetAtlas then texture:SetAtlas(nil) end
    texture:SetTexture(CLASSIC_ACTIONBAR_CAP)
    if mirrored then
        texture:SetTexCoord(1, 0, 0, 1)
    else
        texture:SetTexCoord(0, 1, 0, 1)
    end
end

-- KUI's own end cap art (Forever and Retail kits): one texture per side, kept
-- on the native cap frame so Blizzard's visibility rules still apply (Hide Bar
-- Art, and on the Forever client each cap's own Edit Mode "Hidden" setting),
-- but always anchored to the main bar. The Forever client makes each native cap
-- a separate Edit Mode system and anchors the right one after BagsBar, so the
-- native right cap follows the bags wherever they are moved or hidden and the
-- bar ends up with art on one side only. The native texture is only faded out.
local CAP_ART_KEYS = { left = "KT_CapArt_left", right = "KT_CapArt_right" }

local function GetNativeCap(caps, side)
    return side == "left" and caps.LeftEndCap or caps.RightEndCap
end

-- Native end caps differ between builds (frame with a .Texture child, or the
-- texture itself); only ever use methods the object actually has.
local function SetNativeCapAlpha(capFrame, alpha)
    if type(capFrame) ~= "table" then return end
    local isFrame = type(capFrame.CreateTexture) == "function"
    if isFrame then
        local native = capFrame.Texture
        if type(native) == "table" and type(native.SetAlpha) == "function" then
            native:SetAlpha(alpha)
        end
        -- The frame itself carries our art: keep it opaque.
        if type(capFrame.SetAlpha) == "function" then capFrame:SetAlpha(1) end
    elseif type(capFrame.SetAlpha) == "function" then
        capFrame:SetAlpha(alpha)
    end
end

local function HideKUICapArt(caps)
    for _, key in pairs(CAP_ART_KEYS) do
        if caps[key] then caps[key]:Hide() end
    end
end

local function AcquireCapArt(caps, frame, side)
    local key = CAP_ART_KEYS[side]
    local art = caps[key]
    if art then return art end
    local capFrame = GetNativeCap(caps, side)
    local host = (type(capFrame) == "table" and type(capFrame.CreateTexture) == "function" and capFrame)
        or (type(caps.CreateTexture) == "function" and caps)
        or frame
    art = host:CreateTexture(nil, "OVERLAY", nil, 6)
    caps[key] = art
    return art
end

local function RestoreNativeActionBarChrome(frame)
    if not frame then return end

    local caps = frame.EndCaps
    if caps and caps.KT_ClassicOriginalShown then
        caps:Show()
    end
    -- Undo the KUI cap art so another kit starts from the native caps.
    if caps then
        HideKUICapArt(caps)
        SetNativeCapAlpha(caps.LeftEndCap, 1)
        SetNativeCapAlpha(caps.RightEndCap, 1)
    end

    local border = frame.BorderArt
    if border and border.KT_ClassicOriginalShown then
        border:Show()
    end
end

local function HideNativeActionBarChrome(frame)
    if not frame then return end

    local caps = frame.EndCaps
    if caps then
        if caps.KT_ClassicOriginalShown == nil then
            caps.KT_ClassicOriginalShown = caps:IsShown()
        end
        caps:Hide()
    end

    local border = frame.BorderArt
    if border then
        if border.KT_ClassicOriginalShown == nil then
            border.KT_ClassicOriginalShown = border:IsShown()
        end
        border:Hide()
    end
end

-- Size and anchors of each kit's caps, from each client's own layout:
-- Forever (Blizzard_EditMode preset + MainMenuBarEndCaps): a 154x95 cap whose
-- inner edge sits 30px inside the bar, 5px above its centre. Retail
-- (MainMenuBarEndCaps.xml): 104.5x98, bottom corners 9/8px inside, 22px below.
local CAP_LAYOUTS = {
    forever = {
        width = 154, height = 95,
        left = { "RIGHT", "LEFT", 30, 5 },
        right = { "LEFT", "RIGHT", -30, 5 },
    },
    retail = {
        width = 104.5, height = 98,
        left = { "BOTTOMRIGHT", "BOTTOMLEFT", 9, -22 },
        right = { "BOTTOMLEFT", "BOTTOMRIGHT", -8, -22 },
    },
}

-- Draws the kit's art for one side. Forever: the client's own "-c60" atlas when
-- it has it, the bundled sheet elsewhere. Retail: the real Retail sheet when this
-- client remaps the plain atlas name (Forever), the atlas itself otherwise.
-- Returns false when no art is available.
local function SeatCapArt(art, kit, kind, side)
    local getInfo = C_Texture and C_Texture.GetAtlasInfo
    if kit == "forever" then
        local atlas = "ui-hud-actionbar-" .. kind .. "-" .. side .. "-c60"
        if getInfo and getInfo(atlas) then
            art:SetTexCoord(0, 1, 0, 1)
            art:SetAtlas(atlas, false)
            return true
        end
        local px = KT.GetForeverCapPixels and KT.GetForeverCapPixels(kind, side)
        if px and px.file then
            art:SetTexture(px.file)
            art:SetTexCoord(px.leftTexCoord, px.rightTexCoord, px.topTexCoord, px.bottomTexCoord)
            return true
        end
        return false
    end
    local atlas = "ui-hud-actionbar-" .. kind .. "-" .. side
    local px = KT.GetRetailAtlasPixels and KT.GetRetailAtlasPixels(atlas)
    if px and px.file then
        art:SetTexture(px.file)
        art:SetTexCoord(px.leftTexCoord, px.rightTexCoord, px.topTexCoord, px.bottomTexCoord)
        return true
    end
    if getInfo and getInfo(atlas) then
        art:SetTexCoord(0, 1, 0, 1)
        art:SetAtlas(atlas, false)
        return true
    end
    return false
end

-- Forever client: the micro menu and the bags sit to the right of the main bar,
-- inside the strip the bar art is meant to wrap. Returns the screen x of the
-- right edge of that contiguous chain, or nil when nothing sits beside the bar.
-- A frame only counts when it shares the bar's row: a menu parked above or
-- below the bar must never pull the right cap off the bar.
local CAP_STRIP_FRAMES = {
    "MicroMenuContainer", "MicroMenu", "BagsBar", "MicroButtonAndBagsBar",
    "MainMenuBarBackpackButton", "CharacterBag0Slot", "CharacterBag1Slot",
    "CharacterBag2Slot", "CharacterBag3Slot", "CharacterReagentBag0Slot",
}
local function GetStripRightEdge(frame)
    if not (frame.GetRight and frame:GetRight() and frame:GetTop()) then return nil end
    local scale = frame:GetEffectiveScale() or 1
    local barTop, barBottom = frame:GetTop() * scale, frame:GetBottom() * scale
    local barMiddle = (barTop + barBottom) / 2
    local currentRight = frame:GetRight() * scale
    local reached
    local visited = { [frame] = true }
    for _ = 1, #CAP_STRIP_FRAMES do
        local found
        for _, name in ipairs(CAP_STRIP_FRAMES) do
            local f = _G[name]
            if f and not visited[f] and f.IsShown and f:IsShown() and f.GetLeft and f:GetLeft()
                and f:GetRight() and f:GetTop() and f:GetBottom() then
                local fs = f:GetEffectiveScale() or 1
                local left, right = f:GetLeft() * fs, f:GetRight() * fs
                local top, bottom = f:GetTop() * fs, f:GetBottom() * fs
                local sameRow = bottom <= barMiddle and top >= barMiddle
                if sameRow and right > currentRight + 1 and left - currentRight < 140 and left >= currentRight - 400 then
                    if not found or right > found.right then found = { frame = f, right = right } end
                end
            end
        end
        if not found then break end
        visited[found.frame] = true
        currentRight, reached = found.right, found.right
    end
    return reached
end

local function ApplyKitActionBarCaps(frame, kit)
    local caps = frame and frame.EndCaps
    local layout = CAP_LAYOUTS[kit]
    if not (caps and layout) then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local kind = faction == "Horde" and "wyvern" or "gryphon"
    -- Option "End Cap Width": "group" (default) wraps bar 1, menu and bags;
    -- "bar1" keeps the cap on the main bar only. The strip must be directly beside
    -- the bar and on its row; a menu parked elsewhere is ignored.
    local abdb = KT.db and KT.db.profile and KT.db.profile.actionbars
    local spanGroup = not (abdb and abdb.capSpan == "bar1")
    local stripRight = spanGroup and GetStripRightEdge(frame) or nil
    -- Forever kit: /ktcaps <x> <y> <scale> nudges the caps from Forever's layout.
    local tune = kit == "forever" and abdb and abdb.foreverCapTune or {}
    local offsetX, offsetY, sizeScale = tune.x or 0, tune.y or 0, tune.scale or 1
    for _, side in ipairs({ "left", "right" }) do
        local capFrame = GetNativeCap(caps, side)
        local art = AcquireCapArt(caps, frame, side)
        if SeatCapArt(art, kit, kind, side) then
            local anchor = layout[side]
            local x = anchor[3] + (side == "left" and offsetX or -offsetX)
            if side == "right" and stripRight then
                -- Move the right cap past the strip while staying on the bar's row.
                local host = art:GetParent()
                local artScale = host and host.GetEffectiveScale and host:GetEffectiveScale() or 1
                x = x + (stripRight - frame:GetRight() * frame:GetEffectiveScale()) / artScale
            end
            art:SetSize(layout.width * sizeScale, layout.height * sizeScale)
            art:ClearAllPoints()
            art:SetPoint(anchor[1], frame, anchor[2], x, anchor[4] + offsetY)
            art:SetAlpha(1)
            art:Show()
            SetNativeCapAlpha(capFrame, 0)
        else
            art:Hide()
            SetNativeCapAlpha(capFrame, 1)
        end
    end
    -- Micro menu / bags move after the first layout pass, and Edit Mode can move
    -- the bar: refit when they do.
    if not Mod._capArtWatchers then
        Mod._capArtWatchers = true
        local function refit()
            if Mod._capArtRefit then return end
            Mod._capArtRefit = true
            C_Timer.After(0.25, function()
                Mod._capArtRefit = nil
                if InCombatLockdown() then return end
                local db = KT.db and KT.db.profile and KT.db.profile.actionbars
                local current = db and db.frameArtKit
                if not CAP_LAYOUTS[current] or Mod.IsBarArtHidden(_G.MainActionBar or _G.MainMenuBar) then return end
                if _G.MainActionBar then ApplyKitActionBarCaps(_G.MainActionBar, current) end
                if _G.MainMenuBar and _G.MainMenuBar ~= _G.MainActionBar then ApplyKitActionBarCaps(_G.MainMenuBar, current) end
            end)
        end
        local watched = { frame }
        for _, name in ipairs(CAP_STRIP_FRAMES) do watched[#watched + 1] = _G[name] end
        for _, f in ipairs(watched) do
            if f and f.HookScript then
                f:HookScript("OnSizeChanged", refit)
                f:HookScript("OnShow", refit)
                f:HookScript("OnHide", refit)
            end
        end
        if EventRegistry and EventRegistry.RegisterCallback then
            EventRegistry:RegisterCallback("EditMode.Exit", refit, Mod)
        end
    end
    caps:Show()
end

-- /ktcaps: prints what the end cap code sees (diagnostics for the KUI cap art).
SLASH_KTCAPS1 = "/ktcaps"
SlashCmdList["KTCAPS"] = function(message)
    local db = KT.db and KT.db.profile and KT.db.profile.actionbars
    local frame = _G.MainActionBar or _G.MainMenuBar
    local x, y, s = tostring(message or ""):match("^%s*(-?[%d%.]+)%s+(-?[%d%.]+)%s+([%d%.]+)")
    if db and x then
        db.foreverCapTune = { x = tonumber(x), y = tonumber(y), scale = tonumber(s) }
        if db.frameArtKit == "forever" then ApplyKitActionBarCaps(frame, "forever") end
        KT:Print(string.format("caps: x=%s y=%s scale=%s", x, y, s))
        return
    end
    local caps = frame and frame.EndCaps
    local function rect(f)
        if not (f and f.GetLeft and f:GetLeft()) then return "none" end
        local sc = f.GetEffectiveScale and f:GetEffectiveScale() or 1
        return string.format("%s L%.0f R%.0f T%.0f B%.0f sc%.2f shown=%s", tostring(f.GetName and f:GetName()),
            f:GetLeft() * sc, f:GetRight() * sc, f:GetTop() * sc, f:GetBottom() * sc, sc, tostring(f:IsShown()))
    end
    KT:Print(string.format("caps: kit=%s theme=%s span=%s frame=%s endcaps=%s shown=%s stripRight=%s",
        tostring(db and db.frameArtKit),
        tostring(KT.VisualThemes and KT.VisualThemes.GetRenderedTheme and KT.VisualThemes:GetRenderedTheme()),
        tostring(db and db.capSpan or "group"), rect(frame), tostring(caps ~= nil),
        tostring(caps and caps:IsShown()), tostring(frame and GetStripRightEdge(frame))))
    for _, side in ipairs({ "left", "right" }) do
        local capFrame = caps and GetNativeCap(caps, side)
        local art = caps and caps[CAP_ART_KEYS[side]]
        KT:Print(string.format("cap %s: native=[%s] visible=%s art=[%s] artShown=%s",
            side, rect(type(capFrame) == "table" and capFrame.GetLeft and capFrame or nil),
            tostring(type(capFrame) == "table" and capFrame.IsVisible and capFrame:IsVisible()),
            rect(art), tostring(art and art:IsVisible())))
    end
    for _, name in ipairs(CAP_STRIP_FRAMES) do
        KT:Print("capspan " .. name .. ": " .. rect(_G[name]))
    end
end

local _kuiPagingFrame
local function GetKUIActionBarPage()
    local page = GetActionBarPage and GetActionBarPage()
    return type(page) == "number" and page or 1
end

local function SetKUIPageButtonArt(button, direction)
    if not button then return end
    local atlas = direction == "up"
        and "UI-HUD-ActionBar-PageUpArrow"
        or "UI-HUD-ActionBar-PageDownArrow"
    if button.SetNormalAtlas then
        button:SetNormalAtlas(atlas .. "-Up")
        button:SetPushedAtlas(atlas .. "-Down")
        button:SetDisabledAtlas(atlas .. "-Disabled")
        button:SetHighlightAtlas(atlas .. "-Mouseover")
    else
        local normal = button:GetNormalTexture()
        if normal then
            normal:SetTexture(direction == "up"
                and "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up"
                or "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
            normal:SetAllPoints(button)
        end
    end
end

local function CreateKUIPageMacros()
    local nextParts, prevParts = {}, {}
    for page = 1, 6 do
        local nextPage = page == 6 and 1 or page + 1
        local prevPage = page == 1 and 6 or page - 1
        nextParts[#nextParts + 1] = string.format("[bar:%d] %d", page, nextPage)
        prevParts[#prevParts + 1] = string.format("[bar:%d] %d", page, prevPage)
    end
    return "/changeactionbar " .. table.concat(nextParts, "; "), "/changeactionbar " .. table.concat(prevParts, "; ")
end

local function EnsureKUIActionBarPaging(owner, microMenu, leftCapAnchor)
    if not owner or InCombatLockdown() then return end
    -- Retail already ships its own page selector on the main bar: never add a second one.
    local native = owner.ActionBarPageNumber
        or (_G.MainActionBar and _G.MainActionBar.ActionBarPageNumber)
        or (_G.MainMenuBar and _G.MainMenuBar.ActionBarPageNumber)
    if native then
        if _kuiPagingFrame then _kuiPagingFrame:Hide() end
        return
    end
    if not _kuiPagingFrame then
        local frame = CreateFrame("Frame", "KUIActionBarPaging", owner)
        frame:SetSize(22, 58)
        frame:SetFrameStrata(owner:GetFrameStrata())
        frame:SetFrameLevel((owner:GetFrameLevel() or 1) + 25)

        local pageText = frame:CreateFontString(nil, "OVERLAY")
        pageText:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
        pageText:SetTextColor(1, 0.82, 0.20, 1)
        pageText:SetPoint("CENTER")
        frame.pageText = pageText

        local up = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
        up:SetSize(18, 18)
        up:RegisterForClicks("AnyUp", "AnyDown")
        SetKUIPageButtonArt(up, "up")
        frame.up = up

        local down = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
        down:SetSize(18, 18)
        down:RegisterForClicks("AnyUp", "AnyDown")
        SetKUIPageButtonArt(down, "down")
        frame.down = down

        local nextMacro, prevMacro = CreateKUIPageMacros()
        up:SetAttribute("type", "macro")
        up:SetAttribute("macrotext", nextMacro)
        down:SetAttribute("type", "macro")
        down:SetAttribute("macrotext", prevMacro)

        frame:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
        frame:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
        frame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        frame:SetScript("OnEvent", function(self)
            self.pageText:SetText(tostring(GetKUIActionBarPage()))
        end)
        _kuiPagingFrame = frame
    end

    if _kuiPagingFrame:GetParent() ~= owner then
        _kuiPagingFrame:SetParent(owner)
    end
    _kuiPagingFrame:SetFrameStrata(owner:GetFrameStrata())
    -- The gargoyle end-cap (which occupies roughly the same screen region)
    -- uses owner:GetEndCapsFrameLevel() as ITS baseline, not plain
    -- GetFrameLevel() -- Blizzard's own end-caps level is much higher
    -- (101 measured) than the base action bar level, so this widget's old
    -- "+25 over GetFrameLevel()" (75) always landed underneath it,
    -- invisible despite being correctly shown/positioned. Match the same
    -- baseline the gargoyle uses, with enough margin to guarantee staying
    -- above it regardless of exactly how high that baseline is.
    local pagingBaseLevel = (owner.GetEndCapsFrameLevel and owner:GetEndCapsFrameLevel())
        or owner:GetFrameLevel() or 1
    _kuiPagingFrame:SetFrameLevel(pagingBaseLevel + 5)
    -- The page selector belongs next to Action Bar 1's FIRST slot, not its
    -- last. Anchoring to a custom texture we created (host.left, nested
    -- under the real, protected MainActionBar) threw "Cannot anchor
    -- protected frames to regions" -- owner/microMenu (pre-existing
    -- Blizzard frames) were safe anchor targets, so the caller now passes
    -- ActionButton1 itself here (also a pre-existing Blizzard frame, not
    -- one we created) instead of that texture.
    _kuiPagingFrame:ClearAllPoints()
    if leftCapAnchor and leftCapAnchor.GetWidth and leftCapAnchor:GetWidth() > 1 then
        _kuiPagingFrame:SetPoint("RIGHT", leftCapAnchor, "LEFT", -4, 0)
    elseif microMenu and microMenu.GetWidth and microMenu:GetWidth() > 1 then
        _kuiPagingFrame:SetPoint("RIGHT", microMenu, "LEFT", -4, 0)
    else
        _kuiPagingFrame:SetPoint("LEFT", owner, "RIGHT", 4, 0)
    end
    _kuiPagingFrame.up:ClearAllPoints()
    _kuiPagingFrame.down:ClearAllPoints()
    _kuiPagingFrame.up:SetPoint("TOP", _kuiPagingFrame, "TOP", 0, 0)
    _kuiPagingFrame.down:SetPoint("BOTTOM", _kuiPagingFrame, "BOTTOM", 0, 0)
    _kuiPagingFrame.pageText:SetText(tostring(GetKUIActionBarPage()))
    _kuiPagingFrame:Show()
end

-- Blizzard's Edit Mode "Hide Bar Art" option for the main action bar. Every art kit
-- (default / retail / classic) must respect it. {unverified in game: setting name on Forever}
function Mod.IsBarArtHidden(frame)
    if not frame then return false end
    local enumSetting = _G.Enum and _G.Enum.EditModeActionBarSetting
    local key = enumSetting and enumSetting.HideBarArt
    if key and type(frame.GetSettingValueBool) == "function" then
        local ok, v = pcall(frame.GetSettingValueBool, frame, key)
        if ok and v ~= nil then return v == true end
    end
    return frame.KT_HideBarArt == true
end

local function ApplyClassicActionBarCaps(db)
    local mainActionBar = _G.MainActionBar
    local mainMenuBar = _G.MainMenuBar
    local frameArtKit = db and db.frameArtKit or "default"
    local classic = frameArtKit == "classic"
    local retail = frameArtKit == "retail"
    local foreverKit = frameArtKit == "forever"

    -- Edit Mode "Hide Bar Art": no kit may draw its caps/border (re-applied when it changes).
    if mainActionBar and not Mod._hideArtHooked and mainActionBar.UpdateSystemSettingHideBarArt then
        Mod._hideArtHooked = true
        hooksecurefunc(mainActionBar, "UpdateSystemSettingHideBarArt", function()
            if C_Timer and C_Timer.After then C_Timer.After(0, function() Mod:StyleAllBars() end) end
        end)
    end
    if Mod.IsBarArtHidden(mainActionBar or mainMenuBar) then
        HideNativeActionBarChrome(mainActionBar)
        if mainMenuBar ~= mainActionBar then HideNativeActionBarChrome(mainMenuBar) end
        if Mod._classicActionBarCaps then Mod._classicActionBarCaps:Hide() end
        EnsureKUIActionBarPaging(mainActionBar or mainMenuBar, _G.MicroMenuContainer)
        return
    end

    if classic then
        HideNativeActionBarChrome(mainActionBar)
        if mainMenuBar ~= mainActionBar then
            HideNativeActionBarChrome(mainMenuBar)
        end
    else
        RestoreNativeActionBarChrome(mainActionBar)
        if mainMenuBar ~= mainActionBar then
            RestoreNativeActionBarChrome(mainMenuBar)
        end
        if Mod._classicActionBarCaps then
            Mod._classicActionBarCaps:Hide()
        end
        if retail or foreverKit then
            ApplyKitActionBarCaps(mainActionBar, frameArtKit)
            if mainMenuBar ~= mainActionBar then
                ApplyKitActionBarCaps(mainMenuBar, frameArtKit)
            end
        end
        EnsureKUIActionBarPaging(mainActionBar or mainMenuBar, _G.MicroMenuContainer)
        return
    end

    local owner = mainActionBar or mainMenuBar
    local first = _G.ActionButton1
    local last = _G.ActionButton12
    if not owner or not first or not last then return end

    local buttonWidth = first:GetWidth()
    if not buttonWidth or buttonWidth <= 0 then buttonWidth = 36 end
    local scale = math.min(buttonWidth / 36, 1)

    local host = Mod._classicActionBarCaps
    if not host then
        host = CreateFrame("Frame", nil, owner)
        host:SetIgnoreParentAlpha(false)
        host.left = host:CreateTexture(nil, "OVERLAY", nil, 5)
        host.right = host:CreateTexture(nil, "OVERLAY", nil, 5)
        Mod._classicActionBarCaps = host
    end

    local microMenu = _G.MicroMenuContainer
    if not (microMenu and microMenu.GetWidth and microMenu:GetWidth() > 1) then
        microMenu = nil
    end
    -- With bags positioned to the right of the micro menu (a common
    -- default layout), stopping the cap at the micro menu left the bags
    -- outside the decorative frame entirely, looking disconnected from the
    -- bar. Reach the bags first when they exist, falling back to the micro
    -- menu, then the last button.
    local bags = _G.MainMenuBarBackpackButton
    if not (bags and bags.GetWidth and bags:GetWidth() > 1) then
        bags = nil
    end

    host:ClearAllPoints()
    host:SetPoint("TOPLEFT", first, "TOPLEFT", 0, 0)
    if bags then
        -- Classic's right end cap belongs after the bags (and, by
        -- extension, the micro menu) as well as after ActionButton12;
        -- otherwise either is left outside the decorative MainMenuBar frame.
        host:SetPoint("BOTTOMRIGHT", bags, "BOTTOMRIGHT", 0, 0)
    elseif microMenu then
        host:SetPoint("BOTTOMRIGHT", microMenu, "BOTTOMRIGHT", 0, 0)
    else
        host:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", 0, 0)
    end
    host:SetFrameStrata(owner:GetFrameStrata())
    local baseLevel = owner.GetEndCapsFrameLevel and owner:GetEndCapsFrameLevel()
        or owner:GetFrameLevel()
    host:SetFrameLevel((baseLevel or 0) + 1)

    local left = host.left
    local right = host.right
    left:ClearAllPoints()
    right:ClearAllPoints()
    left:SetSize(128 * scale, 128 * scale)
    right:SetSize(128 * scale, 128 * scale)

    -- Compact caps outside the two ends of the button grid, with the
    -- right cap mirrored.
    left:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", 28 * scale, -3 * scale)
    right:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", -29 * scale, -3 * scale)
    SetClassicCapTexture(left, false)
    SetClassicCapTexture(right, true)
    host:Show()
    -- Deferred to the next tick: the previous live crash ("Cannot anchor
    -- protected frames to regions") happened calling this synchronously
    -- from within the same EnableAddon chain that also hides Blizzard's
    -- own protected EndCaps/BorderArt just above (HideNativeActionBarChrome)
    -- -- genuinely unclear whether that specific anchor target or shared
    -- taint from that surrounding call chain caused it, so escaping the
    -- current call stack entirely is the safer bet regardless of which.
    C_Timer.After(0, function()
        EnsureKUIActionBarPaging(owner, microMenu, first)
    end)
end

function Mod:ApplyProtectedSafeVisualStyle(btn)
    local db = KT.db.profile.actionbars
    local name = btn and btn.GetName and btn:GetName()
    if not (btn and db and name) then return end
    if db.buttonStyle == "BLIZZARD" then
        if btn.KT_BG then btn.KT_BG:Hide() end
        if btn.KT_ShapeBorder then btn.KT_ShapeBorder:Hide() end
        if btn.KT_BorderLines then
            for i = 1, 4 do btn.KT_BorderLines[i]:Hide() end
        end
        return
    end

    local shape = GetShapeForButton(name)
    local bgColor = db.buttonBackdropColor or { r = 0, g = 0, b = 0, a = 1 }
    local inset = (db.buttonStyle == "SIMPLICITY") and 3 or math.max(0, db.buttonSpacing or 0)
    local borderOffset = (db.buttonStyle == "SIMPLICITY") and 3 or 2

    if not btn.KT_BG then
        btn.KT_BG = btn:CreateTexture(nil, "BACKGROUND", nil, -5)
    end
    if db.buttonStyle == "SIMPLICITY" then
        btn.KT_BG:SetTexture(SMP .. "Backdrop")
        btn.KT_BG:SetVertexColor(0, 0, 0, 1)
    else
        btn.KT_BG:SetTexture("Interface\\Buttons\\WHITE8x8")
        btn.KT_BG:SetVertexColor(bgColor.r, bgColor.g, bgColor.b, bgColor.a)
    end
    btn.KT_BG:ClearAllPoints()
    btn.KT_BG:SetPoint("TOPLEFT", btn, "TOPLEFT", -inset, inset)
    btn.KT_BG:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", inset, -inset)
    btn.KT_BG:Show()

    if not btn.KT_BorderLines then
        btn.KT_BorderLines = {}
        for i = 1, 4 do
            btn.KT_BorderLines[i] = btn:CreateTexture(nil, "OVERLAY", nil, 1)
            btn.KT_BorderLines[i]:SetColorTexture(0, 0, 0, 1)
        end
    end

    if shape == "NONE" then
        local bl = btn.KT_BorderLines
        bl[1]:ClearAllPoints(); bl[1]:SetPoint("TOPLEFT", btn.KT_BG, "TOPLEFT", 0, 0); bl[1]:SetPoint("TOPRIGHT", btn.KT_BG, "TOPRIGHT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetHeight(bl[1], 1) else bl[1]:SetHeight(1) end
        bl[2]:ClearAllPoints(); bl[2]:SetPoint("BOTTOMLEFT", btn.KT_BG, "BOTTOMLEFT", 0, 0); bl[2]:SetPoint("BOTTOMRIGHT", btn.KT_BG, "BOTTOMRIGHT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetHeight(bl[2], 1) else bl[2]:SetHeight(1) end
        bl[3]:ClearAllPoints(); bl[3]:SetPoint("TOPLEFT", btn.KT_BG, "TOPLEFT", 0, 0); bl[3]:SetPoint("BOTTOMLEFT", btn.KT_BG, "BOTTOMLEFT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetWidth(bl[3], 1) else bl[3]:SetWidth(1) end
        bl[4]:ClearAllPoints(); bl[4]:SetPoint("TOPRIGHT", btn.KT_BG, "TOPRIGHT", 0, 0); bl[4]:SetPoint("BOTTOMRIGHT", btn.KT_BG, "BOTTOMRIGHT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetWidth(bl[4], 1) else bl[4]:SetWidth(1) end
        for i = 1, 4 do bl[i]:Show() end
        if btn.KT_ShapeBorder then btn.KT_ShapeBorder:Hide() end
        return
    end

    for i = 1, 4 do
        if btn.KT_BorderLines[i] then
            btn.KT_BorderLines[i]:Hide()
        end
    end

    local borderTex = SHAPE_BORDERS[shape]
    if not borderTex then
        if btn.KT_ShapeBorder then btn.KT_ShapeBorder:Hide() end
        return
    end

    if not btn.KT_ShapeBorder then
        btn.KT_ShapeBorder = btn:CreateTexture(nil, "OVERLAY", nil, 0)
    end
    btn.KT_ShapeBorder:SetTexture(borderTex)
    btn.KT_ShapeBorder:SetVertexColor(0, 0, 0, 1)
    btn.KT_ShapeBorder:ClearAllPoints()
    btn.KT_ShapeBorder:SetPoint("TOPLEFT", btn, "TOPLEFT", -borderOffset, borderOffset)
    btn.KT_ShapeBorder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", borderOffset, -borderOffset)
    btn.KT_ShapeBorder:Show()
end

-- Blizzard secure buttons: the native cooldown is anchored to the icon with a
-- ~3px inset and we must not touch it. Instead, grow the icon by that inset and
-- clip it back to the wanted rect with a square mask, so the swipe fills it.
function Mod:FitIconToNativeCooldown(btn, icon, tlFrame, tlx, tly, brFrame, brx, bry)
    if not icon then return end
    local inset = 0
    if not CanMutateActionButtonCooldown(btn) then
        local name = btn:GetName()
        local cd = btn.cooldown or _G[name .. "Cooldown"]
        if cd and cd.GetPoint then
            local _, rel, _, x = cd:GetPoint(1)
            if rel == icon and type(x) == "number" and not (issecretvalue and issecretvalue(x)) then
                btn.KT_NativeCdInset = btn.KT_NativeCdInset or math.abs(x)
            end
        end
        inset = btn.KT_NativeCdInset or 3
    end
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", tlFrame, "TOPLEFT", tlx - inset, tly + inset)
    icon:SetPoint("BOTTOMRIGHT", brFrame, "BOTTOMRIGHT", brx + inset, bry - inset)
    if inset > 0 and icon.AddMaskTexture then
        if not btn.KT_InsetMask then
            btn.KT_InsetMask = btn:CreateMaskTexture()
            btn.KT_InsetMask:SetTexture("Interface\\Buttons\\WHITE8x8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        end
        btn.KT_InsetMask:ClearAllPoints()
        btn.KT_InsetMask:SetPoint("TOPLEFT", tlFrame, "TOPLEFT", tlx, tly)
        btn.KT_InsetMask:SetPoint("BOTTOMRIGHT", brFrame, "BOTTOMRIGHT", brx, bry)
        if not btn.KT_InsetMaskOn then
            pcall(icon.AddMaskTexture, icon, btn.KT_InsetMask)
            btn.KT_InsetMaskOn = true
        end
    elseif btn.KT_InsetMaskOn and btn.KT_InsetMask and icon.RemoveMaskTexture then
        pcall(icon.RemoveMaskTexture, icon, btn.KT_InsetMask)
        btn.KT_InsetMaskOn = nil
    end
end

-- ============================================================================
-- KUI STYLE
-- ============================================================================

function Mod:ApplyModernKUIStyle(btn)
    local name = btn:GetName()
    local icon = _G[name .. "Icon"]
    local canMutateCooldown = CanMutateActionButtonCooldown(btn)
    local cooldown = canMutateCooldown and (_G[name .. "Cooldown"] or btn.cooldown) or nil
    local chargeCd = canMutateCooldown and (_G[name .. "ChargeCooldown"] or btn.chargeCooldown) or nil
    local db = KT.db.profile.actionbars

    StripBlizzardArt(btn)

    if icon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetDrawLayer("ARTWORK", -1)
    end

    local spacing = db.buttonSpacing or 0
    local padding = db.buttonPadding or 1

    -- Fondo KUI
    if not btn.KT_BG then
        btn.KT_BG = btn:CreateTexture(nil, "BACKGROUND", nil, -5)
        btn.KT_BG:SetTexture("Interface\\Buttons\\WHITE8x8")
    end
    local c = db.buttonBackdropColor
    btn.KT_BG:SetVertexColor(c.r, c.g, c.b, c.a)
    btn.KT_BG:ClearAllPoints()
    btn.KT_BG:SetPoint("TOPLEFT", btn, "TOPLEFT", spacing, -spacing)
    btn.KT_BG:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -spacing, spacing)
    btn.KT_BG:Show()

    -- Bordes cuadrados KUI (Solo se muestran si Shape es "NONE")
    if not btn.KT_BorderLines then
        btn.KT_BorderLines = {}
        for i = 1, 4 do
            btn.KT_BorderLines[i] = btn:CreateTexture(nil, "OVERLAY", nil, 1)
            btn.KT_BorderLines[i]:SetColorTexture(0, 0, 0, 1)
        end
    end
    local bl = btn.KT_BorderLines
    bl[1]:SetPoint("TOPLEFT", btn.KT_BG, "TOPLEFT", 0, 0); bl[1]:SetPoint("TOPRIGHT", btn.KT_BG, "TOPRIGHT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetHeight(bl[1], 1) else bl[1]:SetHeight(1) end
    bl[2]:SetPoint("BOTTOMLEFT", btn.KT_BG, "BOTTOMLEFT", 0, 0); bl[2]:SetPoint("BOTTOMRIGHT", btn.KT_BG, "BOTTOMRIGHT",
        0, 0); if KT and KT.Pixel then KT.Pixel:SetHeight(bl[2], 1) else bl[2]:SetHeight(1) end
    bl[3]:SetPoint("TOPLEFT", btn.KT_BG, "TOPLEFT", 0, 0); bl[3]:SetPoint("BOTTOMLEFT", btn.KT_BG, "BOTTOMLEFT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetWidth(bl[3], 1) else bl[3]:SetWidth(1) end
    bl[4]:SetPoint("TOPRIGHT", btn.KT_BG, "TOPRIGHT", 0, 0); bl[4]:SetPoint("BOTTOMRIGHT", btn.KT_BG, "BOTTOMRIGHT", 0, 0); if KT and KT.Pixel then KT.Pixel:SetWidth(bl[4], 1) else bl[4]:SetWidth(1) end

    for i = 1, 4 do bl[i]:Show() end

    if icon then
        Mod:FitIconToNativeCooldown(btn, icon, btn.KT_BG, padding, -padding, btn.KT_BG, -padding, padding)
    end

    if cooldown and cooldown.ClearAllPoints and cooldown.SetAllPoints then
        cooldown:ClearAllPoints()
        cooldown:SetAllPoints(icon or btn.KT_BG or btn)
    end
    if chargeCd and chargeCd.ClearAllPoints and chargeCd.SetAllPoints then
        chargeCd:ClearAllPoints()
        chargeCd:SetAllPoints(icon or btn.KT_BG or btn)
    end

    local pushed = btn:GetPushedTexture()
    if pushed then
        pushed:SetColorTexture(1, 1, 1, 0.2)
        pushed:SetBlendMode("BLEND")
        pushed:ClearAllPoints()
        pushed:SetAllPoints(icon or btn.KT_BG)
        btn:SetPushedTexture(pushed)
    end

    local checked = btn:GetCheckedTexture()
    if checked then
        checked:SetColorTexture(1, 0.9, 0, 0.2)
        checked:SetBlendMode("BLEND")
        checked:ClearAllPoints()
        checked:SetAllPoints(icon or btn.KT_BG)
        btn:SetCheckedTexture(checked)
    end

    if btn.SpellHighlightTexture then
        btn.SpellHighlightTexture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.SpellHighlightTexture:ClearAllPoints()
        btn.SpellHighlightTexture:SetAllPoints(icon or btn.KT_BG)
    end
end

-- ============================================================================
-- SIMPLICITY STYLE
-- ============================================================================

function Mod:ApplySimplicityStyle(btn)
    local name = btn:GetName()
    local icon = _G[name .. "Icon"]
    local canMutateCooldown = CanMutateActionButtonCooldown(btn)
    local cooldown = canMutateCooldown and (_G[name .. "Cooldown"] or btn.cooldown) or nil
    local chargeCd = canMutateCooldown and (_G[name .. "ChargeCooldown"] or btn.chargeCooldown) or nil

    StripBlizzardArt(btn)

    local offset = 3

    if icon then
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetDrawLayer("BACKGROUND", 1)
        Mod:FitIconToNativeCooldown(btn, icon, btn, 0, 0, btn, 0, 0)
    end

    if cooldown and cooldown.ClearAllPoints and cooldown.SetAllPoints then
        cooldown:ClearAllPoints()
        cooldown:SetAllPoints(icon or btn)
    end
    if chargeCd and chargeCd.ClearAllPoints and chargeCd.SetAllPoints then
        chargeCd:ClearAllPoints()
        chargeCd:SetAllPoints(icon or btn)
    end

    if not btn.KT_BG then
        btn.KT_BG = btn:CreateTexture(nil, "BACKGROUND", nil, -5)
    end
    btn.KT_BG:SetTexture(SMP .. "Backdrop")
    btn.KT_BG:SetVertexColor(0, 0, 0, 1)
    btn.KT_BG:ClearAllPoints()
    btn.KT_BG:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
    btn.KT_BG:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)
    btn.KT_BG:Show()

    if not btn.KT_SMP_Normal then
        local t = btn:CreateTexture(nil, "OVERLAY", nil, 0)
        t:SetVertexColor(0, 0, 0, 1)
        btn.KT_SMP_Normal = t
    end
    btn.KT_SMP_Normal:SetTexture(SMP .. "Normal")
    btn.KT_SMP_Normal:Show()
    btn.KT_SMP_Normal:ClearAllPoints()
    btn.KT_SMP_Normal:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
    btn.KT_SMP_Normal:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)

    if btn.KT_SMP_Gloss then btn.KT_SMP_Gloss:Hide() end

    local pushed = btn:GetPushedTexture()
    if pushed then
        pushed:SetTexture(SMP .. "Overlay")
        pushed:SetVertexColor(1, 1, 1, 0.1)
        pushed:SetBlendMode("ADD")
        pushed:ClearAllPoints()
        pushed:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 1)
        pushed:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, -1)
        btn:SetPushedTexture(pushed)
    end

    local checked = btn:GetCheckedTexture()
    if checked then
        checked:SetTexture(SMP .. "Border")
        checked:SetBlendMode("ADD")
        checked:SetVertexColor(1, 1, 1, 1)
        checked:ClearAllPoints()
        checked:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 1)
        checked:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, -1)
        btn:SetCheckedTexture(checked)
    end

    local highlight = btn:GetHighlightTexture()
    if highlight then
        highlight:SetTexture(SMP .. "Overlay")
        highlight:SetBlendMode("ADD")
        highlight:SetVertexColor(1, 1, 1, 0.1)
        highlight:ClearAllPoints()
        highlight:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
        highlight:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)
        btn:SetHighlightTexture(highlight)
    end

    local flash = _G[name .. "Flash"]
    if flash then
        flash:SetTexture(SMP .. "Overlay")
        flash:SetBlendMode("ADD")
        flash:SetVertexColor(1, 0, 0, 0.2)
        flash:ClearAllPoints()
        flash:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 1)
        flash:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, -1)
    end

    if btn.SpellHighlightTexture then
        btn.SpellHighlightTexture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.SpellHighlightTexture:ClearAllPoints()
        btn.SpellHighlightTexture:SetAllPoints(btn)
    end

    if not btn.KT_SMP_Disabled then
        local t = btn:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetTexture(SMP .. "Normal")
        t:SetVertexColor(0.77, 0.12, 0.23, 1)
        t:SetBlendMode("BLEND")
        btn.KT_SMP_Disabled = t
    end
    btn.KT_SMP_Disabled:ClearAllPoints()
    btn.KT_SMP_Disabled:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
    btn.KT_SMP_Disabled:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)
end

-- ============================================================================
-- SHAPE MASKING (Universal)
-- ============================================================================

-- ============================================================================
-- SHAPED PROC GLOW
-- Blizzard's proc alert is a square sprite. On a shaped button (circle, hexagon,
-- ...) it is replaced by a pulsing additive glow cut from that shape's own mask
-- plus its border, so the glow follows the silhouette instead of the square.
-- ============================================================================
function Mod:UpdateShapeProcGlow(btn)
    if not btn then return end
    local holder = btn.KT_ShapeProcGlow
    local name = btn.GetName and btn:GetName()
    local shape = name and GetShapeForButton(name)
    local maskTex = shape and SHAPE_MASKS[shape]
    local mask = btn.KT_ShapeMask
    -- A proc drawn in another style (ActionBars_Glows.lua) needs no shaped glow.
    local active = btn.KT_ProcAlertActive and maskTex and mask and mask:IsShown()
        and not (self.IsProcGlowReplaced and self:IsProcGlowReplaced(btn))
    local alert = btn.SpellActivationAlert
    if not active then
        if holder then
            holder.pulse:Stop()
            holder:Hide()
        end
        if alert and btn.KT_ProcAlertHidden then
            alert:SetAlpha(1)
            btn.KT_ProcAlertHidden = nil
        end
        return
    end
    if not holder then
        holder = CreateFrame("Frame", nil, btn)
        holder:EnableMouse(false)
        holder.glow = holder:CreateTexture(nil, "OVERLAY", nil, 5)
        holder.glow:SetBlendMode("ADD")
        holder.edge = holder:CreateTexture(nil, "OVERLAY", nil, 7)
        holder.edge:SetBlendMode("ADD")
        holder.pulse = holder:CreateAnimationGroup()
        holder.pulse:SetLooping("BOUNCE")
        local fade = holder.pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.45)
        fade:SetDuration(0.5)
        btn.KT_ShapeProcGlow = holder
    end
    holder:SetFrameLevel(btn:GetFrameLevel() + 10)
    holder:ClearAllPoints()
    holder:SetAllPoints(btn)
    local extend = math.min(btn:GetWidth() or 36, btn:GetHeight() or 36) * 0.10
    holder.glow:ClearAllPoints()
    holder.glow:SetPoint("TOPLEFT", btn, "TOPLEFT", -extend, extend)
    holder.glow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", extend, -extend)
    holder.glow:SetTexture(maskTex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    holder.glow:SetVertexColor(1, 0.788, 0.137, 1)
    holder.glow:SetAlpha(0.5)
    pcall(holder.glow.RemoveMaskTexture, holder.glow, mask)
    pcall(holder.glow.AddMaskTexture, holder.glow, mask)
    holder.edge:ClearAllPoints()
    holder.edge:SetAllPoints(btn)
    local borderTex = SHAPE_BORDERS[shape]
    if borderTex then
        holder.edge:SetTexture(borderTex)
        holder.edge:SetVertexColor(1, 0.788, 0.137, 1)
        holder.edge:SetAlpha(0.6)
        holder.edge:Show()
    else
        holder.edge:Hide()
    end
    holder:Show()
    if not holder.pulse:IsPlaying() then holder.pulse:Play() end
    if alert then
        alert:SetAlpha(0)
        btn.KT_ProcAlertHidden = true
    end
end

function Mod:OnSpellAlertShown(btn)
    if not btn then return end
    btn.KT_ProcAlertActive = true
    self:UpdateShapeProcGlow(btn)
    if self.OnGlowProcChanged then self:OnGlowProcChanged(btn, true) end
end

function Mod:OnSpellAlertHidden(btn)
    if not btn then return end
    btn.KT_ProcAlertActive = nil
    self:UpdateShapeProcGlow(btn)
    if self.OnGlowProcChanged then self:OnGlowProcChanged(btn, false) end
end

function Mod:ApplyShape(btn)
    local db = KT.db.profile.actionbars
    local name = btn:GetName()
    local shape = GetShapeForButton(name)

    local icon = _G[name .. "Icon"]
    local canMutateCooldown = CanMutateActionButtonCooldown(btn)
    local cooldown = canMutateCooldown and (btn.cooldown or _G[name .. "Cooldown"]) or nil
    local chargeCd = canMutateCooldown and (btn.chargeCooldown or _G[name .. "ChargeCooldown"]) or nil
    local flash = _G[name .. "Flash"]
    local pushed = btn:GetPushedTexture()
    local checked = btn:GetCheckedTexture()
    local highlight = btn:GetHighlightTexture()

    -- Native (Blizzard secure) cooldowns: only a texture mask is ever added to them
    -- so their square swipe follows the button shape; no hooks/anchors/fields.
    local nativeCd = (not canMutateCooldown) and (btn.cooldown or _G[name .. "Cooldown"]) or nil
    local nativeChargeCd = (not canMutateCooldown) and (btn.chargeCooldown or _G[name .. "ChargeCooldown"]) or nil

    -- 1. Limpiar máscaras anteriores
    if btn.KT_ShapeMask then
        if nativeCd and nativeCd.RemoveMaskTexture then pcall(nativeCd.RemoveMaskTexture, nativeCd, btn.KT_ShapeMask) end
        if nativeChargeCd and nativeChargeCd.RemoveMaskTexture then pcall(nativeChargeCd.RemoveMaskTexture, nativeChargeCd, btn.KT_ShapeMask) end
        if icon and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, btn.KT_ShapeMask) end
        if cooldown and cooldown.RemoveMaskTexture then pcall(cooldown.RemoveMaskTexture, cooldown, btn.KT_ShapeMask) end
        if chargeCd and chargeCd.RemoveMaskTexture then pcall(chargeCd.RemoveMaskTexture, chargeCd, btn.KT_ShapeMask) end
        if flash and flash.RemoveMaskTexture then pcall(flash.RemoveMaskTexture, flash, btn.KT_ShapeMask) end
        if pushed and pushed.RemoveMaskTexture then pcall(pushed.RemoveMaskTexture, pushed, btn.KT_ShapeMask) end
        if checked and checked.RemoveMaskTexture then pcall(checked.RemoveMaskTexture, checked, btn.KT_ShapeMask) end
        if highlight and highlight.RemoveMaskTexture then pcall(highlight.RemoveMaskTexture, highlight, btn.KT_ShapeMask) end

        if btn.KT_ActionFlash and btn.KT_ActionFlash.texture and btn.KT_ActionFlash.texture.RemoveMaskTexture then
            pcall(btn.KT_ActionFlash.texture.RemoveMaskTexture, btn.KT_ActionFlash.texture, btn.KT_ShapeMask)
        end

        if btn.KT_BG and btn.KT_BG.RemoveMaskTexture then
            pcall(btn.KT_BG.RemoveMaskTexture, btn.KT_BG, btn.KT_ShapeMask)
        end
        btn.KT_ShapeMask:Hide()
        btn.KT_ShapeMaskPath = nil
    end

    -- 2. Restaurar a cuadrado si es NONE o BLIZZARD style
    if shape == "NONE" then
        if db.buttonStyle == "KUI" and btn.KT_BorderLines then
            for i = 1, 4 do btn.KT_BorderLines[i]:Show() end
        elseif db.buttonStyle == "SIMPLICITY" and btn.KT_SMP_Normal then
            btn.KT_SMP_Normal:SetTexture(SMP .. "Normal")
            if checked then checked:SetTexture(SMP .. "Border") end
            if btn.KT_SMP_Disabled then btn.KT_SMP_Disabled:SetTexture(SMP .. "Normal") end
        end
        ConfigureCooldownSwipe(cooldown, "NONE", nil)
        ConfigureCooldownSwipe(chargeCd, "NONE", nil)
        self:UpdateShapeProcGlow(btn)
        return
    end

    -- 3. Aplicar Texturas de Forma
    local maskTex = SHAPE_MASKS[shape]
    local borderTex = SHAPE_BORDERS[shape]
    if not maskTex then return end

    if not btn.KT_ShapeMask then
        btn.KT_ShapeMask = btn:CreateMaskTexture()
    end

    btn.KT_ShapeMask:SetTexture(maskTex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    btn.KT_ShapeMask:ClearAllPoints()
    btn.KT_ShapeMask:SetAllPoints(btn)
    btn.KT_ShapeMask:Show()

    local mask = btn.KT_ShapeMask

    if btn.KT_BorderLines then
        for i = 1, 4 do btn.KT_BorderLines[i]:Hide() end
    end
    if btn.KT_SMP_Normal then btn.KT_SMP_Normal:Hide() end

    -- Borde Custom de la forma
    if not btn.KT_ShapeBorder then
        btn.KT_ShapeBorder = btn:CreateTexture(nil, "OVERLAY", nil, 0)
    end
    btn.KT_ShapeBorder:SetTexture(borderTex)
    btn.KT_ShapeBorder:SetVertexColor(0, 0, 0, 1)
    btn.KT_ShapeBorder:ClearAllPoints()

    local offset = (db.buttonStyle == "SIMPLICITY") and 3 or 3
    btn.KT_ShapeBorder:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
    btn.KT_ShapeBorder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)
    btn.KT_ShapeBorder:Show()

    -- Enmascarado Masivo (Con pcall anti-error)
    if icon and icon.AddMaskTexture then pcall(icon.AddMaskTexture, icon, mask) end
    if btn.KT_BG and btn.KT_BG.AddMaskTexture then pcall(btn.KT_BG.AddMaskTexture, btn.KT_BG, mask) end

    if flash and flash.AddMaskTexture then pcall(flash.AddMaskTexture, flash, mask) end
    if pushed and pushed.AddMaskTexture then pcall(pushed.AddMaskTexture, pushed, mask) end
    if highlight and highlight.AddMaskTexture then pcall(highlight.AddMaskTexture, highlight, mask) end

    if btn.KT_ActionFlash and btn.KT_ActionFlash.texture and btn.KT_ActionFlash.texture.AddMaskTexture then
        pcall(btn.KT_ActionFlash.texture.AddMaskTexture, btn.KT_ActionFlash.texture, mask)
    end

    if db.buttonStyle == "SIMPLICITY" then
        if checked and borderTex then
            checked:SetTexture(borderTex)
            checked:ClearAllPoints()
            checked:SetPoint("TOPLEFT", btn, "TOPLEFT", -offset, offset)
            checked:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", offset, -offset)
        end
        if btn.KT_SMP_Disabled and borderTex then btn.KT_SMP_Disabled:SetTexture(borderTex) end
    else
        if checked and checked.AddMaskTexture then pcall(checked.AddMaskTexture, checked, mask) end
    end

    if cooldown and cooldown.AddMaskTexture then
        pcall(cooldown.AddMaskTexture, cooldown, mask)
        if cooldown.SetDrawSwipe then pcall(cooldown.SetDrawSwipe, cooldown, true) end
        if cooldown.SetUseCircularEdge then pcall(cooldown.SetUseCircularEdge, cooldown, shape == "CIRCLE") end
        if cooldown.SetSwipeTexture and cooldown.KT_KUISwipeTexture ~= maskTex then
            pcall(cooldown.SetSwipeTexture, cooldown, maskTex)
            cooldown.KT_KUISwipeTexture = maskTex
        end
    end
    if chargeCd and chargeCd.AddMaskTexture then
        pcall(chargeCd.AddMaskTexture, chargeCd, mask)
        if chargeCd.SetDrawSwipe then pcall(chargeCd.SetDrawSwipe, chargeCd, true) end
        if chargeCd.SetUseCircularEdge then pcall(chargeCd.SetUseCircularEdge, chargeCd, shape == "CIRCLE") end
        if chargeCd.SetSwipeTexture and chargeCd.KT_KUISwipeTexture ~= maskTex then
            pcall(chargeCd.SetSwipeTexture, chargeCd, maskTex)
            chargeCd.KT_KUISwipeTexture = maskTex
        end
    end

    if nativeCd and nativeCd.AddMaskTexture then pcall(nativeCd.AddMaskTexture, nativeCd, mask) end
    if nativeChargeCd and nativeChargeCd.AddMaskTexture then pcall(nativeChargeCd.AddMaskTexture, nativeChargeCd, mask) end
    -- Cooldown frames ignore texture masks: the swipe itself must use the shape texture.
    if nativeCd then ConfigureCooldownSwipe(nativeCd, shape, maskTex) end
    if nativeChargeCd then ConfigureCooldownSwipe(nativeChargeCd, shape, maskTex) end

    ConfigureCooldownSwipe(cooldown, shape, maskTex)
    ConfigureCooldownSwipe(chargeCd, shape, maskTex)
    self:UpdateShapeProcGlow(btn)
end

local function RefreshCooldownSwipeShape(btn)
    if not btn or not btn.GetName then
        return
    end

    local nativeOnly = not CanMutateActionButtonCooldown(btn)

    local name = btn:GetName()
    local db = KT.db and KT.db.profile and KT.db.profile.actionbars
    if not db or db.buttonStyle == "BLIZZARD" then
        return
    end

    local shape = GetShapeForButton(name)
    local maskTex = SHAPE_MASKS[shape]
    if nativeOnly and shape == "NONE" then
        return
    end
    local frames = {
        btn.cooldown or _G[name .. "Cooldown"],
        btn.chargeCooldown or _G[name .. "ChargeCooldown"],
    }

    for _, cooldown in ipairs(frames) do
        if cooldown then
            if maskTex and cooldown.SetSwipeTexture then
                pcall(cooldown.SetSwipeTexture, cooldown, maskTex)
            end
            ConfigureCooldownSwipe(cooldown, shape, maskTex)
        end
    end
end
function Mod:RefreshCooldownSwipeShapes()
    if self._ktSwipeRefreshPending then
        return
    end
    self._ktSwipeRefreshPending = true
    C_Timer.After(0, function()
        self._ktSwipeRefreshPending = nil
        for _, btn in ipairs(self:GetAllBlizzardButtons()) do
            pcall(RefreshCooldownSwipeShape, btn)
        end
    end)
end

-- ============================================================================
-- CORE
-- ============================================================================

function Mod:StyleAllBars()
    if InCombatLockdown() then return end
    local db = KT.db.profile.actionbars
    if not db then return end
    -- The art kit is the user's choice (Action Bar Art cards); the theme only seeds it.
    -- Only repair a missing/invalid value.
    if db.frameArtKit ~= "default" and db.frameArtKit ~= "retail" and db.frameArtKit ~= "classic" and db.frameArtKit ~= "forever" then
        local activeTheme = KT.VisualThemes and KT.VisualThemes.GetRenderedTheme
            and KT.VisualThemes:GetRenderedTheme()
        db.frameArtKit = activeTheme == "classic" and "classic"
            or (activeTheme == "retail" and "retail" or "default")
    end
    -- One-time: profiles on the Forever theme saved the client's own bar art
    -- ("default", the Retail gryphon on a Retail client). Move them to Forever's kit.
    if not db._ktForeverCapKit then
        local renderedTheme = KT.VisualThemes and KT.VisualThemes.GetRenderedTheme
            and KT.VisualThemes:GetRenderedTheme()
        if renderedTheme == "forever" then
            db._ktForeverCapKit = true
            if db.frameArtKit == "default" then db.frameArtKit = "forever" end
        end
    end
    -- ApplyClassicActionBarCaps already calls EnsureKUIActionBarPaging itself
    -- for every theme -- deferred (C_Timer.After(0,...)) with the correct
    -- ActionButton1-based anchor for Classic, synchronous with the
    -- MicroMenuContainer anchor otherwise. A redundant fallback call used to
    -- sit here too, firing BEFORE Classic's deferred call had run and
    -- creating the widget early with the wrong anchor, which the deferred
    -- call then had to reposition a tick later -- a real race, removed.
    ApplyClassicActionBarCaps(db)
    local buttons = self:GetAllBlizzardButtons()
    for _, btn in ipairs(buttons) do
        self:StyleButton(btn)
    end
end

-- One stance or page change sends several events in the same frame. The first
-- one restyles the bars at once; the others share a single pass a frame later.
function Mod:RestyleBarsForEvent()
    local now = GetTime()
    if self._ktRestyledAt ~= now then
        self._ktRestyledAt = now
        self:StyleAllBars()
        return
    end
    if self._ktRestyleQueued then return end
    self._ktRestyleQueued = true
    C_Timer.After(0, function()
        Mod._ktRestyleQueued = nil
        Mod:StyleAllBars()
    end)
end

-- Paging re-skins the buttons only for the Classic art kit; the default kit keeps
-- its previous behaviour (no restyle on page/form changes).
function Mod:OnActionBarPageChanged()
    local db = KT.db and KT.db.profile and KT.db.profile.actionbars
    if db and db.frameArtKit == "classic" then self:RestyleBarsForEvent() end
end

function Mod:OnActionBarSlotChanged(_, actionSlot)
    local db = KT.db and KT.db.profile and KT.db.profile.actionbars
    if not (db and db.frameArtKit == "classic") then return end
    if InCombatLockdown() then return end

    actionSlot = tonumber(actionSlot)
    if not actionSlot then return end

    -- Slot changes come in bursts of over a hundred: share the button list.
    local now = GetTime()
    if self._ktSlotButtonsAt ~= now or not self._ktSlotButtons then
        self._ktSlotButtonsAt = now
        self._ktSlotButtons = self:GetAllBlizzardButtons()
    end
    for _, btn in ipairs(self._ktSlotButtons) do
        if btn.action == actionSlot then
            self:StyleButton(btn)
        end
    end
end

-- Modern clients refresh hotkeys through each button's own UpdateHotkeys method
-- (the global ActionButton_UpdateHotkeys no longer exists), so hook it per button.
local hotkeyHookedButtons = setmetatable({}, { __mode = "k" })
local function HookButtonHotkeyUpdates(btn)
    if hotkeyHookedButtons[btn] or type(btn.UpdateHotkeys) ~= "function" then return end
    hotkeyHookedButtons[btn] = true
    hooksecurefunc(btn, "UpdateHotkeys", function(button)
        if Mod:IsEnabled() then Mod:UpdateHotkeys(button) end
    end)
end

function Mod:StyleButton(btn)
    if not btn then return end
    local name = btn:GetName()
    if not name then return end
    local db = KT.db.profile.actionbars
    if not db then return end

    HookButtonCooldownEdge(btn)
    HookButtonHotkeyUpdates(btn)
    ResetButtonStyle(btn)

    if db.buttonStyle == "KUI" then
        self:ApplyModernKUIStyle(btn)
    elseif db.buttonStyle == "SIMPLICITY" then
        self:ApplySimplicityStyle(btn)
    end

    if _G.KullThranUI_ActionButtonEnhancements then
        _G.KullThranUI_ActionButtonEnhancements.EnhanceActionButton(btn)
    end

    self:ApplyShape(btn)

    local hkFont = (KT and KT.ResolveFontForLocale and KT:ResolveFontForLocale(db.hotkeyFont, "Fonts\\FRIZQT__.TTF")) or (LSM and db.hotkeyFont and LSM:Fetch("font", db.hotkeyFont)) or "Fonts\\FRIZQT__.TTF"
    local mFont  = (KT and KT.ResolveFontForLocale and KT:ResolveFontForLocale(db.macroFont, "Fonts\\FRIZQT__.TTF")) or (LSM and db.macroFont and LSM:Fetch("font", db.macroFont)) or "Fonts\\FRIZQT__.TTF"

    local hotkey = _G[name .. "HotKey"]
    if hotkey then
        if db.hideHotkeys then
            hotkey:Hide()
        else
            local text = hotkey:GetText()
            if text == RANGE_INDICATOR then
                hotkey:Hide()
            else
                hotkey:Show()
                hotkey:SetFont(hkFont, db.hotkeyFontSize, db.hotkeyFontOutline)
                hotkey:SetTextColor(db.hotkeyFontColor.r, db.hotkeyFontColor.g, db.hotkeyFontColor.b,
                    db.hotkeyFontColor.a)
                hotkey:ClearAllPoints()
                if db.buttonStyle == "SIMPLICITY" then
                    hotkey:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -3, -3)
                else
                    hotkey:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, -2)
                end
            end
        end
    end

    local macro = _G[name .. "Name"]
    if macro then
        if db.hideMacroText then
            macro:Hide()
        else
            macro:Show()
            macro:SetFont(mFont, db.macroFontSize, db.macroFontOutline)
            macro:SetTextColor(db.macroFontColor.r, db.macroFontColor.g, db.macroFontColor.b, db.macroFontColor.a)
            macro:ClearAllPoints()
            macro:SetPoint("BOTTOM", btn, "BOTTOM", 0, 2)
        end
    end

    local cooldown = CanMutateActionButtonCooldown(btn) and _G[name .. "Cooldown"] or nil
    if cooldown then
        local font = (KT and KT.ResolveFontForLocale and KT:ResolveFontForLocale(db.font, "Fonts\\FRIZQT__.TTF")) or (LSM and db.font and LSM:Fetch("font", db.font)) or "Fonts\\FRIZQT__.TTF"
        for i = 1, cooldown:GetNumRegions() do
            local region = select(i, cooldown:GetRegions())
            if region and region:GetObjectType() == "FontString" then
                region:SetFont(font, db.fontSize, db.fontOutline)
                region:SetTextColor(db.fontColor.r, db.fontColor.g, db.fontColor.b, db.fontColor.a)
            end
        end
        cooldown:SetIgnoreParentAlpha(false)
        if btn:GetAlpha() < 0.1 then cooldown:SetAlpha(0) end
    end

    if btn.SpellHighlightTexture then
        btn.SpellHighlightTexture:SetIgnoreParentAlpha(false)
        btn.SpellHighlightTexture:SetParent(btn)
    end
end

function Mod:UpdateHotkeys(actionButtonType)
    local name = actionButtonType:GetName()
    local hotkey = _G[name .. "HotKey"]
    local db = KT.db.profile.actionbars
    if not db or not hotkey then return end
    if db.hideHotkeys then
        hotkey:Hide()
    else
        local text = hotkey:GetText()
        if text == RANGE_INDICATOR then hotkey:Hide() else hotkey:Show() end
    end
end

-- ActionButton_UpdateRangeIndicator re-shows the HotKey (range dot) on every range
-- update; keep it hidden while Hide Hotkeys is on.
function Mod:OnUpdateRangeIndicator(button)
    local db = KT.db and KT.db.profile and KT.db.profile.actionbars
    local hotkey = button and button.HotKey
    if db and db.hideHotkeys and hotkey then hotkey:Hide() end
end

-- ============================================================================
-- FADING & VISIBILIDAD
-- ============================================================================

local function ApplyAlphaToButtonElements(button, alpha)
    if not button then return end
    if button.SetIgnoreParentAlpha then button:SetIgnoreParentAlpha(false) end
    local cd = CanMutateActionButtonCooldown(button)
        and (button.cooldown or _G[button:GetName() .. "Cooldown"]) or nil
    if cd then
        if alpha < 0.1 then
            cd:SetIgnoreParentAlpha(false)
            cd:SetAlpha(0)
            if cd.SetSwipeColor then cd:SetSwipeColor(0, 0, 0, 0) end
        else
            cd:SetIgnoreParentAlpha(false)
            cd:SetAlpha(1)
            if cd.SetSwipeColor then cd:SetSwipeColor(0, 0, 0, 0.8) end
        end
    end
    if alpha < 0.1 then
        if ActionButton_HideOverlayGlow then ActionButton_HideOverlayGlow(button) end
        if button.SpellHighlightTexture then button.SpellHighlightTexture:SetAlpha(0) end
        if button.AutoCastShine then button.AutoCastShine:SetAlpha(0) end
        local LBG = LibStub("LibButtonGlow-1.0", true)
        if LBG then LBG.HideOverlayGlow(button) end
    else
        if button.SpellHighlightTexture then
            button.SpellHighlightTexture:SetAlpha(1)
            if _G.ActionButton_UpdateOverlayGlow then _G.ActionButton_UpdateOverlayGlow(button) end
        end
        if button.AutoCastShine then button.AutoCastShine:SetAlpha(1) end
    end
end

function Mod:OnShowOverlayGlow(button)
    if button and button:GetParent() and button:GetParent().KT_FadeEnabled then
        local parent = button:GetParent()
        local visuallyHidden = (parent:GetAlpha() or 1) < 0.1
        if visuallyHidden then
            if ActionButton_HideOverlayGlow then ActionButton_HideOverlayGlow(button) end
        end
    end
end

function Mod:OnUpdateOverlayGlow(button)
    if button and button:GetParent() and button:GetParent().KT_FadeEnabled then
        local parent = button:GetParent()
        local visuallyHidden = (parent:GetAlpha() or 1) < 0.1
        if visuallyHidden then
            if button.SpellHighlightTexture then button.SpellHighlightTexture:SetAlpha(0) end
        else
            if button.SpellHighlightTexture then button.SpellHighlightTexture:SetAlpha(1) end
        end
    end
end

local function IsAccessibleMouseValue(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return false end
    if _G.canaccessvalue and not _G.canaccessvalue(value) then return false end
    return true
end

local function GetMouseFocus()
    if _G.GetMouseFoci then
        local foci = _G.GetMouseFoci()
        if IsAccessibleMouseValue(foci) and type(foci) == "table" then
            local focus = foci[1]
            if IsAccessibleMouseValue(focus) then return focus end
        end
        return nil
    end
    local focus = _G.GetMouseFocus and _G.GetMouseFocus()
    return IsAccessibleMouseValue(focus) and focus or nil
end

local function IsMouseOverFrame(frame)
    local over = frame.IsMouseOver and frame:IsMouseOver()
    if IsAccessibleMouseValue(over) and over then return true end
    over = MouseIsOver and MouseIsOver(frame)
    if IsAccessibleMouseValue(over) and over then return true end
    local focus = GetMouseFocus()
    if not focus then return false end
    if focus == frame then return true end
    if not focus.GetParent then return false end
    local success, parent = pcall(focus.GetParent, focus)
    if not success then return false end
    while parent do
        if parent == frame then return true end
        if not parent.GetParent then break end
        success, parent = pcall(parent.GetParent, parent)
        if not success then break end
    end
    return false
end

local function GetButtonsForBar(frame)
    if not frame then return {} end
    local name = frame:GetName()
    local prefix = ""
    if name == "MainMenuBar" or name == "MainActionBar" then prefix = "ActionButton"
    elseif name == "MultiBarBottomLeft" then prefix = "MultiBarBottomLeftButton"
    elseif name == "MultiBarBottomRight" then prefix = "MultiBarBottomRightButton"
    elseif name == "MultiBarRight" then prefix = "MultiBarRightButton"
    elseif name == "MultiBarLeft" then prefix = "MultiBarLeftButton"
    elseif name == "MultiBar5" then prefix = "MultiBar5Button"
    elseif name == "MultiBar6" then prefix = "MultiBar6Button"
    elseif name == "MultiBar7" then prefix = "MultiBar7Button"
    elseif name == "PetActionBar" then prefix = "PetActionButton"
    elseif name == "StanceBar" then prefix = "StanceButton"
    end

    local buttons = {}
    if prefix ~= "" then
        for i = 1, 12 do
            local btn = _G[prefix .. i]
            if btn then table.insert(buttons, btn) end
        end
    end
    return buttons
end

local function EnforceBarVisuals(frame, alphaTarget)
    if not frame then return end

    local inCombatSafeMode = IsSecureActionButtonSafeMode() and InCombatLockdown()
    local buttons = GetButtonsForBar(frame)

    for _, child in ipairs(buttons) do
        if child.SetIgnoreParentAlpha then child:SetIgnoreParentAlpha(false) end
        local cd = CanMutateActionButtonCooldown(child)
            and (child.cooldown or _G[child:GetName() .. "Cooldown"]) or nil
        if cd and cd.SetIgnoreParentAlpha then cd:SetIgnoreParentAlpha(false) end
        if child.SpellHighlightTexture and child.SpellHighlightTexture.SetIgnoreParentAlpha then
            child.SpellHighlightTexture:SetIgnoreParentAlpha(false)
        end

        if not inCombatSafeMode then
            ApplyAlphaToButtonElements(child, alphaTarget)
        end
    end
end

-- Mouseover fade: one shared driver steps every fading bar at 20 Hz. It used to
-- be an OnUpdate hooked onto each Blizzard bar, which kept running every frame
-- even after the fade was turned off. The driver is hidden while no bar fades.
local HandleFade
do
    local fadeBars = {}
    local fadeDriver = CreateFrame("Frame")
    fadeDriver:Hide()
    local fadeElapsed = 0

    local function StepBarFade(bar)
        local isOver = IsMouseOverFrame(bar)
        local currentAlpha = bar:GetAlpha()
        local targetAlpha = isOver and 1 or 0

        if bar.KT_IsHovered ~= isOver then
            bar.KT_IsHovered = isOver
        end

        if math.abs(currentAlpha - targetAlpha) > 0.01 then
            local step = isOver and 0.2 or -0.2
            local newAlpha = currentAlpha + step
            if newAlpha > 1 then newAlpha = 1 end
            if newAlpha < 0 then newAlpha = 0 end
            bar:SetAlpha(newAlpha)

            if newAlpha < 0.1 then
                EnforceBarVisuals(bar, 0)
            elseif newAlpha > 0.9 then
                EnforceBarVisuals(bar, 1)
            end
        end
    end

    fadeDriver:SetScript("OnUpdate", function(_, elapsed)
        fadeElapsed = fadeElapsed + elapsed
        if fadeElapsed < 0.05 then return end
        fadeElapsed = 0
        for bar in pairs(fadeBars) do
            -- A per-bar OnUpdate only ran while the bar was visible.
            if bar:IsVisible() then
                StepBarFade(bar)
            end
        end
    end)

    HandleFade = function(frame, enable)
        if not frame then return end
        if enable then
            if not frame:IsMouseEnabled() then
                frame:EnableMouse(true)
                frame.KT_MouseEnabled = true
            end
            if frame.KT_IsHovered == nil then
                frame.KT_IsHovered = IsMouseOverFrame(frame)
                frame:SetAlpha(frame.KT_IsHovered and 1 or 0)
                EnforceBarVisuals(frame, frame:GetAlpha())
            end
            frame.KT_FadeEnabled = true
            fadeBars[frame] = true
            fadeDriver:Show()
        else
            fadeBars[frame] = nil
            if not next(fadeBars) then
                fadeDriver:Hide()
            end
            if frame.KT_FadeEnabled then
                frame.KT_FadeEnabled = false
                frame:SetAlpha(1)
                EnforceBarVisuals(frame, 1)
                if frame.KT_MouseEnabled then
                    frame:EnableMouse(false)
                    frame.KT_MouseEnabled = nil
                end
                frame.KT_IsHovered = nil
            end
        end
    end
end

function Mod:UpdateMouseoverState()
    local db = KT.db.profile.actionbars
    if not db then return end
    if _G.MainMenuBar then HandleFade(_G.MainMenuBar, db.fadeBar1) end
    if _G.MainActionBar then HandleFade(_G.MainActionBar, db.fadeBar1) end
    if _G.MultiBarBottomLeft then HandleFade(_G.MultiBarBottomLeft, db.fadeBar2) end
    if _G.MultiBarBottomRight then HandleFade(_G.MultiBarBottomRight, db.fadeBar3) end
    if _G.MultiBarRight then HandleFade(_G.MultiBarRight, db.fadeBar4) end
    if _G.MultiBarLeft then HandleFade(_G.MultiBarLeft, db.fadeBar5) end
    if _G.MultiBar5 then HandleFade(_G.MultiBar5, db.fadeBar6) end
    if _G.MultiBar6 then HandleFade(_G.MultiBar6, db.fadeBar7) end
    if _G.MultiBar7 then HandleFade(_G.MultiBar7, db.fadeBar8) end
    if _G.PetActionBar then HandleFade(_G.PetActionBar, db.fadePet) end
    if _G.StanceBar then HandleFade(_G.StanceBar, db.fadeStance) end
end

function Mod:GetAllBlizzardButtons()
    local buttons = {}
    local bars = {
        "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
        "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button",
        "MultiBar6Button", "MultiBar7Button", "PetActionButton", "StanceButton",
    }
    for _, prefix in ipairs(bars) do
        for i = 1, 12 do
            local btn = _G[prefix .. i]
            if btn then table.insert(buttons, btn) end
        end
    end
    return buttons
end

local function GetOrCreateTrinketUsableGlow(button)
    Mod._trinketUsableGlows = Mod._trinketUsableGlows or {}
    local glow = Mod._trinketUsableGlows[button]
    if glow then return glow end
    glow = CreateFrame("Frame", nil, UIParent)
    glow:SetFrameStrata("HIGH")
    glow:SetFrameLevel(100)
    glow:SetPoint("TOPLEFT", button, "TOPLEFT", -3, 3)
    glow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 3, -3)
    glow:EnableMouse(false)
    glow.edges = {}
    for index = 1, 4 do
        local edge = glow:CreateTexture(nil, "OVERLAY")
        edge:SetColorTexture(1, 0.82, 0.08, 0.95)
        edge:SetBlendMode("ADD")
        glow.edges[index] = edge
    end
    glow.edges[1]:SetPoint("TOPLEFT")
    glow.edges[1]:SetPoint("TOPRIGHT")
    glow.edges[1]:SetHeight(3)
    glow.edges[2]:SetPoint("BOTTOMLEFT")
    glow.edges[2]:SetPoint("BOTTOMRIGHT")
    glow.edges[2]:SetHeight(3)
    glow.edges[3]:SetPoint("TOPLEFT")
    glow.edges[3]:SetPoint("BOTTOMLEFT")
    glow.edges[3]:SetWidth(3)
    glow.edges[4]:SetPoint("TOPRIGHT")
    glow.edges[4]:SetPoint("BOTTOMRIGHT")
    glow.edges[4]:SetWidth(3)
    glow:SetAlpha(0)
    Mod._trinketUsableGlows[button] = glow
    return glow
end

function Mod:UpdateEquippedTrinketGlows()
    local buttons = self:GetAllBlizzardButtons()
    self._equippedTrinketButtons = self._equippedTrinketButtons or {}

    -- Action identity can become secret in restricted combat. Resolve and cache
    -- the equipped trinket slots only while the values are public.
    if not (InCombatLockdown and InCombatLockdown()) then
        local slot13 = _G.GetInventoryItemID and _G.GetInventoryItemID("player", 13)
        local slot14 = _G.GetInventoryItemID and _G.GetInventoryItemID("player", 14)
        for _, button in ipairs(buttons) do
            local action = button.action
            local actionType, itemID
            if action and _G.GetActionInfo then
                actionType, itemID = _G.GetActionInfo(action)
            end
            self._equippedTrinketButtons[button] = actionType == "item" and itemID
                and (itemID == slot13 or itemID == slot14) or nil
        end
    end

    for _, button in ipairs(buttons) do
        local action = button.action
        local isEquippedTrinket = self._equippedTrinketButtons[button] == true
        local glow = self._trinketUsableGlows and self._trinketUsableGlows[button]
        if isEquippedTrinket then
            glow = glow or GetOrCreateTrinketUsableGlow(button)
            local cooldown = button.cooldown or (button.GetName and _G[button:GetName() .. "Cooldown"])
            if cooldown and cooldown.IsShown and cooldown:IsShown() then
                glow:SetAlpha(0)
            else
                local usable = _G.IsUsableAction and _G.IsUsableAction(action)
                if glow.SetAlphaFromBoolean then
                    glow:SetAlphaFromBoolean(usable, 1, 0)
                elseif not _G.issecretvalue or not _G.issecretvalue(usable) then
                    glow:SetAlpha(usable and 1 or 0)
                end
            end
        elseif glow then
            glow:SetAlpha(0)
        end
    end
end

function Mod:ToggleHideHotkeys(enabled)
    local db = KT.db.profile.actionbars
    if not db then return end
    db.hideHotkeys = enabled
    self:StyleAllBars()
end

function Mod:ToggleHideMacroText(enabled)
    local db = KT.db.profile.actionbars
    if not db then return end
    db.hideMacroText = enabled
    self:StyleAllBars()
end
