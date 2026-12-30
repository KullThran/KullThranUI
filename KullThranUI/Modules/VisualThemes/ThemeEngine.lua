local addonName, ns = ...
local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
KT.VisualThemes = KT.VisualThemes or {}

-- Localized text; extra arguments are applied with string.format.
local function Tr(text, ...)
    local locale = KT.GetLocale and KT:GetLocale()
    text = (locale and locale[text]) or text
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, text, ...)
        if ok then return formatted end
    end
    return text
end

local NIL_MARKER_KEY = "__ktVisualThemeNil"

local function DeepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[DeepCopy(key, seen)] = DeepCopy(child, seen)
    end
    return result
end

local function PackValue(value)
    if value == nil then
        return { [NIL_MARKER_KEY] = true }
    end
    return DeepCopy(value)
end

local function UnpackValue(value)
    if type(value) == "table" and value[NIL_MARKER_KEY] == true then
        local count = 0
        for _ in pairs(value) do count = count + 1 end
        if count == 1 then return nil end
    end
    return DeepCopy(value)
end

local function GetPath(tbl, path)
    if type(tbl) ~= "table" or type(path) ~= "string" then return nil end
    local current = tbl
    for key in string.gmatch(path, "[^%.]+") do
        if type(current) ~= "table" then return nil end
        local numeric = tonumber(key)
        current = current[numeric or key]
    end
    return current
end

