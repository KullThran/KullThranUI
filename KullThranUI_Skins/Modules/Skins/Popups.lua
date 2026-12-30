local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI", true)
local S = KT and KT:GetModule("Skins", true)
if not S then return end

-- KUI localization helper (resolved at call time; falls back to the raw text)
local function LText(text)
    if type(text) ~= "string" then return text end
    local L = KT and KT.GetLocale and KT:GetLocale()
    if L and L[text] ~= nil then return L[text] end
    return text
end

local _G = _G
local CreateFrame = CreateFrame
local C_Timer = C_Timer
local hooksecurefunc = hooksecurefunc
local ipairs = ipairs
local math_max = math.max
local select = select
local unpack = unpack or table.unpack
local issecretvalue = _G.issecretvalue
local UnitGroupRolesAssigned = _G.UnitGroupRolesAssigned

local BLANK_TEX = "Interface\\Buttons\\WHITE8x8"
local FONT = "Interface\\AddOns\\KullThranUI\\Libraries\\font\\AAA_ITC_Avant_Garde.ttf"
local RefreshSurface

local function GetAccent(alpha)
    local color = S:GetAccentColor()
    return color[1], color[2], color[3], alpha or color[4] or 1
end

local function AlphaStripTextures(frame, deep, preserveNativeArt)
    if not frame then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    if frame.GetRegions then
        for i = 1, select("#", frame:GetRegions()) do
            local region = select(i, frame:GetRegions())
            if region and region.IsObjectType and region:IsObjectType("Texture") and region.SetAlpha and not region._ktKuiPopupArt then
                local owner = region.GetParent and region:GetParent()
                local ownerName = owner and owner.GetName and owner:GetName() or ""
                local isItemIcon = owner and (owner.Icon == region or owner.icon == region or owner.ItemIcon == region)
                if isItemIcon or ownerName:find("Item", 1, true) or ownerName:find("Catalyst", 1, true) then
                    region:SetAlpha(1)
                    region:SetDrawLayer("ARTWORK", 2)
                else
                    region:SetAlpha(0)
                end
            end
        end
    end

    local named = { "NineSlice", "Border", "BorderFrame", "Background", "TopBorder", "BottomBorder", "LeftBorder", "RightBorder" }
    for _, key in ipairs(named) do
        local obj = frame[key]
        if obj and not obj._ktKuiPopupArt then
            if preserveNativeArt then
                AlphaStripTextures(obj, true, true)
            else
                if obj.SetAlpha then obj:SetAlpha(0) end
                AlphaStripTextures(obj, true, false)
            end
        end
    end

    if deep and frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            AlphaStripTextures(child, true, preserveNativeArt)
        end
    end
end

-- StaticPopup parts that carry meaning rather than frame art: the alert "!",
-- the progress bar, the dimmers, the busy spinner, the dropdown and the item
-- button. The deep strip must leave them as Blizzard shows them (Blizzard
-- still decides whether each one is shown).
local POPUP_FUNCTIONAL_REGIONS = { "AlertIcon", "ProgressBarBorder", "ProgressBarFill" }
local POPUP_FUNCTIONAL_FRAMES = { "CoverFrame", "DarkOverlay", "Spinner", "Dropdown" }

local function RestoreTextureAlpha(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    if frame.GetRegions then
        for _, region in ipairs({ frame:GetRegions() }) do
            if region.IsObjectType and region:IsObjectType("Texture") and region.SetAlpha then
                region:SetAlpha(1)
            end
        end
    end
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            RestoreTextureAlpha(child)
        end
    end
end

local function RestorePopupFunctionalArt(frame)
    for _, key in ipairs(POPUP_FUNCTIONAL_REGIONS) do
        local region = frame[key]
        if region and region.SetAlpha then region:SetAlpha(1) end
    end
    for _, key in ipairs(POPUP_FUNCTIONAL_FRAMES) do
        RestoreTextureAlpha(frame[key])
    end
    RestoreTextureAlpha(frame.ItemFrame and frame.ItemFrame.Item)
end

local function IsQueueReadyDialog(frame)
    return frame == _G.LFGDungeonReadyPopup
        or frame == _G.PVPReadyDialog
        or frame == _G.LFGDungeonReadyDialog
end

local function PreserveQueueReadyArtwork(frame, depth, root)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    -- Windows with their own skin (the ready status, LFG.lua): their KUI fill
    -- and border are large textures and would be greyed out as "artwork".
    if frame._ktSkipQueueReadyArtwork then return end
    root = root or frame
    if frame.GetRegions then
        for i = 1, select("#", frame:GetRegions()) do
            local region = select(i, frame:GetRegions())
            if region and region.IsObjectType and region:IsObjectType("Texture")
            then
                local ownedArtwork = region == frame._ktPopupBg or region._ktQueueReadyOwned
                -- Clear legacy marks from earlier versions of this skin so
                -- native white chrome can be classified again.
                if not ownedArtwork then
                    region._ktQueueReadyKeep = nil; region._ktKuiPopupArt = nil
                end
                local width, height = region:GetSize()
                local hasArtwork = (region.GetTexture and region:GetTexture())
                    or (region.GetAtlas and region:GetAtlas())
                local nativeVisible = not region.IsShown or region:IsShown()
                local rootWidth = root.GetWidth and root:GetWidth() or 300
                local rootHeight = root.GetHeight and root:GetHeight() or 220
                -- Preserve the large dungeon illustration panels, but do not
                -- classify NineSlice corners or thin frame chrome as artwork.
                local minimumArtworkWidth = math_max(44, rootWidth * 0.32)
                local minimumArtworkHeight = math_max(44, rootHeight * 0.28)
                local isFullSurface = (width or 0) >= rootWidth * 0.94 and (height or 0) >= rootHeight * 0.90
                if ownedArtwork or (hasArtwork and nativeVisible and not isFullSurface
                    and (width or 0) >= minimumArtworkWidth
                    and (height or 0) >= minimumArtworkHeight)
                then
                    region._ktQueueReadyKeep = true
                    region._ktKuiPopupArt = true
                    region:SetDesaturated(false)
                    region:SetVertexColor(0.68, 0.68, 0.70, 1)
                    region:SetAlpha(1)
                end
            end
        end
    end
    if (depth or 0) <= 0 or not frame.GetChildren then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        PreserveQueueReadyArtwork(child, depth - 1, root)
    end
end

local function HideQueueReadyNativeChrome(frame, depth)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    depth = depth or 0
    if depth > 5 then return end

    local name = frame.GetName and frame:GetName() or ""
    local lowerName = type(name) == "string" and name:lower() or ""
    if depth > 0 and (lowerName:find("nineslice", 1, true)
        or lowerName:find("borderframe", 1, true)
        or lowerName:find("topborder", 1, true)
        or lowerName:find("bottomborder", 1, true)
        or lowerName:find("leftborder", 1, true)
        or lowerName:find("rightborder", 1, true))
    then
        if frame.SetAlpha then frame:SetAlpha(0) end
        return
    end

    -- Do not strip arbitrary textures or BORDER layers here. The proposal
    -- dialog stores its role icon and every member response indicator in those
    -- layers, often inside unnamed child frames. Only named outer chrome is
    -- safe to hide.
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            HideQueueReadyNativeChrome(child, depth + 1)
        end
    end
end

local function RefreshQueueReadyArtwork(frame)
    if not IsQueueReadyDialog(frame) then return end
    PreserveQueueReadyArtwork(frame, 4, frame)
    HideQueueReadyNativeChrome(frame)
    RefreshSurface(frame)
end

local function StyleText(frame)
    if not (frame and frame.GetRegions) then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    for i = 1, select("#", frame:GetRegions()) do
        local region = select(i, frame:GetRegions())
        if region and region.IsObjectType and region:IsObjectType("FontString") then
            local _, size = region:GetFont()
            size = (size and size > 0) and size or 12
            region:SetDrawLayer("OVERLAY", 7)
            region:SetFont(KT.FONT_PATH or FONT, size, "OUTLINE")
            region:SetTextColor(0.94, 0.94, 0.96, 1)
        end
    end
end

-- Same KUI artwork as the Settings window (S:ApplyKuiSurface): the shared
-- surface texture at the window alpha under the default dark wash. Both layers
-- are marked as popup art so the strip passes never fade them.
local function ApplyPopupArtwork(frame, anchor, color)
    if not KT or not KT.ApplyTexturedSurface then return false end
    local artwork, wash = KT:ApplyTexturedSurface(frame, color)
    if not artwork then return false end

    local target = anchor or frame
    artwork._ktKuiPopupArt = true
    artwork:ClearAllPoints()
    artwork:SetAllPoints(target)
    if wash then
        wash._ktKuiPopupArt = true
        wash:ClearAllPoints()
        wash:SetAllPoints(target)
    end

    frame._ktPopupArtwork = artwork
    frame._ktPopupWash = wash
    return true
end

local function HidePopupArtwork(frame)
    if frame._ktPopupArtwork then frame._ktPopupArtwork:Hide() end
    if frame._ktPopupWash then frame._ktPopupWash:Hide() end
end

local function EnsureSurface(frame, opts)
    if not frame then return end
    opts = opts or {}

    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = BLANK_TEX,
            edgeFile = BLANK_TEX,
            edgeSize = S.mult or 1,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        if KT and KT.Pixel then KT.Pixel:Backdrop(frame, 1) end
    end
    if not frame._ktPopupBg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
        bg:SetPoint("TOPLEFT", frame, "TOPLEFT", opts.insetLeft or 0, opts.insetTop or 0)
        bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", opts.insetRight or 0, opts.insetBottom or 0)
        bg:SetTexture(BLANK_TEX)
        bg:SetDrawLayer("BACKGROUND", -8)
        bg._ktKuiPopupArt = true
        bg._ktQueueReadyOwned = true
        frame._ktPopupBg = bg
    end

    if not frame._ktPopupBorder then
        local border = {}
        border.top = frame:CreateTexture(nil, "BORDER", nil, 7); border.top._ktKuiPopupArt = true; border.top._ktQueueReadyOwned = true
        border.bottom = frame:CreateTexture(nil, "BORDER", nil, 7); border.bottom._ktKuiPopupArt = true; border.bottom._ktQueueReadyOwned = true
        border.left = frame:CreateTexture(nil, "BORDER", nil, 7); border.left._ktKuiPopupArt = true; border.left._ktQueueReadyOwned = true
        border.right = frame:CreateTexture(nil, "BORDER", nil, 7); border.right._ktKuiPopupArt = true; border.right._ktQueueReadyOwned = true
        frame._ktPopupBorder = border
    end

    frame._ktPopupInsets = opts
    RefreshSurface(frame)
    if not frame._ktWindowBackgroundRegistered then
        S:RegisterBlizzardWindowBackground(frame, function(surface)
            RefreshSurface(surface)
        end)
        frame._ktWindowBackgroundRegistered = true
    end
    return frame._ktPopupBg
end

local function EnsureQueueReadyAccentBorder(frame)
    if not frame then return end

    if not frame._ktQueueReadyAccentBorder then
        local overlay = CreateFrame("Frame", nil, frame)
        overlay:SetAllPoints(frame)
        overlay:SetFrameLevel((frame.GetFrameLevel and frame:GetFrameLevel() or 1) + 200)
        overlay:EnableMouse(false)

        local edges = {}
        for i = 1, 4 do
            local edge = overlay:CreateTexture(nil, "OVERLAY", nil, 7)
            edge:SetTexture(BLANK_TEX)
            edge._ktKuiPopupArt = true
            edge._ktQueueReadyKeep = true
            edge._ktQueueReadyOwned = true
            edges[i] = edge
        end
        edges[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", -2, 2)
        edges[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 2, 2)
        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[1], 4) else edges[1]:SetHeight(4) end
        edges[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -2, -2)
        edges[2]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 2, -2)
        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(edges[2], 4) else edges[2]:SetHeight(4) end
        edges[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", -2, 2)
        edges[3]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -2, -2)
        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[3], 4) else edges[3]:SetWidth(4) end
        edges[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 2, 2)
        edges[4]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 2, -2)
        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(edges[4], 4) else edges[4]:SetWidth(4) end
        frame._ktQueueReadyAccentBorder = edges

        S:RegisterBlizzardAccentRefresh(frame, function(self, color)
            for _, edge in ipairs(self._ktQueueReadyAccentBorder or {}) do
                edge:SetColorTexture(color[1], color[2], color[3], 1)
                edge:Show()
            end
        end)
    end

    local r, g, b = GetAccent(1)
    for _, edge in ipairs(frame._ktQueueReadyAccentBorder) do
        edge:SetColorTexture(r, g, b, 1)
        edge:Show()
    end
