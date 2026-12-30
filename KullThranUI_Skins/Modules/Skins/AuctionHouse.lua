local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
local S = KT:GetModule("Skins")
local _G = _G
local hooksecurefunc = hooksecurefunc
local pairs, ipairs = pairs, ipairs

-- == HELPERS ==
local function SkinCategoryButton(button)
    if not button or button.isSkinned then return end
    S:StripTextures(button)
    S:HandleButton(button)
    -- The rows touch: a backdrop outside the button put its bottom edge under
    -- the next row and its right edge on the list's clip. Keep it inside.
    button.backdrop:ClearAllPoints()
    button.backdrop:SetAllPoints(button)
    button.backdrop:SetBackdropColor(0.16, 0.16, 0.16, 1)
    button:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
    button:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.1)
    if button.Text then S:HandleFont(button.Text); button.Text:SetTextColor(1, 1, 1) end
    button.isSkinned = true
end

-- StripTextures removes Blizzard's SelectedTexture, so the chosen category/sub-category
-- has no mark any more. Draw our own from the list's selection (the same indices
-- AuctionHouseFilterButton_SetUp compares) and refresh it on every list update.
local function UpdateCategorySelection(list)
    local category, subCategory, subSubCategory = list:GetSelectedCategory()
    list.ScrollBox:ForEachFrame(function(button)
        local selected = (button.type == "category" and button.categoryIndex == category)
            or (button.type == "subCategory" and button.subCategoryIndex == subCategory)
            or (button.type == "subSubCategory" and button.subSubCategoryIndex == subSubCategory)
        if not button.ktSelected then
            button.ktSelected = button:CreateTexture(nil, "ARTWORK", nil, 2)
            button.ktSelected:SetTexture("Interface\\Buttons\\WHITE8x8")
            button.ktSelected:SetAllPoints(button)
        end
        local bc = S:GetAccentColor()
        button.ktSelected:SetVertexColor(bc[1], bc[2], bc[3], 0.3)
        button.ktSelected:SetShown(selected and true or false)
        if button.Text and button.Text.SetTextColor then
            if selected then button.Text:SetTextColor(bc[1], bc[2], bc[3]) else button.Text:SetTextColor(1, 1, 1) end
        end
    end)
end

local function SkinResultRow(row)
    if not row then return end
    if row.cells then
        for _, cell in ipairs(row.cells) do
            if cell.Icon then S:HandleIcon(cell.Icon); if cell.IconBorder then cell.IconBorder:Hide() end end
            if cell.Text then S:HandleFont(cell.Text); cell.Text:SetTextColor(1, 1, 1) end
        end
    end
    if row.HighlightTexture then row.HighlightTexture:SetTexture("Interface\\Buttons\\WHITE8x8"); row.HighlightTexture:SetVertexColor(1, 1, 1, 0.05) end
    if row.SelectedHighlight then
        row.SelectedHighlight:SetTexture("Interface\\Buttons\\WHITE8x8")
        -- Usar el color dinámico para el resaltado de selección de fila
        local bc = S:GetAccentColor()
        row.SelectedHighlight:SetVertexColor(bc[1], bc[2], bc[3], 0.2)
    end
end

-- Column headers (Price, Name, Available...). Blizzard builds them when a
-- table is laid out (RefreshScrollFrame), after the skin runs, and again for
-- each layout: skin the new ones every time. Their backdrop stays inside the
-- header (they touch each other) and the sort arrow is kept.
local function SkinListHeaders(list)
    local container = list and list.HeaderContainer
    if not container then return end
    S:StripTextures(container)
    for _, header in ipairs({ container:GetChildren() }) do
        if not header._ktHeaderSkinned and header.IsObjectType and header:IsObjectType("Button") then
            S:StripTextures(header)
            S:HandleButton(header)
            if header.backdrop then
                header.backdrop:ClearAllPoints()
                header.backdrop:SetAllPoints(header)
            end
            S:HandleFont(header)
            header._ktHeaderSkinned = true
        end
        if header.Arrow then header.Arrow:SetAlpha(1) end
    end
end

-- Every item list of the window (browse, commodities, item buy, auctions and
-- bids) shares the template: find them once and follow their layouts.
local function HookItemLists(frame, depth)
    if not frame or depth > 6 or (frame.IsForbidden and frame:IsForbidden()) then return end
    if frame.HeaderContainer and frame.RefreshScrollFrame and not frame._ktHeadersHooked then
        frame._ktHeadersHooked = true
        hooksecurefunc(frame, "RefreshScrollFrame", SkinListHeaders)
        SkinListHeaders(frame)
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        HookItemLists(child, depth + 1)
    end
