local _, ns = ...
local AK = _G.KTAuraKit
if not AK then return end

local function Flow(token)
    local fd = AnchorUtil and AnchorUtil.FlowDirection
    if not fd then return nil end
    if token == "LEFT" then return fd.Left end
    if token == "UP" then return fd.Up end
    if token == "DOWN" then return fd.Down end
    return fd.Right
end

local function StyleKey(frame, kind)
    return "ktpf:" .. tostring(frame.mode or "party") .. ":" .. kind
end

local function DispelStylePrefix(frame)
    return 'ktpf:dispel:' .. tostring(frame)
end

local DISPEL_PALETTE = {
    { type = "Magic", setting = "dispelColorMagic", r = 0.349, g = 0.475, b = 1.000 },
    { type = "Curse", setting = "dispelColorCurse", r = 0.636, g = 0.000, b = 0.640 },
    { type = "Disease", setting = "dispelColorDisease", r = 0.671, g = 0.384, b = 0.098 },
    { type = "Poison", setting = "dispelColorPoison", r = 0.000, g = 0.706, b = 0.286 },
    { type = "Bleed", setting = "dispelColorBleed", r = 0.750, g = 0.150, b = 0.150 },
}

local function PaletteColor(db, entry)
    local saved = db[entry.setting]
    return saved and saved.r or entry.r, saved and saved.g or entry.g, saved and saved.b or entry.b
end

-- Every paint compares this; the colour objects are only built on a change.
local paletteParts = {}
local function DispelPaletteFP(db)
    for i, entry in ipairs(DISPEL_PALETTE) do
        paletteParts[i] = string.format("%.3f,%.3f,%.3f", PaletteColor(db, entry))
    end
    return table.concat(paletteParts, ";")
end

local function DispelPalette(db)
    local map = {}
    for _, entry in ipairs(DISPEL_PALETTE) do
        local r, g, b = PaletteColor(db, entry)
        if CreateColor then
            map[entry.type] = CreateColor(r, g, b, 1)
        else
            map[entry.type] = { r = r, g = g, b = b, a = 1 }
        end
    end
    return map, DispelPaletteFP(db)
end

local function ConfigureStyle(frame, db, kind, size)
    local key = StyleKey(frame, kind)
    local dispelColorMap, dispelColorFP = DispelPalette(db)
    AK.styles[key] = {
        width = size, height = size,
        texCoord = { 0.08, 0.92, 0.08, 0.92 },
        border = { 0, 0, 0, 0.9, size = 1 },
        dispelBorder = db.showDispelOverlay ~= false and kind ~= "buffs",
        dispelBorderPx = tonumber(db.dispelBorderThickness) or 2,
        dispelColorMap = dispelColorMap,
        dispelColorFP = dispelColorFP,
        cooldownReverse = true,
        noTooltips = false,
        durationFontSize = math.max(8, math.min(11, math.floor(size * 0.42 + 0.5))),
        durationPoint = "CENTER",
        durationRelPoint = "CENTER",
        durationX = 0,
        durationY = 0,
        stackFontSize = math.max(8, math.min(11, math.floor(size * 0.42 + 0.5))),
    }
    return key
end

-- AuraKit styles are created once and survive option changes. Keep their
-- dispel-border state synchronized with the live toggle so existing aura
-- buttons change immediately instead of waiting for a container rebuild.
local function RefreshAuraDispelStyles(frame, db)
    if not (frame and db and AK.styles) then return end

    local showDispel = db.showDispelOverlay ~= false
    local thickness = tonumber(db.dispelBorderThickness) or 2
    local colorFP = DispelPaletteFP(db)
    local fingerprint = (showDispel and "1" or "0") .. ":" .. tostring(thickness) .. ":" .. colorFP
    if frame._ktAuraDispelStyleFP == fingerprint then return end

    local colorMap = DispelPalette(db)
    local changed = false
    for _, kind in ipairs({ "buffs", "debuffs", "cc" }) do
        local key = StyleKey(frame, kind)
        local style = AK.styles[key]
        if style then
            local wantBorder = showDispel and kind ~= "buffs"
            local needsRestyle = style.dispelBorder ~= wantBorder
                or style.dispelBorderPx ~= thickness
                or style.dispelColorFP ~= colorFP
            style.dispelBorder = wantBorder
            style.dispelBorderPx = thickness
            style.dispelColorMap = colorMap
            style.dispelColorFP = colorFP
            changed = true
            if needsRestyle and AK.RestyleSoon then
                AK.RestyleSoon(key)
            end
        end
    end

    if changed then
        frame._ktAuraDispelStyleFP = fingerprint
    end
