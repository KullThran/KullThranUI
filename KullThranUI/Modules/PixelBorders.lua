local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")

-- Hairline borders in whole physical pixels for every module.
--
-- A BackdropTemplate border is drawn by four corners and four sides. Blizzard
-- sizes all of them to backdropInfo.edgeSize: the corners on both axes, the top
-- and bottom sides in height and the left and right sides in width (their
-- length comes from the corners they are anchored between).
-- One UI unit (edgeSize = 1) or exactly one physical pixel is not enough: the
-- engine places each side of a texture on the pixel grid on its own, so a side
-- one pixel wide (or a hair less, as 1 unit is at 2560x1440 with UI scale 0.53)
-- rounds to 0 px wherever its edge lands on x.5, and that side of the border
-- vanishes. Which sides vanish depends on where each frame sits, the
-- resolution and the UI scale.
--
-- KT.Pixel sizes those pieces a hair over the wanted number of pixels at the
-- frame's own effective scale (windows Blizzard shrinks to fit have a smaller
-- one than UIParent) and measures them again when the scale or the screen
-- changes, when the frame is shown and when its owner sets a backdrop again.
-- The owner's backdrop table and colours are left as they are.
local Pixel = {}
KT.Pixel = Pixel

-- Over a whole pixel so rounding never takes a side to 0 px.
local MARGIN = 0.004
-- Only thin borders are hairlines; art borders (tooltip edges, 8-32 units) keep their size.
local MAX_HAIRLINE = 3
local CORNERS = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner" }
local ROWS = { "TopEdge", "BottomEdge" }
local COLUMNS = { "LeftEdge", "RightEdge" }

local registry = setmetatable({}, { __mode = "k" })
local watchAncestors

local function usable(v)
    -- A secret number is still a "number" to type(), and comparing it errors.
    if issecretvalue and issecretvalue(v) then return false end
    return type(v) == "number" and v > 0
end

-- UI units per physical pixel for this region.
function Pixel.Unit(region)
    local _, height = GetPhysicalScreenSize()
    local scale = region and region.GetEffectiveScale and region:GetEffectiveScale()
    if not (usable(height) and usable(scale)) then return nil end
    return 768 / height / scale
end

-- UI units for a line `pixels` physical pixels thick (default 1) on this region.
function Pixel.Size(region, pixels)
    local whole = math.max(1, math.floor((pixels or 1) + 0.5))
    local unit = Pixel.Unit(region)
    if not unit then return whole end
    return (whole + MARGIN) * unit
end

-- UI units for a line `units` UI units thick, taken to the nearest whole number
-- of physical pixels (at least one): it keeps its look, on every side alike.
function Pixel.UnitSize(region, units)
    local unit = Pixel.Unit(region)
    if not unit then return units or 1 end
    return (math.max(1, math.floor((units or 1) / unit + 0.5)) + MARGIN) * unit
end

-- The thickness a hairline backdrop should have, nil for art borders.
local function hairlinePixels(frame, data)
    local info = frame.backdropInfo
    if type(info) ~= "table" or not info.edgeFile then return nil end
    local edge = info.edgeSize
    if type(edge) ~= "number" or edge <= 0 or edge > MAX_HAIRLINE then return nil end
    return data.pixels or math.max(1, math.floor(edge + 0.5)), info
end

-- Re-measure one registered frame's border.
function Pixel:Refresh(frame)
    local data = registry[frame]
    if not data or (frame.IsForbidden and frame:IsForbidden()) then return end
    local pixels, info = hairlinePixels(frame, data)
    if not pixels then return end
    local size = Pixel.Size(frame, pixels)
    for _, name in ipairs(CORNERS) do
        local corner = frame[name]
        if corner and corner.SetSize then corner:SetSize(size, size) end
    end
    for _, name in ipairs(ROWS) do
        local edge = frame[name]
        if edge and edge.SetHeight then edge:SetHeight(size) end
    end
    for _, name in ipairs(COLUMNS) do
        local edge = frame[name]
        if edge and edge.SetWidth then edge:SetWidth(size) end
    end
    -- Blizzard anchors the fill to the corners, offset by edgeSize: anchor it
    -- to the frame instead, so it keeps the backdrop's insets at any size.
    local center = frame.Center
    if center and info.bgFile and center.ClearAllPoints then
        local insets = type(info.insets) == "table" and info.insets or {}
        center:ClearAllPoints()
        center:SetPoint("TOPLEFT", frame, "TOPLEFT", insets.left or 0, -(insets.top or 0))
        center:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(insets.right or 0), insets.bottom or 0)
    end
    data.size = size
    data.unit = Pixel.Unit(frame)
end

-- A scale set on a frame or any of its parents changes the effective scale
-- with no event (module scale sliders, windows Blizzard shrinks to fit):
-- measure everything again on the next frame.
local scaleHooked = setmetatable({}, { __mode = "k" })
local pending = false
local function refreshSoon()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        Pixel:RefreshAll()
    end)
end

watchAncestors = function(frame)
    local node = frame
    while node and node.SetScale do
        if not scaleHooked[node] and not (node.IsForbidden and node:IsForbidden()) then
            scaleHooked[node] = true
            hooksecurefunc(node, "SetScale", refreshSoon)
        end
        node = node.GetParent and node:GetParent()
    end
end

-- The border thickness in UI units of a registered frame, else nil.
function Pixel:EdgeSize(frame)
    local data = registry[frame]
    return data and data.size
end

