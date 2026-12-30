local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
local S = KT:GetModule("Skins", true)
if not S then return end

local _G = _G
local hooksecurefunc = hooksecurefunc
local pairs, ipairs, next = pairs, ipairs, next
local unpack = unpack or table.unpack
local GetProfessionInfo = GetProfessionInfo
local C_SpellBook_GetSpellBookItemInfo = C_SpellBook and C_SpellBook.GetSpellBookItemInfo
local SpellBookSpellBank = Enum and Enum.SpellBookSpellBank
local ProfessionsUpdateButtons
local HandleProfessionSpellButton
local C_Timer = _G.C_Timer
local tostring = tostring
local string_format = string.format
local PROFESSION_BAR_FILL = "Interface\\Spellbook\\Professions-Progress-Fill"

-- The six profession entries. 12.1.7 keeps them as keys of
-- ProfessionsBookFrame.ProfessionsContentFrame instead of globals.
local PROFESSION_KEYS = {
    "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1",
    "SecondaryProfession2", "SecondaryProfession3", "SecondaryProfession4",
}

local function GetProfessionEntry(key)
    local entry = _G[key]
    if not entry then
        local book = _G.ProfessionsBookFrame
        local content = book and book.ProfessionsContentFrame
        entry = content and content[key]
    end
    if entry then entry._ktProfessionKey = key end
    return entry
end

local function SetNativeArtwork(texture, alpha, brightness, desaturation, preserveVisibility)
    -- The window's own brightness, desaturation and alpha (S:ToneNativeArt);
    -- alpha 0 still hides the art.
    if not texture or S:IsKuiSurfaceRegion(texture) then return end
    if (alpha or 1) <= 0 then
        if texture.SetAlpha then texture:SetAlpha(0) end
        return
    end
    S:ToneNativeArt(texture, false, preserveVisibility, brightness or 1, desaturation or 0, alpha or 1)
end

local function HideDecorObject(object)
    if not object or object._ktDecorHidden then return end

    if object.SetTexture then
        object:SetTexture("")
    end

    object:SetAlpha(0)
    object:Hide()

    -- Midnight 12.x: Never call Hide() inside a Show hook.
    if object.Show then
        hooksecurefunc(object, "Show", function(self)
            self:SetAlpha(0)
        end)
    end

    object._ktDecorHidden = true
end

local function HideProfessionDecorations(frame)
    if not frame then return end

    local frameName = frame.GetName and frame:GetName()
    for _, suffix in ipairs({
        "Border", "Ring", "IconBorder", "IconRing", "IconMask",
        "CircleMask", "Circle", "CircleBackground", "Highlight",
        "PortraitRing", "PortraitRingQuality",
    }) do
        HideDecorObject(frame[suffix] or (frameName and _G[frameName..suffix]))
    end
end

local function HideNamedObjects(prefix, suffixes)
    if not prefix then return end

    for _, suffix in ipairs(suffixes) do
        HideDecorObject(_G[prefix..suffix])
    end
end

local function HideChildrenByName(frame, patterns, ignoreObject)
    if not (frame and frame.GetChildren) then return end

    for _, child in ipairs({frame:GetChildren()}) do
        if child and child ~= ignoreObject and child.GetName then
            local name = child:GetName()
            if name then
                local lowerName = string.lower(name)
                for _, pattern in ipairs(patterns) do
                    if string.find(lowerName, pattern, 1, true) then
                        HideDecorObject(child)
                        break
                    end
                end
            end
        end
    end
end

local function HideRegionsExcept(frame, allowedTexture)
    if not frame or not frame.GetRegions then return end
    for _, region in ipairs({ frame:GetRegions() }) do
        if region ~= allowedTexture and region.IsObjectType then
            if region:IsObjectType("Texture") then
                region:SetAlpha(0)
                region:Hide()
            elseif region:IsObjectType("MaskTexture") then
                region:Hide()
            end
        end
    end
end

local function ProfDebug(msg)
    if KT and KT.Print then
        KT:Print("|cff88ccff[ktprofdebug]|r " .. msg)
    end
end

local function DumpFrameSummary(frame, label)
    if not frame then
        ProfDebug((label or "frame") .. ": nil")
        return
    end

    local name = frame.GetName and frame:GetName() or tostring(frame)
    local shown = frame.IsShown and frame:IsShown() and "shown" or "hidden"
    local width = frame.GetWidth and math.floor(frame:GetWidth() or 0) or 0
    local height = frame.GetHeight and math.floor(frame:GetHeight() or 0) or 0
    ProfDebug(string_format("%s => %s [%s] %dx%d", label or "frame", name or "?", shown, width, height))

    if frame.GetRegions then
        local count = 0
        for _, region in ipairs({frame:GetRegions()}) do
            if region and region.IsObjectType and (region:IsObjectType("Texture") or region:IsObjectType("MaskTexture")) then
                count = count + 1
                if count <= 12 then
                    local rname = region.GetName and region:GetName() or tostring(region)
                    local rtype = region:IsObjectType("MaskTexture") and "Mask" or "Texture"
                    local alpha = region.GetAlpha and region:GetAlpha() or 0
                    local shownRegion = region.IsShown and region:IsShown() and "shown" or "hidden"
                    local tex = region.GetTexture and region:GetTexture()
                    ProfDebug(string_format("  region %d: %s [%s,%s] alpha=%.2f tex=%s", count, rname or "?", rtype, shownRegion, alpha or 0, tostring(tex)))
                end
            end
        end
    end

    if frame.GetChildren then
        local index = 0
        for _, child in ipairs({frame:GetChildren()}) do
            index = index + 1
            if index <= 12 then
                local cname = child.GetName and child:GetName() or tostring(child)
                local cshown = child.IsShown and child:IsShown() and "shown" or "hidden"
                local ctype = child.GetObjectType and child:GetObjectType() or "?"
                ProfDebug(string_format("  child %d: %s [%s,%s]", index, cname or "?", ctype, cshown))
            end
        end
    end