end
RefreshSurface = function(frame)
    if not frame then return end
    local bg = frame._ktPopupBg
    local border = frame._ktPopupBorder
    if not (bg and border) then return end

    local opts = frame._ktPopupInsets or {}
    local left = opts.insetLeft or 0
    local top = opts.insetTop or 0
    local right = opts.insetRight or 0
    local bottom = opts.insetBottom or 0
    local ar, ag, ab = GetAccent()
    local mult = math_max(2, (S.mult or 1) * 2)

    bg:ClearAllPoints()
    bg:SetPoint("TOPLEFT", frame, "TOPLEFT", left, top)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", right, bottom)
    local windowColor = S:GetWindowBackgroundColor(false)
    local backgroundAlpha = math.min(windowColor[4] or 0.98, opts.alpha or 1)
    local bgR, bgG, bgB = windowColor[1], windowColor[2], windowColor[3]
    if opts.artworkShade then
        bgR, bgG, bgB = 0, 0, 0
    end
    -- Queue-ready artwork does not always cover the complete dialog. Keep an
    -- opaque neutral surface behind it so uncovered areas never show the
    -- 3D world or inherit the user's translucent window setting.
    if opts.solidBackground then
        backgroundAlpha = 1
    end
    bg:SetColorTexture(bgR, bgG, bgB, backgroundAlpha)
    -- Queue-ready dialogs keep their dungeon illustration on the solid shade.
    -- Every other popup gets the Settings artwork and, like S:ApplyKuiSurface,
    -- hides the flat fill behind it.
    local textured = not opts.solidBackground and ApplyPopupArtwork(frame, bg, windowColor)
    if not textured then HidePopupArtwork(frame) end
    bg:SetAlpha(textured and 0 or 1)
    if frame.SetBackdropColor then
        frame:SetBackdropColor(bgR, bgG, bgB, textured and 0 or backgroundAlpha)
    end
    if frame.SetBackdropBorderColor then frame:SetBackdropBorderColor(ar, ag, ab, opts.borderAlpha or 0.90) end

    border.top:ClearAllPoints()
    border.top:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    border.top:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border.top, mult) else border.top:SetHeight(mult) end

    border.bottom:ClearAllPoints()
    border.bottom:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
    border.bottom:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border.bottom, mult) else border.bottom:SetHeight(mult) end

    border.left:ClearAllPoints()
    border.left:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    border.left:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border.left, mult) else border.left:SetWidth(mult) end

    border.right:ClearAllPoints()
    border.right:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)
    border.right:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border.right, mult) else border.right:SetWidth(mult) end

    for _, tex in pairs(border) do
        tex:SetTexture(BLANK_TEX)
        tex:SetColorTexture(ar, ag, ab, opts.borderAlpha or 0.90)
    end
end
local function GetButtonRole(button, fallback)
    local text = button and button.GetText and button:GetText()
    text = text and text:lower() or ""
    if text:find("accept", 1, true) or text:find("reload", 1, true) or text:find("release", 1, true)
        or text:find("resurrect", 1, true) or text:find("yes", 1, true) or text:find("okay", 1, true)
        or text:find("ok", 1, true) then
        return "accept"
    end
    if text:find("decline", 1, true) or text:find("cancel", 1, true) or text:find("no", 1, true)
        or text:find("delete", 1, true) or text:find("abandon", 1, true) then
        return "decline"
    end
    return fallback or "neutral"
end

local function GetButtonColors(role, hover)
    local ar, ag, ab = GetAccent()
    local bgR, bgG, bgB = hover and 0.115 or 0.075, hover and 0.120 or 0.080, hover and 0.140 or 0.095
    local borderR, borderG, borderB = ar, ag, ab
    local textR, textG, textB = 1, 1, 1

    if role == "accept" then
        bgR, bgG, bgB = hover and 0.120 or 0.080, hover and 0.130 or 0.090, hover and 0.145 or 0.105
    elseif role == "decline" then
        bgR, bgG, bgB = hover and 0.125 or 0.085, hover and 0.090 or 0.065, hover and 0.095 or 0.070
    end

    return bgR, bgG, bgB, borderR, borderG, borderB, textR, textG, textB
end
local function EnsureButtonArt(button)
    if not button or button._ktPopupButtonBg then return end

    local bg = button:CreateTexture(nil, "ARTWORK", nil, -2)
    bg:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    bg:SetTexture(BLANK_TEX)
    bg._ktKuiPopupArt = true
    button._ktPopupButtonBg = bg

    local border = {}
    border.top = button:CreateTexture(nil, "OVERLAY", nil, 2); border.top._ktKuiPopupArt = true
    border.bottom = button:CreateTexture(nil, "OVERLAY", nil, 2); border.bottom._ktKuiPopupArt = true
    border.left = button:CreateTexture(nil, "OVERLAY", nil, 2); border.left._ktKuiPopupArt = true
    border.right = button:CreateTexture(nil, "OVERLAY", nil, 2); border.right._ktKuiPopupArt = true
    button._ktPopupButtonBorder = border
end

local function RefreshButtonArt(button, hover)

    local bg = button and button._ktPopupButtonBg

    local border = button and button._ktPopupButtonBorder

    if not (bg and border) then return end



    local role = button._ktPopupRole or GetButtonRole(button)

    local bgR, bgG, bgB, borderR, borderG, borderB, textR, textG, textB = GetButtonColors(role, hover)
    local enabled = not button.IsEnabled or button:IsEnabled()
    if not enabled then
        -- Blizzard disables Release Spirit while the encounter still owns the
        -- player corpse. Keep the KUI skin visibly disabled as well.
        bgR, bgG, bgB = 0.035, 0.038, 0.045
        borderR, borderG, borderB = 0.28, 0.29, 0.32
        textR, textG, textB = 0.48, 0.49, 0.53
    end

    local mult = math_max(2, (S.mult or 1) * 2)



    bg:SetAlpha(1)

    bg:SetDrawLayer("ARTWORK", -2)

    bg:SetColorTexture(bgR, bgG, bgB, enabled and 0.98 or 0.82)



    border.top:ClearAllPoints()

    border.top:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)

    border.top:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)

    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border.top, mult) else border.top:SetHeight(mult) end



    border.bottom:ClearAllPoints()

    border.bottom:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)

    border.bottom:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)

    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border.bottom, mult) else border.bottom:SetHeight(mult) end



    border.left:ClearAllPoints()

    border.left:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)

    border.left:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)

    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border.left, mult) else border.left:SetWidth(mult) end



    border.right:ClearAllPoints()

    border.right:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)

    border.right:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, 0)

    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border.right, mult) else border.right:SetWidth(mult) end



    for _, tex in pairs(border) do

        tex:SetAlpha(1)

        tex:SetDrawLayer("OVERLAY", 7)

        tex:SetTexture(BLANK_TEX)

        tex:SetColorTexture(borderR, borderG, borderB, hover and 1 or 0.95)

    end



    local fs = button.GetFontString and button:GetFontString()

    if fs then fs:SetTextColor(textR, textG, textB, enabled and 1 or 0.72) end

