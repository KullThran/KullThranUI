-- Aura Reminders options: the four reminder pages (Control Center, Group Readiness, Class Upkeep, Consumable Loadout)
-- and the controls they share: toggle grid, inline icon buttons, disabled covers, button hover fade.
-- Keeps every behaviour the specification flags as a suspected bug. The client comes only through Setup's ctx.

local _, ns = ...
local KT = ns.KT or (LibStub and LibStub("AceAddon-3.0"):GetAddon("KullThranUI", true))
if not KT then return end

local BUNDLED_FONT = "Interface\\AddOns\\KullThranUI\\Libraries\\font\\AAA_ITC_Avant_Garde.ttf"
local ROW_HEIGHT = 50
local DROPDOWN_PAD, DROPDOWN_LABEL_GAP, DROPDOWN_MIN_BOX = 12, 8, 110
local GLOW_SWATCH_ROOM = 32
local CARD_BOTTOM_PAD = 8

local M = {}
ns.AuraRemindersPageReminders = M

-- Set by Setup.
local S, P, client, inset

-----------------------------------------------------------------------------------------------------------------------
-- Shared controls
-----------------------------------------------------------------------------------------------------------------------

-- Fades through a per-button progress; the OnUpdate lives only while the progress is moving.
local function AttachHoverFade(button, apply)
    local progress, direction = 0, 1
    local function step(self, elapsed)
        progress = progress + direction * elapsed / 0.1
        if progress >= 1 then
            progress = 1
            self:SetScript("OnUpdate", nil)
        elseif progress <= 0 then
            progress = 0
            self:SetScript("OnUpdate", nil)
        end
        apply(progress)
    end
    button:SetScript("OnEnter", function(self)
        direction = 1
        self:SetScript("OnUpdate", step)
    end)
    button:SetScript("OnLeave", function(self)
        direction = -1
        self:SetScript("OnUpdate", step)
    end)
end

-- The region's leftmost inline control: the last one placed on it, otherwise its core control.
local function leftmostOf(inline, region)
    return inline[region] or region._control
end

-- Small icon button beside the region's inline controls. `inline` remembers the leftmost per region for one page build.
local function addInlineButton(inline, region, action, icon)
    local button = CreateFrame("Button", nil, region)
    button:SetSize(26, 26)
    button:SetFrameLevel(region:GetFrameLevel() + 5)
    button:SetAlpha(0.4)
    button:SetPoint("RIGHT", leftmostOf(inline, region), "LEFT", -8, 0)
    inline[region] = button

    local tex = button:CreateTexture(nil, "OVERLAY")
    tex:SetPoint("CENTER")
    if not icon or icon == KT.KUI_SettingsCogGlyph then
        tex:SetSize(16, 12)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tex:SetTexture(KT.KUI_SettingsCogGlyph)
    else
        tex:SetSize(16, 16)
        tex:SetTexture(icon)
    end

    button:SetScript("OnEnter", function(self) self:SetAlpha(0.7) end)
    button:SetScript("OnLeave", function(self) self:SetAlpha(0.4) end)
    button:SetScript("OnClick", function(self) action(self) end)
    return button
end

-- Mouse-taking cover over a control. Returns the check, which callers run at build and register.
local function addCover(control, reason, test, callback)
    local cover = CreateFrame("Frame", nil, control)
    cover:SetAllPoints(control)
    cover:SetFrameLevel(control:GetFrameLevel() + 10)
    cover:EnableMouse(true)
    cover:SetScript("OnEnter", function() KT.ShowWidgetTooltip(control, KT.DisabledTooltip(reason)) end)
    cover:SetScript("OnLeave", function() KT.HideWidgetTooltip() end)
    return function()
        local blocked = not not test()
        cover:SetShown(blocked)
        if callback then
            callback(blocked)
        else
            control:SetAlpha(blocked and 0.3 or 1)
        end
    end
end

-- Tooltip of a whole row half: over its label and free space, and over a toggle's switch.
local function addTooltip(control, text)
    if not control or not text then return end
    control:EnableMouse(true)
    control:HookScript("OnEnter", function() KT.ShowWidgetTooltip(control, text) end)
    control:HookScript("OnLeave", function() KT.HideWidgetTooltip() end)
end

