-- Bags.lua
-- Modules/Bags/Bags.lua (moved from Modules/Bags.lua)
-- Purpose: KullThranUI's native bags module. Owns the backpack window, the
-- category layout, the item search that groups items into categories and
-- the watched-item state.
-- Dependencies: Blizzard container APIs only.

local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
local Mod = KT:NewModule("Bags", "AceEvent-3.0")
local L = KT.GetLocale and KT:GetLocale() or nil
-- Current Retail clients no longer expose the global item helpers; use C_Item.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
local GetItemIcon = (C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or _G.GetDetailedItemLevelInfo
local GetItemFamily = (C_Item and C_Item.GetItemFamily) or _G.GetItemFamily
-- Item class IDs. The LE_ITEM_CLASS_* globals are leaving the clients; Enum.ItemClass has the same values.
local KT_ItemClass = (Enum and Enum.ItemClass) or {}
local LE_ITEM_CLASS_CONSUMABLE = _G.LE_ITEM_CLASS_CONSUMABLE or KT_ItemClass.Consumable
local LE_ITEM_CLASS_WEAPON = _G.LE_ITEM_CLASS_WEAPON or KT_ItemClass.Weapon
local LE_ITEM_CLASS_GEM = _G.LE_ITEM_CLASS_GEM or KT_ItemClass.Gem
local LE_ITEM_CLASS_ARMOR = _G.LE_ITEM_CLASS_ARMOR or KT_ItemClass.Armor
local LE_ITEM_CLASS_TRADEGOODS = _G.LE_ITEM_CLASS_TRADEGOODS or KT_ItemClass.Tradegoods
local LE_ITEM_CLASS_RECIPE = _G.LE_ITEM_CLASS_RECIPE or KT_ItemClass.Recipe
local LE_ITEM_CLASS_QUESTITEM = _G.LE_ITEM_CLASS_QUESTITEM or KT_ItemClass.Questitem
local LE_ITEM_CLASS_MISCELLANEOUS = _G.LE_ITEM_CLASS_MISCELLANEOUS or KT_ItemClass.Miscellaneous

local function LText(key, fallback)
    local value = L and L[key]
    -- AceLocale commonly returns the key itself when no translation exists.
    if value == nil or value == "" or value == key then
        return fallback
    end
    return value
end

local KT_MODULE_NAME = "KullThranUI"
local KT_BAGS_DB_KEY = "kullthran_bags_window"
local KT_BAGS_WINDOW_WIDTH = 780
local KT_BAGS_WINDOW_HEIGHT = 640
-- The window width follows the column count instead of the column count
-- following a fixed width.
local KT_BAGS_COLUMNS = 12
local KT_BAGS_COLUMNS_MIN = 8
local KT_BAGS_COLUMNS_MAX = 24
local KT_ITEM_SIZE = 36
local KT_ITEM_SPACING = 2
local KT_ITEM_SIZE_MIN = 30
local KT_ITEM_SIZE_MAX = 52
local KT_BAGS_SIDEBAR_WIDTH = 196
local KT_BAGS_SIDEBAR_ROW_HEIGHT = 42
local KT_BAGS_SIDEBAR_ICON_SIZE = 32
-- Metrics of the small category buttons.
local KT_BAGS_SIDEBAR_SMALL = { width = 160, rowHeight = 26, iconSize = 18, labelFont = 11, countFont = 10 }
local KT_BAGS_SIDEBAR_LARGE = { width = KT_BAGS_SIDEBAR_WIDTH, rowHeight = KT_BAGS_SIDEBAR_ROW_HEIGHT, iconSize = KT_BAGS_SIDEBAR_ICON_SIZE, labelFont = 12, countFont = 11 }
-- Window chrome, kept dense: thin insets and gaps, short bars and small icon
-- buttons instead of text buttons.
local KT_BAGS_WINDOW_INSET = 3      -- window edge to header, footer and content
local KT_BAGS_PANEL_GAP = 3         -- between header, toolbar, content and footer, and sidebar to grid
local KT_BAGS_HEADER_HEIGHT = 22
-- Smallest toolbar; it grows when the bag slot icons are set larger.
local KT_BAGS_TOOLBAR_HEIGHT = 26
local KT_BAGS_FOOTER_HEIGHT = 22
local KT_BAGS_HEADER_BUTTON_SIZE = 18
local KT_BAGS_TOOL_BUTTON_SIZE = 20
local KT_BAGS_GRID_TITLE_HEIGHT = 20 -- grid panel title band above the item area
local KT_BAGS_GRID_INSET = 3        -- item area inside the grid panel
local KT_BAGS_SCROLLBAR_WIDTH = 6
local KT_BAGS_SCROLL_LANE = KT_BAGS_SCROLLBAR_WIDTH + 6 -- scroll bar and its margins, right of the items
local KT_BAGS_SIDEBAR_LIST_TOP = 20 -- category list below the "Categories" title
local KT_EQUIPPED_BAG_ICON_SIZE = 18
-- Old default bag slot icon size, moved to the new one once (migratedLayoutV10).
local KT_EQUIPPED_BAG_ICON_SIZE_OLD = 28
local KT_EQUIPPED_BAG_ICON_SPACING = 2
local KT_FOOTER_CURRENCY_ICON_SIZE = 16
local KT_FOOTER_CURRENCY_SPACING = 10
-- Padding inside the scroll area to prevent default item button textures
-- (borders/highlights) getting clipped at the container edges.
local KT_GRID_PADDING = 3
-- Category titles in the grid and the space between groups.
local KT_BAGS_CATEGORY_FONT = 12
local KT_BAGS_SECTION_FONT = 11
local KT_BAGS_GROUP_GAP = 6
local KT_BAGS_DIVIDER_GAP = 6
local KT_BRAND_COLOR = { r = KT.C_R or 1, g = KT.C_G or 0, b = KT.C_B or 0.333 }
local KT_QUEST_ITEM_COLOR = { r = 1.0, g = 0.72, b = 0.08 }
-- Ordinary items an active quest asks for (Un'Goro Soil, Dark Iron Residue...):
-- the game flags them as quest items too; they get their own colour.
-- White crafting reagents: a coral no item quality or quest mark uses.
-- One table for these marks: the file is at Lua's 200-local limit.
local KT_BAGS_MARKS = {
    questObjective = { r = 0.25, g = 0.95, b = 0.85 },
    reagent = { r = 1.0, g = 0.42, b = 0.34 },
}
-- Display and accessibility options, filled in by EnsureDB when missing.
local KT_BAGS_DISPLAY_DEFAULTS = {
    -- The category list on the left; the button beside its size button hides it
    -- and the window narrows to the item grid.
    showCategorySidebar = true,
    showCategoryIcons = true,
    -- "kui": KUI's own category art (BagCategoryIcons atlas); "game": the game's item icons.
    categoryIconStyle = "kui",
    -- "style": the Armory slot frame of the Visual Style, tinted with the rarity; "flat": a rarity
    -- coloured edge; "off": the plain slot edge.
    qualityBorder = "style",
    -- Common (white) items take a white tint too; grey ones are dimmed.
    qualityBorderMinQuality = 1,
    -- Common (white) crafting reagents get a coral ring of their own.
    reagentBorder = true,
    greyJunk = false,
    showNewItemGlow = true,
    showQuestBorder = true,
    textScale = 1,
    windowScale = 1,
}
local KT_BAGS_TEXT_SCALE_MIN, KT_BAGS_TEXT_SCALE_MAX = 0.8, 1.6
local KT_BAGS_WINDOW_SCALE_MIN, KT_BAGS_WINDOW_SCALE_MAX = 0.6, 1.6
local KT_DEFAULT_FONT = KT.FONT_PATH or "Fonts\\FRIZQT__.TTF"
local KT_BAGS_ICON_TEXTURE = "Interface\\Buttons\\Button-Backpack-Up"
local KT_WATCH_ICON = "|TInterface\\COMMON\\Indicator-Yellow:12:12:0:0|t"
-- Default bag window panel color (hex #331900).
local KT_BAGS_DEFAULT_PANEL_COLOR = { r = 0.2, g = 0.0980392157, b = 0.0, a = 0.94 }
local KT_BAGS_WHITE8X8 = "Interface\\Buttons\\WHITE8X8"
local KT_BAGS_CHEVRON = "Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\icons\\right_arrow.png"
local KT_BAGS_BACKGROUND_TEXTURE = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\BagsBackground.png"
-- Grid panel background art, 5% above the old 0.42.
local KT_BAGS_GRID_ART_ALPHA = 0.44

-- The shared KUI material (KT.Surface). Bags paints its own colour layers in
-- BACKGROUND 1-4, so the material moves up to ARTWORK to stay visible while
-- child controls still render above it. Bags draws its own header bar.
local function KT_Bags_ApplyKuiSurface(frame, level)
    if not (frame and frame.CreateTexture and KT and KT.Surface) then
        return
    end
    local tile, vignette, header = KT.Surface:Apply(frame, level or "inset", { header = false })
    if not tile then
        return
    end
    tile:SetDrawLayer("ARTWORK", -8)
    vignette:SetDrawLayer("ARTWORK", -7)
    header:SetDrawLayer("ARTWORK", -6)
end

local function KT_Bags_GetAccentColor(alpha)
    local skin = KT and KT.db and KT.db.profile and KT.db.profile.skin or nil
    if skin and skin.bagsColorMode == "custom" and skin.bagsColor then
        local c = skin.bagsColor
        return c.r or KT_BRAND_COLOR.r, c.g or KT_BRAND_COLOR.g, c.b or KT_BRAND_COLOR.b, alpha or 1
    end
    if KT and KT.GetStyleAccentRGB then
        local r, g, b = KT:GetStyleAccentRGB()
        return r or KT_BRAND_COLOR.r, g or KT_BRAND_COLOR.g, b or KT_BRAND_COLOR.b, alpha or 1
    end
    return KT_BRAND_COLOR.r, KT_BRAND_COLOR.g, KT_BRAND_COLOR.b, alpha or 1
end

local function KT_Bags_GetAccentTextColor(alpha, strength)
    local accentR, accentG, accentB = KT_Bags_GetAccentColor()
    local mix = strength or 0.14
    local baseR, baseG, baseB = 0.92, 0.92, 0.95
    return (baseR * (1 - mix)) + (accentR * mix),
        (baseG * (1 - mix)) + (accentG * mix),
        (baseB * (1 - mix)) + (accentB * mix),
        alpha or 1
end

local function KT_Bags_ApplyTextureGradient(texture, orientation, startR, startG, startB, startA, endR, endG, endB, endA)
    if not texture then
        return
    end

    texture:SetTexture(KT_BAGS_WHITE8X8)
    if texture.SetGradientAlpha then
        texture:SetGradientAlpha(
            orientation or "HORIZONTAL",
            startR or 1, startG or 1, startB or 1, startA or 1,
            endR or 1, endG or 1, endB or 1, endA or 1
        )
    else
        texture:SetColorTexture(startR or 1, startG or 1, startB or 1, math.max(startA or 0, endA or 0))
    end
end

local function KT_Bags_EnsureAccentSurface(frame)
    if not frame or frame.KT_AccentSurface then
        return frame and frame.KT_AccentSurface or nil
    end

    local surface = {}

    surface.topGlow = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    surface.topGlow:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    surface.topGlow:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)

    surface.leftGlow = frame:CreateTexture(nil, "BACKGROUND", nil, 4)
    surface.leftGlow:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    surface.leftGlow:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)

    surface.bottomLine = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    surface.bottomLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    surface.bottomLine:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    if KT and KT.Pixel then KT.Pixel:SetHeight(surface.bottomLine, 1) else surface.bottomLine:SetHeight(1) end
    surface.bottomLine:SetTexture(KT_BAGS_WHITE8X8)

    frame.KT_AccentSurface = surface
    return surface
end

-- A border drawn as two filled rectangles: the border colour over the whole
-- frame and the fill KT_BAGS_BORDER_PIXELS physical pixels in from every side.
-- One-pixel lines (backdrop edges, edge textures) showed only some sides at a
-- 0.53 UI scale; two pixels keep all four.
local KT_BAGS_BORDER_PIXELS = 2
local KT_BAGS_SEARCH_FILL = { 0.01, 0.01, 0.02, 1 }
local function KT_Bags_PlacePixelBorder(frame)
    local ring = frame.KT_PixelBorder
    local px = 1
    if PixelUtil and PixelUtil.GetNearestPixelSize and frame.GetEffectiveScale then
        px = PixelUtil.GetNearestPixelSize(1, frame:GetEffectiveScale(), 1)
    end
    px = px * KT_BAGS_BORDER_PIXELS
    ring.fill:ClearAllPoints()
    ring.fill:SetPoint("TOPLEFT", frame, "TOPLEFT", px, -px)
    ring.fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -px, px)
end

local function KT_Bags_SetPixelBorder(frame, r, g, b, a)
    local ring = frame.KT_PixelBorder
    if not ring then
        ring = {}
        ring.edge = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        ring.edge:SetAllPoints(frame)
        ring.fill = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        frame.KT_PixelBorder = ring
        if KT and KT.Pixel and KT.Pixel.OnScaleChanged then KT.Pixel:OnScaleChanged(frame, KT_Bags_PlacePixelBorder) end
    end
    KT_Bags_PlacePixelBorder(frame)
    ring.edge:SetColorTexture(r, g, b, a or 1)
    ring.fill:SetColorTexture(unpack(KT_BAGS_SEARCH_FILL))
end

--- Size of one physical pixel in a frame's own units.
-- @param frame Frame|nil
-- @return number|nil nil when the client does not say.
function Mod.GetPixel(frame)
    local scale = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
    local factor = PixelUtil and PixelUtil.GetPixelToUIUnitFactor and PixelUtil.GetPixelToUIUnitFactor()
    if type(scale) ~= "number" or scale <= 0 or type(factor) ~= "number" or factor <= 0 then
        return nil
    end
    return factor / scale
end

--- Round a length or position to whole physical pixels.
-- @param value number
-- @param px number|nil From Mod.GetPixel; nil leaves the value as it is.
-- @return number
function Mod.Snap(value, px)
    if not px then
        return value
    end
    return math.floor((value / px) + 0.5) * px
end

local function KT_Bags_ApplyAccentSurface(frame, opts)
    local surface = KT_Bags_EnsureAccentSurface(frame)
    if not surface then
        return
    end

    opts = opts or {}
    local accentR, accentG, accentB = KT_Bags_GetAccentColor()
    local width = frame.GetWidth and frame:GetWidth() or 400
    local height = frame.GetHeight and frame:GetHeight() or 100

    local topHeight = math.max(1, math.floor(height * (opts.topCoverage or 0.42)))
    local leftWidth = math.max(1, math.floor(width * (opts.leftCoverage or 0.55)))
    surface.topGlow:SetHeight(topHeight)
    surface.leftGlow:SetWidth(leftWidth)

    KT_Bags_ApplyTextureGradient(surface.topGlow, "VERTICAL", accentR, accentG, accentB, opts.topAlpha or 0.035, accentR, accentG, accentB, 0)
    KT_Bags_ApplyTextureGradient(surface.leftGlow, "HORIZONTAL", accentR, accentG, accentB, opts.leftAlpha or 0.025, accentR, accentG, accentB, 0)
    KT_Bags_ApplyTextureGradient(surface.bottomLine, "HORIZONTAL", accentR, accentG, accentB, 0, accentR, accentG, accentB, opts.lineAlpha or 0.12)

    if frame.SetBackdropBorderColor and opts.accentBorderAlpha and opts.accentBorderAlpha > 0 then
        frame:SetBackdropBorderColor(accentR, accentG, accentB, opts.accentBorderAlpha)
    end
    if frame.KT_PixelBorder and opts.accentBorderAlpha and opts.accentBorderAlpha > 0 then
        KT_Bags_SetPixelBorder(frame, accentR, accentG, accentB, opts.accentBorderAlpha)
    end
end

local function KT_Bags_StyleScrollBar(slider)
    if not slider then
        return
    end

    local ar, ag, ab = KT_Bags_GetAccentColor()
    slider:SetOrientation("VERTICAL")
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:SetWidth(KT_BAGS_SCROLLBAR_WIDTH)
    slider:SetThumbTexture(KT_BAGS_WHITE8X8)

    local thumb = slider:GetThumbTexture()
    if thumb then
        thumb:SetWidth(KT_BAGS_SCROLLBAR_WIDTH)
        thumb:SetHeight(42)
        thumb:SetVertexColor(ar, ag, ab, 0.92)
    end

    if not slider.KT_Track then
        slider.KT_Track = slider:CreateTexture(nil, "BACKGROUND")
        slider.KT_Track:SetAllPoints(slider)
        slider.KT_Track:SetTexture(KT_BAGS_WHITE8X8)
    end
    slider.KT_Track:SetColorTexture(0, 0, 0, 0.48)

    if not slider.KT_Border then
        slider.KT_Border = CreateFrame("Frame", nil, slider, "BackdropTemplate")
        slider.KT_Border:SetAllPoints(slider)
        slider.KT_Border:SetBackdrop({
            edgeFile = KT_BAGS_WHITE8X8,
            edgeSize = 1,
        })
        if KT and KT.Pixel then KT.Pixel:Backdrop(slider.KT_Border) end
    end
    slider.KT_Border:SetBackdropBorderColor(ar, ag, ab, 0.42)
end

local function KT_Bags_UpdateScrollBar(scrollFrame, slider, content)
    if not (scrollFrame and slider and content) then
        return
    end

    local viewHeight = scrollFrame:GetHeight() or 0
    local contentHeight = content:GetHeight() or 0
    local maxScroll = math.max(0, contentHeight - viewHeight)
    slider:SetMinMaxValues(0, maxScroll)

    if maxScroll <= 0 then
        slider:SetValue(0)
        scrollFrame:SetVerticalScroll(0)
        slider:Hide()
        return
    end

    if slider:GetValue() > maxScroll then
        slider:SetValue(maxScroll)
    end
    slider:Show()
end

local function KT_Bags_EnsureAmbientGradient(frame)
    if not frame or frame.KT_AmbientGradient then
        return frame and frame.KT_AmbientGradient or nil
    end

    local ambient = {}

    ambient.fill = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    ambient.fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    ambient.fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    ambient.fill:SetTexture(KT_BAGS_WHITE8X8)

    ambient.shade = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    ambient.shade:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    ambient.shade:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    ambient.shade:SetTexture(KT_BAGS_WHITE8X8)

    ambient.art = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    ambient.art:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    ambient.art:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    ambient.art:SetTexture(KT_BAGS_BACKGROUND_TEXTURE)
    ambient.art:SetBlendMode("MOD")

    frame.KT_AmbientGradient = ambient
    return ambient
end

local function KT_Bags_ApplyAmbientGradient(frame, opts)
    local ambient = KT_Bags_EnsureAmbientGradient(frame)
    if not ambient then
        return
    end

    opts = opts or {}
    local accentR, accentG, accentB = KT_Bags_GetAccentColor()
    KT_Bags_ApplyTextureGradient(
        ambient.fill,
        "HORIZONTAL",
        accentR, accentG, accentB, opts.fillAlpha or 0.16,
        0, 0, 0, opts.fillEndAlpha or 0.06
    )
    KT_Bags_ApplyTextureGradient(
        ambient.shade,
        "VERTICAL",
        0, 0, 0, opts.shadeTopAlpha or 0.10,
        0, 0, 0, opts.shadeBottomAlpha or 0.02
    )
    ambient.art:SetVertexColor(1, 1, 1, opts.artAlpha or 0.82)
end

local function KT_Bags_GetConfiguredItemSize(module)
    local size = tonumber(module and module.db and module.db.itemSize) or KT_ITEM_SIZE
    size = math.floor(size + 0.5)
    if size < KT_ITEM_SIZE_MIN then
        return KT_ITEM_SIZE_MIN
    end
    if size > KT_ITEM_SIZE_MAX then
        return KT_ITEM_SIZE_MAX
    end
    return size
end

--- Slot size and slot-to-slot distance of the real grid, in whole physical
-- pixels. In fractions of a pixel every column falls somewhere else on the pixel
-- grid, and the client does not draw the one-pixel edges that land near x.5.
-- @return number size, number pitch, number|nil px
function Mod:GetSlotSize()
    local px = Mod.GetPixel(_G.KT_BagsWindow)
    local size = Mod.Snap(KT_Bags_GetConfiguredItemSize(self), px)
    local spacing = math.max(px or 0, Mod.Snap(KT_ITEM_SPACING, px))
    return size, size + spacing, px
end

local BAG_CATEGORY_ORDER = {
    "Equipment",
    "Consumables",
    "Crafting",
    "Quest",
    "Miscellaneous",
}

local BACKPACK_START = BACKPACK_CONTAINER or 0
local BACKPACK_END = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 5

local tinsert = table.insert
local format = string.format
local sort = table.sort
local lower = string.lower
local strtrim = strtrim

local function KT_Bags_IsEditModeActive()
    local editMode = _G.EditModeManagerFrame
    return editMode and editMode.IsEditModeActive and editMode:IsEditModeActive()
end

local function KT_Bags_GetPreviewHost()
    return _G.MicroButtonAndBagsBar
        or (_G.BagsBar and _G.BagsBar:GetParent())
        or _G.BagsBar
end

local function KT_Bags_GetButtonIconTexture(button)
    if not button then
        return nil
    end

    local icon = button.icon or button.Icon or _G[(button:GetName() or "") .. "IconTexture"]
    if icon and icon.GetTexture then
        local texture = icon:GetTexture()
        if texture then
            return texture
        end
    end

    if button.GetNormalTexture then
        local normal = button:GetNormalTexture()
        if normal and normal.GetTexture then
            local texture = normal:GetTexture()
            if texture then
                return texture
            end
        end
    end
end

local function KT_Bags_EnsureEditModeBagBarPreview()
    local host = KT_Bags_GetPreviewHost()
    if not host then
        return nil
    end

    local preview = host.KT_EditModePreview
    if preview then
        return preview
    end

    preview = _G.CreateFrame("Frame", nil, host)
    preview:SetAllPoints(host)
    preview:SetIgnoreParentAlpha(false)
    preview:EnableMouse(false)
    preview:SetFrameLevel(host:GetFrameLevel() + 5)
    host.KT_EditModePreview = preview

    preview.slots = {}
    for index = 1, 4 do
        local slot = preview:CreateTexture(nil, "ARTWORK")
        slot:SetSize(22, 22)
        slot:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        preview.slots[index] = slot
    end

    preview.arrow = preview:CreateTexture(nil, "ARTWORK")
    preview.arrow:SetTexture("Interface\\AddOns\\KullThranUI\\Libraries\\texture\\media\\icons\\right_arrow.png")
    preview.arrow:SetSize(10, 14)

    preview.backpack = preview:CreateTexture(nil, "ARTWORK")
    preview.backpack:SetSize(30, 30)
    preview.backpack:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    return preview
end

local function KT_Bags_RefreshEditModeBagBarPreview()
    local preview = KT_Bags_EnsureEditModeBagBarPreview()
    if not preview then
        return
    end

    local host = preview:GetParent()
    local centerY = 0
    local slotSpacing = 6
    local slotButtons = {
        _G.CharacterBag0Slot,
        _G.CharacterBag1Slot,
        _G.CharacterBag2Slot,
        _G.CharacterBag3Slot,
    }

    local previous
    for index = 1, 4 do
        local slot = preview.slots[index]
        local texture = KT_Bags_GetButtonIconTexture(slotButtons[index]) or KT_BAGS_ICON_TEXTURE
        slot:SetTexture(texture)
        slot:ClearAllPoints()
        if previous then
            slot:SetPoint("RIGHT", previous, "LEFT", -slotSpacing, 0)
        else
            slot:SetPoint("RIGHT", host, "RIGHT", -46, centerY)
        end
        previous = slot
        slot:Show()
    end

    preview.arrow:ClearAllPoints()
    preview.arrow:SetPoint("LEFT", previous, "RIGHT", 7, 0)
    preview.arrow:Show()

    preview.backpack:SetTexture(KT_Bags_GetButtonIconTexture(_G.MainMenuBarBackpackButton) or KT_BAGS_ICON_TEXTURE)
    preview.backpack:ClearAllPoints()
    preview.backpack:SetPoint("LEFT", preview.arrow, "RIGHT", 7, 0)
    preview.backpack:Show()
end

local function KT_Bags_SetEditModeBagBarPreviewVisible(visible)
    local preview = KT_Bags_EnsureEditModeBagBarPreview()
    if not preview then
        return
    end

    if visible then
        KT_Bags_RefreshEditModeBagBarPreview()
        preview:Show()
    else
        preview:Hide()
    end
end

local CRAFTING_CLASS_IDS = {}
if LE_ITEM_CLASS_TRADEGOODS then
    CRAFTING_CLASS_IDS[LE_ITEM_CLASS_TRADEGOODS] = true
end
if LE_ITEM_CLASS_RECIPE then
    CRAFTING_CLASS_IDS[LE_ITEM_CLASS_RECIPE] = true
end

-- Crafting reagents: trade goods (7) and the old reagent class (5).
function KT_BAGS_MARKS.IsReagentClass(classID)
    return classID == 5 or classID == 7
end

local KT_BAGS_CATEGORY_DIVIDER = "----"
local KT_BAGS_CATEGORY_SECTION_END = "__end"
local KT_BAGS_CATEGORY_DEFAULT_ORDER = {
    "default_auto_recents",
    KT_BAGS_CATEGORY_DIVIDER,
    "default_hearthstone",
    "default_keystone",
    "default_potion",
    "default_food",
    "default_consumable",
    "default_questitem",
    "_1",
    "default_auto_equipment_sets",
    "default_weapon",
    "default_armor",
    KT_BAGS_CATEGORY_SECTION_END,
    "_2",
    "default_reagent",
    "default_tradegoods",
    "default_profession",
    "default_recipe",
    KT_BAGS_CATEGORY_SECTION_END,
    "_3",
    "default_housing",
    KT_BAGS_CATEGORY_SECTION_END,
    "default_gem",
    "default_itemenhancement",
    "default_container",
    "default_key",
    "default_miscellaneous",
    "default_battlepet",
    "default_toy",
    "default_other",
    KT_BAGS_CATEGORY_DIVIDER,
    "default_junk",
    "default_special_empty",
}
local KT_BAGS_CATEGORY_DEFAULT_SECTIONS = {
    ["1"] = { name = "EQUIPMENT" },
    ["2"] = { name = "CRAFTING" },
    ["3"] = { name = "HOUSING" },
}

local KT_BAGS_DEFAULT_SOURCE_TO_CATEGORY = nil

local function KT_Bags_SafeLower(value)
    if not value then
        return ""
    end
    return lower(value)
end

local function KT_Bags_GetItemClassName(classID, fallback)
    if classID and C_Item and C_Item.GetItemClassInfo then
        local name = C_Item.GetItemClassInfo(classID)
        if name and name ~= "" then
            return name
        end
    end
    return fallback or ""
end

local function KT_Bags_GetKeyword(key, fallback)
    return fallback or ""
end

local function KT_Bags_GetLabel(key, fallback)
    return fallback or ""
end

local function KT_Bags_GetItemLevel(itemLink)
    if not itemLink then
        return nil
    end

    local itemLevel
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        itemLevel = C_Item.GetDetailedItemLevelInfo(itemLink)
    elseif GetDetailedItemLevelInfo then
        itemLevel = GetDetailedItemLevelInfo(itemLink)
    end

    if type(itemLevel) == "number" and itemLevel > 0 then
        return itemLevel
    end

    return nil
end

local function KT_Bags_IsRealEquipment(classID, equipLoc)
    if not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP" then
        return false
    end

    if equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_QUIVER" or equipLoc == "INVTYPE_AMMO"
        or equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_TABARD" then
        return false
    end

    -- Item level is useful for actual gear, not for toys, consumables,
    -- hearthstones, reagents or other items that happen to expose a level.
    local weaponClass = LE_ITEM_CLASS_WEAPON or 2
    local armorClass = LE_ITEM_CLASS_ARMOR or 4
    return classID == weaponClass or classID == armorClass
end
local function KT_Bags_GetQualityColor(quality)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then
        return color.r or 1, color.g or 1, color.b or 1
    end
    return 1, 0.82, 0
end

-- Rarity frames: the Armory slot frames of each Visual Style (KUITextures\Armory),
-- the metal ring plus a white layer tinted with the item quality. Drawn at the
-- slot's own size, so a frame never reaches into the next slot.
local KT_BAGS_SLOT_FRAME_DIR = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\Armory\\"
local KT_BAGS_SLOT_FRAMES = {
    kui = { frame = "kui_slot_frame", tint = "kui_slot_tint", strength = 0.90 },
    -- Bronze and gold frames need a strong tint, or blue and purple read as plain metal.
    forever = { frame = "forever_slot_bronze", tint = "forever_slot_tint", strength = 0.90 },
    retail = { frame = "retail_slot_frame", tint = "retail_slot_tint", strength = 0.80 },
    classic = { frame = "classic_slot_frame", tint = "classic_slot_tint", strength = 0.85 },
}
local KT_BAGS_FLAT_EDGE = 2

local function KT_Bags_EnsureQualityFrame(holder)
    local ring = holder.KT_QualityFrame
    if ring then
        return ring
    end
    ring = CreateFrame("Frame", nil, holder)
    ring:SetAllPoints(holder)
    ring:EnableMouse(false)
    ring.frame = ring:CreateTexture(nil, "OVERLAY", nil, 5)
    ring.frame:SetAllPoints(ring)
    ring.tint = ring:CreateTexture(nil, "OVERLAY", nil, 6)
    ring.tint:SetAllPoints(ring)
    ring.edges = {}
    for index = 1, 4 do
        ring.edges[index] = ring:CreateTexture(nil, "OVERLAY", nil, 7)
        ring.edges[index]:SetTexture(KT_BAGS_WHITE8X8)
    end
    ring.edges[1]:SetPoint("TOPLEFT"); ring.edges[1]:SetPoint("TOPRIGHT")
    ring.edges[2]:SetPoint("BOTTOMLEFT"); ring.edges[2]:SetPoint("BOTTOMRIGHT")
    ring.edges[3]:SetPoint("TOPLEFT"); ring.edges[3]:SetPoint("BOTTOMLEFT")
    ring.edges[4]:SetPoint("TOPRIGHT"); ring.edges[4]:SetPoint("BOTTOMRIGHT")
    for index, edge in ipairs(ring.edges) do
        if KT and KT.Pixel then
            if index <= 2 then KT.Pixel:SetUnitHeight(edge, KT_BAGS_FLAT_EDGE) else KT.Pixel:SetUnitWidth(edge, KT_BAGS_FLAT_EDGE) end
        elseif index <= 2 then
            edge:SetHeight(KT_BAGS_FLAT_EDGE)
        else
            edge:SetWidth(KT_BAGS_FLAT_EDGE)
        end
    end
    holder.KT_QualityFrame = ring
    return ring
end

--- Draw the rarity frame of a slot holder.
-- @param holder Frame The slot holder (real grid or options preview).
-- @param quality number|nil Item quality; nil for an empty slot.
-- @param opts table { mode = "style"|"flat"|"off", minQuality, styleKey, level }
local function KT_Bags_PaintQualityBorder(holder, quality, opts)
    if not holder then
        return
    end
    local mode = opts and opts.mode or "style"
    local ring = holder.KT_QualityFrame
    if mode == "off" or quality == nil then
        if ring then ring:Hide() end
        return
    end
    ring = KT_Bags_EnsureQualityFrame(holder)
    if opts and opts.level then
        ring:SetFrameLevel(opts.level)
    end
    -- Poor (grey) items always look dimmer than common ones, whatever quality the
    -- colour starts from: a darker frame with the grey tint.
    local poor = quality == 0
    local tinted = poor or quality >= ((opts and opts.minQuality) or 1)
    local r, g, b = KT_Bags_GetQualityColor(quality)
    -- White crafting reagents: their own soft colour instead of the plain frame.
    if quality == 1 and opts and opts.reagent and opts.reagents ~= false then
        tinted = true
        r, g, b = KT_BAGS_MARKS.reagent.r, KT_BAGS_MARKS.reagent.g, KT_BAGS_MARKS.reagent.b
    end
    -- Coloured qualities at full brightness: the game's blue (0, 0.44, 0.87) and
    -- purple read as dull metal on a thin ring. Greys and white keep their value.
    local colored = quality >= 2 and not (r == g and g == b)
    if colored then
        local peak = math.max(r, g, b)
        if peak > 0 then r, g, b = r / peak, g / peak, b / peak end
    end
    if ring.glow then ring.glow:Hide() end
    if mode == "flat" then
        ring.frame:Hide()
        ring.tint:Hide()
        for index = 1, 4 do
            ring.edges[index]:SetVertexColor(r, g, b, 1)
            ring.edges[index]:SetShown(tinted)
        end
        ring:SetShown(tinted)
        return
    end
    local style = KT_BAGS_SLOT_FRAMES[opts and opts.styleKey] or KT_BAGS_SLOT_FRAMES.kui
    for index = 1, 4 do
        ring.edges[index]:Hide()
    end
    ring.frame:SetTexture(KT_BAGS_SLOT_FRAME_DIR .. style.frame)
    if poor then
        ring.frame:SetVertexColor(0.5, 0.5, 0.5)
    else
        ring.frame:SetVertexColor(1, 1, 1)
    end
    ring.frame:Show()
    if tinted then
        ring.tint:SetTexture(KT_BAGS_SLOT_FRAME_DIR .. style.tint)
        ring.tint:SetVertexColor(r, g, b)
        ring.tint:SetAlpha(colored and 1 or style.strength)
        ring.tint:Show()
        -- A soft additive copy of the tint makes coloured rings glow a little.
        if colored then
            if not ring.glow then
                ring.glow = ring:CreateTexture(nil, "OVERLAY", nil, 7)
                ring.glow:SetAllPoints(ring)
                ring.glow:SetBlendMode("ADD")
            end
            ring.glow:SetTexture(KT_BAGS_SLOT_FRAME_DIR .. style.tint)
            ring.glow:SetVertexColor(r, g, b)
            ring.glow:SetAlpha(0.45)
            ring.glow:Show()
        end
    else
        ring.tint:Hide()
    end
    ring:Show()
end

local KT_BAGS_CATEGORY_ICONS = {
    all = KT_BAGS_ICON_TEXTURE,
    onebag = "Interface\\Icons\\INV_Misc_Bag_08",
    watched = { atlas = "friendslist-recentallies-Pin-yellow" },
    default_auto_recents = { atlas = "auctionhouse-icon-clock" },
    -- Category art by file ID; these files also exist on WoW Forever
    -- (Housing only exists on Retail).
    default_auto_equipment_sets = 4871338,
    default_hearthstone = 134414,
    default_keystone = 525134,
    default_potion = 134730,
    default_food = 133971,
    default_consumable = 7548911,
    default_questitem = { atlas = "Crosshair_Quest_64" },
    default_weapon = 3751725,
    default_armor = 4382688,
    default_reagent = 3622222,
    default_tradegoods = 132996,
    default_profession = 7548925,
    default_recipe = 134939,
    default_housing = 7726459,
    default_gem = 7549094,
    default_itemenhancement = 7549094,
    default_container = "Interface\\Icons\\INV_Misc_Bag_10",
    default_key = 134237,
    default_miscellaneous = 5524917,
    default_battlepet = 656579,
    default_toy = 454046,
    default_other = 5524917,
    -- The game's own junk marker is the gold coin it badges grey items with.
    default_junk = 133784,
    default_special_empty = "Interface\\PaperDoll\\UI-Backpack-EmptySlot",
}

-- KUI's own category art: 8 x 4 cells of 64 px (512 x 256), drawn in Photoshop
-- (tools/photoshop/bag_category_icons.jsx). Same cell order as the sheet.
local KT_BAGS_CATEGORY_ATLAS = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\Bags\\BagCategoryIcons"
local KT_BAGS_CATEGORY_ATLAS_ORDER = {
    "all", "onebag", "watched", "default_auto_recents",
    "default_auto_equipment_sets", "default_hearthstone", "default_keystone", "default_potion",
    "default_food", "default_consumable", "default_questitem", "default_weapon",
    "default_armor", "default_reagent", "default_tradegoods", "default_profession",
    "default_recipe", "default_housing", "default_gem", "default_itemenhancement",
    "default_container", "default_key", "default_miscellaneous", "default_battlepet",
    "default_toy", "default_other", "default_junk", "default_special_empty",
    "equipped_bags", "category_icons",
}
local KT_BAGS_CATEGORY_ATLAS_CELL = {}
for index, key in ipairs(KT_BAGS_CATEGORY_ATLAS_ORDER) do
    KT_BAGS_CATEGORY_ATLAS_CELL[key] = index - 1
end

--- KUI art for a category (or a toolbar glyph), nil when the sheet has none.
-- @param key string Category source or glyph name.
-- @return table|nil { file, cell }
local function KT_Bags_GetKuiIcon(key)
    local cell = key and KT_BAGS_CATEGORY_ATLAS_CELL[key]
    if not cell then
        return nil
    end
    return { file = KT_BAGS_CATEGORY_ATLAS, cell = cell }
end