local function SetPath(tbl, path, value)
    if type(tbl) ~= "table" or type(path) ~= "string" then return end
    local keys = {}
    for key in string.gmatch(path, "[^%.]+") do
        keys[#keys + 1] = tonumber(key) or key
    end
    if #keys == 0 then return end
    local current = tbl
    for index = 1, #keys - 1 do
        local key = keys[index]
        if type(current[key]) ~= "table" then current[key] = {} end
        current = current[key]
    end
    current[keys[#keys]] = UnpackValue(value)
end

local function CapturePaths(profile, paths)
    local data = {}
    for _, path in ipairs(paths or {}) do
        data[path] = PackValue(GetPath(profile, path))
    end
    return data
end

local function ApplyPaths(profile, data)
    for path, value in pairs(data or {}) do
        SetPath(profile, path, value)
    end
end

local function GetClientFlavor()
    -- WoW Forever reports itself as the mainline project (KullThranUI.lua),
    -- so its own client check comes first.
    if KT.IsForever and KT:IsForever() then
        return "forever"
    end
    if _G.WOW_PROJECT_ID and _G.WOW_PROJECT_MAINLINE
        and _G.WOW_PROJECT_ID == _G.WOW_PROJECT_MAINLINE then
        return "retail"
    end
    return "forever"
end

local function AdapterAvailable(adapter, clientFlavor)
    if type(adapter) ~= "table" then return false end
    if type(adapter.isAvailable) ~= "function" then return true end
    local ok, available = pcall(adapter.isAvailable, clientFlavor)
    return ok and available ~= false
end

local function AdapterProfile(adapter)
    if type(adapter) ~= "table" or type(adapter.getProfile) ~= "function" then return nil end
    local ok, profile = pcall(adapter.getProfile)
    if ok and type(profile) == "table" then return profile end
    return nil
end

function KT.VisualThemes:GetClientFlavor()
    return GetClientFlavor()
end

function KT.VisualThemes:RepairLegacyState(profile)
    local state = self:InitSlots(profile)
    if not state then return end
    local version = tonumber(state.schemaVersion) or 0
    -- Only the original pre-system migration (schema < 2) wipes slots and
    -- forces kui. Schema 2 -> 3 is handled additively by
    -- MigrateAddedThemePaths below and must never reach this wipe.
    if version >= self.LEGACY_REPAIR_SCHEMA_VERSION then return end

    local registry, order = self:GetAllAdapters()
    for _, moduleKey in ipairs(order or {}) do
        local adapter = registry[moduleKey]
        local oldSlot = state.slots[moduleKey] and state.slots[moduleKey].kui
        local moduleProfile = AdapterProfile(adapter)
        if moduleProfile and type(oldSlot) == "table" then
            ApplyPaths(moduleProfile, oldSlot)
        end
        if moduleProfile and type(adapter.validate) == "function" then
            pcall(adapter.validate, moduleProfile, "kui", GetClientFlavor())
        end
    end

    state.active = "kui"
    state.requested = "kui"
    state.modules = {}
    state.slots = {}
    state.applied = {}
    state.schemaVersion = self.SCHEMA_VERSION
end

-- Owned paths added in schema 3 (honest per-theme rendering). Slots saved
-- under schema 2 do not contain them, and the live profile of the active
-- non-kui theme was never seeded with them. Scoped per module on purpose:
-- e.g. nameplates already owned its own borderColor before schema 3.
local SCHEMA3_ADDED_PATH_PATTERNS = {
    unitframes = { "^frameArtKit$", "%.borderColor%.[rgb]$" },
    actionbars = { "^frameArtKit$" },
    castbar = { "^frameArtKit$" },
    resourcebars = { "^general%.frameArtKit$", "^health%.fill[RGB]$" },
    cooldownmanager = { "frameArtKit$" },
    partyframes = { "%.absorbBarColor%.[rgb]$" },
}

local function FilterAddedPaths(paths, patterns)
    local added = {}
    for _, path in ipairs(paths or {}) do
        for _, pattern in ipairs(patterns) do
            if string.find(path, pattern) then
                added[#added + 1] = path
                break
            end
        end
    end
    return added
end

local function SeededCopy(adapter, moduleProfile, themeKey, clientFlavor)
    local scratch = DeepCopy(moduleProfile)
    adapter.seed(scratch, themeKey, clientFlavor)
    return scratch
end

-- Additive schema 2 -> 3 step for one module. Never changes state.active,
-- never overwrites a value already stored in any slot, and on the live
-- profile only writes the schema-3 paths (so any other customization of
-- the active theme is kept).
function KT.VisualThemes:MigrateAddedThemePaths(state, moduleKey)
    local adapter = self:GetModuleAdapter(moduleKey)
    local patterns = SCHEMA3_ADDED_PATH_PATTERNS[moduleKey]
    if not adapter or not patterns then return true end
    local clientFlavor = GetClientFlavor()
    if not AdapterAvailable(adapter, clientFlavor) then return false end
    local moduleProfile = AdapterProfile(adapter)
    if not moduleProfile then return false end
    if type(adapter.seed) ~= "function" or type(adapter.getOwnedPaths) ~= "function" then return true end

    local activeTheme = state.active
    local ok, err = pcall(function()
        local added = FilterAddedPaths(adapter.getOwnedPaths(activeTheme, clientFlavor, moduleProfile), patterns)
        if #added == 0 then return end

        -- 1) Existing slots of the other themes: fill only the missing keys.
        --    Before schema 3 none of these paths was theme-owned, so the
        --    live value is the player's own value, i.e. what kui showed.
        --    Other themes get their own seed() value.
        local moduleSlots = state.slots[moduleKey]
        if type(moduleSlots) == "table" then
            for themeKey, slot in pairs(moduleSlots) do
                if type(slot) == "table" and themeKey ~= activeTheme and self:IsKnownTheme(themeKey) then
                    local seeded = SeededCopy(adapter, moduleProfile, themeKey, clientFlavor)
                    for _, path in ipairs(added) do
                        if slot[path] == nil then
                            local value = GetPath(seeded, path)
                            if themeKey == "kui" and GetPath(moduleProfile, path) ~= nil then
                                value = GetPath(moduleProfile, path)
                            end
                            slot[path] = PackValue(value)
                        end
                    end
                end
            end
        end

        -- 2) Live profile of the active theme: backfill only the added
        --    paths from that theme's own seed(). KUI Style is skipped: its
        --    live values are the player's own Retail settings.
        if activeTheme == "kui" then return end
        local seeded = SeededCopy(adapter, moduleProfile, activeTheme, clientFlavor)
        for _, path in ipairs(added) do
            local value = GetPath(seeded, path)
            if value ~= nil and value ~= GetPath(moduleProfile, path) then
                SetPath(moduleProfile, path, value)
            end
        end
    end)
    if not ok and KT.Print then
        KT:Print(Tr("Visual theme migration failed in %s: %s", moduleKey, tostring(err)))
    end
    -- A failure is not retried forever: the module keeps its current data.
    return true
end

function KT.VisualThemes:RunPendingThemeMigrations(state)
    local pending = state.pendingPathMigration
    if type(pending) ~= "table" then
        state.pendingPathMigration = nil
        return
    end
    for moduleKey in pairs(pending) do
        -- A module whose profile does not exist yet (addon disabled or not
        -- loaded) stays pending and is migrated the first time it appears.
        if self:MigrateAddedThemePaths(state, moduleKey) then
            pending[moduleKey] = nil
        end
    end
    if next(pending) == nil then state.pendingPathMigration = nil end
end

-- One-time: Retail and Forever default their Unit Frames bar texture to
-- "Blizzard Raid Bar". Slots/live profiles saved before the texture became
-- user-editable per style may still hold an older default, so reset them once.
local RAID_BAR_TEXTURE = "Blizzard Raid Bar"
local RAID_BAR_UNITS = { "player", "target", "focus", "pet", "boss", "totPet" }

function KT.VisualThemes:MigrateRaidBarDefault(state)
    if state.raidBarDefault20261002 then return end
    local adapter = self:GetModuleAdapter("unitframes")
    local moduleProfile = adapter and AdapterProfile(adapter)
    if not moduleProfile then return end -- retried once the module exists
    local slots = state.slots and state.slots.unitframes
    if type(slots) == "table" then
        for _, themeKey in ipairs({ "forever", "retail" }) do
            local slot = slots[themeKey]
            if type(slot) == "table" then
                for _, unit in ipairs(RAID_BAR_UNITS) do
                    local path = unit .. ".healthBarTexture"
                    if slot[path] ~= nil then slot[path] = RAID_BAR_TEXTURE end
                end
            end
        end
    end
    if state.active == "forever" or state.active == "retail" then
        for _, unit in ipairs(RAID_BAR_UNITS) do
            if type(moduleProfile[unit]) == "table" then
                moduleProfile[unit].healthBarTexture = RAID_BAR_TEXTURE
            end
        end
    end
    state.raidBarDefault20261002 = true
end

-- Forever's accent is #DC8560. Stored values (theme slots and, while Forever is the active
-- theme, the live module profiles) still hold the older gold/bronze, and seeds only run on
-- an explicit theme switch -- so push the new color once, for every Forever-owned path.
local FOREVER_ACCENT = { r = 0.862745, g = 0.521569, b = 0.376471, a = 1 }
local FOREVER_ACCENT_PATHS = {
    minimap = { borderColor = FOREVER_ACCENT },
    skin = {
        customBorderColor = FOREVER_ACCENT,
        ["accentColor.r"] = FOREVER_ACCENT.r, ["accentColor.g"] = FOREVER_ACCENT.g,
        ["accentColor.b"] = FOREVER_ACCENT.b, ["accentColor.a"] = 1,
    },
}

function KT.VisualThemes:MigrateForeverAccent(state)
    if state.foreverAccentDC8560 then return end
    -- Modules already migrated are remembered, so a module that does not
    -- exist yet only retries itself and never re-pushes the accent onto the
    -- modules that were done (the player may have changed them since).
    local done = type(state.foreverAccentDC8560Modules) == "table" and state.foreverAccentDC8560Modules or {}
    state.foreverAccentDC8560Modules = done
    local pending = false
    for moduleKey, paths in pairs(FOREVER_ACCENT_PATHS) do
        if not done[moduleKey] then
            local slot = type(state.slots) == "table" and type(state.slots[moduleKey]) == "table"
                and state.slots[moduleKey].forever or nil
            if type(slot) == "table" then
                for path, value in pairs(paths) do
                    slot[path] = DeepCopy(value)
                end
            end
            local moduleProfile = true
            if state.active == "forever" then
                local adapter = self:GetModuleAdapter(moduleKey)
                moduleProfile = adapter and AdapterProfile(adapter)
                if moduleProfile then
                    for path, value in pairs(paths) do
                        SetPath(moduleProfile, path, value)
                    end
                end
            end
            if moduleProfile then
                done[moduleKey] = true
            else
                pending = true -- retried once the module exists
            end
        end
    end
    if not pending then
        state.foreverAccentDC8560 = true
        state.foreverAccentDC8560Modules = nil
    end
end

function KT.VisualThemes:EnsureInitialized()
    local profile = KT.db and KT.db.profile
    if not profile then return nil end
    self:RepairLegacyState(profile)
    local state = self:InitSlots(profile)
    local version = tonumber(state.schemaVersion) or 0
    if version < 3 then
        local pending = {}
        for moduleKey in pairs(SCHEMA3_ADDED_PATH_PATTERNS) do pending[moduleKey] = true end
        state.pendingPathMigration = pending
    end
    state.schemaVersion = self.SCHEMA_VERSION
    if not self:IsKnownTheme(state.active) then state.active = "kui" end
    if not self:IsKnownTheme(state.requested) then state.requested = state.active end
    if state.pendingPathMigration ~= nil then
        self:RunPendingThemeMigrations(state)
    end
    self:MigrateRaidBarDefault(state)
    self:MigrateForeverAccent(state)
    return profile, state
end

function KT.VisualThemes:GetRenderedTheme()
    -- A preview drawing a style that is not applied yet (WithPreviewTheme).
    if self._previewTheme and self:IsKnownTheme(self._previewTheme) then
        return self._previewTheme
    end
    local profile = KT.db and KT.db.profile
    if profile then
        self:EnsureInitialized()
    end
    local state = profile and profile.visualTheme
    if state and self:IsKnownTheme(state.active) then
        return state.active
    end
    return "kui"
end

-- Runs fn(...) with GetRenderedTheme() answering themeKey, so a preview can
-- draw a style that is only chosen, not applied. Returns what fn returns.
function KT.VisualThemes:WithPreviewTheme(themeKey, fn, ...)
    local previous = self._previewTheme
    self._previewTheme = themeKey
    local results = { pcall(fn, ...) }
    self._previewTheme = previous
    if not results[1] then return nil end
    return unpack(results, 2)
end

-- A copy of `moduleKey`'s settings as `themeKey` would leave them, resolved the
-- way ApplyCurrentThemeToModule does: the player's own slot for that style,
-- else the style's seed, then validate. Nothing real is written.
function KT.VisualThemes:BuildPreviewProfile(moduleKey, themeKey)
    local profile = KT.db and KT.db.profile
    local adapter = self:GetModuleAdapter(moduleKey)
    local current = adapter and AdapterProfile(adapter)
    if not (profile and current and self:IsKnownTheme(themeKey)) then return nil end
    local copy = DeepCopy(current)
    local clientFlavor = GetClientFlavor()
    local ok = pcall(function()
        local slot = self:LoadSlot(profile, moduleKey, themeKey)
        if slot then
            ApplyPaths(copy, DeepCopy(slot))
        elseif themeKey ~= "kui" and type(adapter.seed) == "function" then
            adapter.seed(copy, themeKey, clientFlavor)
        end
        if type(adapter.validate) == "function" then
            adapter.validate(copy, themeKey, clientFlavor)
        end
    end)
    return ok and copy or nil, current
end

-- Where `target` sits in the profile (up to two levels deep), so it can be
-- swapped for its preview copy.
local function FindProfileSlot(profile, target)
    for key, value in pairs(profile) do
        if value == target then return profile, key end
    end
    for _, value in pairs(profile) do
        if type(value) == "table" then
            for key, child in pairs(value) do
                if child == target then return value, key end
            end
        end
    end
end

-- Like WithPreviewTheme, and the module's settings also read as that style's
-- own (sizes, portrait, colors...). The copy stands in for the real table only
-- for this synchronous call and is always put back, so nothing is saved.
function KT.VisualThemes:WithPreviewProfile(moduleKey, themeKey, fn, ...)
    local copy, current = self:BuildPreviewProfile(moduleKey, themeKey)
    local owner, key
    if copy then owner, key = FindProfileSlot(KT.db.profile, current) end
    if not owner then return self:WithPreviewTheme(themeKey, fn, ...) end
    owner[key] = copy
    local results = { pcall(self.WithPreviewTheme, self, themeKey, fn, ...) }
    owner[key] = current
    if not results[1] then return nil end
    return unpack(results, 2)
end

-- Fixed chrome identity for the Damage Meter header/border. Classic and
-- Retail share the same "Blizzard style" gold; kui keeps following the
-- player's own accent color (returns nil so callers fall back to it).
local DAMAGE_METER_CHROME_COLORS = {
    classic = { 1.00, 0.82, 0.10 },
    retail = { 1.00, 0.82, 0.10 },
    forever = { 0.862745, 0.521569, 0.376471 }, -- #DC8560
}

function KT.VisualThemes:GetDamageMeterAccentColor()
    local color = DAMAGE_METER_CHROME_COLORS[self:GetRenderedTheme()]
    if color then return color[1], color[2], color[3] end
    return nil
end

function KT.VisualThemes:GetRequestedTheme()
    local profile = KT.db and KT.db.profile
    local state = profile and profile.visualTheme
    if state and self:IsKnownTheme(state.requested) then
        return state.requested
    end
    return self:GetRenderedTheme()
end

function KT.VisualThemes:ApplyCurrentThemeToModule(moduleKey)
    local profile, state = self:EnsureInitialized()
    if not profile or type(moduleKey) ~= "string" then return false end
    local adapter = self:GetModuleAdapter(moduleKey)
    if not adapter then return false end

    local clientFlavor = GetClientFlavor()
    if not AdapterAvailable(adapter, clientFlavor) then return false end
    local moduleProfile = AdapterProfile(adapter)
    if not moduleProfile then return false end

    local activeTheme = state.active
    if state.applied[moduleKey] == activeTheme then
        -- Validate theme-owned fields even when the persisted applied marker
        -- says this module was already initialized. This repairs slots from
        -- older builds without requiring the player to switch away and back.
        if type(adapter.validate) == "function" then
            pcall(adapter.validate, moduleProfile, activeTheme, clientFlavor)
        end
        return true
    end

    -- The module's settings wear another style (a module profile copied
    -- while it was not loaded, AdoptModuleStyle): move it the way ApplyAll does.
    local wornTheme = state.applied[moduleKey]
    if self:IsKnownTheme(wornTheme) then
        local moved, moveErr = self:MoveModuleStyle(moduleKey, wornTheme, activeTheme)
        if not moved and KT.Print then
            KT:Print(Tr("Visual theme initialization failed in %s: %s", moduleKey, tostring(moveErr)))
        end
        return moved
    end

    local ok, err = pcall(function()
        local destination = self:LoadSlot(profile, moduleKey, activeTheme)
        if destination then
            ApplyPaths(moduleProfile, destination)
        elseif activeTheme ~= "kui" and type(adapter.seed) == "function" then
            adapter.seed(moduleProfile, activeTheme, clientFlavor)
        end
        if type(adapter.validate) == "function" then
            adapter.validate(moduleProfile, activeTheme, clientFlavor)
        end
    end)
    if not ok then
        if KT.Print then KT:Print(Tr("Visual theme initialization failed in %s: %s", moduleKey, tostring(err))) end
        return false
    end

    state.applied[moduleKey] = activeTheme
    return true