end

local function BuildAuraContainerSpec(frame, db, kind, filter, count, size)
    local key = ConfigureStyle(frame, db, kind, size)
    -- processAura is intentionally absent: SetAuraProcessingPolicy has caused
    -- internal engine crashes (TableUtil.lua:266) with both tables and functions.
    return {
        point = { "CENTER", frame.health, "CENTER" },
        groups = {{
            key = "pf", filter = filter, maxFrameCount = count,
            style = key,
            layout = { elementWidth = size, elementHeight = size,
                elementSpacing = tonumber(db.auraIconSpacing) or 0,
                lineSpacing = tonumber(db.auraIconSpacing) or 0 },
        }},
    }
end

local function ConfigureDispelStyles(frame, db)
    local prefix = DispelStylePrefix(frame)
    AK.ConfigureDispelSlotStyles(prefix, frame.health, {
        colors = db,
        alpha = tonumber(db.dispelOverlayAlpha) or 1,
        thickness = tonumber(db.dispelBorderThickness) or 2,
        gradientAlpha = tonumber(db.dispelGradientAlpha) or 1,
        gradientSize = tonumber(db.dispelGradientSize) or 0.50,
    })
    return prefix
end

local function BuildDispelSlots(prefix, health)
    local slots = AK.BuildDispelSlotSpecs(prefix)
    for i = 1, #slots do
        slots[i].extraInit = function(button)
            button:SetPoint('CENTER', health, 'CENTER')
            button:SetFrameLevel(health:GetFrameLevel() + 1)
        end
    end
    return slots
end

local function ReleaseBundle(bundle)
    if not bundle then return end
    for _, key in ipairs({ "buffs", "debuffs", "cc", "dispel" }) do
        local container = bundle[key]
        if container then
            if AK.ReleaseContainer then
                AK.ReleaseContainer(container)
            else
                container:SetUnit("none")
                container:Hide()
            end
        end
    end
end