local function KT_Bags_SetIconTexture(texture, icon, size)
    if not texture then
        return
    end

    size = size or KT_BAGS_SIDEBAR_ICON_SIZE
    texture:SetSize(size, size)
    texture:SetVertexColor(1, 1, 1, 1)
    if texture.SetDesaturated then
        texture:SetDesaturated(false)
    end

    if type(icon) == "table" and icon.file and icon.cell then
        texture:SetTexture(icon.file)
        local col, row = icon.cell % 8, math.floor(icon.cell / 8)
        -- Half a texel inside the cell so filtering never picks up the neighbour.
        local hx, hy = 0.5 / 512, 0.5 / 256
        texture:SetTexCoord(col / 8 + hx, (col + 1) / 8 - hx, row / 4 + hy, (row + 1) / 4 - hy)
        texture:SetSize(size, size)
        return
    end

    if type(icon) == "table" and icon.atlas and texture.SetAtlas then
        local ok = pcall(texture.SetAtlas, texture, icon.atlas, false)
        if ok then
            texture:SetSize(size, size)
            return
        end
    end

    texture:SetTexture(icon or KT_BAGS_ICON_TEXTURE)
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    texture:SetSize(size, size)
end

-- KUI's toolbar glyphs, drawn in PhotoCraft (tools/photoshop/bag_toolbar_icons.py):
-- 8 cells of 64 px in one 512 x 64 row, light grey so the accent can tint them.
local KT_BAGS_TOOLBAR_ATLAS = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\Bags\\BagToolbarIcons"
local KT_BAGS_TOOLBAR_ICON_ORDER = { "compact", "options", "watch", "close", "refresh", "sort", "bags", "search" }
-- The search box's backspace glyph is a 64 x 64 texture of its own.
local KT_BAGS_CLEAR_GLYPH = "Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\Bags\\BagSearchClear"
local KT_BAGS_TOOLBAR_ICON_CELL = {}
for index, key in ipairs(KT_BAGS_TOOLBAR_ICON_ORDER) do
    KT_BAGS_TOOLBAR_ICON_CELL[key] = index - 1
end

--- Show one toolbar glyph on a texture.
-- @param texture Texture
-- @param key string A KT_BAGS_TOOLBAR_ICON_ORDER name, or "clear".
-- @return nil
local function KT_Bags_SetToolbarGlyph(texture, key)
    if not texture then
        return
    end
    if key == "clear" then
        texture:SetTexture(KT_BAGS_CLEAR_GLYPH)
        texture:SetTexCoord(0, 1, 0, 1)
        return
    end
    local cell = KT_BAGS_TOOLBAR_ICON_CELL[key] or 0
    texture:SetTexture(KT_BAGS_TOOLBAR_ATLAS)
    -- Half a texel inside the cell so filtering never picks up the neighbour.
    local hx, hy = 0.5 / 512, 0.5 / 64
    texture:SetTexCoord(cell / 8 + hx, (cell + 1) / 8 - hx, hy, 1 - hy)
end

--- Paint a small icon button. state: nil for an action button, true for a
-- toggle that is on (accent fill and edge, full glyph), false for one that is
-- off (dim edge, desaturated glyph). A KT_Flat button is only its glyph.
-- @param button Button|nil Made by KT_Bags_CreateIconButton.
-- @param state boolean|nil
-- @return nil
local function KT_Bags_PaintIconButton(button, state)
    if not (button and button.SetBackdropColor) then
        return
    end
    if state ~= nil then
        button.KT_ToggleState = state
    end
    state = button.KT_ToggleState
    local ar, ag, ab = KT_Bags_GetAccentColor()
    local hover = button.KT_Hover == true
    if button.KT_Flat then
        button:SetBackdropColor(0, 0, 0, 0)
        button:SetBackdropBorderColor(0, 0, 0, 0)
    elseif button.KT_Danger then
        button:SetBackdropColor(0.10, 0.05, 0.05, 0.92)
        button:SetBackdropBorderColor(hover and 0.90 or 0.36, hover and 0.28 or 0.15, hover and 0.28 or 0.15, 1)
    elseif state == true then
        button:SetBackdropColor(ar * 0.24, ag * 0.24, ab * 0.24, 0.94)
        button:SetBackdropBorderColor(ar, ag, ab, hover and 1 or 0.85)
    else
        button:SetBackdropColor(0.07, 0.07, 0.085, 0.92)
        button:SetBackdropBorderColor(ar, ag, ab, hover and 0.9 or 0.32)
    end
    if button.Icon then
        local off = state == false
        local tr, tg, tb = KT_Bags_GetAccentTextColor(1, state == true and 0.45 or 0.28)
        if button.KT_Danger then
            tr, tg, tb = 1, 0.80, 0.80
        elseif button.KT_Flat and hover then
            tr, tg, tb = 1, 1, 1
        end
        button.Icon:SetVertexColor(tr, tg, tb, 1)
        if button.Icon.SetDesaturated then
            button.Icon:SetDesaturated(off and not hover)
        end
        button.Icon:SetAlpha(((off or button.KT_Flat) and not hover) and 0.62 or 1)
    end
end

--- A small square icon button with a toolbar glyph and a tooltip. The glyph
-- lives on a child frame so global skinning (StripTextures on the button)
-- cannot hide it.
-- @param parent Frame
-- @param size number Button size; the glyph is 4 px smaller.
-- @param glyph string A KT_BAGS_TOOLBAR_ICON_ORDER name.
-- @param tooltip function|nil Called with the button to fill GameTooltip.
-- @return Button
local function KT_Bags_CreateIconButton(parent, size, glyph, tooltip)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(size, size)
    button:SetBackdrop({ bgFile = KT_BAGS_WHITE8X8, edgeFile = KT_BAGS_WHITE8X8, edgeSize = 1 })
    if KT and KT.Pixel then KT.Pixel:Backdrop(button) end
    local iconFrame = CreateFrame("Frame", nil, button)
    iconFrame:SetAllPoints()
    iconFrame:SetFrameLevel(button:GetFrameLevel() + 5)
    button.KT_IconFrame = iconFrame
    button.Icon = iconFrame:CreateTexture(nil, "OVERLAY")
    button.Icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.Icon:SetSize(size - 4, size - 4)
    KT_Bags_SetToolbarGlyph(button.Icon, glyph)
    button.KT_Glyph = glyph
    button:SetScript("OnEnter", function(widget)
        widget.KT_Hover = true
        KT_Bags_PaintIconButton(widget)
        if tooltip and GameTooltip then
            GameTooltip:SetOwner(widget, "ANCHOR_BOTTOM")
            tooltip(widget)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function(widget)
        widget.KT_Hover = nil
        KT_Bags_PaintIconButton(widget)
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    KT_Bags_PaintIconButton(button)
    return button
end

local function KT_Bags_AddDefaultCategory(map, spec)
    spec.source = "default_" .. spec.key
    spec.priorityOffset = spec.priorityOffset or -70
    map[spec.source] = spec
end

local function KT_Bags_BuildDefaultSourceToCategory()
    if KT_BAGS_DEFAULT_SOURCE_TO_CATEGORY then
        return KT_BAGS_DEFAULT_SOURCE_TO_CATEGORY
    end

    local sourceToCategory = {}
    local class = Enum and Enum.ItemClass or nil

    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "keystone",
        name = KT_Bags_GetLabel("CATEGORY_KEYSTONE", LText("BAGS_CATEGORY_KEYSTONE", "Keystone")),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_KEYSTONE", "keystone"),
        priorityOffset = -40,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "potion",
        name = KT_Bags_GetLabel("CATEGORY_POTION", LText("BAGS_CATEGORY_POTION", "Potion")),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_POTION", "potion"),
        priorityOffset = -40,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "food",
        name = KT_Bags_GetLabel("CATEGORY_FOOD", LText("BAGS_CATEGORY_FOOD", "Food")),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_FOOD", "food"),
        priorityOffset = -40,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "consumable",
        name = KT_Bags_GetItemClassName(class and class.Consumable, LText("BAGS_CATEGORY_CONSUMABLE", "Consumable")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Consumable, "consumable")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "gem",
        name = KT_Bags_GetItemClassName(class and class.Gem, LText("BAGS_CATEGORY_GEM", "Gem")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Gem, "gem")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "itemenhancement",
        name = KT_Bags_GetItemClassName(class and class.ItemEnhancement, LText("BAGS_CATEGORY_ITEM_ENHANCEMENT", "Item Enhancement")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.ItemEnhancement, "item enhancement")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "profession",
        name = KT_Bags_GetItemClassName(class and class.Profession, LText("BAGS_CATEGORY_PROFESSION", "Profession")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Profession, "profession")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "key",
        name = KT_Bags_GetItemClassName(class and class.Key, LText("BAGS_CATEGORY_KEY", "Key")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Key, "key")),
        priorityOffset = -35,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "battlepet",
        name = KT_Bags_GetItemClassName(class and class.Battlepet, TOOLTIP_BATTLE_PET or "Battle Pet"),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_BATTLE_PET", "battle pet"),
        priorityOffset = -60,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "toy",
        name = KT_Bags_GetLabel("CATEGORY_TOY", TOY or LText("BAGS_CATEGORY_TOY", "Toy")),
        search = "#toy",
        priorityOffset = -20,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "housing",
        name = KT_Bags_GetItemClassName(class and class.Housing, LText("BAGS_CATEGORY_HOUSING", "Housing")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Housing, "housing")),
        priorityOffset = 0,
    })

    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "hearthstone",
        name = KT_Bags_GetLabel("CATEGORY_HEARTHSTONE", LText("BAGS_CATEGORY_HEARTHSTONE", "Hearthstone")),
        search = "#hearthstone",
        priorityOffset = -10,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "consumable",
        name = KT_Bags_GetItemClassName(class and class.Consumable, LText("BAGS_CATEGORY_CONSUMABLE", "Consumable")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Consumable, "consumable")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "reagent",
        name = KT_Bags_GetItemClassName(class and class.Reagent, LText("BAGS_CATEGORY_REAGENT", "Reagent")),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_REAGENT", "reagent"),
        priorityOffset = -50,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "auto_equipment_sets",
        name = KT_Bags_GetLabel("CATEGORY_EQUIPMENT_SETS_AUTO", LText("BAGS_CATEGORY_EQUIPMENT_SETS", "Equipment Sets")),
        auto = "equipment_sets",
        priorityOffset = -10,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "weapon",
        name = KT_Bags_GetItemClassName(class and class.Weapon, LText("BAGS_CATEGORY_WEAPON", "Weapon")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Weapon, "weapon")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "armor",
        name = KT_Bags_GetItemClassName(class and class.Armor, LText("BAGS_CATEGORY_ARMOR", "Armor")),
        search = "#"
            .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Armor, "armor"))
            .. "&#"
            .. KT_Bags_GetKeyword("KEYWORD_GEAR", "gear"),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "container",
        name = KT_Bags_GetLabel("CATEGORY_BAG", LText("BAGS_CATEGORY_BAG", "Bag")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Container, "container")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "tradegoods",
        name = KT_Bags_GetItemClassName(class and class.Tradegoods, LText("BAGS_CATEGORY_TRADEGOODS", "Trade Goods")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Tradegoods, "trade goods")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "recipe",
        name = KT_Bags_GetItemClassName(class and class.Recipe, LText("BAGS_CATEGORY_RECIPE", "Recipe")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Recipe, "recipe")),
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "questitem",
        name = KT_Bags_GetItemClassName(class and class.Questitem, LText("BAGS_CATEGORY_QUEST", "Quest")),
        search = "#" .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Questitem, "quest")),
        priorityOffset = -65,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "miscellaneous",
        name = KT_Bags_GetItemClassName(class and class.Miscellaneous, LText("BAGS_CATEGORY_MISC", "Miscellaneous")),
        search = "#"
            .. KT_Bags_SafeLower(KT_Bags_GetItemClassName(class and class.Miscellaneous, "miscellaneous"))
            .. "&!#"
            .. KT_Bags_GetKeyword("KEYWORD_GEAR", "gear"),
        priorityOffset = -30,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "other",
        name = KT_Bags_GetLabel("CATEGORY_OTHER", LText("BAGS_CATEGORY_OTHER", "Other")),
        search = "",
        priorityOffset = -90,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "junk",
        name = KT_Bags_GetLabel("CATEGORY_JUNK", LText("BAGS_CATEGORY_JUNK", "Junk")),
        search = "#" .. KT_Bags_GetKeyword("KEYWORD_JUNK", "junk"),
        priorityOffset = -15,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "auto_inventory_slots",
        name = KT_Bags_GetLabel("CATEGORY_INVENTORY_SLOTS_AUTO", LText("BAGS_CATEGORY_INVENTORY_SLOTS", "Inventory Slots")),
        auto = "inventory_slots",
        priorityOffset = -40,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "auto_recents",
        name = KT_Bags_GetLabel("CATEGORY_RECENT_AUTO", LText("BAGS_CATEGORY_RECENT", "Recent")),
        auto = "recents",
        priorityOffset = 10000,
    })
    KT_Bags_AddDefaultCategory(sourceToCategory, {
        key = "special_empty",
        name = LText("BAGS_FREE_SLOTS", "Free Slots"),
        emptySlots = true,
    })

    if _G.TSM_API then
        KT_Bags_AddDefaultCategory(sourceToCategory, {
            key = "auto_tradeskillmaster",
            name = KT_Bags_GetLabel("CATEGORY_TRADESKILLMASTER_AUTO", "TradeSkillMaster (Auto)"),
            auto = "tradeskillmaster",
            priorityOffset = -15,
        })
    end

    KT_BAGS_DEFAULT_SOURCE_TO_CATEGORY = sourceToCategory
    return sourceToCategory
end

local function KT_Bags_GetAddedItemData(itemID, itemLink)
    local petID = itemLink and tonumber((itemLink:match("battlepet:(%d+)")))
    if petID then
        return "p:" .. petID
    end
    return "i:" .. tostring(itemID or 0)
end

local function KT_Bags_GetEquipmentSetMap()
    local setIDs = C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetEquipmentSetIDs() or nil
    if not setIDs or #setIDs == 0 then
        return nil
    end

    local map = {}
    map.__setIcons = {}
    for _, setID in ipairs(setIDs) do
        local name, iconFileID = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local itemIDs = C_EquipmentSet.GetItemIDs(setID)
        if name and iconFileID then
            map.__setIcons[name] = iconFileID
        end
        if name and itemIDs then
            for _, itemID in pairs(itemIDs) do
                if itemID then
                    map[itemID] = map[itemID] or {}
                    map[itemID][name] = true
                end
            end
        end
    end

    return map
end

local function KT_Bags_GetCategoryData()
    return {
        displayOrder = CopyTable(KT_BAGS_CATEGORY_DEFAULT_ORDER),
        customCategories = {},
        categoryMods = {},
        sections = CopyTable(KT_BAGS_CATEGORY_DEFAULT_SECTIONS),
        sourceToCategory = KT_Bags_BuildDefaultSourceToCategory(),
        dividerName = KT_BAGS_CATEGORY_DIVIDER,
        sectionEnd = KT_BAGS_CATEGORY_SECTION_END,
    }
end