end

-- What a module profile (Profiles.lua) carries of the Visual Style: the style
-- its settings wear and its own look for each style. `profile` is a stored
-- profile, read as it is (the active one when nil).
function KT.VisualThemes:CaptureModuleStyle(moduleKey, profile)
    if type(moduleKey) ~= "string" or not self:GetModuleAdapter(moduleKey) then return nil end
    if profile == nil then profile = self:EnsureInitialized() end
    if type(profile) ~= "table" then return nil end
    local state = type(profile.visualTheme) == "table" and profile.visualTheme or nil
    local theme = state and state.active
    if not self:IsKnownTheme(theme) then theme = "kui" end
    local slots = state and type(state.slots) == "table" and state.slots[moduleKey] or nil
    return { theme = theme, slots = type(slots) == "table" and DeepCopy(slots) or {} }
end

-- ApplyAll's own post-steps for a module that keeps its own style choice: it
-- follows the style it moves to.
local STYLE_FOLLOWERS = {
    castbar = function(cb, targetTheme)
        local S = KT.CastBarStyles
        if S and S.labels[targetTheme] and cb.castbarStyle ~= targetTheme then S:Select(cb, targetTheme) end
    end,
    damagemeter = function(dm, targetTheme)
        dm.visualStyle = targetTheme
        dm.showBackground = true  -- every style draws its panel / frame (the old default was off)
        -- the extra windows wear the same look as the main one
        for _, win in ipairs(dm.windows or {}) do
            if type(win) == "table" then
                win.barTexture, win.showBackground = dm.barTexture, dm.showBackground
                win._ktDamageMeterThemeSlots, win._ktDamageMeterTheme = nil, targetTheme
            end
        end
    end,
    minimap = function(mm, targetTheme)
        -- The minimap wears the applied style: no forced ring or square frame,
        -- and no Minimap Style card left over for this style.
        mm.ringStyle, mm.squareStyle = nil, nil
        -- Each style's own shape: KUI square, the others round (adapter seed).
        mm.shape = targetTheme == "kui" and "SQUARE" or "ROUND"
        if type(mm.styleByTheme) == "table" then mm.styleByTheme[targetTheme] = nil end
    end,
}

