local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
local M = KT:GetModule("EscapeMenu", true) or KT:NewModule("EscapeMenu", "AceEvent-3.0", "AceTimer-3.0")

local _G = _G
local C_Timer = _G.C_Timer
local CreateFrame = _G.CreateFrame
local GetTimePreciseSec = _G.GetTimePreciseSec or _G.GetTime
local HideUIPanel = _G.HideUIPanel
local InCombatLockdown = _G.InCombatLockdown
local RAID_CLASS_COLORS = _G.RAID_CLASS_COLORS
local UnitClass = _G.UnitClass
local hooksecurefunc = _G.hooksecurefunc
local GameFontDisable = _G.GameFontDisable
local GameFontHighlight = _G.GameFontHighlight
local GameFontNormal = _G.GameFontNormal

local ipairs = ipairs
local pairs = pairs
local abs = math.abs
local max = math.max
local floor = math.floor
local remove = table.remove
local sort = table.sort
local tonumber = tonumber
local format = string.format
local strlower = string.lower

local function Loc(text)
    local L = KT and KT.GetLocale and KT:GetLocale()
    return (L and L[text]) or text
end

local WHITE8X8 = "Interface\\Buttons\\WHITE8x8"
-- "Neutro" button face: neutral 1 px border at rest, accent on hover/press.
local NEUTRO_BORDER = { 0.204, 0.196, 0.196 }
-- At rest a button's edge is the accent pulled this far from the neutral
-- border; hover/press use the full accent.
local BUTTON_ACCENT_REST = 0.5
-- Accent brackets on every button corner: arm length and thickness.
local BUTTON_CORNER_ARM, BUTTON_CORNER_THICK = 8, 2
-- The menu sits on the KUI window material with its own tile: lighter than
-- the shared one and with visible grain, so the material reads behind the
-- darker button faces.
local GAME_MENU_TILE = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\GameMenu\\tile.tga"
M._pressedButtons = setmetatable({}, { __mode = "k" })

local function CurrentFontPath()
    if KT and KT.ResolveFontPath then
        return KT:ResolveFontPath()
    end

    return KT.FONT_PATH or "Fonts\\FRIZQT__.TTF"
end

local PANEL_INSET = 14
local TOP_OFFSET_WITH_HEADER = 48
local TOP_OFFSET_NO_HEADER = 18
local BUTTON_GAP = 4
local BOTTOM_PAD = 16
-- Header band of the menu background: from the overlay top (2 above the
-- menu) to just above the first button, below Blizzard's title.
local MENU_HEADER_BAND = 2 + TOP_OFFSET_WITH_HEADER - BUTTON_GAP
local FALLBACK_BUTTON_WIDTH = 180
local FALLBACK_BUTTON_HEIGHT = 20
local MENU_SETTLE_DELAY = 0.05
local MENU_REVEAL_DELAY = 0.03
local MENU_HEALTH_DELAY_SHORT = 0.02
local MENU_HEALTH_DELAY_MEDIUM = 0.08
local MENU_HEALTH_DELAY_LONG = 0.18
local MENU_HEALTH_TOLERANCE = 4

local CUSTOM_MENU_TEXT_KEYS = {
    ["kullthranui"] = "config",
    ["kui unlock mode"] = "unlock",
}

local CUSTOM_MENU_NAME_KEYS = {
    GameMenuButtonKullThranUI = "config",
    GameMenuButtonKUIUnlockMode = "unlock",
}

local function IsEscapeMenuDebugEnabled()
    return _G.KT_ESCAPE_MENU_DEBUG == true
end

local function DebugMetric(value)
    if type(value) ~= "number" then
        return "nil"
    end

    return format("%.3f", value)
end

local function DebugFlag(value)
    return value and "1" or "0"
end

local function DebugEscapeMenu(message, ...)
    if not IsEscapeMenuDebugEnabled() then
        return
    end

    local text = message
    if select("#", ...) > 0 then
        local ok, formatted = pcall(format, message, ...)
        if ok and type(formatted) == "string" then
            text = formatted
        end
    end

    if KT and KT.Print then
        KT:Print("|cff00c8ff[EscapeDbg]|r " .. text)
    else
        print("[EscapeDbg] " .. text)
    end
end

function M:IsDebugTraceActive()
    if not IsEscapeMenuDebugEnabled() then
        return false
    end

    local now = GetTimePreciseSec and GetTimePreciseSec() or 0
    return self._debugTraceUntil ~= nil and now <= self._debugTraceUntil
end

function M:LogGameMenuState(label, menu)
    if not IsEscapeMenuDebugEnabled() then
        return
    end

    menu = menu or _G.GameMenuFrame
    if not menu then
        DebugEscapeMenu("%s menu=nil", label)
        return
    end

    local width = menu.GetWidth and menu:GetWidth() or nil
    local height = menu.GetHeight and menu:GetHeight() or nil
    local left = menu.GetLeft and menu:GetLeft() or nil
    local top = menu.GetTop and menu:GetTop() or nil
    local alpha = menu.GetAlpha and menu:GetAlpha() or nil
    local scale = menu.GetScale and menu:GetScale() or nil
    local effectiveScale = menu.GetEffectiveScale and menu:GetEffectiveScale() or nil
    local uiScale = _G.UIParent and _G.UIParent.GetScale and _G.UIParent:GetScale() or nil
    local uiEffectiveScale = _G.UIParent and _G.UIParent.GetEffectiveScale and _G.UIParent:GetEffectiveScale() or nil

    DebugEscapeMenu(
        "%s shown=%s alpha=%s scale=%s eff=%s width=%s height=%s left=%s top=%s uiScale=%s uiEff=%s refresh=%s pending=%s detached=%s",
        label,
        DebugFlag(menu.IsShown and menu:IsShown()),
        DebugMetric(alpha),
        DebugMetric(scale),
        DebugMetric(effectiveScale),
        DebugMetric(width),
        DebugMetric(height),
        DebugMetric(left),
        DebugMetric(top),
        DebugMetric(uiScale),
        DebugMetric(uiEffectiveScale),
        DebugFlag(self._refreshing),
        DebugFlag(self._refreshPending),
        DebugFlag(self._kuiMoveGameMenuDetached)
    )
end

function M:ScheduleDebugSnapshot(label, delay, menu, token)
    if not IsEscapeMenuDebugEnabled() then
        return
    end

    C_Timer.After(delay, function()
        if not (M and M.LogGameMenuState) then
            return
        end
        if token ~= nil and M._debugTraceToken ~= token then
            return
        end

        M:LogGameMenuState(label, menu)
    end)
end

function M:StartDebugTrace(label, menu)
    if not IsEscapeMenuDebugEnabled() then
        return nil
    end

    local now = GetTimePreciseSec and GetTimePreciseSec() or 0
    self._debugTraceToken = (self._debugTraceToken or 0) + 1
    self._debugTraceUntil = now + 0.25
    self:LogGameMenuState(label, menu)
    return self._debugTraceToken
end

function M:BeginMenuSettle(menu)
    if not menu then
        return
    end

    self._hideUntilLayout = true
    self._holdMenuHidden = true
    self._showSettleToken = (self._showSettleToken or 0) + 1

    if menu.SetAlpha and menu:GetAlpha() ~= 0 then
        menu:SetAlpha(0)
    end

    if self.IsDebugTraceActive and self:IsDebugTraceActive() then
        self:LogGameMenuState("Settle:begin", menu)
    end
end

function M:ArmMenuSettleReveal(menu, reason)
    if not (menu and self._holdMenuHidden) then
        return
    end

    self._showSettleToken = (self._showSettleToken or 0) + 1
    local token = self._showSettleToken

    if self.IsDebugTraceActive and self:IsDebugTraceActive() then
        self:LogGameMenuState(reason or "Settle:arm", menu)
    end

    C_Timer.After(MENU_SETTLE_DELAY, function()
        if not (M and M.RefreshLayout and menu and menu:IsShown()) then
            return
        end
        if M._showSettleToken ~= token then
            return
        end

        M._hideUntilLayout = true
        M:RefreshLayout()
        if M.IsDebugTraceActive and M:IsDebugTraceActive() then
            M:LogGameMenuState("Settle:postRefresh", menu)
        end

        C_Timer.After(MENU_REVEAL_DELAY, function()
            if not (M and menu and menu:IsShown()) then
                return
            end
            if M._showSettleToken ~= token then
                return
            end
            if M._refreshPending or M._refreshing then
                return
            end

            M._holdMenuHidden = nil
            M._hideUntilLayout = nil
            if menu.SetAlpha then
                menu:SetAlpha(1)
            end
            if M.IsDebugTraceActive and M:IsDebugTraceActive() then
                M:LogGameMenuState("Settle:reveal", menu)
            end
        end)
    end)
end

local function CloseGameMenu()
    local menu = _G.GameMenuFrame
    if not menu then return end

    if HideUIPanel then
        pcall(HideUIPanel, menu)
    end
    -- HideUIPanel can fail or leave the menu up: hide it directly then, but
    -- only out of combat.
    if menu.IsShown and menu:IsShown() and menu.Hide
        and not (InCombatLockdown and InCombatLockdown()) then
        pcall(menu.Hide, menu)
    end
end

local function ToggleUnlockMode()
    local unlockMode = KT and KT.GetModule and KT:GetModule("UnlockMode", true)
    if unlockMode and unlockMode.ToggleUnlockMode then
        unlockMode:ToggleUnlockMode()
        return true
    end

    if KT and KT.Print then
        KT:Print("|cffFF4444UnlockMode|r: " .. Loc("Module not available."))
    end
    return false
end

local function OpenConfigMenu()
    if not KT then return end

    CloseGameMenu()

    if KT.OpenMenu then
        KT:OpenMenu()
        return
    end

    if KT.ToggleConfig then
        KT:ToggleConfig()
    end
end

local function GetSkinConfig()
    return KT and KT.db and KT.db.profile and KT.db.profile.skin
end