local function KT_Bags_GetAutoCategoryDetails(category, everything, equipmentSetMap)
    local searches, searchLabels, attachedItems, icons = {}, {}, {}, {}
    if category.auto == "equipment_sets" then
        local groupedItems = {}
        for _, item in ipairs(everything) do
            if item.setInfo then
                for _, setEntry in ipairs(item.setInfo) do
                    local setName = setEntry.name
                    if setName and setName ~= "" then
                        groupedItems[setName] = groupedItems[setName] or {}
                        groupedItems[setName][item.key] = true
                    end
                end
            elseif equipmentSetMap and item.itemID then
                local sets = equipmentSetMap[item.itemID]
                if sets then
                    for setName in pairs(sets) do
                        groupedItems[setName] = groupedItems[setName] or {}
                        groupedItems[setName][item.key] = true
                    end
                end
            end
        end

        local names = {}
        for setName in pairs(groupedItems) do
            table.insert(names, setName)
        end
        table.sort(names)

        if #names > 0 then
            for _, setName in ipairs(names) do
                local index = #searches + 1
                searches[index] = ""
                searchLabels[index] = setName
                attachedItems[index] = groupedItems[setName]
                icons[index] = equipmentSetMap and equipmentSetMap.__setIcons and equipmentSetMap.__setIcons[setName] or nil
            end
        else
            table.insert(searchLabels, KT_Bags_GetLabel("CATEGORY_EQUIPMENT_SET", CATEGORY_EQUIPMENT_SET or "Equipment Set"))
            table.insert(searches, "#" .. "equipment set")
        end
    elseif category.auto == "inventory_slots" then
        local inventorySlots = {
            "INVTYPE_2HWEAPON",
            "INVTYPE_WEAPON",
            "INVTYPE_WEAPONMAINHAND",
            "INVTYPE_WEAPONOFFHAND",
            "INVTYPE_SHIELD",
            "INVTYPE_HOLDABLE",
            "INVTYPE_RANGED",
            "INVTYPE_RANGEDRIGHT",
            "INVTYPE_THROWN",
            "INVTYPE_AMMO",
            "INVTYPE_QUIVER",
            "INVTYPE_RELIC",
            "INVTYPE_HEAD",
            "INVTYPE_SHOULDER",
            "INVTYPE_CLOAK",
            "INVTYPE_CHEST",
            "INVTYPE_ROBE",
            "INVTYPE_WRIST",
            "INVTYPE_HAND",
            "INVTYPE_WAIST",
            "INVTYPE_LEGS",
            "INVTYPE_FEET",
            "INVTYPE_NECK",
            "INVTYPE_FINGER",
            "INVTYPE_TRINKET",
            "INVTYPE_BODY",
            "INVTYPE_TABARD",
            "INVTYPE_PROFESSION_TOOL",
            "INVTYPE_PROFESSION_GEAR",
            "INVTYPE_BAG",
        }
        for _, slot in ipairs(inventorySlots) do
            local name = _G[slot]
            if name then
                table.insert(searchLabels, name)
                local gearKeyword = "gear"
                table.insert(searches, "#" .. gearKeyword .. "&#" .. name:lower())
            end
        end
    elseif category.auto == "recents" then
        table.insert(searches, "")
        table.insert(searchLabels, KT_Bags_GetLabel("CATEGORY_RECENT", RECENTLY_LOOTED or "Recent"))
        -- By slot: a new copy of an item does not bring along the stacks of it that were already there.
        local newItems = {}
        for _, item in ipairs(everything) do
            if item.isNewItem and item.bagID and item.slotID then
                newItems["slot:" .. item.bagID .. ":" .. item.slotID] = true
            end
        end
        attachedItems[1] = newItems
    elseif category.auto == "tradeskillmaster" then
        if _G.TSM_API then
            local groups = {}
            for _, item in ipairs(everything) do
                local itemString = TSM_API.ToItemString(item.itemLink)
                if itemString then
                    local groupPath = TSM_API.GetGroupPathByItem(itemString)
                    if groupPath then
                        groups[groupPath] = groups[groupPath] or {}
                        groups[groupPath][item.key] = KT_Bags_GetAddedItemData(item.itemID, item.itemLink)
                    end
                end
            end
            local prevLevel = 1
            for _, groupPath in ipairs(TSM_API.GetGroupPaths({})) do
                local parts = { strsplit("`", groupPath) }
                if #parts > prevLevel then
                    attachedItems[#searches + 1] = attachedItems[#searches]
                    attachedItems[#searches] = nil
                    table.insert(searches, #searches, "__start")
                    searchLabels[#searches] = searchLabels[#searches - 1]
                    searchLabels[#searches - 1] = parts[prevLevel]
                end
                while #parts < prevLevel do
                    prevLevel = prevLevel - 1
                    table.insert(searches, "__end")
                end
                local index = #searches + 1
                searches[index] = ""
                searchLabels[index] = parts[#parts]
                attachedItems[index] = groups[groupPath]
                prevLevel = #parts
            end
            while prevLevel > 1 do
                prevLevel = prevLevel - 1
                table.insert(searches, "__end")
            end
        end
    end

    return { searches = searches, searchLabels = searchLabels, attachedItems = attachedItems, icons = icons }
end

local function KT_Bags_ComposeCategories(everything, location, categoryData, equipmentSetMap)
    local allDetails = {}
    local customCategories = categoryData.customCategories or {}
    local categoryMods = categoryData.categoryMods or {}
    local sections = categoryData.sections or {}
    local displayOrder = categoryData.displayOrder or {}
    local sourceToCategory = categoryData.sourceToCategory or {}

    local currentSection = {}
    for _, source in ipairs(displayOrder) do
        local section = CopyTable(currentSection)
        if source == categoryData.dividerName then
            table.insert(allDetails, {
                type = "divider",
                section = section,
            })
        end
        if source == categoryData.sectionEnd then
            table.remove(currentSection)
            table.remove(section)
            table.insert(allDetails, {
                type = "divider",
                section = section,
            })
        elseif source:sub(1, 1) == "_" then
            local sectionID = source:match("^_(.*)")
            table.insert(allDetails, {
                type = "divider",
                section = section,
            })
            local sectionDetails = sections[sectionID]
            local sectionName = sectionDetails and sectionDetails.name or sectionID
            local label = LText("BAGS_SECTION_" .. sectionName, sectionName:sub(1, 1) .. sectionName:sub(2):lower())
            table.insert(currentSection, sectionID)
            table.insert(allDetails, {
                type = "section",
                source = sectionID,
                label = label,
                section = section,
            })
        end

        local priority = categoryMods[source] and categoryMods[source].priority and (categoryMods[source].priority + 1) * 200 or 0
        local mods = categoryMods[source]
        local group, groupPrefix, attachedItems
        local shouldShow = true
        if mods then
            if mods.addedItems and next(mods.addedItems) then
                attachedItems = mods.addedItems
            end
            group = mods.group
            groupPrefix = mods.showGroupPrefix
            shouldShow = mods.hideIn == nil or not mods.hideIn[location]
        end

        local category = sourceToCategory[source]
        if category and shouldShow then
            if category.auto then
                local autoDetails = KT_Bags_GetAutoCategoryDetails(category, everything, equipmentSetMap)
                local currentTree = {}
                for index = 1, #autoDetails.searches do
                    section = CopyTable(currentSection)
                    local search = autoDetails.searches[index]
                    if search == "__start" or search == "__end" then
                        if search == "__end" then
                            table.remove(currentTree)
                            table.remove(currentSection)
                            table.remove(section)
                            table.insert(allDetails, {
                                type = "divider",
                                section = section,
                            })
                        elseif search == "__start" then
                            table.insert(allDetails, {
                                type = "divider",
                                section = section,
                            })
                            table.insert(currentTree, autoDetails.searchLabels[index])
                            local sectionSource = source .. "$" .. table.concat(currentTree, "$")
                            table.insert(currentSection, sectionSource)
                            table.insert(allDetails, {
                                type = "section",
                                color = category.source,
                                source = sectionSource,
                                label = autoDetails.searchLabels[index],
                                section = section,
                            })
                        end
                    else
                        if search == "" then
                            search = "________" .. (#allDetails + 1)
                        end
                        allDetails[#allDetails + 1] = {
                            type = "category",
                            source = source,
                            search = search,
                            label = autoDetails.searchLabels[index],
                            priority = (category.priorityOffset or 0) + priority,
                            index = #allDetails + 1,
                            attachedItems = autoDetails.attachedItems[index],
                            icon = autoDetails.icons[index],
                            group = group,
                            groupPrefix = groupPrefix,
                            color = category.source,
                            auto = true,
                            autoIndex = index,
                            section = section,
                        }
                    end
                end
            elseif category.emptySlots then
                allDetails[#allDetails + 1] = {
                    type = "category",
                    source = source,
                    index = #allDetails + 1,
                    section = section,
                    search = "________" .. (#allDetails + 1),
                    priority = 0,
                    auto = true,
                    emptySlots = true,
                    label = LText("BAGS_FREE_SLOTS", "Free Slots"),
                }
            else
                allDetails[#allDetails + 1] = {
                    type = "category",
                    source = source,
                    search = category.search,
                    label = category.name,
                    priority = (category.priorityOffset or 0) + priority,
                    index = #allDetails + 1,
                    attachedItems = attachedItems,
                    group = group,
                    groupPrefix = groupPrefix,
                    section = section,
                }
            end
        end
        category = customCategories[source]
        if category and shouldShow then
            local search = (category.search or ""):lower()
            if search == "" then
                search = "________" .. (#allDetails + 1)
            end

            allDetails[#allDetails + 1] = {
                type = "category",
                source = source,
                search = search,
                label = category.name,
                priority = priority,
                index = #allDetails + 1,
                attachedItems = attachedItems,
                group = group,
                groupPrefix = groupPrefix,
                section = section,
            }
        end
    end

    local copy = tFilter(allDetails, function(a) return a.type == "category" end, true)
    table.sort(copy, function(a, b)
        if a.priority == b.priority then
            return a.index < b.index
        else
            return a.priority > b.priority
        end
    end)

    local seenSearches = {}
    local prioritisedSearches = {}
    for _, details in ipairs(copy) do
        if seenSearches[details.search] then
            details.search = "________" .. details.index
        end
        prioritisedSearches[#prioritisedSearches + 1] = details.search
        seenSearches[details.search] = true
    end

    local result = {
        details = allDetails,
        start = 1,
        searches = {},
        section = {},
        categoryKeys = {},
        prioritisedSearches = prioritisedSearches,
    }

    for index, details in ipairs(allDetails) do
        if details.search then
            details.results = {}
        end
        details.next = index + 1
        details.index = nil
        details.priority = nil
        if details.type == "category" then
            table.insert(result.searches, details.search)
            table.insert(result.section, details.section)
            result.categoryKeys[details.search] = details.source
        end
    end
    if next(allDetails) then
        allDetails[#allDetails].next = nil
    end

    return result
end

local KT_BAGS_HEARTHSTONE_ITEM_ID = 6948
local KT_Bags_ClassKeywordCache = {}
local KT_Bags_HearthstoneName

local function KT_Bags_GetClassKeyword(classID)
    if not classID then
        return ""
    end
    local cached = KT_Bags_ClassKeywordCache[classID]
    if cached == nil then
        cached = KT_Bags_SafeLower(KT_Bags_GetItemClassName(classID, ""))
        KT_Bags_ClassKeywordCache[classID] = cached
    end
    return cached
end

local function KT_Bags_GetItemQuality(item)
    return item.quality or (item.itemInfo and item.itemInfo.quality)
end

local function KT_Bags_IsGear(item)
    local equipLoc = item.equipLoc
    if equipLoc == "INVTYPE_PROFESSION_TOOL" or equipLoc == "INVTYPE_PROFESSION_GEAR" then
        return true
    end
    return KT_Bags_IsRealEquipment(item.classID, equipLoc)
end

local function KT_Bags_IsHearthstone(item)
    if item.itemID == KT_BAGS_HEARTHSTONE_ITEM_ID then
        return true
    end
    if not KT_Bags_HearthstoneName and C_Item and C_Item.GetItemNameByID then
        local name = C_Item.GetItemNameByID(KT_BAGS_HEARTHSTONE_ITEM_ID)
        if name then
            KT_Bags_HearthstoneName = KT_Bags_SafeLower(name)
        elseif C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(KT_BAGS_HEARTHSTONE_ITEM_ID)
        end
    end
    if not KT_Bags_HearthstoneName or not (item.itemInfo and item.itemInfo.isBound) then
        return false
    end
    local name = item.itemName
    if not name and item.itemID and C_Item and C_Item.GetItemNameByID then
        name = C_Item.GetItemNameByID(item.itemID)
    end
    return name ~= nil and KT_Bags_SafeLower(name):find(KT_Bags_HearthstoneName, 1, true) ~= nil
end

local KT_Bags_KeywordTests = {
    gear = KT_Bags_IsGear,
    junk = function(item)
        return KT_Bags_GetItemQuality(item) == 0 and item.isQuestItem ~= true
            and (item.classID == nil or item.classID ~= LE_ITEM_CLASS_QUESTITEM)
    end,
    keystone = function(item)
        local reagentClass = Enum and Enum.ItemClass and Enum.ItemClass.Reagent
        local keystoneSub = Enum and Enum.ItemReagentSubclass and Enum.ItemReagentSubclass.Keystone
        if reagentClass and item.classID == reagentClass and keystoneSub and item.subclassID == keystoneSub then
            return true
        end
        return item.itemLink ~= nil and item.itemLink:find("|Hkeystone:", 1, true) ~= nil
    end,
    potion = function(item)
        local sub = Enum and Enum.ItemConsumableSubclass and Enum.ItemConsumableSubclass.Potion or 1
        return item.classID == LE_ITEM_CLASS_CONSUMABLE and item.subclassID == sub
    end,
    food = function(item)
        local sub = Enum and Enum.ItemConsumableSubclass and Enum.ItemConsumableSubclass.Fooddrink or 5
        return item.classID == LE_ITEM_CLASS_CONSUMABLE and item.subclassID == sub
    end,
    reagent = function(item)
        local reagentClass = Enum and Enum.ItemClass and Enum.ItemClass.Reagent or 5
        return item.classID == reagentClass
    end,
    ["battle pet"] = function(item)
        local petClass = Enum and Enum.ItemClass and Enum.ItemClass.Battlepet
        if petClass and item.classID == petClass then
            return true
        end
        return item.itemLink ~= nil and item.itemLink:find("|Hbattlepet:", 1, true) ~= nil
    end,
    toy = function(item)
        if not item.itemID or not C_ToyBox or not C_ToyBox.GetToyInfo then
            return false
        end
        return C_ToyBox.GetToyInfo(item.itemID) ~= nil
    end,
    hearthstone = KT_Bags_IsHearthstone,
    ["equipment set"] = function(item)
        return item.setInfo ~= nil and #item.setInfo > 0
    end,
}

local function KT_Bags_ItemHasKeyword(item, keyword)
    local test = KT_Bags_KeywordTests[keyword]
    if test and test(item) then
        return true
    end
    if keyword == KT_Bags_GetClassKeyword(item.classID) then
        -- A quest-class item no quest needs any more (the game's quest info says
        -- so) is not a quest item: it leaves the Quest category, as it has no mark.
        return not (item.classID == LE_ITEM_CLASS_QUESTITEM and item.questMark == false)
    end
    local equipLoc = item.equipLoc
    local slotName = equipLoc and equipLoc ~= "" and _G[equipLoc]
    if type(slotName) == "string" and KT_Bags_SafeLower(slotName) == keyword then
        return true
    end
    return false
end

--- Evaluate a category search against a bag item.
-- Terms are joined with "&" (and) or "|" (or). A leading "!" negates a term,
-- "#word" matches an item attribute (class, slot, gear, junk...) and any other
-- text matches the item name. An empty search matches every item.
-- @param item table Collected bag slot data.
-- @param search string Search expression.
-- @return boolean True when the item matches.
local function KT_Bags_CheckItem(item, search)
    if not item or (not item.itemID and not item.itemLink) then
        return false
    end
    if search == nil or search == "" then
        return true
    end

    search = KT_Bags_SafeLower(search)
    for alternative in search:gmatch("[^|]+") do
        local allMatch = true
        for term in alternative:gmatch("[^&]+") do
            local negate = false
            if term:sub(1, 1) == "!" then
                negate = true
                term = term:sub(2)
            end

            local matched
            if term:sub(1, 1) == "#" then
                matched = KT_Bags_ItemHasKeyword(item, term:sub(2))
            else
                matched = KT_Bags_SafeLower(item.itemName):find(term, 1, true) ~= nil
            end

            if negate then
                matched = not matched
            end
            if not matched then
                allMatch = false
                break
            end
        end
        if allMatch then
            return true
        end
    end
    return false
end


-- Smart search of the search box --------------------------------------------
-- Each word typed must match the item by name, by its (localised) type,
-- subtype or equip slot, by quality, by item level or by one of these aliases,
-- in English and Spanish whatever the client language.
local KT_ItemClassIDs = (Enum and Enum.ItemClass) or {}
local function KT_Bags_ClassTest(classID)
    return function(item) return classID ~= nil and item.classID == classID end
end
local KT_BAGS_ENCHANT_TEST = function(item)
    local enhancement = KT_ItemClassIDs.ItemEnhancement or 8
    if item.classID == enhancement then
        return true
    end
    -- Enchanting materials (trade goods 12) and formulas (recipes 8).
    if item.classID == (KT_ItemClassIDs.Tradegoods or 7) and item.subclassID == 12 then
        return true
    end
    if item.classID == (KT_ItemClassIDs.Recipe or 9) and item.subclassID == 8 then
        return true
    end
    return KT_Bags_SafeLower(item.itemName):find("enchant", 1, true) ~= nil
        or KT_Bags_SafeLower(item.itemName):find("encant", 1, true) ~= nil
end
local KT_BAGS_SEARCH_ALIASES = {
    weapon = KT_Bags_ClassTest(KT_ItemClassIDs.Weapon or 2),
    arma = KT_Bags_ClassTest(KT_ItemClassIDs.Weapon or 2),
    armor = KT_Bags_ClassTest(KT_ItemClassIDs.Armor or 4),
    armour = KT_Bags_ClassTest(KT_ItemClassIDs.Armor or 4),
    armadura = KT_Bags_ClassTest(KT_ItemClassIDs.Armor or 4),
    gear = KT_Bags_IsGear,
    equipment = KT_Bags_IsGear,
    equipo = KT_Bags_IsGear,
    enchant = KT_BAGS_ENCHANT_TEST,
    enchanting = KT_BAGS_ENCHANT_TEST,
    encantamiento = KT_BAGS_ENCHANT_TEST,
    gem = KT_Bags_ClassTest(KT_ItemClassIDs.Gem or 3),
    gema = KT_Bags_ClassTest(KT_ItemClassIDs.Gem or 3),
    consumable = KT_Bags_ClassTest(KT_ItemClassIDs.Consumable or 0),
    consumible = KT_Bags_ClassTest(KT_ItemClassIDs.Consumable or 0),
    potion = KT_Bags_KeywordTests.potion,
    ["poción"] = KT_Bags_KeywordTests.potion,
    pocion = KT_Bags_KeywordTests.potion,
    food = KT_Bags_KeywordTests.food,
    drink = KT_Bags_KeywordTests.food,
    comida = KT_Bags_KeywordTests.food,
    bebida = KT_Bags_KeywordTests.food,
    reagent = KT_Bags_KeywordTests.reagent,
    reactivo = KT_Bags_KeywordTests.reagent,
    tradegoods = KT_Bags_ClassTest(KT_ItemClassIDs.Tradegoods or 7),
    material = KT_Bags_ClassTest(KT_ItemClassIDs.Tradegoods or 7),
    crafting = KT_Bags_ClassTest(KT_ItemClassIDs.Tradegoods or 7),
    recipe = KT_Bags_ClassTest(KT_ItemClassIDs.Recipe or 9),
    receta = KT_Bags_ClassTest(KT_ItemClassIDs.Recipe or 9),
    quest = function(item) return item.isQuestItem == true or (item.questMark == nil and item.classID == LE_ITEM_CLASS_QUESTITEM) end,
    ["misión"] = function(item) return item.isQuestItem == true or (item.questMark == nil and item.classID == LE_ITEM_CLASS_QUESTITEM) end,
    mision = function(item) return item.isQuestItem == true or (item.questMark == nil and item.classID == LE_ITEM_CLASS_QUESTITEM) end,
    junk = KT_Bags_KeywordTests.junk,
    trash = KT_Bags_KeywordTests.junk,
    basura = KT_Bags_KeywordTests.junk,
    key = KT_Bags_ClassTest(KT_ItemClassIDs.Key or 13),
    llave = KT_Bags_ClassTest(KT_ItemClassIDs.Key or 13),
    bag = KT_Bags_ClassTest(KT_ItemClassIDs.Container or 1),
    container = KT_Bags_ClassTest(KT_ItemClassIDs.Container or 1),
    bolsa = KT_Bags_ClassTest(KT_ItemClassIDs.Container or 1),
    glyph = KT_Bags_ClassTest(KT_ItemClassIDs.Glyph or 16),
    glifo = KT_Bags_ClassTest(KT_ItemClassIDs.Glyph or 16),
    toy = KT_Bags_KeywordTests.toy,
    juguete = KT_Bags_KeywordTests.toy,
    pet = KT_Bags_KeywordTests["battle pet"],
    mascota = KT_Bags_KeywordTests["battle pet"],
    hearthstone = KT_Bags_IsHearthstone,
    keystone = KT_Bags_KeywordTests.keystone,
    set = KT_Bags_KeywordTests["equipment set"],
    conjunto = KT_Bags_KeywordTests["equipment set"],
    new = function(item) return item.isNewItem == true end,
    nuevo = function(item) return item.isNewItem == true end,
    bound = function(item) return item.itemInfo ~= nil and item.itemInfo.isBound == true end,
    soulbound = function(item) return item.itemInfo ~= nil and item.itemInfo.isBound == true end,
    ligado = function(item) return item.itemInfo ~= nil and item.itemInfo.isBound == true end,
    -- Gear that is not bound yet (bind on equip or use).
    boe = function(item) return KT_Bags_IsGear(item) and not (item.itemInfo and item.itemInfo.isBound) end,
}
-- Quality words: English, Spanish and the client's own names (ITEM_QUALITYn_DESC).
local KT_BAGS_QUALITY_WORDS = {
    poor = 0, grey = 0, gray = 0, gris = 0, pobre = 0,
    common = 1, ["común"] = 1, comun = 1, white = 1, blanco = 1,
    uncommon = 2, green = 2, verde = 2,
    rare = 3, blue = 3, raro = 3, azul = 3,
    epic = 4, purple = 4, ["épico"] = 4, epico = 4, morado = 4,
    legendary = 5, orange = 5, legendario = 5, naranja = 5,
    artifact = 6, artefacto = 6,
    heirloom = 7, reliquia = 7,
}
for quality = 0, 8 do
    local name = _G["ITEM_QUALITY" .. quality .. "_DESC"]
    if type(name) == "string" and name ~= "" then
        KT_BAGS_QUALITY_WORDS[lower(name)] = quality
    end
end
-- Equip slot words, besides the client's own slot names (_G[INVTYPE_*]).
local KT_BAGS_SLOT_WORDS = {
    ring = { INVTYPE_FINGER = true }, anillo = { INVTYPE_FINGER = true },
    trinket = { INVTYPE_TRINKET = true }, abalorio = { INVTYPE_TRINKET = true },
    neck = { INVTYPE_NECK = true }, cuello = { INVTYPE_NECK = true },
    head = { INVTYPE_HEAD = true }, cabeza = { INVTYPE_HEAD = true },
    shoulder = { INVTYPE_SHOULDER = true }, hombros = { INVTYPE_SHOULDER = true },
    chest = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, pecho = { INVTYPE_CHEST = true, INVTYPE_ROBE = true },
    waist = { INVTYPE_WAIST = true }, belt = { INVTYPE_WAIST = true }, cintura = { INVTYPE_WAIST = true },
    legs = { INVTYPE_LEGS = true }, piernas = { INVTYPE_LEGS = true },
    feet = { INVTYPE_FEET = true }, boots = { INVTYPE_FEET = true }, pies = { INVTYPE_FEET = true },
    wrist = { INVTYPE_WRIST = true }, bracers = { INVTYPE_WRIST = true }, ["muñeca"] = { INVTYPE_WRIST = true },
    hands = { INVTYPE_HAND = true }, gloves = { INVTYPE_HAND = true }, manos = { INVTYPE_HAND = true },
    back = { INVTYPE_CLOAK = true }, cloak = { INVTYPE_CLOAK = true }, capa = { INVTYPE_CLOAK = true },
    shield = { INVTYPE_SHIELD = true }, escudo = { INVTYPE_SHIELD = true },
    offhand = { INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true, INVTYPE_WEAPONOFFHAND = true },
    ["two-hand"] = { INVTYPE_2HWEAPON = true }, ["2h"] = { INVTYPE_2HWEAPON = true },
    ranged = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true },
}

local function KT_Bags_LowerField(item, field)
    local value = item[field]
    if type(value) ~= "string" then
        return nil
    end
    local cacheKey = "KT_Lower_" .. field
    if item[cacheKey] == nil then
        item[cacheKey] = lower(value)
    end
    return item[cacheKey]
end

--- Item level filter: "ilvl>200", "ilvl<=100", "ilvl=213", ">200", "200-250".
-- @return boolean|nil nil when the word is not an item level filter.
local function KT_Bags_MatchItemLevel(item, term)
    local low, high = term:match("^(%d+)%-(%d+)$")
    if low then
        local level = item.itemLevel
        return level ~= nil and level >= tonumber(low) and level <= tonumber(high)
    end
    local op, value = term:match("^[%a]*[:]?([<>]=?)(%d+)$")
    if not op then
        op, value = term:match("^ilvl[:]?(=)(%d+)$")
        if not op then
            value = term:match("^ilvl[:]?(%d+)$")
            op = value and "="
        end
    end
    if not op then
        return nil
    end
    local level, target = item.itemLevel, tonumber(value)
    if not level then
        return false
    end
    if op == ">" then return level > target end
    if op == ">=" then return level >= target end
    if op == "<" then return level < target end
    if op == "<=" then return level <= target end
    return level == target
end

--- One search word against one item.
-- @return boolean
local function KT_Bags_SmartTermMatches(item, term)
    if term == "" then
        return true
    end
    if term:sub(1, 1) == "#" then
        return KT_Bags_ItemHasKeyword(item, term:sub(2))
    end
    local name = KT_Bags_LowerField(item, "itemName") or ""
    if name:find(term, 1, true) then
        return true
    end
    local levelMatch = KT_Bags_MatchItemLevel(item, term)
    if levelMatch ~= nil then
        return levelMatch
    end
    local alias = KT_BAGS_SEARCH_ALIASES[term]
    if alias and alias(item) then
        return true
    end
    local quality = KT_BAGS_QUALITY_WORDS[term]
    if quality ~= nil then
        return (item.quality or (item.itemInfo and item.itemInfo.quality)) == quality
    end
    local slots = KT_BAGS_SLOT_WORDS[term]
    if slots and item.equipLoc and slots[item.equipLoc] then
        return true
    end
    -- The client's own words: item type and subtype ("Arma", "Espadas"), and slot names.
    -- Three letters at least, so a short word does not match everything.
    if #term >= 3 then
        local itemType = KT_Bags_LowerField(item, "itemType")
        local itemSubType = KT_Bags_LowerField(item, "itemSubType")
        if (itemType and itemType:find(term, 1, true)) or (itemSubType and itemSubType:find(term, 1, true)) then
            return true
        end
        local slotName = item.equipLoc and item.equipLoc ~= "" and _G[item.equipLoc]
        if type(slotName) == "string" and lower(slotName):find(term, 1, true) then
            return true
        end
    end
    return false
end

--- The search box: "|" separates alternatives; within one, every word must
-- match (a leading "!" negates a word); the whole text matching the name wins.
-- @param item table Collected bag slot data.
-- @param text string Lower-case, trimmed search text.
-- @return boolean
local function KT_Bags_SmartSearch(item, text)
    if not item or (not item.itemLink and not item.itemID) then
        return false
    end
    if text == nil or text == "" then
        return true
    end
    local name = KT_Bags_LowerField(item, "itemName") or ""
    if name:find(text, 1, true) then
        return true
    end
    -- As before: the link text too (item ID, a pasted link).
    local link = KT_Bags_LowerField(item, "itemLink")
    if link and #text >= 3 and link:find(text, 1, true) then
        return true
    end
    for alternative in text:gmatch("[^|]+") do
        local allMatch, any = true, false
        for word in alternative:gmatch("[^%s&]+") do
            any = true
            local negate = word:sub(1, 1) == "!"
            if negate then
                word = word:sub(2)
            end
            local matched = KT_Bags_SmartTermMatches(item, word)
            if negate then
                matched = not matched
            end
            if not matched then
                allMatch = false
                break
            end
        end
        if any and allMatch then
            return true
        end
    end
    return false
end

local function KT_Bags_ApplyCategorySearches(composed, everything)
    if not composed or not composed.details or not composed.prioritisedSearches then
        return
    end

    local detailsBySearch = {}
    for _, details in ipairs(composed.details) do
        if details.search then
            details.results = {}
            detailsBySearch[details.search] = details
        end
    end

    local attachedSearchByKey = {}
    for _, search in ipairs(composed.prioritisedSearches) do
        local details = detailsBySearch[search]
        if details and details.attachedItems then
            for key, hit in pairs(details.attachedItems) do
                if hit and not attachedSearchByKey[key] then
                    attachedSearchByKey[key] = search
                end
            end
        end
    end

    -- An item goes to the category the user pinned it to; otherwise to the
    -- highest-priority search it satisfies, or nowhere.
    local searches = composed.prioritisedSearches
    local rank = {}
    for i = 1, #searches do
        rank[searches[i]] = i
    end
    local function HomeFor(item)
        local pinned = attachedSearchByKey[item.key]
            or attachedSearchByKey[KT_Bags_GetAddedItemData(item.itemID, item.itemLink)]
        -- Slot entries (new items) and item entries compete by category priority.
        local bySlot = item.bagID and item.slotID and attachedSearchByKey["slot:" .. item.bagID .. ":" .. item.slotID]
        if bySlot and (not pinned or (rank[bySlot] or math.huge) < (rank[pinned] or math.huge)) then
            pinned = bySlot
        end
        if pinned then return pinned end
        for i = 1, #searches do
            if KT_Bags_CheckItem(item, searches[i]) then return searches[i] end
        end
    end

    for _, item in ipairs(everything) do
        local home = HomeFor(item)
        if home then
            local results = detailsBySearch[home].results
            results[#results + 1] = item
        end
    end
end

--- Execute a callback with Blizzard's error handler protection.
-- @param func function Callback to execute safely.
-- @param ... any Callback arguments.
-- @return boolean, any xpcall success flag and first return value.
local function KT_SafeCallback(func, ...)
    return xpcall(func, CallErrorHandler, ...)
end

--- Return the public KullThranUI table used for externally callable methods.
-- @return table Public addon table.
local function KT_GetPublicAddon()
    _G.KullThranUI = _G.KullThranUI or _G.KT or KT
    return _G.KullThranUI
end

local function KT_BagsDebugPrint(...)
    if not Mod or not Mod._ktBagsDebug then
        return
    end
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring(select(i, ...))
    end
    local msg = "[ktbagsdebug] " .. table.concat(parts, " ")
    if KT and KT.Print then
        KT:Print(msg)
    elseif _G.DEFAULT_CHAT_FRAME then
        _G.DEFAULT_CHAT_FRAME:AddMessage(msg)
    else
        print(msg)
    end
end

_G.SLASH_KTBAGSDEBUG1 = "/ktbagsdebug"
SlashCmdList["KTBAGSDEBUG"] = function()
    Mod._ktBagsDebug = not Mod._ktBagsDebug
    local state = Mod._ktBagsDebug and LText("ON", "ON") or LText("OFF", "OFF")
    if KT and KT.Print then
        KT:Print("[ktbagsdebug] " .. state)
    elseif _G.DEFAULT_CHAT_FRAME then
        _G.DEFAULT_CHAT_FRAME:AddMessage("[ktbagsdebug] " .. state)
    else
        print("[ktbagsdebug] " .. state)
    end
end

--- Normalize public API arguments so both dot and colon calls work.
-- @param first any First received argument.
-- @param second any Second received argument.
-- @return any Normalized payload argument.
local function KT_NormalizePublicSingleArg(first, second)
    if type(first) == "table" and second ~= nil then
        return second
    end

    return first
end

--- Return the item count shown on a live bag item.
-- @param itemInfo table|nil Container item info.
-- @return number Stack count.
local function KT_GetStackCount(itemInfo)
    if type(itemInfo) ~= "table" then
        return 0
    end

    return itemInfo.stackCount or itemInfo.quantity or 0
end

-- Item tooltip text for a bag slot, as { lines = { { leftText, leftColor, rightText, rightColor } } }.
-- The client's tooltip data API supplies it directly; the hidden tooltip frame below
-- is the fallback for clients that lack that API.
local KT_Bags_ReadTipFrame
do
    local frame = CreateFrame("GameTooltip", "KT_BagsTooltipScanner", nil, "GameTooltipTemplate")
    frame:SetOwner(WorldFrame, "ANCHOR_NONE")

    local function textAndColor(region)
        return region:GetText(), CreateColor(region:GetTextColor())
    end

    KT_Bags_ReadTipFrame = function(fill)
        frame:ClearLines()
        fill(frame)

        -- Rows are named <frame>TextLeftN / TextRightN; read until the template runs out.
        local base = frame:GetName()
        local lines = {}
        local row = 1
        local left = _G[base .. "TextLeft" .. row]
        while left do
            local right = _G[base .. "TextRight" .. row]
            local line = {}
            line.leftText, line.leftColor = textAndColor(left)
            if right and right:IsShown() then
                line.rightText, line.rightColor = textAndColor(right)
            end
            if line.leftText or line.rightText then
                lines[#lines + 1] = line
            end
            row = row + 1
            left = _G[base .. "TextLeft" .. row]
        end
        return { lines = lines }
    end
end

local function KT_Bags_BuildTooltipGetter(bagID, slotID, itemLink)
    local info = C_TooltipInfo
    if info and info.GetBagItem then
        return function()
            return info.GetBagItem(bagID, slotID)
        end
    end

    if itemLink ~= nil and itemLink ~= "" then
        return function()
            return KT_Bags_ReadTipFrame(function(tip)
                tip:SetHyperlink(itemLink)
            end)
        end
    end

    return function()
        return { lines = {} }
    end
end

local function KT_Bags_FormatMoney(amount)
    if GetMoneyString then
        local result = GetMoneyString(amount, true)
        result = result:gsub("0:0:2:0", "15")
        result = result:gsub("|T", " |T")
        return result
    end

    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local copper = amount % 100
    if BreakUpLargeNumbers then
        gold = BreakUpLargeNumbers(gold)
    end
    return format("%sg %ds %dc", gold, silver, copper)
end

--- Apply a consistent icon-button skin to a module-owned button.
-- @param button Button Button to style.
-- @param iconPath string Texture path used for the icon art.
-- @return Texture Created icon texture.
local function KT_StyleIconButton(button, iconPath)
    KT:AddBackdrop(button, 0.05, 0.04, 0.07, 0.92)
    KT:AddBorder(button, KT_BRAND_COLOR.r, KT_BRAND_COLOR.g, KT_BRAND_COLOR.b, 0.45)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    icon:SetTexture(iconPath)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetVertexColor(0.95, 0.95, 1.0, 0.95)
    button.KT_Icon = icon

    button:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    local highlight = button:GetHighlightTexture()
    highlight:SetVertexColor(KT_BRAND_COLOR.r, KT_BRAND_COLOR.g, KT_BRAND_COLOR.b, 0.12)

    return icon
end

--- Hide Blizzard backpack windows and route bag toggles into the native KullThranUI frame.
-- This prevents duplicated inventory UIs when the native bags module is enabled.
-- @param module table Bags module instance.
-- @return nil
local function KT_InstallNativeBagOverride(module)
    if _G.KT_BagsOverrideInstalled then
        return
    end

    local suppressBagAPIHooks = false

    local function WithSuppressedBagAPIHooks(callback)
        local previous = suppressBagAPIHooks
        suppressBagAPIHooks = true
        local ok, result = pcall(callback)
        suppressBagAPIHooks = previous
        if not ok then
            error(result)
        end
        return result
    end

    -- Blizzard forgets the new items of a bag window as it hides (UpdateNewItemList), and these windows are hidden
    -- as soon as they open: KUI keeps them first, so its window can still mark them.
    local function rememberNewItems()
        if module and module.RememberNewItems then
            module:RememberNewItems()
        end
    end

    -- The key ring is not part of KUI's window: Blizzard keeps showing it.
    local function isKeyRing(frame)
        local keyRing = _G.KEYRING_CONTAINER
        return keyRing ~= nil and frame and frame.GetID and frame:GetID() == keyRing
    end

    local function hideDefaultBags()
        WithSuppressedBagAPIHooks(function()
            if _G.ContainerFrameCombinedBags then
                _G.ContainerFrameCombinedBags:Hide()
                if not _G.ContainerFrameCombinedBags.KT_HideHooked then
                    _G.ContainerFrameCombinedBags:HookScript("OnShow", function(frame)
                        rememberNewItems()
                        WithSuppressedBagAPIHooks(function()
                            frame:Hide()
                        end)
                    end)
                    _G.ContainerFrameCombinedBags.KT_HideHooked = true
                end
            end

            local index = 1
            while _G["ContainerFrame" .. index] do
                local frame = _G["ContainerFrame" .. index]
                if not isKeyRing(frame) then
                    frame:Hide()
                end
                if not frame.KT_HideHooked then
                    frame:HookScript("OnShow", function(widget)
                        if isKeyRing(widget) then
                            return
                        end
                        rememberNewItems()
                        WithSuppressedBagAPIHooks(function()
                            widget:Hide()
                        end)
                    end)
                    frame.KT_HideHooked = true
                end
                index = index + 1
            end
        end)
    end

    local function showNativeWindow()
        hideDefaultBags()
        if module and module.CreateNativeWindow then
            local window = module:CreateNativeWindow()
            if window then
                window:Show()
                if module.db and module.db.window then
                    module.db.window.visible = true
                end
                if module.RefreshBagSlots then
                    module:RefreshBagSlots()
                end
            end
        end
    end

    local function toggleNativeWindow()
        hideDefaultBags()
        if module and module.ToggleWindow then
            module:ToggleWindow()
        else
            showNativeWindow()
        end
    end

    local function closeNativeWindow()
        hideDefaultBags()
        if _G.KT_BagsWindow then
            _G.KT_BagsWindow:Hide()
            if module and module.db and module.db.window then
                module.db.window.visible = false
            end
        end
    end

    local pendingAction = nil
    local flushScheduled = false

    local function flushPendingAction()
        flushScheduled = false

        local action = pendingAction
        pendingAction = nil

        if action == "show" then
            showNativeWindow()
        elseif action == "hide" then
            closeNativeWindow()
        elseif action == "toggle" then
            toggleNativeWindow()
        end
    end

    local function queueAction(action)
        if action ~= "show" and action ~= "hide" and action ~= "toggle" then
            return
        end

        -- Blizzard bag APIs call each other internally, and these are post-hooks:
        -- the inner call reports first and the outer one, the real intent, last.
        -- ToggleAllBags -> OpenAllBags reports show, then toggle (a toggle);
        -- a merchant's OpenAllBags -> OpenBackpack -> ToggleBackpack (Blizzard's
        -- bags are hidden, so OpenBackpack toggles them) reports toggle, then
        -- show (an open: the KUI window must not close). The last call wins.
        pendingAction = action

        if flushScheduled then
            return
        end

        flushScheduled = true
        if C_Timer and C_Timer.After then
            C_Timer.After(0, flushPendingAction)
        else
            flushPendingAction()
        end
    end

    _G.KT_HideDefaultBags = hideDefaultBags

    if hooksecurefunc then
        hooksecurefunc("ToggleAllBags", function()
            if suppressBagAPIHooks then return end
            queueAction("toggle")
        end)
        -- A window that opens the bags (merchant, bank, mail...) closes them on
        -- hide only if it was the one that opened them: bags already open stay.
        local openedByFrame = {}
        local function FrameName(frame)
            return type(frame) == "table" and frame.GetName and frame:GetName() or nil
        end
        hooksecurefunc("OpenAllBags", function(frame)
            if suppressBagAPIHooks then return end
            local name = FrameName(frame)
            if name and openedByFrame[name] == nil then
                local window = _G.KT_BagsWindow
                openedByFrame[name] = not (window and window:IsShown())
            end
            queueAction("show")
        end)
        hooksecurefunc("CloseAllBags", function(frame)
            if suppressBagAPIHooks then return end
            local name = FrameName(frame)
            if name and openedByFrame[name] ~= nil then
                local openedIt = openedByFrame[name]
                openedByFrame[name] = nil
                if not openedIt then return end
            end
            queueAction("hide")
        end)
        if _G.ToggleBackpack and _G.ToggleBackpack ~= _G.ToggleAllBags then
            hooksecurefunc("ToggleBackpack", function()
                if suppressBagAPIHooks then return end
                queueAction("toggle")
            end)
        end
        if _G.OpenBackpack and _G.OpenBackpack ~= _G.OpenAllBags then
            hooksecurefunc("OpenBackpack", function()
                if suppressBagAPIHooks then return end
                queueAction("show")
            end)
        end
        if _G.CloseBackpack and _G.CloseBackpack ~= _G.CloseAllBags then
            hooksecurefunc("CloseBackpack", function()
                if suppressBagAPIHooks then return end
                queueAction("hide")
            end)
        end
        -- The bag bar's slot buttons toggle one bag: they toggle KUI's window, which holds them all.
        if _G.ToggleBag then
            hooksecurefunc("ToggleBag", function(bagID)
                if suppressBagAPIHooks or type(bagID) ~= "number" then return end
                local reagentBag = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or _G.REAGENTBAG_CONTAINER
                if (bagID >= BACKPACK_START and bagID <= BACKPACK_END) or bagID == reagentBag then
                    queueAction("toggle")
                end
            end)
        end
    end

    _G.KT_BagsOverrideInstalled = true
end


--- Ensure the module database exists with safe defaults.
-- @return nil
function Mod:EnsureDB()
    KT.db.profile.bags = KT.db.profile.bags or {
        enable = true,
        watchedItems = {},
        viewMode = "category",
        lockPosition = false,
        clearSearchOnClose = true,
        showItemLevel = true,
        itemSize = KT_ITEM_SIZE,
        columns = KT_BAGS_COLUMNS,
        smallCategories = false,
        itemLevelColorByRarity = true,
        showEquippedBags = false,
        bagIconStyle = "modern",
        bagIconSize = KT_EQUIPPED_BAG_ICON_SIZE,
        panelColor = { r = KT_BAGS_DEFAULT_PANEL_COLOR.r, g = KT_BAGS_DEFAULT_PANEL_COLOR.g, b = KT_BAGS_DEFAULT_PANEL_COLOR.b, a = KT_BAGS_DEFAULT_PANEL_COLOR.a },
        currency = {
            show = true,
            showGold = true,
            mode = "backpack",
            max = 3,
            spacing = KT_FOOTER_CURRENCY_SPACING,
            customList = "",
            clickOpensTokenFrame = true,
            rightClickUntracks = true,
            enableTracking = true,
            showTrackingGains = true,
        },
        currencyTracking = {},
        window = {
            visible = true,
            width = KT_BAGS_WINDOW_WIDTH,
            height = KT_BAGS_WINDOW_HEIGHT,
            migratedLayoutV5 = true,
            migratedLayoutV6 = true,
            migratedLayoutV7 = true,
            migratedLayoutV8 = true,
            migratedLayoutV9 = true,
            migratedLayoutV10 = true,
        },
    }

    KT.db.profile.bags.window = KT.db.profile.bags.window or {}
    if KT.db.profile.bags.window.visible == nil then
        KT.db.profile.bags.window.visible = true
    end
    KT.db.profile.bags.viewMode = KT.db.profile.bags.viewMode or "category"
    if KT.db.profile.bags.lockPosition == nil then KT.db.profile.bags.lockPosition = false end
    if KT.db.profile.bags.clearSearchOnClose == nil then KT.db.profile.bags.clearSearchOnClose = true end
    if KT.db.profile.bags.showItemLevel == nil then KT.db.profile.bags.showItemLevel = true end
    KT.db.profile.bags.itemSize = KT.db.profile.bags.itemSize or KT_ITEM_SIZE
    KT.db.profile.bags.columns = KT.db.profile.bags.columns or KT_BAGS_COLUMNS
    if KT.db.profile.bags.smallCategories == nil then KT.db.profile.bags.smallCategories = false end
    if KT.db.profile.bags.itemLevelColorByRarity == nil then KT.db.profile.bags.itemLevelColorByRarity = true end
    if KT.db.profile.bags.showEquippedBags == nil then KT.db.profile.bags.showEquippedBags = false end
    KT.db.profile.bags.bagIconStyle = KT.db.profile.bags.bagIconStyle or "modern"
    KT.db.profile.bags.bagIconSize = KT.db.profile.bags.bagIconSize or KT_EQUIPPED_BAG_ICON_SIZE
    KT.db.profile.bags.currency = KT.db.profile.bags.currency or {}
    if KT.db.profile.bags.currency.show == nil then KT.db.profile.bags.currency.show = true end
    if KT.db.profile.bags.currency.showGold == nil then KT.db.profile.bags.currency.showGold = true end
    KT.db.profile.bags.currency.mode = KT.db.profile.bags.currency.mode or "backpack"
    KT.db.profile.bags.currency.max = KT.db.profile.bags.currency.max or 3
    KT.db.profile.bags.currency.spacing = KT.db.profile.bags.currency.spacing or KT_FOOTER_CURRENCY_SPACING
    KT.db.profile.bags.currency.customList = KT.db.profile.bags.currency.customList or ""
    if KT.db.profile.bags.currency.clickOpensTokenFrame == nil then KT.db.profile.bags.currency.clickOpensTokenFrame = true end
    if KT.db.profile.bags.currency.rightClickUntracks == nil then KT.db.profile.bags.currency.rightClickUntracks = true end
    if KT.db.profile.bags.currency.enableTracking == nil then KT.db.profile.bags.currency.enableTracking = true end
    if KT.db.profile.bags.currency.showTrackingGains == nil then KT.db.profile.bags.currency.showTrackingGains = true end
    KT.db.profile.bags.currencyTracking = KT.db.profile.bags.currencyTracking or {}
    KT.db.profile.bags.panelColor = KT.db.profile.bags.panelColor or { r = KT_BAGS_DEFAULT_PANEL_COLOR.r, g = KT_BAGS_DEFAULT_PANEL_COLOR.g, b = KT_BAGS_DEFAULT_PANEL_COLOR.b, a = KT_BAGS_DEFAULT_PANEL_COLOR.a }
    if KT.db.profile.bags.window.migratedLayoutV6 ~= true then
        local width = tonumber(KT.db.profile.bags.window.width) or 760
        local height = tonumber(KT.db.profile.bags.window.height) or 560
        KT.db.profile.bags.window.width = math.max(480, math.floor((width * 0.75) + 0.5))
        KT.db.profile.bags.window.height = math.max(320, math.floor((height * 0.75) + 0.5))
        KT.db.profile.bags.window.migratedLayoutV6 = true
    end
    if KT.db.profile.bags.window.migratedLayoutV7 ~= true then
        local height = tonumber(KT.db.profile.bags.window.height) or 420
        KT.db.profile.bags.window.height = math.max(320, math.floor((height * 0.85) + 0.5))
        KT.db.profile.bags.window.migratedLayoutV7 = true
    end
    if KT.db.profile.bags.window.migratedLayoutV9 ~= true then
        -- Width now follows the column count and the height no longer grows
        -- with the content. Move the old defaults (40 px
        -- icons, 540 px minimum height) to the new, smaller ones.
        if (tonumber(KT.db.profile.bags.itemSize) or 40) == 40 then
            KT.db.profile.bags.itemSize = KT_ITEM_SIZE
        end
        if (tonumber(KT.db.profile.bags.window.height) or 540) == 540 then
            KT.db.profile.bags.window.height = KT_BAGS_WINDOW_HEIGHT
        end
        KT.db.profile.bags.window.migratedLayoutV9 = true
    end
    if KT.db.profile.bags.window.migratedLayoutV10 ~= true then
        -- The toolbar got shorter: the bag slot icons that were still at the
        -- old default size move to the new one. A size the player chose stays.
        if tonumber(KT.db.profile.bags.bagIconSize) == KT_EQUIPPED_BAG_ICON_SIZE_OLD then
            KT.db.profile.bags.bagIconSize = KT_EQUIPPED_BAG_ICON_SIZE
        end
        KT.db.profile.bags.window.migratedLayoutV10 = true
    end
    if KT.db.profile.bags.window.migratedLayoutV8 ~= true then
        local width = tonumber(KT.db.profile.bags.window.width) or KT_BAGS_WINDOW_WIDTH
        local height = tonumber(KT.db.profile.bags.window.height) or KT_BAGS_WINDOW_HEIGHT
        if width <= 620 then
            KT.db.profile.bags.window.width = KT_BAGS_WINDOW_WIDTH
        end
        if height <= 430 then
            KT.db.profile.bags.window.height = KT_BAGS_WINDOW_HEIGHT
        end
        if (tonumber(KT.db.profile.bags.itemSize) or KT_ITEM_SIZE) <= 36 then
            KT.db.profile.bags.itemSize = KT_ITEM_SIZE
        end
        KT.db.profile.bags.window.migratedLayoutV8 = true
    end
    do
        -- Migrate the old default (#0D1217-ish) to the new desired default (#331900).
        local c = KT.db.profile.bags.panelColor
        if type(c) ~= "table" then
            KT.db.profile.bags.panelColor = { r = KT_BAGS_DEFAULT_PANEL_COLOR.r, g = KT_BAGS_DEFAULT_PANEL_COLOR.g, b = KT_BAGS_DEFAULT_PANEL_COLOR.b, a = KT_BAGS_DEFAULT_PANEL_COLOR.a }
        else
            local function Nearly(a, b)
                if type(a) ~= "number" or type(b) ~= "number" then return false end
                return math.abs(a - b) < 0.0001
            end
            if Nearly(c.r, 0.05) and Nearly(c.g, 0.07) and Nearly(c.b, 0.09) and Nearly(c.a or 0.94, 0.94) then
                KT.db.profile.bags.panelColor = { r = KT_BAGS_DEFAULT_PANEL_COLOR.r, g = KT_BAGS_DEFAULT_PANEL_COLOR.g, b = KT_BAGS_DEFAULT_PANEL_COLOR.b, a = KT_BAGS_DEFAULT_PANEL_COLOR.a }
            else
                c.a = c.a or KT_BAGS_DEFAULT_PANEL_COLOR.a
            end
        end
    end
    if not KT.db.profile.bags.window.migratedLayoutV5 then
        KT.db.profile.bags.window.width = KT_BAGS_WINDOW_WIDTH
        KT.db.profile.bags.window.height = KT_BAGS_WINDOW_HEIGHT
        KT.db.profile.bags.window.migratedLayoutV5 = true
    end
    KT.db.profile.bags.window.width = KT.db.profile.bags.window.width or KT_BAGS_WINDOW_WIDTH
    KT.db.profile.bags.window.height = KT.db.profile.bags.window.height or KT_BAGS_WINDOW_HEIGHT
    KT.db.profile.bags.watchedItems = KT.db.profile.bags.watchedItems or {}
    for key, value in pairs(KT_BAGS_DISPLAY_DEFAULTS) do
        if KT.db.profile.bags[key] == nil then
            KT.db.profile.bags[key] = value
        end
    end
    -- The rarity colour now starts at Common: profiles still on the old default
    -- (Uncommon, stored by the loop above) move to it once.
    if not KT.db.profile.bags.commonRarityTintMigrated then
        if tonumber(KT.db.profile.bags.qualityBorderMinQuality) == 2 then
            KT.db.profile.bags.qualityBorderMinQuality = 1
        end
        KT.db.profile.bags.commonRarityTintMigrated = true
    end

    self.db = KT.db.profile.bags
end

--- Initialise module state and publish the public bags API.
-- @return nil
function Mod:OnInitialize()
    self:EnsureDB()

    self.unlockRegistered = false
    self.itemButtons = {}
    self.selectedItemLink = nil
    self.selectedItemName = nil
    self.selectedCategorySource = nil
    self.selectedSpecialView = nil
    self.selectedBagID = nil
    self.searchText = ""
    self:RefreshWatchedItemsReference()

    local publicAddon = KT_GetPublicAddon()
    publicAddon.WatchItem = function(first, second)
        local itemLink = KT_NormalizePublicSingleArg(first, second)
        return self:AddWatchedItem(itemLink)
    end
    publicAddon.UnwatchItem = function(first, second)
        local itemLink = KT_NormalizePublicSingleArg(first, second)
        return self:RemoveWatchedItem(itemLink)
    end

    _G.KT_ToggleBagsWindow = function()
        local module = KT:GetModule("Bags", true)
        if module then
            module:ToggleWindow()
        end
    end
end

--- Enable the module, create the native backpack window and register integrations.
-- @return nil
function Mod:OnEnable()
    self:EnsureDB()
    if self.db.enable == false then
        return
    end

    if KT.db and KT.db.RegisterCallback then
        KT.db.RegisterCallback(self, "OnProfileChanged", "OnProfileUpdate")
        KT.db.RegisterCallback(self, "OnProfileCopied", "OnProfileUpdate")
        KT.db.RegisterCallback(self, "OnProfileReset", "OnProfileUpdate")
    end

    self:CreateNativeWindow()
    self:EnsureThemeHook()
    KT_InstallNativeBagOverride(self)
    if _G.KT_HideDefaultBags then
        _G.KT_HideDefaultBags()
    end
    -- The bags window should not appear as a movable element inside Blizzard/KT Edit Mode.
    -- It remains movable via KT UnlockMode instead.
    self:RegisterWithUnlockMode()
    self:RegisterBagEvents()
    self:RefreshBagSlots()

    KT:RegisterChatCommand("ktbags", function()
        self:ToggleWindow()
    end)
end

function Mod:IsPositionLocked()
    return self.db and self.db.lockPosition == true
end

function Mod:ApplyWindowLockState(window)
    window = window or _G.KT_BagsWindow
    if not window or not window.KT_Header then
        return
    end

    local locked = self:IsPositionLocked()
    if locked and window.StopMovingOrSizing then
        window:StopMovingOrSizing()
    end
    if window.KT_Tip then
        window.KT_Tip:SetText(locked and LText("Locked", "Locked") or "")
    end
end

--- Refresh module database pointers after a profile operation.
-- @return nil
function Mod:OnProfileUpdate()
    self:EnsureDB()
    self:RefreshWatchedItemsReference()
    KT_InstallNativeBagOverride(self)
    if _G.KT_HideDefaultBags then
        _G.KT_HideDefaultBags()
    end

    if _G.KT_BagsWindow then
        self:ApplyWindowScale(_G.KT_BagsWindow)
        _G.KT_BagsWindow:SetSize(self:GetWindowWidth(), (select(3, self:GetWindowFit())))
        self:ApplyWindowLockState(_G.KT_BagsWindow)
        if self.db.window.visible then
            _G.KT_BagsWindow:Show()
        else
            _G.KT_BagsWindow:Hide()
        end
    end

    self:ApplyPanelColor()
    self:RefreshBagSlots()
end

function Mod:RefreshTheme()
    if not _G.KT_BagsWindow then
        return
    end

    self:ApplyPanelColor()
    self:RefreshBagSlots()
end

function Mod:EnsureThemeHook()
    if self.themeHooked or not (KT and KT.RefreshStylePalette and hooksecurefunc) then
        return
    end

    hooksecurefunc(KT, "RefreshStylePalette", function()
        if Mod and Mod.RefreshTheme then
            Mod:RefreshTheme()
        end
    end)
    self.themeHooked = true
end

local KT_Bags_UpdateItemCooldown

local function KT_Bags_ApplyLockState(button, bagID, slotID)
    local icon = button and (button.icon or button.Icon or button.iconTexture)
    if not (icon and icon.SetDesaturated) then
        return
    end
    local locked = false
    if bagID and slotID and C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bagID, slotID)
        locked = ok and type(info) == "table" and info.isLocked == true
    end
    icon:SetDesaturated(locked or button.KT_IsGreyedJunk == true)
end

--- Register the live bag events the native inventory listens to.
-- @return nil
function Mod:RegisterBagEvents()
    self:RegisterEvent("BAG_UPDATE_DELAYED", "HandleBagContentsChanged")
    self:RegisterEvent("BAG_UPDATE_COOLDOWN", "RefreshItemCooldowns")
    -- The quest border follows the quest log, as in Blizzard's bags: an item
    -- stops (or starts) being needed by a quest without any bag change.
    self:RegisterEvent("QUEST_ACCEPTED", "HandleBagContentsChanged")
    self:RegisterEvent("UNIT_QUEST_LOG_CHANGED", "HandleBagQuestLogChanged")
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "HandleBagCombatEnd")
    self:RegisterEvent("ITEM_LOCK_CHANGED", "HandleBagLockChanged")
    self:RegisterEvent("PLAYER_ENTERING_WORLD", "HandleBagEnteringWorld")
    self:RegisterEvent("DISPLAY_SIZE_CHANGED", "HandleBagScreenChanged")
    self:RegisterEvent("PLAYER_MONEY", "RefreshGoldDisplay")
    self:RegisterEvent("MAIL_INBOX_UPDATE", "SaveMailGold")
    self:RegisterEvent("MAIL_SEND_SUCCESS", "HandleMailSent")
    self:RegisterEvent("MAIL_FAILED", "HandleMailFailed")
    if hooksecurefunc and type(_G.SendMail) == "function" and not self.sendMailHooked then
        self.sendMailHooked = true
        hooksecurefunc("SendMail", function(recipient)
            self:HandleSendMail(recipient)
        end)
    end
    self:RegisterEvent("CURRENCY_DISPLAY_UPDATE", "RefreshCurrencyDisplay")
end

function Mod:HandleBagEnteringWorld()
    self:SaveCharacterGold()
    self:HandleBagContentsChanged()
end

--- Another resolution can leave less room without changing the pixel size
-- (a panoramic screen to a normal one), which the scale listener does not see.
function Mod:HandleBagScreenChanged()
    C_Timer.After(0, function() self:HandleBagContentsChanged() end)
end

function Mod:HandleBagContentsChanged()
    local window = _G.KT_BagsWindow
    if not (window and window:IsShown()) then
        self.bagRefreshPending = true
        return
    end

    self.bagRefreshPending = nil
    local profiler = _G.KT and _G.KT.CombatProfiler
    local startedAt = profiler and profiler:Begin("bags.refresh.full")
    self:RefreshBagSlots()
    if startedAt then profiler:End("bags.refresh.full", startedAt) end
end

function Mod:HandleBagQuestLogChanged(_, unit)
    if unit == "player" then
        self:HandleBagContentsChanged()
    end
end

function Mod:HandleBagCombatEnd()
    if self.bagRefreshPending then
        self:HandleBagContentsChanged()
    end
end

function Mod:RefreshItemCooldowns()
    local window = _G.KT_BagsWindow
    if not (window and window:IsShown() and KT_Bags_UpdateItemCooldown) then
        return
    end

    local profiler = _G.KT and _G.KT.CombatProfiler
    local startedAt = profiler and profiler:Begin("bags.cooldowns.incremental")
    for _, button in ipairs(self.itemButtons or {}) do
        local holder = button and (button.KT_Holder or button)
        if button and button.KT_HasItem and holder and holder:IsShown() and button:IsShown() then
            KT_Bags_UpdateItemCooldown(button, button.KT_BagID, button.KT_SlotID)
        end
    end
    if startedAt then profiler:End("bags.cooldowns.incremental", startedAt) end
end

function Mod:HandleBagLockChanged()
    local window = _G.KT_BagsWindow
    if not (window and window:IsShown()) then
        return
    end
    self:RefreshItemLocks()
end

--- Grey out the items that are locked (on the cursor, being sold or looted), as Blizzard's bags do.
-- @return nil
function Mod:RefreshItemLocks()
    for _, button in ipairs(self.itemButtons or {}) do
        if button and button.KT_HasItem and button:IsShown() then
            KT_Bags_ApplyLockState(button, button.KT_BagID, button.KT_SlotID)
        end
    end
end

--- Keep the global compatibility alias pointing at the module-owned watched table.
-- @return nil
function Mod:RefreshWatchedItemsReference()
    self.watchedItems = self.db.watchedItems
    _G.KT_WatchedItems = self.watchedItems
end

--- Create the native KullThranUI backpack window.
-- @return Frame Native bags window.
function Mod:GetColumns()
    local columns = math.floor((tonumber(self.db and self.db.columns) or KT_BAGS_COLUMNS) + 0.5)
    return math.max(KT_BAGS_COLUMNS_MIN, math.min(KT_BAGS_COLUMNS_MAX, columns))
end

function Mod:GetSidebarMetrics()
    if self.db and self.db.smallCategories then
        return KT_BAGS_SIDEBAR_SMALL
    end
    return KT_BAGS_SIDEBAR_LARGE
end

--- Text size multiplier of the bag window (accessibility option).
-- @return number
function Mod:GetTextScale()
    local scale = tonumber(self.db and self.db.textScale) or 1
    return math.max(KT_BAGS_TEXT_SCALE_MIN, math.min(KT_BAGS_TEXT_SCALE_MAX, scale))
end

--- A font size of the bag window at the chosen text size.
-- @param size number Size at 100%.
-- @return number
function Mod:ScaledFont(size)
    return math.floor((size * self:GetTextScale()) + 0.5)
end

--- Scale of the whole bag window; Unlock Mode's scale row writes the same value.
-- @return number
function Mod:GetWindowScale()
    local scale = tonumber(self.db and self.db.windowScale) or 1
    return math.max(KT_BAGS_WINDOW_SCALE_MIN, math.min(KT_BAGS_WINDOW_SCALE_MAX, scale))
end

--- What the bag window takes on this screen. The saved scale, columns and
-- height never change: only what is drawn is made smaller, and only while the
-- window would be larger than the screen. First the scale, down to the lowest
-- one the slider offers; then fewer columns.
-- @return number scale, number columns, number height, boolean limited
function Mod:GetWindowFit()
    local scale, columns = self:GetWindowScale(), self:GetColumns()
    local height = math.max(300, self.db and self.db.window and tonumber(self.db.window.height) or KT_BAGS_WINDOW_HEIGHT)
    local roomW = UIParent and UIParent.GetWidth and UIParent:GetWidth()
    local roomH = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    if type(roomW) ~= "number" or type(roomH) ~= "number" or roomW <= 0 or roomH <= 0 then
        return scale, columns, height, false
    end
    local px = Mod.GetPixel(UIParent) or 1
    roomW, roomH = roomW - 8 * px, roomH - 8 * px
    local chrome = self:GetWindowChromeWidth() + KT_GRID_PADDING * 2
    local pitch = KT_Bags_GetConfiguredItemSize(self) + KT_ITEM_SPACING
    -- Rounding a slot and its gap to whole pixels adds one pixel per column at most.
    local function WidthFit(count)
        return (roomW - count * px) / (chrome + count * pitch)
    end
    local fit = WidthFit(columns)
    -- On WoW Forever the height is a cap: the window is as tall as its content.
    if not (KT.IsForever and KT:IsForever()) then
        fit = math.min(fit, roomH / height)
    end
    local wanted, wantedColumns = scale, columns
    if fit < scale then
        scale = math.max(KT_BAGS_WINDOW_SCALE_MIN, fit)
    end
    while columns > KT_BAGS_COLUMNS_MIN and WidthFit(columns) < scale do
        columns = columns - 1
    end
    scale = math.min(scale, WidthFit(columns))
    height = math.min(height, roomH / scale)
    return scale, columns, height, scale < wanted - 0.001 or columns < wantedColumns
end

--- Give the window its size on this screen. The item buttons inside are
-- protected, so in combat it waits for the refresh that runs when combat ends.
-- @param window Frame|nil
-- @return nil
function Mod:ApplyWindowScale(window)
    window = window or _G.KT_BagsWindow
    if not (window and window.SetScale) then
        return
    end
    local scale = self:GetWindowFit()
    if math.abs((window:GetScale() or 1) - scale) <= 0.001 then
        return
    end
    if InCombatLockdown and InCombatLockdown() and self:AreItemButtonsProtected() then
        self.bagRefreshPending = true
        return
    end
    window:SetScale(scale)
    -- The saved offsets are in the window's own scale.
    self:ApplySavedWindowPosition(window)
end

--- Row sizes of the category list at the chosen text size and icon option;
-- the window and the options preview both use it.
-- @return table { metrics, showIcons, small, labelFont, countFont, rowHeight, rowStep }
function Mod:GetSidebarRowLayout()
    local metrics = self:GetSidebarMetrics()
    local showIcons = self:ShowsCategoryIcons()
    local small = metrics ~= KT_BAGS_SIDEBAR_LARGE
    local labelFont = self:ScaledFont(metrics.labelFont)
    local countFont = self:ScaledFont(metrics.countFont)
    -- Without icons a row only needs room for its text.
    local rowHeight = showIcons and math.max(metrics.rowHeight, labelFont + 10)
        or math.max(small and 20 or 26, labelFont + (small and 9 or 14))
    return {
        metrics = metrics, showIcons = showIcons, small = small,
        labelFont = labelFont, countFont = countFont,
        rowHeight = rowHeight, rowStep = rowHeight + (small and 1 or 2),
    }
end

--- Whether the window shows the category list on the left.
-- @return boolean
function Mod:ShowsCategorySidebar()
    return not (self.db and self.db.showCategorySidebar == false)
end

--- Show or hide the category list. Hiding it goes back to All Items, so no
-- category filter stays active with nothing on screen to clear it.
-- @param shown boolean
function Mod:SetCategorySidebarShown(shown)
    self.db.showCategorySidebar = shown and true or false
    if not shown then
        self.selectedSpecialView = nil
        self.selectedCategorySource = nil
    end
    if GameTooltip then GameTooltip:Hide() end
    self:RefreshBagSlots()
end

--- Whether the category list shows its icons.
-- @return boolean
function Mod:ShowsCategoryIcons()
    return not (self.db and self.db.showCategoryIcons == false)
end

--- Icon of a category list row in the chosen icon set.
-- @param key string Category source ("default_weapon", ...) or "all"/"onebag"/"watched".
-- @param ownIcon any Icon a user category set itself; it always wins.
-- @return any Texture path, file ID, { atlas } or { file, cell }.
function Mod:GetCategoryIcon(key, ownIcon)
    if ownIcon then
        return ownIcon
    end
    if not (self.db and self.db.categoryIconStyle == "game") then
        local kui = KT_Bags_GetKuiIcon(key)
        if kui then
            return kui
        end
    end
    return KT_BAGS_CATEGORY_ICONS[key] or KT_BAGS_CATEGORY_ICONS.default_other
end

--- Options of the rarity frames for KT_Bags_PaintQualityBorder.
-- @return table
function Mod:GetQualityBorderOptions()
    local db = self.db or {}
    local mode = db.qualityBorder
    if mode ~= "flat" and mode ~= "off" then
        mode = "style"
    end
    local VT = KT.VisualThemes
    return {
        mode = mode,
        minQuality = tonumber(db.qualityBorderMinQuality) or 1,
        reagents = db.reagentBorder ~= false,
        styleKey = (VT and VT.ResolveModuleStyle and VT:ResolveModuleStyle(db)) or "kui",
    }
end

--- Whether an item is junk the window greys out (Grey Out Junk option).
-- @return boolean
function Mod:IsGreyedJunk(quality, isQuestItem)
    return self.db and self.db.greyJunk == true and quality == 0 and not isQuestItem
end

function Mod:GetGridWidth(columns)
    local size, pitch = self:GetSlotSize()
    return math.max(1, ((columns - 1) * pitch) + size + (KT_GRID_PADDING * 2))
end

-- Window width = sidebar + item columns + the fixed insets around them:
-- the columns decide the width.
function Mod:GetWindowWidth()
    local _, columns = self:GetWindowFit()
    return self:GetWindowChromeWidth() + self:GetGridWidth(columns)
end

--- Window width not taken by the item columns.
-- @return number
function Mod:GetWindowChromeWidth()
    -- Window insets on both sides, sidebar gap, grid inset and scroll bar lane.
    local sidebar = self:ShowsCategorySidebar() and (self:GetSidebarMetrics().width + KT_BAGS_PANEL_GAP) or 0
    return KT_BAGS_WINDOW_INSET + sidebar + KT_BAGS_GRID_INSET + KT_BAGS_SCROLL_LANE + KT_BAGS_WINDOW_INSET
end

--- Toolbar height: the minimum, or taller when the bag slot icons need it.
-- @return number
function Mod:GetToolbarHeight()
    local iconSize = tonumber(self.db and self.db.bagIconSize) or KT_EQUIPPED_BAG_ICON_SIZE
    -- Bag slot: icon + 1 px edge each side, and 3 px above and below it.
    return math.max(KT_BAGS_TOOLBAR_HEIGHT, iconSize + 2 + 6)
end

-- Window height not taken by the grid viewport: header, toolbar, footer and
-- the gaps and insets between them.
function Mod:GetGridLayoutOverhead()
    return KT_BAGS_WINDOW_INSET + KT_BAGS_HEADER_HEIGHT + KT_BAGS_PANEL_GAP + self:GetToolbarHeight()
        + KT_BAGS_PANEL_GAP + KT_BAGS_GRID_TITLE_HEIGHT + KT_BAGS_GRID_INSET
        + KT_BAGS_PANEL_GAP + KT_BAGS_FOOTER_HEIGHT + KT_BAGS_WINDOW_INSET
end

function Mod:GetBagInventoryID(bagID)
    if not (bagID and C_Container and C_Container.ContainerIDToInventoryID) then
        return nil
    end
    local ok, invID = pcall(C_Container.ContainerIDToInventoryID, bagID)
    return ok and invID or nil
end

function Mod:PickupEquippedBag(bagID)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local invID = self:GetBagInventoryID(bagID)
    if invID and PickupBagFromSlot and GetInventoryItemTexture("player", invID) then
        PickupBagFromSlot(invID)
    end
end

--- Drop the bag on the cursor into an equipped bag slot. A bag picked up from
-- another slot swaps places with the one already there.
-- @return boolean True when an item on the cursor was handed to the slot.
function Mod:PutCursorBagInSlot(bagID)
    if GetCursorInfo() ~= "item" then
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        return true
    end
    local invID = self:GetBagInventoryID(bagID)
    if invID and PutItemInBag then
        PutItemInBag(invID)
    end
    return true
end

local function KT_Bags_GetReagentBagID()
    return (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or _G.REAGENTBAG_CONTAINER
end

-- The key ring: only in clients whose bag bar shows it (Forever).
local function KT_Bags_ShouldShowKeyRing()
    local actionBar = _G.C_ActionBar
    if _G.KEYRING_CONTAINER == nil or not (actionBar and actionBar.ShouldShowKeyring) then
        return false
    end
    local ok, show = pcall(actionBar.ShouldShowKeyring)
    return ok and show == true
end

--- The bag slots of the toolbar, in the bag bar's order: the four bags, the
-- reagent bag when the client has that slot, then the key ring where the client
-- shows one.
-- @return table List of { bagID, reagent, keyRing }.
local function KT_Bags_GetToolbarBagSlots()
    local slots = {}
    for bagID = 1, (NUM_BAG_SLOTS or 4) do
        slots[#slots + 1] = { bagID = bagID }
    end
    local reagentBag = KT_Bags_GetReagentBagID()
    if reagentBag ~= nil and (tonumber(_G.NUM_REAGENTBAG_SLOTS) or 0) > 0 then
        slots[#slots + 1] = { bagID = reagentBag, reagent = true }
    end
    if KT_Bags_ShouldShowKeyRing() then
        slots[#slots + 1] = { bagID = _G.KEYRING_CONTAINER, keyRing = true }
    end
    return slots
end

--- Put the item on the cursor in the key ring, as the bag bar's key ring does.
-- @return boolean True when an item on the cursor was handed to the key ring.
function Mod:PutCursorItemInKeyRing()
    if not (CursorHasItem and CursorHasItem()) then
        return false
    end
    if _G.PutKeyInKeyRing then
        _G.PutKeyInKeyRing()
    end
    return true
end

--- Name of the OneBag section a bag belongs to. Regular bags share "Main
-- Bags"; the reagent bag and profession or ammo bags get their own section.
-- @return string|nil Section label for a special bag, nil for a regular one.
function Mod:GetSpecialBagLabel(bagID)
    if not bagID or bagID <= (BACKPACK_START or 0) then
        return nil
    end
    if bagID == KT_Bags_GetReagentBagID() then
        return LText("BAGS_REAGENT_BAG", "Reagent Bag")
    end
    local family = 0
    if C_Container and C_Container.GetContainerNumFreeSlots then
        local _, bagFamily = C_Container.GetContainerNumFreeSlots(bagID)
        family = tonumber(bagFamily) or 0
    end
    if family == 0 then
        return nil
    end
    local name = C_Container and C_Container.GetBagName and C_Container.GetBagName(bagID)
    if (not name or name == "") and _G.GetBagName then
        name = _G.GetBagName(bagID)
    end
    return (name and name ~= "") and name or (BAGSLOT or LText("Bag", "Bag"))
end

--- Split slots into OneBag sections: Main Bags first, then each special bag.
-- @return table List of { label, slots, used, total } in bag order.
function Mod:BuildBagSections(slots)
    local sections, byBag = {}, {}
    local main = { slots = {}, used = 0, total = 0 }
    sections[1] = main
    for _, slotData in ipairs(slots) do
        local section = main
        local special = self:GetSpecialBagLabel(slotData.bagID)
        if special then
            section = byBag[slotData.bagID]
            if not section then
                section = { name = special, slots = {}, used = 0, total = 0 }
                byBag[slotData.bagID] = section
                sections[#sections + 1] = section
            end
        end
        section.slots[#section.slots + 1] = slotData
        section.total = section.total + 1
        if slotData.itemInfo or slotData.itemLink then
            section.used = section.used + 1
        end
    end
    main.name = LText("BAGS_MAIN_BAGS", "Main Bags")
    for _, section in ipairs(sections) do
        section.label = format("%s (%d / %d)", section.name, section.used, section.total)
    end
    if main.total == 0 then
        table.remove(sections, 1)
    end
    return sections
end

function Mod:CreateNativeWindow()
    local window = _G.KT_BagsWindow
    if window then
        return window
    end

    window = CreateFrame("Frame", "KT_BagsWindow", UIParent, "BackdropTemplate")
    local scale, _, height = self:GetWindowFit()
    window:SetSize(self:GetWindowWidth(), height)
    -- Before the anchor: the saved offsets are in the window's own scale.
    window:SetScale(scale)
    local defaultPos = KT:GetDefaultLayoutPosition("bags", { point = "BOTTOMRIGHT", relativePoint = "BOTTOMRIGHT", x = -24, y = 160 })
    window:SetPoint(defaultPos.point, UIParent, defaultPos.relativePoint, defaultPos.x, defaultPos.y)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    self:ApplySavedWindowPosition(window)
    -- Same layer as Blizzard's bags, above the minimap and the HUD. The windows an item opens or that act on it
    -- (loot window, stack splitter, confirmation dialogs) are one layer up, so the bags never cover them.
    window:SetFrameStrata("MEDIUM")
    window:SetFrameLevel(500)
    window:SetToplevel(true)
    window:SetAlpha(1)
    -- Slots sit on whole pixels: place them again when the UI scale changes
    -- with the bags open, and size the window for the new screen.
    if KT.Pixel and KT.Pixel.OnScaleChanged then
        KT.Pixel:OnScaleChanged(window, function(bags)
            if bags:IsShown() then Mod:RefreshBagSlots() end
        end)
    end

    KT:AddBackdrop(window, 0.05, 0.07, 0.09, 0.94)
    KT_Bags_ApplyKuiSurface(window, "window")
    KT:AddBorder(window, 0.10, 0.10, 0.10, 1)
    KT_Bags_ApplyAccentSurface(window, {
        topAlpha = 0.03,
        leftAlpha = 0.018,
        lineAlpha = 0.11,
        topCoverage = 0.22,
        leftCoverage = 0.18,
    })
    window:SetScript("OnShow", function()
        window:Raise()
        -- The damage meters sit above this layer: they step below it while the bags are open.
        if KT.RefreshDamageMeterStrata then KT.RefreshDamageMeterStrata() end
    end)
    window:HookScript("OnHide", function()
        Mod:ForgetAllNewItems()
        -- Bags > General > Clear Search on Close: the next opening shows every item.
        local settings = KT.db and KT.db.profile and KT.db.profile.bags
        local box = window.KT_SearchBox
        if box and (not settings or settings.clearSearchOnClose ~= false) and (box:GetText() or "") ~= "" then
            box:ClearFocus()
            box:SetText("")
        end
        if KT.RefreshDamageMeterStrata then KT.RefreshDamageMeterStrata() end
    end)
    local header = CreateFrame("Frame", nil, window, "BackdropTemplate")
    header:SetPoint("TOPLEFT", window, "TOPLEFT", KT_BAGS_WINDOW_INSET, -KT_BAGS_WINDOW_INSET)
    header:SetPoint("TOPRIGHT", window, "TOPRIGHT", -KT_BAGS_WINDOW_INSET, -KT_BAGS_WINDOW_INSET)
    header:SetHeight(KT_BAGS_HEADER_HEIGHT)
    header:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(header) end
    header:SetBackdropColor(0.08, 0.08, 0.09, 0.95)
    header:SetBackdropBorderColor(0.16, 0.16, 0.16, 1)
    KT_Bags_ApplyKuiSurface(header, "inset")
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if self:IsPositionLocked() then
            return
        end
        -- In some edge cases (taint/protected states, or other addons toggling flags),
        -- the frame may no longer be movable and StartMoving would throw.
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local movable = nil
        if window and window.IsMovable then
            local ok, res = pcall(window.IsMovable, window)
            if ok then
                movable = res
            end
        end
        if movable == false and window and window.SetMovable then
            pcall(window.SetMovable, window, true)
            local ok, res = pcall(window.IsMovable, window)
            if ok then movable = res end
        end
        if movable ~= false and window and window.StartMoving then
            pcall(window.StartMoving, window)
        end
    end)
    header:SetScript("OnDragStop", function()
        if window and window.StopMovingOrSizing then
            pcall(window.StopMovingOrSizing, window)
        end
        self:SaveWindowPosition(window)
        self:AlignGridToPixels(window)
    end)
    KT_Bags_ApplyAccentSurface(header, {
        topAlpha = 0.065,
        leftAlpha = 0.028,
        lineAlpha = 0.18,
        accentBorderAlpha = 0.18,
        topCoverage = 0.42,
        leftCoverage = 0.24,
    })
    window.KT_Header = header

    local headerIcon = header:CreateTexture(nil, "ARTWORK")
    headerIcon:SetSize(16, 16)
    headerIcon:SetPoint("LEFT", header, "LEFT", 4, 0)
    headerIcon:SetTexture(KT_BAGS_ICON_TEXTURE)
    headerIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
        headerIcon:SetVertexColor(ar, ag, ab, 1)
    end
    window.KT_HeaderIcon = headerIcon

    local title = header:CreateFontString(nil, "OVERLAY")
    title:SetFont(KT_DEFAULT_FONT, 13, "OUTLINE")
    title:SetPoint("LEFT", headerIcon, "RIGHT", 5, 0)
    title:SetText(LText("BAGS_TITLE", "Bags"))
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.3)
        title:SetTextColor(ar, ag, ab, 1)
    end
    window.KT_Title = title

    local closeHint = header:CreateFontString(nil, "OVERLAY")
    closeHint:SetFont(KT_DEFAULT_FONT, 10, "OUTLINE")
    -- Left of the three header buttons (3 x 18 px and their gaps).
    closeHint:SetPoint("RIGHT", header, "RIGHT", -(2 + 3 * (KT_BAGS_HEADER_BUTTON_SIZE + 3) + 4), 0)
    closeHint:SetText("")
    closeHint:SetTextColor(0.85, 0.85, 0.90, 0.85)
    window.KT_Tip = closeHint

    -- Header buttons: small glyph buttons (close, compact view, options).
    local closeButton = KT_Bags_CreateIconButton(header, KT_BAGS_HEADER_BUTTON_SIZE, "close", function()
        GameTooltip:SetText(LText("BAGS_CLOSE", _G.CLOSE or "Close"), 1, 1, 1)
    end)
    closeButton.KT_Danger = true
    closeButton:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    closeButton:SetScript("OnClick", function()
        window:Hide()
        self.db.window.visible = false
    end)
    KT_Bags_PaintIconButton(closeButton)
    window.KT_CloseButton = closeButton
    self:ApplyWindowLockState(window)

    -- Compact view (OneBag): lit while it is on; RefreshSidePanel keeps it in step.
    local modeButton = KT_Bags_CreateIconButton(header, KT_BAGS_HEADER_BUTTON_SIZE, "compact", function()
        GameTooltip:SetText(LText("BAGS_COMPACT_VIEW", "Compact view"), 1, 1, 1)
        if self.db.viewMode == "compact" then
            GameTooltip:AddLine(LText("BAGS_TIP_TO_CATEGORIES", "Click to group the items by category again."), 0.85, 0.85, 0.9, true)
        else
            GameTooltip:AddLine(LText("BAGS_TIP_TO_COMPACT", "Click to show every slot in bag order, without categories."), 0.85, 0.85, 0.9, true)
        end
    end)
    modeButton:SetPoint("RIGHT", closeButton, "LEFT", -3, 0)
    modeButton:SetScript("OnClick", function(widget)
        self.db.viewMode = self.db.viewMode == "category" and "compact" or "category"
        self:RefreshBagSlots()
        if widget.KT_Hover and widget:GetScript("OnEnter") then
            widget:GetScript("OnEnter")(widget)
        end
    end)
    KT_Bags_PaintIconButton(modeButton, self.db.viewMode == "compact")
    window.KT_ModeButton = modeButton

    local optionsButton = KT_Bags_CreateIconButton(header, KT_BAGS_HEADER_BUTTON_SIZE, "options", function()
        GameTooltip:SetText(LText("Options", "Options"), 1, 1, 1)
        GameTooltip:AddLine(LText("BAGS_TIP_OPTIONS", "Open the bags options."), 0.85, 0.85, 0.9, true)
    end)
    optionsButton:SetPoint("RIGHT", modeButton, "LEFT", -3, 0)
    optionsButton:SetScript("OnClick", function()
        self:OpenOptionsPage()
    end)
    window.KT_OptionsButton = optionsButton

    local toolbar = CreateFrame("Frame", nil, window, "BackdropTemplate")
    toolbar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -KT_BAGS_PANEL_GAP)
    toolbar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -KT_BAGS_PANEL_GAP)
    toolbar:SetHeight(self:GetToolbarHeight())
    toolbar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(toolbar) end
    toolbar:SetBackdropColor(0.05, 0.05, 0.06, 0.94)
    toolbar:SetBackdropBorderColor(0.14, 0.14, 0.14, 1)
    KT_Bags_ApplyKuiSurface(toolbar, "inset")
    KT_Bags_ApplyAccentSurface(toolbar, {
        topAlpha = 0.038,
        leftAlpha = 0.02,
        lineAlpha = 0.12,
        topCoverage = 0.32,
        leftCoverage = 0.2,
    })
    window.KT_Toolbar = toolbar

    -- Border and fill: KT_Bags_SetPixelBorder (a backdrop's 1-pixel edges lost
    -- the bottom one at some UI scales).
    local searchFrame = CreateFrame("Frame", nil, toolbar)
    searchFrame:SetPoint("LEFT", toolbar, "LEFT", 3, 0)
    searchFrame:SetPoint("RIGHT", toolbar, "RIGHT", -120, 0)
    searchFrame:SetHeight(KT_BAGS_TOOLBAR_HEIGHT - 6)
    do
        local ar, ag, ab = KT_Bags_GetAccentColor()
        KT_Bags_SetPixelBorder(searchFrame, ar, ag, ab, 0.72)
    end
    window.KT_SearchFrame = searchFrame

    local searchBox = CreateFrame("EditBox", nil, searchFrame)
    searchBox:SetPoint("TOPLEFT", searchFrame, "TOPLEFT", 1, -1)
    searchBox:SetPoint("BOTTOMRIGHT", searchFrame, "BOTTOMRIGHT", -1, 1)
    searchBox:SetAutoFocus(false)
    searchBox:SetFont(KT_DEFAULT_FONT, 12, "OUTLINE")
    -- Right inset: room for the clear button.
    searchBox:SetTextInsets(21, 22, 0, 0)
    searchBox:SetTextColor(1, 1, 1, 1)
    KT_Bags_ApplyAccentSurface(searchFrame, {
        topAlpha = 0.032,
        leftAlpha = 0.018,
        lineAlpha = 0.22,
        accentBorderAlpha = 0.72,
        topCoverage = 0.46,
        leftCoverage = 0.2,
    })
    local searchIcon = searchBox:CreateTexture(nil, "ARTWORK")
    searchIcon:SetSize(14, 14)
    searchIcon:SetPoint("LEFT", searchFrame, "LEFT", 4, 0)
    KT_Bags_SetToolbarGlyph(searchIcon, "search")
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(0.9, 0.18)
        searchIcon:SetVertexColor(ar, ag, ab, 0.9)
    end
    searchBox.KT_SearchIcon = searchIcon
    -- Placeholder with what the smart search understands, hidden while typing.
    local searchHint = searchBox:CreateFontString(nil, "OVERLAY")
    searchHint:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    searchHint:SetPoint("LEFT", searchFrame, "LEFT", 22, 0)
    searchHint:SetPoint("RIGHT", searchFrame, "RIGHT", -6, 0)
    searchHint:SetJustifyH("LEFT")
    if searchHint.SetWordWrap then searchHint:SetWordWrap(false) end
    searchHint:SetTextColor(0.55, 0.55, 0.6, 1)
    searchHint:SetText(LText("BAGS_SEARCH_HINT", "Search: name, weapon, enchant, epic, ilvl>200..."))
    searchBox.KT_SearchHint = searchHint
    -- Backspace icon at the right end, shown while there is text to clear.
    local clearButton = KT_Bags_CreateIconButton(searchBox, 18, "clear", function()
        GameTooltip:SetText(LText("BAGS_SEARCH_CLEAR", "Clear search"), 1, 1, 1)
    end)
    clearButton.KT_Flat = true
    KT_Bags_PaintIconButton(clearButton)
    clearButton:SetPoint("RIGHT", searchFrame, "RIGHT", -3, 0)
    clearButton:SetScript("OnClick", function()
        searchBox:SetText("")
    end)
    clearButton:Hide()
    searchBox.KT_ClearButton = clearButton
    local function UpdateSearchHint(editBox)
        searchHint:SetShown((editBox:GetText() or "") == "" and not editBox:HasFocus())
    end
    searchBox:SetScript("OnEditFocusGained", UpdateSearchHint)
    searchBox:SetScript("OnEditFocusLost", UpdateSearchHint)
    searchBox:SetScript("OnEnter", function(editBox)
        GameTooltip:SetOwner(editBox, "ANCHOR_BOTTOM")
        GameTooltip:SetText(LText("BAGS_SEARCH_HELP_TITLE", "Smart search"), 1, 1, 1)
        GameTooltip:AddLine(LText("BAGS_SEARCH_HELP_1", "Name, type or slot: weapon, armor, enchant, gem, potion, ring, sword..."), 0.85, 0.85, 0.9, true)
        GameTooltip:AddLine(LText("BAGS_SEARCH_HELP_2", "Quality: poor, common, uncommon, rare, epic, legendary"), 0.85, 0.85, 0.9, true)
        GameTooltip:AddLine(LText("BAGS_SEARCH_HELP_3", "Item level: ilvl>200, <100, 200-250"), 0.85, 0.85, 0.9, true)
        GameTooltip:AddLine(LText("BAGS_SEARCH_HELP_4", "Words combine: \"epic weapon\"; || means or, ! means not: \"potion || food\", \"gear !bound\""), 0.85, 0.85, 0.9, true)
        GameTooltip:Show()
    end)
    searchBox:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    searchBox:SetScript("OnEscapePressed", function(editBox)
        editBox:ClearFocus()
    end)
    searchBox:SetScript("OnTextChanged", function(editBox)
        UpdateSearchHint(editBox)
        clearButton:SetShown((editBox:GetText() or "") ~= "")
        self.searchText = lower(strtrim(editBox:GetText() or ""))
        if InCombatLockdown and InCombatLockdown() then
            self:DimItemsForSearch()
        end
        self:RefreshBagSlots()
    end)
    window.KT_SearchBox = searchBox

    -- Toolbar buttons, right to left: refresh, clean up, equipped bags, watched items.
    local refreshButton = KT_Bags_CreateIconButton(toolbar, KT_BAGS_TOOL_BUTTON_SIZE, "refresh", function()
        GameTooltip:SetText(LText("BAGS_REFRESH", "Refresh"), 1, 1, 1)
    end)
    refreshButton:SetPoint("RIGHT", toolbar, "RIGHT", -3, 0)
    refreshButton:SetScript("OnClick", function()
        self:RefreshBagSlots()
    end)
    window.KT_RefreshButton = refreshButton

    local cleanupButton = KT_Bags_CreateIconButton(toolbar, KT_BAGS_TOOL_BUTTON_SIZE, "sort", function()
        GameTooltip:SetText(LText("BAGS_REORGANIZE", "Reorganize Bags"), 1, 1, 1)
    end)
    cleanupButton:SetPoint("RIGHT", refreshButton, "LEFT", -3, 0)
    cleanupButton:SetScript("OnClick", function()
        if C_Container and C_Container.CleanUpBags then
            C_Container.CleanUpBags()
        elseif C_Container and C_Container.SortBags then
            C_Container.SortBags()
        end
    end)
    cleanupButton:Show()
    window.KT_CleanupButton = cleanupButton

    -- Shows or hides the equipped bag slots; RefreshEquippedBagIcons lights it while they show.
    local sortButton = KT_Bags_CreateIconButton(toolbar, KT_BAGS_TOOL_BUTTON_SIZE, "bags", function()
        local text = self.db.showEquippedBags and LText("BAGS_HIDE_EQUIPPED", "Hide Equipped Bags") or LText("BAGS_SHOW_EQUIPPED", "Show Equipped Bags")
        GameTooltip:SetText(text, 1, 1, 1)
    end)
    sortButton:SetPoint("RIGHT", cleanupButton, "LEFT", -3, 0)
    sortButton:SetScript("OnClick", function(widget)
        self.db.showEquippedBags = not self.db.showEquippedBags
        if not self.db.showEquippedBags then
            self.selectedBagID = nil
        end
        self:RefreshBagSlots()
        if widget.KT_Hover and widget:GetScript("OnEnter") then
            widget:GetScript("OnEnter")(widget)
        end
    end)
    KT_Bags_PaintIconButton(sortButton, self.db.showEquippedBags == true)
    window.KT_SortButton = sortButton

    -- Watched items: eye glyph and their count. A click shows only the watched
    -- items (the Pinned Items view) and a second click shows everything again.
    local function WatchedTooltip()
        local count = 0
        for _ in pairs(self.watchedItems or {}) do
            count = count + 1
        end
        GameTooltip:SetText(format(LText("BAGS_WATCHED_COUNT", "Watched items: %d"), count), 1, 1, 1)
        GameTooltip:AddLine(LText("BAGS_TIP_WATCH_HOW", "Alt-click an item to watch it or stop watching it."), 0.85, 0.85, 0.9, true)
        if self.selectedSpecialView == "watched" then
            GameTooltip:AddLine(LText("BAGS_TIP_WATCH_ALL", "Click to show every item again."), 0.85, 0.85, 0.9, true)
        else
            GameTooltip:AddLine(LText("BAGS_TIP_WATCH_SHOW", "Click to show only the watched items."), 0.85, 0.85, 0.9, true)
        end
    end
    local watchedBadge = KT_Bags_CreateIconButton(toolbar, KT_BAGS_TOOL_BUTTON_SIZE, "watch", WatchedTooltip)
    watchedBadge:SetPoint("RIGHT", sortButton, "LEFT", -3, 0)
    watchedBadge.Icon:ClearAllPoints()
    watchedBadge.Icon:SetPoint("LEFT", watchedBadge, "LEFT", 2, 0)
    watchedBadge.Text = watchedBadge.KT_IconFrame:CreateFontString(nil, "OVERLAY")
    watchedBadge.Text:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    watchedBadge.Text:SetPoint("LEFT", watchedBadge.Icon, "RIGHT", 2, 0)
    watchedBadge.Text:SetText("0")
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.26)
        watchedBadge.Text:SetTextColor(ar, ag, ab, 1)
    end
    watchedBadge:SetScript("OnClick", function(widget)
        if self.selectedSpecialView == "watched" then
            self:SetSidebarSelection("all")
        else
            self:SetSidebarSelection("watched")
        end
        if widget.KT_Hover and widget:GetScript("OnEnter") then
            widget:GetScript("OnEnter")(widget)
        end
    end)
    window.KT_WatchedHeader = watchedBadge.Text
    window.KT_WatchedBadge = watchedBadge

    local bagIconFrame = CreateFrame("Frame", nil, toolbar)
    bagIconFrame:SetPoint("RIGHT", watchedBadge, "LEFT", -3, 0)
    bagIconFrame:SetSize(1, KT_EQUIPPED_BAG_ICON_SIZE)
    bagIconFrame:Hide()
    window.KT_BagIconFrame = bagIconFrame

    window.KT_BagIcons = {}
    window.KT_BagIconHolders = {}
    for index, slotInfo in ipairs(KT_Bags_GetToolbarBagSlots()) do
        local iconSize = (self.db and self.db.bagIconSize) or KT_EQUIPPED_BAG_ICON_SIZE
        local holder = CreateFrame("Button", nil, bagIconFrame, "BackdropTemplate")
        holder:SetSize(iconSize + 2, iconSize + 2)
        holder:RegisterForClicks("LeftButtonUp")
        holder:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        if KT and KT.Pixel then KT.Pixel:Backdrop(holder) end
        holder:SetBackdropColor(0.025, 0.025, 0.032, 0.96)
        do
            local ar, ag, ab = KT_Bags_GetAccentColor()
            holder:SetBackdropBorderColor(ar, ag, ab, 0.56)
        end
        KT_Bags_ApplyAccentSurface(holder, {
            topAlpha = 0.05,
            leftAlpha = 0.022,
            lineAlpha = 0.18,
            accentBorderAlpha = 0.56,
            topCoverage = 0.50,
            leftCoverage = 0.32,
        })
        if index == 1 then
            holder:SetPoint("LEFT", bagIconFrame, "LEFT", 0, 0)
        else
            holder:SetPoint("LEFT", window.KT_BagIconHolders[index - 1], "RIGHT", KT_EQUIPPED_BAG_ICON_SPACING, 0)
        end
        local icon = holder:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
        icon:SetSize(iconSize, iconSize)
        icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        holder.KT_BagID = slotInfo.bagID
        holder.KT_ReagentBag = slotInfo.reagent
        holder.KT_KeyRing = slotInfo.keyRing
        holder:RegisterForDrag("LeftButton")
        -- Same as Blizzard's bag bar: drag an equipped bag onto another slot
        -- and the two swap; dropping a bag from the inventory equips it (the
        -- reagent bag slot takes reagent bags). The key ring takes keys and
        -- cannot be picked up.
        holder:SetScript("OnDragStart", function(button)
            if button.KT_KeyRing then
                return
            end
            self:PickupEquippedBag(button.KT_BagID)
        end)
        holder:SetScript("OnReceiveDrag", function(button)
            if button.KT_KeyRing then
                self:PutCursorItemInKeyRing()
                return
            end
            self:PutCursorBagInSlot(button.KT_BagID)
        end)
        holder:SetScript("OnClick", function(button)
            local bagID = button.KT_BagID
            if button.KT_KeyRing then
                -- The key ring stays Blizzard's own window.
                if not self:PutCursorItemInKeyRing() and _G.ToggleBag then
                    _G.ToggleBag(bagID)
                end
                return
            end
            if self:PutCursorBagInSlot(bagID) then
                return
            end
            self.selectedBagID = self.selectedBagID == bagID and nil or bagID
            self.selectedSpecialView = nil
            self.selectedCategorySource = nil
            self:RefreshBagSlots()
        end)
        holder:SetScript("OnEnter", function(button)
            local bagID = button.KT_BagID
            GameTooltip:SetOwner(button, "ANCHOR_TOP")
            if button.KT_KeyRing then
                GameTooltip:SetText(_G.KEYRING or LText("BAGS_KEY_RING", "Key Ring"), 1, 1, 1)
            else
                local invID = self:GetBagInventoryID(bagID)
                if not (invID and GameTooltip:SetInventoryItem("player", invID)) then
                    local title = button.KT_ReagentBag
                        and (_G.EQUIP_CONTAINER_REAGENT or LText("BAGS_REAGENT_BAG", "Reagent Bag"))
                        or (_G.EQUIP_CONTAINER or BAGSLOT or LText("Bag", "Bag"))
                    GameTooltip:SetText(title, 1, 1, 1)
                end
                GameTooltip:AddLine(LText("BAGS_SWAP_HINT", "Drag onto another bag to swap them"), 0.75, 0.75, 0.78, true)
            end
            local ar, ag, ab = KT_Bags_GetAccentColor()
            button:SetBackdropBorderColor(ar, ag, ab, 1)
            GameTooltip:Show()
        end)
        holder:SetScript("OnLeave", function(button)
            local ar, ag, ab = KT_Bags_GetAccentColor()
            button:SetBackdropBorderColor(ar, ag, ab, self.selectedBagID == button.KT_BagID and 1 or 0.56)
            GameTooltip:Hide()
        end)
        window.KT_BagIconHolders[index] = holder
        window.KT_BagIcons[index] = icon
    end
    window.KT_BagStyleButton = nil

    searchFrame:ClearAllPoints()
    searchFrame:SetPoint("LEFT", toolbar, "LEFT", 3, 0)
    searchFrame:SetPoint("RIGHT", watchedBadge, "LEFT", -3, 0)
    searchFrame:SetHeight(KT_BAGS_TOOLBAR_HEIGHT - 6)

    local content = CreateFrame("Frame", nil, window)
    content:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, -KT_BAGS_PANEL_GAP)
    content:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -KT_BAGS_WINDOW_INSET, KT_BAGS_WINDOW_INSET + KT_BAGS_FOOTER_HEIGHT + KT_BAGS_PANEL_GAP)
    content:SetClipsChildren(true)
    window.KT_Content = content

    local sidebar = CreateFrame("Frame", nil, content, "BackdropTemplate")
    sidebar:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    sidebar:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
    sidebar:SetWidth(KT_BAGS_SIDEBAR_WIDTH)
    sidebar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(sidebar) end
    sidebar:SetBackdropColor(0.018, 0.018, 0.022, 0.95)
    sidebar:SetBackdropBorderColor(0.12, 0.12, 0.12, 1)
    KT_Bags_ApplyKuiSurface(sidebar, "inset")
    KT_Bags_ApplyAccentSurface(sidebar, {
        topAlpha = 0.026,
        leftAlpha = 0.018,
        lineAlpha = 0.12,
        topCoverage = 0.16,
        leftCoverage = 0.45,
    })
    window.KT_Sidebar = sidebar
    window.KT_SidebarRows = {}

    local sidebarTitle = sidebar:CreateFontString(nil, "OVERLAY")
    sidebarTitle:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    sidebarTitle:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, -5)
    sidebarTitle:SetText(LText("BAGS_CATEGORIES", "Categories"))
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(0.85, 0.12)
        sidebarTitle:SetTextColor(ar, ag, ab, 0.85)
    end
    window.KT_SidebarTitle = sidebarTitle

    -- Quick switch between the large category buttons and the small
    -- ones. The choice is saved in the bags options.
    local sizeToggle = CreateFrame("Button", nil, sidebar)
    sizeToggle:SetSize(16, 16)
    sizeToggle:SetPoint("LEFT", sidebarTitle, "RIGHT", 6, 0)
    sizeToggle.Icon = sizeToggle:CreateTexture(nil, "ARTWORK")
    sizeToggle.Icon:SetAllPoints()
    sizeToggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    sizeToggle:SetScript("OnClick", function()
        self.db.smallCategories = not self.db.smallCategories
        self:RefreshBagSlots()
    end)
    sizeToggle:SetScript("OnEnter", function(widget)
        GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
        local text = self.db.smallCategories and LText("BAGS_LARGE_CATEGORIES", "Large category buttons")
            or LText("BAGS_SMALL_CATEGORIES", "Small category buttons")
        GameTooltip:SetText(text, 1, 1, 1)
        GameTooltip:Show()
    end)
    sizeToggle:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    window.KT_SidebarSizeToggle = sizeToggle

    -- Next to it: hide the whole category list (also in the bags options);
    -- the grid then shows a button to bring it back.
    local hideToggle = CreateFrame("Button", nil, sidebar)
    hideToggle:SetSize(16, 16)
    hideToggle:SetPoint("LEFT", sizeToggle, "RIGHT", 4, 0)
    hideToggle.Icon = hideToggle:CreateTexture(nil, "ARTWORK")
    hideToggle.Icon:SetSize(14, 10)
    hideToggle.Icon:SetPoint("CENTER")
    hideToggle.Icon:SetTexture(KT_BAGS_CHEVRON)
    hideToggle.Icon:SetRotation(math.pi)
    hideToggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    hideToggle:SetScript("OnClick", function()
        self:SetCategorySidebarShown(false)
    end)
    hideToggle:SetScript("OnEnter", function(widget)
        GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
        GameTooltip:SetText(LText("BAGS_HIDE_CATEGORY_LIST", "Hide category list"), 1, 1, 1)
        GameTooltip:Show()
    end)
    hideToggle:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    window.KT_SidebarHideToggle = hideToggle

    local sidebarScrollFrame = CreateFrame("ScrollFrame", nil, sidebar)
    sidebarScrollFrame:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, -KT_BAGS_SIDEBAR_LIST_TOP)
    sidebarScrollFrame:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -14, KT_BAGS_GRID_INSET)
    sidebarScrollFrame:EnableMouseWheel(true)
    window.KT_SidebarScrollFrame = sidebarScrollFrame

    local sidebarContent = CreateFrame("Frame", nil, sidebarScrollFrame)
    sidebarContent:SetPoint("TOPLEFT", sidebarScrollFrame, "TOPLEFT", 0, 0)
    sidebarContent:SetSize(KT_BAGS_SIDEBAR_WIDTH - 18, 1)
    sidebarScrollFrame:SetScrollChild(sidebarContent)
    window.KT_SidebarContent = sidebarContent

    local sidebarScrollBar = CreateFrame("Slider", nil, sidebar, "BackdropTemplate")
    sidebarScrollBar:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -4, -KT_BAGS_SIDEBAR_LIST_TOP)
    sidebarScrollBar:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -4, KT_BAGS_GRID_INSET)
    sidebarScrollBar:SetMinMaxValues(0, 0)
    sidebarScrollBar:SetValue(0)
    KT_Bags_StyleScrollBar(sidebarScrollBar)
    sidebarScrollBar:SetScript("OnValueChanged", function(_, value)
        sidebarScrollFrame:SetVerticalScroll(value or 0)
    end)
    sidebarScrollFrame:SetScript("OnMouseWheel", function(_, delta)
        local minValue, maxValue = sidebarScrollBar:GetMinMaxValues()
        -- One row per notch, at the row height in use (small buttons, hidden icons).
        local step = window.KT_SidebarRowStep or KT_BAGS_SIDEBAR_ROW_HEIGHT
        local nextValue = sidebarScrollBar:GetValue() - ((delta or 0) * step)
        sidebarScrollBar:SetValue(math.max(minValue, math.min(maxValue, nextValue)))
    end)
    sidebarScrollFrame:HookScript("OnSizeChanged", function()
        KT_Bags_UpdateScrollBar(sidebarScrollFrame, sidebarScrollBar, sidebarContent)
    end)
    sidebarScrollBar:Hide()
    window.KT_SidebarScrollBar = sidebarScrollBar

    local gridPanel = CreateFrame("Frame", nil, content, "BackdropTemplate")
    gridPanel:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", KT_BAGS_PANEL_GAP, 0)
    gridPanel:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
    gridPanel:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(gridPanel) end
    gridPanel:SetBackdropColor(0.012, 0.012, 0.016, 0.94)
    gridPanel:SetBackdropBorderColor(0.12, 0.12, 0.12, 1)
    KT_Bags_ApplyKuiSurface(gridPanel, "inset")
    KT_Bags_ApplyAmbientGradient(gridPanel, {
        fillAlpha = 0.16,
        fillEndAlpha = 0.06,
        shadeTopAlpha = 0.10,
        shadeBottomAlpha = 0.02,
        artAlpha = KT_BAGS_GRID_ART_ALPHA,
    })
    KT_Bags_ApplyAccentSurface(gridPanel, {
        topAlpha = 0.03,
        leftAlpha = 0.014,
        lineAlpha = 0.11,
        topCoverage = 0.14,
        leftCoverage = 0.12,
    })
    window.KT_GridPanel = gridPanel

    local gridHeader = gridPanel:CreateFontString(nil, "OVERLAY")
    gridHeader:SetFont(KT_DEFAULT_FONT, 12, "OUTLINE")
    gridHeader:SetPoint("TOPLEFT", gridPanel, "TOPLEFT", 6, -5)
    gridHeader:SetText(LText("BAGS_BACKPACK", "Backpack"))
    do
        local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.26)
        gridHeader:SetTextColor(ar, ag, ab, 1)
    end
    window.KT_GridHeader = gridHeader
    window.KT_GridHeaderIcon = nil

    -- While the category list is hidden: the button that brings it back,
    -- left of the grid title.
    local showToggle = CreateFrame("Button", nil, gridPanel, "BackdropTemplate")
    showToggle:SetSize(16, 16)
    showToggle:SetPoint("TOPLEFT", gridPanel, "TOPLEFT", 3, -2)
    showToggle:SetBackdrop({ bgFile = KT_BAGS_WHITE8X8, edgeFile = KT_BAGS_WHITE8X8, edgeSize = 1 })
    if KT and KT.Pixel then KT.Pixel:Backdrop(showToggle) end
    showToggle:SetBackdropColor(0.09, 0.09, 0.11, 0.92)
    showToggle:SetBackdropBorderColor(0.18, 0.18, 0.18, 1)
    showToggle.Icon = showToggle:CreateTexture(nil, "ARTWORK")
    showToggle.Icon:SetSize(12, 9)
    showToggle.Icon:SetPoint("CENTER")
    showToggle.Icon:SetTexture(KT_BAGS_CHEVRON)
    showToggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    showToggle:SetScript("OnClick", function()
        self:SetCategorySidebarShown(true)
    end)
    showToggle:SetScript("OnEnter", function(widget)
        GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
        GameTooltip:SetText(LText("BAGS_SHOW_CATEGORY_LIST", "Show category list"), 1, 1, 1)
        GameTooltip:Show()
    end)
    showToggle:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    showToggle:Hide()
    window.KT_SidebarShowToggle = showToggle

    -- Gold moved to footer; keep header clean

    local scrollFrame = CreateFrame("ScrollFrame", nil, gridPanel)
    scrollFrame:SetPoint("TOPLEFT", gridPanel, "TOPLEFT", KT_BAGS_GRID_INSET, -KT_BAGS_GRID_TITLE_HEIGHT)
    scrollFrame:SetPoint("BOTTOMRIGHT", gridPanel, "BOTTOMRIGHT", -KT_BAGS_SCROLL_LANE, KT_BAGS_GRID_INSET)
    scrollFrame:EnableMouseWheel(true)
    window.KT_GridScrollFrame = scrollFrame

    local grid = CreateFrame("Frame", nil, scrollFrame)
    grid:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 0, 0)
    grid:SetSize(1, 1)
    scrollFrame:SetScrollChild(grid)
    window.KT_Grid = grid

    local gridScrollBar = CreateFrame("Slider", nil, gridPanel, "BackdropTemplate")
    gridScrollBar:SetPoint("TOPRIGHT", gridPanel, "TOPRIGHT", -KT_BAGS_GRID_INSET, -KT_BAGS_GRID_TITLE_HEIGHT)
    gridScrollBar:SetPoint("BOTTOMRIGHT", gridPanel, "BOTTOMRIGHT", -KT_BAGS_GRID_INSET, KT_BAGS_GRID_INSET)
    gridScrollBar:SetMinMaxValues(0, 0)
    gridScrollBar:SetValue(0)
    KT_Bags_StyleScrollBar(gridScrollBar)
    gridScrollBar:SetScript("OnValueChanged", function(_, value)
        scrollFrame:SetVerticalScroll(Mod.Snap(value or 0, Mod.GetPixel(scrollFrame)))
    end)
    scrollFrame:SetScript("OnMouseWheel", function(_, delta)
        local minValue, maxValue = gridScrollBar:GetMinMaxValues()
        local nextValue = gridScrollBar:GetValue() - ((delta or 0) * 48)
        gridScrollBar:SetValue(math.max(minValue, math.min(maxValue, nextValue)))
    end)
    scrollFrame:HookScript("OnSizeChanged", function()
        KT_Bags_UpdateScrollBar(scrollFrame, gridScrollBar, grid)
    end)
    gridScrollBar:Hide()
    window.KT_GridScrollBar = gridScrollBar

    local footer = CreateFrame("Frame", nil, window, "BackdropTemplate")
    footer:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", KT_BAGS_WINDOW_INSET, KT_BAGS_WINDOW_INSET)
    footer:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -KT_BAGS_WINDOW_INSET, KT_BAGS_WINDOW_INSET)
    footer:SetHeight(KT_BAGS_FOOTER_HEIGHT)
    footer:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(footer) end
    footer:SetBackdropColor(0.06, 0.06, 0.07, 0.95)
    footer:SetBackdropBorderColor(0.14, 0.14, 0.14, 1)
    KT_Bags_ApplyKuiSurface(footer, "inset")
    KT_Bags_ApplyAccentSurface(footer, {
        topAlpha = 0.032,
        leftAlpha = 0.016,
        lineAlpha = 0.11,
        topCoverage = 0.28,
        leftCoverage = 0.18,
    })
    window.KT_Footer = footer

    local selectedIconFrame = CreateFrame("Frame", nil, footer, "BackdropTemplate")
    selectedIconFrame:SetSize(18, 18)
    selectedIconFrame:SetPoint("LEFT", footer, "LEFT", 2, 0)
    selectedIconFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(selectedIconFrame) end
    selectedIconFrame:SetBackdropColor(0.02, 0.02, 0.03, 0.95)
    selectedIconFrame:SetBackdropBorderColor(0.15, 0.15, 0.15, 1)
    KT_Bags_ApplyAccentSurface(selectedIconFrame, {
        topAlpha = 0.024,
        leftAlpha = 0.014,
        lineAlpha = 0.1,
        accentBorderAlpha = 0.12,
        topCoverage = 0.38,
        leftCoverage = 0.3,
    })
    window.KT_SelectedIconFrame = selectedIconFrame

    local selectedIcon = selectedIconFrame:CreateTexture(nil, "ARTWORK")
    selectedIcon:SetPoint("TOPLEFT", selectedIconFrame, "TOPLEFT", 1, -1)
    selectedIcon:SetPoint("BOTTOMRIGHT", selectedIconFrame, "BOTTOMRIGHT", -1, 1)
    selectedIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    window.KT_SelectedIcon = selectedIcon

    local status = footer:CreateFontString(nil, "OVERLAY")
    -- One line: slots, free slots, then the selected item up to the currencies.
    status:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    status:SetPoint("LEFT", selectedIconFrame, "RIGHT", 5, 0)
    status:SetJustifyH("LEFT")
    status:SetTextColor(0.95, 0.95, 0.98, 1)
    window.KT_Status = status

    local summary = footer:CreateFontString(nil, "OVERLAY")
    summary:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    summary:SetPoint("LEFT", status, "RIGHT", 6, 0)
    summary:SetJustifyH("LEFT")
    summary:SetTextColor(0.84, 0.84, 0.88, 1)
    window.KT_Summary = summary

    local selected = footer:CreateFontString(nil, "OVERLAY")
    selected:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    selected:SetPoint("LEFT", summary, "RIGHT", 10, 0)
    selected:SetPoint("RIGHT", footer, "RIGHT", -120, 0)
    selected:SetJustifyH("LEFT")
    if selected.SetWordWrap then
        selected:SetWordWrap(false)
    end
    selected:SetTextColor(0.92, 0.92, 0.95, 1)
    window.KT_Selected = selected

    local watchedList = footer:CreateFontString(nil, "OVERLAY")
    watchedList:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    watchedList:SetPoint("RIGHT", footer, "RIGHT", -8, 0)
    if KT and KT.Pixel then KT.Pixel:SetWidth(watchedList, 1) else watchedList:SetWidth(1) end
    watchedList:SetJustifyH("RIGHT")
    watchedList:SetTextColor(0.92, 0.92, 0.95, 1)
    window.KT_WatchedList = watchedList

    local footerGold = footer:CreateFontString(nil, "OVERLAY")
    footerGold:SetFont(KT_DEFAULT_FONT, 12, "OUTLINE")
    footerGold:SetPoint("RIGHT", footer, "RIGHT", -5, 0)
    footerGold:SetJustifyH("RIGHT")
    footerGold:SetTextColor(1, 1, 1, 1)
    window.KT_FooterGold = footerGold
    -- Mouse over the gold: the gold of every character.
    local goldHit = CreateFrame("Frame", nil, footer)
    goldHit:SetPoint("TOPLEFT", footerGold, "TOPLEFT", -2, 3)
    goldHit:SetPoint("BOTTOMRIGHT", footerGold, "BOTTOMRIGHT", 2, -3)
    goldHit:EnableMouse(true)
    goldHit:SetScript("OnEnter", function(widget)
        widget.KT_Hover = true
        self:ShowGoldTooltip(widget)
    end)
    goldHit:SetScript("OnLeave", function(widget)
        widget.KT_Hover = nil
        GameTooltip:Hide()
    end)
    goldHit:SetScript("OnHide", function(widget)
        if widget.KT_Hover then
            widget.KT_Hover = nil
            GameTooltip:Hide()
        end
    end)
    window.KT_FooterGoldHit = goldHit
    window.KT_FooterBagIcon = nil
    window.KT_FooterBagLabel = nil

    window.KT_CurrencyButtons = window.KT_CurrencyButtons or {}

    if self.db.window.visible then
        window:Show()
    else
        window:Hide()
    end

    self:ApplyPanelColor()
    self:EnsureBackgroundDropSlot()

    return window
end

--- Toggle the visibility of the native bags window.
-- @return nil
function Mod:ToggleWindow()
    local window = self:CreateNativeWindow()
    if window:IsShown() then
        window:Hide()
        self.db.window.visible = false
    else
        window:Show()
        self.db.window.visible = true
        self:RefreshBagSlots()
    end
end

--- Add an item link to the module-owned watched items set.
-- @param itemLink string Item link to mark as watched.
-- @return boolean True when the watch list changed.
function Mod:AddWatchedItem(itemLink)
    if type(itemLink) ~= "string" or itemLink == "" then
        return false
    end

    if self.watchedItems[itemLink] then
        return false
    end

    self.watchedItems[itemLink] = true
    self:RefreshBagSlots()
    return true
end

--- Remove an item link from the module-owned watched items set.
-- @param itemLink string Item link to unmark.
-- @return boolean True when the watch list changed.
function Mod:RemoveWatchedItem(itemLink)
    if not self.watchedItems[itemLink] then
        return false
    end

    self.watchedItems[itemLink] = nil
    self:RefreshBagSlots()
    return true
end

--- Check whether the provided item is currently watched by the module.
-- @param itemLink string|nil Item link to inspect.
-- @return boolean True when watched.
function Mod:IsWatchedItem(itemLink)
    return itemLink ~= nil and self.watchedItems[itemLink] == true
end

--- Apply the configured panel color across the native bags window surfaces.
-- @return nil
-- target: another bag window to paint the same way (the options preview).
function Mod:ApplyPanelColor(target)
    local window = target or _G.KT_BagsWindow
    if not window then
        return
    end
    -- Outer frame of the bag style (Forever bronze, Retail grey, Classic gold):
    -- picked per Visual Style on the Bags page, else the Visual Style's own;
    -- KUI Style keeps the window's own flat border (ThemeWindowFrame.lua).
    local VT = KT.VisualThemes
    if VT and VT.ApplyWindowFrame then
        VT:ApplyWindowFrame(window, VT.ResolveModuleStyle and VT:ResolveModuleStyle(self.db) or nil)
    end

    local color = self.db.panelColor or KT_BAGS_DEFAULT_PANEL_COLOR
    local accentR, accentG, accentB = KT_Bags_GetAccentColor()
    if window.bgKT then
        window.bgKT:SetColorTexture(color.r, color.g, color.b, color.a)
    end
    if window.KT_Header then
        window.KT_Header:SetBackdropColor(color.r * 0.58, color.g * 0.58, color.b * 0.58, math.min(1, color.a))
        KT_Bags_ApplyAccentSurface(window.KT_Header, {
            topAlpha = 0.065,
            leftAlpha = 0.028,
            lineAlpha = 0.18,
            accentBorderAlpha = 0.18,
            topCoverage = 0.42,
            leftCoverage = 0.24,
        })
    end
    if window.KT_Toolbar then
        window.KT_Toolbar:SetBackdropColor(color.r * 0.42, color.g * 0.42, color.b * 0.42, math.min(1, color.a))
        KT_Bags_ApplyAccentSurface(window.KT_Toolbar, {
            topAlpha = 0.038,
            leftAlpha = 0.02,
            lineAlpha = 0.12,
            topCoverage = 0.32,
            leftCoverage = 0.2,
        })
    end
    if window.KT_GridPanel then
        window.KT_GridPanel:SetBackdropColor(0.012, 0.012, 0.016, 0.94)
        KT_Bags_ApplyAmbientGradient(window.KT_GridPanel, {
            fillAlpha = 0.16,
            fillEndAlpha = 0.06,
            shadeTopAlpha = 0.10,
            shadeBottomAlpha = 0.02,
            artAlpha = KT_BAGS_GRID_ART_ALPHA,
        })
        KT_Bags_ApplyAccentSurface(window.KT_GridPanel, {
            topAlpha = 0.03,
            leftAlpha = 0.014,
            lineAlpha = 0.11,
            topCoverage = 0.14,
            leftCoverage = 0.12,
        })
    end
    if window.KT_Footer then
        window.KT_Footer:SetBackdropColor(color.r * 0.48, color.g * 0.48, color.b * 0.48, math.min(1, color.a))
        KT_Bags_ApplyAccentSurface(window.KT_Footer, {
            topAlpha = 0.032,
            leftAlpha = 0.016,
            lineAlpha = 0.11,
            topCoverage = 0.28,
            leftCoverage = 0.18,
        })
    end
    if window.KT_SearchFrame then
        KT_Bags_ApplyAccentSurface(window.KT_SearchFrame, {
            topAlpha = 0.032,
            leftAlpha = 0.018,
            lineAlpha = 0.22,
            accentBorderAlpha = 0.72,
            topCoverage = 0.46,
            leftCoverage = 0.2,
        })
    end
    if window.KT_SelectedIconFrame then
        KT_Bags_ApplyAccentSurface(window.KT_SelectedIconFrame, {
            topAlpha = 0.024,
            leftAlpha = 0.014,
            lineAlpha = 0.1,
            accentBorderAlpha = 0.12,
            topCoverage = 0.38,
            leftCoverage = 0.3,
        })
    end
    if window.KT_BagIconHolders then
        for _, holder in ipairs(window.KT_BagIconHolders) do
            local selected = self.selectedBagID == holder.KT_BagID
            KT_Bags_ApplyAccentSurface(holder, {
                topAlpha = 0.05,
                leftAlpha = 0.022,
                lineAlpha = selected and 0.32 or 0.18,
                accentBorderAlpha = selected and 1 or 0.56,
                topCoverage = 0.50,
                leftCoverage = 0.32,
            })
        end
    end
    KT_Bags_StyleScrollBar(window.KT_GridScrollBar)
    KT_Bags_StyleScrollBar(window.KT_SidebarScrollBar)
    if window.KT_HeaderIcon then
        local tr, tg, tb = KT_Bags_GetAccentTextColor(1, 0.22)
        window.KT_HeaderIcon:SetVertexColor(tr, tg, tb, 1)
    end
    if window.KT_SearchBox and window.KT_SearchBox.KT_SearchIcon then
        local tr, tg, tb = KT_Bags_GetAccentTextColor(0.9, 0.18)
        window.KT_SearchBox.KT_SearchIcon:SetVertexColor(tr, tg, tb, 0.9)
        KT_Bags_PaintIconButton(window.KT_SearchBox.KT_ClearButton)
    end
    if window.KT_Title then
        local tr, tg, tb = KT_Bags_GetAccentTextColor(1, 0.3)
        window.KT_Title:SetTextColor(tr, tg, tb, 1)
    end
    -- Icon buttons follow the accent (and keep their toggle state).
    for _, button in ipairs({ window.KT_CloseButton, window.KT_ModeButton, window.KT_OptionsButton,
        window.KT_RefreshButton, window.KT_CleanupButton, window.KT_SortButton, window.KT_WatchedBadge }) do
        KT_Bags_PaintIconButton(button)
    end
    if window.KT_GridHeader then
        local tr, tg, tb = KT_Bags_GetAccentTextColor(1, 0.26)
        window.KT_GridHeader:SetTextColor(tr, tg, tb, 1)
    end
    if window.KT_WatchedHeader then
        local tr, tg, tb = KT_Bags_GetAccentTextColor(1, 0.26)
        window.KT_WatchedHeader:SetTextColor(tr, tg, tb, 1)
    end
end

function Mod:OpenOptionsPage()
    if KT and KT.OpenMenu then
        KT:OpenMenu("bags")
        return
    end
    if KT and KT.ToggleConfig then
        KT:ToggleConfig()
    end
end

function Mod:BuildCategoryLayout(visibleSlots)
    local categoryData = KT_Bags_GetCategoryData()
    if not categoryData then
        return nil
    end

    local equipmentSetMap = KT_Bags_GetEquipmentSetMap()

    for _, slotData in ipairs(visibleSlots) do
        if not slotData.key then
            local classID = slotData.classID
            local subclassID = slotData.subclassID
            if classID == (Enum and Enum.ItemClass and Enum.ItemClass.Reagent) and subclassID == (Enum and Enum.ItemReagentSubclass and Enum.ItemReagentSubclass.Keystone) then
                slotData.key = "keystone:" .. tostring(slotData.itemID or 0)
            else
                slotData.key = "item:" .. tostring(slotData.itemID or 0)
            end
        end
        slotData.keyNoGUID = slotData.keyNoGUID or slotData.key
        slotData.keyLink = slotData.keyLink or slotData.key
        slotData.invType = slotData.equipLoc
        slotData.itemCount = slotData.itemCount or (slotData.itemInfo and (slotData.itemInfo.stackCount or slotData.itemInfo.quantity) or 1)
        slotData.isNewItem = slotData.isNewItem == true
        slotData.quality = slotData.quality or (slotData.itemInfo and slotData.itemInfo.quality) or 0
        slotData.isBound = slotData.isBound or (slotData.itemInfo and slotData.itemInfo.isBound) or false
        slotData.hasLoot = slotData.hasLoot or (slotData.itemInfo and slotData.itemInfo.hasLoot) or false

        if equipmentSetMap and slotData.itemID then
            local sets = equipmentSetMap[slotData.itemID]
            if sets then
                slotData.setInfo = {}
                for setName in pairs(sets) do
                    table.insert(slotData.setInfo, { name = setName })
                end
            end
        end
    end

    local composed = KT_Bags_ComposeCategories(visibleSlots, "backpack", categoryData, equipmentSetMap)

    return composed
end

--- Classify a live bag slot into a native category group.
-- @param slotData table Collected slot data from the backpack.
-- @return string Category name.
function Mod:GetSlotCategory(slotData)
    if not slotData or (not slotData.itemLink and not slotData.itemID) then
        return "Miscellaneous"
    end

    local itemType, itemSubType, equipLoc, classID, subclassID
    local queryValue = slotData.itemLink or slotData.itemID

    local _, _, _, _, _, resolvedItemType, resolvedItemSubType, _, resolvedEquipLoc, _, _, resolvedClassID, resolvedSubclassID =
        GetItemInfo(queryValue)
    itemType = resolvedItemType
    itemSubType = resolvedItemSubType
    equipLoc = resolvedEquipLoc
    classID = resolvedClassID
    subclassID = resolvedSubclassID

    if (classID == nil or equipLoc == nil) and slotData.itemID then
        local _, instantItemType, instantItemSubType, instantEquipLoc, _, instantClassID, instantSubclassID = GetItemInfoInstant(slotData.itemID)
        itemType = itemType or instantItemType
        itemSubType = itemSubType or instantItemSubType
        equipLoc = equipLoc or instantEquipLoc
        classID = classID or instantClassID
        subclassID = subclassID or instantSubclassID
    end

    -- Quest first: an equippable quest item belongs in Quest, not Equipment.
    -- With the game's quest info, only what it ties to a quest; without it, the class.
    local isQuest = slotData.isQuestItem == true
    if slotData.questMark == nil then
        isQuest = isQuest or classID == LE_ITEM_CLASS_QUESTITEM or itemType == ITEM_CLASS_QUESTITEM
    end
    if isQuest then
        return "Quest"
    elseif equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP" then
        return "Equipment"
    elseif classID == LE_ITEM_CLASS_CONSUMABLE or itemType == ITEM_CLASS_CONSUMABLE then
        return "Consumables"
    elseif classID == LE_ITEM_CLASS_WEAPON or classID == LE_ITEM_CLASS_ARMOR then
        return "Equipment"
    elseif CRAFTING_CLASS_IDS[classID] or classID == LE_ITEM_CLASS_GEM then
        return "Crafting"
    elseif itemType == ITEM_CLASS_TRADE_GOODS or itemType == ITEM_CLASS_RECIPES then
        return "Crafting"
    elseif classID == LE_ITEM_CLASS_MISCELLANEOUS and subclassID == 0 then
        return "Miscellaneous"
    elseif itemSubType == AUCTION_CATEGORY_REAGENT then
        return "Crafting"
    end

    return "Miscellaneous"
end

local function KT_Bags_IsQuestItem(slotData)
    if not slotData then
        return false
    end
    if slotData.isQuestItem == true then
        return true
    end
    if slotData.questMark ~= nil then
        return slotData.questMark ~= false
    end

    local classID = slotData.classID
    if not classID and slotData.itemID and GetItemInfoInstant then
        local _, _, _, _, _, instantClassID = GetItemInfoInstant(slotData.itemID)
        classID = instantClassID
    end

    return classID ~= nil and classID == LE_ITEM_CLASS_QUESTITEM
end

--- Check whether a live bag slot matches the active native search filter.
-- @param slotData table Collected slot data from the backpack.
-- @return boolean True when the slot should remain visible.
function Mod:SlotMatchesSearch(slotData)
    if self.searchText == nil or self.searchText == "" then
        return true
    end

    if not slotData or not slotData.itemLink then
        return false
    end

    -- Name, type, slot, quality, item level and the English/Spanish aliases.
    return KT_Bags_SmartSearch(slotData, self.searchText)
end

local KT_BAGS_SEARCH_DIM_ALPHA = 0.2

local function KT_Bags_SetItemAlpha(button, alpha)
    local holder = button.KT_Holder
    if holder and holder.SetAlpha then
        holder:SetAlpha(alpha)
    end
    -- Alpha is not a protected change, so the item button follows in combat.
    if button.SetAlpha then
        pcall(button.SetAlpha, button, alpha)
    end
end

--- Search while in combat. The item buttons are protected and cannot be moved,
-- shown or hidden until combat ends, so the items that do not match are dimmed
-- in place; the grid is filtered once combat is over.
-- @return nil
function Mod:DimItemsForSearch()
    local searching = self.searchText ~= nil and self.searchText ~= ""
    local matches = 0
    for _, button in ipairs(self.itemButtons or {}) do
        local holder = button and (button.KT_Holder or button)
        if holder and holder:IsShown() then
            local match = button.KT_HasItem and self:SlotMatchesSearch(button.KT_SlotData or {
                itemName = button.KT_ItemName,
                itemLink = button.KT_ItemLink,
            })
            if match then
                matches = matches + 1
            end
            KT_Bags_SetItemAlpha(button, (match or not searching) and 1 or KT_BAGS_SEARCH_DIM_ALPHA)
            self.searchDimmed = self.searchDimmed or searching
        end
    end
    local window = _G.KT_BagsWindow
    local header = window and window.KT_GridHeader
    if header then
        if searching then
            self.searchHeaderText = self.searchHeaderText or header:GetText()
            header:SetText(format(LText("BAGS_BACKPACK_MATCHES", "Backpack (%d matches)"), matches))
        elseif self.searchHeaderText then
            header:SetText(self.searchHeaderText)
            self.searchHeaderText = nil
        end
    end
end

--- Undo the combat search dimming before the grid is rebuilt.
-- @return nil
function Mod:ClearSearchDim()
    self.searchHeaderText = nil
    if not self.searchDimmed then
        return
    end
    self.searchDimmed = nil
    for _, button in ipairs(self.itemButtons or {}) do
        if button then
            KT_Bags_SetItemAlpha(button, 1)
        end
    end
end

local KT_BAGS_SEARCH_DIM_ALPHA = 0.2

local function KT_Bags_SetItemAlpha(button, alpha)
    local holder = button.KT_Holder
    if holder and holder.SetAlpha then
        holder:SetAlpha(alpha)
    end
    -- Alpha is not a protected change, so the item button follows in combat.
    if button.SetAlpha then
        pcall(button.SetAlpha, button, alpha)
    end
end

--- Search while in combat. The item buttons are protected and cannot be moved,
-- shown or hidden until combat ends, so the items that do not match are dimmed
-- in place; the grid is filtered once combat is over.
-- @return nil
function Mod:DimItemsForSearch()
    local searching = self.searchText ~= nil and self.searchText ~= ""
    local matches = 0
    for _, button in ipairs(self.itemButtons or {}) do
        local holder = button and (button.KT_Holder or button)
        if holder and holder:IsShown() then
            local match = button.KT_HasItem and self:SlotMatchesSearch({
                itemName = button.KT_ItemName,
                itemLink = button.KT_ItemLink,
            })
            if match then
                matches = matches + 1
            end
            KT_Bags_SetItemAlpha(button, (match or not searching) and 1 or KT_BAGS_SEARCH_DIM_ALPHA)
            self.searchDimmed = self.searchDimmed or searching
        end
    end
    local window = _G.KT_BagsWindow
    local header = window and window.KT_GridHeader
    if header then
        if searching then
            self.searchHeaderText = self.searchHeaderText or header:GetText()
            header:SetText(format(LText("BAGS_BACKPACK_MATCHES", "Backpack (%d matches)"), matches))
        elseif self.searchHeaderText then
            header:SetText(self.searchHeaderText)
            self.searchHeaderText = nil
        end
    end
end

--- Undo the combat search dimming before the grid is rebuilt.
-- @return nil
function Mod:ClearSearchDim()
    self.searchHeaderText = nil
    if not self.searchDimmed then
        return
    end
    self.searchDimmed = nil
    for _, button in ipairs(self.itemButtons or {}) do
        if button then
            KT_Bags_SetItemAlpha(button, 1)
        end
    end
end

function Mod:ShouldShowCompactEmptySlots()
    return self.db
        and self.db.viewMode == "compact"
        and (self.searchText == nil or self.searchText == "")
end

function Mod:ShouldDisplaySlot(slotData)
    if not slotData then
        return false
    end

    local hasItem = slotData.itemInfo ~= nil or slotData.itemLink ~= nil
    if hasItem then
        return self:SlotMatchesSearch(slotData)
    end

    return self:ShouldShowCompactEmptySlots()
end

-- Ordinary items an active quest needs: quest info flags them, but they are
-- neither of the quest item class nor a quest starter.
function KT_BAGS_MARKS.IsQuestObjectiveSlot(bagID, slotID, classID)
    if classID == nil or classID == LE_ITEM_CLASS_QUESTITEM then
        return false
    end
    local getter = C_Container and C_Container.GetContainerItemQuestInfo
    if not getter then
        return false
    end
    local ok, isObjective = pcall(function()
        local info = getter(bagID, slotID)
        return type(info) == "table" and info.isQuestItem == true and (info.questID or 0) == 0
    end)
    return ok and isObjective == true
end

-- Quest items and items that start a quest: the container's quest info covers both, the item class only the first.
-- The quest mark of a slot, as the game's own bags (and Baganator) draw it: only
-- what the quest info says. "starter" = starts a quest you have not taken,
-- "quest" = tied to a quest, false = neither (a quest-class item no quest needs
-- any more), nil = no quest info on this client.
function KT_BAGS_MARKS.QuestMark(bagID, slotID)
    local getter = C_Container and C_Container.GetContainerItemQuestInfo
    if not getter then
        return nil
    end
    local ok, mark = pcall(function()
        local info = getter(bagID, slotID)
        if type(info) ~= "table" then return false end
        local questID = info.questID or 0
        if questID > 0 and not info.isActive then return "starter" end
        if info.isQuestItem == true or questID > 0 then return "quest" end
        return false
    end)
    if not ok then return nil end
    return mark
end

local function KT_Bags_IsQuestSlot(bagID, slotID, classID)
    local getter = C_Container and C_Container.GetContainerItemQuestInfo
    if not getter then
        return classID ~= nil and classID == LE_ITEM_CLASS_QUESTITEM
    end
    local ok, isQuest = pcall(function()
        local info = getter(bagID, slotID)
        return type(info) == "table" and (info.isQuestItem == true or (info.questID or 0) > 0)
    end)
    return ok and isQuest == true
end

local function KT_Bags_NewItemKey(bagID, slotID)
    return tostring(bagID) .. ":" .. tostring(slotID)
end

--- Keep the bags' new items before Blizzard forgets them (see KT_InstallNativeBagOverride).
-- @return nil
function Mod:RememberNewItems()
    if not (C_NewItems and C_NewItems.IsNewItem and C_Container and C_Container.GetContainerNumSlots) then
        return
    end
    self.rememberedNewItems = self.rememberedNewItems or {}
    for bagID = BACKPACK_START, BACKPACK_END do
        for slotID = 1, C_Container.GetContainerNumSlots(bagID) or 0 do
            local ok, isNew = pcall(C_NewItems.IsNewItem, bagID, slotID)
            if ok and isNew == true then
                self.rememberedNewItems[KT_Bags_NewItemKey(bagID, slotID)] = C_Container.GetContainerItemID(bagID, slotID)
            end
        end
    end
end

--- Whether the item in a slot is new: the client says so, or it did before Blizzard's bag window forgot it.
-- @return boolean
function Mod:IsNewItemSlot(bagID, slotID, itemID)
    if not (bagID and slotID and itemID) then
        return false
    end
    if C_NewItems and C_NewItems.IsNewItem then
        local ok, isNew = pcall(C_NewItems.IsNewItem, bagID, slotID)
        if ok and isNew == true then
            return true
        end
    end
    local remembered = self.rememberedNewItems
    local key = KT_Bags_NewItemKey(bagID, slotID)
    if remembered and remembered[key] then
        if remembered[key] == itemID then
            return true
        end
        remembered[key] = nil
    end
    return false
end

--- The item has been seen: it is no longer new.
-- @return nil
function Mod:ForgetNewItem(bagID, slotID)
    if self.rememberedNewItems then
        self.rememberedNewItems[KT_Bags_NewItemKey(bagID, slotID)] = nil
    end
    if C_NewItems and C_NewItems.RemoveNewItem and bagID and slotID then
        pcall(C_NewItems.RemoveNewItem, bagID, slotID)
    end
end

--- Closing the bags ends "new", as Blizzard's bags do.
-- @return nil
function Mod:ForgetAllNewItems()
    for _, button in ipairs(self.itemButtons or {}) do
        if button and button.KT_IsNewItem then
            self:ForgetNewItem(button.KT_BagID, button.KT_SlotID)
            button.KT_IsNewItem = false
        end
    end
    self.rememberedNewItems = nil
end

--- Build a flat list of all backpack slots currently available.
-- @return table, number, number, number Slot list, used count, free count, total slots.
function Mod:CollectBagSlots()
    local slots = {}
    local used = 0
    local free = 0
    local total = 0

    for bagID = BACKPACK_START, BACKPACK_END do
        local numSlots = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bagID) or 0
        for slotID = 1, numSlots do
            total = total + 1
            local itemInfo = C_Container.GetContainerItemInfo(bagID, slotID)
            local itemLink = C_Container.GetContainerItemLink(bagID, slotID)
            local itemID = itemInfo and itemInfo.itemID or nil
            local itemCount = 0
            local isNewItem = false
            local classID, subclassID, equipLoc, itemType, itemSubType
            if itemID then
                local _, instantType, instantSubType, itemEquipLoc, _, itemClassID, itemSubclassID = GetItemInfoInstant(itemID)
                classID = itemClassID
                subclassID = itemSubclassID
                equipLoc = itemEquipLoc
                itemType = instantType
                itemSubType = instantSubType
            end
            if itemInfo then
                itemCount = itemInfo.stackCount or itemInfo.quantity or 1
                isNewItem = self:IsNewItemSlot(bagID, slotID, itemID)
            end
            if itemInfo then
                used = used + 1
            else
                free = free + 1
            end

            tinsert(slots, {
                bagID = bagID,
                slotID = slotID,
                itemInfo = itemInfo,
                itemID = itemID,
                itemLink = itemLink,
                itemName = itemLink and GetItemInfo(itemLink) or nil,
                itemCount = itemCount,
                isNewItem = isNewItem,
                tooltipGetter = KT_Bags_BuildTooltipGetter(bagID, slotID, itemLink),
                itemLocation = ItemLocation and ItemLocation:CreateFromBagAndSlot(bagID, slotID) or nil,
                classID = classID,
                subclassID = subclassID,
                equipLoc = equipLoc,
                itemType = itemType,
                itemSubType = itemSubType,
                isQuestItem = itemID ~= nil and KT_Bags_IsQuestSlot(bagID, slotID, classID),
                isQuestObjective = itemID ~= nil and KT_BAGS_MARKS.IsQuestObjectiveSlot(bagID, slotID, classID),
                questMark = itemID and KT_BAGS_MARKS.QuestMark(bagID, slotID),
                isReagent = itemID ~= nil and KT_BAGS_MARKS.IsReagentClass(classID),
                itemLevel = (itemLink and KT_Bags_IsRealEquipment(classID, equipLoc)) and KT_Bags_GetItemLevel(itemLink) or nil,
                quality = itemInfo and itemInfo.quality or nil,
            })
        end
    end

    return slots, used, free, total