local function FollowStyle(moduleKey, moduleProfile, targetTheme)
    local follow = STYLE_FOLLOWERS[moduleKey]
    if follow and type(moduleProfile) == "table" then pcall(follow, moduleProfile, targetTheme) end
end

-- Moves one module from the style its settings wear to another, like ApplyAll
-- does for every module: the current look is kept as fromTheme's slot, then
-- toTheme's slot (or its seed) is applied. On an error nothing is changed.
function KT.VisualThemes:MoveModuleStyle(moduleKey, fromTheme, toTheme)
    local profile, state = self:EnsureInitialized()
    local adapter = self:GetModuleAdapter(moduleKey)
    local clientFlavor = GetClientFlavor()
    local moduleProfile = AdapterAvailable(adapter, clientFlavor) and AdapterProfile(adapter) or nil
    if not (profile and moduleProfile and self:IsKnownTheme(fromTheme) and self:IsKnownTheme(toTheme)) then
        return false, "unavailable"
    end
    if fromTheme == toTheme then
        state.applied[moduleKey] = toTheme
        if type(adapter.validate) == "function" then pcall(adapter.validate, moduleProfile, toTheme, clientFlavor) end
        return true
    end

    local paths = {}
    if type(adapter.getOwnedPaths) == "function" then
        local ok, result = pcall(adapter.getOwnedPaths, fromTheme, clientFlavor, moduleProfile)
        if ok and type(result) == "table" then paths = result end
    end
    local before = CapturePaths(moduleProfile, paths)
    local slotBefore = DeepCopy(self:LoadSlot(profile, moduleKey, fromTheme))
    self:SaveSlot(profile, moduleKey, fromTheme, DeepCopy(before))

    local ok, err = pcall(function()
        local destination = self:LoadSlot(profile, moduleKey, toTheme)
        if destination then
            ApplyPaths(moduleProfile, destination)
        elseif type(adapter.seed) == "function" then
            adapter.seed(moduleProfile, toTheme, clientFlavor)
        end
        if type(adapter.validate) == "function" then
            adapter.validate(moduleProfile, toTheme, clientFlavor)
        end
    end)
    if not ok then
        ApplyPaths(moduleProfile, before)
        self:SaveSlot(profile, moduleKey, fromTheme, slotBefore)
        return false, err
    end
    FollowStyle(moduleKey, moduleProfile, toTheme)
    state.applied[moduleKey] = toTheme
    return true