-- Creating an AuraContainer group eagerly asks Blizzard for a ten-button batch.
-- A battleground roster can expose many fresh raid frames in the same update, so
-- building all four containers synchronously can exhaust the script watchdog and
-- leave Blizzard's private aura tables half-initialized. Build one bounded engine
-- atom per shared AuraKit scheduler step instead; until the bundle is ready the
-- existing manual renderer remains active for the frame.
local function QueueBundleBuild(frame, db)
    frame._ktAuraBuildDB = db
    if frame._ktAuraBuildQueued then return end

    frame._ktAuraBuildGeneration = (frame._ktAuraBuildGeneration or 0) + 1
    local generation = frame._ktAuraBuildGeneration
    frame._ktAuraBuildQueued = true

    local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
    local debuffSize = math.max(size, (frame.mode == "raid" or frame.mode == "raid40") and 22 or 24)
    local parent = frame.auraFrame or frame
    local baseLevel = (frame.auraFrame and frame.auraFrame:GetFrameLevel() or frame:GetFrameLevel())
    local b = {}
    b.dispelPrefix = ConfigureDispelStyles(frame, db)
    local specs = {
        dispel = {
            point = { 'CENTER', frame.health, 'CENTER' },
            slots = BuildDispelSlots(b.dispelPrefix, frame.health),
        },
        buffs = BuildAuraContainerSpec(frame, db, "buffs", { "HELPFUL" }, 5, size),
        debuffs = BuildAuraContainerSpec(frame, db, "debuffs", { "HARMFUL", "!CROWD_CONTROL" }, 5, debuffSize),
        cc = BuildAuraContainerSpec(frame, db, "cc", { "HARMFUL", "CROWD_CONTROL" }, 1, math.max(size + 2, 18)),
    }
    local stage = 1

    AK.QueueBuildJob(function()
        if frame._ktAuraBuildGeneration ~= generation then
            ReleaseBundle(b)
            return
        end

        if stage == 1 then
            b.dispel = AK.CreateContainerShell(parent, specs.dispel)
            b.dispel:SetFrameLevel(baseLevel + 20)
        elseif stage >= 2 and stage <= 6 then
            AK.AddSlotToContainer(b.dispel, specs.dispel.slots[stage - 1])
        elseif stage == 7 then
            AK.FinishContainer(b.dispel, "none")
        elseif stage == 8 then
            b.buffs = AK.CreateContainerShell(parent, specs.buffs)
            b.buffs:SetFrameLevel(baseLevel + 1)
        elseif stage == 9 then
            AK.AddGroupToContainer(b.buffs, specs.buffs.groups[1])
        elseif stage == 10 then
            AK.FinishContainer(b.buffs, "none")
        elseif stage == 11 then
            b.debuffs = AK.CreateContainerShell(parent, specs.debuffs)
            b.debuffs:SetFrameLevel(baseLevel + 1)
        elseif stage == 12 then
            AK.AddGroupToContainer(b.debuffs, specs.debuffs.groups[1])
        elseif stage == 13 then
            AK.FinishContainer(b.debuffs, "none")
        elseif stage == 14 then
            b.cc = AK.CreateContainerShell(parent, specs.cc)
            b.cc:SetFrameLevel(baseLevel + 1)
        elseif stage == 15 then
            AK.AddGroupToContainer(b.cc, specs.cc.groups[1])
        elseif stage == 16 then
            AK.FinishContainer(b.cc, "none")
        end

        stage = stage + 1
        if stage <= 16 then return "again" end

        frame.ktAuraContainers = b
        frame._ktAuraBuildQueued = nil
        frame._ktAuraContainerUnit = nil
        frame._ktAuraLayoutHash = nil
        local currentDB = frame._ktAuraBuildDB
        if currentDB and type(frame.unit) == "string" and not frame.fakeUnit then
            local ready = ns.PF_UpdateAuraContainers(frame, currentDB)
            if ready and ns.PF_OnAuraContainersReady then
                ns.PF_OnAuraContainersReady(frame)
            end
        end
    end, "PartyFrames aura bundle")
end

local function Ensure(frame, db)
    if frame.ktAuraContainers then return frame.ktAuraContainers end
    QueueBundleBuild(frame, db)
end

local function Bind(c, unit)
    c:SetUnit(unit or "none")
    if unit then c:UpdateAllAuras() end
end

function ns.PF_BindAuraContainers(frame, unit)
    local b = frame and frame.ktAuraContainers
    -- The portrait aura host follows the unit even before the aura bundle exists.
    if frame and ns.PF_PortraitAuras and not (b and frame._ktAuraContainerUnit == unit) then
        ns.PF_PortraitAuras.Bind(frame, unit)
    end
    if not b then return end
    if frame._ktAuraContainerUnit == unit then return end
    frame._ktAuraContainersIdle = nil
    Bind(b.buffs, unit)
    Bind(b.debuffs, unit)
    Bind(b.cc, unit)
    Bind(b.dispel, unit)
    frame._ktAuraContainerUnit = unit
end