end

local function KT_Bags_HideRegion(region)
    if region and region.Hide then
        region:Hide()
    end
end

local KT_BagsHiddenParent
local function KT_Bags_GetHiddenParent()
    if KT_BagsHiddenParent then
        return KT_BagsHiddenParent
    end
    KT_BagsHiddenParent = CreateFrame("Frame")
    KT_BagsHiddenParent:Hide()
    return KT_BagsHiddenParent
end

local function KT_Bags_GetItemButtonIcon(button)
    if not button then
        return nil
    end
    return button.icon or button.Icon or button.iconTexture
end

local function KT_Bags_StyleItemButton(button)
    if not button then
        return
    end

    local holder = button.KT_Holder
    if holder then
        button:ClearAllPoints()
        button:SetAllPoints(holder)
    end
end

-- ContainerFrameItemButtonTemplate ship with
-- several decorative textures (slot art, borders, "new item" glows). In our
-- native bags window we render our own holder backdrop/border, so we strip
-- those layers to avoid persistent blue slot highlights after reload/login.
local function KT_Bags_StripItemButtonArt(button)
    if not button then
        return
    end

    local hidden = KT_Bags_GetHiddenParent()
    local function hideAndDetach(region)
        if region and region.Hide then
            region:Hide()
            if region.SetParent then
                region:SetParent(hidden)
            end
        end
    end

    local name = button.GetName and button:GetName()

    if button.ClearNormalTexture then
        pcall(button.ClearNormalTexture, button)
    elseif button.SetNormalTexture then
        pcall(button.SetNormalTexture, button, nil)
    end

    if button.SetNormalAtlas then
        pcall(button.SetNormalAtlas, button, nil)
    end

    hideAndDetach(button.GetNormalTexture and button:GetNormalTexture())
    hideAndDetach(button.NormalTexture or button.normalTexture or (name and _G[name .. "NormalTexture"]))
    hideAndDetach(button.SlotBackground or button.SlotTexture or button.Background)
    hideAndDetach(button.SearchOverlay or button.searchOverlay)
    hideAndDetach(button.ItemContextOverlay)
    hideAndDetach(button.IconBorder or button.iconBorder)
    hideAndDetach(button.IconOverlay or button.iconOverlay)
    hideAndDetach(button.JunkIcon or button.junkIcon)
    hideAndDetach(button.UpgradeIcon or button.upgradeIcon)
    hideAndDetach(button.QuestBorder or button.questBorder)
    hideAndDetach(button.IconQuestTexture or button.iconQuestTexture or button.QuestIcon or button.questIcon)
    hideAndDetach(button.BattlepayItemTexture or button.battlepayItemTexture)
    hideAndDetach(button.ProfessionQualityOverlay or button.professionQualityOverlay)

    hideAndDetach(button.NewItemTexture or button.newItemTexture or (name and _G[name .. "NewItemTexture"]))
    hideAndDetach(button.NewItemGlow or button.newItemGlow)
    hideAndDetach(button.NewItemOverlay or button.newItemOverlay)

    if button.newItemAnim and button.newItemAnim.Stop then
        pcall(button.newItemAnim.Stop, button.newItemAnim)
    end
    if button.NewItemAnim and button.NewItemAnim.Stop then
        pcall(button.NewItemAnim.Stop, button.NewItemAnim)
    end

    -- Some templates re-apply textures to unnamed regions. Hide any leftover slot art textures
    -- while keeping the icon and our highlight texture intact.
    local icon = KT_Bags_GetItemButtonIcon(button)
    local keep = {
        [icon] = true,
    }
    if button.GetHighlightTexture then
        keep[button:GetHighlightTexture()] = true
    end

    for _, region in ipairs({ button:GetRegions() }) do
        if region and not keep[region] and region.GetObjectType and region:GetObjectType() == "Texture" then
            local atlas = region.GetAtlas and region:GetAtlas()
            if type(atlas) == "string" then
                local lowerAtlas = atlas:lower()
                -- Retail container templates use atlases for slot backgrounds (e.g. "bags-item-slot64"),
                -- which won't be picked up by GetTexture() string checks.
                if lowerAtlas:find("bags-item-slot", 1, true) or lowerAtlas:find("bags-glow", 1, true) then
                    hideAndDetach(region)
                end
            end
            local tex = region.GetTexture and region:GetTexture()
            if type(tex) == "string" then
                local lowerTex = tex:lower()
                if lowerTex:find("quickslot", 1, true)
                    or lowerTex:find("containerslot", 1, true)
                    or lowerTex:find("bagslot", 1, true)
                    or lowerTex:find("slot", 1, true) and lowerTex:find("interface", 1, true)
                then
                    hideAndDetach(region)
                end
            end
        end
    end