end



local function StyleButton(button, role)

    if not button then return end

    if button.IsForbidden and button:IsForbidden() then return end



    button._ktPopupRole = role or GetButtonRole(button)

    AlphaStripTextures(button)

    EnsureButtonArt(button)



    if button.SetNormalTexture then button:SetNormalTexture(BLANK_TEX) end

    if button.SetPushedTexture then button:SetPushedTexture(BLANK_TEX) end

    if button.SetDisabledTexture then button:SetDisabledTexture(BLANK_TEX) end

    if button.SetHighlightTexture then button:SetHighlightTexture(BLANK_TEX) end

    if button.GetNormalTexture and button:GetNormalTexture() then button:GetNormalTexture():SetVertexColor(0.075, 0.080, 0.095, 0.98) end

    if button.GetPushedTexture and button:GetPushedTexture() then button:GetPushedTexture():SetVertexColor(0.055, 0.060, 0.070, 1) end

    if button.GetDisabledTexture and button:GetDisabledTexture() then button:GetDisabledTexture():SetVertexColor(0.040, 0.040, 0.045, 0.70) end

    if button.GetHighlightTexture and button:GetHighlightTexture() then local ar, ag, ab = GetAccent(); button:GetHighlightTexture():SetVertexColor(ar, ag, ab, 0.22) end



    local fs = button.GetFontString and button:GetFontString()

    if fs then

        fs:SetDrawLayer("OVERLAY", 7)

        fs:SetFont(KT.FONT_PATH or FONT, 12, "OUTLINE")

    end



    RefreshButtonArt(button, false)



    if not button._ktPopupEnabledHooks then
        -- Blizzard toggles these buttons from StaticPopup_Show and the queue/
        -- death dialogs' OnShow. Repaint on the next frame, never inside that
        -- secure call, for the same reason as ReskinStaticPopup below.
        local function QueueRefresh()
            C_Timer.After(0, function() RefreshButtonArt(button, false) end)
        end
        if button.Enable then
            hooksecurefunc(button, "Enable", QueueRefresh)
        end
        if button.Disable then
            hooksecurefunc(button, "Disable", QueueRefresh)
        end
        if button.SetEnabled then
            hooksecurefunc(button, "SetEnabled", QueueRefresh)
        end
        -- StaticPopup can receive its final enabled state a frame after OnShow
        -- (the death button after a boss changes the release restriction).
        -- OnEnable/OnDisable fire on every such change, so no polling.
        button:HookScript("OnEnable", QueueRefresh)
        button:HookScript("OnDisable", QueueRefresh)
        button:HookScript("OnShow", QueueRefresh)
        button._ktPopupEnabledHooks = true
    end

    if not button._ktPopupSkinned then

        button:HookScript("OnEnter", function(self) RefreshButtonArt(self, true) end)

        button:HookScript("OnLeave", function(self) RefreshButtonArt(self, false) end)

        button._ktPopupSkinned = true

    end

end

local function StylePopupButtons(root)

    local seen = {}

    local function GetButtonText(button)

        local text = button and button.GetText and button:GetText()

        if type(text) == "string" and text ~= "" then

            return text

        end



        local fs = button and button.GetFontString and button:GetFontString()

        text = fs and fs.GetText and fs:GetText()

        if type(text) == "string" and text ~= "" then

            return text

        end



        local namedText = button and button.Text

        text = namedText and namedText.GetText and namedText:GetText()

        if type(text) == "string" and text ~= "" then

            return text

        end

    end



    -- Money frames (bank slot, repair, auction prices...) are made of Gold/Silver/Copper
    -- buttons whose text is the amount and whose normal texture is the coin; they are not
    -- dialog buttons and must keep Blizzard's look.
    local function IsMoneyWidget(frame)
        if frame.moneyType ~= nil or frame.GoldButton or frame.SilverButton or frame.CopperButton then
            return true
        end
        local name = frame.GetName and frame:GetName()
        if type(name) ~= "string" then return false end
        return (name:find("MoneyFrame$") or name:find("MoneyInputFrame$")
            or name:find("GoldButton$") or name:find("SilverButton$") or name:find("CopperButton$")) ~= nil
    end

    local function visit(frame)

        if not frame or seen[frame] then return end

        if frame.IsForbidden and frame:IsForbidden() then return end

        seen[frame] = true

        if IsMoneyWidget(frame) then return end



        if frame.IsObjectType and frame:IsObjectType("Button") then

            if GetButtonText(frame) then

                StyleButton(frame, GetButtonRole(frame))

            end

        end



        if frame.GetChildren then

            for _, child in ipairs({ frame:GetChildren() }) do

                visit(child)

            end

        end

    end



    for i = 1, 4 do

        local button = root and root["button" .. i]

        if button then StyleButton(button, GetButtonRole(button, i == 1 and "accept" or "decline")) end

    end

    visit(root)

end



local function IsReadableCheckedValue(value)

    return value ~= nil and not (issecretvalue and issecretvalue(value))

end



local function IsPopupRoleChecked(button)

    if not button then return false end

    local check = button.checkButton or button.CheckButton or button



    for _, candidate in ipairs({ check, button }) do

        if candidate and candidate.GetChecked then

            local ok, checked = pcall(candidate.GetChecked, candidate)

            if ok and IsReadableCheckedValue(checked) and checked == true then

                return true

            end

        end

    end



    for _, candidate in ipairs({ check, button }) do

        if candidate then

            for _, key in ipairs({ 'checked', 'isChecked', 'selected', 'isSelected', 'active' }) do

                local value = candidate[key]

                if IsReadableCheckedValue(value) and value == true then

                    return true

                end

            end

        end

    end



    for _, texture in ipairs({

        button.SelectedTexture,

        button.selectedTexture,

        button.CheckedTexture,

        button.Check,

        check and check.GetCheckedTexture and check:GetCheckedTexture(),

    }) do

        if texture and texture.IsShown then

            local ok, shown = pcall(texture.IsShown, texture)

            if ok and IsReadableCheckedValue(shown) and shown == true then

                return true

            end

        end

    end



    return false

end



local function IsPopupRoleButton(button)

    if not (button and button.IsObjectType and button:IsObjectType('Button')) then

        return false

    end



    local name = button.GetName and button:GetName() or ''

    local parent = button.GetParent and button:GetParent()

    local parentName = parent and parent.GetName and parent:GetName() or ''

    local token = (tostring(name) .. ' ' .. tostring(parentName)):lower()

    local hasRole = token:find('rolebutton', 1, true) or token:find('role button', 1, true)

    local hasType = token:find('tank', 1, true)

        or token:find('heal', 1, true)

        or token:find('damage', 1, true)

        or token:find('dps', 1, true)



    return hasRole and hasType and true or false

end



local RefreshPopupRoleFeedback



local function EnsurePopupRoleFeedback(button, dialog)

    if not (button and dialog) then return end



    if not button._ktRoleSelectedGlow then

        local glow = button:CreateTexture(nil, 'OVERLAY', nil, 7)

        glow:SetTexture('Interface\\Buttons\\UI-ActionButton-Border')

        glow:SetBlendMode('ADD')

        glow:SetPoint('TOPLEFT', button, 'TOPLEFT', -10, 10)

        glow:SetPoint('BOTTOMRIGHT', button, 'BOTTOMRIGHT', 10, -10)

        glow._ktKuiPopupArt = true

        button._ktRoleSelectedGlow = glow



        local tint = button:CreateTexture(nil, 'OVERLAY', nil, 6)

        tint:SetTexture(BLANK_TEX)

        tint:SetAllPoints(button)

        tint:SetBlendMode('ADD')

        tint._ktKuiPopupArt = true

        button._ktRoleSelectedTint = tint

    end



    local function Refresh()

        local selected = IsPopupRoleChecked(button)

        local ar, ag, ab = GetAccent()

        button._ktRoleSelectedGlow:SetVertexColor(ar, ag, ab, 1)

        button._ktRoleSelectedTint:SetVertexColor(ar, ag, ab, 0.18)

        button._ktRoleSelectedGlow:SetShown(selected)

        button._ktRoleSelectedTint:SetShown(selected)

    end



    button._ktRefreshPopupRoleFeedback = Refresh



    if not button._ktPopupRoleFeedbackHooked then

        button._ktPopupRoleFeedbackHooked = true

        local check = button.checkButton or button.CheckButton or button

        if check and check.SetChecked then

            hooksecurefunc(check, 'SetChecked', function()

                C_Timer.After(0, function() RefreshPopupRoleFeedback(dialog) end)

            end)

        end

        if check and check.HookScript then

            check:HookScript('OnClick', function()

                C_Timer.After(0, function() RefreshPopupRoleFeedback(dialog) end)

            end)

        end

        button:HookScript('OnClick', function()

            C_Timer.After(0, function() RefreshPopupRoleFeedback(dialog) end)

        end)

        button:HookScript('OnShow', function()

            C_Timer.After(0, function() RefreshPopupRoleFeedback(dialog) end)

        end)

    end



    Refresh()