-- Unbinds the containers (SetUnit "none") so the engine discards their buttons.
-- Used when the frame's unit is out of range / line of sight: aura data becomes
-- unavailable, UNIT_AURA stops firing, and without this the container keeps the
-- stale buttons from whoever occupied the frame last (duplicate-looking debuffs
-- on out-of-sight raid frames).
function ns.PF_UnbindAuraContainers(frame)
    local b = frame and frame.ktAuraContainers
    if frame and ns.PF_PortraitAuras then ns.PF_PortraitAuras.Unbind(frame) end
    -- Aura events of a member who stays out of range end here each time:
    -- unbinding once is enough.
    if not b or frame._ktAuraContainersIdle == b then return end
    b.buffs:SetUnit("none")
    b.debuffs:SetUnit("none")
    b.cc:SetUnit("none")
    b.buffs:Hide()
    b.debuffs:Hide()
    b.cc:Hide()
    b.dispel:SetUnit('none')
    b.dispel:Hide()
    frame._ktAuraContainerUnit = nil
    frame._ktAuraContainersIdle = b
end

local function Layout(c, point, relative, relativePoint, x, y, anchor, gh, gv, size, spacing)
    c:ClearAllPoints()
    c:SetPoint(point, relative, relativePoint, x, y)
    AK.SetContainerAnchor(c, anchor)
    local h, v = Flow(gh), Flow(gv)
    if h and v then AK.SetContainerGrowth(c, h, v) end
    c:SetAuraGroupLayout("pf", {
        elementWidth = size, elementHeight = size,
        elementSpacing = spacing, lineSpacing = spacing,
    })
end