end

--- Create a native item button owned by the bags module.
-- @param index number Item button index.
-- @return Button Native item button.
function Mod:EnsureItemButton(index)
    if self.itemButtons[index] then
        return self.itemButtons[index]
    end

    local parent = _G.KT_BagsWindow and _G.KT_BagsWindow.KT_Grid
    local slotSize = self:GetSlotSize()
    -- Keep the container identity on a dedicated, otherwise untouched parent.
    -- Blizzard's protected click handler obtains the bag from self:GetParent():GetID().
    local indexFrame = CreateFrame("Frame", nil, parent)
    indexFrame:SetAllPoints(parent)
    indexFrame:SetID(0)
    indexFrame:SetFrameLevel(parent:GetFrameLevel() + 1)

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(slotSize, slotSize)
    holder:EnableMouse(false)
    KT:AddBackdrop(holder, 0.035, 0.028, 0.02, 0.9)
    KT:AddBorder(holder, 0.26, 0.19, 0.08, 0.95)

    holder.KT_NewItemBorder = CreateFrame("Frame", nil, holder)
    holder.KT_NewItemBorder:SetAllPoints(holder)
    -- Border of a newly looted item: pink.
    KT:AddBorder(holder.KT_NewItemBorder, 1.0, 0.45, 0.75, 0.95, 2)
    holder.KT_NewItemBorder:Hide()

    local button
    do
        local templates = { "ContainerFrameItemButtonTemplate" }
        for _, template in ipairs(templates) do
            local ok, created = pcall(CreateFrame, "ItemButton", nil, indexFrame, template)
            if ok and created then
                button = created
                break
            end
        end

        if not button then
            -- Last resort fallback: show something instead of erroring.
            button = CreateFrame("Button", nil, indexFrame)
        end
    end
    button:SetAllPoints(holder)
    button:SetFrameLevel(holder:GetFrameLevel() + 1)
    if button.EnableMouse then
        button:EnableMouse(true)
    end
    if button.RegisterForClicks then
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    if button.RegisterForDrag then
        button:RegisterForDrag("LeftButton")
    end

    -- Remove Blizzard's default blue slot art (normal texture / slot background),
    -- since the KT holder already provides the background + border.
    KT_Bags_StripItemButtonArt(button)
    KT_Bags_StyleItemButton(button)

    -- Some templates re-show IconBorder/IconOverlay from SetItemButtonQuality during async item info
    -- callbacks. Strip again after each quality update so the KT holder border remains the only one.
    if hooksecurefunc and button.SetItemButtonQuality and not button.KT_StripQualityHooked then
        button.KT_StripQualityHooked = true
        hooksecurefunc(button, "SetItemButtonQuality", function(widget)
            KT_Bags_StripItemButtonArt(widget)
            KT_Bags_StyleItemButton(widget)
        end)
    end

    if button.HookScript and not button.KT_StripShowHooked then
        button:HookScript("OnShow", function(widget)
            C_Timer.After(0, function()
                KT_Bags_StripItemButtonArt(widget)
                KT_Bags_StyleItemButton(widget)
            end)
        end)
        button.KT_StripShowHooked = true
    end

    if hooksecurefunc and button.UpdateTextures and not button.KT_StripUpdateTexturesHooked then
        hooksecurefunc(button, "UpdateTextures", function(widget)
            KT_Bags_StripItemButtonArt(widget)
            KT_Bags_StyleItemButton(widget)
        end)
        button.KT_StripUpdateTexturesHooked = true
    end

    if hooksecurefunc and button.SetItemDetails and not button.KT_StripSetItemDetailsHooked then
        hooksecurefunc(button, "SetItemDetails", function(widget)
            KT_Bags_StripItemButtonArt(widget)
            KT_Bags_StyleItemButton(widget)
        end)
        button.KT_StripSetItemDetailsHooked = true
    end

    -- Subtle KT highlight (no blue glow).
    if button.SetHighlightTexture and button.GetHighlightTexture then
        button:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        local hl = button:GetHighlightTexture()
        if hl and hl.SetVertexColor then
            hl:SetVertexColor(KT_BRAND_COLOR.r, KT_BRAND_COLOR.g, KT_BRAND_COLOR.b, 0.14)
        end
    end

    -- Watched marker overlay (ours).
    button.WatchMark = button:CreateFontString(nil, "OVERLAY")
    button.WatchMark:SetFont(KT_DEFAULT_FONT, 13, "OUTLINE")
    button.WatchMark:SetPoint("TOPLEFT", button, "TOPLEFT", 3, -3)
    button.WatchMark:SetTextColor(1.0, 0.82, 0.0, 1.0)

    button.KT_ItemLevelText = button:CreateFontString(nil, "OVERLAY")
    button.KT_ItemLevelText:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    button.KT_ItemLevelText:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 3, 3)
    button.KT_ItemLevelText:SetJustifyH("LEFT")
    button.KT_ItemLevelText:SetTextColor(1.0, 0.82, 0.0, 1.0)
    button.KT_ItemLevelText:Hide()

    -- Dedicated quest-item highlight. Blizzard quest overlays are
    -- removed above, so keep this border owned by KUI and above the item icon.
    button.KT_QuestItemBorder = CreateFrame("Frame", nil, button)
    button.KT_QuestItemBorder:SetAllPoints(button)
    button.KT_QuestItemBorder:SetFrameLevel(button:GetFrameLevel() + 5)
    KT:AddBorder(
        button.KT_QuestItemBorder,
        KT_QUEST_ITEM_COLOR.r,
        KT_QUEST_ITEM_COLOR.g,
        KT_QUEST_ITEM_COLOR.b,
        0.98,
        2
    )
    -- Blizzard's "!" for items that start a quest you have not taken.
    button.KT_QuestBang = button.KT_QuestItemBorder:CreateTexture(nil, "OVERLAY")
    button.KT_QuestBang:SetTexture(TEXTURE_ITEM_QUEST_BANG or "Interface\\ContainerFrame\\UI-Icon-QuestBang")
    button.KT_QuestBang:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    button.KT_QuestBang:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    button.KT_QuestBang:Hide()
    button.KT_QuestItemBorder:Hide()
    button.KT_QuestObjectiveBorder = CreateFrame("Frame", nil, button)
    button.KT_QuestObjectiveBorder:SetAllPoints(button)
    button.KT_QuestObjectiveBorder:SetFrameLevel(button:GetFrameLevel() + 5)
    KT:AddBorder(
        button.KT_QuestObjectiveBorder,
        KT_BAGS_MARKS.questObjective.r,
        KT_BAGS_MARKS.questObjective.g,
        KT_BAGS_MARKS.questObjective.b,
        0.98,
        2
    )
    button.KT_QuestObjectiveBorder:Hide()

    -- The Blizzard item-button template is not guaranteed to update its
    -- cooldown when the button is populated manually, so keep a dedicated
    -- overlay for bag item cooldowns.
    local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cooldown:SetAllPoints(button)
    cooldown:SetFrameLevel(button:GetFrameLevel() + 10)
    if cooldown.SetDrawSwipe then cooldown:SetDrawSwipe(true) end
    if cooldown.SetDrawEdge then cooldown:SetDrawEdge(true) end
    if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(false) end
    cooldown:Hide()
    button.KT_Cooldown = cooldown

    button.KT_Holder = holder
    button.KT_IndexFrame = indexFrame

    if button.HookScript then
        -- Blizzard's own OnEnter has already cleared the client's flag by now: go by what the button shows.
        button:HookScript("OnEnter", function(widget)
            if not widget.KT_IsNewItem then
                return
            end
            widget.KT_IsNewItem = false
            Mod:ForgetNewItem(widget.KT_BagID, widget.KT_SlotID)
            local holderFrame = widget.KT_Holder
            if holderFrame and holderFrame.KT_NewItemBorder then
                holderFrame.KT_NewItemBorder:Hide()
            end
        end)
        -- After Blizzard's click handler, which it never touches: selection and Alt+click pinning.
        button:HookScript("PostClick", function(widget, mouseButton)
            Mod:HandleItemButtonClick(widget, mouseButton)
        end)
    end

    self.itemButtons[index] = button
    return button