-- One cell. Creation order inside it makes the hit area take the clicks.
local function buildCell(row, column, colW, item)
    local cell = CreateFrame("Frame", nil, row)
    cell:SetSize(colW, ROW_HEIGHT)
    cell:SetPoint("TOPLEFT", row, "TOPLEFT", column * colW, 0)

    local r, g, b = 1, 1, 1
    local classColor = item.token and RAID_CLASS_COLORS[item.token]
    if classColor then r, g, b = classColor.r, classColor.g, classColor.b end
    local label = KT.MakeFont(cell, 12, nil, r, g, b)
    label:SetPoint("LEFT", cell, "LEFT", 20, 0)
    label:SetPoint("RIGHT", cell, "RIGHT", -50, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    label:SetMaxLines(1)
    label:SetText(item.label)

    local box = CreateFrame("Frame", nil, cell)
    box:SetSize(18, 18)
    box:SetPoint("RIGHT", cell, "RIGHT", -20, 0)
    local fill = box:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.12, 0.12, 0.14, 1)
    P.NoSnap(fill)
    local border = KT:AddBorder(box, 0.25, 0.25, 0.28, 0.6)
    local mark = box:CreateTexture(nil, "ARTWORK")
    mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    local accent = KT.KUI_ACCENT
    mark:SetColorTexture(accent.r, accent.g, accent.b, 1)
    P.NoSnap(mark)

    local function paint()
        local on = item.read()
        mark:SetShown(not not on)
        label:SetAlpha(on and 1 or 0.5)
        if on then
            local a = KT.KUI_ACCENT
            border:SetColor(a.r, a.g, a.b, 0.15)
        else
            border:SetColor(0.25, 0.25, 0.28, 0.6)
        end
    end
    paint()

    local hit = CreateFrame("Button", nil, cell)
    hit:SetAllPoints(cell)
    hit:SetFrameLevel(cell:GetFrameLevel() + 2)
    hit:SetScript("OnEnter", function()
        if not item.read() then label:SetAlpha(0.8) end
    end)
    hit:SetScript("OnLeave", function()
        if not item.read() then label:SetAlpha(0.5) end
    end)
    hit:SetScript("OnClick", function()
        item.write(not item.read())
        paint()
        P.RefreshAll()
        P.RebuildHeader()
    end)

    KT.RegisterWidgetRefresh(paint)
    return cell
end

-- Stretches the page's open section card down to a grid row, the way the core's own rows do. Without it a section made
-- only of grids kept its card, and the title in it, hidden.
local function joinCard(page, row)
    local card = page._ktCard
    if not card then return end
    card:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", (card._ktLeft or 4) - inset, -CARD_BOTTOM_PAD)
    card._ktLastRow, card._ktLastRowX = row, inset
    card:Show()
end

-- Four columns, three when the settings column is too narrow for a name beside its box.
local function gridColumns(width)
    return width >= 640 and 4 or 3
end