end



RefreshPopupRoleFeedback = function(dialog)

    if not (dialog and dialog.GetChildren) then return end

    local seen = {}

    local explicitButtons = {

        _G.LFDRoleCheckPopupRoleButtonTank,

        _G.LFDRoleCheckPopupRoleButtonHealer,

        _G.LFDRoleCheckPopupRoleButtonDPS,

        _G.RolePollPopupRoleButtonTank,

        _G.RolePollPopupRoleButtonHealer,

        _G.RolePollPopupRoleButtonDPS,

        dialog.RoleButtonTank,

        dialog.RoleButtonHealer,

        dialog.RoleButtonDPS,

        dialog.TankButton,

        dialog.HealerButton,

        dialog.DPSButton,

        dialog.DamagerButton,

    }



    if dialog.RoleButtons then

        EnsurePopupRoleFeedback(dialog.RoleButtons.Tank, dialog)

        EnsurePopupRoleFeedback(dialog.RoleButtons.Healer, dialog)

        EnsurePopupRoleFeedback(dialog.RoleButtons.DPS, dialog)

        EnsurePopupRoleFeedback(dialog.RoleButtons.Damager, dialog)

    end



    -- The globals vary by client and may leave holes in this list.

    for _, button in pairs(explicitButtons) do

        if button then

            EnsurePopupRoleFeedback(button, dialog)

            seen[button] = true

        end

    end



    local function Visit(frame, depth)

        if not frame or seen[frame] or depth > 6 then return end

        seen[frame] = true

        if IsPopupRoleButton(frame) then

            EnsurePopupRoleFeedback(frame, dialog)

        end

        if frame.GetChildren then

            for _, child in ipairs({ frame:GetChildren() }) do

                Visit(child, depth + 1)

            end

        end

    end



    Visit(dialog, 0)

end



local LFG_PROPOSAL_ROLE_ICONS = {

    TANK = "Interface\\AddOns\\KullThranUI\\Modules\\Tooltip\\Icons\\Tank.png",

    HEALER = "Interface\\AddOns\\KullThranUI\\Modules\\Tooltip\\Icons\\Healer.png",

    DAMAGER = "Interface\\AddOns\\KullThranUI\\Modules\\Tooltip\\Icons\\DPS.png",

}



local cachedLFGProposalRole

local function IsReadableLFGRole(role)
    return type(role) == "string"
        and not (issecretvalue and issecretvalue(role))
        and LFG_PROPOSAL_ROLE_ICONS[role] ~= nil
end

local function GetCurrentLFGProposalRole()
    if not GetLFGProposal then return nil end

    local ok, proposalExists, proposalID, typeID, subtypeID, name, texture, role = pcall(GetLFGProposal)
    if not ok or not proposalExists or type(role) ~= "string" then return nil end
    if issecretvalue and issecretvalue(role) then return nil end
    if role == "NONE" then role = "DAMAGER" end
    return IsReadableLFGRole(role) and role or nil
end

local function GetRoleFromReadyFrame(frame)
    if not frame then return nil end

    for _, key in ipairs({ "role", "Role", "assignedRole", "AssignedRole" }) do
        local value = frame[key]
        if IsReadableLFGRole(value) then
            return value
        end
    end

    if UnitGroupRolesAssigned then
        local ok, value = pcall(UnitGroupRolesAssigned, "player")
        if ok and IsReadableLFGRole(value) then
            return value
        end
    end

    return nil
end

local function FindReadyRoleIconObject(root, depth, seen)
    if not root or (root.IsForbidden and root:IsForbidden()) then return nil end
    seen = seen or {}
    if seen[root] then return nil end
    seen[root] = true

    for _, key in ipairs({ "RoleIcon", "roleIcon", "AssignedRoleIcon", "RoleIconFrame", "RoleIconTexture" }) do
        local object = root[key]
        if object then
            return object
        end
    end

    local name = root.GetName and root:GetName()
    if type(name) == "string" and name:lower():find("roleicon", 1, true) then
        return root
    end

    if (depth or 0) >= 4 or not root.GetChildren then return nil end
    for _, child in ipairs({ root:GetChildren() }) do
        local object = FindReadyRoleIconObject(child, (depth or 0) + 1, seen)
        if object then
            return object
        end
    end

    return nil
end

local function GetReadyRoleIconObject(frame)
    if not frame then return nil end

    local object = FindReadyRoleIconObject(frame, 0)
    if object then return object end

    for _, name in ipairs({
        "LFGDungeonReadyDialogRoleIcon",
        "LFGDungeonReadyDialogRoleIconTexture",
        "LFGDungeonReadyPopupRoleIcon",
        "LFGDungeonReadyPopupRoleIconTexture",
    }) do
        object = _G[name]
        if object then return object end
    end

    return nil
end

local function SetReadyRoleIconObject(frame, object, role)
    if not (frame and object and IsReadableLFGRole(role)) then return false end
    if object.IsForbidden and object:IsForbidden() then return false end

    -- Blizzard refreshes and sometimes hides the native proposal texture after
    -- LFG_PROPOSAL_UPDATE. Keep our role art on the dialog itself so those
    -- native updates cannot make it flash once and then disappear.
    local nativeTexture = object.SetTexture and object
        or object.Icon or object.Texture or object.texture
    if nativeTexture and nativeTexture.SetAlpha then
        nativeTexture:SetAlpha(0)
    end

    local icon = frame._ktStableProposalRoleIcon
    if not icon then
        icon = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        frame._ktStableProposalRoleIcon = icon
    end

    icon:ClearAllPoints()
    if object.GetObjectType then
        icon:SetAllPoints(object)
    else
        local width, height = object.GetSize and object:GetSize()
        width = tonumber(width) or 48
        height = tonumber(height) or width
        width = math.max(24, math.min(width, 64))
        height = math.max(24, math.min(height, 64))
        icon:SetSize(width, height)
        icon:SetPoint("CENTER", frame)
    end
    icon._ktKuiPopupArt = true
    icon._ktQueueReadyKeep = true
    icon._ktQueueReadyOwned = true
    icon:SetTexture(LFG_PROPOSAL_ROLE_ICONS[role])
    icon:SetTexCoord(0, 1, 0, 1)
    icon:SetDesaturated(false)
    icon:SetVertexColor(1, 1, 1, 1)
    icon:SetAlpha(1)
    icon:Show()
    return true
end

local function RestoreLFGProposalRoleIcon(frame)
    if not frame then return end

    local role = GetCurrentLFGProposalRole() or GetRoleFromReadyFrame(frame) or cachedLFGProposalRole
    if role then
        cachedLFGProposalRole = role
    end

    local roleObject = GetReadyRoleIconObject(frame)
    if roleObject and role then
        SetReadyRoleIconObject(frame, roleObject, role)
    end
end

local function RestoreAllLFGProposalRoleIcons()
    RestoreLFGProposalRoleIcon(_G.LFGDungeonReadyDialog)
    RestoreLFGProposalRoleIcon(_G.LFGDungeonReadyPopup)
end

local function SkinStaticPopup(frame)

    if not S:IsWindowEnabled("popups") then return end

    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end



    AlphaStripTextures(frame, true)
    RestorePopupFunctionalArt(frame)

    EnsureSurface(frame, { insetLeft = 1, insetTop = -1, insetRight = -1, insetBottom = 1 })

    RefreshSurface(frame)

    StyleText(frame)



    if frame.SubText then

        frame.SubText:SetDrawLayer("OVERLAY", 7)

        frame.SubText:SetFont(KT.FONT_PATH or FONT, 11, "OUTLINE")

        frame.SubText:SetTextColor(0.72, 0.74, 0.78, 1)

    end



    StylePopupButtons(frame)
    -- AlphaStripTextures(deep) hides the coin icons of the buyout/bid
    -- MoneyFrame and the art of the bid MoneyInputFrame; restore + skin them.
    do
        local fname = frame.GetName and frame:GetName()
        local moneyFrame = frame.MoneyFrame or frame.moneyFrame or (fname and _G[fname .. "MoneyFrame"])
        local moneyInput = frame.MoneyInputFrame or frame.moneyInputFrame or (fname and _G[fname .. "MoneyInputFrame"])
        if moneyFrame then S:RestoreMoneyArt(moneyFrame) end
        if moneyInput then
            S:HandleMoneyInput(moneyInput)
            S:RestoreMoneyArt(moneyInput)
        end
    end
    if frame.EditBox then

        S:StripTextures(frame.EditBox)

        S:CreateBackdrop(frame.EditBox)

        if frame.EditBox.backdrop then

            frame.EditBox.backdrop:SetBackdropColor(0.14, 0.145, 0.16, 0.98)

            frame.EditBox.backdrop:SetBackdropBorderColor(GetAccent(0.72))

        end

    end

end



local function NormalizePopupRole(role)
    if role == "DPS" then return "DAMAGER" end
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then return role end
end