end

-- Re-selecting a theme (same or different) resets the combo point choices to the
-- theme's defaults, even if a style had been picked in Unit Frames.
-- keepThemeHealth (ApplyAll): the health choice saved on the applied theme's
-- card (visualThemeHealth, already applied by the adapter) is kept.
function KT.VisualThemes:ResetComboDefaults(keepThemeHealth)
    -- Nameplates: selecting a theme drops a manually picked nameplate style preset (so the plates
    -- follow the theme again) and the enemy-plate sizes/dimensions saved under the previous one,
    -- exactly like clicking a preset tile in Nameplates > General. The adapter seed already set
    -- the theme's textures/border/colors.
    do
        local ad = self.GetModuleAdapter and self:GetModuleAdapter("nameplates")
        local P = ad and ad.getProfile and ad.getProfile()
        local _, kst = self:EnsureInitialized()
        local kuiTarget = kst and kst.active == "kui"
        -- KullThranUI Style keeps the player's own plate sizes: they are part
        -- of the kui slot, so going back to kui restores them instead of
        -- resetting them, and re-selecting kui with no slot changes nothing.
        local kuiSlot = kuiTarget and self:LoadSlot(KT.db.profile, "nameplates", "kui") or nil
        local tables = (not kuiTarget or kuiSlot) and { _G.KullThranUINameplatesDB, _G.KullThranUINameplatesDB_Forever, P } or {}
        local PREFIX = { "healthBar", "castBar", "cast", "enemyName", "level", "name", "classPower",
            "textSlot", "raidMarker", "rareElite", "targetArrow", "focusCast" }
        -- Preserve fields already restored by ApplyAll from the selected slot.
        local owned = {}
        for _, path in ipairs(ad and ad.getOwnedPaths and ad.getOwnedPaths() or {}) do
            owned[path:match("^[^.]+") or path] = true
        end
        local seen = {}
        for _, tbl in ipairs(tables) do
            if type(tbl) == "table" and not seen[tbl] then
                seen[tbl] = true
                tbl.nameplateStyle = nil
                for k in pairs(tbl) do
                    if type(k) == "string" and not owned[k] and not k:find("^friendly") then
                        for _, pre in ipairs(PREFIX) do
                            if k:sub(1, #pre) == pre then tbl[k] = nil; break end
                        end
                    end
                end
                tbl.classPowerPos = "bottom"
            end
        end
        if kuiTarget and kuiSlot and P then ApplyPaths(P, kuiSlot) end
        if ad and ad.validate and P then pcall(ad.validate, P) end
        if type(KT.RefreshNameplateTheme) == "function" then pcall(KT.RefreshNameplateTheme) end
    end
    -- Minimap: selecting a theme overwrites any manual ring / square frame / Minimap
    -- Style choice and puts the theme's shape: KUI square, the others round (their ring).
    local mm = KT.db and KT.db.profile and KT.db.profile.minimap
    if type(mm) == "table" then
        local _, mst = self:EnsureInitialized()
        local mth = mst and mst.active
        mm.ringStyle, mm.squareStyle = nil, nil
        if type(mm.styleByTheme) == "table" and mth then mm.styleByTheme[mth] = nil end
        if mth == "kui" then
            mm.shape = "SQUARE"
        elseif mth == "forever" or mth == "retail" or mth == "classic" then
            mm.shape = "ROUND"
        end
        local MM = KT.GetModule and KT:GetModule("Minimap", true)
        if MM and MM.Refresh then pcall(MM.Refresh, MM) end
    end
    -- Party Frames: selecting a theme drops a style picked on the Party
    -- Frames page, so the frames follow the chosen Visual Style again.
    local pf = KT.db and KT.db.profile and KT.db.profile.partyFrames
    if type(pf) == "table" and pf.partyFrameStyle ~= nil then
        pf.partyFrameStyle = nil
        local PF = KT.GetModule and KT:GetModule("PartyFrames", true)
        if PF and PF.RefreshAll and not (InCombatLockdown and InCombatLockdown()) then pcall(PF.RefreshAll, PF) end
    end
    local uf = KT.db and KT.db.profile and KT.db.profile.unitFrames
    if type(uf) ~= "table" then return end
    uf.comboUnderFrame = nil
    uf.comboTargetStyle = nil
    uf.comboRingArt = nil
    -- Forever/Retail: health bar fill back to the theme's reference green.
    local _, st = self:EnsureInitialized()
    local th = st and st.active
    if th == "forever" or th == "retail" then
        -- modern PvP icon is the default here: drop any stored player/target style
        uf.pvpIconStyle = nil
        uf.pvpIconStyleTarget = nil
        local root = KT.db.profile
        local saved = keepThemeHealth and type(root.visualThemeHealth) == "table" and root.visualThemeHealth[th]
        if type(saved) ~= "table" then
            for _, key in ipairs({ "player", "target" }) do
                uf[key] = type(uf[key]) == "table" and uf[key] or {}
                uf[key].customFillColor = { r = 0.57, g = 1.00, b = 0.235 }
                uf[key].healthClassColored = false
            end
            if type(root.visualThemeHealth) == "table" then root.visualThemeHealth[th] = nil end
        end
    end
    if type(KT.RefreshComboUnderFrame) == "function" then pcall(KT.RefreshComboUnderFrame) end
end

-- Unit frame positions are offsets in the frame's own scaled space, so a
-- theme that changes frameScale would move every saved position. Capture the
-- live on-screen anchor before the switch and rewrite the saved offsets so
-- each frame stays where the player put it.
local UNIT_FRAME_GLOBALS = {
    player = "KullThranUI_UF_Player",
    target = "KullThranUI_UF_Target",
    focus = "KullThranUI_UF_Focus",
    pet = "KullThranUI_UF_Pet",
}

local function AnchorFactors(point)
    point = point or "CENTER"
    local ax = point:find("LEFT") and 0.5 or (point:find("RIGHT") and -0.5 or 0)
    local ay = point:find("TOP") and -0.5 or (point:find("BOTTOM") and 0.5 or 0)
    return ax, ay
end

-- storedOnly: the saved positions and scales were just replaced (a module
-- profile copy), so only the sizes are read from the frames on screen.
local function CaptureUnitFramePlacement(storedOnly)
    local uf = KT.db and KT.db.profile and KT.db.profile.unitFrames
    if type(uf) ~= "table" or type(uf.positions) ~= "table" then return nil end
    local snapshot = {}
    for key, globalName in pairs(UNIT_FRAME_GLOBALS) do
        local frame = _G[globalName]
        local pos = uf.positions[key]
        local settings = type(uf[key]) == "table" and uf[key] or nil
        if type(pos) == "table" and pos.point then
            local scale = ((settings and settings.frameScale) or 100) / 100
            local x, y = pos.x or 0, pos.y or 0
            local w, h, rpt = 0, 0, nil
            if frame and frame.GetPoint and frame.GetScale then
                local pt, rel, livePoint, fx, fy = frame:GetPoint(1)
                if not storedOnly and pt == pos.point and (rel == nil or rel == UIParent)
                    and type(fx) == "number" and type(fy) == "number" then
                    x, y, rpt = fx, fy, livePoint
                end
                local live = frame:GetScale()
                if not storedOnly and type(live) == "number" and live > 0 then scale = live end
                w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
            end
            snapshot[key] = { point = pos.point, relativePoint = rpt or pos.relativePoint or pos.point,
                x = x, y = y, scale = scale, w = w, h = h }
        end
    end
    return snapshot
end

-- Frames placed around the Player or Target (ToT, Pet, Focus, Focus Target,
-- Boss, Combat Res) keep their gap when a theme changes the player or target
-- frameScale: RestoreUnitFramePlacement keeps each frame's anchor still while
-- it grows or shrinks around it, so a neighbour within FOLLOW_RANGE moves as
-- much as the part of that frame nearest to it.
local FOLLOW_RANGE = 250
local FOLLOWERS = { "targettarget", "pet", "focus", "focustarget", "boss" }

-- Where a frame's `point` sits on screen, in UIParent units (offsets are in
-- the frame's own scaled units).
local function ScreenPoint(pos, scale)
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local rel = pos.relativePoint or pos.point or "CENTER"
    local rx = rel:find("LEFT") and 0 or (rel:find("RIGHT") and W or W / 2)
    local ry = rel:find("TOP") and H or (rel:find("BOTTOM") and 0 or H / 2)
    return rx + (pos.x or 0) * scale, ry + (pos.y or 0) * scale
end

local function FollowScaledFrames(snapshot, uf)
    local parents = {}
    for _, key in ipairs({ "player", "target" }) do
        local old = snapshot[key]
        local settings = type(uf[key]) == "table" and uf[key] or nil
        local newScale = ((settings and settings.frameScale) or 100) / 100
        if old and old.w > 0 and old.h > 0 and newScale > 0 and math.abs(newScale - old.scale) > 0.0001 then
            local px, py = ScreenPoint(old, old.scale)
            local ax, ay = AnchorFactors(old.point)
            parents[#parents + 1] = {
                cx = px + ax * old.w * old.scale, cy = py + ay * old.h * old.scale,      -- old centre
                nx = px + ax * old.w * newScale, ny = py + ay * old.h * newScale,        -- new centre
                hw = old.w * old.scale / 2, hh = old.h * old.scale / 2, k = newScale / old.scale,
            }
        end
    end
    if #parents == 0 then return end

    -- The shift of the nearest point of the nearest parent within reach of (qx, qy).
    local function Shift(qx, qy)
        local best, bestDist
        for _, p in ipairs(parents) do
            local dx = math.max(math.abs(qx - p.cx) - p.hw, 0)
            local dy = math.max(math.abs(qy - p.cy) - p.hh, 0)
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist <= FOLLOW_RANGE and (not bestDist or dist < bestDist) then best, bestDist = p, dist end
        end
        if not best then return nil end
        local ex = math.max(-best.hw, math.min(best.hw, qx - best.cx))
        local ey = math.max(-best.hh, math.min(best.hh, qy - best.cy))
        return best.nx + ex * best.k - (best.cx + ex), best.ny + ey * best.k - (best.cy + ey)
    end
    -- Anchored to a unit frame (relativeTo), a position follows it by itself.
    local function Move(pos, scale)
        if type(pos) ~= "table" or not pos.point or pos.relativeTo then return end
        local dx, dy = Shift(ScreenPoint(pos, scale))
        if dx then
            pos.x, pos.y = (pos.x or 0) + dx / scale, (pos.y or 0) + dy / scale
        end
    end

    local editFrames = KT.db.profile.editMode and KT.db.profile.editMode.frames
    for _, key in ipairs(FOLLOWERS) do
        local settings = type(uf[key]) == "table" and uf[key] or nil
        local scale = ((settings and settings.frameScale) or 100) / 100
        Move(uf.positions[key], scale)
        Move(type(editFrames) == "table" and editFrames["unitframes_" .. key], scale)
    end
    local enhancements = KT.db.profile.enhancements
    Move(type(enhancements) == "table" and enhancements.combatRez, 1)
end

local function RestoreUnitFramePlacement(snapshot)
    local uf = KT.db and KT.db.profile and KT.db.profile.unitFrames
    if type(snapshot) ~= "table" or type(uf) ~= "table" or type(uf.positions) ~= "table" then return end
    local editFrames = KT.db.profile.editMode and KT.db.profile.editMode.frames
    for key, old in pairs(snapshot) do
        local settings = type(uf[key]) == "table" and uf[key] or nil
        local newScale = ((settings and settings.frameScale) or 100) / 100
        if newScale > 0 and math.abs(newScale - old.scale) > 0.0001 then
            -- Keep the anchored point (the corner or edge the player placed, e.g. the
            -- TOPLEFT of the focus frame under the player's auras) on the same screen
            -- spot. Keeping the centre instead made a frame whose size changes with
            -- the style slide sideways: screen position = scale * offset.
            local nx = old.x * old.scale / newScale
            local ny = old.y * old.scale / newScale
            local pos = uf.positions[key]
            if type(pos) == "table" then
                pos.x, pos.y = nx, ny
                if pos.scale then pos.scale = newScale end
            end
            local saved = type(editFrames) == "table" and editFrames["unitframes_" .. key]
            if type(saved) == "table" and saved.point == old.point then
                saved.x, saved.y = nx, ny
                if saved.scale then saved.scale = newScale end
            end
        end
    end
    FollowScaledFrames(snapshot, uf)
end

-- A module's settings were just replaced by a copy that wears style.theme
-- (CaptureModuleStyle of the profile it came from). The copy's look for each
-- style replaces this module's slots, and the module moves to this profile's
-- style. Without a style (strings exported before it travelled) nothing changes.
function KT.VisualThemes:AdoptModuleStyle(moduleKey, style)
    if type(style) ~= "table" or not self:IsKnownTheme(style.theme) then return false end
    local profile, state = self:EnsureInitialized()
    if not (profile and self:GetModuleAdapter(moduleKey)) then return false end

    local slots = {}
    for themeKey, slot in pairs(type(style.slots) == "table" and style.slots or {}) do
        if self:IsKnownTheme(themeKey) and type(slot) == "table" then slots[themeKey] = DeepCopy(slot) end
    end
    state.slots[moduleKey] = slots
    -- The copy wears its own style until it is moved; a module that is not
    -- loaded is moved by ApplyCurrentThemeToModule when it appears.
    state.applied[moduleKey] = style.theme

    local placement = moduleKey == "unitframes" and style.theme ~= state.active
        and CaptureUnitFramePlacement(true) or nil
    local moved = self:MoveModuleStyle(moduleKey, style.theme, state.active)
    if moved and placement then RestoreUnitFramePlacement(placement) end
    return true
end

-- noReload: write the style's settings but leave the reload to the caller
-- (the Installer applies everything with one reload when it finishes).
function KT.VisualThemes:ApplyAll(targetTheme, noReload)
    if not self:IsKnownTheme(targetTheme) then
        if KT.Print then KT:Print(Tr("Unknown visual theme: %s", tostring(targetTheme))) end
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        if KT.Print then KT:Print(Tr("Visual themes cannot be changed during combat.")) end
        return false
    end

    local profile, state = self:EnsureInitialized()
    if not profile then
        if KT.Print then KT:Print(Tr("The profile is not ready yet.")) end
        return false
    end

    local currentTheme = state.active
    if targetTheme == currentTheme then return true end

    local registry, order = self:GetAllAdapters()
    local clientFlavor = GetClientFlavor()
    local slotBackup = DeepCopy(state.slots)
    local appliedBackup = DeepCopy(state.applied)
    local rollback = {}
    local placement = CaptureUnitFramePlacement()

    for _, moduleKey in ipairs(order or {}) do
        local adapter = registry[moduleKey]
        if AdapterAvailable(adapter, clientFlavor) then
            local moduleProfile = AdapterProfile(adapter)
            if moduleProfile then
                local paths = {}
                if type(adapter.getOwnedPaths) == "function" then
                    local ok, result = pcall(adapter.getOwnedPaths, currentTheme, clientFlavor, moduleProfile)
                    if ok and type(result) == "table" then paths = result end
                end

                rollback[#rollback + 1] = {
                    profile = moduleProfile,
                    data = CapturePaths(moduleProfile, paths),
                }
                self:SaveSlot(profile, moduleKey, currentTheme, CapturePaths(moduleProfile, paths))

                local ok, err = pcall(function()
                    local destination = self:LoadSlot(profile, moduleKey, targetTheme)
                    if destination then
                        ApplyPaths(moduleProfile, destination)
                    elseif type(adapter.seed) == "function" then
                        adapter.seed(moduleProfile, targetTheme, clientFlavor)
                    end
                    if type(adapter.validate) == "function" then
                        adapter.validate(moduleProfile, targetTheme, clientFlavor)
                    end
                end)

                if not ok then
                    for index = #rollback, 1, -1 do
                        ApplyPaths(rollback[index].profile, rollback[index].data)
                    end
                    state.slots = slotBackup
                    state.applied = appliedBackup
                    state.requested = currentTheme
                    if KT.Print then
                        KT:Print(Tr("Visual theme failed in %s: %s", moduleKey, tostring(err)))
                    end
                    return false
                end
                state.applied[moduleKey] = targetTheme
            else
                state.applied[moduleKey] = nil
            end
        else
            state.applied[moduleKey] = nil
        end
    end

    state.requested = targetTheme
    state.active = targetTheme
    state.schemaVersion = self.SCHEMA_VERSION
    RestoreUnitFramePlacement(placement)
    self:ResetComboDefaults(true)

    -- Every module that keeps its own "style" choice follows the general style as well
    -- (a theme's saved slot may remember a different pick made earlier).
    local chatDb = profile.chat
    if type(chatDb) == "table" and type(chatDb.styleByTheme) == "table" then chatDb.styleByTheme[targetTheme] = nil end
    -- The Experience Bar wears the new style's own art (its card picks are per style).
    local xpDb = profile.experienceBar
    if type(xpDb) == "table" and type(xpDb.styleByTheme) == "table" then xpDb.styleByTheme[targetTheme] = nil end
    for _, moduleKey in ipairs({ "damagemeter", "castbar", "minimap" }) do
        FollowStyle(moduleKey, AdapterProfile(registry[moduleKey]), targetTheme)
    end
    pcall(function()
        for _, tbl in ipairs({ _G.KullThranUINameplatesDB, _G.KullThranUINameplatesDB_Forever }) do
            if type(tbl) == "table" then tbl.nameplateStyle = nil end
        end
    end)
    pcall(function()
        local pf = KT.GetModule and KT:GetModule("PartyFrames", true)
        if pf and pf.db then pf.db.partyFrameStyle = nil end
    end)

    if noReload then return true end

    -- The Installer resumes on its Visual Style page after this reload.
    local installer = KT.GetModule and KT:GetModule("Installer", true)
    if installer and installer.PrepareStyleReload then installer:PrepareStyleReload() end

    if type(_G.ReloadUI) == "function" then
        _G.ReloadUI()
    end
    return true
end

function KT.VisualThemes:RequestApply(themeKey)
    if not self:IsKnownTheme(themeKey) then return false end
    if themeKey == self:GetRenderedTheme() then
        self:ResetComboDefaults()
        if KT.Print then KT:Print(Tr("Combo points restored to this theme's defaults.")) end
        return true
    end

    local catalog = self:GetThemeCatalog()
    local theme = catalog[themeKey]
    StaticPopupDialogs.KT_VISUAL_THEME_CONFIRM = {
        text = Tr("Apply %s and reload the interface?"),
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function(_, data)
            if data then KT.VisualThemes:ApplyAll(data) end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("KT_VISUAL_THEME_CONFIRM", Tr(theme.name), nil, themeKey)
    return true
end