end

local function KT_Bags_GetCursorItemID()
    local cursorType, itemID = GetCursorInfo()
    if cursorType ~= "item" then
        return nil
    end
    return itemID
end

local function KT_Bags_IteratePlayerBagIDs()
    local ids = {}
    for bagID = BACKPACK_START, BACKPACK_END do
        ids[#ids + 1] = bagID
    end
    local reagentBag = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag)
        or _G.REAGENTBAG_CONTAINER
    if reagentBag ~= nil then
        ids[#ids + 1] = reagentBag
    end
    return ids
end

function Mod:FindFirstEmptySlotForItem(itemID)
    if not itemID then
        return nil, nil
    end

    local itemFamily = GetItemFamily and GetItemFamily(itemID) or 0
    local bagIDs = KT_Bags_IteratePlayerBagIDs()

    for _, bagID in ipairs(bagIDs) do
        local freeSlots, bagFamily = 0, 0
        if C_Container and C_Container.GetContainerNumFreeSlots then
            freeSlots, bagFamily = C_Container.GetContainerNumFreeSlots(bagID)
        end
        if freeSlots and freeSlots > 0 then
            local canUseBag = (bagFamily == 0)
                or (itemFamily ~= 0 and bit and bit.band and bit.band(itemFamily, bagFamily) ~= 0)
            if canUseBag then
                local numSlots = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bagID) or 0
                for slotID = 1, numSlots do
                    local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bagID, slotID) or nil
                    if not info then
                        return bagID, slotID
                    end
                end
            end
        end
    end

    return nil, nil
end

function Mod:EnsureBackgroundDropSlot()
    local window = _G.KT_BagsWindow
    if not window or window.KT_BackgroundDropButton then
        return
    end

    local parent = window.KT_GridScrollFrame or window.KT_GridPanel or window
    local indexFrame = CreateFrame("Frame", nil, parent)
    indexFrame:SetAllPoints(parent)
    indexFrame:SetFrameLevel(parent:GetFrameLevel() + 1)
    -- ContainerFrameItemButtonTemplate resolves its bag through the parent
    -- frame ID. Keep the button itself limited to the slot ID; SetBagID() on an
    -- addon-owned button taints the value later passed to UseContainerItem().
    indexFrame:SetID(BACKPACK_START or 0)

    local template = "ContainerFrameItemButtonTemplate"

    local ok, dropButton = pcall(CreateFrame, "ItemButton", nil, indexFrame, template)
    if not ok or not dropButton then
        return
    end

    dropButton:SetAllPoints(parent)
    dropButton:SetAlpha(0)
    dropButton:SetFrameLevel((window.KT_Grid and window.KT_Grid:GetFrameLevel() or parent:GetFrameLevel()) + 1)
    dropButton:SetMotionScriptsWhileDisabled(true)
    if dropButton.RegisterForClicks then
        dropButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    if dropButton.RegisterForDrag then
        dropButton:RegisterForDrag("LeftButton")
    end
    -- Make it an invisible drop target; its only job is to provide a valid
    -- container-slot button under the cursor so dropping doesn't become "Delete".
    dropButton:ClearHighlightTexture()
    dropButton:ClearNormalTexture()
    dropButton:ClearDisabledTexture()
    dropButton:ClearPushedTexture()

    local hidden = KT_Bags_GetHiddenParent()
    for _, region in ipairs({ dropButton:GetRegions() }) do
        region:Hide()
        region:SetParent(hidden)
    end
    for _, child in ipairs({ dropButton:GetChildren() }) do
        child:Hide()
        child:SetParent(hidden)
    end

    local cursorChanged = false
    local function UpdateVisibility()
        cursorChanged = true
        if window.KT_BackgroundDropSuppressed then
            dropButton:Hide()
            return
        end
        local cursorType = GetCursorInfo()
        if cursorType == "item" then
            dropButton:Show()
        else
            dropButton:Hide()
        end
    end

    dropButton:RegisterEvent("CURSOR_CHANGED")
    dropButton:SetScript("OnEvent", UpdateVisibility)

    dropButton:SetScript("OnEnter", function(selfBtn)
        if window.KT_BackgroundDropSuppressed then
            selfBtn:Hide()
            return
        end
        -- The free slot is looked up on every entry: the one found before may have been filled since.
        cursorChanged = false

        local itemID = KT_Bags_GetCursorItemID()
        if not itemID then
            selfBtn:Hide()
            return
        end

        local bagID, slotID = Mod:FindFirstEmptySlotForItem(itemID)
        if bagID and slotID then
            selfBtn:Enable()
            indexFrame:SetID(bagID)
            selfBtn:SetID(slotID)
        else
            -- No valid empty slot; keep it hidden so we don't swallow drops.
            selfBtn:Disable()
            selfBtn:Hide()
        end
    end)
    dropButton:SetScript("OnLeave", nil)

    UpdateVisibility()
    dropButton.KT_UpdateVisibility = UpdateVisibility

    window.KT_BackgroundDropIndex = indexFrame
    window.KT_BackgroundDropButton = dropButton
end

function Mod:RefreshBackgroundDropTarget()
    local window = _G.KT_BagsWindow
    if not window or not window.KT_BackgroundDropButton then
        return
    end

    window.KT_BackgroundDropSuppressed = self:ShouldShowCompactEmptySlots()
    if window.KT_BackgroundDropButton.KT_UpdateVisibility then
        window.KT_BackgroundDropButton.KT_UpdateVisibility()
    elseif window.KT_BackgroundDropSuppressed then
        window.KT_BackgroundDropButton:Hide()
    end
end

--- Show the standard item tooltip for a native bag item button.
-- @param button Button Native item button.
-- @return nil
function Mod:ShowItemTooltip(button)
    if not button or not button.KT_BagID or not button.KT_SlotID then
        return
    end

    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetBagItem(button.KT_BagID, button.KT_SlotID)
    GameTooltip:Show()
end

--- Handle clicks on a native item button using Blizzard container APIs.
-- Alt+Click toggles the watched state for the item.
-- @param button Button Native item button.
-- @param mouseButton string Clicked mouse button.
-- @return nil
function Mod:HandleItemButtonClick(button, mouseButton)
    if not button or not button.KT_BagID or not button.KT_SlotID then
        KT_BagsDebugPrint("HandleClick", "missing bag/slot")
        return
    end

    if button.KT_HasItem == false then
        KT_BagsDebugPrint("HandleClick", "no item", "bag=" .. tostring(button.KT_BagID), "slot=" .. tostring(button.KT_SlotID))
        return
    end

    local itemLink = button.KT_ItemLink
    if itemLink then
        self.selectedItemLink = itemLink
        self.selectedItemName = button.KT_ItemName or GetItemInfo(itemLink) or itemLink
    else
        self.selectedItemLink = nil
        self.selectedItemName = nil
    end
    -- The footer shows the selected item.
    local counts = self.sidePanelCounts
    if counts then
        self:RefreshSidePanel(counts[1], counts[2], counts[3])
    end

    if itemLink and IsAltKeyDown() and mouseButton == "LeftButton" then
        -- Blizzard's handler has run first: an item it picked up from this slot goes back.
        local cursorItem = C_Cursor and C_Cursor.GetCursorItem and C_Cursor.GetCursorItem()
        if cursorItem and cursorItem.GetBagAndSlot then
            local cursorBag, cursorSlot = cursorItem:GetBagAndSlot()
            if cursorBag == button.KT_BagID and cursorSlot == button.KT_SlotID and ClearCursor then
                ClearCursor()
            end
        end
        if self:IsWatchedItem(itemLink) then
            self:RemoveWatchedItem(itemLink)
        else
            self:AddWatchedItem(itemLink)
        end
        KT_BagsDebugPrint("HandleClick", "alt watch toggle", itemLink)
        return
    end

    if mouseButton == "RightButton" then
        return
    end

    return
end

KT_Bags_UpdateItemCooldown = function(button, bagID, slotID)
    if not button or not button.KT_Cooldown then
        return
    end

    local startTime, duration, enable
    if C_Container and C_Container.GetContainerItemCooldown and bagID and slotID then
        local ok, start, length, enabled = pcall(C_Container.GetContainerItemCooldown, bagID, slotID)
        if ok then
            startTime, duration, enable = start, length, enabled
        end
    elseif GetContainerItemCooldown and bagID and slotID then
        local ok, start, length, enabled = pcall(GetContainerItemCooldown, bagID, slotID)
        if ok then
            startTime, duration, enable = start, length, enabled
        end
    end

    local active = type(startTime) == "number" and type(duration) == "number"
        and startTime > 0 and duration > 0 and enable ~= 0
    if active then
        if button.KT_CooldownStart ~= startTime or button.KT_CooldownDuration ~= duration then
            button.KT_CooldownStart = startTime
            button.KT_CooldownDuration = duration
            button.KT_Cooldown:SetCooldown(startTime, duration)
        end
        if not button.KT_Cooldown:IsShown() then
            button.KT_Cooldown:Show()
        end
    else
        button.KT_CooldownStart = nil
        button.KT_CooldownDuration = nil
        if button.KT_Cooldown:IsShown() then
            button.KT_Cooldown:Hide()
        end
    end
end
function Mod:ApplyItemButtonMetrics(button)
    if not button then
        return
    end

    local itemSize = KT_Bags_GetConfiguredItemSize(self)
    local inset = math.max(2, math.floor(itemSize * 0.08))
    local textScale = self:GetTextScale()
    local watchFontSize = math.floor(math.max(11, math.floor(itemSize * 0.34)) * textScale + 0.5)
    local ilvlFontSize = math.floor(math.max(11, math.floor(itemSize * 0.30)) * textScale + 0.5)
    local countFontSize = math.floor(math.max(12, math.floor(itemSize * 0.32)) * textScale + 0.5)

    if button.KT_Holder then
        local slotSize = self:GetSlotSize()
        button.KT_Holder:SetSize(slotSize, slotSize)
    end

    -- The icon sits inside the rarity frame: the frame's ring (about 9% of the
    -- slot) or the flat edge surrounds it instead of covering it.
    local icon = KT_Bags_GetItemButtonIcon(button)
    if icon then
        local mode = self.db and self.db.qualityBorder
        local iconInset = 0
        if mode == "flat" then
            iconInset = KT_BAGS_FLAT_EDGE
        elseif mode ~= "off" then
            iconInset = math.max(2, math.floor(itemSize * 0.09 + 0.5))
        end
        if button.KT_IconInset ~= iconInset then
            button.KT_IconInset = iconInset
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", button, "TOPLEFT", iconInset, -iconInset)
            icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -iconInset, iconInset)
        end
    end
    if button.WatchMark then
        button.WatchMark:SetFont(KT_DEFAULT_FONT, watchFontSize, "OUTLINE")
        button.WatchMark:ClearAllPoints()
        button.WatchMark:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
    end

    if button.KT_ItemLevelText then
        button.KT_ItemLevelText:SetFont(KT_DEFAULT_FONT, ilvlFontSize, "OUTLINE")
        button.KT_ItemLevelText:ClearAllPoints()
        button.KT_ItemLevelText:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", inset, inset)
    end
    if button.Count then
        button.Count:SetFont(KT_DEFAULT_FONT, countFontSize, "OUTLINE")
        button.Count:ClearAllPoints()
        button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
        button.Count:SetJustifyH("RIGHT")
    end
end

--- Update the visuals of a native item button from live container data.
-- @param button Button Native item button.
-- @param slotData table Slot data collected from the backpack.
-- @return nil
function Mod:UpdateItemButton(button, slotData)
    self:ApplyItemButtonMetrics(button)

    local bagID = slotData.bagID
    local slotID = slotData.slotID
    local itemInfo = slotData.itemInfo
    local itemLink = slotData.itemLink
    local isNewItem = slotData.isNewItem == true or self:IsNewItemSlot(bagID, slotID, slotData.itemID)
    local isQuestItem = KT_Bags_IsQuestItem(slotData)
    slotData.isNewItem = isNewItem
    slotData.isQuestItem = isQuestItem

    -- Ensure no stale highlight state persists across refreshes.
    if button.UnlockHighlight then
        button:UnlockHighlight()
    end

    -- Keep Blizzard's protected inputs isolated from KUI's decorated holder:
    -- the dedicated parent frame ID is the bag and the button ID is the slot.
    -- Do not call SetBagID() or store Blizzard's hasItem/itemLink fields here.
    button.KT_BagID = bagID
    button.KT_SlotID = slotID
    button.KT_ItemLink = itemLink
    button.KT_ItemName = slotData.itemName
    button.KT_ItemID = slotData.itemID
    -- The combat search (DimItemsForSearch) reads the item's type, slot and quality from it.
    button.KT_SlotData = slotData
    button.KT_HasItem = (itemInfo ~= nil) or (itemLink ~= nil)
    button.KT_IsQuestItem = isQuestItem
    button.KT_IsNewItem = isNewItem and button.KT_HasItem
    if button.KT_IndexFrame then
        button.KT_IndexFrame:SetID(bagID or 0)
    end
    if button.SetID then
        button:SetID(slotID or 0)
    end

    KT_BagsDebugPrint(
        "Update",
        "bag=" .. tostring(bagID),
        "slot=" .. tostring(slotID),
        "hasItem=" .. tostring(button.KT_HasItem),
        "template=ContainerFrameItemButtonTemplate"
    )

    if button.SetItemDetails then
        button:SetItemDetails({
            itemLink = itemLink,
            iconTexture = itemInfo and itemInfo.iconFileID or nil,
            itemCount = itemInfo and (slotData.itemCount or (itemInfo and (itemInfo.stackCount or itemInfo.quantity) or 1)) or 0,
            quality = itemInfo and itemInfo.quality or nil,
            itemID = slotData.itemID,
            isNewItem = isNewItem,
            isBound = itemInfo and itemInfo.isBound or false,
            hasLoot = itemInfo and itemInfo.hasLoot or false,
            -- Match the live-container itemLocation shape.
            itemLocation = (bagID and slotID) and { bagID = bagID, slotIndex = slotID } or nil,
        })
    elseif itemInfo then
        if button.SetItemButtonTexture then
            button:SetItemButtonTexture(itemInfo.iconFileID)
        elseif SetItemButtonTexture and button.icon then
            SetItemButtonTexture(button, itemInfo.iconFileID)
        end
        if SetItemButtonCount and button.Count then
            SetItemButtonCount(button, slotData.itemCount or KT_GetStackCount(itemInfo))
        end
    else
        if button.SetItemButtonTexture then
            button:SetItemButtonTexture(nil)
        elseif SetItemButtonTexture and button.icon then
            SetItemButtonTexture(button, nil)
        end
        if SetItemButtonCount and button.Count then
            SetItemButtonCount(button, 0)
        end
    end

    local quality = button.KT_HasItem and (slotData.quality or (itemInfo and itemInfo.quality)) or nil
    button.KT_IsGreyedJunk = button.KT_HasItem and self:IsGreyedJunk(quality, isQuestItem) or false
    local icon = KT_Bags_GetItemButtonIcon(button)
    if icon then
        if itemInfo and itemInfo.iconFileID then
            icon:Show()
            if icon.SetDesaturated then
                icon:SetDesaturated(itemInfo.isLocked == true or button.KT_IsGreyedJunk)
            end
            if icon.SetVertexColor then
                icon:SetVertexColor(1, 1, 1, 1)
            end
        else
            icon:SetTexture(nil)
            icon:Hide()
        end
    end

    if button.WatchMark then
        if self:IsWatchedItem(itemLink) then
            button.WatchMark:SetText(KT_WATCH_ICON)
        else
            button.WatchMark:SetText("")
        end
    end

    KT_Bags_UpdateItemCooldown(button, bagID, slotID)

    if button.KT_ItemLevelText then
        local showItemLevel = self.db and self.db.showItemLevel ~= false
        local itemLevel = slotData.itemLevel
        local stackOrChargeText = button.Count and button.Count.GetText and button.Count:GetText() or nil
        local hasVisibleCount = button.Count and button.Count.IsShown and button.Count:IsShown() and stackOrChargeText and stackOrChargeText ~= "" and stackOrChargeText ~= "1"
        if showItemLevel and itemLevel and not hasVisibleCount then
            local red, green, blue = 1.0, 0.82, 0.0
            if self.db and self.db.itemLevelColorByRarity then
                red, green, blue = KT_Bags_GetQualityColor(slotData.quality)
            end
            button.KT_ItemLevelText:SetText(itemLevel)
            button.KT_ItemLevelText:SetTextColor(red, green, blue, 1)
            button.KT_ItemLevelText:Show()
        else
            button.KT_ItemLevelText:SetText("")
            button.KT_ItemLevelText:Hide()

        end
    end

    if button.KT_QuestItemBorder then
        -- The game's quest info decides, like its own bags: a quest-class item
        -- no quest needs any more gets no mark. Without quest info, the class.
        local mark = slotData.questMark
        local marked = isQuestItem
        if mark ~= nil then marked = mark ~= false end
        local showQuest = marked and button.KT_HasItem and self.db.showQuestBorder ~= false
        local objective = showQuest and slotData.isQuestObjective == true
        if button.KT_QuestBang then button.KT_QuestBang:SetShown(showQuest and mark == "starter") end
        button.KT_QuestItemBorder:SetShown(showQuest and not objective)
        if button.KT_QuestObjectiveBorder then button.KT_QuestObjectiveBorder:SetShown(objective) end
    end

    if button.KT_Holder and button.KT_Holder.KT_NewItemBorder then
        button.KT_Holder.KT_NewItemBorder:SetShown(isNewItem and self.db.showNewItemGlow ~= false)
    end

    -- Rarity frame on the holder, under the button: the icon is inset inside it
    -- (ApplyItemButtonMetrics), so the count and item level stay on top.
    if button.KT_Holder then
        local opts = self:GetQualityBorderOptions()
        opts.level = button.KT_Holder:GetFrameLevel() or 0
        opts.reagent = slotData.isReagent == true
        KT_Bags_PaintQualityBorder(button.KT_Holder, quality, opts)
    end

    -- Some templates re-apply Blizzard's default blue slot art during updates.
    -- Strip it every refresh so the KT holder skin stays consistent.
    KT_Bags_StripItemButtonArt(button)
    KT_Bags_StyleItemButton(button)
end