end

local function DumpProfessionsDebug()
    ProfDebug("===== ProfessionsBook Debug =====")
    DumpFrameSummary(_G.ProfessionsBookFrame, "ProfessionsBookFrame")
    local primary1, primary2 = GetProfessionEntry("PrimaryProfession1"), GetProfessionEntry("PrimaryProfession2")
    local secondary1, secondary2 = GetProfessionEntry("SecondaryProfession1"), GetProfessionEntry("SecondaryProfession2")
    DumpFrameSummary(primary1, "PrimaryProfession1")
    DumpFrameSummary(primary2, "PrimaryProfession2")
    DumpFrameSummary(secondary1, "SecondaryProfession1")
    DumpFrameSummary(secondary2, "SecondaryProfession2")
    DumpFrameSummary(primary2 and primary2.SpellButton1, "PrimaryProfession2.SpellButton1")
    DumpFrameSummary(primary2 and primary2.SpellButton2, "PrimaryProfession2.SpellButton2")
    DumpFrameSummary(secondary1 and secondary1.SpellButton1, "SecondaryProfession1.SpellButton1")
    DumpFrameSummary(_G.ProfessionsBookFrameTutorialButton, "ProfessionsBookFrameTutorialButton")
    ProfDebug("===== End ProfessionsBook Debug =====")
end

local function InnerBackdrop(frame)
    if frame and not frame.backdrop then
        S:CreateFlatBackdrop(frame)
    end
    if frame and frame.backdrop then
        S:RegisterBlizzardWindowBackground(frame.backdrop)
    end
end