local function GetRoleCheckPopupRole(frame)
    if not frame then return nil end

    local buttons = {
        { frame.RoleButtonTank, "TANK" },
        { frame.TankButton, "TANK" },
        { frame.RoleButtonHealer, "HEALER" },
        { frame.HealerButton, "HEALER" },
        { frame.RoleButtonDPS, "DAMAGER" },
        { frame.DPSButton, "DAMAGER" },
        { frame.DamagerButton, "DAMAGER" },
        { _G.RolePollPopupRoleButtonTank, "TANK" },
        { _G.RolePollPopupRoleButtonHealer, "HEALER" },
        { _G.RolePollPopupRoleButtonDPS, "DAMAGER" },
        { _G.LFGInvitePopupRoleButtonTank, "TANK" },
        { _G.LFGInvitePopupRoleButtonHealer, "HEALER" },
        { _G.LFGInvitePopupRoleButtonDPS, "DAMAGER" },
        { _G.LFDRoleCheckPopupRoleButtonTank, "TANK" },
        { _G.LFDRoleCheckPopupRoleButtonHealer, "HEALER" },
        { _G.LFDRoleCheckPopupRoleButtonDPS, "DAMAGER" },
    }

    for _, data in ipairs(buttons) do
        if data[1] and IsPopupRoleChecked(data[1]) then
            return data[2]
        end
    end

    if _G.GetLFGRoles then
        -- GetLFGRoles returns isLeader first, then tank, healer, dps.
        local ok, _, tank, healer, damager = pcall(_G.GetLFGRoles)
        if ok then
            if tank == true then return "TANK" end
            if healer == true then return "HEALER" end
            if damager == true then return "DAMAGER" end
        end
    end

    if UnitGroupRolesAssigned then
        local ok, role = pcall(UnitGroupRolesAssigned, "player")
        if ok then return NormalizePopupRole(role) end
    end
end

local function FindPopupRoleText(frame, depth, seen)
    if not frame or (depth or 0) > 5 then return nil end
    seen = seen or {}
    if seen[frame] then return nil end
    seen[frame] = true

    if frame.GetRegions then
        for _, region in ipairs({ frame:GetRegions() }) do
            if region and region.IsObjectType and region:IsObjectType("FontString") and region.GetText then
                local ok, text = pcall(region.GetText, region)
                text = ok and type(text) == "string" and text:lower() or ""
                if text == "damage" or text == "dps" or text == "healer" or text == "tank"
                    or text:find("damage", 1, true) or text:find("healer", 1, true) then
                    return region
                end
            end
        end
    end

    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            local result = FindPopupRoleText(child, (depth or 0) + 1, seen)
            if result then return result end
        end
    end
end

-- Only the role check popups get the KUI assigned-role icon. The ready/PvP
-- dialogs have their own (or no) role art: LFGDungeonReadyPopup is handled by
-- RestoreLFGProposalRoleIcon and PVPReadyDialog's native icon must stay hidden.
local ROLE_CHECK_ICON_POPUPS = { RolePollPopup = true, LFDRoleCheckPopup = true }

local function RestoreRoleCheckPopupIcon(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    local frameName = frame.GetName and frame:GetName()
    if not (frameName and ROLE_CHECK_ICON_POPUPS[frameName]) then return end

    local role = GetRoleCheckPopupRole(frame)
    if not role then
        local roleText = FindPopupRoleText(frame, 0)
        local ok, text = roleText and pcall(roleText.GetText, roleText)
        text = ok and type(text) == "string" and text:lower() or ""
        if text:find("damage", 1, true) or text == "dps" then
            role = "DAMAGER"
        elseif text:find("heal", 1, true) then
            role = "HEALER"
        elseif text:find("tank", 1, true) then
            role = "TANK"
        end
    end

    local object = frame.RoleIcon or frame.roleIcon or frame.RoleIconTexture
    local texture = object

    if object and not object.SetTexture then
        texture = object.Icon or object.Texture or object.texture
    end

    if not texture and object and object.CreateTexture then
        texture = object._ktAssignedRoleIcon
        if not texture then
            texture = object:CreateTexture(nil, "ARTWORK", nil, 7)
            texture:SetSize(24, 24)
            texture:SetPoint("CENTER")
            object._ktAssignedRoleIcon = texture
        end
    end

    if not texture then
        texture = frame._ktAssignedRoleIcon
        -- Without a role line to sit beside, the icon would float over the
        -- role buttons, which already show the checked role.
        local roleText = not texture and FindPopupRoleText(frame, 0)
        if roleText then
            texture = frame:CreateTexture(nil, "ARTWORK", nil, 7)
            texture:SetSize(24, 24)
            texture:SetPoint("RIGHT", roleText, "LEFT", -8, 0)
            frame._ktAssignedRoleIcon = texture
        end
    end

    if role and texture and texture.SetTexture then
        texture:SetTexture(LFG_PROPOSAL_ROLE_ICONS[role])
        texture:SetTexCoord(0, 1, 0, 1)
    end

    if texture then
        texture._ktKuiPopupArt = true
        if texture.SetDrawLayer then texture:SetDrawLayer("ARTWORK", 7) end
        if texture.SetAlpha then texture:SetAlpha(1) end
        -- Only show our own icon; Blizzard decides the visibility of its regions.
        local ownTexture = texture == frame._ktAssignedRoleIcon
            or (object and texture == object._ktAssignedRoleIcon)
        if ownTexture and texture.Show then texture:Show() end
    end
    if object and object ~= texture then
        if object.SetAlpha then object:SetAlpha(1) end
    end
end
local function SkinNamedDialog(frame)

    if not S:IsWindowEnabled("popups") then return end

    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end

    local preserveArtwork = IsQueueReadyDialog(frame)

    if preserveArtwork then

        PreserveQueueReadyArtwork(frame, 4, frame)

    end

    if preserveArtwork then
        -- Keep the dungeon artwork, but replace the native outer chrome with
        -- the accent border below. Proposal role/member indicators are native
        -- textures too, so never pass this frame through the generic stripper.
        for _, key in ipairs({ "NineSlice", "Border", "BorderFrame" }) do
            local chrome = frame[key]
            if chrome and chrome.SetAlpha then chrome:SetAlpha(0) end
        end
        HideQueueReadyNativeChrome(frame)
    else
        AlphaStripTextures(frame, false, false)
    end

    EnsureSurface(frame, {

        insetLeft = 0,

        insetTop = 0,

        insetRight = 0,

        insetBottom = 0,

        alpha = preserveArtwork and 1 or nil,

        artworkShade = preserveArtwork,

        solidBackground = preserveArtwork,

    })

    RefreshSurface(frame)

    if preserveArtwork then

        RefreshQueueReadyArtwork(frame)

        C_Timer.After(0, function() RefreshQueueReadyArtwork(frame) end)

        C_Timer.After(0.05, function() RefreshQueueReadyArtwork(frame) end)

        C_Timer.After(0.20, function() RefreshQueueReadyArtwork(frame) end)

    end

    StyleText(frame)

    StylePopupButtons(frame)
    if preserveArtwork then
        EnsureQueueReadyAccentBorder(frame)
        local closeButton = frame.CloseButton
            or (frame == _G.LFGDungeonReadyPopup and _G.LFGDungeonReadyPopupCloseButton)
            or (frame == _G.LFGDungeonReadyDialog and _G.LFGDungeonReadyDialogCloseButton)
        if closeButton then
            S:HandleCloseButton(closeButton)
            if closeButton.SetFrameLevel and frame.GetFrameLevel then
                closeButton:SetFrameLevel(frame:GetFrameLevel() + 25)
            end
        end
    end

    RestoreRoleCheckPopupIcon(frame)

    RefreshPopupRoleFeedback(frame)

    C_Timer.After(0, function() RefreshPopupRoleFeedback(frame) end)

    C_Timer.After(0, function() RestoreRoleCheckPopupIcon(frame) end)

    C_Timer.After(0.05, function() RestoreRoleCheckPopupIcon(frame) end)

    C_Timer.After(0.20, function() RestoreRoleCheckPopupIcon(frame) end)

    C_Timer.After(0.05, function() RefreshPopupRoleFeedback(frame) end)
    if preserveArtwork then
        RestoreLFGProposalRoleIcon(frame)
        C_Timer.After(0, function() RestoreLFGProposalRoleIcon(frame) end)
        C_Timer.After(0.05, function() RestoreLFGProposalRoleIcon(frame) end)
        C_Timer.After(0.20, function() RestoreLFGProposalRoleIcon(frame) end)
    end

    local function StyleChildText(child)
        if not child then return end
        StyleText(child)
        if child.GetChildren then
            for _, sub in ipairs({ child:GetChildren() }) do
                StyleChildText(sub)
            end
        end
    end

    StyleChildText(frame)

end



local function EnsureReadyCheckAccentBorder(frame, shown)

    if not frame then return end



    local border = frame._ktReadyCheckAccentBorder

    if shown == false then

        if border then

            for _, edge in ipairs(border) do

                edge:Hide()

            end

        end

        return

    end



    if not border then

        border = {}

        for i = 1, 4 do

            border[i] = frame:CreateTexture(nil, "OVERLAY")

        end

        border[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)

        border[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border[1], 2) else border[1]:SetHeight(2) end

        border[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)

        border[2]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)

        if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border[2], 2) else border[2]:SetHeight(2) end

        border[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)

        border[3]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)

        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border[3], 2) else border[3]:SetWidth(2) end

        border[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

        border[4]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)

        if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border[4], 2) else border[4]:SetWidth(2) end

        frame._ktReadyCheckAccentBorder = border

    end



    local r, g, b = GetAccent(1)

    for _, edge in ipairs(border) do

        edge:SetColorTexture(r, g, b, 1)

        edge:Show()

    end

end