function Mod:RefreshEquippedBagIcons()
    local window = _G.KT_BagsWindow
    if not window or not window.KT_BagIcons or not window.KT_BagIconFrame then
        return
    end
    if not C_Container or not C_Container.ContainerIDToInventoryID then
        return
    end

    local showIcons = self.db and self.db.showEquippedBags
    local style = self.db and self.db.bagIconStyle or "modern"
    local iconSize = (self.db and self.db.bagIconSize) or KT_EQUIPPED_BAG_ICON_SIZE
    if window.KT_BagIconFrame and window.KT_BagIconFrame.KT_Bg then
        if style == "dark" then
            window.KT_BagIconFrame.KT_Bg:SetColorTexture(0, 0, 0, 0.6)
            window.KT_BagIconFrame.KT_Bg:Show()
        else
            window.KT_BagIconFrame.KT_Bg:SetColorTexture(0, 0, 0, 0.25)
            window.KT_BagIconFrame.KT_Bg:Show()
        end
    end

    local holderSize = iconSize + 2
    if window.KT_Toolbar then
        window.KT_Toolbar:SetHeight(self:GetToolbarHeight())
    end
    for index, icon in ipairs(window.KT_BagIcons) do
        local holder = window.KT_BagIconHolders and window.KT_BagIconHolders[index]
        if holder then
            local selected = self.selectedBagID ~= nil and self.selectedBagID == holder.KT_BagID
            local ar, ag, ab = KT_Bags_GetAccentColor()
            holder:SetSize(holderSize, holderSize)
            holder:ClearAllPoints()
            if index == 1 then
                holder:SetPoint("LEFT", window.KT_BagIconFrame, "LEFT", 0, 0)
            else
                holder:SetPoint("LEFT", window.KT_BagIconHolders[index - 1], "RIGHT", KT_EQUIPPED_BAG_ICON_SPACING, 0)
            end
            if selected then
                holder:SetBackdropColor(ar * 0.22, ag * 0.22, ab * 0.22, 0.98)
            else
                holder:SetBackdropColor(0.018, 0.018, 0.024, 0.98)
            end
            holder:SetBackdropBorderColor(ar, ag, ab, selected and 1 or 0.56)
            KT_Bags_ApplyAccentSurface(holder, {
                topAlpha = 0.05,
                leftAlpha = 0.022,
                lineAlpha = selected and 0.32 or 0.18,
                accentBorderAlpha = selected and 1 or 0.56,
                topCoverage = 0.50,
                leftCoverage = 0.32,
            })
        end
        icon:SetSize(iconSize, iconSize)
        icon:ClearAllPoints()
        if index == 1 then
            icon:SetPoint("TOPLEFT", holder or window.KT_BagIconFrame, "TOPLEFT", holder and 1 or 0, holder and -1 or 0)
        else
            icon:SetPoint("TOPLEFT", holder or window.KT_BagIcons[index - 1], holder and "TOPLEFT" or "RIGHT", holder and 1 or KT_EQUIPPED_BAG_ICON_SPACING, holder and -1 or 0)
        end
        if holder then
            icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
        end

        local bagID = holder and holder.KT_BagID or index
        local invID = not (holder and holder.KT_KeyRing) and self:GetBagInventoryID(bagID) or nil
        local texture = invID and GetInventoryItemTexture("player", invID) or nil
        if holder and holder.KT_KeyRing then
            icon:SetTexture("Interface\\Icons\\INV_Misc_Key_04")
            icon:SetDesaturated(false)
            icon:SetVertexColor(1, 1, 1, 1)
        elseif texture then
            icon:SetTexture(texture)
            icon:SetDesaturated(false)
            icon:SetVertexColor(1, 1, 1, 1)
        else
            icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
            icon:SetDesaturated(true)
            icon:SetVertexColor(0.72, 0.72, 0.78, 1)
        end
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end

    if window.KT_BagIconFrame then
        local bagSlots = #window.KT_BagIcons
        local width = (bagSlots * holderSize) + ((bagSlots - 1) * KT_EQUIPPED_BAG_ICON_SPACING)
        window.KT_BagIconFrame:SetSize(width, holderSize)
        window.KT_BagIconFrame:SetShown(showIcons and bagSlots > 0)
    end

    -- The toggle shows its state: lit with an accent edge while the bag slots are shown.
    KT_Bags_PaintIconButton(window.KT_SortButton, showIcons == true)

    local searchFrame = window.KT_SearchFrame
    if searchFrame and window.KT_WatchedBadge then
        -- Both sides on the toolbar's vertical centre, like the Watch badge.
        searchFrame:ClearAllPoints()
        searchFrame:SetPoint("LEFT", window.KT_Toolbar, "LEFT", 3, 0)
        if showIcons and window.KT_BagIconFrame and window.KT_BagIconFrame:IsShown() then
            searchFrame:SetPoint("RIGHT", window.KT_BagIconFrame, "LEFT", -3, 0)
        else
            searchFrame:SetPoint("RIGHT", window.KT_WatchedBadge, "LEFT", -3, 0)
        end
        searchFrame:SetHeight(KT_BAGS_TOOLBAR_HEIGHT - 6)
    end
end

--- Remember how much gold this character carries, for the gold tooltip. One
-- entry per character (by GUID, so a rename keeps it) in the account data.
-- @return nil
function Mod:SaveCharacterGold()
    local global = KT.db and KT.db.global
    local guid = UnitGUID and UnitGUID("player")
    if not (global and guid and GetMoney) then
        return
    end
    global.bagsGold = global.bagsGold or {}
    local entry = global.bagsGold[guid] or {}
    global.bagsGold[guid] = entry
    local name = (KT.GetUnitDisplayName and KT:GetUnitDisplayName("player")) or (UnitName and UnitName("player"))
    entry.name = name or entry.name
    entry.realm = GetRealmName and GetRealmName() or entry.realm
    entry.class = UnitClass and select(2, UnitClass("player")) or entry.class
    entry.money = GetMoney() or 0
end

--- Gold waiting in a character's mailbox; expired mail no longer counts.
-- @param entry table A global.bagsGold entry.
-- @return number
local function KT_Bags_GetMailGold(entry)
    local now, sum = time and time() or 0, 0
    for _, mail in ipairs(type(entry.mail) == "table" and entry.mail or {}) do
        if (tonumber(mail.expires) or 0) > now then
            sum = sum + (tonumber(mail.money) or 0)
        end
    end
    return sum
end