-- Grid on the page at y. Remembers each keyed cell in `cells`. Returns the height used.
local function buildGrid(page, y, items, cells)
    local count = #items
    if count == 0 then return 0 end

    local width = page:GetWidth() - 2 * inset
    local COLUMNS = gridColumns(width)
    local colW = math.floor(width / COLUMNS)
    local rows = math.ceil(count / COLUMNS)
    local PP = KT.PP
    local index, lastRow = 0, nil
    for rowIndex = 0, rows - 1 do
        local row = CreateFrame("Frame", nil, page)
        PP.Size(row, width, ROW_HEIGHT)
        PP.Point(row, "TOPLEFT", page, "TOPLEFT", inset, y - rowIndex * ROW_HEIGHT)
        KT.RowBg(row, page)
        for i = 1, COLUMNS - 1 do
            local line = row:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(1, 1, 1, 0.06)
            P.NoSnap(line)
            if KT and KT.Pixel then KT.Pixel:SetWidth(line, 1) else line:SetWidth(1) end
            PP.Point(line, "TOP", row, "TOPLEFT", i * colW, 0)
            PP.Point(line, "BOTTOM", row, "BOTTOMLEFT", i * colW, 0)
        end
        for column = 0, COLUMNS - 1 do
            index = index + 1
            local item = items[index]
            if not item then break end
            local cell = buildCell(row, column, colW, item)
            if item.key then
                cells[#cells + 1] = { key = item.key, cell = cell }
            end
        end
        lastRow = row
    end
    joinCard(page, lastRow)
    return rows * ROW_HEIGHT
end

-- The client's own name of the entry's spell, so it is in the player's language. A group of spells that replace each
-- other is called by the group's name, unless that is the name of its first spell.
local function entryName(entry)
    local members = entry.members
    if members and #members > 1 and members[1].name ~= entry.name then return S.LText(entry.name) end
    local lookup = C_Spell and C_Spell.GetSpellName
    local name = lookup and entry.castSpell and lookup(entry.castSpell)
    if name and name ~= "" then return name end
    return S.LText(entry.name)
end

-- Adds a catalogue's entries as grid items over the `enabled` table of a section. A nil catalogue is an empty one.
local function addCatalogue(items, catalogue, sectionName, token)
    if not catalogue then return end
    for _, entry in ipairs(catalogue) do
        local key = entry.key
        items[#items + 1] = {
            label = entryName(entry),
            token = token or entry.class,
            key = key,
            read = function() return P.IsOn(P.Section(sectionName), key) end,
            write = function(value)
                local section = P.Section(sectionName, true)
                if not section then return end
                if type(section.enabled) ~= "table" then section.enabled = {} end
                section.enabled[key] = value
            end,
        }
    end
end

-- A catalogue of several classes: the player's own entries first, each part under its caption. Returns the height used.
local function buildClassGrids(page, y, catalogue, sectionName, cells)
    local W = KT.Widgets
    local _, class = UnitClass("player")
    local own, others = {}, {}
    for _, entry in ipairs(catalogue or {}) do
        local part = entry.class == class and own or others
        part[#part + 1] = entry
    end
    local top = y
    local function build(part, caption)
        if #part == 0 then return end
        local _, h = W:Label(page, caption, y)
        y = y - h
        local items = {}
        addCatalogue(items, part, sectionName)
        y = y - buildGrid(page, y, items, cells)
    end
    build(own, S.LText("Your Class"))
    build(others, S.LText("Other Classes"))
    return top - y
end

-- This panel's columns are narrow for the shared dropdown's fixed box: the label takes the room it needs, the box what
-- is left, and a label that still does not fit goes to two lines. `reserve` keeps room for a control between them.
local function fitDropdown(control, reserve)
    local box, label = control and control._boxKT, control and control._labelKT
    if not box or not label then return end
    local room = control:GetWidth() - 2 * DROPDOWN_PAD - DROPDOWN_LABEL_GAP - (reserve or 0)
    local wanted = math.ceil(label:GetStringWidth()) + 2
    local labelW = math.min(wanted, room - DROPDOWN_MIN_BOX)
    box:SetWidth(math.min(box:GetWidth(), room - labelW))
    label:SetWidth(labelW)
    if wanted > labelW then
        label:SetWordWrap(true)
        label:SetMaxLines(2)
    end
end

local function fitRowDropdowns(row, leftReserve)
    fitDropdown(row._leftRegion._control, leftReserve)
    fitDropdown(row._rightRegion._control)
end

-- Empties the shared mapping table in place and returns it.
local function resetMappings()
    local mappings = P.ClickMappings
    wipe(mappings)
    return mappings
end

local function mapCells(mappings, cells)
    for _, e in ipairs(cells) do
        mappings["item:" .. e.key] = { section = e.cell, target = e.cell }
    end
end

-- A toggle entry over a plain field of a section; writes then refreshes. opts: default (value of a missing field),
-- tooltip, cover = { reason, test }, after.
local function fieldToggle(text, sectionName, key, opts)
    opts = opts or {}
    return {
        type = "toggle",
        text = text,
        tooltip = opts.tooltip,
        cover = opts.cover,
        getValue = function() return P.Setting(sectionName, key, opts.default) end,
        setValue = function(value)
            if not P.SetSetting(sectionName, key, value) then return end
            P.RefreshAll()
            if opts.after then opts.after() end
        end,
    }
end

-- The kinds of instance a section is shown in, as one box with a list of ticks. A kind never saved counts as ticked.
local function whereToShow(sectionName)
    local choices
    if client == "retail" then
        choices = {
            { key = "raid", label = S.LText("Raids") },
            { key = "mythic", label = S.LText("Mythic Dungeons and Keystones") },
            { key = "dungeon", label = S.LText("Other Dungeons") },
            { key = "scenario", label = S.LText("Scenarios and Delves") },
        }
    else
        choices = {
            { key = "raid", label = S.LText("Raids") },
            { key = "dungeon", label = S.LText("Dungeons") },
        }
    end
    return {
        type = "checklist",
        text = S.LText("Where to Show"),
        tooltip = S.LText("Kinds of instance in which these reminders appear."),
        choices = choices,
        allText = S.LText("All Instances"),
        noneText = S.LText("No Instances"),
        isOn = function(key)
            local where = P.Setting(sectionName, "where")
            return type(where) ~= "table" or where[key] ~= false
        end,
        setOn = function(key, on)
            local section = P.Section(sectionName, true)
            if not section then return end
            if type(section.where) ~= "table" then section.where = {} end
            section.where[key] = on
            P.RefreshAll()
        end,
    }
end

-- The core's two-column row, plus what its halves ask for: the check list, tooltips and covers. Returns the row, its
-- height and a function that runs the row's covers again.
local function dualRow(page, y, left, right)
    local row, h = KT.Widgets:DualRow(page, y, left, right)
    local halves = { { row._leftRegion, left }, { row._rightRegion, right } }
    local covers = {}
    for _, half in ipairs(halves) do
        local region, data = half[1], half[2]
        if data and data.type == "checklist" then
            local control, height = S.BuildCheckList(region, data)
            region._control = control
            if height > h then
                h = height
                row:SetHeight(h)
                row._leftRegion:SetHeight(h)
                row._rightRegion:SetHeight(h)
            end
        end
        local control = region._control
        if data and control then
            addTooltip(control, data.tooltip)
            if data.cover then
                local check = addCover(control, data.cover.reason, data.cover.test)
                check()
                KT.RegisterWidgetRefresh(check)
                covers[#covers + 1] = check
            end
        end
    end
    fitRowDropdowns(row, left and left.reserve)
    return row, h, function()
        for _, check in ipairs(covers) do check() end
    end
end

-----------------------------------------------------------------------------------------------------------------------
-- Control Center
-----------------------------------------------------------------------------------------------------------------------

local function displayReader(key, fallback)
    return function() return P.Setting("display", key, fallback) end
end

local function displayWriter(key, after)
    return function(value)
        if P.SetSetting("display", key, value) and after then after() end
    end
end

local function refreshRestyle()
    P.RefreshAll()
    P.UpdateHeader()
end

local function refreshRestylePage()
    P.RefreshAll()
    P.UpdateHeader()
    KT:RefreshPage()
end

local function buildSwatch(region, key, fr, fg, fb)
    local swatch = KT.BuildColorSwatch(region, region:GetFrameLevel() + 5,
        function()
            local d = P.DDB()
            local c = d and d[key]
            if c then return c.r, c.g, c.b, 1 end
            return fr, fg, fb, 1
        end,
        function(r, g, b)
            local d = P.DDB()
            if not d then return end
            d[key] = { r = r, g = g, b = b }
            refreshRestyle()
        end,
        false, 20)
    return swatch
end

local function popupSlider(label, key, minV, maxV, fallback, after)
    return {
        type = "slider", label = label, min = minV, max = maxV, step = 1,
        get = displayReader(key, fallback),
        set = displayWriter(key, after),
    }
end

-- Glow swatch on row 1's left half, between the dropdown's label and its box.
local function decorateGlowHalf(inline, region)
    local swatch = buildSwatch(region, "glowColor", 1, 0.776, 0.376)
    local control = region._control
    swatch:SetPoint("RIGHT", control and control._boxKT or leftmostOf(inline, region), "LEFT", -12, 0)
    inline[region] = swatch
    local check = addCover(swatch, S.LText("a Glow Type other than None"), function()
        local d = P.DDB()
        return not d or (d.glowType or 0) == 0
    end)
    check()
    KT.RegisterWidgetRefresh(check)
end

-- Text swatch, its cover, the text popup, its button, the button's cover, on row 1's right half.
local function decorateTextHalf(inline, region)
    local function textOff()
        local d = P.DDB()
        return not d or not d.showText
    end

    local swatch = buildSwatch(region, "textColor", 1, 1, 1)
    swatch:SetPoint("RIGHT", region, "RIGHT", -62, 0)
    inline[region] = swatch
    local swatchCheck = addCover(swatch, S.LText("Show Text"), textOff)

    local _, showPopup = KT.BuildCogPopup({
        title = S.LText("Text Settings"),
        rows = {
            popupSlider(S.LText("Text Size"), "textSize", 6, 24, 11, refreshRestyle),
            popupSlider(S.LText("X Offset"), "textXOffset", -50, 50, 0, refreshRestyle),
            popupSlider(S.LText("Y Offset"), "textYOffset", -50, 50, -2, refreshRestyle),
        },
    })
    local button = addInlineButton(inline, region, showPopup)
    local buttonCheck = addCover(button, S.LText("Show Text"), textOff, function(blocked)
        button:SetAlpha(blocked and 0.15 or 0.4)
    end)

    local function check()
        swatchCheck()
        buttonCheck()
    end
    check()
    KT.RegisterWidgetRefresh(check)
end

-- Layout popup and its button on row 2's right half; no cover.
local function decorateSpacingHalf(inline, region)
    local _, showPopup = KT.BuildCogPopup({
        title = S.LText("Layout Settings"),
        rows = {
            popupSlider("Y", "yOffset", -600, 600, 0, function()
                local apply = _G._KUIAR_ApplyUnlockPos
                if apply then apply() end
            end),
        },
    })
    addInlineButton(inline, region, showPopup, KT.KUI_NavArrowGlyph)
end

local function glowOff()
    return P.Setting("display", "glowType", 0) == 0
end

-- LibSharedMedia sounds. The empty key is no sound, and a saved sound whose addon is gone keeps its name in the box.
local function reminderSound()
    local engine = ns.AuraEngine
    local sounds = engine and engine.Sound
    local values, order = { [""] = S.LText("None") }, { "" }
    local function add(name)
        if type(name) ~= "string" or name == "None" or values[name] then return end
        values[name] = name
        order[#order + 1] = name
    end
    for _, name in ipairs(sounds and sounds.List() or {}) do add(name) end
    local read = displayReader("sound", "")
    add(read())
    return {
        type = "dropdown",
        text = S.LText("Sound on New Reminder"),
        tooltip = S.LText("Plays when a reminder that was not on screen appears. Choosing a sound plays it once."),
        values = values,
        order = order,
        getValue = read,
        setValue = displayWriter("sound", function()
            if sounds then sounds.Play(read()) end
            P.RefreshAll()
        end),
    }
end

local function buildControlCenter(page, y)
    local W = KT.Widgets
    local inline = {}
    local frame, h

    frame, h = W:SectionHeader(page, S.LText("MODULE STATUS"), y)
    y = y - h
    frame, h = W:Toggle(page, S.LText("Enable Module"), y,
        function()
            local profile = P.DB()
            if not profile then return true end
            return profile.enable ~= false
        end,
        function(value)
            local profile = P.DB()
            if not profile then return end
            profile.enable = not not value
            S.Reload()
        end)
    y = y - h

    local displayHeader
    displayHeader, h = W:SectionHeader(page, S.LText(S.Sections.DISPLAY), y)
    y = y - h

    local row1
    row1, h = dualRow(page, y, {
        type = "dropdown",
        reserve = GLOW_SWATCH_ROOM,
        text = S.LText("Glow Type"),
        values = _G._KUIAR_GLOW_VALUES or { [0] = "None" },
        order = _G._KUIAR_GLOW_ORDER or { 0 },
        getValue = displayReader("glowType", 0),
        setValue = displayWriter("glowType", refreshRestylePage),
    }, {
        type = "toggle",
        text = S.LText("Show Text"),
        getValue = displayReader("showText"),
        setValue = displayWriter("showText", refreshRestylePage),
    })
    y = y - h
    decorateGlowHalf(inline, row1._leftRegion)
    decorateTextHalf(inline, row1._rightRegion)

    frame, h = dualRow(page, y,
        fieldToggle(S.LText("Glow in Combat"), "display", "combatGlow", {
            default = false,
            tooltip = S.LText("Reminders shown in combat glow too. Out of combat they always use the Glow Type."),
            cover = { reason = S.LText("a Glow Type other than None"), test = glowOff },
        }),
        fieldToggle(S.LText("Show Item Count and Quality"), "display", "showItemCount", {
            default = true,
            tooltip = S.LText("On each consumable, how many you carry and their quality."),
            after = P.UpdateHeader,
        }))
    y = y - h

    local row2
    row2, h = W:DualRow(page, y, {
        type = "slider",
        text = S.LText("Scale"),
        min = 0.5, max = 3.0, step = 0.05,
        getValue = displayReader("scale", 1.0),
        setValue = displayWriter("scale", refreshRestyle),
    }, {
        type = "slider",
        text = S.LText("Icon Spacing"),
        min = 0, max = 50, step = 1,
        getValue = displayReader("iconSpacing", 8),
        setValue = displayWriter("iconSpacing", function()
            P.RefreshAll()
            P.RelayoutIcons()
        end),
    })
    y = y - h
    decorateSpacingHalf(inline, row2._rightRegion)

    frame, h = dualRow(page, y, {
        type = "dropdown",
        text = S.LText("Growth Direction"),
        tooltip = S.LText("Where the row grows to from its place on screen as more reminders appear."),
        values = { CENTER = S.LText("Center"), LEFT = S.LText("Left"), RIGHT = S.LText("Right") },
        order = { "CENTER", "LEFT", "RIGHT" },
        getValue = displayReader("growth", "CENTER"),
        setValue = displayWriter("growth", refreshRestyle),
    }, {
        type = "dropdown",
        text = S.LText("Frame Strata"),
        values = _G._KUIAR_STRATA_VALUES or { MEDIUM = "Medium" },
        order = _G._KUIAR_STRATA_ORDER or { "MEDIUM" },
        getValue = displayReader("frameStrata", "MEDIUM"),
        setValue = displayWriter("frameStrata", function()
            local apply = _G._KUIAR_ApplyStrata
            if apply then apply() end
        end),
    })
    y = y - h

    frame, h = dualRow(page, y, {
        type = "toggle",
        text = S.LText("Attach Important Buffs to Cursor"),
        tooltip = S.LText("In combat, the icons of the most important missing buffs follow the mouse cursor. Out of combat they stay in their place."),
        getValue = displayReader("cursorAttach"),
        setValue = displayWriter("cursorAttach", function() P.RefreshAll() end),
    }, {
        type = "slider",
        text = S.LText("Opacity"),
        min = 0, max = 1, step = 0.05,
        getValue = displayReader("opacity", 1),
        setValue = displayWriter("opacity", refreshRestyle),
    })
    y = y - h

    frame, h = dualRow(page, y,
        fieldToggle(S.LText("Show Tooltips"), "display", "showTooltips", {
            default = true,
            tooltip = S.LText("Hovering a reminder shows the spell or item it uses."),
        }),
        fieldToggle(S.LText("Hide in Rest Areas"), "display", "hideResting", {
            default = false,
            tooltip = S.LText("No reminders in inns and cities."),
        }))
    y = y - h

    frame, h = dualRow(page, y, reminderSound(), nil)
    y = y - h

    frame, h = W:Spacer(page, y, 20)
    y = y - h

    local mappings = resetMappings()
    mappings.display = { section = displayHeader, target = row1 }
    mappings.showText = { section = displayHeader, target = row1 }
    return y
end

-----------------------------------------------------------------------------------------------------------------------
-- Group Readiness
-----------------------------------------------------------------------------------------------------------------------

-- Rows over the raid buffs. The two that depend on the first are covered while it is off. Returns the first row and the
-- height used. The battleground switch exists only on Retail.
local function buildBuffRows(page, y)
    local top = y
    local checkSecond, checkThird
    local function soloOnly() return not P.Setting("raidBuffs", "showOthersMissing", true) end
    local cover = { reason = S.LText("Show Others Missing"), test = soloOnly }

    local first, h = dualRow(page, y,
        fieldToggle(S.LText("Show Others Missing"), "raidBuffs", "showOthersMissing", {
            default = true,
            tooltip = S.LText("Also reminds you when someone in your group lacks the buff, not only you."),
            after = function()
                checkSecond()
                checkThird()
                P.UpdateHeader()
            end,
        }),
        fieldToggle(S.LText("Show Buffs Outside Instances"), "raidBuffs", "showNonInstanced", { default = true }))
    y = y - h

    local _
    _, h, checkSecond = dualRow(page, y,
        fieldToggle(S.LText("Count Only Players Who Benefit"), "raidBuffs", "onlyBeneficiaries", {
            default = true,
            cover = cover,
            tooltip = S.LText("Skips players the buff does nothing for, such as warriors for Arcane Intellect."),
        }),
        fieldToggle(S.LText("Show Group Count"), "raidBuffs", "showCoverage", {
            default = true,
            cover = cover,
            tooltip = S.LText("On the icon, how many of the group have the buff: 12/15, for example."),
            after = P.UpdateHeader,
        }))
    y = y - h

    _, h, checkThird = dualRow(page, y, whereToShow("raidBuffs"), client == "retail"
        and fieldToggle(S.LText("Show Others Missing in Battlegrounds"), "raidBuffs", "othersMissingInBattlegrounds", {
            default = false, cover = cover,
        }) or nil)
    return first, top - y + h
end

local function buildGroupReadiness(page, y)
    local W = KT.Widgets
    local cells = {}
    local h, frame

    local buffHeader, firstRow
    buffHeader, h = W:SectionHeader(page, S.LText(S.Sections.RAID_BUFFS), y)
    y = y - h
    firstRow, h = buildBuffRows(page, y)
    y = y - h

    y = y - buildClassGrids(page, y, _G._KUIAR_RAID_BUFFS, "raidBuffs", cells)
    frame, h = W:Spacer(page, y, 20)
    y = y - h

    local auraHeader, auraRow
    auraHeader, h = W:SectionHeader(page, S.LText(S.Sections.AURAS), y)
    y = y - h
    auraRow, h = dualRow(page, y,
        fieldToggle(S.LText("Show Auras Outside Instances"), "auras", "showNonInstanced", { default = true }),
        fieldToggle(S.LText("Show Specials Outside Instances"), "consumables", "showSpecialsNonInstanced", { default = true }))
    y = y - h
    frame, h = dualRow(page, y, whereToShow("auras"), nil)
    y = y - h

    y = y - buildClassGrids(page, y, _G._KUIAR_AURAS, "auras", cells)
    frame, h = W:Spacer(page, y, 20)
    y = y - h

    local mappings = resetMappings()
    mappings.raidbuff = { section = buffHeader, target = firstRow }
    mappings.aura = { section = auraHeader, target = auraRow }
    mapCells(mappings, cells)
    return y
end

-----------------------------------------------------------------------------------------------------------------------
-- Class Upkeep
-----------------------------------------------------------------------------------------------------------------------

local function buildClassUpkeep(page, y)
    local W = KT.Widgets
    local cells = {}
    local blocks = {
        { title = S.Sections.ROGUE, token = "ROGUE", first = _G._KUIAR_ROGUE_POISONS },
        { title = S.Sections.PALADIN, token = "PALADIN", first = _G._KUIAR_PALADIN_RITES },
        { title = S.Sections.SHAMAN, token = "SHAMAN", first = _G._KUIAR_SHAMAN_IMBUES, second = _G._KUIAR_SHAMAN_SHIELDS },
    }
    for _, block in ipairs(blocks) do
        local items = {}
        addCatalogue(items, block.first, "consumables", block.token)
        addCatalogue(items, block.second, "consumables", block.token)
        -- Forever has no rogue poison spells and no paladin rites: no empty section.
        if #items > 0 then
            local frame, h = W:SectionHeader(page, S.LText(block.title), y)
            y = y - h
            y = y - buildGrid(page, y, items, cells)
            frame, h = W:Spacer(page, y, 10)
            y = y - h
        end
    end

    mapCells(resetMappings(), cells)
    return y
end

-----------------------------------------------------------------------------------------------------------------------
-- Consumable Loadout
-----------------------------------------------------------------------------------------------------------------------

-- Toggle over consumables.enabled[key]. `after` runs even with no section.
local function kitToggle(text, key, after)
    return {
        type = "toggle",
        text = text,
        getValue = function() return P.IsOn(P.CDB(), key) end,
        setValue = function(value)
            local section = P.CDB()
            if section and section.enabled then
                section.enabled[key] = value
                P.RefreshAll()
                P.RebuildHeader()
            end
            if after then after() end
        end,
    }
end

-- Name of a food in the dropdown. Differs per client only when the item API gives nothing.
local function foodName(entry)
    local id = entry.itemID
    local lookup = C_Item and C_Item.GetItemInfo
    local name = lookup and lookup(id)
    if not name then
        if client == "retail" and lookup then
            name = lookup(id)
        else
            local global = _G.GetItemInfo
            name = global and global(id)
        end
    end
    return name or S.LText(entry.name)
end

local function flaskName(entry)
    -- Forever: the buff's name is not the flask's, so it is named by item.
    if client == "forever" then return foodName({ itemID = entry.items[1], name = entry.name }) end
    local lookup = C_Spell and C_Spell.GetSpellInfo
    local info = lookup and lookup(entry.buffID)
    return info and info.name or S.LText(entry.name)
end

local function weaponName(entry)
    if entry.itemID then return foodName(entry) end
    return S.LText(entry.name)
end

-- Toggle and "preferred" dropdown row data for one catalogue.
local function preferredDropdown(choiceKey, catalogue, nameOf)
    local values, order = { last_used = S.LText("Last Used") }, { "last_used" }
    if catalogue then
        for _, entry in ipairs(catalogue) do
            order[#order + 1] = entry.key
            values[entry.key] = nameOf(entry)
        end
    end
    return {
        type = "dropdown",
        text = S.LText("Preferred Click to Buff"),
        dropdownWidth = 220,
        values = values,
        order = order,
        getValue = function()
            local section = P.CDB()
            local chosen = section and section[choiceKey]
            -- A key this build no longer lists (an imported or switched-to profile
            -- not yet scrubbed at login) shows the default instead of a blank box.
            return values[chosen] and chosen or "last_used"
        end,
        setValue = function(value)
            local section = P.CDB()
            if not section then return end
            section[choiceKey] = value
            P.RefreshAll()
        end,
    }
end

-- Pet note on the row, font first.
local function addPetNote(row, fontPath)
    local note = row:CreateFontString(nil, "OVERLAY")
    note:SetFont(fontPath, 11, P.Outline())
    note:SetTextColor(1, 1, 1, 0.45)
    note:SetPoint("RIGHT", row, "RIGHT", -18, 0)
    note:SetText(S.LText("Click reminder icon to open pet menu"))
end

-- Choose Zones button, its popup and its cover, in the inky row's empty right region.
local function addChooseZones(region)
    local button = CreateFrame("Button", nil, region)
    button:SetSize(110, 24)
    button:SetPoint("RIGHT", region, "RIGHT", -20, 0)
    button:SetFrameLevel(region:GetFrameLevel() + 5)

    local border = KT:AddBorder(button, 1, 1, 1, 0.3)
    local dark = KT.KUI_PanelBaseColor
    local r, g, b = 0.05, 0.07, 0.09
    if dark then r, g, b = dark.r, dark.g, dark.b end
    local fill = KT.SolidTex(button, "BACKGROUND", r, g, b, 0.92)
    fill:SetAllPoints()
    local caption = KT.MakeFont(button, 12, nil, 1, 1, 1)
    caption:SetPoint("CENTER")
    caption:SetText(S.LText("Choose Zones"))

    AttachHoverFade(button, function(t)
        caption:SetTextColor(1, 1, 1, KT.lerp(0.5, 0.8, t))
        border:SetColor(1, 1, 1, KT.lerp(0.3, 0.5, t))
    end)

    button:SetScript("OnClick", function()
        local section = P.CDB()
        local hereID = C_Map.GetBestMapForUnit("player")
        KT.ShowInputPopup({
            title = S.LText("Inky Black Potion Zone IDs"),
            message = S.LText("The reminder for this potion appears only in the zones listed here.\nSeparate map IDs with commas, or add where you are now."),
            placeholder = hereID and string.format(S.LText("You are in zone %s"), tostring(hereID)) or S.LText("Map IDs"),
            maxLetters = 1000,
            initialText = section and section.inkyBlackZones or "",
            confirmText = S.LText("Save"),
            extraButton = {
                text = S.LText("Add Current Zone"),
                onClick = function(box)
                    local mapID = C_Map.GetBestMapForUnit("player")
                    if not mapID then return end
                    local listed = box:GetText() or ""
                    box:SetText(listed == "" and tostring(mapID) or (listed .. ", " .. mapID))
                end,
            },
            onConfirm = function(text)
                local now = P.CDB()
                if not now then return end
                now.inkyBlackZones = text or ""
                P.RefreshAll()
            end,
        })
    end)

    local check = addCover(button, S.LText("Inky Black Potion"), function()
        return not P.IsOn(P.CDB(), "inky_black")
    end)
    check()
    KT.RegisterWidgetRefresh(check)
end

-- Minutes slider over a field of the consumables section.
local function minutesSlider(text, key, tooltip)
    return {
        type = "slider",
        text = text,
        tooltip = tooltip,
        min = 0, max = 60, step = 1, fmt = S.LText("%d min"),
        getValue = function() return P.Setting("consumables", key, 0) end,
        setValue = function(value)
            if P.SetSetting("consumables", key, value) then P.RefreshAll() end
        end,
    }
end

-- When and where the consumables are asked for. The keystone minutes exist only on Retail.
local function buildTiming(page, y)
    local W = KT.Widgets
    local _, h
    _, h = W:SectionHeader(page, S.LText(S.Sections.TIMING), y)
    y = y - h

    local before = minutesSlider(S.LText("Remind Before It Expires"), "minRemaining",
        S.LText("Minutes left at which a consumable already counts as missing. With 0 you are reminded only when it is gone."))
    local withoutItem = fieldToggle(S.LText("Remind Even Without the Item"), "consumables", "showMissingItems", {
        default = false,
        tooltip = S.LText("With none in your bags the reminder still appears, with a grey icon and a 0."),
    })
    if client == "retail" then
        _, h = dualRow(page, y, before, minutesSlider(S.LText("Before a Keystone"), "minRemainingKey",
            S.LText("The same in a Mythic dungeon until the first fight. The higher of the two values counts.")))
        y = y - h
        _, h = dualRow(page, y, whereToShow("consumables"), withoutItem)
    else
        _, h = dualRow(page, y, before, withoutItem)
        y = y - h
        _, h = dualRow(page, y, whereToShow("consumables"), nil)
    end
    y = y - h
    _, h = W:Spacer(page, y, 20)
    return y - h
end

local function buildConsumableLoadout(page, y, fontPath)
    local W = KT.Widgets
    local header, h, flaskRow, foodRow, petRow, weaponRow, frame

    header, h = W:SectionHeader(page, S.LText(S.Sections.CONSUMABLES), y)
    y = y - h

    flaskRow, h = W:DualRow(page, y, kitToggle(S.LText("Flask"), "flask"),
        preferredDropdown("preferredFlask", _G._KUIAR_FLASK_ITEMS, flaskName))
    y = y - h
    fitRowDropdowns(flaskRow)

    foodRow, h = W:DualRow(page, y, kitToggle(S.LText("Food"), "food"),
        preferredDropdown("preferredFood", _G._KUIAR_FOOD_ITEMS, foodName))
    y = y - h
    fitRowDropdowns(foodRow)

    local _, class = UnitClass("player")
    if P.PetIcons[class] then
        petRow, h = W:DualRow(page, y, kitToggle(S.LText("Pet Reminder"), "pet"), nil)
        y = y - h
        -- Only these two open a menu; the other classes have a single pet.
        if petRow._leftRegion._control and (class == "WARLOCK" or class == "HUNTER") then addPetNote(petRow, fontPath) end
    end

    weaponRow, h = W:DualRow(page, y, kitToggle(S.LText("Weapon Enhancement"), "weapon_enchant"),
        preferredDropdown("preferredWeaponEnchant", _G._KUIAR_WEAPON_ENCHANT_CHOICES, weaponName))
    y = y - h
    fitRowDropdowns(weaponRow)

    local mappings = resetMappings()
    mappings.consumable = { section = header, target = flaskRow }
    mappings["item:flask"] = { section = flaskRow, target = flaskRow }
    mappings["item:food"] = { section = foodRow, target = foodRow }
    if petRow then mappings["item:pet"] = { section = petRow, target = petRow } end
    mappings["item:weapon_enchant"] = { section = weaponRow, target = weaponRow }
    -- Augment runes and the Inky Black Potion do not exist on Forever.
    if client == "forever" then return y end

    frame, h = W:DualRow(page, y, kitToggle(S.LText("Augment Rune"), "augment_rune"), {
        type = "dropdown",
        text = S.LText("Display In:"),
        values = {
            mythic = S.LText("Mythic Only"),
            heroic_mythic = S.LText("Heroic and Mythic"),
            all = S.LText("All Instanced Content"),
        },
        order = { "mythic", "heroic_mythic", "all" },
        getValue = function()
            local section = P.CDB()
            return section and section.runeDisplayMode or "mythic"
        end,
        setValue = function(value)
            local section = P.CDB()
            if not section then return end
            section.runeDisplayMode = value
            P.RefreshAll()
        end,
    })
    local runeRow = frame
    y = y - h
    fitRowDropdowns(frame)

    local inkyRow
    inkyRow, h = W:DualRow(page, y, kitToggle(S.LText("Inky Black Potion"), "inky_black", function() KT:RefreshPage() end), nil)
    y = y - h
    addChooseZones(inkyRow._rightRegion)

    mappings["item:augment_rune"] = { section = runeRow, target = runeRow }
    return y
end

-----------------------------------------------------------------------------------------------------------------------
-- Entry points
-----------------------------------------------------------------------------------------------------------------------

local function BuildPage(pageName, parent, yOffset)
    KT:SetContentHeader(P.HeaderBuilder)

    local fontPath = KT.GetFontPath and KT.GetFontPath("auraReminders") or BUNDLED_FONT
    local y
    if pageName == S.Pages.CONTROL then
        y = buildControlCenter(parent, yOffset)
    elseif pageName == S.Pages.GROUP then
        y = buildGroupReadiness(parent, yOffset)
    elseif pageName == S.Pages.CLASS then
        y = buildClassUpkeep(parent, yOffset)
    else
        y = buildTiming(parent, buildConsumableLoadout(parent, yOffset, fontPath))
    end
    return math.abs(y)
end

function M.Setup(ctx)
    if not ctx or (ctx.client ~= "retail" and ctx.client ~= "forever") then
        error("AuraRemindersPageReminders.Setup: ctx.client must be \"retail\" or \"forever\"", 2)
    end
    client = ctx.client
    S, P = ctx.Widgets, ctx.Preview
    inset = KT.CONTENT_PAD or 16
    M.BuildPage = BuildPage
    M.AttachHoverFade = AttachHoverFade
end