local function EnsureReadyCheckSurface(frame, shown)

    if not frame then return end



    local background = frame._ktReadyCheckBackground

    if shown == false then

        if background then background:Hide() end
        HidePopupArtwork(frame)

        return

    end



    if not background then
        background = frame:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints(frame)
        background._ktKuiPopupArt = true
        frame._ktReadyCheckBackground = background
    end

    -- ReadyCheckFrame is shared by the incoming and self-started routes. The
    -- self-started route can arrive without Blizzard's normal backdrop, so
    -- keep the complete surface on the same KUI window color instead of
    -- leaving the lower panel as an opaque black rectangle.
    local windowColor = S:GetWindowBackgroundColor(false)
    background:SetColorTexture(
        windowColor[1] or 0.05,
        windowColor[2] or 0.05,
        windowColor[3] or 0.05,
        windowColor[4] or 0.98
    )
    background:Show()
    -- Same Settings artwork as the other popups; the flat fill only remains
    -- visible when the shared surface helper is unavailable.
    background:SetAlpha(ApplyPopupArtwork(frame, frame, windowColor) and 0 or 1)



    if frame.SetFrameStrata then

        pcall(frame.SetFrameStrata, frame, "DIALOG")

    end

end



local function ShouldShowReadyCheckPrompt(frame)
    if not frame then return false end

    local initiator = frame._ktReadyCheckInitiator or frame.initiator

    -- OnShow can run before READY_CHECK supplies the initiator. Treat that
    -- unsettled state as non-prompt; the event timers restyle it once known.
    -- Listener visibility cannot discriminate the route because NorthernSky
    -- also keeps that listener shown as an anchor for the initiator.
    if not initiator or (issecretvalue and issecretvalue(initiator)) then
        return false
    end

    local playerGUID = _G.UnitGUID and _G.UnitGUID("player")
    if playerGUID and initiator == playerGUID then return false end

    if UnitIsUnit then
        local ok, isPlayer = pcall(UnitIsUnit, initiator, "player")
        if ok and not (issecretvalue and issecretvalue(isPlayer)) and isPlayer then
            return false
        end
    end

    local playerName = _G.UnitName and _G.UnitName("player")
    if playerName and initiator == playerName then return false end

    local realm = (_G.GetNormalizedRealmName and _G.GetNormalizedRealmName())
        or (_G.GetRealmName and _G.GetRealmName())
    if type(realm) == "string" then
        realm = realm:gsub("%s+", "")
    end
    if playerName and realm and initiator == (playerName .. "-" .. realm) then
        return false
    end

    -- A settled, readable initiator that is not the player needs the prompt.
    return true
end

local function GetReadyCheckPortrait(frame)
    return _G.ReadyCheckPortrait
        or _G.ReadyCheckFramePortrait
        or (frame and (frame.portrait or frame.Portrait))
end

local function GetReadyCheckPrimaryText(frame)
    return _G.ReadyCheckFrameText
        or (frame and (frame.Text or frame.text or frame.Message or frame.message))
end

local function EnsureReadyCheckPortrait(frame)
    local portrait = GetReadyCheckPortrait(frame)
    if not (frame and portrait) then return end

    local blizzardFrames = KT:GetModule("BlizzardFrames", true)
    if blizzardFrames and blizzardFrames.RefreshReadyCheckPortrait then
        blizzardFrames:RefreshReadyCheckPortrait(frame.initiator or frame.unit or frame.displayedUnit)
    end

    -- Strip Blizzard's own circular/side textures on the portrait so only our
    -- square KUI surface + accent border remain (no leftover orange ring and no
    -- undarkened original artwork behind the portrait).
    if portrait.GetRegions then
        for i = 1, select("#", portrait:GetRegions()) do
            local region = select(i, portrait:GetRegions())
            if region and region.IsObjectType and region:IsObjectType("Texture")
                and not region._ktKuiPopupArt and region.SetAlpha
            then
                pcall(region.SetAlpha, region, 0)
                pcall(region.Hide, region)
            end
        end
    end
    if portrait.Border and portrait.Border.SetAlpha then
        portrait.Border:SetAlpha(0)
    end

    pcall(portrait.ClearAllPoints, portrait)
    pcall(portrait.SetPoint, portrait, "TOPLEFT", frame, "TOPLEFT", 16, -18)
    pcall(portrait.SetSize, portrait, 44, 44)
    if portrait.SetDrawLayer then
        pcall(portrait.SetDrawLayer, portrait, "ARTWORK", 7)
    end
    if portrait.SetTexCoord then
        pcall(portrait.SetTexCoord, portrait, 0.1, 0.9, 0.1, 0.9)
    end
    if portrait.SetAlpha then portrait:SetAlpha(1) end
    if portrait.Show then portrait:Show() end
    portrait._ktKuiPopupArt = true

    local background = frame._ktReadyCheckPortraitBackground
    if not background then
        background = frame:CreateTexture(nil, "ARTWORK", nil, 5)
        background:SetTexture(BLANK_TEX)
        background._ktKuiPopupArt = true
        frame._ktReadyCheckPortraitBackground = background
    end
    background:ClearAllPoints()
    background:SetPoint("TOPLEFT", portrait, "TOPLEFT", -2, 2)
    background:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 2, -2)
    background:SetColorTexture(0.025, 0.028, 0.035, 1)
    background:Show()

    local border = frame._ktReadyCheckPortraitBorder
    if not border then
        border = {}
        for index = 1, 4 do
            border[index] = frame:CreateTexture(nil, "OVERLAY", nil, 7)
            border[index]:SetTexture(BLANK_TEX)
            border[index]._ktKuiPopupArt = true
        end
        frame._ktReadyCheckPortraitBorder = border
    end

    local thickness = math_max(2, (S.mult or 1) * 2)
    border[1]:ClearAllPoints()
    border[1]:SetPoint("TOPLEFT", background, "TOPLEFT")
    border[1]:SetPoint("TOPRIGHT", background, "TOPRIGHT")
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border[1], thickness) else border[1]:SetHeight(thickness) end
    border[2]:ClearAllPoints()
    border[2]:SetPoint("BOTTOMLEFT", background, "BOTTOMLEFT")
    border[2]:SetPoint("BOTTOMRIGHT", background, "BOTTOMRIGHT")
    if KT and KT.Pixel then KT.Pixel:SetUnitHeight(border[2], thickness) else border[2]:SetHeight(thickness) end
    border[3]:ClearAllPoints()
    border[3]:SetPoint("TOPLEFT", background, "TOPLEFT")
    border[3]:SetPoint("BOTTOMLEFT", background, "BOTTOMLEFT")
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border[3], thickness) else border[3]:SetWidth(thickness) end
    border[4]:ClearAllPoints()
    border[4]:SetPoint("TOPRIGHT", background, "TOPRIGHT")
    border[4]:SetPoint("BOTTOMRIGHT", background, "BOTTOMRIGHT")
    if KT and KT.Pixel then KT.Pixel:SetUnitWidth(border[4], thickness) else border[4]:SetWidth(thickness) end

    local r, g, b = GetAccent(1)
    for _, edge in ipairs(border) do
        edge:SetColorTexture(r, g, b, 1)
        edge:Show()
    end
end