end

-- Busca pestañas extra y fuerza el estilo
local function SkinExtraTabs(frame)
    local children = {frame:GetChildren()}
    for _, child in ipairs(children) do
        if child:IsObjectType("Button") and child:GetID() > 0 and not child.isSkinned then
            if child.Text or (child.GetFontString and child:GetFontString()) then
                S:HandleTab(child)
            end
        end
    end
end

-- Busca botones inferiores sueltos y fuerza el estilo y fuente
local function SkinBottomButtons(frame)
    local children = {frame:GetChildren()}
    for _, child in ipairs(children) do
        if child:IsObjectType("Button") and child:GetNumRegions() > 2 then
            local name = child:GetName()
            local textLabel = child:GetText()
            -- Si tiene texto o parece un botón de addon, skinéalo
            if textLabel or (name and (name:find("Auctionator") or name:find("Export") or name:find("Import") or name:find("Scan"))) then
                S:HandleButton(child)
            end
        end
    end
end

-- Buttons inside panels with a background of their own (the commodity Buy
-- button, the purchase dialog): the skin's backdrop sits one level below the
-- button, which is the panel's own level, so the panel's background covers
-- it and only the text shows. Lift those buttons above the panel.
local function LiftButtonBackdrops(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    local level = frame:GetFrameLevel()
    for _, child in ipairs({ frame:GetChildren() }) do
        if not (child.IsForbidden and child:IsForbidden()) then
            local backdrop = child.isSkinned and child.backdrop
            if backdrop and child:IsObjectType("Button") and backdrop:GetFrameLevel() <= level then
                child:SetFrameLevel(level + 2)
                -- Set after the button: raising it can carry its children along.
                backdrop:SetFrameLevel(level + 1)
            end
            LiftButtonBackdrops(child)
        end
    end
end

-- Buy, bid, buyout and post buttons, and the purchase dialog's buttons.
local function SkinActionButtons(AH)
    local function get(...)
        local node = AH
        for i = 1, select("#", ...) do
            node = node and node[select(i, ...)]
        end
        return node
    end
    for _, path in ipairs({
        { "CommoditiesBuyFrame", "BuyDisplay", "BuyButton" },
        { "ItemBuyFrame", "BuyoutFrame", "BuyoutButton" },
        { "ItemBuyFrame", "BidFrame", "BidButton" },
        { "CommoditiesSellFrame", "PostButton" },
        { "BuyDialog", "BuyNowButton" },
        { "BuyDialog", "CancelButton" },
        { "BuyDialog", "OkayButton" },
    }) do
        local button = get(unpack(path))
        if button then S:HandleButton(button) end
    end
    LiftButtonBackdrops(AH)
    -- Panel buttons skinned on a later show are lifted then too.
    local function lift() LiftButtonBackdrops(AH) end
    AH:HookScript("OnShow", lift)
    for _, key in ipairs({ "CommoditiesBuyFrame", "ItemBuyFrame", "ItemSellFrame", "CommoditiesSellFrame", "BuyDialog" }) do
        local panel = AH[key]
        if panel and panel.HookScript then panel:HookScript("OnShow", lift) end
    end
end

-- == CARGA PRINCIPAL ==
S:RegisterWindow("auctionhouse", { addon = "Blizzard_AuctionHouseUI", name = "Blizzard_AuctionHouseUI", label = "Auction House", apply = function()
    if not S:IsWindowEnabled("auctionhouse") then return end
    
    local AH = _G.AuctionHouseFrame
    S:StripTextures(AH)
    -- ESTE ES EL ÚNICO QUE LLEVARÁ EL COLOR DINÁMICO
    S:CreateBackdrop(AH) 
    if AH.backdrop then
        S:RegisterBlizzardWindowBackground(AH.backdrop)
        -- The window border follows the Visual Style like the other windows.
        S:RegisterBlizzardWindowBorder(AH.backdrop, function(border, enabled, color)
            border:SetBackdropBorderColor(color[1], color[2], color[3], enabled and (color[4] or 1) or 0)
        end)
    end
    if AH.CloseButton then S:HandleCloseButton(AH.CloseButton) end
    if AH.PortraitContainer then AH.PortraitContainer:SetAlpha(0) end
    
    -- Barra Superior (Botones y EditBox ya se ponen negros por el motor Skins.lua)
    S:HandlePanelButtons(AH)
    SkinActionButtons(AH)
    S:HandleButton(AH.SearchBar.SearchButton)
    -- A filter dropdown (WowStyle1FilterDropdownTemplate), not a plain button.
    S:HandleDropDownBox(AH.SearchBar.FilterButton)
    S:HandleButton(AH.SearchBar.FavoritesSearchButton)
    if AH.SearchBar.FavoritesSearchButton.Icon then
        AH.SearchBar.FavoritesSearchButton.Icon:SetAlpha(1)
    end
    S:HandleEditBox(AH.SearchBar.SearchBox)
    
    -- Categorías (Contenedor interno -> borde negro)
    local Categories = AH.CategoriesList
    S:StripTextures(Categories)
    S:CreateBackdrop(Categories)
    Categories.backdrop:SetBackdropBorderColor(0, 0, 0, 1) -- FORZAR NEGRO
    S:HandleScrollBar(Categories.ScrollBar)
    if Categories.ScrollBox then
        hooksecurefunc(Categories.ScrollBox, "Update", function(self)
            if not self:GetView() then return end
            self:ForEachFrame(SkinCategoryButton)
            UpdateCategorySelection(Categories)
        end)
    end
    
    -- Resultados (Contenedor interno -> borde negro)
    if AH.BrowseResultsFrame then
        local Browse = AH.BrowseResultsFrame
        local ItemList = Browse.ItemList
        S:StripTextures(ItemList)
        S:CreateBackdrop(ItemList)
        ItemList.backdrop:SetBackdropBorderColor(0, 0, 0, 1) -- FORZAR NEGRO
        S:HandleScrollBar(ItemList.ScrollBar)
        if ItemList.ScrollBox then
            hooksecurefunc(ItemList.ScrollBox, "Update", function(self) if not self:GetView() then return end self:ForEachFrame(SkinResultRow) end)
        end
    end
    
    HookItemLists(AH, 0)

    -- Pestañas de Blizzard
    if AH.Tabs then
        for _, tab in ipairs(AH.Tabs) do
            S:HandleTab(tab)
        end
    end
    
    -- Hook para pestañas y botones de Auctionator/Addons
    C_Timer.After(0.1, function()
        SkinExtraTabs(AH)
        SkinBottomButtons(AH)
    end)
    hooksecurefunc(AH, "SetPoint", function() SkinExtraTabs(AH) end)

    -- Paneles de Venta
    if AH.ItemSellFrame then
        S:HandleButton(AH.ItemSellFrame.PostButton)
        S:HandleButton(AH.ItemSellFrame.QuantityInput.MaxButton)
        S:HandleEditBox(AH.ItemSellFrame.QuantityInput.InputBox)
        if AH.ItemSellFrame.PriceInput then
            S:HandleEditBox(AH.ItemSellFrame.PriceInput.MoneyInputFrame.GoldBox)
            S:HandleEditBox(AH.ItemSellFrame.PriceInput.MoneyInputFrame.SilverBox)
        end
        if AH.ItemSellFrame.ItemDisplay then
            S:StripTextures(AH.ItemSellFrame.ItemDisplay)
            S:CreateBackdrop(AH.ItemSellFrame.ItemDisplay)
            AH.ItemSellFrame.ItemDisplay.backdrop:SetBackdropBorderColor(0, 0, 0, 1) -- FORZAR NEGRO
            if AH.ItemSellFrame.ItemDisplay.ItemButton then
                S:StripTextures(AH.ItemSellFrame.ItemDisplay.ItemButton)
                S:HandleIcon(AH.ItemSellFrame.ItemDisplay.ItemButton.Icon)
                if AH.ItemSellFrame.ItemDisplay.ItemButton.Icon then AH.ItemSellFrame.ItemDisplay.ItemButton.Icon:SetAlpha(1) end
            end
        end
    end

    -- Limpieza final
    local framesToKill = { AH.MoneyFrameBorder, AH.MoneyFrameInset, AH.BotLeftCorner, AH.BotRightCorner, AH.BottomBorder, AH.LeftBorder, AH.RightBorder, AH.NineSlice, AH.Border, AH.Portrait, AH.PortraitFrame }
    for _, frame in ipairs(framesToKill) do if frame then S:Kill(frame) end end
end })