--- Remember the gold in this character's inbox. The client only knows the inbox
-- while the mailbox is open.
-- @return nil
function Mod:SaveMailGold()
    local manager = C_PlayerInteractionManager
    local mailbox = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo
    if mailbox and manager and manager.IsInteractingWithNpcOfType and not manager.IsInteractingWithNpcOfType(mailbox) then
        return
    end
    self:SaveCharacterGold()
    local saved = KT.db and KT.db.global and KT.db.global.bagsGold
    local entry = saved and UnitGUID and saved[UnitGUID("player") or ""]
    if not (entry and GetInboxNumItems and GetInboxHeaderInfo) then
        return
    end
    local list = {}
    for index = 1, GetInboxNumItems() or 0 do
        local _, _, _, _, money, _, daysLeft = GetInboxHeaderInfo(index)
        money = tonumber(money) or 0
        if money > 0 then
            list[#list + 1] = { money = money, expires = math.floor(time() + (tonumber(daysLeft) or 30) * 86400) }
        end
    end
    entry.mail = #list > 0 and list or nil
end

--- The saved entry of the player's own character a mail is addressed to.
-- @param recipient string "Name", "Name-Realm" or, on Forever, "Name Surname".
-- @return table|nil
function Mod:FindOwnMailRecipient(recipient)
    local saved = KT.db and KT.db.global and KT.db.global.bagsGold
    if not saved or type(recipient) ~= "string" then
        return nil
    end
    local function Normalize(realm)
        return (tostring(realm or ""):gsub("[%s%-]", ""):lower())
    end
    local wanted = strtrim(recipient):lower()
    local wantedName, wantedRealm = wanted:match("^([^%-]+)%-(.+)$")
    wantedName = strtrim(wantedName or wanted)
    wantedRealm = wantedRealm and Normalize(wantedRealm) or Normalize(GetRealmName and GetRealmName())
    local current = UnitGUID and UnitGUID("player")
    for guid, entry in pairs(saved) do
        if guid ~= current and type(entry) == "table" and entry.name then
            local name = entry.name:lower()
            if KT:IsForever() then
                if name == wanted then
                    return entry
                end
            elseif name == wantedName and Normalize(entry.realm) == wantedRealm then
                return entry
            end
        end
    end
end

--- Gold mailed to one of the player's own characters counts as in its mailbox at
-- once, until that character opens it.
-- @param recipient string
-- @return nil
function Mod:HandleSendMail(recipient)
    local money = GetSendMailMoney and tonumber(GetSendMailMoney()) or 0
    self.pendingMailGold = money > 0 and { entry = self:FindOwnMailRecipient(recipient), money = money } or nil
end

function Mod:HandleMailSent()
    local pending = self.pendingMailGold
    self.pendingMailGold = nil
    if pending and pending.entry then
        local list = type(pending.entry.mail) == "table" and pending.entry.mail or {}
        list[#list + 1] = { money = pending.money, expires = math.floor(time() + 30 * 86400) }
        pending.entry.mail = list
    end
end

function Mod:HandleMailFailed()
    self.pendingMailGold = nil
end

--- Every character with known gold: the current one first, then the richest.
-- @param field string|nil "money" (carried, every character) or "mail" (only
-- the characters with gold in their mailbox).
-- @return table rows, number total
function Mod:GetCharacterGoldRows(field)
    local rows, total = {}, 0
    local current = UnitGUID and UnitGUID("player")
    local saved = KT.db and KT.db.global and KT.db.global.bagsGold
    for guid, entry in pairs(saved or {}) do
        if type(entry) == "table" and entry.name then
            local money = field == "mail" and KT_Bags_GetMailGold(entry) or tonumber(entry.money) or 0
            if field ~= "mail" or money > 0 then
                rows[#rows + 1] = { name = entry.name, realm = entry.realm, class = entry.class, money = money, current = guid == current }
                total = total + money
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.current ~= b.current then return a.current end
        if a.money ~= b.money then return a.money > b.money end
        if a.name ~= b.name then return a.name < b.name end
        return (a.realm or "") < (b.realm or "")
    end)
    return rows, total
end

--- Add one tooltip line per character.
-- @param rows table From Mod:GetCharacterGoldRows.
-- @return nil
local function KT_Bags_AddGoldLines(rows)
    local maxRows = 30
    local ownRealm = GetRealmName and GetRealmName()
    local otherCount, otherMoney = 0, 0
    for index, row in ipairs(rows) do
        if index > maxRows then
            otherCount, otherMoney = otherCount + 1, otherMoney + row.money
        else
            local name = row.name
            -- Forever names are unique and its realm names are internal.
            if not KT:IsForever() and row.realm and row.realm ~= ownRealm then
                name = name .. " |cff8c8c94- " .. row.realm .. "|r"
            end
            local atlas = row.class and ("classicon-" .. row.class:lower())
            if atlas and CreateAtlasMarkup and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
                name = CreateAtlasMarkup(atlas, 14, 14) .. " " .. name
            end
            local color = row.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[row.class]
            GameTooltip:AddDoubleLine(name, KT_Bags_FormatMoney(row.money),
                color and color.r or 1, color and color.g or 1, color and color.b or 1, 1, 1, 1)
        end
    end
    if otherCount > 0 then
        GameTooltip:AddDoubleLine(format(LText("BAGS_GOLD_MORE", "%d more characters"), otherCount),
            KT_Bags_FormatMoney(otherMoney), 0.7, 0.7, 0.75, 1, 1, 1)
    end
end

--- Tooltip of the gold in the footer: the gold of every character and, apart,
-- the gold waiting in their mailboxes.
-- @param owner Frame
-- @return nil
function Mod:ShowGoldTooltip(owner)
    self:SaveCharacterGold()
    local rows, total = self:GetCharacterGoldRows()
    GameTooltip:SetOwner(owner, "ANCHOR_TOPRIGHT")
    GameTooltip:SetText(LText("BAGS_GOLD_TITLE", "Gold of your characters"), 1, 1, 1)
    KT_Bags_AddGoldLines(rows)
    -- Retail: the gold kept in the warband bank.
    local account = Enum and Enum.BankType and Enum.BankType.Account
    if account and C_Bank and C_Bank.FetchDepositedMoney then
        local ok, money = pcall(C_Bank.FetchDepositedMoney, account)
        money = ok and tonumber(money) or 0
        if money > 0 then
            GameTooltip:AddDoubleLine(_G.ACCOUNT_BANK_PANEL_TITLE or LText("BAGS_GOLD_WARBAND", "Warband bank"), KT_Bags_FormatMoney(money), 0.45, 0.8, 1, 1, 1, 1)
            total = total + money
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(LText("BAGS_GOLD_TOTAL", "Total"), KT_Bags_FormatMoney(total), 1, 0.82, 0, 1, 1, 1)
    local mailRows, mailTotal = self:GetCharacterGoldRows("mail")
    if #mailRows > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(LText("BAGS_GOLD_MAIL", "Gold in mailboxes"), KT_Bags_FormatMoney(mailTotal), 1, 0.82, 0, 1, 1, 1)
        KT_Bags_AddGoldLines(mailRows)
    end
    if #rows <= 1 then
        GameTooltip:AddLine(LText("BAGS_GOLD_HINT", "Log in to each character once to add its gold here."), 0.6, 0.6, 0.65, true)
    end
    GameTooltip:Show()
end

function Mod:RefreshGoldDisplay()
    self:SaveCharacterGold()
    local window = _G.KT_BagsWindow
    if not window or not window.KT_FooterGold then
        return
    end

    local showGold = true
    if self.db and self.db.currency and self.db.currency.showGold == false then
        showGold = false
    end
    window.KT_FooterGold:SetShown(showGold)
    local hit = window.KT_FooterGoldHit
    if hit then
        hit:SetShown(showGold)
    end
    if not showGold then
        window.KT_FooterGold:SetText("")
        return
    end

    local money = GetMoney and GetMoney() or 0
    window.KT_FooterGold:SetText(KT_Bags_FormatMoney(money))
    if hit and hit.KT_Hover then
        self:ShowGoldTooltip(hit)
    end
end

local function KT_Bags_ToggleCurrencyFrame()
    if ToggleCharacter then
        ToggleCharacter("TokenFrame")
        return
    end
    if _G.TokenFrame and _G.TokenFrame:IsShown() then
        _G.TokenFrame:Hide()
    elseif _G.TokenFrame then
        _G.TokenFrame:Show()
    end
end

local function KT_Bags_GetBackpackCurrencies()
    local result = {}
    for i = 1, 100 do
        local currencyID, quantity, iconFileID
        if C_CurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo then
            local info = C_CurrencyInfo.GetBackpackCurrencyInfo(i)
            if not info then
                break
            end
            currencyID = info.currencyTypesID or info.currencyID
            quantity = info.quantity or info.count or 0
            iconFileID = info.iconFileID or info.icon or nil
        elseif GetBackpackCurrencyInfo then
            local name, count, icon, id = GetBackpackCurrencyInfo(i)
            if not name then
                break
            end
            currencyID = id
            quantity = count or 0
            iconFileID = icon
        else
            break
        end

        if currencyID then
            table.insert(result, { currencyID = currencyID, quantity = quantity or 0, iconFileID = iconFileID })
        end
    end
    return result
end

local function KT_Bags_GetKnownCurrencyNameMap()
    local map = {}
    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize and C_CurrencyInfo.GetCurrencyListInfo then
        local listSize = C_CurrencyInfo.GetCurrencyListSize()
        for index = 1, listSize do
            local info = C_CurrencyInfo.GetCurrencyListInfo(index)
            if info and not info.isHeader and not info.isTypeUnused and info.name and info.currencyTypesID then
                map[KT_Bags_SafeLower(info.name)] = info.currencyTypesID
            end
        end
    end
    return map
end

local function KT_Bags_ParseCurrencyList(input)
    local resolved = {}
    local seen = {}
    local nameMap = KT_Bags_GetKnownCurrencyNameMap()

    for token in string.gmatch(input or "", "[^,\r\n;]+") do
        local trimmed = strtrim(token or "")
        if trimmed ~= "" then
            local currencyID = tonumber(trimmed)
            if not currencyID then
                currencyID = tonumber(trimmed:match("currency:(%d+)"))
            end
            if not currencyID then
                currencyID = tonumber(trimmed:match("currency=(%d+)"))
            end
            if not currencyID then
                currencyID = nameMap[KT_Bags_SafeLower(trimmed)]
            end

            if currencyID and not seen[currencyID] then
                resolved[#resolved + 1] = currencyID
                seen[currencyID] = true
            end
        end
    end

    return resolved
end

local function KT_Bags_GetCustomCurrencies(module)
    local result = {}
    local cfg = module and module.db and module.db.currency or {}
    local customIDs = KT_Bags_ParseCurrencyList(cfg.customList or "")

    for _, currencyID in ipairs(customIDs) do
        local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(currencyID)
        if info then
            result[#result + 1] = {
                currencyID = currencyID,
                quantity = info.quantity or 0,
                iconFileID = info.iconFileID or info.icon,
            }
        end
    end

    return result
end

local function KT_Bags_GetDisplayCurrencies(module)
    local cfg = module and module.db and module.db.currency or {}
    local mode = cfg.mode or "backpack"
    local result = {}
    local seen = {}

    local function addList(list)
        for _, details in ipairs(list) do
            local currencyID = details and details.currencyID
            if currencyID and not seen[currencyID] then
                seen[currencyID] = true
                result[#result + 1] = details
            end
        end
    end

    if mode == "custom" or mode == "both" then
        addList(KT_Bags_GetCustomCurrencies(module))
    end
    if mode == "backpack" or mode == "both" then
        addList(KT_Bags_GetBackpackCurrencies())
    end

    return result
end

local function KT_Bags_RemoveCustomCurrency(module, currencyID)
    local cfg = module and module.db and module.db.currency
    if not cfg or not currencyID then
        return false
    end

    local ids = KT_Bags_ParseCurrencyList(cfg.customList or "")
    local kept = {}
    local removed = false
    for _, value in ipairs(ids) do
        if value ~= currencyID then
            kept[#kept + 1] = tostring(value)
        else
            removed = true
        end
    end

    if removed then
        cfg.customList = table.concat(kept, ", ")
    end

    return removed
end

function Mod:EnsureCurrencyButton(index)
    local window = _G.KT_BagsWindow
    if not window or not window.KT_Footer then
        return nil
    end
    window.KT_CurrencyButtons = window.KT_CurrencyButtons or {}
    if window.KT_CurrencyButtons[index] then
        return window.KT_CurrencyButtons[index]
    end

    local button = CreateFrame("Button", nil, window.KT_Footer)
    button:SetHeight(KT_FOOTER_CURRENCY_ICON_SIZE)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    button.Icon = button:CreateTexture(nil, "ARTWORK")
    button.Icon:SetSize(KT_FOOTER_CURRENCY_ICON_SIZE, KT_FOOTER_CURRENCY_ICON_SIZE)
    button.Icon:SetPoint("LEFT", button, "LEFT", 0, 0)
    button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    button.Text = button:CreateFontString(nil, "OVERLAY")
    button.Text:SetFont(KT_DEFAULT_FONT, 12, "OUTLINE")
    button.Text:SetPoint("LEFT", button.Icon, "RIGHT", 2, 0)
    button.Text:SetJustifyH("LEFT")
    button.Text:SetTextColor(0.92, 0.92, 0.95, 1)

    button:SetScript("OnEnter", function(btn)
        if not btn.currencyID then
            return
        end
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        if GameTooltip.SetCurrencyByID then
            GameTooltip:SetCurrencyByID(btn.currencyID)
        else
            local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(btn.currencyID)
            GameTooltip:SetText(info and info.name or LText("CURRENCY", "Currency"), 1, 1, 1)
        end
        
        -- Add tracking information if enabled
        local currencyCfg = (self.db and self.db.currency) or {}
        if currencyCfg.enableTracking ~= false and currencyCfg.showTrackingGains ~= false then
            local trackingInfo = self:GetCurrencyTrackingInfo(btn.currencyID)
            if trackingInfo and (trackingInfo.totalGained > 0 or trackingInfo.totalLost > 0) then
                GameTooltip:AddLine(" ")
                if trackingInfo.totalGained > 0 then
                    GameTooltip:AddLine(format("|cff4bff5cGained: +%s|r", tostring(trackingInfo.totalGained)), 0.2, 1, 0.2)
                end
                if trackingInfo.totalLost > 0 then
                    GameTooltip:AddLine(format("|cffff4b4bLost: -%s|r", tostring(trackingInfo.totalLost)), 1, 0.2, 0.2)
                end
            end
        end
        
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(btn, mouseButton)
        if not btn.currencyID then
            return
        end

        local cfg = (self.db and self.db.currency) or {}
        if mouseButton == "RightButton" and cfg.rightClickUntracks ~= false then
            if (cfg.mode == "custom" or cfg.mode == "both") and KT_Bags_RemoveCustomCurrency(self, btn.currencyID) then
                self:RefreshCurrencyDisplay()
                return
            end
            -- Quick untrack (mirrors Blizzard backpack tracking).
            if C_CurrencyInfo and C_CurrencyInfo.SetCurrencyBackpackByID then
                C_CurrencyInfo.SetCurrencyBackpackByID(btn.currencyID, false)
            end
            return
        end

        -- Shift-click to chat link the currency, otherwise open the currency UI.
        if IsModifiedClick and IsModifiedClick("CHATLINK") then
            local GetCurrencyLink = (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyLink) or GetCurrencyLink
            if GetCurrencyLink and btn.quantity then
                local link = GetCurrencyLink(btn.currencyID, btn.quantity)
                if link and KT and KT.InsertLink then
                    KT:InsertLink(link)
                elseif ChatEdit_InsertLink then
                    ChatEdit_InsertLink(link)
                end
            end
            return
        end

        if cfg.clickOpensTokenFrame ~= false then
            KT_Bags_ToggleCurrencyFrame()
        end
    end)

    window.KT_CurrencyButtons[index] = button
    return button
end

--- Track currency changes for gain/loss information.
-- @param currencyID number The currency ID to track.
-- @param quantity number The current quantity.
-- @return nil
function Mod:TrackCurrencyChange(currencyID, quantity)
    local cfg = (self.db and self.db.currency) or {}
    if cfg.enableTracking == false then
        return
    end

    local tracking = (self.db and self.db.currencyTracking) or {}
    if not tracking[currencyID] then
        tracking[currencyID] = {
            previous = quantity,
            previousTime = time(),
            totalGained = 0,
            totalLost = 0,
        }
        return
    end

    local entry = tracking[currencyID]
    local now = time()
    local timeDiff = (now - (entry.previousTime or now))
    
    -- Only update if at least 1 second has passed (prevents rapid updates)
    if timeDiff >= 1 then
        local diff = quantity - (entry.previous or 0)
        if diff > 0 then
            entry.totalGained = (entry.totalGained or 0) + diff
        elseif diff < 0 then
            entry.totalLost = (entry.totalLost or 0) + math.abs(diff)
        end
        entry.previous = quantity
        entry.previousTime = now
    end
end

--- Get currency tracking information for tooltip display.
-- @param currencyID number The currency ID to query.
-- @return table Tracking information or nil.
function Mod:GetCurrencyTrackingInfo(currencyID)
    local tracking = (self.db and self.db.currencyTracking[currencyID])
    if not tracking then
        return nil
    end
    return {
        totalGained = tracking.totalGained or 0,
        totalLost = tracking.totalLost or 0,
        previous = tracking.previous or 0,
    }
end

--- Reset currency tracking for a specific currency or all currencies.
-- @param currencyID number Optional. The currency ID to reset. If nil, resets all.
-- @return nil
function Mod:ResetCurrencyTracking(currencyID)
    if not (self.db and self.db.currencyTracking) then
        return
    end
    
    if currencyID then
        self.db.currencyTracking[currencyID] = nil
    else
        self.db.currencyTracking = {}
    end
end

--- The selected item's name runs from the slot counts up to the gold and
-- currencies on the right and is cut there, so the footer never overlaps.
-- @param window Frame
-- @param neighbour Region|nil Leftmost shown currency or the gold.
-- @return nil
function Mod:FitFooterSelectedText(window, neighbour)
    local selected = window and window.KT_Selected
    if not (selected and window.KT_Summary and window.KT_Footer) then
        return
    end
    selected:ClearAllPoints()
    selected:SetPoint("LEFT", window.KT_Summary, "RIGHT", 10, 0)
    if neighbour then
        selected:SetPoint("RIGHT", neighbour, "LEFT", -10, 0)
    else
        selected:SetPoint("RIGHT", window.KT_Footer, "RIGHT", -5, 0)
    end
end

function Mod:RefreshCurrencyDisplay()
    local window = _G.KT_BagsWindow
    if not window or not window.KT_FooterGold then
        return
    end

    local currencyCfg = (self.db and self.db.currency) or {}
    if currencyCfg.show == false then
        window.KT_CurrencyButtons = window.KT_CurrencyButtons or {}
        for i = 1, #window.KT_CurrencyButtons do
            if window.KT_CurrencyButtons[i] then
                window.KT_CurrencyButtons[i]:Hide()
            end
        end
        self:FitFooterSelectedText(window, window.KT_FooterGold:IsShown() and window.KT_FooterGold or nil)
        return
    end

    local list = KT_Bags_GetDisplayCurrencies(self)
    local maxShown = currencyCfg.max or 3
    local spacing = currencyCfg.spacing or KT_FOOTER_CURRENCY_SPACING
    if type(maxShown) ~= "number" or maxShown < 0 then
        maxShown = 3
    end
    if type(spacing) ~= "number" or spacing < 0 then
        spacing = KT_FOOTER_CURRENCY_SPACING
    end
    if maxShown == 0 then
        list = {}
    elseif #list > maxShown then
        for i = #list, maxShown + 1, -1 do
            list[i] = nil
        end
    end

    local prev = window.KT_FooterGold and window.KT_FooterGold:IsShown() and window.KT_FooterGold or nil

    for i = 1, #list do
        local details = list[i]
        local btn = self:EnsureCurrencyButton(i)
        if btn then
            btn.currencyID = details.currencyID
            btn.quantity = details.quantity or 0
            
            -- Track currency changes
            self:TrackCurrencyChange(details.currencyID, btn.quantity)
            
            if details.iconFileID then
                btn.Icon:SetTexture(details.iconFileID)
            end

            local text = BreakUpLargeNumbers and BreakUpLargeNumbers(btn.quantity) or tostring(btn.quantity)
            if AbbreviateNumbers and strlenutf8 and strlenutf8(text) > 5 then
                text = AbbreviateNumbers(btn.quantity)
            end
            btn.Text:SetText(text)

            local w = (btn.Text:GetStringWidth() or 0) + KT_FOOTER_CURRENCY_ICON_SIZE + 2
            btn:SetWidth(math.max(12, math.ceil(w)))

            btn:ClearAllPoints()
            if prev then
                btn:SetPoint("RIGHT", prev, "LEFT", -spacing, 0)
            else
                btn:SetPoint("RIGHT", window.KT_Footer, "RIGHT", -5, 0)
            end
            btn:Show()
            prev = btn
        end
    end

    window.KT_CurrencyButtons = window.KT_CurrencyButtons or {}
    for i = #list + 1, #window.KT_CurrencyButtons do
        local btn = window.KT_CurrencyButtons[i]
        if btn then
            btn.currencyID = nil
            btn.quantity = nil
            btn:Hide()
        end
    end
    self:FitFooterSelectedText(window, prev)
end

--- Update the side panel text for the native backpack window.
-- @param used number Used slots count.
-- @param free number Free slots count.
-- @param total number Total slots count.
-- @return nil
function Mod:RefreshSidePanel(used, free, total)
    local window = _G.KT_BagsWindow
    if not window then
        return
    end
    self.sidePanelCounts = { used, free, total }

    local watchedCount = 0
    for _ in pairs(self.watchedItems) do
        watchedCount = watchedCount + 1
    end

    -- Header and toolbar toggles: lit while their view is on.
    KT_Bags_PaintIconButton(window.KT_ModeButton, self.db.viewMode == "compact")

    window.KT_Status:SetText(format(LText("BAGS_SLOTS", "Slots %d/%d"), used, total))
    window.KT_Summary:SetText(format(LText("BAGS_FREE", "Free %d"), free))

    if self.selectedItemLink then
        window.KT_SelectedIcon:SetTexture(GetItemIcon and GetItemIcon(self.selectedItemLink) or nil)
        window.KT_SelectedIcon:Show()
        window.KT_Selected:SetText(
            format(
                "%s",
                self.selectedItemName or self.selectedItemLink
            )
        )
    else
        window.KT_SelectedIcon:SetTexture(nil)
        window.KT_SelectedIcon:Hide()
        window.KT_Selected:SetText(LText("BAGS_NO_ITEM_SELECTED", "No item selected"))
    end

    window.KT_WatchedHeader:SetText(tostring(watchedCount))
    if window.KT_WatchedBadge then
        -- Eye glyph, its count, and a little room on both sides.
        local textWidth = math.ceil(window.KT_WatchedHeader:GetStringWidth() or 0)
        window.KT_WatchedBadge:SetWidth(2 + (KT_BAGS_TOOL_BUTTON_SIZE - 4) + 2 + textWidth + 4)
        KT_Bags_PaintIconButton(window.KT_WatchedBadge, self.selectedSpecialView == "watched")
    end
    if window.KT_FooterBagLabel then
        window.KT_FooterBagLabel:SetText("")
        window.KT_FooterBagLabel:Hide()
    end
    if window.KT_WatchedList then
        window.KT_WatchedList:SetText("")
    end

    self:RefreshEquippedBagIcons()
    self:RefreshGoldDisplay()
    self:RefreshCurrencyDisplay()
end

function Mod:SetSidebarSelection(kind, source)
    self.selectedBagID = nil
    if kind == "compact" then
        self.db.viewMode = "compact"
        self.selectedSpecialView = nil
        self.selectedCategorySource = nil
    elseif kind == "watched" then
        self.db.viewMode = "category"
        self.selectedSpecialView = "watched"
        self.selectedCategorySource = nil
    elseif kind == "category" and source then
        self.db.viewMode = "category"
        self.selectedSpecialView = nil
        self.selectedCategorySource = source
    else
        self.db.viewMode = "category"
        self.selectedSpecialView = nil
        self.selectedCategorySource = nil
    end
    self:RefreshBagSlots()
end

function Mod:ApplySidebarRowVisual(row, active, hover)
    if not row then
        return
    end

    local ar, ag, ab = KT_Bags_GetAccentColor()
    if active then
        row:SetBackdropColor(ar * 0.20, ag * 0.20, ab * 0.20, 0.58)
        row:SetBackdropBorderColor(ar, ag, ab, 0.42)
        if row.KT_Left then row.KT_Left:SetColorTexture(ar, ag, ab, 0.85) end
        if row.KT_Label then row.KT_Label:SetTextColor(0.98, 0.98, 1, 1) end
        if row.KT_Count then row.KT_Count:SetTextColor(0.86, 0.86, 0.90, 0.95) end
    elseif hover then
        row:SetBackdropColor(0.09, 0.09, 0.105, 0.74)
        row:SetBackdropBorderColor(ar, ag, ab, 0.22)
        if row.KT_Left then row.KT_Left:SetColorTexture(ar, ag, ab, 0.36) end
        if row.KT_Label then row.KT_Label:SetTextColor(0.92, 0.92, 0.96, 1) end
        if row.KT_Count then row.KT_Count:SetTextColor(0.78, 0.78, 0.84, 0.9) end
    else
        row:SetBackdropColor(0, 0, 0, 0)
        row:SetBackdropBorderColor(0, 0, 0, 0)
        if row.KT_Left then row.KT_Left:SetColorTexture(ar, ag, ab, 0) end
        if row.KT_Label then row.KT_Label:SetTextColor(0.82, 0.82, 0.86, 0.96) end
        if row.KT_Count then row.KT_Count:SetTextColor(0.62, 0.62, 0.68, 0.86) end
    end
end

function Mod:EnsureSidebarRow(window, index)
    window.KT_SidebarRows = window.KT_SidebarRows or {}
    local row = window.KT_SidebarRows[index]
    if row then
        return row
    end

    row = CreateFrame("Button", nil, window.KT_SidebarContent or window.KT_Sidebar, "BackdropTemplate")
    row:SetHeight(KT_BAGS_SIDEBAR_ROW_HEIGHT)
    row:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    if KT and KT.Pixel then KT.Pixel:Backdrop(row) end
    row.KT_Left = row:CreateTexture(nil, "ARTWORK")
    row.KT_Left:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
    row.KT_Left:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
    row.KT_Left:SetWidth(3)

    row.KT_Icon = row:CreateTexture(nil, "ARTWORK")
    row.KT_Icon:SetSize(KT_BAGS_SIDEBAR_ICON_SIZE, KT_BAGS_SIDEBAR_ICON_SIZE)
    row.KT_Icon:SetPoint("LEFT", row, "LEFT", 7, 0)

    row.KT_Label = row:CreateFontString(nil, "OVERLAY")
    row.KT_Label:SetFont(KT_DEFAULT_FONT, 12, "OUTLINE")
    row.KT_Label:SetPoint("LEFT", row.KT_Icon, "RIGHT", 8, 0)
    row.KT_Label:SetPoint("RIGHT", row, "RIGHT", -38, 0)
    row.KT_Label:SetJustifyH("LEFT")
    if row.KT_Label.SetWordWrap then row.KT_Label:SetWordWrap(false) end
    if row.KT_Label.SetNonSpaceWrap then row.KT_Label:SetNonSpaceWrap(false) end
    if row.KT_Label.SetMaxLines then row.KT_Label:SetMaxLines(1) end

    row.KT_Count = row:CreateFontString(nil, "OVERLAY")
    row.KT_Count:SetFont(KT_DEFAULT_FONT, 11, "OUTLINE")
    row.KT_Count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.KT_Count:SetJustifyH("RIGHT")
    if row.KT_Count.SetWordWrap then row.KT_Count:SetWordWrap(false) end
    if row.KT_Count.SetMaxLines then row.KT_Count:SetMaxLines(1) end

    row:SetScript("OnClick", function(widget)
        if widget.KT_Click then
            widget.KT_Click()
        end
    end)
    row:SetScript("OnEnter", function(widget)
        Mod:ApplySidebarRowVisual(widget, widget.KT_Active, true)
    end)
    row:SetScript("OnLeave", function(widget)
        Mod:ApplySidebarRowVisual(widget, widget.KT_Active, false)
    end)

    window.KT_SidebarRows[index] = row
    return row
end

function Mod:RefreshCategorySidebar(window, composed, visibleSlots, used, total)
    if not (window and window.KT_Sidebar) then
        return
    end

    local layout = self:GetSidebarRowLayout()
    local metrics, showIcons, small = layout.metrics, layout.showIcons, layout.small
    local labelFont, countFont, rowHeight = layout.labelFont, layout.countFont, layout.rowHeight
    window.KT_SidebarRowStep = layout.rowStep
    window.KT_Sidebar:SetWidth(metrics.width)
    if window.KT_SidebarTitle then
        window.KT_SidebarTitle:SetFont(KT_DEFAULT_FONT, self:ScaledFont(11), "OUTLINE")
    end
    if window.KT_SidebarSizeToggle and window.KT_SidebarSizeToggle.Icon then
        window.KT_SidebarSizeToggle.Icon:SetTexture(self.db.smallCategories
            and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
    end
    do
        local ar, ag, ab = KT_Bags_GetAccentColor()
        for _, toggle in ipairs({ window.KT_SidebarHideToggle, window.KT_SidebarShowToggle }) do
            if toggle and toggle.Icon then
                toggle.Icon:SetVertexColor(ar, ag, ab, 1)
            end
        end
    end

    local rows = {}
    local watchedCount = 0
    for _, slotData in ipairs(visibleSlots or {}) do
        if self:IsWatchedItem(slotData.itemLink) then
            watchedCount = watchedCount + 1
        end
    end

    rows[#rows + 1] = {
        kind = "all",
        label = LText("BAGS_ALL_ITEMS", "All Items"),
        count = used or #(visibleSlots or {}),
        icon = self:GetCategoryIcon("all"),
        active = self.db.viewMode == "category" and not self.selectedSpecialView and not self.selectedCategorySource,
    }
    rows[#rows + 1] = {
        kind = "compact",
        label = LText("BAGS_ONEBAG", "OneBag"),
        count = total or #(visibleSlots or {}),
        icon = self:GetCategoryIcon("onebag"),
        active = self.db.viewMode == "compact",
    }
    rows[#rows + 1] = {
        kind = "watched",
        label = LText("BAGS_PINNED_ITEMS", "Pinned Items"),
        count = watchedCount,
        icon = self:GetCategoryIcon("watched"),
        active = self.selectedSpecialView == "watched",
    }

    if composed and composed.details then
        local sectionHasItems = {}
        for _, details in ipairs(composed.details) do
            if details.type == "category" and #(details.results or {}) > 0 and type(details.section) == "table" then
                for _, section in ipairs(details.section) do
                    sectionHasItems[section] = true
                end
            end
        end

        local detailIndex = composed.start or 1
        local guard = 0
        while detailIndex and composed.details[detailIndex] and guard < 200 do
            guard = guard + 1
            local details = composed.details[detailIndex]
            if details.type == "section" and details.label and details.label ~= "" and (not details.source or sectionHasItems[details.source]) then
                rows[#rows + 1] = {
                    heading = true,
                    label = details.label,
                }
            elseif details.type == "category" then
                local count = #(details.results or {})
                if count > 0 then
                    rows[#rows + 1] = {
                        kind = "category",
                        source = details.source,
                        label = details.label or "",
                        count = count,
                        icon = self:GetCategoryIcon(details.source, details.icon),
                        active = self.db.viewMode == "category" and self.selectedCategorySource == details.source,
                    }
                end
            end
            detailIndex = details.next
        end
    else
        local grouped = {}
        for _, key in ipairs(BAG_CATEGORY_ORDER) do grouped[key] = 0 end
        for _, slotData in ipairs(visibleSlots or {}) do
            local category = self:GetSlotCategory(slotData)
            grouped[category] = (grouped[category] or 0) + 1
        end
        for _, key in ipairs(BAG_CATEGORY_ORDER) do
            if (grouped[key] or 0) > 0 then
                rows[#rows + 1] = {
                    heading = false,
                    kind = "fallback",
                    label = key,
                    count = grouped[key],
                    icon = self:GetCategoryIcon("default_other"),
                    active = false,
                }
            end
        end
    end

    local rowParent = window.KT_SidebarContent or window.KT_Sidebar
    local y = 0
    local rowIndex = 1
    for _, data in ipairs(rows) do
        local row = self:EnsureSidebarRow(window, rowIndex)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", rowParent, "TOPLEFT", 7, -y)
        row:SetPoint("TOPRIGHT", rowParent, "TOPRIGHT", -7, -y)
        row.KT_Active = data.active == true
        row.KT_Click = nil

        if data.heading then
            local headingFont = self:ScaledFont(10)
            local headingHeight = math.max(18, headingFont + 8)
            row:SetHeight(headingHeight)
            row:EnableMouse(false)
            row.KT_Icon:Hide()
            row.KT_Count:SetText("")
            row.KT_Label:ClearAllPoints()
            row.KT_Label:SetPoint("LEFT", row, "LEFT", 3, 0)
            row.KT_Label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.KT_Label:SetFont(KT_DEFAULT_FONT, headingFont, "OUTLINE")
            if row.KT_Label.SetWordWrap then row.KT_Label:SetWordWrap(false) end
            if row.KT_Label.SetNonSpaceWrap then row.KT_Label:SetNonSpaceWrap(false) end
            if row.KT_Label.SetMaxLines then row.KT_Label:SetMaxLines(1) end
            row.KT_Label:SetText(data.label)
            row.KT_Label:SetTextColor(0.60, 0.60, 0.66, 0.88)
            row:SetBackdropColor(0, 0, 0, 0)
            row:SetBackdropBorderColor(0, 0, 0, 0)
            if row.KT_Left then row.KT_Left:SetColorTexture(0, 0, 0, 0) end
            y = y + headingHeight
        else
            row:SetHeight(rowHeight)
            row:EnableMouse(true)
            row.KT_Icon:SetShown(showIcons)
            row.KT_Icon:ClearAllPoints()
            row.KT_Icon:SetPoint("LEFT", row, "LEFT", small and 5 or 7, 0)
            row.KT_Label:ClearAllPoints()
            if showIcons then
                row.KT_Label:SetPoint("LEFT", row.KT_Icon, "RIGHT", small and 6 or 8, 0)
            else
                row.KT_Label:SetPoint("LEFT", row, "LEFT", small and 8 or 10, 0)
            end
            row.KT_Label:SetPoint("RIGHT", row, "RIGHT", small and -30 or -38, 0)
            row.KT_Label:SetFont(KT_DEFAULT_FONT, labelFont, "OUTLINE")
            row.KT_Count:SetFont(KT_DEFAULT_FONT, countFont, "OUTLINE")
            if row.KT_Label.SetWordWrap then row.KT_Label:SetWordWrap(false) end
            if row.KT_Label.SetNonSpaceWrap then row.KT_Label:SetNonSpaceWrap(false) end
            if row.KT_Label.SetMaxLines then row.KT_Label:SetMaxLines(1) end
            row.KT_Label:SetText(data.label)
            row.KT_Count:SetText(tostring(data.count or 0))
            if showIcons then
                KT_Bags_SetIconTexture(row.KT_Icon, data.icon, metrics.iconSize)
            end
            row.KT_Click = function()
                self:SetSidebarSelection(data.kind, data.source)
            end
            self:ApplySidebarRowVisual(row, data.active == true, false)
            y = y + window.KT_SidebarRowStep
        end

        row:Show()
        rowIndex = rowIndex + 1
    end

    for index = rowIndex, #(window.KT_SidebarRows or {}) do
        window.KT_SidebarRows[index]:Hide()
    end

    if window.KT_SidebarContent then
        -- The scroll frame follows the sidebar width on the next layout pass,
        -- so size the rows from the metrics rather than its current width.
        local contentWidth = metrics.width - 18
        window.KT_SidebarContent:SetSize(math.max(1, contentWidth), math.max(1, y + 4))
        window.KT_SidebarContentHeight = y + 4
        KT_Bags_UpdateScrollBar(window.KT_SidebarScrollFrame, window.KT_SidebarScrollBar, window.KT_SidebarContent)
    end
end

function Mod:PlaceCategoryHeaderLine(window, index, header, pad, yOffset, alpha)
    if not (window and window.KT_Grid and header) then
        return
    end

    self.categoryHeaderLines = self.categoryHeaderLines or {}
    local line = self.categoryHeaderLines[index]
    if not line then
        line = window.KT_Grid:CreateTexture(nil, "ARTWORK")
        line:SetTexture(KT_BAGS_WHITE8X8)
        self.categoryHeaderLines[index] = line
    end

    local ar, ag, ab = KT_Bags_GetAccentColor()
    line:ClearAllPoints()
    line:SetPoint("LEFT", header, "RIGHT", 8, -1)
    -- Level with the middle of the title, whatever its text size.
    local _, fontSize = header:GetFont()
    line:SetPoint("RIGHT", window.KT_Grid, "TOPRIGHT", -pad, -(yOffset + pad + math.floor(((fontSize or 14) / 2) + 1.5)))
    if KT and KT.Pixel then KT.Pixel:SetHeight(line, 1) else line:SetHeight(1) end
    line:SetVertexColor(ar, ag, ab, alpha or 0.22)
    line:Show()
end

function Mod:ApplyNativeViewLayout(window, isCompact)
    if not (window and window.KT_Content and window.KT_GridPanel) then return end

    -- OneBag keeps the category list beside it, so switching views never
    -- changes the window width; only hiding the list narrows the window.
    local showSidebar = self:ShowsCategorySidebar()
    if window.KT_Sidebar then
        window.KT_Sidebar:SetShown(showSidebar)
    end

    window.KT_GridPanel:ClearAllPoints()
    if showSidebar and window.KT_Sidebar then
        window.KT_GridPanel:SetPoint("TOPLEFT", window.KT_Sidebar, "TOPRIGHT", KT_BAGS_PANEL_GAP, 0)
    else
        window.KT_GridPanel:SetPoint("TOPLEFT", window.KT_Content, "TOPLEFT", 0, 0)
    end
    window.KT_GridPanel:SetPoint("BOTTOMRIGHT", window.KT_Content, "BOTTOMRIGHT", 0, 0)
    if window.KT_SidebarShowToggle then
        window.KT_SidebarShowToggle:SetShown(not showSidebar)
    end
    if window.KT_GridHeader then
        window.KT_GridHeader:ClearAllPoints()
        window.KT_GridHeader:SetPoint("TOPLEFT", window.KT_GridPanel, "TOPLEFT", showSidebar and 6 or 23, -5)
    end

    self:AlignGridToPixels(window)
    if window.KT_LastViewCompact ~= isCompact then
        window.KT_LastViewCompact = isCompact
        if window.KT_GridScrollBar then
            window.KT_GridScrollBar:SetValue(0)
        end
        if window.KT_GridScrollFrame then
            window.KT_GridScrollFrame:SetVerticalScroll(0)
        end
    end
end

--- Put the item area on a whole physical pixel, wherever the window was dropped.
-- Moves it by half a pixel at most; in combat the protected grid stays put.
-- @param window Frame|nil
-- @return nil
function Mod:AlignGridToPixels(window)
    window = window or _G.KT_BagsWindow
    local panel, scrollFrame = window and window.KT_GridPanel, window and window.KT_GridScrollFrame
    if not (panel and scrollFrame) or (InCombatLockdown and InCombatLockdown() and self:AreItemButtonsProtected()) then
        return
    end
    local x, y = KT_BAGS_GRID_INSET, -KT_BAGS_GRID_TITLE_HEIGHT
    local px, left, top = Mod.GetPixel(panel), panel:GetLeft(), panel:GetTop()
    if px and left and top then
        x = Mod.Snap(left + x, px) - left
        y = Mod.Snap(top + y, px) - top
    end
    scrollFrame:ClearAllPoints()
    scrollFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -KT_BAGS_SCROLL_LANE, KT_BAGS_GRID_INSET)
end

function Mod:FinalizeBagLayout(window, visibleSlots, columns, gridWidth, buttonIndex, offsetY, used, free, total, isCategoryView)
    for index = buttonIndex, #self.itemButtons do
        local btn = self.itemButtons[index]
        local anchor = btn and (btn.KT_Holder or btn)
        if anchor then
            anchor:Hide()
        end
        if btn then
            btn:Hide()
        end
    end

    local paddedHeight = offsetY + (KT_GRID_PADDING * 2)
    window.KT_Grid:SetSize(gridWidth, math.max(paddedHeight, 1))

    -- The window keeps one fixed height and scrolls the content instead of
    -- growing towards the screen edge. On WoW Forever it fits the
    -- content (bags there hold far fewer slots), never shorter than the
    -- category list and never taller than the normal height.
    local _, _, height = self:GetWindowFit()
    if KT.IsForever and KT:IsForever() then
        local overhead = self:GetGridLayoutOverhead()
        local fitHeight = math.ceil(paddedHeight + overhead)
        -- The sidebar list starts KT_BAGS_SIDEBAR_LIST_TOP below the content
        -- top and ends a grid inset above its bottom; the overhead already
        -- holds the grid's title band and bottom inset.
        local sidebarInsets = KT_BAGS_SIDEBAR_LIST_TOP + KT_BAGS_GRID_INSET
        local gridInsets = KT_BAGS_GRID_TITLE_HEIGHT + KT_BAGS_GRID_INSET
        local sidebarHeight = self:ShowsCategorySidebar() and ((window.KT_SidebarContentHeight or 0) + sidebarInsets + overhead - gridInsets) or 0
        height = math.min(height, math.max(fitHeight, sidebarHeight))
    end
    window:SetWidth(self:GetWindowWidth())
    window:SetHeight(math.max(300, height))
    self:AlignGridToPixels(window)

    KT_Bags_UpdateScrollBar(window.KT_GridScrollFrame, window.KT_GridScrollBar, window.KT_Grid)

    if self.searchText ~= "" then
        window.KT_GridHeader:SetText(format(LText("BAGS_BACKPACK_MATCHES", "Backpack (%d matches)"), #visibleSlots))
    elseif isCategoryView then
        window.KT_GridHeader:SetText(LText("BAGS_BACKPACK_CATEGORIES", "Backpack Categories"))
    elseif self:ShouldShowCompactEmptySlots() then
        window.KT_GridHeader:SetText(format(LText("BAGS_BACKPACK_SLOTS_VIEW", "Backpack (%d slots)"), #visibleSlots))
    else
        window.KT_GridHeader:SetText(format(LText("BAGS_BACKPACK_ITEMS", "Backpack (%d items)"), #visibleSlots))
    end

    self:RefreshSidePanel(used, free, total)
end

function Mod:RenderCategoryLayout(window, composed, visibleSlots, columns, gridWidth, used, free, total)
    self:RefreshCategorySidebar(window, composed, visibleSlots, used, total)

    local buttonIndex = 1
    local offsetY = 0
    local usedHeaders = 0
    local headerIndex = 1
    local pad = KT_GRID_PADDING
    local _, pitch, px = self:GetSlotSize()
    local renderedAny = false
    local pendingDivider = false
    local selectedSource = self.selectedCategorySource

    -- Sections ("EQUIPMENT", "CRAFTING", etc.) are metadata in the display order and
    -- can exist even when no category under them has results. Hide those empty
    -- section headers to avoid showing a bunch of blank titles.
    local sectionHasItems = {}
    for _, d in ipairs(composed.details or {}) do
        if d.type == "category" then
            local group = d.results or {}
            if #group > 0 and (not selectedSource or d.source == selectedSource) and type(d.section) == "table" then
                for _, sec in ipairs(d.section) do
                    sectionHasItems[sec] = true
                end
            end
        end
    end

    local function ApplyPendingDivider()
        if renderedAny and pendingDivider then
            offsetY = offsetY + KT_BAGS_DIVIDER_GAP
        end
        pendingDivider = false
    end

    local detailIndex = composed.start or 1
    while detailIndex do
        local details = composed.details[detailIndex]
        if not details then
            break
        end
        if details.type == "divider" then
            -- Only apply divider spacing if we actually render something after it.
            pendingDivider = true
        elseif details.type == "section" then
            if not selectedSource and (not details.source or sectionHasItems[details.source]) then
                ApplyPendingDivider()
                local header = self.categoryHeaders[headerIndex]
                if not header then
                    header = window.KT_Grid:CreateFontString(nil, "OVERLAY")
                    header:SetFont(KT_DEFAULT_FONT, KT_BAGS_SECTION_FONT, "OUTLINE")
                    do
                        local ar, ag, ab = KT_Bags_GetAccentTextColor(0.96, 0.12)
                        header:SetTextColor(ar, ag, ab, 0.92)
                    end
                    self.categoryHeaders[headerIndex] = header
                else
                    local ar, ag, ab = KT_Bags_GetAccentTextColor(0.96, 0.12)
                    header:SetTextColor(ar, ag, ab, 0.92)
                end
                header:SetFont(KT_DEFAULT_FONT, self:ScaledFont(KT_BAGS_SECTION_FONT), "OUTLINE")
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", window.KT_Grid, "TOPLEFT", pad, -(offsetY + pad))
                header:SetText(details.label or "")
                header:Show()
                self:PlaceCategoryHeaderLine(window, headerIndex, header, pad, offsetY, 0.12)
                offsetY = offsetY + math.max(14, self:ScaledFont(KT_BAGS_SECTION_FONT) + 3)
                headerIndex = headerIndex + 1
                usedHeaders = usedHeaders + 1
                renderedAny = true
            end
        elseif details.type == "category" then
            local group = details.results or {}
            if #group > 0 and (not selectedSource or details.source == selectedSource) then
                ApplyPendingDivider()
                if details.emptySlots then
                    sort(group, function(a, b)
                        if a.bagID ~= b.bagID then
                            return a.bagID < b.bagID
                        end
                        return a.slotID < b.slotID
                    end)
                else
                    sort(group, function(a, b)
                        return (a.itemName or a.itemLink or "") < (b.itemName or b.itemLink or "")
                    end)
                end

                local header = self.categoryHeaders[headerIndex]
                if not header then
                    header = window.KT_Grid:CreateFontString(nil, "OVERLAY")
                    header:SetFont(KT_DEFAULT_FONT, KT_BAGS_CATEGORY_FONT, "OUTLINE")
                    do
                        local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
                        header:SetTextColor(ar, ag, ab, 1)
                    end
                    self.categoryHeaders[headerIndex] = header
                else
                    local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
                    header:SetTextColor(ar, ag, ab, 1)
                end
                header:SetFont(KT_DEFAULT_FONT, self:ScaledFont(KT_BAGS_CATEGORY_FONT), "OUTLINE")
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", window.KT_Grid, "TOPLEFT", pad, -(offsetY + pad))
                header:SetText(details.label or "")
                header:Show()
                self:PlaceCategoryHeaderLine(window, headerIndex, header, pad, offsetY, 0.24)
                offsetY = offsetY + self:GetCategoryHeaderStep()

                for groupIndex, slotData in ipairs(group) do
                    local button = self:EnsureItemButton(buttonIndex)
                    local anchor = button.KT_Holder or button
                    local row = math.floor((groupIndex - 1) / columns)
                    local column = (groupIndex - 1) % columns
                    anchor:ClearAllPoints()
                    anchor:SetPoint(
                        "TOPLEFT",
                        window.KT_Grid,
                        "TOPLEFT",
                        Mod.Snap(pad, px) + (column * pitch),
                        -(Mod.Snap(offsetY + pad, px) + (row * pitch))
                    )
                    anchor:Show()
                    button:Show()
                    self:UpdateItemButton(button, slotData)
                    buttonIndex = buttonIndex + 1
                end

                offsetY = offsetY + (math.ceil(#group / columns) * pitch) + KT_BAGS_GROUP_GAP
                headerIndex = headerIndex + 1
                usedHeaders = usedHeaders + 1
                renderedAny = true
            end
        end
        detailIndex = details.next
    end

    for index = 1, #self.categoryHeaders do
        if index > usedHeaders then
            self.categoryHeaders[index]:Hide()
        end
    end
    for index = 1, #(self.categoryHeaderLines or {}) do
        if index > usedHeaders then
            self.categoryHeaderLines[index]:Hide()
        end
    end

    self:FinalizeBagLayout(window, visibleSlots, columns, gridWidth, buttonIndex, offsetY, used, free, total, true)
end

function Mod:RenderFallbackCategoryLayout(window, visibleSlots, columns, gridWidth, used, free, total)
    self:RefreshCategorySidebar(window, nil, visibleSlots, used, total)

    local buttonIndex = 1
    local offsetY = 0
    local usedHeaders = 0
    local pad = KT_GRID_PADDING
    local _, pitch, px = self:GetSlotSize()

    sort(visibleSlots, function(a, b)
        local aCategory = self:GetSlotCategory(a)
        local bCategory = self:GetSlotCategory(b)
        if aCategory ~= bCategory then
            return aCategory < bCategory
        end
        return (a.itemName or a.itemLink or "") < (b.itemName or b.itemLink or "")
    end)

    local grouped = {}
    for _, key in ipairs(BAG_CATEGORY_ORDER) do
        grouped[key] = {}
    end
    for _, slotData in ipairs(visibleSlots) do
        local category = self:GetSlotCategory(slotData)
        grouped[category] = grouped[category] or {}
        tinsert(grouped[category], slotData)
    end

    local headerIndex = 1
    for _, category in ipairs(BAG_CATEGORY_ORDER) do
        local group = grouped[category]
        if group and #group > 0 then
            local header = self.categoryHeaders[headerIndex]
            if not header then
                header = window.KT_Grid:CreateFontString(nil, "OVERLAY")
                header:SetFont(KT_DEFAULT_FONT, KT_BAGS_CATEGORY_FONT, "OUTLINE")
                do
                    local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
                    header:SetTextColor(ar, ag, ab, 1)
                end
                self.categoryHeaders[headerIndex] = header
            end
            do
                local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
                header:SetTextColor(ar, ag, ab, 1)
            end
            header:SetFont(KT_DEFAULT_FONT, self:ScaledFont(KT_BAGS_CATEGORY_FONT), "OUTLINE")
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", window.KT_Grid, "TOPLEFT", pad, -(offsetY + pad))
            header:SetText(category)
            header:Show()
            self:PlaceCategoryHeaderLine(window, headerIndex, header, pad, offsetY, 0.24)
            offsetY = offsetY + self:GetCategoryHeaderStep()

            for groupIndex, slotData in ipairs(group) do
                local button = self:EnsureItemButton(buttonIndex)
                local anchor = button.KT_Holder or button
                local row = math.floor((groupIndex - 1) / columns)
                local column = (groupIndex - 1) % columns
                anchor:ClearAllPoints()
                    anchor:SetPoint(
                        "TOPLEFT",
                        window.KT_Grid,
                        "TOPLEFT",
                        Mod.Snap(pad, px) + (column * pitch),
                        -(Mod.Snap(offsetY + pad, px) + (row * pitch))
                    )
                anchor:Show()
                button:Show()
                self:UpdateItemButton(button, slotData)
                buttonIndex = buttonIndex + 1
            end

            offsetY = offsetY + (math.ceil(#group / columns) * pitch) + KT_BAGS_GROUP_GAP
            headerIndex = headerIndex + 1
            usedHeaders = usedHeaders + 1
        end
    end

    for index = 1, #self.categoryHeaders do
        if index > usedHeaders then
            self.categoryHeaders[index]:Hide()
        end
    end
    for index = 1, #(self.categoryHeaderLines or {}) do
        if index > usedHeaders then
            self.categoryHeaderLines[index]:Hide()
        end
    end

    self:FinalizeBagLayout(window, visibleSlots, columns, gridWidth, buttonIndex, offsetY, used, free, total, true)
end

function Mod:EnsureCategoryHeader(window, index)
    local header = self.categoryHeaders[index]
    if not header then
        header = window.KT_Grid:CreateFontString(nil, "OVERLAY")
        self.categoryHeaders[index] = header
    end
    local ar, ag, ab = KT_Bags_GetAccentTextColor(1, 0.22)
    header:SetTextColor(ar, ag, ab, 1)
    header:SetFont(KT_DEFAULT_FONT, self:ScaledFont(KT_BAGS_CATEGORY_FONT), "OUTLINE")
    return header
end

--- Height a category title takes above its items, at the chosen text size.
-- @return number
function Mod:GetCategoryHeaderStep()
    return math.max(16, self:ScaledFont(KT_BAGS_CATEGORY_FONT) + 4)
end

--- OneBag view: every slot, empty ones included, in bag order. Regular
-- bags share a "Main Bags (used / total)" section and the
-- reagent bag or a profession / ammo bag gets one of its own. While a search
-- is active only the matches are shown, without sections.
function Mod:RenderCompactLayout(window, visibleSlots, columns, gridWidth, used, free, total, composed, sidebarSlots)
    self:RefreshCategorySidebar(window, composed, sidebarSlots or visibleSlots, used, total)

    local pad = KT_GRID_PADDING
    local _, pitch, px = self:GetSlotSize()
    local buttonIndex = 1
    local offsetY = 0
    local usedHeaders = 0

    local sections
    if self:ShouldShowCompactEmptySlots() then
        sections = self:BuildBagSections(visibleSlots)
    else
        sections = { { slots = visibleSlots } }
    end

    for _, section in ipairs(sections) do
        if section.label then
            usedHeaders = usedHeaders + 1
            local header = self:EnsureCategoryHeader(window, usedHeaders)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", window.KT_Grid, "TOPLEFT", pad, -(offsetY + pad))
            header:SetText(section.label)
            header:Show()
            self:PlaceCategoryHeaderLine(window, usedHeaders, header, pad, offsetY, 0.24)
            offsetY = offsetY + self:GetCategoryHeaderStep()
        end

        for index, slotData in ipairs(section.slots) do
            local button = self:EnsureItemButton(buttonIndex)
            local anchor = button.KT_Holder or button
            local row = math.floor((index - 1) / columns)
            local column = (index - 1) % columns
            anchor:ClearAllPoints()
            anchor:SetPoint(
                "TOPLEFT",
                window.KT_Grid,
                "TOPLEFT",
                Mod.Snap(pad, px) + (column * pitch),
                -(Mod.Snap(offsetY + pad, px) + (row * pitch))
            )
            anchor:Show()
            button:Show()
            self:UpdateItemButton(button, slotData)
            buttonIndex = buttonIndex + 1
        end

        offsetY = offsetY + (math.ceil(#section.slots / columns) * pitch)
        if section.label then
            offsetY = offsetY + KT_BAGS_GROUP_GAP
        end
    end

    for index = usedHeaders + 1, #self.categoryHeaders do
        self.categoryHeaders[index]:Hide()
    end
    for index = usedHeaders + 1, #(self.categoryHeaderLines or {}) do
        self.categoryHeaderLines[index]:Hide()
    end

    self:FinalizeBagLayout(window, visibleSlots, columns, gridWidth, buttonIndex, offsetY, used, free, total, false)
end

--- Put the real free slots in the "Free Slots" category, so the category
-- view shows how much room is left (and they accept dropped items).
local function KT_Bags_FillFreeSlotCategory(composed, emptySlots)
    if not (composed and composed.details) then
        return
    end
    for _, details in ipairs(composed.details) do
        if details.type == "category" and details.emptySlots then
            local results = {}
            for index, slotData in ipairs(emptySlots) do
                results[index] = slotData
            end
            details.results = results
        end
    end
end

--- Whether the item buttons are protected, so they cannot be moved, shown or hidden in combat. Before any button
-- exists this is unknown, and taken as protected.
-- @return boolean
function Mod:AreItemButtonsProtected()
    local button = self.itemButtons and self.itemButtons[1]
    if not (button and button.IsProtected) then
        return true
    end
    return button:IsProtected() and true or false
end

--- Refresh the native backpack grid from live container contents.
-- @return nil
function Mod:RefreshBagSlots()
    -- The item buttons are Blizzard's protected container templates: re-sizing,
    -- re-anchoring or showing/hiding them during combat lockdown raises
    -- ADDON_ACTION_BLOCKED (seen when using a potion from the bags in combat).
    -- Defer the rebuild until combat ends.
    if InCombatLockdown and InCombatLockdown() and self:AreItemButtonsProtected() then
        self.bagRefreshPending = true
        return
    end
    self.bagRefreshPending = nil
    self:ClearSearchDim()
    local window = self:CreateNativeWindow()
    local isCompact = self.db.viewMode == "compact"
    self:ApplyNativeViewLayout(window, isCompact)
    local slots, used, free, total = self:CollectBagSlots()
    local selectedBagID = self.selectedBagID
    if selectedBagID then
        used, free, total = 0, 0, 0
        for _, slotData in ipairs(slots) do
            if slotData.bagID == selectedBagID then
                total = total + 1
                if slotData.itemInfo or slotData.itemLink then
                    used = used + 1
                else
                    free = free + 1
                end
            end
        end
    end
    self.categoryLayoutRequestID = (self.categoryLayoutRequestID or 0) + 1

    -- Columns come from the options, fewer when the screen has no room for
    -- them, and the window width follows them.
    self:ApplyWindowScale(window)
    local _, columns = self:GetWindowFit()
    local gridWidth = self:GetGridWidth(columns)
    window:SetWidth(self:GetWindowWidth())

    self.categoryHeaders = self.categoryHeaders or {}

    local searching = self.searchText ~= nil and self.searchText ~= ""
    local visibleSlots, itemSlots, emptySlots = {}, {}, {}
    for _, slotData in ipairs(slots) do
        if not selectedBagID or slotData.bagID == selectedBagID then
            if slotData.itemInfo ~= nil or slotData.itemLink ~= nil then
                if self:SlotMatchesSearch(slotData) then
                    itemSlots[#itemSlots + 1] = slotData
                end
            elseif not searching then
                emptySlots[#emptySlots + 1] = slotData
            end
            if self:ShouldDisplaySlot(slotData) then
                tinsert(visibleSlots, slotData)
            end
        end
    end

    if self.selectedSpecialView == "watched" then
        local watchedSlots = {}
        for _, slotData in ipairs(visibleSlots) do
            if self:IsWatchedItem(slotData.itemLink) then
                watchedSlots[#watchedSlots + 1] = slotData
            end
        end
        visibleSlots = watchedSlots
        emptySlots = {}
    end

    self:RefreshBackgroundDropTarget()

    if not isCompact then
        local composed = self:BuildCategoryLayout(visibleSlots)
        if composed then
            KT_Bags_ApplyCategorySearches(composed, visibleSlots)
            KT_Bags_FillFreeSlotCategory(composed, emptySlots)
            self:RenderCategoryLayout(window, composed, visibleSlots, columns, gridWidth, used, free, total)
        else
            self:RenderFallbackCategoryLayout(window, visibleSlots, columns, gridWidth, used, free, total)
        end
    else
        -- The sidebar keeps listing the categories while OneBag is open.
        local composed = self:BuildCategoryLayout(itemSlots)
        if composed then
            KT_Bags_ApplyCategorySearches(composed, itemSlots)
            KT_Bags_FillFreeSlotCategory(composed, emptySlots)
        end
        self:RenderCompactLayout(window, visibleSlots, columns, gridWidth, used, free, total, composed, itemSlots)
    end
end

--- Save the window anchor in the slot Unlock Mode uses, so dragging the
-- header outside Unlock Mode also survives /reload.
-- @param window Frame|nil
-- @return nil
function Mod:SaveWindowPosition(window)
    window = window or _G.KT_BagsWindow
    if not (window and window.GetPoint and KT.db and KT.db.profile) then
        return
    end

    local ok, point, _, relativePoint, x, y = pcall(window.GetPoint, window, 1)
    if not ok or not point then
        return
    end

    local pos = {
        point = point,
        relativePoint = relativePoint or point,
        x = x or 0,
        y = y or 0,
        scale = self:GetWindowScale(),
    }
    local profile = KT.db.profile
    profile.editMode = profile.editMode or {}
    profile.editMode.frames = profile.editMode.frames or {}
    profile.editMode.frames[KT_BAGS_DB_KEY] = pos

    -- Save through Unlock Mode too: on Forever it keeps an account-wide copy
    -- of every position that wins over the profile on reload, so a drag saved
    -- only in the profile would snap back to the last Unlock Mode position.
    local unlockMode = KT.GetModule and KT:GetModule("UnlockMode", true)
    if unlockMode and unlockMode.SaveElementPosition then
        pcall(unlockMode.SaveElementPosition, unlockMode, KT_BAGS_DB_KEY, {
            point = pos.point,
            relativePoint = pos.relativePoint,
            x = pos.x,
            y = pos.y,
            scale = pos.scale,
        })
    end
end

--- Anchor the window at its saved position, if there is one.
-- @param window Frame|nil
-- @return nil
function Mod:ApplySavedWindowPosition(window)
    window = window or _G.KT_BagsWindow
    local saved = window
        and KT.db and KT.db.profile
        and KT.db.profile.editMode
        and KT.db.profile.editMode.frames
        and KT.db.profile.editMode.frames[KT_BAGS_DB_KEY]
    if not (saved and saved.point) then
        return
    end

    window:ClearAllPoints()
    window:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    self:AlignGridToPixels(window)
end

--- Register the native bags window with KullThranUI Unlock Mode.
-- @return nil
function Mod:RegisterWithUnlockMode()
    if self.unlockRegistered or not _G.KT_BagsWindow then
        return
    end

    KT.RegisterUnlockElement(KT_BAGS_DB_KEY, {
        label = "Bags",
        group = "Other",
        order = 121,
        -- Right-click > Open Configuration: without a page it fell back to the "Other" group, which has none.
        optionsPage = "bags",
        getFrame = function()
            return _G.KT_BagsWindow
        end,
        getSize = function()
            return _G.KT_BagsWindow:GetWidth(), _G.KT_BagsWindow:GetHeight()
        end,
        getScale = function()
            return _G.KT_BagsWindow:GetScale()
        end,
        loadPosition = function()
            local saved = KT.db.profile.editMode
                and KT.db.profile.editMode.frames
                and KT.db.profile.editMode.frames[KT_BAGS_DB_KEY]
            if saved and saved.point then
                return saved
            end
            return nil
        end,
        savePosition = function(_, pt, rpt, x, y)
            KT.db.profile.editMode = KT.db.profile.editMode or {}
            KT.db.profile.editMode.frames = KT.db.profile.editMode.frames or {}
            KT.db.profile.editMode.frames[KT_BAGS_DB_KEY] = {
                point = pt,
                relativePoint = rpt,
                x = x,
                y = y,
                scale = self:GetWindowScale(),
            }
        end,
        applyPosition = function()
            self:ApplySavedWindowPosition(_G.KT_BagsWindow)
        end,
        -- Kept in the bags options (Window Scale) so it survives a reload.
        setScale = function(_, scale)
            -- The size a small screen allows is not a choice of the player.
            local shown, _, _, limited = self:GetWindowFit()
            if limited and math.abs((tonumber(scale) or 1) - shown) < 0.002 then return end
            self.db.windowScale = math.max(KT_BAGS_WINDOW_SCALE_MIN, math.min(KT_BAGS_WINDOW_SCALE_MAX, tonumber(scale) or 1))
            self:ApplyWindowScale(_G.KT_BagsWindow)
            self:RefreshBagSlots()
        end,
        unlockClose = function()
            if _G.KT_BagsWindow and _G.KT_BagsWindow.Hide then
                _G.KT_BagsWindow:Hide()
            end
        end,
    })

    self.unlockRegistered = true
end

-- The player's backpack grouped the way the window shows it, for the options
-- live preview (Bags_Preview.lua): the same slots, categories and order as
-- RefreshBagSlots / RenderCategoryLayout. Returns nil when the bags are empty
-- or cannot be read. Items: { icon, count, quality, itemLevel, bagID, slotID }.
function Mod:GetPreviewContents()
    if not (C_Container and C_Container.GetContainerNumSlots) then
        return nil
    end
    local slots, used, free, total = self:CollectBagSlots()
    local itemSlots, emptySlots = {}, {}
    local watched = 0
    for _, slotData in ipairs(slots) do
        if slotData.itemInfo ~= nil or slotData.itemLink ~= nil then
            itemSlots[#itemSlots + 1] = slotData
            if self:IsWatchedItem(slotData.itemLink) then
                watched = watched + 1
            end
        else
            emptySlots[#emptySlots + 1] = slotData
        end
    end
    if #itemSlots == 0 then
        return nil
    end

    local function Item(slotData)
        local info = slotData.itemInfo
        local count = slotData.itemCount or 0
        return {
            info and info.iconFileID or nil,
            count > 1 and count or nil,
            quality = slotData.quality,
            itemLevel = slotData.itemLevel,
            isQuestItem = slotData.isQuestItem == true,
            bagID = slotData.bagID,
            slotID = slotData.slotID,
        }
    end

    local categories = {}
    local composed = self:BuildCategoryLayout(itemSlots)
    if composed and composed.details then
        KT_Bags_ApplyCategorySearches(composed, itemSlots)
        KT_Bags_FillFreeSlotCategory(composed, emptySlots)
        local index, guard = composed.start or 1, 0
        while index and composed.details[index] and guard < 200 do
            guard = guard + 1
            local details = composed.details[index]
            local group = details.type == "category" and details.results or nil
            if group and #group > 0 then
                if not details.emptySlots then
                    sort(group, function(a, b)
                        return (a.itemName or a.itemLink or "") < (b.itemName or b.itemLink or "")
                    end)
                end
                local items = {}
                for itemIndex, slotData in ipairs(group) do
                    items[itemIndex] = Item(slotData)
                end
                categories[#categories + 1] = {
                    label = details.label or "",
                    icon = self:GetCategoryIcon(details.source, details.icon),
                    items = items,
                }
            end
            index = details.next
        end
    end
    if #categories == 0 then
        local items = {}
        for itemIndex, slotData in ipairs(itemSlots) do
            items[itemIndex] = Item(slotData)
        end
        categories[1] = { label = LText("BAGS_BACKPACK", "Backpack"), icon = self:GetCategoryIcon("all"), items = items }
    end

    -- OneBag: every slot in bag order, the empty ones too.
    local all = {}
    for slotIndex, slotData in ipairs(slots) do
        all[slotIndex] = Item(slotData)
    end
    return { used = used, free = free, total = total, watched = watched, categories = categories, all = all }
end

-- The options live preview (Bags_Preview.lua) builds its miniature window with
-- the same sizes and helpers as the real one.
Mod.PreviewKit = {
    ApplyKuiSurface = KT_Bags_ApplyKuiSurface,
    ApplyAccentSurface = KT_Bags_ApplyAccentSurface,
    GetAccentColor = KT_Bags_GetAccentColor,
    GetAccentTextColor = KT_Bags_GetAccentTextColor,
    GetQualityColor = KT_Bags_GetQualityColor,
    FormatMoney = KT_Bags_FormatMoney,
    GetItemSize = function() return KT_Bags_GetConfiguredItemSize(Mod) end,
    FONT = KT_DEFAULT_FONT,
    ICON = KT_BAGS_ICON_TEXTURE,
    TOOLBAR_HEIGHT = KT_BAGS_TOOLBAR_HEIGHT,
    FOOTER_HEIGHT = KT_BAGS_FOOTER_HEIGHT,
    ITEM_SPACING = KT_ITEM_SPACING,
    -- Window chrome, so the preview is built at the window's own sizes.
    WINDOW_INSET = KT_BAGS_WINDOW_INSET,
    PANEL_GAP = KT_BAGS_PANEL_GAP,
    HEADER_HEIGHT = KT_BAGS_HEADER_HEIGHT,
    HEADER_BUTTON_SIZE = KT_BAGS_HEADER_BUTTON_SIZE,
    TOOL_BUTTON_SIZE = KT_BAGS_TOOL_BUTTON_SIZE,
    GRID_TITLE_HEIGHT = KT_BAGS_GRID_TITLE_HEIGHT,
    GRID_INSET = KT_BAGS_GRID_INSET,
    GRID_PADDING = KT_GRID_PADDING,
    SCROLL_LANE = KT_BAGS_SCROLL_LANE,
    SIDEBAR_LIST_TOP = KT_BAGS_SIDEBAR_LIST_TOP,
    CATEGORY_FONT = KT_BAGS_CATEGORY_FONT,
    GROUP_GAP = KT_BAGS_GROUP_GAP,
    GetToolbarHeight = function() return Mod:GetToolbarHeight() end,
    SetToolbarGlyph = KT_Bags_SetToolbarGlyph,
    CreateIconButton = KT_Bags_CreateIconButton,
    PaintIconButton = KT_Bags_PaintIconButton,
    Label = LText,
    SetIconTexture = KT_Bags_SetIconTexture,
    CATEGORY_ICONS = KT_BAGS_CATEGORY_ICONS,
    SIDEBAR_LARGE = KT_BAGS_SIDEBAR_LARGE,
    PaintQualityBorder = KT_Bags_PaintQualityBorder,
    IsReagentClass = KT_BAGS_MARKS.IsReagentClass,
    GetCategoryIcon = function(key) return Mod:GetCategoryIcon(key) end,
}