function ns.PF_UpdateAuraContainers(frame, db)
    if not (frame and db) or frame.fakeUnit or type(frame.unit) ~= "string" then return false end
    local size = math.max(10, math.min(28, tonumber(db.auraIconSize) or 18))
    local raid = frame.mode == "raid" or frame.mode == "raid40"
    local debuffSize = math.max(size, raid and 22 or 24)
    local ccSize = raid and math.max(size, 16) or math.max(size + 2, 18)
    local spacing = math.max(0, math.min(8, tonumber(db.auraIconSpacing) or 0))
    local maxBuffs = (db.showAuras == false or db.showBuffs == false) and 0
        or math.max(0, math.min(5, tonumber(db.auraMaxBuffs) or 3))
    local maxDebuffs = (db.showAuras == false or db.showDebuffs == false) and 0
        or math.max(0, math.min(5, tonumber(db.auraMaxDebuffs) or 3))
    local maxCC = (db.showAuras == false or db.showCrowdControl == false) and 0 or 1
    
    local bx, by = tonumber(db.buffIconsOffsetX) or 0, tonumber(db.buffIconsOffsetY) or 0
    local dx, dy = tonumber(db.debuffIconsOffsetX) or 0, tonumber(db.debuffIconsOffsetY) or 0
    local ax, ay = tonumber(db.auraIconOffsetX) or 0, tonumber(db.auraIconOffsetY) or 0
    local debuffAnchor = db.debuffAnchor or (raid and "BOTTOMLEFT" or "CENTER")
    local debuffGrowthH = db.debuffGrowthH or "RIGHT"
    local debuffGrowthV = db.debuffGrowthV or "DOWN"
    -- Native party styles (classic/retail/forever) draw the health bar as a small
    -- strip inside the frame art, so debuffs centered on it covered the bar. Put
    -- them centered just below the art instead, unless the user chose an anchor.
    local nativeHost = frame.mode == "party" and frame._pfNativeStyle and frame._pfNativeArt
    if nativeHost and not nativeHost:IsShown() then nativeHost = nil end
    if nativeHost and debuffAnchor ~= "CENTER" then nativeHost = nil end
    -- Native styles: the health bar is a thin band inside the art, so buffs shrink
    -- to its height and sit centred on it instead of spilling over the name tab
    -- and the power band.
    local nativeBar = frame.mode == "party" and frame._pfNativeStyle == "forever" and frame._pfNativeArt
    if nativeBar and not nativeBar:IsShown() then nativeBar = nil end
    local buffFit = size
    if nativeBar and frame.health and frame.health.GetHeight then
        buffFit = math.max(8, math.min(size, frame.health:GetHeight() or size))
    end
    local debuffStartX = dx
    if nativeHost then debuffAnchor = "TOP" end
    if debuffAnchor == (nativeHost and "TOP" or "CENTER") and maxDebuffs > 1 then
        local centerShift = ((maxDebuffs - 1) * (debuffSize + spacing)) * 0.5
        debuffStartX = dx + (debuffGrowthH == "LEFT" and centerShift or -centerShift)
    end

    -- maxFrameCount changes are structural. Releasing the old bundle prevents
    -- inactive engine buttons from remaining stacked over the replacement. The
    -- first count stamp is not a change: the old order built a fresh bundle, saw
    -- nil here, and immediately destroyed/rebuilt it a second time for every new
    -- battleground member.
    local counts = maxBuffs .. ":" .. maxDebuffs .. ":" .. maxCC
    if frame.ktAuraContainers and frame._ktAuraCounts and frame._ktAuraCounts ~= counts then
        local old = frame.ktAuraContainers
        frame.ktAuraContainers = nil
        frame._ktAuraContainerUnit = nil
        frame._ktAuraLayoutHash = nil
        ReleaseBundle(old)
    end
    frame._ktAuraCounts = counts

    local b = Ensure(frame, db)
    if not b then return false end
    ConfigureDispelStyles(frame, db)
    RefreshAuraDispelStyles(frame, db)

    -- LAYOUT signature: pure geometry. SetAuraGroupLayout / SetContainerAnchor
    -- re-position the existing buttons in place without creating or discarding
    -- any, so mutating them is leak-free and cheap.
    local hash = strjoin(":", size, tostring(raid), spacing, bx, by, dx, dy, ax, ay,
        debuffAnchor, debuffGrowthH, debuffGrowthV, nativeHost and "native" or "std",
        nativeBar and ("bar" .. math.floor(buffFit * 10)) or "")
    if frame._ktAuraLayoutHash ~= hash then
        frame._ktAuraLayoutHash = hash

        -- Enemy buffs and allied harmful details are engine-filtered automatically in 12.1.
        b.buffs:SetAuraGroupMaxFrameCount("pf", frame.mode == "arenaEnemy" and 0 or maxBuffs)
        b.debuffs:SetAuraGroupMaxFrameCount("pf", maxDebuffs)
        b.cc:SetAuraGroupMaxFrameCount("pf", maxCC)

        if nativeBar then
            -- Beside the plate, like the native party frame: the 12px health band
            -- has no room for icons and their text at once.
            Layout(b.buffs, "LEFT", nativeBar, "RIGHT", 3 + bx, by,
                "LEFT", "RIGHT", "DOWN", size, spacing)
        else
            Layout(b.buffs, "TOPRIGHT", frame.health, "TOPRIGHT", -3 + bx, -3 + by,
                "TOPRIGHT", "LEFT", "DOWN", size, spacing)
        end
        local debuffY = dy + (raid and -3 or 0)
        if nativeHost then
            Layout(b.debuffs, "TOP", nativeHost, "BOTTOM", debuffStartX, debuffY - 2,
                "TOP", debuffGrowthH, debuffGrowthV, debuffSize, spacing)
        else
            Layout(b.debuffs, debuffAnchor, frame.health, debuffAnchor, debuffStartX, debuffY,
                debuffAnchor, debuffGrowthH, debuffGrowthV, debuffSize, spacing)
        end
        Layout(b.cc, "CENTER", frame.health, "CENTER", ax, ay,
            "CENTER", "RIGHT", "DOWN", nativeBar and buffFit or ccSize, spacing)
    end

    -- Out of range the containers stay unbound and hidden. Binding them here
    -- made the engine read every aura, just to drop them in UpdateFrameAuras.
    if frame._ktOutOfRange then
        ns.PF_UnbindAuraContainers(frame)
        return true
    end
    ns.PF_BindAuraContainers(frame, frame.unit)
    b.buffs:SetShown(maxBuffs > 0 and frame.mode ~= "arenaEnemy")
    b.debuffs:SetShown(maxDebuffs > 0)
    b.cc:SetShown(maxCC > 0)
    b.dispel:SetShown(db.showDispelOverlay ~= false)
    return true
end