local function IsGameMenuSkinEnabled()
    local skin = GetSkinConfig()
    if not skin then
        return true
    end

    if skin.enable == false then
        return false
    end

    -- "Style Blizzard Frames" turns every Blizzard window skin off, this one
    -- included (the Skins module's IsWindowEnabled reads the same switch).
    if skin.blizzard and (skin.blizzard.enable == false or skin.blizzard.gamemenu == false) then
        return false
    end

    return true
end

-- Without the skin the menu keeps Blizzard's own layout: its buttons, fonts,
-- width, header and section gaps stay as the client builds them (Forever and
-- Retail list different buttons). The KUI buttons join that layout as plain
-- layout children made from the menu's own button template.
local NATIVE_SECTION_SPACING = 20
local NATIVE_BUTTON_WIDTH, NATIVE_BUTTON_HEIGHT = 200, 36

local function UsesBlizzardMenuLayout()
    return not IsGameMenuSkinEnabled()
end

local function TemplateExists(template)
    if type(template) ~= "string" or template == "" then
        return false
    end
    local xml = _G.C_XMLUtil
    if not (xml and xml.GetTemplateInfo) then
        return false
    end
    local ok, info = pcall(xml.GetTemplateInfo, template)
    return ok and info ~= nil
end

local function GetKUIButtonTemplate(menu)
    if UsesBlizzardMenuLayout() and menu and TemplateExists(menu.buttonTemplate) then
        return menu.buttonTemplate
    end
    return "UIPanelButtonTemplate"
end

local function ShouldUseNativeGameMenuPresentation()
    -- Keep KullThranUI's custom ESC menu presentation enabled by default.
    -- The surrounding layout code now guards the problematic retail cases
    -- instead of hard-disabling the feature and leaving the menu half-skinned.
    return false
end

local HideExternalEscapeVisuals
local HideKUIFrameArt

local function HideCustomGameMenuButtons()
    if not (M and M.buttons) then
        return
    end

    for _, button in pairs(M.buttons) do
        if button then
            HideKUIFrameArt(button)
            if button.Hide then
                button:Hide()
            end
        end
    end
end

local function ApplyNativeGameMenuMode(menu)
    menu = menu or _G.GameMenuFrame
    if not menu then
        return
    end

    HideExternalEscapeVisuals()
    HideCustomGameMenuButtons()
    HideKUIFrameArt(menu)

    if menu.SetAlpha then
        menu:SetAlpha(1)
    end
end

local function RunEscapeMenuStep(stepName, callback)
    if type(callback) ~= "function" then
        return true
    end

    local ok, err = pcall(callback)
    if not ok and M then
        M._lastMenuStepError = (stepName or "unknown") .. ": " .. tostring(err)
        DebugEscapeMenu(Loc("Step %s failed: %s"), tostring(stepName or "unknown"), tostring(err))
    end

    return ok
end

local function DisableKUIMoveGameMenuHandling()
    if not M or M._kuiMoveGameMenuDetached then
        return
    end

    local api = KT and KT.KUIMoveAPI
    if not (api and api.UnregisterFrame) then
        return
    end

    local ok = pcall(function()
        api:UnregisterFrame(nil, "GameMenuFrame")
    end)

    if ok then
        M._kuiMoveGameMenuDetached = true
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local menu = _G.GameMenuFrame
        if menu then
            local currentScale = menu.GetScale and menu:GetScale() or nil
            if not currentScale or abs(currentScale - 1) > 0.001 then
                menu:SetScale(1)
            end
        end
    end
end

local function NormalizeGameMenuScale(menu)
    if not (menu and menu.SetScale) then
        return
    end

    if InCombatLockdown and InCombatLockdown() then
        return
    end

    local currentScale = menu.GetScale and menu:GetScale() or nil
    if not currentScale or abs(currentScale - 1) > 0.001 then
        menu:SetScale(1)
    end
end

local function CaptureMenuDefaultPoints(menu)
    if not (M and menu and menu.GetNumPoints and menu.GetPoint) then
        return
    end

    if M._defaultMenuPoints then
        return
    end

    local points = {}
    for index = 1, (menu:GetNumPoints() or 0) do
        local point, relativeTo, relativePoint, x, y = menu:GetPoint(index)
        points[#points + 1] = {
            point = point,
            relativeTo = relativeTo,
            relativePoint = relativePoint,
            x = x,
            y = y,
        }
    end

    if #points > 0 then
        M._defaultMenuPoints = points
    end
end

local function RestoreMenuDefaultPoints(menu)
    if not (M and menu and M._defaultMenuPoints and menu.ClearAllPoints and menu.SetPoint) then
        return
    end

    menu:ClearAllPoints()
    for _, info in ipairs(M._defaultMenuPoints) do
        menu:SetPoint(
            info.point or "CENTER",
            info.relativeTo,
            info.relativePoint or info.point or "CENTER",
            info.x or 0,
            info.y or 0
        )
    end
end

local function EnsureGameMenuDraggable(menu)
    if not menu or menu._ktEscapeMenuDraggable then
        return
    end

    menu:SetClampedToScreen(true)
    CaptureMenuDefaultPoints(menu)
    if menu.SetMovable then
        menu:SetMovable(true)
    end
    if menu.EnableMouse then
        menu:EnableMouse(true)
    end
    if menu.RegisterForDrag then
        menu:RegisterForDrag("LeftButton")
    end

    local function StartDrag(self)
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if self.StartMoving then
            self:StartMoving()
        end
    end

    local function StopDrag(self)
        if self.StopMovingOrSizing then
            self:StopMovingOrSizing()
        end
        if self.SetUserPlaced then
            self:SetUserPlaced(false)
        end
    end

    menu:SetScript("OnDragStart", StartDrag)
    menu:SetScript("OnDragStop", StopDrag)

    if menu.Header then
        if menu.Header.EnableMouse then
            menu.Header:EnableMouse(true)
        end
        if menu.Header.RegisterForDrag then
            menu.Header:RegisterForDrag("LeftButton")
        end
        menu.Header:SetScript("OnDragStart", function()
            StartDrag(menu)
        end)
        menu.Header:SetScript("OnDragStop", function()
            StopDrag(menu)
        end)
    end

    menu._ktEscapeMenuDraggable = true
end

local function ReadColor(color, fallbackR, fallbackG, fallbackB, fallbackA)
    if type(color) ~= "table" then
        return fallbackR, fallbackG, fallbackB, fallbackA
    end

    return color.r or color[1] or fallbackR,
        color.g or color[2] or fallbackG,
        color.b or color[3] or fallbackB,
        color.a or color[4] or fallbackA
end

local function GetAccentColor()
    -- Use the canonical accent color API for consistency
    local r, g, b = KT:GetStyleAccentRGB()
    return r, g, b, 1
end

local function GetBorderColor()
    -- Game Menu should follow the theme accent directly, not a separate border palette.
    return GetAccentColor()
end

local function GetBackgroundColor()
    local skin = GetSkinConfig()
    if skin and skin.backgroundColor then
        return ReadColor(skin.backgroundColor, 0, 0, 0, 0.96)
    end

    return 0, 0, 0, 0.96
end

local function SetBackdropColor(frame, r, g, b, a)
    if not frame then return end

    if frame.SetBackdropColor then
        pcall(frame.SetBackdropColor, frame, r, g, b, a)
    end

    if frame._ktBackdropTexture and frame._ktBackdropTexture.SetColorTexture then
        frame._ktBackdropTexture:SetColorTexture(r, g, b, a)
        frame._ktBackdropTexture:Show()
    end
end

local function EnsureEscapeSkin(frame)
    if not frame then
        return nil
    end

    local skin = frame._ktEscapeMenuSkin
    if skin then
        return skin
    end

    skin = {}

    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetTexture(WHITE8X8)
    bg:SetAllPoints()
    bg._ktEscapeOwned = true
    skin.bg = bg

    skin.edges = {}
    for i = 1, 4 do
        local edge = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        edge:SetTexture(WHITE8X8)
        edge._ktEscapeOwned = true
        skin.edges[i] = edge
    end

    frame._ktEscapeMenuSkin = skin
    return skin
end

local function ApplyEscapeSkin(frame, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA, borderSize)
    if not frame then
        return
    end

    local skin = EnsureEscapeSkin(frame)
    if not skin then
        return
    end

    borderSize = max(1, floor(tonumber(borderSize) or 1))

    skin.bg:ClearAllPoints()
    skin.bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    skin.bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    skin.bg:SetColorTexture(bgR or 0, bgG or 0, bgB or 0, bgA or 1)
    skin.bg:Show()

    local edges = skin.edges

    edges[1]:ClearAllPoints()
    edges[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[1], borderSize) else edges[1]:SetHeight(borderSize) end

    edges[2]:ClearAllPoints()
    edges[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[2], borderSize) else edges[2]:SetHeight(borderSize) end

    edges[3]:ClearAllPoints()
    edges[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges[3]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[3], borderSize) else edges[3]:SetWidth(borderSize) end

    edges[4]:ClearAllPoints()
    edges[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[4], borderSize) else edges[4]:SetWidth(borderSize) end

    for _, edge in ipairs(edges) do
        edge:SetColorTexture(borderR or 0, borderG or 0, borderB or 0, borderA or 1)
        edge:Show()
    end
end

local function EnsureEscapeVisualHost(frame)
    if not frame then
        return nil
    end

    local host = frame._ktEscapeVisualHost
    if host then
        frame._ktVisualHost = host
        return host
    end

    host = CreateFrame("Frame", nil, frame)
    host:SetMouseClickEnabled(false)
    host:SetMouseMotionEnabled(false)
    host:SetAllPoints()
    host._ktEscapeOwnedFrame = true
    frame._ktEscapeVisualHost = host
    frame._ktVisualHost = host
    return host
end

-- The flat fill and four 1 px edges the overlay painters use, on a frame
-- KUI owns.
local function AddOverlayTextures(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetTexture(WHITE8X8)

    local edges = {}
    for i = 1, 4 do
        local edge = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        edge:SetTexture(WHITE8X8)
        edges[i] = edge
    end

    frame._ktOverlayBg = bg
    frame._ktOverlayEdges = edges
    return frame
end

local function EnsureExternalMenuOverlay(menu)
    if not M then
        return nil
    end

    if M._externalMenuOverlay then
        return M._externalMenuOverlay
    end

    local overlay = AddOverlayTextures(CreateFrame("Frame", nil, _G.UIParent))
    overlay:EnableMouse(false)
    overlay._ktEscapeOwnedFrame = true
    M._externalMenuOverlay = overlay
    return overlay
end

local function LayoutOverlayTextures(backdrop, edgeSize)
    if not backdrop then return end
    edgeSize = max(1, floor(tonumber(edgeSize) or 1))

    local bg = backdrop._ktOverlayBg
    if bg then
        bg:ClearAllPoints()
        bg:SetAllPoints()
    end

    local edges = backdrop._ktOverlayEdges
    if edges then
        edges[1]:ClearAllPoints()
        edges[1]:SetPoint("TOPLEFT", backdrop, "TOPLEFT", 0, 0)
        edges[1]:SetPoint("TOPRIGHT", backdrop, "TOPRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[1], edgeSize) else edges[1]:SetHeight(edgeSize) end

        edges[2]:ClearAllPoints()
        edges[2]:SetPoint("BOTTOMLEFT", backdrop, "BOTTOMLEFT", 0, 0)
        edges[2]:SetPoint("BOTTOMRIGHT", backdrop, "BOTTOMRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[2], edgeSize) else edges[2]:SetHeight(edgeSize) end

        edges[3]:ClearAllPoints()
        edges[3]:SetPoint("TOPLEFT", backdrop, "TOPLEFT", 0, 0)
        edges[3]:SetPoint("BOTTOMLEFT", backdrop, "BOTTOMLEFT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[3], edgeSize) else edges[3]:SetWidth(edgeSize) end

        edges[4]:ClearAllPoints()
        edges[4]:SetPoint("TOPRIGHT", backdrop, "TOPRIGHT", 0, 0)
        edges[4]:SetPoint("BOTTOMRIGHT", backdrop, "BOTTOMRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[4], edgeSize) else edges[4]:SetWidth(edgeSize) end
    end
end

local function RecolorOverlayTextures(backdrop, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA)
    if not backdrop then return end

    local bg = backdrop._ktOverlayBg
    if bg then
        bg:SetColorTexture(bgR or 0, bgG or 0, bgB or 0, bgA or 1)
        bg:Show()
    end

    local edges = backdrop._ktOverlayEdges
    if edges then
        for _, edge in ipairs(edges) do
            edge:SetColorTexture(borderR or 0, borderG or 0, borderB or 0, borderA or 1)
            edge:Show()
        end
    end
end

-- Paints the menu background on the external overlay (a UIParent child that
-- sits behind GameMenuFrame): the KUI window material with its header band
-- and the accent edge. Only combat-safe calls on frames KUI owns, so the open
-- path and the combat restore share it.
-- Gothic frame around the menu background: pieces from GameMenuFrameArt.lua
-- (bands, corners, side clasps, pendant, rivets and the winged crest) as
-- textures on the external overlay. "iron" layers draw as they are, "accent"
-- layers take the accent colour. Created once, re-placed on every paint so
-- they follow the menu's height.
local RIVET_FIRST, RIVET_STEP, RIVET_END_GAP = 60, 56, 40
local FRAME_ART_LAYERS = { iron = 0, accent = 1 }

local function GetGameMenuConfig()
    local profile = KT.db and KT.db.profile
    return profile and profile.enhancements and profile.enhancements.gameMenu
end

-- The crest chosen in Enhancements (gameMenu.crest), or the default one;
-- "none" draws no crest.
local function GetSelectedCrest(art)
    local gameMenu = GetGameMenuConfig()
    local key = gameMenu and gameMenu.crest
    if key == "none" then return nil end
    return art.crests[key] and key or art.defaultCrest
end

-- The frame style chosen in Enhancements (gameMenu.frame), or the default one.
local function GetSelectedFrame(art)
    local gameMenu = GetGameMenuConfig()
    local key = gameMenu and gameMenu.frame
    return art.frames[key] or art.frames[art.defaultFrame]
end

-- gameMenu.frame = "plain": no frame art, only a flat 2 px line in the
-- border colour.
local function IsPlainFrame()
    local gameMenu = GetGameMenuConfig()
    return gameMenu and gameMenu.frame == "plain" or false
end

-- The menu's edge: 2 px for the plain frame, else the 1 px line the art covers.
local function GetMenuEdgeSize()
    return IsPlainFrame() and 2 or 1
end

-- gameMenu.decoration = false (or the plain frame) turns the whole frame art off.
local function IsFrameDecorationEnabled()
    local gameMenu = GetGameMenuConfig()
    return not (gameMenu and gameMenu.decoration == false) and not IsPlainFrame()
end

-- KUI buttons among Blizzard's (gameMenu.kuiPosition), which comes first
-- (kuiFirst) and whether each is shown (showConfig / showUnlock).
local KUI_POSITIONS = { bottom = true, top = true, afterOptions = true }

local function GetKUIButtonLayout()
    local gameMenu = GetGameMenuConfig() or {}
    local position = KUI_POSITIONS[gameMenu.kuiPosition] and gameMenu.kuiPosition or "bottom"
    if gameMenu.kuiFirst == "unlock" then
        return position, { "unlock", "config" }
    end
    return position, { "config", "unlock" }
end

local function IsKUIButtonEnabled(key)
    local gameMenu = GetGameMenuConfig()
    local setting = key == "config" and "showConfig" or "showUnlock"
    return not (gameMenu and gameMenu[setting] == false)
end

-- Blizzard's buttons with the KUI ones at the chosen position; "afterOptions"
-- falls back to after the first button when there is no Options button.
local function MergeMenuButtons(standard, custom, position)
    local split = #standard
    if position == "top" then
        split = 0
    elseif position == "afterOptions" then
        split = math.min(1, #standard)
        for i, button in ipairs(standard) do
            if button.GetText and button:GetText() == _G.GAMEMENU_OPTIONS then
                split = i
                break
            end
        end
    end
    local out = {}
    for i = 1, split do out[#out + 1] = standard[i] end
    for _, button in ipairs(custom) do out[#out + 1] = button end
    for i = split + 1, #standard do out[#out + 1] = standard[i] end
    return out
end

local function PaintMenuFrameArt(overlay)
    local art = KT.GameMenuFrameArt
    if not art then return end
    if not IsFrameDecorationEnabled() then
        -- Off: no pieces; the overlay keeps its plain 1 px edge.
        for _, tex in pairs(overlay._ktFrameArt or {}) do tex:Hide() end
        return
    end
    local style = GetSelectedFrame(art)
    local pieces, prefix = style.pieces, style.prefix
    local accentR, accentG, accentB = GetAccentColor()
    overlay._ktFrameArt = overlay._ktFrameArt or {}
    local made = overlay._ktFrameArt
    local used = {}

    -- key: unique per drawn texture; file: the TGA name without its layer.
    local function texture(key, file, layer, sub)
        local tex = made[key]
        if not tex then
            tex = overlay:CreateTexture(nil, "ARTWORK", nil, sub + FRAME_ART_LAYERS[layer])
            tex:SetTexture(art.path .. file .. "_" .. layer)
            made[key] = tex
        end
        if layer == "accent" then
            tex:SetVertexColor(accentR, accentG, accentB)
        end
        tex:ClearAllPoints()
        tex:Show()
        used[key] = true
        return tex
    end

    -- A style's piece in both layers; pieces a style lacks are skipped.
    local function each(name, sub, place, suffix)
        local p = pieces[name]
        if not p then return end
        for _, layer in ipairs(p.layers) do
            place(texture(prefix .. name .. ":" .. layer .. ":" .. sub .. (suffix or ""), prefix .. name, layer, sub), p)
        end
    end

    -- Bands: the top/left strips stretched along each edge; bottom and right
    -- are the same strips flipped.
    each("band_h", -8, function(tex, p)
        tex:SetTexCoord(0, p.r, 0, p.b)
        tex:SetPoint("TOPLEFT", overlay, "TOPLEFT", -7, -p.y)
        tex:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 7, -p.y)
        tex:SetHeight(p.h)
    end)
    each("band_h", -8, function(tex, p)
        tex:SetTexCoord(0, p.r, p.b, 0)
        tex:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", -7, p.y)
        tex:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 7, p.y)
        tex:SetHeight(p.h)
    end, ":bottom")
    each("band_v", -8, function(tex, p)
        tex:SetTexCoord(0, p.r, 0, p.b)
        tex:SetPoint("TOPLEFT", overlay, "TOPLEFT", p.x, 7)
        tex:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", p.x, -7)
        tex:SetWidth(p.w)
    end)
    each("band_v", -8, function(tex, p)
        tex:SetTexCoord(p.r, 0, 0, p.b)
        tex:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", -p.x, 7)
        tex:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", -p.x, -7)
        tex:SetWidth(p.w)
    end, ":right")

    -- Rivets down both sides and two on each horizontal band.
    local rivet = pieces.rivet
    if rivet then
        local width, height = overlay:GetWidth() or 0, overlay:GetHeight() or 0
        local spots = { { 34, -2.6 }, { width - 34, -2.6 }, { 34, height + 2.6 }, { width - 34, height + 2.6 } }
        local y = RIVET_FIRST
        while y < height - RIVET_END_GAP do
            spots[#spots + 1] = { -2.6, y }
            spots[#spots + 1] = { width + 2.6, y }
            y = y + RIVET_STEP
        end
        for i, spot in ipairs(spots) do
            local tex = texture(prefix .. "rivet:" .. i, prefix .. "rivet", "accent", -6)
            tex:SetTexCoord(0, rivet.r, 0, rivet.b)
            tex:SetSize(rivet.w, rivet.h)
            tex:SetPoint("CENTER", overlay, "TOPLEFT", spot[1], -spot[2])
        end
    end

    -- Anchored pieces: the texture's top-left sits at (x, y) from the anchor.
    local function anchored(tex, p)
        tex:SetTexCoord(0, p.r, 0, p.b)
        tex:SetSize(p.w, p.h)
        tex:SetPoint("TOPLEFT", overlay, p.anchor, p.x, -p.y)
    end
    for _, name in ipairs({ "pendant", "clasp_l", "clasp_r", "corner_bl", "corner_br" }) do
        each(name, -4, anchored)
    end

    -- The sculpted crest on the top band; switching hides the previous one.
    local crestKey = GetSelectedCrest(art)
    local crest = crestKey and art.crests[crestKey]
    for _, layer in ipairs(crest and crest.layers or {}) do
        anchored(texture("crest:" .. crestKey .. ":" .. layer, "crest_" .. crestKey, layer, -4), crest)
    end

    for key, tex in pairs(made) do
        if type(tex) == "table" and not used[key] then tex:Hide() end
    end
    -- The band's mouldings replace the 1 px edge.
    for _, edge in ipairs(overlay._ktOverlayEdges or {}) do
        edge:Hide()
    end
end

local function PaintMenuOverlay(menu)
    local overlay = EnsureExternalMenuOverlay(menu)
    if not overlay then return nil end
    if not IsGameMenuSkinEnabled() then
        overlay:Hide()
        return overlay
    end
    if overlay.SetFrameStrata and menu.GetFrameStrata then
        overlay:SetFrameStrata(menu:GetFrameStrata())
    end
    if overlay.SetFrameLevel and menu.GetFrameLevel then
        overlay:SetFrameLevel(max(0, (menu:GetFrameLevel() or 1) - 1))
    end
    overlay:ClearAllPoints()
    overlay:SetPoint("TOPLEFT", menu, "TOPLEFT", -2, 2)
    overlay:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", 2, -2)

    local bgR, bgG, bgB, bgA = GetBackgroundColor()
    local borderR, borderG, borderB, borderA = GetBorderColor()
    LayoutOverlayTextures(overlay, GetMenuEdgeSize())
    RecolorOverlayTextures(overlay, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA)
    if KT.Surface then
        overlay._ktOverlayBg:Hide()
        local headerShown = menu.Header and menu.Header.IsShown and menu.Header:IsShown()
        KT.Surface:Apply(overlay, "window", {
            color = { bgR, bgG, bgB, bgA }, tile = GAME_MENU_TILE,
            header = headerShown and true or false, headerHeight = MENU_HEADER_BAND,
        })
        if not overlay._ktHeaderDivider then
            local divider = overlay:CreateTexture(nil, "BACKGROUND", nil, -4)
            divider:SetColorTexture(0, 0, 0, 0.45)
            divider:SetPoint("TOPLEFT", overlay, "TOPLEFT", 1, -MENU_HEADER_BAND)
            divider:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", -1, -MENU_HEADER_BAND)
            if KT and KT.Pixel then KT.Pixel:SetHeight(divider, 1) else divider:SetHeight(1) end
            overlay._ktHeaderDivider = divider
        end
        overlay._ktHeaderDivider:SetShown(headerShown and true or false)
    end
    PaintMenuFrameArt(overlay)

    if menu.IsShown and menu:IsShown() then
        overlay:Show()
    else
        overlay:Hide()
    end
    return overlay
end

-- Hover is polled while a button's backdrop is shown: Blizzard's
-- MainMenuFrameMixin:AddButton clears OnEnter/OnLeave on every open, which
-- wipes any hook on its buttons. Repaints only when the state changes.
local function PollButtonHover(backdrop)
    local button = backdrop._ktButton
    local hovered = (button and button.IsMouseOver and button:IsMouseOver()) and true or false
    if hovered ~= backdrop._ktHovered and M and M.UpdateButtonVisual then
        M:UpdateButtonVisual(button, hovered)
    end
end

local function EnsureExternalButtonBackdrop(button)
    if not (M and button) then
        return nil
    end

    M._externalButtonBackdrops = M._externalButtonBackdrops or {}

    local backdrop = M._externalButtonBackdrops[button]
    if backdrop then
        return backdrop
    end

    backdrop = AddOverlayTextures(CreateFrame("Frame", nil, _G.UIParent))
    backdrop:EnableMouse(false)
    backdrop._ktEscapeOwnedFrame = true
    backdrop._ktButton = button
    backdrop:SetScript("OnUpdate", PollButtonHover)
    M._externalButtonBackdrops[button] = backdrop
    return backdrop
end

local function MixAccentRest(r, g, b)
    local t = BUTTON_ACCENT_REST
    return NEUTRO_BORDER[1] + (r - NEUTRO_BORDER[1]) * t,
        NEUTRO_BORDER[2] + (g - NEUTRO_BORDER[2]) * t,
        NEUTRO_BORDER[3] + (b - NEUTRO_BORDER[3]) * t
end

-- L-shaped accent brackets over the 1 px edge at the four corners of a
-- button's external backdrop (never on the secure button).
local BUTTON_CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local function PaintButtonCorners(backdrop, r, g, b)
    if not backdrop._ktCorners then
        backdrop._ktCorners = {}
        for i = 1, #BUTTON_CORNERS * 2 do
            backdrop._ktCorners[i] = backdrop:CreateTexture(nil, "OVERLAY", nil, 7)
        end
    end
    for i, point in ipairs(BUTTON_CORNERS) do
        local across, along = backdrop._ktCorners[i * 2 - 1], backdrop._ktCorners[i * 2]
        across:ClearAllPoints()
        across:SetPoint(point, backdrop, point, 0, 0)
        across:SetSize(BUTTON_CORNER_ARM, BUTTON_CORNER_THICK)
        along:ClearAllPoints()
        along:SetPoint(point, backdrop, point, 0, 0)
        along:SetSize(BUTTON_CORNER_THICK, BUTTON_CORNER_ARM - 2)
        across:SetColorTexture(r, g, b, 1)
        along:SetColorTexture(r, g, b, 1)
        across:Show()
        along:Show()
    end
end

-- Button looks (gameMenu.buttonStyle), all on KUI-owned frames: "neutro" is
-- the KUI material face with an accent edge and corner brackets; "stone" and
-- "plate" are carved faces with an accent edge (plate adds accent rivets);
-- "minimal" is the text alone over an accent underline.
local BUTTON_STYLES = { neutro = true, stone = true, plate = true, minimal = true }
local GAME_MENU_MEDIA = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\GameMenu\\"
local BUTTON_RIVET_SIZE, BUTTON_RIVET_INSET = 7, 7
local BUTTON_UNDERLINE_WIDTH, BUTTON_UNDERLINE_REST = 0.4, 0.45
local BUTTON_RIVET_OFFSETS = { TOPLEFT = { 1, -1 }, TOPRIGHT = { -1, -1 }, BOTTOMLEFT = { 1, 1 }, BOTTOMRIGHT = { -1, 1 } }

local function GetButtonStyle()
    local gameMenu = GetGameMenuConfig()
    local style = gameMenu and gameMenu.buttonStyle
    return BUTTON_STYLES[style] and style or "neutro"
end

local function PaintButtonFace(backdrop, style, state)
    local accentR, accentG, accentB = GetAccentColor()
    local edgeR, edgeG, edgeB = MixAccentRest(accentR, accentG, accentB)
    local active = state ~= "normal"
    if active then
        edgeR, edgeG, edgeB = accentR, accentG, accentB
    end
    LayoutOverlayTextures(backdrop, 1)
    RecolorOverlayTextures(backdrop, 0, 0, 0, KT.Surface and 0 or 0.96, edgeR, edgeG, edgeB, 1)

    if not backdrop._ktFace then
        backdrop._ktFace = backdrop:CreateTexture(nil, "BACKGROUND", nil, 1)
        backdrop._ktFace:SetAllPoints(backdrop)
        backdrop._ktFaceShade = backdrop:CreateTexture(nil, "BACKGROUND", nil, 2)
        backdrop._ktFaceShade:SetAllPoints(backdrop)
        backdrop._ktUnderline = backdrop:CreateTexture(nil, "OVERLAY", nil, 6)
        backdrop._ktUnderline:SetTexture(WHITE8X8)
        backdrop._ktUnderline:SetPoint("BOTTOM", backdrop, "BOTTOM", 0, 3)
        local rivet = KT.GameMenuFrameArt and KT.GameMenuFrameArt.frames.classic.pieces.rivet
        backdrop._ktRivets = {}
        for i, point in ipairs(BUTTON_CORNERS) do
            local tex = backdrop:CreateTexture(nil, "OVERLAY", nil, 7)
            tex:SetTexture(GAME_MENU_MEDIA .. "rivet_accent")
            if rivet then tex:SetTexCoord(0, rivet.r, 0, rivet.b) end
            tex:SetSize(BUTTON_RIVET_SIZE, BUTTON_RIVET_SIZE)
            local offset = BUTTON_RIVET_OFFSETS[point]
            tex:SetPoint("CENTER", backdrop, point, offset[1] * BUTTON_RIVET_INSET, offset[2] * BUTTON_RIVET_INSET)
            backdrop._ktRivets[i] = tex
        end
    end

    local surface = KT.Surface
    if style == "neutro" then
        if surface then
            surface:Apply(backdrop, "control")
            surface:SetControlState(backdrop, state)
        end
        PaintButtonCorners(backdrop, accentR, accentG, accentB)
    else
        if surface then surface:Hide(backdrop) end
        for _, corner in ipairs(backdrop._ktCorners or {}) do corner:Hide() end
    end

    local carved = style == "stone" or style == "plate"
    local shade = backdrop._ktFaceShade
    if carved then
        backdrop._ktFace:SetTexture(GAME_MENU_MEDIA .. "button_" .. style)
        backdrop._ktFace:Show()
        local tokens = surface and surface.tokens and surface.tokens.control
        if state == "hover" then
            shade:SetColorTexture(1, 1, 1, tokens and tokens.hover or 0.08)
            shade:Show()
        elseif state == "pressed" then
            shade:SetColorTexture(0, 0, 0, tokens and tokens.pressed or 0.27)
            shade:Show()
        else
            shade:Hide()
        end
    else
        backdrop._ktFace:Hide()
        shade:Hide()
    end

    for _, rivet in ipairs(backdrop._ktRivets) do
        rivet:SetVertexColor(accentR, accentG, accentB)
        rivet:SetShown(style == "plate")
    end

    local underline = backdrop._ktUnderline
    if style == "minimal" then
        for _, edge in ipairs(backdrop._ktOverlayEdges or {}) do edge:Hide() end
        underline:SetSize(max(1, (backdrop:GetWidth() or 0) * BUTTON_UNDERLINE_WIDTH), KT.Pixel and KT.Pixel.UnitSize(backdrop, 2) or 2)
        underline:SetColorTexture(edgeR, edgeG, edgeB, active and 1 or BUTTON_UNDERLINE_REST)
        underline:Show()
    else
        underline:Hide()
    end
end

HideExternalEscapeVisuals = function()
    if M and M._externalMenuOverlay then
        M._externalMenuOverlay:Hide()
    end

    if M and M._externalButtonBackdrops then
        for _, backdrop in pairs(M._externalButtonBackdrops) do
            if backdrop then
                backdrop:Hide()
            end
        end
    end
end

local function RecolorExistingKUIBorder(frame, r, g, b, a)
    if not frame then
        return
    end

    if frame._ktBorderFrame and frame._ktBorderFrame.SetColor then
        frame._ktBorderFrame:SetColor(r or 0, g or 0, b or 0, a or 1)
        frame._ktBorderFrame:Show()
    end

    if frame._ktBorders then
        for _, edge in pairs(frame._ktBorders) do
            if edge and edge.SetColorTexture then
                edge:SetColorTexture(r or 0, g or 0, b or 0, a or 1)
                edge:Show()
            end
        end
    end

    if frame._ppBorderFrame and frame._ppBorderFrame.SetColor then
        frame._ppBorderFrame:SetColor(r or 0, g or 0, b or 0, a or 1)
        frame._ppBorderFrame:Show()
    end

    if frame._ppBorders then
        for _, edge in pairs(frame._ppBorders) do
            if edge and edge.SetColorTexture then
                edge:SetColorTexture(r or 0, g or 0, b or 0, a or 1)
                edge:Show()
            end
        end
    end

    local nested = { frame.backdrop, frame.Border }
    for _, child in ipairs(nested) do
        if child then
            if child._ktBorderFrame and child._ktBorderFrame.SetColor then
                child._ktBorderFrame:SetColor(r or 0, g or 0, b or 0, a or 1)
                child._ktBorderFrame:Show()
            end

            if child._ktBorders then
                for _, edge in pairs(child._ktBorders) do
                    if edge and edge.SetColorTexture then
                        edge:SetColorTexture(r or 0, g or 0, b or 0, a or 1)
                        edge:Show()
                    end
                end
            end

            if child._ppBorderFrame and child._ppBorderFrame.SetColor then
                child._ppBorderFrame:SetColor(r or 0, g or 0, b or 0, a or 1)
                child._ppBorderFrame:Show()
            end

            if child._ppBorders then
                for _, edge in pairs(child._ppBorders) do
                    if edge and edge.SetColorTexture then
                        edge:SetColorTexture(r or 0, g or 0, b or 0, a or 1)
                        edge:Show()
                    end
                end
            end
        end
    end
end

HideKUIFrameArt = function(frame)
    if not frame then
        return
    end

    if frame._ktBackdropTexture then
        frame._ktBackdropTexture:Hide()
    end

    if frame._ktBorderFrame then
        frame._ktBorderFrame:Hide()
    end

    if frame._ktBorders then
        for _, edge in pairs(frame._ktBorders) do
            if edge and edge.Hide then
                edge:Hide()
            end
        end
    end

    if frame._ppBorderFrame then
        frame._ppBorderFrame:Hide()
    end

    if frame._ppBorders then
        for _, edge in pairs(frame._ppBorders) do
            if edge and edge.Hide then
                edge:Hide()
            end
        end
    end

    if frame._ktEscapeMenuSkin then
        if frame._ktEscapeMenuSkin.bg then
            frame._ktEscapeMenuSkin.bg:Hide()
        end
        for _, edge in ipairs(frame._ktEscapeMenuSkin.edges or {}) do
            edge:Hide()
        end
    end

    if frame._ktEscapeVisualHost then
        frame._ktEscapeVisualHost:Hide()
    end

    if frame._ktVisualHost and frame._ktVisualHost ~= frame._ktEscapeVisualHost then
        frame._ktVisualHost:Hide()
    end
end

function M:RequestForeignOverlaySuppression(menu)
    -- Never enumerate and measure anonymous UIParent children here. Foreign
    -- addons can anchor those frames to restricted Blizzard regions (notably
    -- nameplates), and even a protected GetPoint() call then raises a
    -- FrameMeasurement taint error. KUI-owned menu art is tracked explicitly
    -- in M._externalMenuOverlay / M._externalButtonBackdrops and is styled or
    -- hidden through those references, so no global overlay sweep is needed.
end

local function GetVisibleButtonMetrics(button)
    if not button then
        return 0, 0
    end

    local buttonLeft = button.GetLeft and button:GetLeft() or nil
    local buttonRight = button.GetRight and button:GetRight() or nil
    local buttonTop = button.GetTop and button:GetTop() or nil
    local buttonBottom = button.GetBottom and button:GetBottom() or nil

    local visualLeft, visualRight = nil, nil
    local visualTop, visualBottom = nil, nil

    local function Consider(region)
        if not (region and region.IsShown and region:IsShown()) then
            return
        end

        local left = region.GetLeft and region:GetLeft() or nil
        local right = region.GetRight and region:GetRight() or nil
        local top = region.GetTop and region:GetTop() or nil
        local bottom = region.GetBottom and region:GetBottom() or nil

        if left and (not visualLeft or left < visualLeft) then
            visualLeft = left
        end
        if right and (not visualRight or right > visualRight) then
            visualRight = right
        end
        if top and (not visualTop or top > visualTop) then
            visualTop = top
        end
        if bottom and (not visualBottom or bottom < visualBottom) then
            visualBottom = bottom
        end
    end

    Consider(button.Left)
    Consider(button.Middle)
    Consider(button.Right)
    Consider(button.GetNormalTexture and button:GetNormalTexture() or nil)

    local width = 0
    local height = 0

    if buttonLeft and buttonRight and visualLeft and visualRight then
        width = max(0, floor((visualRight - visualLeft) + 0.5))
    end
    if buttonTop and buttonBottom and visualTop and visualBottom then
        height = max(0, floor((visualTop - visualBottom) + 0.5))
    end

    return width, height
end

local function LockHiddenRegion(region)
    if not region then return end

    region:SetAlpha(0)
    if region.Hide then
        region:Hide()
    end

    if region.Show and not region._ktEscapeMenuHidden then
        hooksecurefunc(region, "Show", function(self)
            self:SetAlpha(0)
            self:Hide()
        end)
        region._ktEscapeMenuHidden = true
    end
end

local function IsRegionWithinMenuBounds(region, menu, tolerance)
    if not (region and menu) then
        return false
    end

    tolerance = tonumber(tolerance) or MENU_HEALTH_TOLERANCE

    local menuLeft = menu.GetLeft and menu:GetLeft() or nil
    local menuRight = menu.GetRight and menu:GetRight() or nil
    local menuTop = menu.GetTop and menu:GetTop() or nil
    local menuBottom = menu.GetBottom and menu:GetBottom() or nil
    local regionLeft = region.GetLeft and region:GetLeft() or nil
    local regionRight = region.GetRight and region:GetRight() or nil
    local regionTop = region.GetTop and region:GetTop() or nil
    local regionBottom = region.GetBottom and region:GetBottom() or nil

    if not (menuLeft and menuRight and menuTop and menuBottom and regionLeft and regionRight and regionTop and regionBottom) then
        return false
    end

    return regionLeft >= (menuLeft - tolerance)
        and regionRight <= (menuRight + tolerance)
        and regionTop <= (menuTop + tolerance)
        and regionBottom >= (menuBottom - tolerance)
end

local function GetAllMenuChildren(menu)
    local out = {}
    local seen = {}

    local function AddChild(child)
        if not child or seen[child] then
            return
        end
        seen[child] = true
        out[#out + 1] = child
    end

    local function AddDescendants(frame, depth)
        if not frame or depth <= 0 or not frame.GetChildren then
            return
        end

        for _, child in ipairs({ frame:GetChildren() }) do
            AddChild(child)
            AddDescendants(child, depth - 1)
        end
    end

    if menu.GetLayoutChildren then
        for _, child in ipairs(menu:GetLayoutChildren()) do
            AddChild(child)
            AddDescendants(child, 3)
        end
    end

    for _, child in ipairs({ menu:GetChildren() }) do
        AddChild(child)
        AddDescendants(child, 3)
    end

    return out
end

local function IsMenuDescendant(frame, menu)
    if not (frame and menu and frame.GetParent) then
        return false
    end

    local current = frame
    while current do
        if current == menu then
            return true
        end
        current = current.GetParent and current:GetParent() or nil
    end

    return false
end

local function IsTextButton(button)
    if not (button and button.IsObjectType and button:IsObjectType("Button")) then
        return false
    end

    if not button.GetText then
        return false
    end

    local text = button:GetText()
    return type(text) == "string" and text ~= ""
end

local function NormalizeButtonText(text)
    if type(text) ~= "string" then
        return nil
    end

    local normalized = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if normalized == "" then
        return nil
    end

    return strlower(normalized)
end

local function GetCustomButtonSemanticKey(button)
    if not button then
        return nil
    end

    local name = button.GetName and button:GetName()
    if name and CUSTOM_MENU_NAME_KEYS[name] then
        return CUSTOM_MENU_NAME_KEYS[name]
    end

    local text = button.GetText and button:GetText()
    local normalized = NormalizeButtonText(text)
    if normalized then
        return CUSTOM_MENU_TEXT_KEYS[normalized]
    end

    return nil
end

local function IsPrimaryGameMenuButton(button, menu)
    if not (button and menu) then
        return false
    end

    if button._ktEscapeMenuCustom then
        return true
    end

    if not IsTextButton(button) then
        return false
    end

    if not IsMenuDescendant(button, menu) then
        return false
    end

    local name = button.GetName and button:GetName() or nil
    if type(name) == "string" and name:match("^GameMenuButton") then
        return true
    end

    if tonumber(button.layoutIndex or button._ktMenuOrder) then
        return true
    end

    return false
end

local function RemoveCollectedButton(buttons, target)
    for i = #buttons, 1, -1 do
        if buttons[i] == target then
            remove(buttons, i)
            return
        end
    end
end

function M:CollectVisibleButtons(includeCustom)
    local menu = _G.GameMenuFrame
    if not menu then
        return {}
    end

    local out = {}
    local seenCustom = {}
    for _, child in ipairs(GetAllMenuChildren(menu)) do
        if child and child:IsShown() and IsPrimaryGameMenuButton(child, menu) then
            if includeCustom or not child._ktEscapeMenuCustom then
                local semanticKey = GetCustomButtonSemanticKey(child)
                if semanticKey then
                    local canonical = self.buttons and self.buttons[semanticKey]
                    local existing = seenCustom[semanticKey]

                    if canonical and child ~= canonical then
                        child:Hide()
                    elseif existing and existing ~= child then
                        if canonical and child == canonical then
                            existing:Hide()
                            RemoveCollectedButton(out, existing)
                            seenCustom[semanticKey] = child
                            out[#out + 1] = child
                        else
                            child:Hide()
                        end
                    else
                        seenCustom[semanticKey] = child
                        out[#out + 1] = child
                    end
                else
                    out[#out + 1] = child
                end
            end
        end
    end

    sort(out, function(a, b)
        local aIndex = tonumber(a.layoutIndex or a._ktMenuOrder) or math.huge
        local bIndex = tonumber(b.layoutIndex or b._ktMenuOrder) or math.huge
        if aIndex ~= bIndex then
            return aIndex < bIndex
        end

        local aName = a:GetName() or a:GetText() or ""
        local bName = b:GetName() or b:GetText() or ""
        return aName < bName
    end)

    return out
end

function M:RefreshVisibleButtonSkins(includeCustom)
    local buttons = self:CollectVisibleButtons(includeCustom ~= false)
    for _, button in ipairs(buttons) do
        if button then
            self:StyleButton(button)
        end
    end
end

function M:GetReferenceButtonSize(buttons)
    local width = 0
    local height = 0
    local visualWidth = 0
    local visualHeight = 0

    for _, button in ipairs(buttons) do
        width = max(width, button:GetWidth() or 0)
        height = max(height, button:GetHeight() or 0)

        if not button._ktEscapeMenuCustom then
            local buttonVisualWidth, buttonVisualHeight = GetVisibleButtonMetrics(button)
            visualWidth = max(visualWidth, buttonVisualWidth or 0)
            visualHeight = max(visualHeight, buttonVisualHeight or 0)
        end
    end

    if width <= 0 then
        width = FALLBACK_BUTTON_WIDTH
    end

    if height <= 0 then
        height = FALLBACK_BUTTON_HEIGHT
    end

    self._referenceButtonWidth = width
    self._referenceButtonHeight = height
    self._referenceVisualButtonWidth = visualWidth > 0 and visualWidth or max(120, width - 36)
    self._referenceVisualButtonHeight = visualHeight > 0 and visualHeight or max(20, height - 8)

    return width, height
end

function M:HideNativeMenuArt(menu)
    if not menu then return end

    LockHiddenRegion(menu.NineSlice)
    LockHiddenRegion(menu.Border)
end

function M:StyleMenuFrame()
    local menu = _G.GameMenuFrame
    if not menu then return end

    if not IsGameMenuSkinEnabled() then
        HideExternalEscapeVisuals()
        HideKUIFrameArt(menu)
        return
    end

    if ShouldUseNativeGameMenuPresentation() then
        HideExternalEscapeVisuals()
        HideKUIFrameArt(menu)
        return
    end

    self:HideNativeMenuArt(menu)
    DisableKUIMoveGameMenuHandling()
    NormalizeGameMenuScale(menu)
    EnsureGameMenuDraggable(menu)

    local bgR, bgG, bgB, bgA = GetBackgroundColor()
    local accentR, accentG, accentB = GetAccentColor()
    local borderR, borderG, borderB, borderA = GetBorderColor()

    HideKUIFrameArt(menu)
    if menu.SetBackdropColor then
        pcall(menu.SetBackdropColor, menu, 0, 0, 0, 0)
    end
    if menu.SetBackdropBorderColor then
        pcall(menu.SetBackdropBorderColor, menu, 0, 0, 0, 0)
    end

    PaintMenuOverlay(menu)

    if menu.IsShown and menu:IsShown() then
        self:RequestForeignOverlaySuppression(menu)
    end

    if menu.Header then
        for _, region in ipairs({ menu.Header:GetRegions() }) do
            if region and region.IsObjectType and region:IsObjectType("Texture") then
                region:SetAlpha(0)
            end
        end

        local title = menu.Header.Text or (menu.Header.GetFontString and menu.Header:GetFontString())
        if title then
            title:SetFont(CurrentFontPath(), 15, "OUTLINE")
            title:SetTextColor(accentR, accentG, accentB, 1)
            title:SetShadowColor(0, 0, 0, 0.85)
            title:SetShadowOffset(1, -1)
        end
    end
end

function M:EnsureButtonFont(button, text)
    if not button then return end

    if not IsGameMenuSkinEnabled() then
        -- The button template brings its own fonts (Blizzard's menu buttons
        -- use large ones): only the label is set here.
        if text and button.SetText then
            button:SetText(text)
        end

        return
    end

    local fontString = button.GetFontString and button:GetFontString()
    if not fontString then
        fontString = button:CreateFontString(nil, "OVERLAY")
        fontString:SetPoint("CENTER")
        fontString:SetJustifyH("CENTER")
        fontString:SetJustifyV("MIDDLE")
        button:SetFontString(fontString)
    end

    fontString:SetFont(CurrentFontPath(), 13, "OUTLINE")
    fontString:SetTextColor(1, 1, 1, 1)
    fontString:SetShadowColor(0, 0, 0, 0.85)
    fontString:SetShadowOffset(1, -1)
    fontString:SetJustifyH("CENTER")
    fontString:SetJustifyV("MIDDLE")

    local resolvedText = text
    if not resolvedText and button.GetText then
        resolvedText = button:GetText()
    end

    if resolvedText then
        if button.SetText then
            button:SetText(resolvedText)
        end
        fontString:SetText(resolvedText)
    end
end

function M:HideNativeButtonArt(button)
    if not button then return end

    local artKeys = {
        "backdrop",
        "Left",
        "Middle",
        "Right",
        "LeftDisabled",
        "MiddleDisabled",
        "RightDisabled",
        "Border",
        "NineSlice",
        "NormalTexture",
        "PushedTexture",
        "DisabledTexture",
        "HighlightTexture",
    }

    for _, key in ipairs(artKeys) do
        local region = button[key]
        if type(region) ~= "function" then
            LockHiddenRegion(region)
        end
    end

    if button.backdrop and button.backdrop.SetBackdropBorderColor then
        button.backdrop:SetBackdropBorderColor(0, 0, 0, 0)
    end
    if button.backdrop and button.backdrop.SetBackdropColor then
        button.backdrop:SetBackdropColor(0, 0, 0, 0)
    end
    if button.backdrop then
        HideKUIFrameArt(button.backdrop)
    end

    if button.SetNormalTexture then
        button:SetNormalTexture("")
    end
    if button.SetHighlightTexture then
        button:SetHighlightTexture("")
    end
    if button.SetPushedTexture then
        button:SetPushedTexture("")
    end
    if button.SetDisabledTexture then
        button:SetDisabledTexture("")
    end

    for _, region in ipairs({ button:GetRegions() }) do
        if region and region.IsObjectType and region:IsObjectType("Texture") and not region._ktEscapeOwned then
            region:SetAlpha(0)
            if region.Hide then
                region:Hide()
            end
        end
    end

end

function M:UpdateButtonVisual(button, hovered)
    if not button then return end

    local menu = _G.GameMenuFrame
    local visualHost = EnsureEscapeVisualHost(button)
    local externalBackdrop = EnsureExternalButtonBackdrop(button)
    local hoverOverlay = nil
    if visualHost then
        if visualHost.SetFrameLevel and button.GetFrameLevel then
            visualHost:SetFrameLevel(max(0, (button:GetFrameLevel() or 1) - 1))
        end
        visualHost:Show()
        if not button._ktVisualHoverOverlay then
            hoverOverlay = visualHost:CreateTexture(nil, "ARTWORK", nil, 1)
            hoverOverlay:SetAllPoints()
            hoverOverlay:SetColorTexture(1, 1, 1, 0)
            hoverOverlay._ktEscapeOwned = true
            button._ktVisualHoverOverlay = hoverOverlay
        else
            hoverOverlay = button._ktVisualHoverOverlay
        end
    end

    if ShouldUseNativeGameMenuPresentation() then
        if externalBackdrop then
            externalBackdrop:Hide()
        end
        HideKUIFrameArt(button)
        if visualHost then
            HideKUIFrameArt(visualHost)
            visualHost:Hide()
        end
        if button._ktHoverOverlay then
            button._ktHoverOverlay:SetColorTexture(1, 1, 1, 0)
        end
        if hoverOverlay then
            hoverOverlay:SetColorTexture(1, 1, 1, 0)
        end
        return
    end

    if not IsGameMenuSkinEnabled() then
        if externalBackdrop then externalBackdrop:Hide() end
        HideKUIFrameArt(button)
        if visualHost then
            HideKUIFrameArt(visualHost)
            visualHost:Hide()
        end
        if button._ktHoverOverlay then
            button._ktHoverOverlay:SetColorTexture(1, 1, 1, 0)
        end
        if hoverOverlay then
            hoverOverlay:SetColorTexture(1, 1, 1, 0)
        end
        return
    end

    self:EnsureButtonFont(button)

    local pressed = M._pressedButtons and M._pressedButtons[button]
    local active = hovered or pressed
    local fontString = button.GetFontString and button:GetFontString()
    if fontString then
        if button.IsEnabled and not button:IsEnabled() then
            fontString:SetTextColor(0.55, 0.55, 0.60, 1)
        elseif active then
            fontString:SetTextColor(1, 1, 1, 1)
        else
            fontString:SetTextColor(0.886, 0.863, 0.831, 1)
        end
    end

    HideKUIFrameArt(button)
    if button.SetBackdropColor then
        pcall(button.SetBackdropColor, button, 0, 0, 0, 0)
    end
    if button.SetBackdropBorderColor then
        pcall(button.SetBackdropBorderColor, button, 0, 0, 0, 0)
    end

    local buttonVisible = (button.IsShown and button:IsShown()) and (menu and menu.IsShown and menu:IsShown())
    if not buttonVisible then
        if externalBackdrop then externalBackdrop:Hide() end
        if visualHost then
            visualHost:Hide()
        end
        local hiddenOverlay = button._ktHoverOverlay
        if hiddenOverlay then
            hiddenOverlay:SetColorTexture(1, 1, 1, 0)
        end
        if hoverOverlay then
            hoverOverlay:SetColorTexture(1, 1, 1, 0)
        end
        return
    end

    if visualHost then
        HideKUIFrameArt(visualHost)
        visualHost:Hide()
        if hoverOverlay then
            hoverOverlay:SetColorTexture(1, 1, 1, hovered and 0.05 or 0)
        end
    end

    if externalBackdrop then
        externalBackdrop._ktHovered = hovered and true or false
        if externalBackdrop.SetFrameStrata and button.GetFrameStrata then
            externalBackdrop:SetFrameStrata(button:GetFrameStrata())
        end
        if externalBackdrop.SetFrameLevel and button.GetFrameLevel then
            externalBackdrop:SetFrameLevel(max(0, (button:GetFrameLevel() or 1) - 1))
        end
        externalBackdrop:ClearAllPoints()
        externalBackdrop:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
        externalBackdrop:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
        PaintButtonFace(externalBackdrop, GetButtonStyle(), pressed and "pressed" or hovered and "hover" or "normal")
        externalBackdrop:Show()
    end

    if fontString then
        fontString:ClearAllPoints()
        fontString:SetPoint("CENTER", button, "CENTER", 0, 0)
        fontString:SetWidth(max((button:GetWidth() or FALLBACK_BUTTON_WIDTH) - 10, 1))
        fontString:SetHeight(button:GetHeight() or FALLBACK_BUTTON_HEIGHT)
    end

    local overlayKey = "_ktHoverOverlay"
    if not button[overlayKey] then
        local overlay = button:CreateTexture(nil, "HIGHLIGHT", nil, 0)
        overlay:SetAllPoints()
        overlay:SetColorTexture(1, 1, 1, 0)
        overlay._ktEscapeOwned = true
        button[overlayKey] = overlay
    end

    button[overlayKey]:SetColorTexture(1, 1, 1, 0)
end

-- A miniature Game Menu for the Enhancements page: the window material, the
-- frame art and crest, and sample buttons in the chosen order and look with
-- live hover. preview:Refresh() repaints it after a setting changes.
local PREVIEW_BUTTON_WIDTH, PREVIEW_BUTTON_HEIGHT = 180, 28
local PREVIEW_TOP_ROOM, PREVIEW_BOTTOM_ROOM, PREVIEW_SIDE_ROOM = 80, 28, 40

function M:CreatePreview(parent)
    local preview = CreateFrame("Frame", nil, parent)
    local menu = AddOverlayTextures(CreateFrame("Frame", nil, preview))
    menu:SetPoint("TOP", preview, "TOP", 0, -PREVIEW_TOP_ROOM)
    local title = menu:CreateFontString(nil, "OVERLAY")
    title:SetPoint("TOP", menu, "TOP", 0, -16)

    local function Sample(label, custom)
        local sample = AddOverlayTextures(CreateFrame("Frame", nil, menu))
        sample._ktEscapeMenuCustom = custom
        sample.label = label
        sample.GetText = function(self) return self.label end
        sample.text = sample:CreateFontString(nil, "OVERLAY")
        sample.text:SetPoint("CENTER", sample, "CENTER", 0, 0)
        sample:EnableMouse(true)
        sample:SetScript("OnEnter", function(self)
            self.text:SetTextColor(1, 1, 1, 1)
            PaintButtonFace(self, GetButtonStyle(), "hover")
        end)
        sample:SetScript("OnLeave", function(self)
            self.text:SetTextColor(0.886, 0.863, 0.831, 1)
            PaintButtonFace(self, GetButtonStyle(), "normal")
        end)
        return sample
    end
    local standard = {
        Sample(_G.GAMEMENU_OPTIONS or "Options"),
        Sample(_G.ADDONS or "AddOns"),
        Sample(_G.EXIT_GAME or "Exit Game"),
    }
    local custom = { config = Sample(Loc("KullThranUI"), true), unlock = Sample(Loc("KUI Unlock Mode"), true) }

    function preview:Refresh()
        local position, order = GetKUIButtonLayout()
        local shown = {}
        for _, key in ipairs(order) do
            custom[key]:SetShown(IsKUIButtonEnabled(key))
            if IsKUIButtonEnabled(key) then
                shown[#shown + 1] = custom[key]
            end
        end
        local ordered = MergeMenuButtons(standard, shown, position)
        local width = PREVIEW_BUTTON_WIDTH + PANEL_INSET * 2 + 4
        local height = 4 + TOP_OFFSET_WITH_HEADER + #ordered * PREVIEW_BUTTON_HEIGHT + (#ordered - 1) * BUTTON_GAP + BOTTOM_PAD
        menu:SetSize(width, height)
        -- Sized for every sample shown, so hiding a KUI button never moves
        -- what sits below the preview.
        local most = #standard + 2
        local tallest = 4 + TOP_OFFSET_WITH_HEADER + most * PREVIEW_BUTTON_HEIGHT + (most - 1) * BUTTON_GAP + BOTTOM_PAD
        self:SetSize(width + PREVIEW_SIDE_ROOM * 2, tallest + PREVIEW_TOP_ROOM + PREVIEW_BOTTOM_ROOM)

        local bgR, bgG, bgB, bgA = GetBackgroundColor()
        local borderR, borderG, borderB, borderA = GetBorderColor()
        LayoutOverlayTextures(menu, GetMenuEdgeSize())
        RecolorOverlayTextures(menu, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA)
        if KT.Surface then
            menu._ktOverlayBg:Hide()
            KT.Surface:Apply(menu, "window", {
                color = { bgR, bgG, bgB, bgA }, tile = GAME_MENU_TILE,
                header = true, headerHeight = MENU_HEADER_BAND,
            })
        end
        PaintMenuFrameArt(menu)

        local accentR, accentG, accentB = GetAccentColor()
        title:SetFont(CurrentFontPath(), 15, "OUTLINE")
        title:SetTextColor(accentR, accentG, accentB, 1)
        title:SetText(_G.MAINMENU_BUTTON or "Game Menu")

        local style = GetButtonStyle()
        for index, sample in ipairs(ordered) do
            sample:ClearAllPoints()
            sample:SetSize(PREVIEW_BUTTON_WIDTH, PREVIEW_BUTTON_HEIGHT)
            sample:SetPoint("TOP", menu, "TOP", 0, -(2 + TOP_OFFSET_WITH_HEADER + (index - 1) * (PREVIEW_BUTTON_HEIGHT + BUTTON_GAP)))
            sample.text:SetFont(CurrentFontPath(), 13, "OUTLINE")
            sample.text:SetText(sample.label)
            local hovered = sample:IsMouseOver()
            sample.text:SetTextColor(hovered and 1 or 0.886, hovered and 1 or 0.863, hovered and 1 or 0.831, 1)
            PaintButtonFace(sample, style, hovered and "hover" or "normal")
        end
    end

    preview:SetScript("OnShow", function(self) self:Refresh() end)
    preview:Refresh()
    return preview
end

function M:StyleButton(button, text)
    if not button then return end

    if ShouldUseNativeGameMenuPresentation() then
        if text and button.SetText then
            button:SetText(text)
        end

        if button.SetNormalFontObject and GameFontNormal then
            button:SetNormalFontObject(GameFontNormal)
        end
        if button.SetHighlightFontObject and GameFontHighlight then
            button:SetHighlightFontObject(GameFontHighlight)
        end
        if button.SetDisabledFontObject and GameFontDisable then
            button:SetDisabledFontObject(GameFontDisable)
        end

        local fontString = button.GetFontString and button:GetFontString()
        if fontString and fontString.SetFontObject and GameFontNormal then
            fontString:SetFontObject(GameFontNormal)
        end

        local externalBackdrop = EnsureExternalButtonBackdrop(button)
        if externalBackdrop then
            externalBackdrop:Hide()
        end
        HideKUIFrameArt(button)
        if button._ktVisualHost then
            HideKUIFrameArt(button._ktVisualHost)
            button._ktVisualHost:Hide()
        end
        return
    end

    self:EnsureButtonFont(button, text)

    if IsGameMenuSkinEnabled() then
        self:HideNativeButtonArt(button)
    else
        HideKUIFrameArt(button)
        if button._ktVisualHost then
            HideKUIFrameArt(button._ktVisualHost)
            button._ktVisualHost:Hide()
        end
    end

    if not button._ktEscapeMenuStyled then
        button:HookScript("OnShow", function(btn)
            if M and M.UpdateButtonVisual then
                M:UpdateButtonVisual(btn, false)
            end
        end)
        -- Press feedback; the state lives in M._pressedButtons, not on the
        -- (secure) button.
        button:HookScript("OnMouseDown", function(btn)
            if M and M.UpdateButtonVisual then
                M._pressedButtons[btn] = true
                M:UpdateButtonVisual(btn, true)
            end
        end)
        button:HookScript("OnMouseUp", function(btn)
            if M and M.UpdateButtonVisual then
                M._pressedButtons[btn] = nil
                M:UpdateButtonVisual(btn, btn.IsMouseOver and btn:IsMouseOver() or false)
            end
        end)
        button:HookScript("OnHide", function(btn)
            if M and M._pressedButtons then M._pressedButtons[btn] = nil end
            local visualHost = btn._ktEscapeVisualHost or btn._ktVisualHost
            if visualHost then
                visualHost:Hide()
            end
            local externalBackdrop = M and M._externalButtonBackdrops and M._externalButtonBackdrops[btn]
            if externalBackdrop then
                externalBackdrop:Hide()
            end
            if btn._ktHoverOverlay then
                btn._ktHoverOverlay:SetColorTexture(1, 1, 1, 0)
            end
        end)
        button._ktEscapeMenuStyled = true
    end

    self:UpdateButtonVisual(button, false)
end

function M:StabilizeCustomButtons()
    if ShouldUseNativeGameMenuPresentation() then
        HideCustomGameMenuButtons()
        return
    end

    if not self.buttons then return end

    -- Blizzard's layout sizes and places the KUI buttons without the skin.
    if UsesBlizzardMenuLayout() then
        return
    end

    local width = self._referenceButtonWidth or FALLBACK_BUTTON_WIDTH
    local height = self._referenceButtonHeight or FALLBACK_BUTTON_HEIGHT

    for _, button in pairs(self.buttons) do
        if button then
            button:SetSize(width, height)
            self:StyleButton(button)
        end
    end
end

function M:EnsureButtons()
    local menu = _G.GameMenuFrame
    if not menu then return end

    self.buttons = self.buttons or {}

    if ShouldUseNativeGameMenuPresentation() then
        HideCustomGameMenuButtons()
        return
    end

    local definitions = {
        {
            key = "config",
            name = "GameMenuButtonKullThranUI",
            text = "KullThranUI",
            onClick = function()
                CloseGameMenu()
                OpenConfigMenu()
            end,
        },
        {
            key = "unlock",
            name = "GameMenuButtonKUIUnlockMode",
            text = "KUI Unlock Mode",
            onClick = function()
                CloseGameMenu()
                ToggleUnlockMode()
            end,
        },
    }

    local nativeLayout = UsesBlizzardMenuLayout()
    local nativeWidth, nativeHeight = self:GetNativeButtonSize(menu)

    for _, definition in ipairs(definitions) do
        local button = _G[definition.name]
        if not button then
            button = CreateFrame("Button", definition.name, menu, GetKUIButtonTemplate(menu))
        elseif button:GetParent() ~= menu then
            button:SetParent(menu)
        end

        button._ktEscapeMenuCustom = true
        button._ktEscapeMenuKey = definition.key
        -- With the skin CompactLayout places the KUI buttons; without it they
        -- are children of Blizzard's vertical layout like its own buttons.
        button.ignoreInLayout = not nativeLayout
        if nativeLayout then
            button:SetSize(nativeWidth, nativeHeight)
        else
            button:SetSize(self._referenceButtonWidth or FALLBACK_BUTTON_WIDTH, self._referenceButtonHeight or FALLBACK_BUTTON_HEIGHT)
        end
        button:SetScript("OnClick", definition.onClick)
        button:SetShown(IsKUIButtonEnabled(definition.key))

        self:StyleButton(button, Loc(definition.text))
        self.buttons[definition.key] = button
    end

    if nativeLayout then
        self:PlaceNativeCustomButtons()
    end
end

-- Size of Blizzard's own menu buttons (menu.buttons is the list
-- GameMenuFrameMixin:InitButtons fills); the template size before the
-- first show.
function M:GetNativeButtonSize(menu)
    local list = menu and menu.buttons
    if type(list) == "table" then
        for _, button in ipairs(list) do
            local width = button and button.GetWidth and button:GetWidth() or 0
            local height = button and button.GetHeight and button:GetHeight() or 0
            if width > 0 and height > 0 then
                return width, height
            end
        end
    end
    return NATIVE_BUTTON_WIDTH, NATIVE_BUTTON_HEIGHT
end

-- Gives the KUI buttons layout indices between Blizzard's (whole numbers
-- from 1) at the chosen position. At the top or bottom they form a section
-- of their own, with Blizzard's section gap; after Options they join that
-- section.
function M:PlaceNativeCustomButtons()
    if not self.buttons then return end

    local position, order = GetKUIButtonLayout()
    local standard = self:CollectVisibleButtons(false)

    local base
    if position == "top" then
        local first = standard[1]
        base = (tonumber(first and first.layoutIndex) or 1) - 1
    elseif position == "afterOptions" then
        local anchor = standard[1]
        for _, button in ipairs(standard) do
            if button.GetText and button:GetText() == _G.GAMEMENU_OPTIONS then
                anchor = button
                break
            end
        end
        base = tonumber(anchor and anchor.layoutIndex) or 0
    else
        local last = standard[#standard]
        -- Before the first show there are no Blizzard buttons yet: stay last.
        base = tonumber(last and last.layoutIndex) or 1000
    end

    local shown = {}
    for _, key in ipairs(order) do
        local button = self.buttons[key]
        if button then
            button.topPadding = nil
            button.bottomPadding = nil
            if button:IsShown() then
                shown[#shown + 1] = button
            end
        end
    end

    for index, button in ipairs(shown) do
        button.layoutIndex = base + index * 0.1
        button._ktMenuOrder = button.layoutIndex
    end

    if #shown > 0 then
        if position == "top" then
            shown[#shown].bottomPadding = NATIVE_SECTION_SPACING
        elseif position ~= "afterOptions" then
            shown[1].topPadding = NATIVE_SECTION_SPACING
        end
    end
end

function M:UpdateCustomButtonOrder()
    if not self.buttons then return end

    local standardButtons = self:CollectVisibleButtons(false)
    local baseOrder = #standardButtons

    if #standardButtons > 0 then
        local lastButton = standardButtons[#standardButtons]
        baseOrder = tonumber(lastButton.layoutIndex or lastButton._ktMenuOrder) or baseOrder
    end

    if self.buttons.config then
        self.buttons.config._ktMenuOrder = baseOrder + 0.1
        self.buttons.config.layoutIndex = baseOrder + 0.1
    end

    if self.buttons.unlock then
        self.buttons.unlock._ktMenuOrder = baseOrder + 0.2
        self.buttons.unlock.layoutIndex = baseOrder + 0.2
    end
end

-- The shown KUI buttons, in the chosen order.
function M:CollectCustomButtons()
    local _, order = GetKUIButtonLayout()
    local out = {}
    for _, key in ipairs(order) do
        local button = self.buttons and self.buttons[key]
        if button and button:IsShown() then
            out[#out + 1] = button
        end
    end
    return out
end

function M:CompactLayout()
    local menu = _G.GameMenuFrame
    if not menu then return end

    local standardButtons = self:CollectVisibleButtons(false)
    local position = GetKUIButtonLayout()
    local buttons = MergeMenuButtons(standardButtons, self:CollectCustomButtons(), position)

    if #buttons == 0 then
        HideExternalEscapeVisuals()
        return
    end

    HideExternalEscapeVisuals()

    local buttonWidth, buttonHeight = self:GetReferenceButtonSize(buttons)
    local menuWidth = max(buttonWidth + (PANEL_INSET * 2), 212)
    menu:SetWidth(menuWidth)

    local headerShown = menu.Header and menu.Header:IsShown()
    if headerShown then
        menu.Header:ClearAllPoints()
        menu.Header:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -10)
        menu.Header:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -8, -10)
        menu.Header:SetHeight(20)
    end

    local topOffset = headerShown and TOP_OFFSET_WITH_HEADER or TOP_OFFSET_NO_HEADER
    local previous

    for _, button in ipairs(buttons) do
        self:StyleButton(button)
        button:SetSize(buttonWidth, buttonHeight)
        button:ClearAllPoints()

        if previous then
            button:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -BUTTON_GAP)
            button:SetPoint("TOPRIGHT", previous, "BOTTOMRIGHT", 0, -BUTTON_GAP)
        else
            button:SetPoint("TOPLEFT", menu, "TOPLEFT", PANEL_INSET, -topOffset)
            button:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -PANEL_INSET, -topOffset)
        end

        previous = button
    end

    local totalHeight = topOffset + (#buttons * buttonHeight) + ((#buttons - 1) * BUTTON_GAP) + BOTTOM_PAD
    local menuTop = menu.GetTop and menu:GetTop() or nil
    local lastBottom = previous and previous.GetBottom and previous:GetBottom() or nil
    if menuTop and lastBottom then
        totalHeight = max(totalHeight, floor((menuTop - lastBottom) + BOTTOM_PAD + 0.5))
    end
    menu:SetHeight(totalHeight)
    PaintMenuOverlay(menu)
end

function M:LayoutSafeModeCustomButtons()
    local menu = _G.GameMenuFrame
    if not (menu and self.buttons) then
        return
    end

    local standardButtons = self:CollectVisibleButtons(false)
    local customButtons = self:CollectCustomButtons()

    if #customButtons == 0 then
        return
    end

    local buttonWidth = self._referenceButtonWidth or FALLBACK_BUTTON_WIDTH
    local buttonHeight = self._referenceButtonHeight or FALLBACK_BUTTON_HEIGHT
    local topOffset = (menu.Header and menu.Header:IsShown()) and TOP_OFFSET_WITH_HEADER or TOP_OFFSET_NO_HEADER
    local position = GetKUIButtonLayout()
    local ordered = MergeMenuButtons(standardButtons, customButtons, position)

    -- Re-anchor the KUI buttons and any Blizzard button right below one, in
    -- the same order CompactLayout uses.
    for index, button in ipairs(ordered) do
        local previous = ordered[index - 1]
        if button._ktEscapeMenuCustom or (previous and previous._ktEscapeMenuCustom) then
            if button._ktEscapeMenuCustom then
                button:SetSize(buttonWidth, buttonHeight)
            end
            button:ClearAllPoints()
            if previous then
                button:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -BUTTON_GAP)
                button:SetPoint("TOPRIGHT", previous, "BOTTOMRIGHT", 0, -BUTTON_GAP)
            else
                button:SetPoint("TOPLEFT", menu, "TOPLEFT", PANEL_INSET, -topOffset)
                button:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -PANEL_INSET, -topOffset)
            end
            if button._ktEscapeMenuCustom then
                self:StyleButton(button)
            end
        end
    end

    local lastButton = ordered[#ordered]
    local menuTop = menu.GetTop and menu:GetTop() or nil
    local lastBottom = lastButton and lastButton.GetBottom and lastButton:GetBottom() or nil
    if menuTop and lastBottom then
        local requiredHeight = max(menu:GetHeight() or 0, floor((menuTop - lastBottom) + BOTTOM_PAD + 0.5))
        menu:SetHeight(requiredHeight)
    end
end

function M:IsCustomMenuHealthy(menu)
    menu = menu or _G.GameMenuFrame
    if not menu or not menu.IsShown or not menu:IsShown() then
        return true
    end

    if ShouldUseNativeGameMenuPresentation() or not IsGameMenuSkinEnabled() then
        return true
    end

    if not (self.buttons and self.buttons.config and self.buttons.unlock) then
        return false
    end

    for _, key in ipairs({ "config", "unlock" }) do
        if IsKUIButtonEnabled(key) then
            local button = self.buttons[key]
            if not (button and button.IsShown and button:IsShown()) then
                return false
            end
            if not IsRegionWithinMenuBounds(button, menu) then
                return false
            end
        end
    end

    local visibleButtons = self:CollectVisibleButtons(true)
    local visibleCount = 0
    for _, button in ipairs(visibleButtons) do
        if button and button.IsShown and button:IsShown() then
            visibleCount = visibleCount + 1
            if not IsRegionWithinMenuBounds(button, menu) then
                return false
            end

            local backdrop = self._externalButtonBackdrops and self._externalButtonBackdrops[button]
            if not (backdrop and backdrop.IsShown and backdrop:IsShown()) then
                return false
            end
        end
    end

    return visibleCount > 0
end

function M:ScheduleMenuHealthCheck(delay, reason)
    local menu = _G.GameMenuFrame
    if not (menu and menu.IsShown and menu:IsShown()) then
        return
    end

    if ShouldUseNativeGameMenuPresentation() or not IsGameMenuSkinEnabled() then
        return
    end

    local token = self._menuHealthToken
    C_Timer.After(delay, function()
        if not (M and M.IsCustomMenuHealthy and M.RefreshLayout) then
            return
        end
        if token ~= M._menuHealthToken then
            return
        end

        local currentMenu = _G.GameMenuFrame
        if not (currentMenu and currentMenu.IsShown and currentMenu:IsShown()) then
            return
        end
        if M._refreshing or M._refreshPending or M._holdMenuHidden then
            return
        end
        if InCombatLockdown and InCombatLockdown() then
            return
        end

        if not M:IsCustomMenuHealthy(currentMenu) then
            DebugEscapeMenu(Loc("Health check rebuild: %s"), tostring(reason or "unknown"))
            M:RefreshLayout()
            M:StabilizeCustomButtons()
        end
    end)
end

function M:ArmMenuHealthChecks(reason)
    if ShouldUseNativeGameMenuPresentation() or not IsGameMenuSkinEnabled() then
        return
    end

    self:ScheduleMenuHealthCheck(MENU_HEALTH_DELAY_SHORT, (reason or "show") .. ":short")
    self:ScheduleMenuHealthCheck(MENU_HEALTH_DELAY_MEDIUM, (reason or "show") .. ":medium")
    self:ScheduleMenuHealthCheck(MENU_HEALTH_DELAY_LONG, (reason or "show") .. ":long")
end

function M:RunCombatSafeStyle(menu)
    menu = menu or _G.GameMenuFrame
    if not (menu and menu.IsShown and menu:IsShown()) then
        return
    end

    -- The external art lives on UIParent children and only uses combat-safe
    -- calls (CreateTexture/SetColorTexture/SetPoint on non-protected frames),
    -- so it can be restored while in combat without tainting the bindings
    -- pipeline. Never touch GameMenuFrame geometry, scripts or backdrop here.
    -- FontString and texture region styling (SetFont/SetTextColor/SetAlpha)
    -- on the header/title are also safe in combat.
    PaintMenuOverlay(menu)

    if menu.Header then
        for _, region in ipairs({ menu.Header:GetRegions() }) do
            if region and region.IsObjectType and region:IsObjectType("Texture") then
                region:SetAlpha(0)
            end
        end

        local title = menu.Header.Text or (menu.Header.GetFontString and menu.Header:GetFontString())
        if title and title.SetFont then
            local accentR, accentG, accentB = GetAccentColor()
            title:SetFont(CurrentFontPath(), 15, "OUTLINE")
            title:SetTextColor(accentR, accentG, accentB, 1)
            title:SetShadowColor(0, 0, 0, 0.85)
            title:SetShadowOffset(1, -1)
        end
    end

    -- Blizzard's GameMenuFrame Layout hides children it does not manage when
    -- it re-lays out on show, which drops the KUI custom buttons while in
    -- combat. Re-show them here: they are plain non-secure buttons
    -- (UIPanelButtonTemplate), so Show is not a protected call even in combat.
    if self.buttons then
        for _, button in pairs(self.buttons) do
            if button and button.Show and not (button.IsShown and button:IsShown()) then
                button:Show()
            end
        end
    end

    local buttons = self:CollectVisibleButtons(true)
    for _, button in ipairs(buttons) do
        if button then
            self:UpdateButtonVisual(button, false)
        end
    end
end

function M:RunCombatFullStyle(menu)
    menu = menu or _G.GameMenuFrame
    if not (menu and menu.IsShown and menu:IsShown()) then
        return
    end

    -- Replicate the out-of-combat presentation during combat so the menu looks
    -- identical (compact layout, custom buttons, KUI textures, styled title).
    -- NormalizeGameMenuScale (SetScale), the KUIMove detach and the draggable
    -- wiring are already applied and become no-ops here. Blizzard's Layout has
    -- already run on show, so we only re-style and re-position on top of it.
    self:EnsureButtons()
    self:StyleMenuFrame()
    if UsesBlizzardMenuLayout() and not ShouldUseNativeGameMenuPresentation() then
        -- EnsureButtons placed the KUI buttons; Blizzard's layout does the
        -- rest. The Layout hook would queue another refresh: keep it quiet.
        if menu.Layout then
            self._suspendMenuHooks = true
            RunEscapeMenuStep("combat:nativeLayout", function() menu:Layout() end)
            self._suspendMenuHooks = nil
        end
        return
    end
    if not ShouldUseNativeGameMenuPresentation() then
        self:UpdateCustomButtonOrder()
        self:RefreshVisibleButtonSkins(true)
        self:CompactLayout()
        self:LayoutSafeModeCustomButtons()
    else
        HideCustomGameMenuButtons()
    end
    self:StabilizeCustomButtons()
end

function M:RefreshLayout()
    local menu = _G.GameMenuFrame
    if not menu then return end
    if not menu:IsShown() then return end

    if InCombatLockdown and InCombatLockdown() then
        -- 12.x: GameMenuFrame es un frame SEGURO: tocar su geometria o crear
        -- botones en combate son llamadas protegidas que manchan (taint) el
        -- pipeline de bindings (teclas muertas hasta /reload). Por eso se
        -- difiere el estilado a PLAYER_REGEN_ENABLED via _refreshAfterCombat.
        -- Aun asi, replicamos el aspecto completo durante el combate
        -- (RunCombatFullStyle): el layout de Blizzard ya corrio en OnShow, y
        -- solo re-estilamos y reposicionamos encima para que el menu se vea
        -- igual que fuera de combate. Si el taint se confirmara en pruebas,
        -- revertir a RunCombatSafeStyle (solo arte externo).
        self._refreshAfterCombat = true
        if self._hideUntilLayout and menu.SetAlpha then
            menu:SetAlpha(1)
            self._hideUntilLayout = nil
        end
        RunEscapeMenuStep("combat:fullStyle", function() self:RunCombatFullStyle(menu) end)
        return
    end

    if self._refreshing then
        return
    end

    self._refreshing = true
    if self.IsDebugTraceActive and self:IsDebugTraceActive() then
        self:LogGameMenuState("RefreshLayout:start", menu)
    end

    local restoreAlpha
    if self._hideUntilLayout and menu.GetAlpha then
        restoreAlpha = menu:GetAlpha()
        menu:SetAlpha(0)
    end
    self._suspendMenuHooks = true
    RunEscapeMenuStep("layout:EnsureButtons", function() self:EnsureButtons() end)
    RunEscapeMenuStep("layout:UpdateVisibleButtons", function()
        if _G.GameMenuFrame_UpdateVisibleButtons then
            _G.GameMenuFrame_UpdateVisibleButtons()
        end
    end)
    RunEscapeMenuStep("layout:MarkDirty", function()
        if menu.MarkDirty then
            menu:MarkDirty()
        end
    end)
    RunEscapeMenuStep("layout:Layout", function()
        if menu.Layout then
            menu:Layout()
        end
    end)
    RunEscapeMenuStep("layout:StyleMenuFrame", function() self:StyleMenuFrame() end)
    if ShouldUseNativeGameMenuPresentation() then
        HideCustomGameMenuButtons()
    elseif not UsesBlizzardMenuLayout() then
        RunEscapeMenuStep("layout:UpdateCustomButtonOrder", function() self:UpdateCustomButtonOrder() end)
        RunEscapeMenuStep("layout:CompactLayout", function() self:CompactLayout() end)
    end
    self._suspendMenuHooks = nil
    if restoreAlpha then
        if self._holdMenuHidden then
            menu:SetAlpha(0)
        else
            menu:SetAlpha(restoreAlpha > 0 and restoreAlpha or 1)
        end
    end
    if not self._holdMenuHidden then
        self._hideUntilLayout = nil
    end
    if self.IsDebugTraceActive and self:IsDebugTraceActive() then
        self:LogGameMenuState("RefreshLayout:end", menu)
    end
    self:ScheduleMenuHealthCheck(MENU_HEALTH_DELAY_MEDIUM, "layout")
    self._refreshing = nil
end

function M:RequestRefresh()
    if self._refreshPending then
        return
    end

    self._refreshPending = true
    C_Timer.After(0, function()
        self._refreshPending = nil
        if self and self.RefreshLayout then
            self:RefreshLayout()
        end
    end)
end

function M:RefreshTheme()
    if InCombatLockdown and InCombatLockdown() then
        self._refreshAfterCombat = true
        return
    end

    if _G.GameMenuFrame and _G.GameMenuFrame:IsShown() then
        self:RefreshLayout()
        return
    end

    HideExternalEscapeVisuals()
    self:StyleMenuFrame()
    if self.buttons then
        for _, button in pairs(self.buttons) do
            if button then
                self:StyleButton(button)
            end
        end
    end
end

function M:HookMenu()
    if self._menuHooked then
        return
    end

    local menu = _G.GameMenuFrame
    if not menu then return end

    self._menuHooked = true

    if IsEscapeMenuDebugEnabled() and not menu._ktEscapeMenuDebugHooked then
        menu._ktEscapeMenuDebugHooked = true

        if menu.SetScale then
            hooksecurefunc(menu, "SetScale", function(self, newScale)
                if M and M.IsDebugTraceActive and M:IsDebugTraceActive() then
                    M:LogGameMenuState(format("hook:SetScale(%s)", DebugMetric(newScale)), self)
                end
            end)
        end

        if menu.SetAlpha then
            hooksecurefunc(menu, "SetAlpha", function(self, newAlpha)
                if M and M.IsDebugTraceActive and M:IsDebugTraceActive() then
                    M:LogGameMenuState(format("hook:SetAlpha(%s)", DebugMetric(newAlpha)), self)
                end
            end)
        end

        if menu.SetHeight then
            hooksecurefunc(menu, "SetHeight", function(self, newHeight)
                if M and M.IsDebugTraceActive and M:IsDebugTraceActive() then
                    M:LogGameMenuState(format("hook:SetHeight(%s)", DebugMetric(newHeight)), self)
                end
            end)
        end
    end

    if _G.GameMenuFrame_UpdateVisibleButtons then
        hooksecurefunc("GameMenuFrame_UpdateVisibleButtons", function()
            if M and M.IsDebugTraceActive and M:IsDebugTraceActive() then
                M:LogGameMenuState("hook:UpdateVisibleButtons", _G.GameMenuFrame)
            end
            if M and M._suspendMenuHooks then
                return
            end
            if M and M._holdMenuHidden and _G.GameMenuFrame and _G.GameMenuFrame:IsShown() then
                M:ArmMenuSettleReveal(_G.GameMenuFrame, "Settle:UpdateVisibleButtons")
            end
            if M and M.RequestRefresh and _G.GameMenuFrame and _G.GameMenuFrame:IsShown() then
                M:RequestRefresh()
            end
        end)
    end

    if menu.Layout then
        hooksecurefunc(menu, "Layout", function()
            if M and M.IsDebugTraceActive and M:IsDebugTraceActive() then
                M:LogGameMenuState("hook:Layout", menu)
            end
            if M and M._suspendMenuHooks then
                return
            end
            if M and M._holdMenuHidden and menu:IsShown() then
                M:ArmMenuSettleReveal(menu, "Settle:Layout")
                return
            end
            if M and M.RequestRefresh and menu:IsShown() then
                M:RequestRefresh()
            end
        end)
    end

    menu:HookScript("OnHide", function()
        if not M then
            return
        end

        if not ShouldUseNativeGameMenuPresentation() then
            RestoreMenuDefaultPoints(menu)
        end
        if not ShouldUseNativeGameMenuPresentation() and menu.SetUserPlaced and menu.IsMovable and menu:IsMovable() then
            menu:SetUserPlaced(false)
        end
        HideExternalEscapeVisuals()
        M._hideUntilLayout = nil
        M._holdMenuHidden = nil
        M._showSettleToken = (M._showSettleToken or 0) + 1
        M._menuHealthToken = (M._menuHealthToken or 0) + 1
        if menu.SetAlpha then
            menu:SetAlpha(1)
        end
    end)

    menu:HookScript("OnShow", function()
        if not (M and M.RefreshLayout and M.RequestRefresh) then
            return
        end

        local traceToken = M:StartDebugTrace("OnShow:start", menu)
        M._menuHealthToken = (M._menuHealthToken or 0) + 1
        M:BeginMenuSettle(menu)
        DisableKUIMoveGameMenuHandling()
        NormalizeGameMenuScale(menu)

        M:LogGameMenuState("OnShow:beforeRefresh", menu)
        M:RefreshLayout()
        M:LogGameMenuState("OnShow:afterRefresh", menu)
        M:RequestRefresh()
        M:ArmMenuSettleReveal(menu, "Settle:OnShow")
        M:ScheduleDebugSnapshot("OnShow:+0.000", 0, menu, traceToken)
        M:ScheduleDebugSnapshot("OnShow:+0.016", 0.016, menu, traceToken)
        M:ScheduleDebugSnapshot("OnShow:+0.033", 0.033, menu, traceToken)
        M:ScheduleDebugSnapshot("OnShow:+0.066", 0.066, menu, traceToken)
        M:ScheduleDebugSnapshot("OnShow:+0.100", 0.100, menu, traceToken)
        M:ArmMenuHealthChecks("OnShow")
    end)
end

-- Setup is done once: the menu's own OnShow hook keeps it current, so it
-- need not rerun on every addon load and loading screen.
local function StopSetupEvents(module)
    module:UnregisterEvent("PLAYER_LOGIN")
    module:UnregisterEvent("PLAYER_ENTERING_WORLD")
    module:UnregisterEvent("ADDON_LOADED")
end

function M:TrySetup()
    if not _G.GameMenuFrame then
        return false
    end

    if ShouldUseNativeGameMenuPresentation() then
        ApplyNativeGameMenuMode(_G.GameMenuFrame)
        self._refreshAfterCombat = nil
        StopSetupEvents(self)
        return true
    end

    DisableKUIMoveGameMenuHandling()
    self:EnsureButtons()
    self:StyleMenuFrame()
    self:HookMenu()
    self:RequestRefresh()
    StopSetupEvents(self)
    return true
end

function M:PLAYER_REGEN_ENABLED()
    if self._refreshAfterCombat then
        self._refreshAfterCombat = nil
        self:RequestRefresh()
    end
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_LOGIN", "TrySetup")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "TrySetup")
    self:RegisterEvent("ADDON_LOADED", "TrySetup")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("UI_SCALE_CHANGED", "RequestRefresh")
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", "RequestRefresh")

    if not self._themeHooked and KT and KT.RefreshStylePalette then
        hooksecurefunc(KT, "RefreshStylePalette", function()
            if M and M.RefreshTheme then
                M:RefreshTheme()
            end
        end)
        self._themeHooked = true
    end

    if self:TrySetup() then
        return
    end

    local tries = 0
    self._bootstrapTimer = self:ScheduleRepeatingTimer(function()
        tries = tries + 1
        if self:TrySetup() or tries >= 20 then
            self:CancelTimer(self._bootstrapTimer)
            self._bootstrapTimer = nil
        end
    end, 0.5)
end