local function StyleReadyCheckDecisionButton(frame, button, ready)
    if not (frame and button) then return end
    if button.IsForbidden and button:IsForbidden() then return end

    button._ktHideNativeText = true

    StyleButton(button, ready and "accept" or "decline")
    pcall(button.ClearAllPoints, button)
    pcall(button.SetHeight, button, 30)
    if ready then
        pcall(button.SetPoint, button, "BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 12)
        pcall(button.SetPoint, button, "BOTTOMRIGHT", frame, "BOTTOM", -4, 12)
    else
        pcall(button.SetPoint, button, "BOTTOMLEFT", frame, "BOTTOM", 4, 12)
        pcall(button.SetPoint, button, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 12)
    end

    local nativeText = button.GetFontString and button:GetFontString()
    if nativeText and nativeText ~= button._ktReadyCheckDecisionLabel then
        nativeText:SetAlpha(0)
        nativeText:SetText("")
    end
    if button.SetText then button:SetText("") end
    
    if not button._ktReadyCheckTextHooked then
        hooksecurefunc(button, "SetText", function(self, text)
            if self._ktHideNativeText and text and text ~= "" then
                self:SetText("")
            end
        end)
        button._ktReadyCheckTextHooked = true
    end

    local icon = button._ktReadyCheckDecisionIcon
    if not icon then
        icon = button:CreateTexture(nil, "OVERLAY", nil, 7)
        icon:SetSize(18, 18)
        icon:SetPoint("LEFT", button, "LEFT", 10, 0)
        icon._ktKuiPopupArt = true
        button._ktReadyCheckDecisionIcon = icon
    end
    icon:SetTexture(ready and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
    icon:SetTexCoord(0, 1, 0, 1)
    icon:SetDesaturated(false)
    icon:SetVertexColor(1, 1, 1, 1)
    icon:SetAlpha(1)
    icon:Show()

    local label = button._ktReadyCheckDecisionLabel
    if not label then
        label = button:CreateFontString(nil, "OVERLAY")
        label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        label:SetPoint("RIGHT", button, "RIGHT", -8, 0)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label._ktReadyCheckDecisionLabel = true
        button._ktReadyCheckDecisionLabel = label
    end
    label:SetFont(KT.FONT_PATH or FONT, 11, "OUTLINE")
    label:SetText(ready and (_G.READY or _G.YES or "Ready") or (_G.NOT_READY or _G.NO or "Not Ready"))
    label:SetTextColor(0.96, 0.96, 0.98, 1)
    label:SetAlpha(1)
    label:Show()
end

local function LayoutReadyCheckContent(frame)
    if not frame then return end

    local width = frame.GetWidth and frame:GetWidth() or 0
    local height = frame.GetHeight and frame:GetHeight() or 0
    if width < 286 then pcall(frame.SetWidth, frame, 286) end
    if height < 142 then pcall(frame.SetHeight, frame, 142) end

    EnsureReadyCheckPortrait(frame)

    local message = GetReadyCheckPrimaryText(frame)

    local function HideNativeTitleRecursively(f, depth)
        if not f or (depth or 0) > 5 then return end
        if f.GetRegions then
            for i = 1, select("#", f:GetRegions()) do
                local region = select(i, f:GetRegions())
                if region and region.IsObjectType and region:IsObjectType("FontString") then
                    if region ~= message and region ~= frame._ktReadyCheckTitle then
                        local text = region.GetText and region:GetText()
                        local isDecisionLabel = region._ktReadyCheckDecisionLabel
                        -- Robust native-title detection: the exact match misses
                        -- localized/uppercase variants ("READY CHECK"/"READY CH").
                        -- Match the tokens regardless of case so the stale native
                        -- title never renders clipped behind the KUI portrait.
                        local lower = text and text:lower() or ""
                        local startsReady = lower:sub(1, 5) == "ready"
                        local isNativeTitle = (text == _G.READY_CHECK or text == "Ready Check")
                            or startsReady
                        isNativeTitle = isNativeTitle and not isDecisionLabel
                        if isNativeTitle then
                            region:SetAlpha(0)
                            region:SetText("")
                            if not region._ktReadyCheckTextHooked then
                                hooksecurefunc(region, "SetText", function(self, t)
                                    local lo = t and t:lower() or ""
                                    if t == _G.READY_CHECK or t == "Ready Check"
                                        or lo:sub(1, 5) == "ready" then
                                        self:SetText("")
                                    end
                                end)
                                region._ktReadyCheckTextHooked = true
                            end
                        else
                            -- Fallback: any remaining non-empty FontString in the
                            -- left portrait column is a stale clone; hide it so it
                            -- cannot overlay the portrait.
                            local _, _, _, x, _ = region:GetPoint()
                            if not isDecisionLabel and (x or 0) < 60 and region:GetText() ~= "" then
                                region:SetAlpha(0)
                                region:SetText("")
                            end
                        end
                    end
                end
            end
        end
        if f.GetChildren then
            for _, child in ipairs({ f:GetChildren() }) do
                HideNativeTitleRecursively(child, (depth or 0) + 1)
            end
        end
    end
    -- The listener TitleContainer renders above ReadyCheckFrame, so host the
    -- replacement title there instead of below the native chrome.
    local listener = _G.ReadyCheckListenerFrame or frame.ListenerFrame or frame.Listener
    HideNativeTitleRecursively(frame, 0)
    if listener and listener ~= frame then
        HideNativeTitleRecursively(listener, 0)
    end

    local titleHost = listener and listener.TitleContainer or listener or frame
    local title = frame._ktReadyCheckTitle
    if not title then
        title = titleHost:CreateFontString(nil, "OVERLAY")
        title:SetPoint("TOPLEFT", frame, "TOPLEFT", 72, -16)
        title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -16)
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        frame._ktReadyCheckTitle = title
    end
    title:SetFont(KT.FONT_PATH or FONT, 13, "OUTLINE")
    title:SetText(_G.READY_CHECK or LText("Ready Check"))
    title:SetTextColor(GetAccent(1))
    title:SetAlpha(1)
    title:Show()

    local message = GetReadyCheckPrimaryText(frame)
    if message and message.SetFont then
        pcall(message.ClearAllPoints, message)
        pcall(message.SetPoint, message, "TOPLEFT", frame, "TOPLEFT", 72, -39)
        pcall(message.SetPoint, message, "TOPRIGHT", frame, "TOPRIGHT", -14, -39)
        pcall(message.SetHeight, message, 40)
        if message.SetJustifyH then message:SetJustifyH("LEFT") end
        if message.SetJustifyV then message:SetJustifyV("TOP") end
        if message.SetWordWrap then message:SetWordWrap(true) end
        message:SetFont(KT.FONT_PATH or FONT, 11, "OUTLINE")
        message:SetTextColor(0.94, 0.94, 0.96, 1)
        message:SetAlpha(1)
        message:Show()
    end

    local yesButton = _G.ReadyCheckFrameYesButton
        or frame.YesButton or frame.ReadyButton or frame.AcceptButton
    local noButton = _G.ReadyCheckFrameNoButton
        or frame.NoButton or frame.NotReadyButton or frame.DeclineButton
    StyleReadyCheckDecisionButton(frame, yesButton, true)
    StyleReadyCheckDecisionButton(frame, noButton, false)
end

local function StyleReadyCheckConsumables(frame)
    frame = frame or _G.NSIReadyCheckConsumables
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end

    local r, g, b = GetAccent(1)
    if frame.SetBackdropBorderColor then
        pcall(frame.SetBackdropBorderColor, frame, r, g, b, 1)
    end

    local closeButton = frame.closeButton
    if closeButton and closeButton.SetBackdropBorderColor then
        pcall(closeButton.SetBackdropBorderColor, closeButton, r, g, b, 1)
    end

    if not frame._ktReadyCheckConsumablesOnShowHooked and frame.HookScript then
        frame:HookScript('OnShow', function(self)
            StyleReadyCheckConsumables(self)
        end)
        frame._ktReadyCheckConsumablesOnShowHooked = true
    end
end

local function HideReadyCheckPromptArt(frame)
    if not frame then return end

    EnsureReadyCheckSurface(frame, false)
    EnsureReadyCheckAccentBorder(frame, false)

    local portrait = GetReadyCheckPortrait(frame)
    if portrait and portrait.Hide then portrait:Hide() end
    if frame._ktReadyCheckPortraitBackground then
        frame._ktReadyCheckPortraitBackground:Hide()
    end
    for _, edge in ipairs(frame._ktReadyCheckPortraitBorder or {}) do
        edge:Hide()
    end
    if frame._ktReadyCheckTitle then
        frame._ktReadyCheckTitle:Hide()
    end

    for _, button in ipairs({
        _G.ReadyCheckFrameYesButton or frame.YesButton or frame.ReadyButton or frame.AcceptButton,
        _G.ReadyCheckFrameNoButton or frame.NoButton or frame.NotReadyButton or frame.DeclineButton,
    }) do
        if button then
            if button._ktReadyCheckDecisionIcon then button._ktReadyCheckDecisionIcon:Hide() end
            if button._ktReadyCheckDecisionLabel then button._ktReadyCheckDecisionLabel:Hide() end
        end
    end
end

local function StripReadyCheckChrome(frame, stripPromptChrome)
    if not frame then return end

    local frameWidth = frame.GetWidth and frame:GetWidth() or 0
    local frameHeight = frame.GetHeight and frame:GetHeight() or 0
    if frame.GetRegions then
        for index = 1, select("#", frame:GetRegions()) do
            local region = select(index, frame:GetRegions())
            if region and region.IsObjectType and region:IsObjectType("Texture")
                and not region._ktKuiPopupArt and region.SetAlpha
            then
                local width, height = region:GetSize()
                local isLargeSurface = frameWidth > 0 and frameHeight > 0
                    and (width or 0) >= frameWidth * 0.65
                    and (height or 0) >= frameHeight * 0.50
                -- Also kill the curved top artwork of the native ReadyCheck that
                -- does not meet the 65% threshold: it renders as a bright arc
                -- above the portrait (with an undarkened Blizzard texture).
                local tx = region.GetTexture and region:GetTexture() or nil
                local isReadyArt = type(tx) == "string"
                    and (tx:find("ReadyCheck", 1, true) or tx:find("readycheck", 1, true))
                if isLargeSurface or isReadyArt then
                    region:SetAlpha(0)
                    if region.Hide then region:Hide() end
                end
            end
        end
    end

    for _, key in ipairs({ "NineSlice", "Border", "BorderFrame", "Background" }) do
        local chrome = frame[key]
        if chrome and not chrome._ktKuiPopupArt then
            if chrome.SetAlpha then chrome:SetAlpha(0) end
            AlphaStripTextures(chrome, true)
        end
    end

    -- The visible Retail Ready Check chrome belongs to the full-size listener
    -- child, not to ReadyCheckFrame. Its portrait NineSlice draws both the grey
    -- title bar and the large gold ring seen above the custom portrait.
    local listener = _G.ReadyCheckListenerFrame or frame.ListenerFrame or frame.Listener
    if listener and not (listener.IsForbidden and listener:IsForbidden()) then
        for _, key in ipairs({ "NineSlice", "Bg" }) do
            local chrome = listener[key]
            if chrome and not chrome._ktKuiPopupArt then
                if chrome.SetAlpha then chrome:SetAlpha(0) end
                if chrome.IsObjectType and chrome:IsObjectType("Texture") then
                    if chrome.Hide then chrome:Hide() end
                else
                    AlphaStripTextures(chrome, true)
                end
            end
        end

        -- PortraitFrameTemplate can add decoration to this container at
        -- runtime. Preserve the marked unit portrait and strip only that
        -- surrounding native artwork.
        local portraitContainer = listener.PortraitContainer
        if portraitContainer then
            AlphaStripTextures(portraitContainer, true)
        end

        -- Retail now hosts the circular portrait ring and grey title bar in
        -- nested listener children. On an incoming prompt strip that texture
        -- hierarchy recursively. The real portrait was marked as KUI artwork
        -- before this function runs, so it remains visible. The leader/results
        -- route is deliberately excluded because its state icons are textures.
        if stripPromptChrome then
            AlphaStripTextures(listener, true, false)
        end
    end
end

local function StyleReadyCheckFrame(frame)
    StyleReadyCheckConsumables()
    if not S:IsWindowEnabled("popups") then return end
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end

    local showPrompt = ShouldShowReadyCheckPrompt(frame)
    if not showPrompt then
        -- The initiator receives no Yes/No prompt. Keep ReadyCheckFrame as an
        -- invisible anchor so external consumable displays can position above
        -- it without leaving KUI's empty black surface behind.
        HideReadyCheckPromptArt(frame)
        return
    end
    EnsureReadyCheckPortrait(frame)
    -- Do not blanket-strip ReadyCheckFrame: the leader/result route stores
    -- readiness indicators in both direct regions and child frames depending
    -- on the Retail build. Remove only large chrome surfaces.
    StripReadyCheckChrome(frame, showPrompt)
    EnsureReadyCheckSurface(frame, true)
    EnsureReadyCheckAccentBorder(frame, true)
    local closeButton = _G.ReadyCheckFrameCloseButton or frame.CloseButton
    if closeButton and not (closeButton.IsForbidden and closeButton:IsForbidden()) then
        pcall(closeButton.ClearAllPoints, closeButton)
        pcall(closeButton.SetPoint, closeButton, "BOTTOM", frame, "BOTTOM", 0, 8)
        local width = frame.GetWidth and frame:GetWidth() or 208
        pcall(closeButton.SetSize, closeButton, math.max(120, math.min(208, width - 24)), 22)
        StyleButton(closeButton, "neutral")
    end

    local function StyleChildText(child, depth)
        if not child or (depth or 0) > 5 then return end
        StyleText(child)
        if child.GetChildren then
            for _, grandChild in ipairs({ child:GetChildren() }) do
                StyleChildText(grandChild, (depth or 0) + 1)
            end
        end
    end
    StyleChildText(frame, 0)
    LayoutReadyCheckContent(frame)
end

local function LayoutReadyCheckFrame(frame)
    if not frame then return end
    StyleReadyCheckFrame(frame)
end
local STATIC_POPUPS = {
    "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
}

local NAMED_DIALOGS = {
    "RolePollPopup",
    "LFDRoleCheckPopup",
    "LFGInvitePopup",
    "LFGDungeonReadyPopup",
    "PVPReadyDialog",
    "DeathReleaseDialog",
    "ResurrectDialog",
    "RecruitAFriendFrameInvitePopup",
}
local NAMED_DIALOG_SET = {}
for _, name in ipairs(NAMED_DIALOGS) do NAMED_DIALOG_SET[name] = true end

local function ReskinStaticPopup(frame)
    if not frame then return end
    -- Do NOT call SkinStaticPopup synchronously here.  When this runs inside
    -- HookScript("OnShow") it shares Blizzard's protected execution context.
    -- Any cosmetic write (SetAlpha, SetFont, HookScript) in that context
    -- dirties UIParent's layout and taints a later ActionButton update,
    -- causing 91 000+ "SetCooldown secret values" / ADDON_ACTION_BLOCKED
    -- errors on MultiBar buttons.  The deferred timers already re-skin the
    -- frame safely on the next frame in a clean context.
    C_Timer.After(0, function() SkinStaticPopup(frame) end)
    C_Timer.After(0.03, function() SkinStaticPopup(frame) end)
    C_Timer.After(0.10, function() SkinStaticPopup(frame) end)
end

local function SkinAllStaticPopups()
    for _, name in ipairs(STATIC_POPUPS) do
        local frame = _G[name]
        if frame then
            ReskinStaticPopup(frame)
            if not frame._ktStaticPopupOnShowHooked then
                frame:HookScript("OnShow", ReskinStaticPopup)
                frame._ktStaticPopupOnShowHooked = true
            end
        end
    end
end
local function SkinShownStaticPopups()
    for _, name in ipairs(STATIC_POPUPS) do
        local frame = _G[name]
        if frame and frame:IsShown() then
            SkinStaticPopup(frame)
        end
    end
end
-- Same rule as ReskinStaticPopup: these dialogs are shown by Blizzard's
-- queue, death and resurrect flows, so their OnShow hook only schedules work.
local function ReskinNamedDialog(frame)
    if not frame then return end
    C_Timer.After(0, function() SkinNamedDialog(frame) end)
end

local function SkinAllNamedDialogs()
    for _, name in ipairs(NAMED_DIALOGS) do
        local frame = _G[name]
        if frame then
            SkinNamedDialog(frame)
            if not frame._ktPopupOnShowHooked then
                frame:HookScript("OnShow", ReskinNamedDialog)
                frame._ktPopupOnShowHooked = true
            end
        end
    end
end

local function SkinPopups()
    if not S:IsWindowEnabled("popups") then return end

    SkinAllStaticPopups()
    SkinAllNamedDialogs()
    RestoreAllLFGProposalRoleIcons()

    for _, frame in ipairs({ _G.LFGDungeonReadyDialog, _G.LFGDungeonReadyPopup }) do
        if frame and not frame._ktLFGRoleIconOnShowHooked then
            frame:HookScript("OnShow", function(self)
                C_Timer.After(0, function() RestoreLFGProposalRoleIcon(self) end)
                C_Timer.After(0.05, function() RestoreLFGProposalRoleIcon(self) end)
                C_Timer.After(0.20, function() RestoreLFGProposalRoleIcon(self) end)
            end)
            frame._ktLFGRoleIconOnShowHooked = true
        end
    end

    local readyCheckFrame = _G.ReadyCheckFrame
    StyleReadyCheckFrame(readyCheckFrame)
    if readyCheckFrame and not readyCheckFrame._ktReadyCheckOnShowHooked then
        readyCheckFrame:HookScript("OnShow", function()
            C_Timer.After(0, function() StyleReadyCheckFrame(readyCheckFrame) end)
            C_Timer.After(0.05, function() StyleReadyCheckFrame(readyCheckFrame) end)
            C_Timer.After(0.20, function() StyleReadyCheckFrame(readyCheckFrame) end)
        end)
        readyCheckFrame:HookScript("OnHide", function(self)
            C_Timer.After(0, function()
                if self:IsShown() then return end
                self._ktReadyCheckInitiator = nil
                HideReadyCheckPromptArt(self)
            end)
        end)
        readyCheckFrame._ktReadyCheckOnShowHooked = true
    end

    if not S._ktStaticPopupHooked then
        -- A popup already on screen can be reused for another dialog without
        -- a new OnShow: repaint the shown ones (the OnShow hook covers the
        -- rest), three passes like ReskinStaticPopup.
        hooksecurefunc("StaticPopup_Show", function()
            C_Timer.After(0, SkinShownStaticPopups)
            C_Timer.After(0.03, SkinShownStaticPopups)
            C_Timer.After(0.10, SkinShownStaticPopups)
        end)
        if _G.StaticPopupSpecial_Show then
            -- Only the dialogs this file owns: other windows shown this way
            -- (guild invite, pet battle queue, wardrobe set editor, housing)
            -- have their own skins and switches.
            hooksecurefunc("StaticPopupSpecial_Show", function(frame)
                local name = frame and frame.GetName and frame:GetName()
                if not (name and NAMED_DIALOG_SET[name]) then return end
                C_Timer.After(0, function() SkinNamedDialog(frame) end)
            end)
        end
        S._ktStaticPopupHooked = true
    end

    if not S._ktPopupEventFrame then
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_LOGIN")
        f:RegisterEvent("GROUP_ROSTER_UPDATE")
        f:RegisterEvent("LFG_ROLE_CHECK_SHOW")
        f:RegisterEvent("LFG_PROPOSAL_SHOW")
        f:RegisterEvent("LFG_PROPOSAL_UPDATE")
        f:RegisterEvent("LFG_PROPOSAL_FAILED")
        f:RegisterEvent("LFG_PROPOSAL_SUCCEEDED")
        f:RegisterEvent("READY_CHECK")
        f:SetScript("OnEvent", function(_, event, ...)
            if event == "LFG_PROPOSAL_FAILED" or event == "LFG_PROPOSAL_SUCCEEDED" then
                -- The proposal is over: do not carry its role into the next one.
                cachedLFGProposalRole = nil
            elseif event == "READY_CHECK" then
                local readyCheckFrame = _G.ReadyCheckFrame
                if readyCheckFrame then
                    readyCheckFrame._ktReadyCheckInitiator = ...
                end
                C_Timer.After(0, function() StyleReadyCheckFrame(_G.ReadyCheckFrame) end)
                C_Timer.After(0.05, function() StyleReadyCheckFrame(_G.ReadyCheckFrame) end)
                C_Timer.After(0.20, function() StyleReadyCheckFrame(_G.ReadyCheckFrame) end)
            elseif event == "LFG_PROPOSAL_SHOW" or event == "LFG_PROPOSAL_UPDATE" then
                C_Timer.After(0, function()
                    SkinAllNamedDialogs()
                    RestoreAllLFGProposalRoleIcons()
                end)
                C_Timer.After(0.05, RestoreAllLFGProposalRoleIcons)
                C_Timer.After(0.20, RestoreAllLFGProposalRoleIcons)
            else
                C_Timer.After(0, function()
                    SkinAllNamedDialogs()
                    RestoreAllLFGProposalRoleIcons()
                end)
            end
        end)
        S._ktPopupEventFrame = f
    end
end

S:RegisterWindow("popups", { name = "Popups", label = "Popups / Dialogs", apply = SkinPopups })