-- Registers a BackdropTemplate frame whose border is a hairline. pixels: its
-- thickness in physical pixels; without it, the backdrop's edgeSize rounded
-- (edgeSize = 1 is one pixel). Safe to call again and before the backdrop is
-- set; borders thicker than MAX_HAIRLINE units are left as they are.
function Pixel:Backdrop(frame, pixels)
    if type(frame) ~= "table" or not frame.SetBackdrop then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    local data = registry[frame]
    if not data then
        data = {}
        registry[frame] = data
        if frame.HookScript then
            frame:HookScript("OnShow", function(self) Pixel:Refresh(self) end)
        end
        -- A new backdrop resizes the corners to its edgeSize again
        -- (SetBackdrop and OnBackdropLoaded go through ApplyBackdrop).
        hooksecurefunc(frame, frame.ApplyBackdrop and "ApplyBackdrop" or "SetBackdrop", function(self) Pixel:Refresh(self) end)
        watchAncestors(frame)
    end
    data.pixels = pixels
    self:Refresh(frame)
    return frame
end

-- Lines drawn as textures or thin frames: SetHeight/SetWidth in whole
-- physical pixels, measured again with the backdrops. A size the owner changes
-- afterwards (a 1-unit placeholder that grows later) is theirs: that region is
-- dropped and never resized again.
local lines = setmetatable({}, { __mode = "k" })

-- Protected frames cannot be resized in combat: wait for it to end.
local function locked(region)
    return InCombatLockdown and InCombatLockdown() and region.IsProtected and region:IsProtected()
end

local function sizeLine(region, data)
    if locked(region) then return end
    local size = data.units and Pixel.UnitSize(region, data.units) or Pixel.Size(region, data.pixels)
    data.unit = Pixel.Unit(region)
    if data.axis == "height" then region:SetHeight(size) else region:SetWidth(size) end
    data.size = size
end

local function setLine(region, axis, pixels, units)
    if type(region) ~= "table" or not region.SetHeight then return end
    local data = lines[region]
    if not data then
        data = {}
        lines[region] = data
        watchAncestors(region.GetParent and region:GetParent())
    end
    data.axis, data.pixels, data.units = axis, pixels or 1, units
    sizeLine(region, data)
end

function Pixel:SetHeight(region, pixels) setLine(region, "height", pixels) end
function Pixel:SetWidth(region, pixels) setLine(region, "width", pixels) end
-- The same for a line whose thickness is given in UI units.
function Pixel:SetUnitHeight(region, units) setLine(region, "height", nil, units) end
function Pixel:SetUnitWidth(region, units) setLine(region, "width", nil, units) end

-- The four-texture borders of KT:AddBorder and KT.PP.CreateBorder
-- (KullThranUI.lua) are whole pixels when they are laid out and shown; here
-- they are measured again when the scale changes under them.
local edgeBorders = setmetatable({}, { __mode = "k" })

local function sizeEdges(border, data)
    local edges, units = border._edges, border._edgeSize
    local unit = Pixel.Unit(border)
    if not (edges and units and unit) then return end
    local size = Pixel.UnitSize(border, units)
    edges[1]:SetHeight(size)
    edges[2]:SetHeight(size)
    edges[3]:SetWidth(size)
    edges[4]:SetWidth(size)
    data.unit = unit
end

local function watchEdges(border)
    if type(border) ~= "table" or not border._edges or edgeBorders[border] then return end
    edgeBorders[border] = { unit = Pixel.Unit(border) }
    -- Nameplates hang from WorldFrame and belong to the game: no hook on them.
    local top = border
    while top and top ~= UIParent do top = top.GetParent and top:GetParent() end
    if top then watchAncestors(border) end
end

if KT.AddBorder then
    hooksecurefunc(KT, "AddBorder", function(_, frame) watchEdges(frame and frame._ktBorderFrame) end)
end
if KT.PP and KT.PP.CreateBorder then
    hooksecurefunc(KT.PP, "CreateBorder", function(frame) watchEdges(frame and frame._ppBorderFrame) end)
end

-- fn(region) runs when the size of a pixel changes for this region, for
-- layouts measured in pixels. It must not keep the region as an upvalue.
local listeners = setmetatable({}, { __mode = "k" })
function Pixel:OnScaleChanged(region, fn)
    if type(region) ~= "table" or not region.GetEffectiveScale then return end
    if not listeners[region] then
        watchAncestors(region.SetScale and region or (region.GetParent and region:GetParent()))
    end
    listeners[region] = { fn = fn, unit = Pixel.Unit(region) }
end

-- Measures again whatever sits at a new scale; force: everything.
function Pixel:RefreshAll(force)
    for frame, data in pairs(registry) do
        if force or data.unit ~= Pixel.Unit(frame) then self:Refresh(frame) end
    end
    for region, data in pairs(lines) do
        if force or data.unit ~= Pixel.Unit(region) then
            local current
            if data.axis == "height" then current = region:GetHeight() else current = region:GetWidth() end
            if issecretvalue and issecretvalue(current) then
                data.unit = nil -- not readable now: try again next time
            elseif not data.size or (type(current) == "number" and math.abs(current - data.size) < 0.01) then
                sizeLine(region, data)
            else
                lines[region] = nil
            end
        end
    end
    for border, data in pairs(edgeBorders) do
        if force or data.unit ~= Pixel.Unit(border) then sizeEdges(border, data) end
    end
    -- Collected first: a callback may register more regions.
    local changed
    for region, data in pairs(listeners) do
        local unit = Pixel.Unit(region)
        if unit and unit ~= data.unit then
            data.unit = unit
            changed = changed or {}
            changed[#changed + 1] = region
        end
    end
    for _, region in ipairs(changed or {}) do
        listeners[region].fn(region)
    end
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UI_SCALE_CHANGED")
watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
-- After combat only what could not be measured in it is left to do.
watcher:SetScript("OnEvent", function(_, event) Pixel:RefreshAll(event ~= "PLAYER_REGEN_ENABLED") end)