local function SkinProfessionEntry(prof)
    if not prof then return end
    local profName = prof._ktProfessionKey or (prof.GetName and prof:GetName())
    local isSecondary = profName and string.find(profName, "SecondaryProfession", 1, true)

    if not prof._ktProfessionEntryStripped then
        S:StripTextures(prof)
        prof._ktProfessionEntryStripped = true
    end

    HideProfessionDecorations(prof)
    HideRegionsExcept(prof, prof.icon)
    
    if not prof.backdrop then
        prof.backdrop = CreateFrame("Frame", nil, prof, "BackdropTemplate")
        prof.backdrop:SetFrameLevel(prof:GetFrameLevel() - 1 < 1 and 1 or prof:GetFrameLevel() - 1)
        prof.backdrop:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        if KT and KT.Pixel then KT.Pixel:Backdrop(prof.backdrop) end
        prof.backdrop:SetBackdropColor(0, 0, 0, 0.6)
        prof.backdrop:SetBackdropBorderColor(0, 0, 0, 1)
        prof.backdrop:SetPoint("TOPLEFT", prof, "TOPLEFT", 0, 0)
        prof.backdrop:SetPoint("BOTTOMRIGHT", prof, "BOTTOMRIGHT", 0, 0)
        if prof.icon then
            prof.backdrop:SetPoint("TOPLEFT", prof.icon, "TOPLEFT", -8, 8)
        end
    end
    prof.backdrop:Show()

    HideNamedObjects(prof.GetName and prof:GetName(), {
        "Left", "Middle", "Right",
        "LeftSeparator", "MiddleSeparator", "RightSeparator",
        "Background", "BackgroundLeft", "BackgroundRight",
        "Top", "Bottom", "Header", "HeaderLeft", "HeaderRight",
    })
    HideChildrenByName(prof, {
        "border", "ring", "circle", "portrait", "background", "separator", "frame",
    }, prof.icon and prof.icon:GetParent())

    local missingBg = prof.missingBackground or prof.MissingBackground
    if missingBg then missingBg:Hide() end
    
    local missingHeader = prof.missingHeader or prof.MissingHeader
    if missingHeader then
        S:HandleFont(missingHeader)
        missingHeader:SetTextColor(1, 0.82, 0, 1)
    end
    
    local missingText = prof.missingText or prof.MissingText
    if missingText then
        S:HandleFont(missingText)
        missingText:SetTextColor(1, 1, 1, 1)
    end
    -- 12.1.7 renamed the keys (ProfessionName, StatusBar, Rank).
    local nameText = prof.professionName or prof.ProfessionName
    if nameText then
        S:HandleFont(nameText)
        nameText:ClearAllPoints()
        if isSecondary then
            nameText:SetPoint("TOPLEFT", prof, "TOPLEFT", 0, -2)
            nameText:SetWidth(125)
        else
            nameText:SetPoint("TOPLEFT", 100, -4)
        end
        nameText:SetJustifyH("LEFT")
    end

    local bar = prof.statusBar or prof.StatusBar
    if bar then
        S:StripTextures(bar)
        S:HandleStatusBar(bar)
        bar:SetHeight(14)
        -- Keep Blizzard's own profession fill (the template sets no BarColor),
        -- not the accent color: StripTextures also faded the bar texture.
        bar:SetStatusBarTexture(PROFESSION_BAR_FILL)
        bar:SetStatusBarColor(1, 1, 1, 1)
        local fill = bar:GetStatusBarTexture()
        if fill then fill:SetAlpha(1) end
        S:CreateBackdrop(bar)

        local a, b, c, _, e = bar:GetPoint()
        if a then
            bar:ClearAllPoints()
            bar:SetPoint(a, b, c, 0, e or 0)
        end

        if bar.rankText then
            S:HandleFont(bar.rankText)
            bar.rankText:ClearAllPoints()
            bar.rankText:SetPoint("CENTER")
        end
    end

    local rank = prof.rank or prof.Rank
    local statusBar = prof.statusBar or prof.StatusBar
    local profNameElement = prof.professionName or prof.ProfessionName
    
    if rank and statusBar and profNameElement then
        local anchor = select(1, statusBar:GetPoint())
        rank:ClearAllPoints()
        if isSecondary then
            rank:SetPoint("TOPLEFT", profNameElement, "BOTTOMLEFT", 0, -2)
            rank:SetWidth(125)
        elseif anchor == "BOTTOMLEFT" then
            rank:SetPoint("BOTTOMLEFT", statusBar, "TOPLEFT", 0, 4)
        elseif anchor == "TOPLEFT" then
            rank:SetPoint("TOPLEFT", profNameElement, "BOTTOMLEFT", 0, -20)
        end
        S:HandleFont(rank)
        rank:SetJustifyH("LEFT")
    end

    local unlearn = prof.unlearn or prof.UnlearnButton
    if unlearn then
        unlearn:ClearAllPoints()
        local iconAnchor = prof.icon or prof.Icon or prof.IconTexture
        if iconAnchor then
            unlearn:SetPoint("BOTTOMRIGHT", iconAnchor, "BOTTOMRIGHT", 4, -4)
        else
            unlearn:SetPoint("BOTTOMRIGHT", prof, "BOTTOMRIGHT", -4, 4)
        end
        unlearn:SetSize(16, 16)
        if unlearn.GetRegions then
            for i = 1, select("#", unlearn:GetRegions()) do
                local r = select(i, unlearn:GetRegions())
                -- Keep the red slash; an atlas (Forever's crossmark) keeps its
                -- own coords or the whole sheet shows.
                local atlas = r and r.GetAtlas and r:GetAtlas()
                if r and r.IsObjectType and r:IsObjectType("Texture") and not atlas then
                    r:SetTexCoord(0, 1, 0, 1)
                end
            end
        end
    end

    local icon = prof.icon or prof.Icon or prof.IconTexture
    if icon then
        local iconParent = icon.GetParent and icon:GetParent()

        S:HandleIcon(icon, true)
        icon:SetDesaturated(false)
        icon:SetAlpha(1)
        if icon.backdrop then
            S:SetInside(icon, icon.backdrop, 0)
            icon.backdrop:SetBackdropColor(0, 0, 0, 0)
            icon.backdrop:SetBackdropBorderColor(unpack(S.NEUTRO.border))
        end

        if iconParent and iconParent ~= prof then
            HideProfessionDecorations(iconParent)
            HideRegionsExcept(iconParent, icon)
            HideChildrenByName(iconParent, { "border", "ring", "circle", "portrait", "background" }, icon)
        end

        if prof.backdrop then
            prof.backdrop:Hide()
        end
    end

    for i = 1, 2 do
        local button = prof["SpellButton"..i]
        if button then
            HandleProfessionSpellButton(button)
        end
    end

    ProfessionsUpdateButtons(prof)
end

local function ProfessionButtonUpdate(button)
    if not button or not C_SpellBook_GetSpellBookItemInfo or not SpellBookSpellBank or not button.GetParent then
        return
    end
    local parent = button:GetParent()
    if not parent or not parent.spellOffset then return end

    local info = C_SpellBook_GetSpellBookItemInfo(button:GetID() + parent.spellOffset, SpellBookSpellBank.Player)
    local highlight = button.highlightTexture or (button.GetHighlightTexture and button:GetHighlightTexture())

    HideProfessionDecorations(button)
    if button.GetName then
        HideNamedObjects(button:GetName(), { "Left", "Middle", "Right", "LeftSeparator", "MiddleSeparator",
            "RightSeparator", "Background", "BackgroundLeft", "BackgroundRight", "NameFrame", "NormalTexture",
            "HighlightTexture" })
    end
    HideRegionsExcept(button, button.IconTexture or button.icon)

    if highlight then
        highlight:SetColorTexture(1, 1, 1, (info and info.isPassive) and 0 or 0.18)
    end
end

ProfessionsUpdateButtons = function(frame)
    if not frame then return end
    ProfessionButtonUpdate(frame.SpellButton1)
    ProfessionButtonUpdate(frame.SpellButton2)
end

local function ProfessionsBookFrameUpdate()
    for _, key in ipairs(PROFESSION_KEYS) do
        SkinProfessionEntry(GetProfessionEntry(key))
    end
end

HandleProfessionSpellButton = function(button)
    if not button or button._ktProfessionSpellSkinned then return end

    S:StripTextures(button)
    HideProfessionDecorations(button)
    if button.NameFrame then button.NameFrame:Hide() end
    if button.Border then button.Border:Hide() end
    if button.IconBorder then button.IconBorder:Hide() end
    if button.Ring then button.Ring:Hide() end
    HideNamedObjects(button.GetName and button:GetName(), {
        "Left", "Middle", "Right",
        "LeftSeparator", "MiddleSeparator", "RightSeparator",
        "Background", "BackgroundLeft", "BackgroundRight",
        "NameFrame", "NormalTexture", "HighlightTexture",
    })
    HideChildrenByName(button, { "border", "ring", "background", "separator", "frame" })

    local icon = button.IconTexture or button.icon or button.Icon
    HideRegionsExcept(button, icon)
    if button.Name then button.Name:SetTextColor(1, 1, 1) end
    if button.SubName then button.SubName:SetTextColor(1, 1, 1) end
    if button.SpellName then button.SpellName:SetTextColor(1, 1, 1) end
    if button.SpellSubName then button.SpellSubName:SetTextColor(1, 1, 1) end
    
    if icon then
        local iconParent = icon.GetParent and icon:GetParent()
        S:HandleIcon(icon, true)
        icon:SetDrawLayer("OVERLAY", 7)
        if icon.backdrop then
            S:SetInside(icon, icon.backdrop, 0)
            icon.backdrop:SetBackdropBorderColor(unpack(S.NEUTRO.border))
        end
        if iconParent and iconParent ~= button then
            HideProfessionDecorations(iconParent)
            HideRegionsExcept(iconParent, icon)
            HideChildrenByName(iconParent, { "border", "ring", "background", "separator", "frame" }, icon)
        end
    end

    button:SetCheckedTexture("Interface\\Buttons\\WHITE8x8")
    if button.GetCheckedTexture then
        local checked = button:GetCheckedTexture()
        if checked then
            checked:SetColorTexture(1, 1, 1, 0.2)
            if icon and icon.backdrop then
                S:SetInside(checked, icon.backdrop)
            end
        end
    end

    button:SetPushedTexture("Interface\\Buttons\\WHITE8x8")
    if button.GetPushedTexture then
        local pushed = button:GetPushedTexture()
        if pushed then
            pushed:SetColorTexture(1, 1, 1, 0.3)
            if icon and icon.backdrop then
                S:SetInside(pushed, icon.backdrop)
            end
        end
    end

    local highlight = button.highlightTexture or (button.GetHighlightTexture and button:GetHighlightTexture())
    if not highlight then
        highlight = button:CreateTexture(nil, "HIGHLIGHT")
        button:SetHighlightTexture(highlight)
    end
    button.highlightTexture = highlight

    if highlight and icon and icon.backdrop then
        highlight:SetColorTexture(1, 1, 1, 0.14)
        S:SetInside(highlight, icon.backdrop)
    end

    if button.Name then
        S:HandleFont(button.Name)
        button.Name:SetJustifyH("LEFT")
    end
    if button.spellString then
        S:HandleFont(button.spellString)
        if icon and icon.backdrop then
            button.spellString:ClearAllPoints()
            button.spellString:SetPoint("LEFT", icon.backdrop, "RIGHT", 8, 0)
        end
        button.spellString:SetJustifyH("LEFT")
        button.spellString:SetTextColor(1, 0.82, 0, 1)
    end
    if button.subSpellString then
        S:HandleFont(button.subSpellString)
        if button.spellString then
            button.subSpellString:ClearAllPoints()
            button.subSpellString:SetPoint("TOPLEFT", button.spellString, "BOTTOMLEFT", 0, -1)
        end
        button.subSpellString:SetJustifyH("LEFT")
    end

    button._ktProfessionSpellSkinned = true
    ProfessionButtonUpdate(button)
end

-- ========================================================================
-- 1. PROFESSIONS BOOK (Panel de Resumen de Profesiones)
-- ========================================================================
local function WhitenTextIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 9 or frame:IsForbidden() then return end
    if frame.GetRegions then
        for i = 1, select("#", frame:GetRegions()) do
            local r = select(i, frame:GetRegions())
            if r and r.IsObjectType and r:IsObjectType("FontString") and r.SetTextColor then
                r:SetTextColor(1, 1, 1)
            end
        end
    end
    if frame.GetChildren then
        for i = 1, select("#", frame:GetChildren()) do
            WhitenTextIn(select(i, frame:GetChildren()), depth + 1)
        end
    end
end

local function EnsureProfessionsBookBorder(frame)
    if not frame then return end

    if not frame._ktProfessionBookBorder then
        local border = CreateFrame("Frame", nil, frame)
        border:SetAllPoints(frame)
        border:SetFrameLevel(frame:GetFrameLevel() + 15)
        border._ktEdges = {}

        local top = border:CreateTexture(nil, "OVERLAY", nil, 7)
        top:SetPoint("TOPLEFT", border, "TOPLEFT", 0, 0)
        top:SetPoint("TOPRIGHT", border, "TOPRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetHeight(top, 1) else top:SetHeight(1) end

        local bottom = border:CreateTexture(nil, "OVERLAY", nil, 7)
        bottom:SetPoint("BOTTOMLEFT", border, "BOTTOMLEFT", 0, 0)
        bottom:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetHeight(bottom, 1) else bottom:SetHeight(1) end

        local left = border:CreateTexture(nil, "OVERLAY", nil, 7)
        left:SetPoint("TOPLEFT", border, "TOPLEFT", 0, 0)
        left:SetPoint("BOTTOMLEFT", border, "BOTTOMLEFT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetWidth(left, 1) else left:SetWidth(1) end

        local right = border:CreateTexture(nil, "OVERLAY", nil, 7)
        right:SetPoint("TOPRIGHT", border, "TOPRIGHT", 0, 0)
        right:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", 0, 0)
        if KT and KT.Pixel then KT.Pixel:SetWidth(right, 1) else right:SetWidth(1) end

        border._ktEdges = { top, bottom, left, right }
        frame._ktProfessionBookBorder = border

        S:RegisterBlizzardWindowBorder(border, function(self, enabled, color)
            for _, edge in ipairs(self._ktEdges or {}) do
                edge:SetColorTexture(color[1], color[2], color[3], 1)
                edge:SetAlpha(enabled and 1 or 0)
                edge:Show()
            end
        end)
    end

    local border = frame._ktProfessionBookBorder
    border:SetFrameLevel(frame:GetFrameLevel() + 15)
    border:Show()
    -- Runs on every open: repaint through the registry so the gradient border
    -- stays on top of the flat edges.
    S:RefreshBlizzardWindowBorder(border)
end

local function SkinProfessionsBook()
    if not S:IsWindowEnabled("professions") then return end

    local ProfessionsBookFrame = _G.ProfessionsBookFrame
    if not ProfessionsBookFrame then return end
    if not ProfessionsBookFrame._ktBookSurfaceOnShow then
        ProfessionsBookFrame._ktBookSurfaceOnShow = true
        -- Region sizes only resolve once the frame has been laid out, which
        -- happens after OnShow. The first pass cannot tell which Blizzard
        -- backgrounds are large, so repeat it on the next frame.
        ProfessionsBookFrame:HookScript("OnShow", function(self)
            SkinProfessionsBook()
            if C_Timer then
                C_Timer.After(0, function()
                    if self:IsShown() then SkinProfessionsBook() end
                end)
            end
        end)
    end
    local portrait = ProfessionsBookFrame.Portrait or ProfessionsBookFrame.portrait or _G.ProfessionsBookFramePortrait
    local portraitTexture = portrait and portrait.GetTexture and portrait:GetTexture()

    S:SkinPremiumWindow(ProfessionsBookFrame)
    S:StripTextures(ProfessionsBookFrame)
    WhitenTextIn(ProfessionsBookFrame)

    if S.ApplySatinSurface then
        S:ApplySatinSurface(ProfessionsBookFrame, {
            inset = 10, baseAlpha = 0.18, sheenAlpha = 0.055, edgeAlpha = 0.12,
        })
    end

    for _, bk in ipairs({ "BookBGLeft", "BookBGRight", "BookBGHalved", "bgLeft", "bgRight" }) do
        SetNativeArtwork(ProfessionsBookFrame[bk], 0.10, 0.76, 0.10)
    end
    
    -- Dynamically find and darken any large background textures (the leather book pages) even in subframes
    local function DarkenBackgrounds(frame, depth)
        if not frame or (depth or 0) > 4 then return end
        for i = 1, select("#", frame:GetRegions()) do
            local r = select(i, frame:GetRegions())
            if r and r.IsObjectType and r:IsObjectType("Texture") and not S:IsKuiSurfaceRegion(r) then
                local drawLayer = r:GetDrawLayer()
                if drawLayer == "BACKGROUND" or drawLayer == "BORDER" or drawLayer == "ARTWORK" then
                    local w, h = r:GetWidth(), r:GetHeight()
                    if (not w or w <= 0) and (not h or h <= 0) and r.GetNumPoints and r:GetNumPoints() >= 2 then
                        -- Not laid out yet: a texture pinned by two anchors fills its parent.
                        w, h = 1000, 1000
                    end
                    local texPath = r.GetTexture and r:GetTexture() or ""
                    local atlas = r.GetAtlas and r:GetAtlas() or ""
                    local name = (type(texPath) == "string" and texPath:lower() or "") .. (type(atlas) == "string" and atlas:lower() or "")
                    
                    if not string.find(name, "marble") and not string.find(name, "adventuremap") then
                        if (w and w > 150) or (h and h > 150) then
                            SetNativeArtwork(r, 0.10, 0.74, 0.12)
                        end
                    end
                end
            end
        end
        if frame.GetChildren then
            for i = 1, select("#", frame:GetChildren()) do
                local child = select(i, frame:GetChildren())
                -- Skip the profession entry buttons so we don't accidentally fade them out
                local cName = child.GetName and child:GetName() or ""
                if child and not (string.find(cName, "Profession%d+") or string.find(cName, "ProfessionsBookFrameTutorialButton")) then
                    DarkenBackgrounds(child, (depth or 0) + 1)
                end
            end
        end
    end
    
    DarkenBackgrounds(ProfessionsBookFrame)
    -- The leather pages are the book's own background: keep them visible on
    -- every pass instead of fading them to near black with the other art.
    for _, page in ipairs({ _G.ProfessionsBookPage1, _G.ProfessionsBookPage2 }) do
        SetNativeArtwork(page, 1, 0.74, 0.10)
    end
    if _G.PlayerSpellsFrame and _G.PlayerSpellsFrame.ProfessionsFrame then
        local professionsPanel = _G.PlayerSpellsFrame.ProfessionsFrame
        DarkenBackgrounds(professionsPanel)
        S:ApplyKuiSurface(professionsPanel)
        if S.ApplySatinSurface then
            S:ApplySatinSurface(professionsPanel, {
                inset = 2, baseAlpha = 0.12, sheenAlpha = 0.045, edgeAlpha = 0.10,
            })
        end
    end

    local premiumData = S:GetFFD(ProfessionsBookFrame)
    if premiumData.atlasBorderFrame then premiumData.atlasBorderFrame:Hide() end
    S:ApplyKuiSurface(ProfessionsBookFrame)
    if premiumData.topBar then premiumData.topBar:SetAlpha(1) end
    EnsureProfessionsBookBorder(ProfessionsBookFrame)

    if ProfessionsBookFrame.CloseButton then
        S:HandleCloseButton(ProfessionsBookFrame.CloseButton)
    end

    for _, key in ipairs(PROFESSION_KEYS) do
        local prof = GetProfessionEntry(key)
        if prof then
            SkinProfessionEntry(prof)
        end
    end

    -- Hook the whole update, never FormatProfession: an error in a
    -- FormatProfession post-hook aborts ProfessionsBookFrame_Update and leaves
    -- the following entries with their template text and a 0/0 bar.
    -- 12.1.7 turned the global into ProfessionsBookFrameMixin:Update.
    if not ProfessionsBookFrame._ktUpdateHooked then
        if _G.ProfessionsBookFrame_Update then
            hooksecurefunc("ProfessionsBookFrame_Update", ProfessionsBookFrameUpdate)
            ProfessionsBookFrame._ktUpdateHooked = true
        elseif type(ProfessionsBookFrame.Update) == "function" then
            hooksecurefunc(ProfessionsBookFrame, "Update", ProfessionsBookFrameUpdate)
            ProfessionsBookFrame._ktUpdateHooked = true
        end
    end

    ProfessionsBookFrameUpdate()
end

local function TrySkinProfessionsBook()
    if _G.ProfessionsBookFrame then
        SkinProfessionsBook()
    end
end

local function HookProfessionsBookOpen()
    -- Load-on-demand functions/frames may not exist on the first pass. Track
    -- each hook separately, not a single flag that prevents all later hooks.
    S._ktProfessionOpenHooks = S._ktProfessionOpenHooks or {}
    local hooked = S._ktProfessionOpenHooks

    if EventRegistry and not hooked.showEvent then
        EventRegistry:RegisterCallback("ProfessionsBookFrame.Show", TrySkinProfessionsBook, S)
        hooked.showEvent = true
    end

    if _G.ToggleSpellBook and not hooked.spellBook then
        hooked.spellBook = true
        hooksecurefunc("ToggleSpellBook", function(bookType)
            if bookType == BOOKTYPE_PROFESSION or bookType == "professions" or bookType == "spell" or bookType == nil then
                if C_Timer then C_Timer.After(0.1, TrySkinProfessionsBook) else TrySkinProfessionsBook() end
            end
        end)
    end
    
    if _G.TogglePlayerSpellsFrame and not hooked.playerSpells then
        hooked.playerSpells = true
        hooksecurefunc("TogglePlayerSpellsFrame", function()
            if C_Timer then C_Timer.After(0.1, TrySkinProfessionsBook) else TrySkinProfessionsBook() end
        end)
    end

    if _G.PlayerSpellsFrame and _G.PlayerSpellsFrame.TabSystem
        and not _G.PlayerSpellsFrame.TabSystem._ktProfessionOpenHook then
        _G.PlayerSpellsFrame.TabSystem._ktProfessionOpenHook = true
        hooksecurefunc(_G.PlayerSpellsFrame.TabSystem, "SetTab", function()
            if C_Timer then C_Timer.After(0.1, TrySkinProfessionsBook) else TrySkinProfessionsBook() end
        end)
    end
end

local function RegisterProfessionsDebugSlash()
    if _G.SLASH_KTPROFDEBUG1 then return end

    _G.SLASH_KTPROFDEBUG1 = "/ktprofdebug"
    _G.SlashCmdList.KTPROFDEBUG = function()
        TrySkinProfessionsBook()
        DumpProfessionsDebug()
    end
end

-- ========================================================================
-- 2. CUSTOMER ORDERS & CRAFTING
-- ========================================================================
local function SkinCustomerOrders()
    if not S:IsWindowEnabled("professions") then return end
    
    local frame = _G.ProfessionsCustomerOrdersFrame
    if not frame then return end

    S:HandlePortraitFrame(frame)
    if S.ApplySatinSurface then
        S:ApplySatinSurface(frame, {
            inset = 10, baseAlpha = 0.16, sheenAlpha = 0.05, edgeAlpha = 0.11,
        })
    end

    if frame.MoneyFrameBorder then S:StripTextures(frame.MoneyFrameBorder) end
    if frame.MoneyFrameInset then S:StripTextures(frame.MoneyFrameInset) end

    local browseOrders = frame.BrowseOrders
    if browseOrders then
        S:StripTextures(browseOrders.CategoryList)
        InnerBackdrop(browseOrders.CategoryList)

        if browseOrders.CategoryList.ScrollBar then S:HandleScrollBar(browseOrders.CategoryList.ScrollBar) end

        local search = browseOrders.SearchBar
        if search then
            if search.FavoritesSearchButton then S:HandleButton(search.FavoritesSearchButton) end
            if search.SearchBox then S:HandleEditBox(search.SearchBox) end
            if search.SearchButton then S:HandleButton(search.SearchButton) end

            local filter = search.FilterDropdown
            if filter then
                if filter.ResetButton then S:HandleCloseButton(filter.ResetButton) end
                S:HandleButton(filter)
            end
        end

        local recipeList = browseOrders.RecipeList
        if recipeList then
            S:StripTextures(recipeList)
            InnerBackdrop(recipeList)
            if recipeList.ScrollBar then S:HandleScrollBar(recipeList.ScrollBar) end
            if recipeList.BackgroundNineSlice then recipeList.BackgroundNineSlice:Hide() end
        end
    end

    local form = frame.Form
    if form then
        if form.BackButton then S:HandleButton(form.BackButton) end
        if form.TrackRecipeCheckbox and form.TrackRecipeCheckbox.Checkbox then S:HandleCheckBox(form.TrackRecipeCheckbox.Checkbox) end
        if form.AllocateBestQualityCheckbox then S:HandleCheckBox(form.AllocateBestQualityCheckbox) end

        if form.RecipeHeader then form.RecipeHeader:Hide() end

        if form.LeftPanelBackground then S:StripTextures(form.LeftPanelBackground) end
        if form.RightPanelBackground then S:StripTextures(form.RightPanelBackground) end

        local itemButton = form.OutputIcon
        if itemButton then
            if itemButton.CircleMask then itemButton.CircleMask:Hide() end
            if itemButton.Icon then S:HandleIcon(itemButton.Icon, true) end
            if itemButton.IconBorder then itemButton.IconBorder:SetAlpha(0) end
            if itemButton.GetHighlightTexture then itemButton:GetHighlightTexture():Hide() end
        end

        if form.OrderRecipientTarget then S:HandleEditBox(form.OrderRecipientTarget) end

        local payment = form.PaymentContainer
        if payment then
            if payment.NoteEditBox then
                S:StripTextures(payment.NoteEditBox)
                InnerBackdrop(payment.NoteEditBox)
            end
            if payment.CancelOrderButton then S:HandleButton(payment.CancelOrderButton) end
            if payment.TipMoneyInputFrame then
                if payment.TipMoneyInputFrame.GoldBox then S:HandleEditBox(payment.TipMoneyInputFrame.GoldBox) end
                if payment.TipMoneyInputFrame.SilverBox then S:HandleEditBox(payment.TipMoneyInputFrame.SilverBox) end
            end
            if payment.DurationDropdown then S:HandleDropDownBox(payment.DurationDropdown) end
            if payment.ListOrderButton then S:HandleButton(payment.ListOrderButton) end
        end

        if form.MinimumQuality and form.MinimumQuality.Dropdown then S:HandleDropDownBox(form.MinimumQuality.Dropdown) end
        if form.OrderRecipientDropdown then S:HandleDropDownBox(form.OrderRecipientDropdown) end
    end
end

local function ApplyProfessionWindowSurface(frame)
    if S.ApplySatinSurface then
        S:ApplySatinSurface(frame, { inset = 10, baseAlpha = 0.17, sheenAlpha = 0.055, edgeAlpha = 0.12 })
    end
end

local function ApplyProfessionPanelSatin(panel, baseAlpha, sheenAlpha, edgeAlpha)
    if S.ApplySatinSurface then
        S:ApplySatinSurface(panel, { inset = 2, baseAlpha = baseAlpha, sheenAlpha = sheenAlpha, edgeAlpha = edgeAlpha })
    end
end

-- The rank bar of ProfessionsRankBarTemplate: progress is the Fill texture
-- clipped by Mask, so it is never stripped; only its frame art goes.
local function SkinRankBar(rank)
    if not rank or rank._ktRankBarSkinned then return end
    if rank.Border then rank.Border:Hide() end
    if rank.Background then rank.Background:Hide() end
    S:CreateBackdrop(rank)
    if rank.backdrop and rank.Fill then
        S:SetOutside(rank.backdrop, rank.Fill)
    end
    rank._ktRankBarSkinned = true
end

local function SkinProfessions()
    local frame = _G.ProfessionsFrame
    if not S:IsWindowEnabled("professions") or not frame then return end

    S:HandlePortraitFrame(frame)
    ApplyProfessionWindowSurface(frame)
    for i = 1, 20 do
        local tab = _G["ProfessionsFrameTab" .. i]
        if tab then
            S:HandleTab(tab)
        end
    end

    local page = frame.CraftingPage
    if page then
        S:ApplyKuiSurface(page)
        if page.TutorialButton then
            S:Kill(page.TutorialButton)
        end
        SetNativeArtwork(page.Background, 0.36, 0.74, 0.12)
        ApplyProfessionPanelSatin(page, 0.11, 0.04, 0.09)

        local list = page.RecipeList
        if list then
            S:StripTextures(list)
            InnerBackdrop(list)
            S:HandleEditBox(list.SearchBox)
            S:HandleButton(list.FilterButton)
            S:HandleScrollBar(list.ScrollBar)
            if list.BackgroundNineSlice then
                list.BackgroundNineSlice:Hide()
            end
        end

        local form = page.SchematicForm
        if form then
            S:StripTextures(form)
            InnerBackdrop(form)
            SetNativeArtwork(form.Background, 0.28, 0.72, 0.14)
            if form.NineSlice then
                form.NineSlice:Hide()
            end
            ApplyProfessionPanelSatin(form, 0.10, 0.035, 0.08)
            -- Current templates spell these "Checkbox".
            S:HandleCheckBox(form.TrackRecipeCheckbox or form.TrackRecipeCheckBox)
            S:HandleCheckBox(form.AllocateBestQualityCheckbox or form.AllocateBestQualityCheckBox)

            local output = form.OutputIcon
            if output then
                if output.Icon then
                    S:HandleIcon(output.Icon, true)
                end
                if output.IconBorder then
                    output.IconBorder:SetAlpha(0)
                end
                if output.CircleMask then
                    output.CircleMask:Hide()
                end
            end

            if form.QualityBar then
                S:StripTextures(form.QualityBar)
                S:HandleStatusBar(form.QualityBar)
            end

            -- SkinProfessions can run twice (addon load and module enable).
            if not form._ktInitHooked then
                form._ktInitHooked = true
                hooksecurefunc(form, "Init", function(self)
                    local pool = self.reagentSlotPool
                    if not pool then return end
                    for slot in pool:EnumerateActive() do
                        if not slot.isSkinned then
                            local slotButton = slot.Button
                            if slotButton then
                                if slotButton.Icon then
                                    S:HandleIcon(slotButton.Icon, true)
                                end
                                slotButton:SetNormalTexture("")
                                slotButton:SetPushedTexture("")
                                if slotButton.IconBorder then
                                    slotButton.IconBorder:SetAlpha(0)
                                end
                                if slotButton.SlotBackground then
                                    slotButton.SlotBackground:Hide()
                                end
                            end
                            slot.isSkinned = true
                        end
                    end
                end)
            end
        end

        S:HandleButton(page.CreateButton)
        S:HandleButton(page.CreateAllButton)
        S:HandleButton(page.ViewGuildCraftersButton)
        S:HandleButton(page.LinkButton)

        SkinRankBar(page.RankBar)
    end

    local spec = frame.SpecPage
    if spec then
        S:HandleButton(spec.ApplyButton)
        S:HandleButton(spec.UnlockButton)
        S:HandleButton(spec.BackToPreviewButton)

        local details = spec.DetailedView
        if details then
            S:StripTextures(details)
            InnerBackdrop(details)
            S:HandleButton(details.UnlockPathButton)
            S:HandleButton(details.SpendCurrencyButton)
            if details.Border then
                details.Border:Hide()
            end
            SetNativeArtwork(details.Background, 0.28, 0.72, 0.14)
            ApplyProfessionPanelSatin(details, 0.10, 0.035, 0.08)
        end

        local tree = spec.TreeView
        if tree then
            S:StripTextures(tree)
            InnerBackdrop(tree)
            SetNativeArtwork(tree.Background, 0.30, 0.74, 0.12)
            ApplyProfessionPanelSatin(tree, 0.10, 0.035, 0.08)
        end
    end
end

-- ============================================================================
-- REGISTRO
-- ============================================================================
S:RegisterWindow("professions", { addon = "Blizzard_Professions", name = "Blizzard_Professions", label = "Professions", apply = function()
    HookProfessionsBookOpen()
    SkinProfessions()
    SkinProfessionsBook()
end })

S:RegisterWindow("professions", { addon = "Blizzard_ProfessionsBook", name = "Blizzard_ProfessionsBook", label = "Professions", apply = function()
    HookProfessionsBookOpen()
    SkinProfessionsBook()
end })

S:RegisterWindow("professions", { addon = "Blizzard_SpellBook", name = "Blizzard_SpellBook", label = "Professions", apply = function()
    HookProfessionsBookOpen()
    SkinProfessionsBook()
end })

S:RegisterWindow("professions", { addon = "Blizzard_PlayerSpells", name = "ProfessionsPlayerSpells", label = "Professions", apply = function()
    HookProfessionsBookOpen()
    SkinProfessionsBook()
end })

S:RegisterWindow("professions", { addon = "Blizzard_ProfessionsCustomerOrders", name = "Blizzard_ProfessionsCustomerOrders", label = "Professions", apply = SkinCustomerOrders })

S:RegisterWindow("professions", { name = "ProfessionsOnEnable", label = "Professions", apply = function()
    RegisterProfessionsDebugSlash()
    HookProfessionsBookOpen()
    TrySkinProfessionsBook()
    if _G.ProfessionsFrame then
        SkinProfessions()
    end
    if _G.ProfessionsCustomerOrdersFrame then
        SkinCustomerOrders()
    end
end })
