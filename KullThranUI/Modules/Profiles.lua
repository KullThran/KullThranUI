local addonName, addonNS = ...
local KT = LibStub("AceAddon-3.0"):GetAddon("KullThranUI")
local ns = _G.KullThranUI_NS or addonNS or {}
local LibDeflate = LibStub("LibDeflate", true)
local Mod = KT:NewModule("Profiles")

local function LText(text)
    local L = KT and KT.GetLocale and KT:GetLocale()
    return (L and L[text]) or text
end

local EXPORT_PREFIX = "!KTUI_"
local CDM_EXPORT_PREFIX = "!KTCDM_"
local PROFILE_BRIDGE_VERSION = 1

-- Per-display scale settings: never exported, never replaced by an import.
local LOCAL_SCALE_KEYS = {
    "uiScale", "autoResolutionScale", "useBlizzardUIScale", "uiScaleInitialized",
    "uiScaleUserSet", "uiScaleOwnershipMigrated",
}

-- State of this installation (installer and conflict popups, tracked progress
-- bars, the DandersFrames bridge): never exported, kept by a full import.
local LOCAL_PROFILE_KEYS = { "installer", "conflictDetector", "progressBars", "dandersIntegration" }

-- What playing leaves inside a profile: the chat history (whispers included) and
-- the Damage Meter's saved fights, with other players' names. It never travels:
-- not in a string, not from another profile, and every import keeps the player's.
-- The fights are kept per character now (Enhancements_DamageMeter.lua); the path
-- stays for older strings and for a profile whose fights have not moved yet.
local PERSONAL_DATA_PATHS = {
    { "chat", "history" },
    { "enhancements", "damageMeter", "savedCombatHistory" },
    { "enhancements", "mplusTracker", "dungeonRun" },
    { "enhancements", "mplusTracker", "lastNewRun" },
}

local function GetPersonalDataOwner(root, path, create)
    local node = root
    for index = 1, #path - 1 do
        if type(node) ~= "table" then return nil end
        local child = node[path[index]]
        if type(child) ~= "table" then
            if not create then return nil end
            child = {}
            node[path[index]] = child
        end
        node = child
    end
    return type(node) == "table" and node or nil
end

local function TakePersonalData(root)
    local state = {}
    for index, path in ipairs(PERSONAL_DATA_PATHS) do
        local owner = GetPersonalDataOwner(root, path)
        state[index] = owner and owner[path[#path]]
    end
    return state
end

-- With no state it only drops what the data brings.
local function PutPersonalData(root, state)
    for index, path in ipairs(PERSONAL_DATA_PATHS) do
        local value = state and state[index]
        local owner = GetPersonalDataOwner(root, path, value ~= nil)
        if owner then owner[path[#path]] = value end
    end
end

-- style: the module's Visual Style adapter (ThemeEngine): a module copy carries
-- the style its settings wear and its own look for each style.
-- unlock: patterns of its Unlock Mode elements. editMode.frames holds a copy of
-- every element's position (the only one of some: Blizzard frames, Chat, Bags,
-- Resource Bars...), plus its size override and snap target; a module copy
-- carries the entries of its own elements. unlockExclude: keys of a child module.
local MODULE_DEFS = {
    {
        id = "general",
        label = "General",
        -- UI scale stays out of shared strings: it belongs to each player's display.
        keys = { "globalFont", "language", "menuCustomWidth", "menuCustomHeight", "editMode" },
        -- Accept keys emitted by older General module strings, but do not put
        -- them in new exports now that they belong to their own page scopes.
        importKeys = { "skin", "objectiveTracker", "blizzframes", "externalAddons", "uufIntegration" },
    },
    { id = "skins", label = "Skins", keys = { "skin" }, style = "skin" },
    { id = "minimap", label = "Minimap", keys = { "minimap", "minimapButton" }, style = "minimap" },
    { id = "actionbars", label = "Action Bars", keys = { "actionbars", "blizzframes" }, style = "actionbars",
        unlock = { "^queue_status$", "^zone_ability$", "^mirror_timer$", "^durability_frame$", "^group_loot_roll$" } },
    { id = "unitframes", label = "Unit Frames", keys = { "unitFrames", "visualThemeHealth" }, style = "unitframes",
        unlock = { "^unitframes_", "^UF_ACTIVE_STANCE$" } },
    { id = "partyframes", label = "Party Frames", keys = { "partyFrames" }, style = "partyframes", unlock = { "^PARTYFRAMES_" } },
    { id = "cooldownmanager", label = "Cooldown Manager", keys = { "cooldownManager" }, external = { "spellDurations" },
        style = "cooldownmanager", unlock = { "^CDM_", "^TBB_" } },
    { id = "resourcebars", label = "Resource Bars", keys = { "resourceBars" }, style = "resourcebars", unlock = { "^resource_bars" } },
    { id = "buffs", label = "Buffs & Debuffs", keys = { "buffsAndDebuffs" }, unlock = { "^KT_CUSTOM_BUFFS$", "^KT_CUSTOM_DEBUFFS$" } },
    { id = "interrupts", label = "Interrupts", keys = { "interruptsGlow" } },
    { id = "castbar", label = "Cast Bar", keys = { "castbar" }, style = "castbar", unlock = { "^castbar_player$" } },
    { id = "chat", label = "Chat", keys = { "chat" }, unlock = { "^kullthran_chat_window$" } },
    { id = "bags", label = "Bags", keys = { "bags" }, nested = { skin = { "bagsColorMode", "bagsColor" } }, unlock = { "^kullthran_bags_window$" } },
    { id = "tooltip", label = "Tooltip", keys = { "tooltip" } },
    { id = "enhancements", label = "Enhancements", keys = { "enhancements", "friendListTypography" }, omit = { enhancements = { damageMeter = true, mplusTracker = true } },
        unlock = { "^ENH_" }, unlockExclude = { "^ENH_DAMAGE_METER", "^ENH_MYTHIC_PLUS_TRACKER$" } },
    { id = "damagemeter", label = "Damage Meter", keys = {}, nested = { enhancements = { "damageMeter" } }, style = "damagemeter", unlock = { "^ENH_DAMAGE_METER" } },
    { id = "mythicplustimer", label = "Mythic+ Timer", keys = {}, nested = { enhancements = { "mplusTracker" } }, unlock = { "^ENH_MYTHIC_PLUS_TRACKER$" } },
    { id = "objectivetracker", label = "Objective Tracker", keys = { "objectiveTracker" } },
    { id = "kuimove", label = "KUIMove", keys = { "kuiMove" }, importKeys = { "kuiMove", "blizzMove", "BlizzMove", "KUIMove" } },
    { id = "cursor", label = "Cursor", keys = { "cursor" } },
    { id = "teleportmenu", label = "Teleport Menu", keys = { "teleportMenu" } },
    { id = "armory", label = "Armory", keys = { "armory" }, importKeys = { "inspectArmory" } },
    { id = "inspectarmory", label = "Inspect Armory", keys = { "inspectArmory" } },
    { id = "dragonriding", label = "Dragon Riding", keys = { "dragonRiding" }, unlock = { "^dragonriding_" } },
    { id = "expbar", label = "Experience Bar", keys = { "experienceBar" }, unlock = { "^experience_bar$" } },
    { id = "progressbars", label = "Progress Bars", keys = { "progressBars" }, external = { "spellDurations" } },
    { id = "external", label = "External Addons", keys = { "externalAddons", "uufIntegration" }, unlock = { "^uuf_" } },
    { id = "nameplates", label = "Nameplates", keys = {}, external = { "nameplates" }, style = "nameplates" },
    { id = "aurareminders", label = "Aura Reminders", keys = {}, external = { "auraReminders" }, unlock = { "^KUIAR_" } },
}

local LEGACY_MODULE_DEFS = {}

-- Option pages do not always map one-to-one to a stored module. Enhancements,
-- for example, contains two independently exportable children. Keeping this
-- map beside MODULE_DEFS makes the page integration declarative and prevents
-- every options addon from implementing its own profile logic.
local PAGE_PROFILE_SCOPES = {
    skins = { "skins" },
    minimap = { "minimap" },
    actionbars = { "actionbars" },
    unitframes = { "unitframes" },
    partyframes = { "partyframes" },
    cooldownmanager = { "cooldownmanager" },
    resourcebars = { "resourcebars" },
    buffs = { "buffs" },
    castbar = { "castbar" },
    chat = { "chat" },
    bags = { "bags" },
    tooltip = { "tooltip" },
    enhancements = { "enhancements", "damagemeter", "mythicplustimer" },
    damagemeter = { "damagemeter" },
    mythicplustimer = { "mythicplustimer" },
    objectivetracker = { "objectivetracker" },
    cursor = { "cursor" },
    teleportmenu = { "teleportmenu" },
    armory = { "armory" },
    inspectarmory = { "inspectarmory" },
    dragonriding = { "dragonriding" },
    expbar = { "expbar" },
    progressbars = { "progressbars" },
    nameplates = { "nameplates" },
    aurareminders = { "aurareminders" },
}

local MODULE_BY_ID = {}
for _, def in ipairs(MODULE_DEFS) do
    MODULE_BY_ID[def.id] = def
end
for id, def in pairs(LEGACY_MODULE_DEFS) do
    MODULE_BY_ID[id] = def
end

local MAIN_BAR_KEYS = {
    cooldowns = true,
    utility = true,
    buffs = true,
}

local TALENT_AWARE_BAR_TYPES = {
    cooldowns = true,
    utility = true,
}

local CDM_SPELL_KEYS = {
    trackedSpells = true,
    extraSpells = true,
    removedSpells = true,
    dormantSpells = true,
    customSpells = true,
}

-- Per-specialization Cooldown Manager data: a module copy carries the layout only.
local CDM_SPEC_DATA_KEYS = {
    specProfiles = true,
    activeSpecKey = true,
    spec = true,
    barGlows = true,
    trackedBuffBars = true,
    tbbPositions = true,
}

local function DeepCopy(src)
    if type(src) ~= "table" then
        return src
    end

    local copy = {}
    for key, value in pairs(src) do
        copy[DeepCopy(key)] = DeepCopy(value)
    end
    return copy
end

local function WipeTable(tbl)
    if type(tbl) ~= "table" then
        return
    end

    for key in pairs(tbl) do
        tbl[key] = nil
    end
end

-- Text format of exported profiles; changing it would break existing strings.
-- Values: s<len>:<bytes>, n<number>;, T, F, N.
-- Tables: { array items, then K<key><value> pairs, closed by }.
local Serializer = {}

local writers = {}

local function WriteValue(value, out)
    local write = writers[type(value)]
    if write then write(value, out) end
end

function writers.string(value, out)
    out[#out + 1] = "s" .. #value .. ":"
    out[#out + 1] = value
end

function writers.number(value, out)
    out[#out + 1] = "n" .. tostring(value) .. ";"
end

function writers.boolean(value, out)
    out[#out + 1] = value and "T" or "F"
end

writers["nil"] = function(_, out)
    out[#out + 1] = "N"
end

function writers.table(value, out)
    local arrayLength = #value
    out[#out + 1] = "{"
    for i = 1, arrayLength do
        -- A value with no format (function, userdata) still takes its slot,
        -- or the following items would shift down one index.
        if writers[type(value[i])] then
            WriteValue(value[i], out)
        else
            out[#out + 1] = "N"
        end
    end
    for key, child in pairs(value) do
        local inArrayPart = type(key) == "number" and key >= 1 and key <= arrayLength and key == math.floor(key)
        -- A key written without its value would make the reader take the next
        -- tag as the value: skip pairs that cannot be written whole.
        if not inArrayPart and writers[type(key)] and writers[type(child)] then
            out[#out + 1] = "K"
            WriteValue(key, out)
            WriteValue(child, out)
        end
    end
    out[#out + 1] = "}"
end

-- Each reader takes the text and the position of its tag, and returns the value
-- and the position after it. Damaged text raises, and Deserialize turns that into nil.
local readers = {}

local function ReadValue(text, position)
    local read = readers[text:sub(position, position)]
    if read then return read(text, position) end
    return nil, position + 1
end

readers.s = function(text, position)
    local colon = text:find(":", position + 1, true)
    local byteCount = colon and tonumber(text:sub(position + 1, colon - 1))
    if not byteCount then error("damaged string field", 0) end
    return text:sub(colon + 1, colon + byteCount), colon + byteCount + 1
end

readers.n = function(text, position)
    local stop = text:find(";", position + 1, true)
    if not stop then error("damaged number field", 0) end
    return tonumber(text:sub(position + 1, stop - 1)), stop + 1
end

readers.T = function(_, position) return true, position + 1 end
readers.F = function(_, position) return false, position + 1 end
readers.N = function(_, position) return nil, position + 1 end

readers["{"] = function(text, position)
    local result, nextIndex, cursor = {}, 1, position + 1
    while cursor <= #text do
        local tag = text:sub(cursor, cursor)
        if tag == "}" then return result, cursor + 1 end
        local key, value
        if tag == "K" then
            key, cursor = ReadValue(text, cursor + 1)
            value, cursor = ReadValue(text, cursor)
            if key ~= nil then result[key] = value end
        else
            value, cursor = ReadValue(text, cursor)
            result[nextIndex] = value
            nextIndex = nextIndex + 1
        end
    end
    error("unclosed table", 0)
end

function Serializer.Serialize(tbl)
    local out = {}
    WriteValue(tbl, out)
    return table.concat(out)
end

function Serializer.Deserialize(serialized)
    if not serialized or serialized == "" then return nil end
    local ok, value = pcall(ReadValue, serialized, 1)
    if ok then return value end
    return nil
end

local function DeepCopyCDMLayoutOnly(source)
    if type(source) ~= "table" then
        return source
    end

    local copy = {}
    for key, value in pairs(source) do
        if not CDM_SPEC_DATA_KEYS[key] then
            if key == "cdmBars" and type(value) == "table" then
                local barsCopy = {}
                for barKey, barValue in pairs(value) do
                    if barKey == "bars" and type(barValue) == "table" then
                        local barList = {}
                        for index, barData in ipairs(barValue) do
                            local barCopy = {}
                            for field, fieldValue in pairs(barData) do
                                if not CDM_SPELL_KEYS[field] then
                                    barCopy[field] = DeepCopy(fieldValue)
                                end
                            end
                            barList[index] = barCopy
                        end
                        barsCopy[barKey] = barList
                    else
                        barsCopy[barKey] = DeepCopy(barValue)
                    end
                end
                copy[key] = barsCopy
            else
                copy[key] = DeepCopy(value)
            end
        end
    end

    return copy
end

-- Loading or importing the Cooldown Manager module brings a layout only: this
-- profile keeps its per-spec data and the spell lists of each bar, matched by
-- bar key. The replaced table is dropped, so its values are moved, not copied.
local function KeepCDMSpellData(current, applied)
    if type(current) ~= "table" or type(applied) ~= "table" then
        return applied
    end

    for key in pairs(CDM_SPEC_DATA_KEYS) do
        applied[key] = current[key]
    end

    local currentBars = type(current.cdmBars) == "table" and current.cdmBars.bars
    local appliedBars = type(applied.cdmBars) == "table" and applied.cdmBars.bars
    if type(currentBars) == "table" and type(appliedBars) == "table" then
        local ownBars = {}
        for _, barData in ipairs(currentBars) do
            if type(barData) == "table" and barData.key ~= nil then
                ownBars[barData.key] = barData
            end
        end
        for _, barData in ipairs(appliedBars) do
            local own = type(barData) == "table" and barData.key ~= nil and ownBars[barData.key]
            if own then
                for field in pairs(CDM_SPELL_KEYS) do
                    barData[field] = own[field]
                end
            end
        end
    end

    return applied
end

local function CopyDefinitionRootValue(definition, rootKey, value)
    local copy
    if rootKey == "cooldownManager" then
        copy = DeepCopyCDMLayoutOnly(value)
    else
        copy = DeepCopy(value)
    end
    local omitted = definition.omit and definition.omit[rootKey]
    if type(copy) == "table" and type(omitted) == "table" then
        for childKey in pairs(omitted) do
            copy[childKey] = nil
        end
    end
    return copy
end

-- The Unlock Mode entries of a module's elements (MODULE_DEFS `unlock`).
local UNLOCK_STORES = { "frames", "sizes", "snapTargets" }

local function IsModuleUnlockKey(definition, key)
    if type(key) ~= "string" then return false end
    for _, pattern in ipairs(definition.unlock or {}) do
        if key:find(pattern) then
            for _, skip in ipairs(definition.unlockExclude or {}) do
                if key:find(skip) then return false end
            end
            return true
        end
    end
    return false
end

local function CaptureModuleUnlock(definition, root)
    if type(definition.unlock) ~= "table" or type(root) ~= "table" then return nil end
    local editMode = type(root.editMode) == "table" and root.editMode or {}
    local captured = {}
    for _, storeKey in ipairs(UNLOCK_STORES) do
        local copy = {}
        for key, value in pairs(type(editMode[storeKey]) == "table" and editMode[storeKey] or {}) do
            if IsModuleUnlockKey(definition, key) then copy[key] = DeepCopy(value) end
        end
        captured[storeKey] = copy
    end
    return captured
end

-- The module's entries become the copy's: an element the copy has no entry
-- for is at its default there. The tables are changed in place, Unlock Mode
-- keeps a reference to them. Without `unlock` (older strings) nothing changes.
local function ApplyModuleUnlock(definition, root, unlock)
    if type(definition.unlock) ~= "table" or type(unlock) ~= "table" or type(root) ~= "table" then return false end
    if type(root.editMode) ~= "table" then root.editMode = {} end
    for _, storeKey in ipairs(UNLOCK_STORES) do
        local incoming = unlock[storeKey]
        if type(incoming) == "table" then
            if type(root.editMode[storeKey]) ~= "table" then root.editMode[storeKey] = {} end
            local store = root.editMode[storeKey]
            for key in pairs(store) do
                if IsModuleUnlockKey(definition, key) then store[key] = nil end
            end
            for key, value in pairs(incoming) do
                if IsModuleUnlockKey(definition, key) then store[key] = DeepCopy(value) end
            end
        end
    end
    return true
end

local function GetVisualThemes()
    return KT and KT.VisualThemes
end

-- The Visual Style the module's settings wear and its look for each style.
local function CaptureModuleStyle(definition, profile)
    local themes = GetVisualThemes()
    if not (definition.style and themes and themes.CaptureModuleStyle) then return nil end
    local ok, style = pcall(themes.CaptureModuleStyle, themes, definition.style, profile)
    return ok and style or nil
end

local function GetMetaDB()
    if not KT or not KT.db then
        return nil
    end

    KT.db.global = KT.db.global or {}
    KT.db.global.profileManager = KT.db.global.profileManager or {
        specAssignments = {},
        characterSpecAssignments = {},
    }
    KT.db.global.profileManager.specAssignments = KT.db.global.profileManager.specAssignments or {}
    KT.db.global.profileManager.characterSpecAssignments = KT.db.global.profileManager.characterSpecAssignments or {}
    KT.db.global.profileManager.externalProfiles = KT.db.global.profileManager.externalProfiles or {}
    KT.db.global.profileManager.profileIcons = KT.db.global.profileManager.profileIcons or {}
    KT.db.global.profileManager.bridgeVersion = math.max(
        tonumber(KT.db.global.profileManager.bridgeVersion) or 0,
        PROFILE_BRIDGE_VERSION
    )
    return KT.db.global.profileManager
end

local function GetCurrentCharacterKey()
    local name = UnitName and UnitName("player") or nil
    local realm = GetRealmName and GetRealmName() or nil
    if not name or name == "" then
        return nil
    end
    if not realm or realm == "" then
        return name
    end
    return name .. " - " .. realm
end

local function GetCharacterSpecAssignments(create)
    local meta = GetMetaDB()
    local characterKey = GetCurrentCharacterKey()
    if not meta or not characterKey then
        return nil, characterKey, meta
    end

    if create then
        meta.characterSpecAssignments[characterKey] = meta.characterSpecAssignments[characterKey] or {}
    end

    return meta.characterSpecAssignments[characterKey], characterKey, meta
end

local function GetRootProfile()
    if not KT or not KT.db then
        return nil
    end
    return KT.db.profile
end

-- Data copied from another stored profile or from a string carries no AceDB
-- defaults, so a key it lacks would read nil instead of its default. Fill the
-- defaults in place for the given root keys (all of them when nil) through a
-- scratch object: RegisterDefaults on the real DB would strip and rebuild every
-- section and orphan the tables modules keep a reference to.
local function FillProfileDefaults(root, rootKeys)
    local db = KT and KT.db
    local defaults = db and type(db.defaults) == "table" and db.defaults.profile
    local registerDefaults = db and db.RegisterDefaults
    if type(root) ~= "table" or type(defaults) ~= "table" or type(registerDefaults) ~= "function" then
        return
    end

    local scratchDefaults, scratchProfile = {}, {}
    for key, value in pairs(defaults) do
        if key ~= "*" and key ~= "**" and (rootKeys == nil or rootKeys[key]) then
            scratchDefaults[key] = value
            scratchProfile[key] = rawget(root, key)
        end
    end
    if not next(scratchDefaults) then
        return
    end

    local scratch = { keys = { profile = true }, profile = scratchProfile }
    if pcall(registerDefaults, scratch, { profile = scratchDefaults }) then
        for key in pairs(scratchDefaults) do
            root[key] = scratchProfile[key]
        end
    end
end

local function ProfileExists(name)
    local profiles = KT and KT.db and KT.db.sv and KT.db.sv.profiles
    return type(name) == "string" and type(profiles) == "table" and type(profiles[name]) == "table"
end

local EXTERNAL_PROFILE_SOURCES = {
    nameplates = {
        kind = "global",
        globalName = "KullThranUINameplatesDB",
        -- The player's own friendly aura CVars, held while KUI keeps them at 0:
        -- not a setting, so another profile's copy must never replace them.
        localKeys = { "_friendlyAuraCVarOriginal" },
    },
    spellDurations = {
        kind = "global",
        globalName = "KUISpellDurationDB",
    },
    auraReminders = {
        kind = "aceProfile",
        globalName = "KUIAuraRemindersDB",
        aceGlobalName = "_KUIAR_AceDB",
    },
}

local function GetAceDBCurrentProfileName(source)
    local aceDB = source and source.aceGlobalName and _G[source.aceGlobalName]
    if aceDB and aceDB.GetCurrentProfile then
        local ok, profileName = pcall(aceDB.GetCurrentProfile, aceDB)
        if ok and type(profileName) == "string" and profileName ~= "" then
            return profileName
        end
    end

    local rawDB = source and source.globalName and _G[source.globalName]
    local characterKey = GetCurrentCharacterKey()
    if type(rawDB) == "table" and type(rawDB.profileKeys) == "table" and characterKey then
        local profileName = rawDB.profileKeys[characterKey]
        if type(profileName) == "string" and profileName ~= "" then
            return profileName
        end
    end

    return "Default"
end

local function CaptureExternalProfileSource(sourceID)
    local source = EXTERNAL_PROFILE_SOURCES[sourceID]
    if not source then
        return nil
    end

    if source.kind == "global" then
        local data = _G[source.globalName]
        if type(data) == "table" then
            return {
                kind = source.kind,
                globalName = source.globalName,
                data = DeepCopy(data),
            }
        end
        return nil
    end

    if source.kind == "aceProfile" then
        local aceDB = source.aceGlobalName and _G[source.aceGlobalName]
        local profileData = aceDB and aceDB.profile
        local profileName = GetAceDBCurrentProfileName(source)
        if type(profileData) ~= "table" then
            local rawDB = _G[source.globalName]
            profileData = rawDB and rawDB.profiles and rawDB.profiles[profileName]
        end

        if type(profileData) == "table" then
            return {
                kind = source.kind,
                globalName = source.globalName,
                aceGlobalName = source.aceGlobalName,
                profileName = profileName,
                data = DeepCopy(profileData),
            }
        end
    end

    return nil
end

local function CaptureExternalProfileSources(sourceIDs)
    local exported = {}
    if type(sourceIDs) ~= "table" then
        return exported
    end

    for _, sourceID in ipairs(sourceIDs) do
        local snapshot = CaptureExternalProfileSource(sourceID)
        if snapshot then
            exported[sourceID] = snapshot
        end
    end

    return exported
end

local function HasExternalProfileSource(sourceID)
    local source = EXTERNAL_PROFILE_SOURCES[sourceID]
    if not source then
        return false
    end

    if source.kind == "global" then
        return type(_G[source.globalName]) == "table"
    end

    if source.kind == "aceProfile" then
        local aceDB = source.aceGlobalName and _G[source.aceGlobalName]
        if aceDB and type(aceDB.profile) == "table" then
            return true
        end

        local rawDB = _G[source.globalName]
        local profileName = GetAceDBCurrentProfileName(source)
        return type(rawDB) == "table"
            and type(rawDB.profiles) == "table"
            and type(rawDB.profiles[profileName]) == "table"
    end

    return false
end

local function CaptureAllExternalProfileSources()
    local sourceIDs = {}
    local seen = {}
    for _, definition in ipairs(MODULE_DEFS) do
        if type(definition.external) == "table" then
            for _, sourceID in ipairs(definition.external) do
                if not seen[sourceID] then
                    sourceIDs[#sourceIDs + 1] = sourceID
                    seen[sourceID] = true
                end
            end
        end
    end
    return CaptureExternalProfileSources(sourceIDs)
end

local function ApplyExternalProfileSource(sourceID, snapshot)
    local source = EXTERNAL_PROFILE_SOURCES[sourceID]
    if not source or type(snapshot) ~= "table" or type(snapshot.data) ~= "table" then
        return true
    end

    if source.kind == "global" then
        _G[source.globalName] = _G[source.globalName] or {}
        local target = _G[source.globalName]
        local localValues = {}
        for _, key in ipairs(source.localKeys or {}) do
            localValues[key] = target[key]
        end
        WipeTable(target)
        for key, value in pairs(snapshot.data) do
            target[key] = DeepCopy(value)
        end
        for _, key in ipairs(source.localKeys or {}) do
            target[key] = localValues[key]
        end
        return true
    end

    if source.kind == "aceProfile" then
        local aceDB = source.aceGlobalName and _G[source.aceGlobalName]
        if aceDB and type(aceDB.profile) == "table" then
            WipeTable(aceDB.profile)
            for key, value in pairs(snapshot.data) do
                aceDB.profile[key] = DeepCopy(value)
            end
            return true
        end

        _G[source.globalName] = _G[source.globalName] or {}
        local rawDB = _G[source.globalName]
        rawDB.profiles = rawDB.profiles or {}
        local profileName = GetAceDBCurrentProfileName(source)
        rawDB.profiles[profileName] = DeepCopy(snapshot.data)
        return true
    end

    return true
end

-- The stored settings were replaced in place: the live nameplates, their CVars
-- and the custom aura reminders apply them now instead of after a /reload.
local function RefreshExternalProfileConsumers(snapshots)
    if snapshots.nameplates then
        local plates = rawget(_G, "KullThranUINameplates_NS")
        local cvars = type(plates) == "table" and plates.NameplatesCVars
        if cvars and type(cvars.ApplyAll) == "function" then
            pcall(cvars.ApplyAll)
        end
        if type(plates) == "table" and type(plates.RefreshAllSettings) == "function" then
            pcall(plates.RefreshAllSettings)
        end
    end
    if snapshots.auraReminders then
        -- Its custom auras rebuild on the AceDB profile callbacks, which a
        -- wipe and refill of the profile table does not fire.
        local auraDB = rawget(_G, "_KUIAR_AceDB")
        if type(auraDB) == "table" and type(auraDB.callbacks) == "table" and auraDB.callbacks.Fire then
            local current = auraDB.GetCurrentProfile and auraDB:GetCurrentProfile()
            pcall(auraDB.callbacks.Fire, auraDB.callbacks, "OnProfileCopied", auraDB, current)
        end
    end
end

local function ApplyExternalProfileSources(snapshots)
    if type(snapshots) ~= "table" then
        return true
    end

    for sourceID, snapshot in pairs(snapshots) do
        local ok, err = ApplyExternalProfileSource(sourceID, snapshot)
        if not ok then
            return false, err
        end
    end
    RefreshExternalProfileConsumers(snapshots)

    return true
end

local function SaveExternalProfileSnapshot(profileName)
    local meta = GetMetaDB()
    if not meta or type(profileName) ~= "string" or profileName == "" then
        return
    end

    meta.externalProfiles = meta.externalProfiles or {}
    meta.externalProfiles[profileName] = CaptureAllExternalProfileSources()
    -- The live external settings are account-wide: remember whose they are.
    meta.lastExternalProfile = profileName
end

local nameplateResetFrame

local function ResetExternalProfileSources()
    if type(ns.ResetNameplatesDB) == "function" then
        if InCombatLockdown and InCombatLockdown() then
            -- The reset applies nameplate CVars, which combat blocks: run it
            -- once combat ends, if the same profile is still active.
            local profileName = KT and KT.db and KT.db:GetCurrentProfile()
            nameplateResetFrame = nameplateResetFrame or CreateFrame("Frame")
            nameplateResetFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            nameplateResetFrame:SetScript("OnEvent", function(frame)
                frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
                if not (profileName and KT and KT.db and KT.db:GetCurrentProfile() == profileName) then
                    return
                end
                pcall(ns.ResetNameplatesDB)
                SaveExternalProfileSnapshot(profileName)
            end)
        else
            pcall(ns.ResetNameplatesDB)
        end
    end

    local auraDB = rawget(_G, "_KUIAR_AceDB")
    if auraDB and type(auraDB.ResetProfile) == "function" then
        pcall(auraDB.ResetProfile, auraDB)
    end
end

local function RestoreExternalProfileSnapshot(profileName)
    local meta = GetMetaDB()
    if not meta or type(profileName) ~= "string" or profileName == "" then
        return
    end

    local snapshots = meta.externalProfiles and meta.externalProfiles[profileName]
    if type(snapshots) == "table" then
        ApplyExternalProfileSources(snapshots)
        meta.lastExternalProfile = profileName
    end
end

local function GetCDMProfile()
    local profile = GetRootProfile()
    if not profile then
        return nil
    end

    profile.cooldownManager = profile.cooldownManager or {}
    return profile.cooldownManager
end

local function GetCurrentSpecID()
    local specIndex = GetSpecialization and GetSpecialization() or nil
    if not specIndex or specIndex <= 0 then
        return nil
    end

    local specID = GetSpecializationInfo(specIndex)
    return specID
end

local function NormalizeImportString(importString)
    if type(importString) ~= "string" then
        return nil
    end
    return importString:gsub("^%s+", ""):gsub("%s+$", "")
end

local function EncodePayload(prefix, payload)
    if not LibDeflate then
        return nil, string.format(LText("%s not available."), "LibDeflate")
    end

    local serialized = Serializer.Serialize(payload)
    local compressed = LibDeflate:CompressDeflate(serialized)
    if not compressed then
        return nil, LText("Could not compress the string.")
    end

    return prefix .. LibDeflate:EncodeForPrint(compressed)
end

local function DecodePayload(prefix, importString)
    if not LibDeflate then
        return nil, string.format(LText("%s not available."), "LibDeflate")
    end

    importString = NormalizeImportString(importString)
    if not importString or importString == "" then
        return nil, LText("The string is empty.")
    end

    if importString:sub(1, #prefix) ~= prefix then
        return nil, LText("Invalid prefix.")
    end

    local encoded = importString:sub(#prefix + 1)
    local decoded = LibDeflate:DecodeForPrint(encoded)
    if not decoded then
        return nil, LText("Could not decode the string.")
    end

    local decompressed = LibDeflate:DecompressDeflate(decoded)
    if not decompressed then
        return nil, LText("Could not decompress the string.")
    end

    local payload = Serializer.Deserialize(decompressed)
    if type(payload) ~= "table" then
        return nil, LText("Could not read the payload.")
    end

    return payload
end

local function CaptureCurrentCDMSpec()
    local profile = GetCDMProfile()
    if not profile then
        return
    end

    local specKey = tostring(profile.activeSpecKey or "0")
    if specKey == "0" then
        return
    end

    profile.specProfiles = profile.specProfiles or {}

    local captured = {
        barSpells = {},
        barGlows = DeepCopy(profile.barGlows),
        trackedBuffBars = DeepCopy(profile.trackedBuffBars),
        tbbPositions = DeepCopy(profile.tbbPositions),
    }

    if profile.cdmBars and profile.cdmBars.bars then
        for _, barData in ipairs(profile.cdmBars.bars) do
            if barData.key then
                local entry = {}
                if MAIN_BAR_KEYS[barData.key] then
                    entry.trackedSpells = DeepCopy(barData.trackedSpells)
                    entry.extraSpells = DeepCopy(barData.extraSpells)
                    entry.removedSpells = DeepCopy(barData.removedSpells)
                    entry.dormantSpells = DeepCopy(barData.dormantSpells)
                elseif barData.barType ~= "trinkets" then
                    entry.customSpells = DeepCopy(barData.customSpells)
                    if TALENT_AWARE_BAR_TYPES[barData.barType] then
                        entry.dormantSpells = DeepCopy(barData.dormantSpells)
                    end
                end
                captured.barSpells[barData.key] = entry
            end
        end
    end

    profile.specProfiles[specKey] = captured
end

local function ApplyCDMSpecToLive(specKey)
    local profile = GetCDMProfile()
    if not profile or not profile.specProfiles then
        return
    end

    local snapshot = profile.specProfiles[specKey]
    if not snapshot then
        return
    end

    if snapshot.barSpells and profile.cdmBars and profile.cdmBars.bars then
        for _, barData in ipairs(profile.cdmBars.bars) do
            local saved = snapshot.barSpells[barData.key]
            if saved then
                if MAIN_BAR_KEYS[barData.key] then
                    barData.trackedSpells = DeepCopy(saved.trackedSpells)
                    barData.extraSpells = DeepCopy(saved.extraSpells)
                    barData.removedSpells = DeepCopy(saved.removedSpells)
                    barData.dormantSpells = DeepCopy(saved.dormantSpells)
                elseif barData.barType ~= "trinkets" then
                    barData.customSpells = DeepCopy(saved.customSpells)
                    if TALENT_AWARE_BAR_TYPES[barData.barType] then
                        barData.dormantSpells = DeepCopy(saved.dormantSpells)
                    end
                end
            end
        end
    end

    if snapshot.barGlows ~= nil then
        profile.barGlows = DeepCopy(snapshot.barGlows)
    end
    if snapshot.trackedBuffBars ~= nil then
        profile.trackedBuffBars = DeepCopy(snapshot.trackedBuffBars)
    end
    if snapshot.tbbPositions ~= nil then
        profile.tbbPositions = DeepCopy(snapshot.tbbPositions)
    end

    local cdmNS = _G.KUI_CDM_NS
    if cdmNS and cdmNS.BuildAllCDMBars then
        cdmNS.BuildAllCDMBars()
    end
    if cdmNS and cdmNS.BuildTrackedBuffBars then
        cdmNS.BuildTrackedBuffBars()
    end
end

local function RemoveAssignedProfile(profileName)
    local meta = GetMetaDB()
    if not meta then
        return
    end

    if meta.specAssignments then
        for specID, assignedProfile in pairs(meta.specAssignments) do
            if assignedProfile == profileName then
                meta.specAssignments[specID] = nil
            end
        end
    end

    if meta.characterSpecAssignments then
        for _, assignmentTable in pairs(meta.characterSpecAssignments) do
            if type(assignmentTable) == "table" then
                for specID, assignedProfile in pairs(assignmentTable) do
                    if assignedProfile == profileName then
                        assignmentTable[specID] = nil
                    end
                end
            end
        end
    end
end

local function PromptReloadPopup(message)
    StaticPopup_Show("KT_PROFILE_RELOAD", message or LText("Reloading the interface is recommended to apply all changes."))
end

local function SyncCDMProfileBridge()
    if type(rawget(_G, "_KUI_CDM_SyncProfileDB")) == "function" then
        pcall(_G._KUI_CDM_SyncProfileDB)
    end
end

local function SafeCallModuleMethod(moduleName, ...)
    if not KT or not KT.GetModule then
        return false
    end

    local module = KT:GetModule(moduleName, true)
    if not module then
        return false
    end

    for index = 1, select("#", ...) do
        local methodName = select(index, ...)
        if type(module[methodName]) == "function" then
            pcall(module[methodName], module)
            return true
        end
    end

    return false
end

-- A profile change moves and rebuilds protected frames, which combat blocks half way.
local function IsProfileChangeBlocked()
    return InCombatLockdown ~= nil and InCombatLockdown() == true
end

local function CombatMessage()
    return LText("Profiles cannot be changed in combat. Try again when it ends.")
end

-- One step back: the settings as they were before the last import, module load
-- or reset. Only the latest is kept, and only for RESTORE_POINT_DAYS.
local RESTORE_POINT_DAYS = 7

local function TakeRestorePoint(label)
    local root = GetRootProfile()
    local profileName = KT and KT.db and KT.db:GetCurrentProfile()
    if type(root) ~= "table" or not profileName then return nil end
    CaptureCurrentCDMSpec()
    local data = DeepCopy(root)
    PutPersonalData(data)
    return {
        profile = profileName,
        label = label,
        time = time and time() or 0,
        data = data,
        external = CaptureAllExternalProfileSources(),
    }
end

local function KeepRestorePoint(point)
    local meta = GetMetaDB()
    if meta and point then meta.restorePoint = point end
end

local function ApplyRestorePoint(point)
    local root = GetRootProfile()
    if type(point) ~= "table" or type(point.data) ~= "table" or type(root) ~= "table" then return false end
    local personal = TakePersonalData(root)
    WipeTable(root)
    for key, value in pairs(point.data) do
        root[key] = DeepCopy(value)
    end
    PutPersonalData(root, personal)
    FillProfileDefaults(root)
    ApplyExternalProfileSources(point.external)
    SaveExternalProfileSnapshot(KT.db:GetCurrentProfile())
    return true
end

local function GetAccentRGB()
    if KT and KT.GetStyleAccentRGB then
        return KT:GetStyleAccentRGB()
    end
    return 1, 0, 0.3333333333
end

local function ApplyProfileTransferButtonStyle(button, primary)
    if not button then return end
    local r, g, b = GetAccentRGB()
    if KT and KT.AddBackdrop then
        KT:AddBackdrop(button, primary and r * 0.16 or 0.06, primary and g * 0.16 or 0.06, primary and b * 0.16 or 0.08, 0.96)
    end
    if KT and KT.AddBorder then
        KT:AddBorder(button, primary and r or r * 0.55, primary and g or g * 0.55, primary and b or b * 0.55, primary and 0.95 or 0.65, 1)
    end
    if button.text then
        button.text:SetTextColor(primary and 1 or 0.88, primary and 1 or 0.88, primary and 1 or 0.9, 1)
    end
end

local function CreateProfileTransferButton(parent, text, width, onClick, primary)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width or 120, 30)
    button.text = button:CreateFontString(nil, "OVERLAY")
    button.text:SetFont(KT.FONT_PATH, 11, "OUTLINE")
    button.text:SetPoint("CENTER")
    button.text:SetText(text or "")
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        local r, g, b = GetAccentRGB()
        if KT and KT.AddBackdrop then
            KT:AddBackdrop(self, r * 0.22, g * 0.22, b * 0.22, 1)
        end
    end)
    button:SetScript("OnLeave", function(self)
        ApplyProfileTransferButtonStyle(self, primary)
    end)
    ApplyProfileTransferButtonStyle(button, primary)
    return button
end

local function UpdateProfileTransferWindowStyle(frame)
    if not frame then return end
    local r, g, b = GetAccentRGB()
    if KT and KT.AddBackdrop then
        KT:AddBackdrop(frame, 0.015, 0.015, 0.018, 0.98)
        KT:AddBackdrop(frame.editBackdrop, 0.02, 0.02, 0.026, 0.98)
    end
    if KT and KT.AddBorder then
        KT:AddBorder(frame, r, g, b, 0.95, 1)
        KT:AddBorder(frame.editBackdrop, r * 0.55, g * 0.55, b * 0.55, 0.82, 1)
    end
    if frame.title then frame.title:SetTextColor(r, g, b, 1) end
    if frame.accentLine then frame.accentLine:SetColorTexture(r, g, b, 0.72) end
    if frame.closeButton and frame.closeButton.text then frame.closeButton.text:SetTextColor(r, g, b, 1) end
    local scrollBar = frame.scroll and (frame.scroll.ScrollBar or frame.scroll.scrollBar)
    if scrollBar then
        if scrollBar.GetThumbTexture then
            local thumb = scrollBar:GetThumbTexture()
            if thumb and thumb.SetColorTexture then
                thumb:SetColorTexture(r, g, b, 0.82)
            elseif thumb and thumb.SetVertexColor then
                thumb:SetVertexColor(r, g, b, 0.82)
            end
        end
        for _, region in ipairs({ scrollBar:GetRegions() }) do
            if region and region.SetVertexColor then
                region:SetVertexColor(r * 0.45, g * 0.45, b * 0.45, 0.62)
            end
        end
    end
    ApplyProfileTransferButtonStyle(frame.primaryButton, true)
    ApplyProfileTransferButtonStyle(frame.secondaryButton, false)
end

function Mod:CreateProfileTransferWindow()
    if self.profileTransferWindow then
        return self.profileTransferWindow
    end

    local frame = CreateFrame("Frame", "KullThranUIProfileTransferWindow", UIParent, "BackdropTemplate")
    frame:SetSize(640, 470)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(900)
    if frame.SetToplevel then
        frame:SetToplevel(true)
    end
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    frame.title = frame:CreateFontString(nil, "OVERLAY")
    frame.title:SetFont(KT.FONT_PATH, 18, "OUTLINE")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -20)
    frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -48, -20)
    frame.title:SetJustifyH("LEFT")

    frame.closeButton = CreateFrame("Button", nil, frame)
    frame.closeButton:SetSize(24, 24)
    frame.closeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -10)
    frame.closeButton.text = frame.closeButton:CreateFontString(nil, "OVERLAY")
    frame.closeButton.text:SetFont(KT.FONT_PATH, 16, "OUTLINE")
    frame.closeButton.text:SetPoint("CENTER", 0, 1)
    frame.closeButton.text:SetText("X")
    frame.closeButton:SetScript("OnClick", function()
        frame:Hide()
    end)

    frame.accentLine = frame:CreateTexture(nil, "ARTWORK")
    if KT and KT.Pixel then KT.Pixel:SetHeight(frame.accentLine, 1) else frame.accentLine:SetHeight(1) end
    frame.accentLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -54)
    frame.accentLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -22, -54)

    frame.warning = frame:CreateFontString(nil, "OVERLAY")
    frame.warning:SetFont(KT.FONT_PATH, 11, "OUTLINE")
    frame.warning:SetTextColor(0.94, 0.86, 0.86, 1)
    frame.warning:SetJustifyH("LEFT")
    frame.warning:SetJustifyV("TOP")
    frame.warning:SetPoint("TOPLEFT", frame.accentLine, "BOTTOMLEFT", 0, -14)
    frame.warning:SetPoint("TOPRIGHT", frame.accentLine, "BOTTOMRIGHT", 0, -14)

    frame.editBackdrop = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.editBackdrop:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -94)
    frame.editBackdrop:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 72)

    frame.scroll = CreateFrame("ScrollFrame", nil, frame.editBackdrop, "UIPanelScrollFrameTemplate")
    frame.scroll:SetPoint("TOPLEFT", frame.editBackdrop, "TOPLEFT", 10, -10)
    frame.scroll:SetPoint("BOTTOMRIGHT", frame.editBackdrop, "BOTTOMRIGHT", -28, 10)
    frame.scroll:EnableMouseWheel(true)
    local function ScrollEditBox(delta)
        local current = frame.scroll:GetVerticalScroll() or 0
        local range = frame.scroll:GetVerticalScrollRange() or 0
        local nextValue = current - ((tonumber(delta) or 0) * 40)
        frame.scroll:SetVerticalScroll(math.max(0, math.min(range, nextValue)))
    end
    frame.scroll:SetScript("OnMouseWheel", function(_, delta)
        ScrollEditBox(delta)
    end)

    frame.editBox = CreateFrame("EditBox", nil, frame.scroll)
    frame.editBox:SetMultiLine(true)
    frame.editBox:SetAutoFocus(false)
    frame.editBox:EnableMouseWheel(true)
    frame.editBox:SetFont(KT.FONT_PATH, 11, "")
    frame.editBox:SetTextColor(0.94, 0.94, 0.96, 1)
    frame.editBox:SetJustifyH("LEFT")
    frame.editBox:SetJustifyV("TOP")
    frame.editBox:SetWidth(560)
    frame.editBox:SetHeight(260)
    frame.editBox:SetMaxLetters(0)
    frame.editBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        frame:Hide()
    end)
    frame.editBox:SetScript("OnMouseWheel", function(_, delta)
        ScrollEditBox(delta)
    end)
    frame.editBox:SetScript("OnTextChanged", function(self)
        local textHeight
        if self.GetStringHeight then
            textHeight = self:GetStringHeight()
        elseif self.GetNumLines then
            textHeight = (self:GetNumLines() or 1) * 14
        else
            local lines = 1
            local text = self:GetText() or ""
            for _ in text:gmatch("\n") do
                lines = lines + 1
            end
            textHeight = lines * 14
        end
        self:SetHeight(math.max(260, textHeight + 24))
    end)
    frame.scroll:SetScrollChild(frame.editBox)

    frame.status = frame:CreateFontString(nil, "OVERLAY")
    frame.status:SetFont(KT.FONT_PATH, 10, "OUTLINE")
    frame.status:SetTextColor(0.88, 0.88, 0.9, 1)
    frame.status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 22, 28)
    frame.status:SetPoint("RIGHT", frame, "RIGHT", -300, 0)
    frame.status:SetJustifyH("LEFT")

    frame.secondaryButton = CreateProfileTransferButton(frame, LText("Cancel"), 116, function()
        frame:Hide()
    end, false)
    frame.secondaryButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 22)

    frame.primaryButton = CreateProfileTransferButton(frame, LText("Import"), 132, function()
        if frame.mode == "import" and frame.handler then
            local text = frame.editBox and frame.editBox:GetText() or ""
            if strtrim(text or "") == "" then
                frame.status:SetText(LText("Paste a profile string before importing."))
                return
            end
            local ok, err = pcall(frame.handler, text)
            if not ok then
                frame.status:SetText(tostring(err or LText("The profile could not be imported.")))
                return
            end
            frame:Hide()
        else
            if frame.editBox then
                frame.editBox:SetFocus()
                frame.editBox:HighlightText()
            end
        end
    end, true)
    frame.primaryButton:SetPoint("RIGHT", frame.secondaryButton, "LEFT", -10, 0)

    frame:SetScript("OnShow", function(self)
        self:SetFrameStrata("FULLSCREEN_DIALOG")
        self:SetFrameLevel(900)
        if self.Raise then
            self:Raise()
        end
        UpdateProfileTransferWindowStyle(self)
    end)
    self.profileTransferWindow = frame
    return frame
end

function Mod:ShowProfileTransferWindow(mode, title, value, warning, handler)
    local frame = self:CreateProfileTransferWindow()
    frame.mode = mode
    frame.handler = handler
    frame.title:SetText(title or LText(mode == "import" and "Import" or "Export"))
    frame.warning:SetText(warning or "")
    frame.status:SetText(mode == "export" and LText("Text selected. Press Ctrl+C to copy it.") or "")
    frame.primaryButton.text:SetText(LText(mode == "import" and "Import" or "Select"))
    frame.secondaryButton.text:SetText(LText(mode == "import" and "Cancel" or "Close"))
    frame.editBox:SetText(mode == "export" and (value or "") or "")
    frame.editBox:SetCursorPosition(0)
    UpdateProfileTransferWindowStyle(frame)
    frame:Show()
    frame.editBox:SetFocus()
    if mode == "export" then
        frame.editBox:HighlightText()
    else
        frame.editBox:HighlightText(0, 0)
    end
end

function Mod:OnInitialize()

    StaticPopupDialogs["KT_PROFILE_RELOAD"] = {
        text = LText("Reloading the interface is recommended to apply the profile change.\n\n%s"),
        button1 = LText("Reload UI"),
        button2 = LText("Later"),
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
        OnAccept = function()
            ReloadUI()
        end,
    }

    self.specWatcher = CreateFrame("Frame")
    self.specWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    self.specWatcher:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    self.specWatcher:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_ENTERING_WORLD" then
            -- Every loading screen fires this: enforcing the assignment there
            -- would undo a manual profile switch. Only login and reload count.
            local isInitialLogin, isReloadingUi = ...
            if isInitialLogin or isReloadingUi then
                Mod:HandleSpecChange()
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            Mod.specWatcher:UnregisterEvent("PLAYER_REGEN_ENABLED")
            Mod:HandleSpecChange()
        elseif event == "PLAYER_LOGIN" then
            Mod:RegisterProfileCallbacks()
            Mod:InitializeProfileBridge()
        elseif event == "PLAYER_LOGOUT" then
            -- Keep the active profile's snapshot of the external settings (nameplates, aura reminders,
            -- spell durations) current. A profile-changed callback at the next login restores that
            -- snapshot, which would otherwise undo every setting changed since it was taken.
            local profileName = KT and KT.db and KT.db:GetCurrentProfile()
            if profileName then SaveExternalProfileSnapshot(profileName) end
        else
            Mod:HandleSpecChange()
        end
    end)
    self.specWatcher:RegisterEvent("PLAYER_LOGIN")
    self.specWatcher:RegisterEvent("PLAYER_LOGOUT")

    self:RegisterProfileCallbacks()
    C_Timer.After(0, function()
        Mod:RegisterProfileCallbacks()
        Mod:InitializeProfileBridge()
    end)
end

function Mod:RegisterProfileCallbacks()
    if self._profileCallbacksRegistered or not (KT and KT.db and KT.db.RegisterCallback) then
        return self._profileCallbacksRegistered == true
    end

    KT.db.RegisterCallback(self, "OnProfileShutdown", "HandleProfileShutdown")
    KT.db.RegisterCallback(self, "OnProfileChanged", "HandleProfileChanged")
    KT.db.RegisterCallback(self, "OnProfileReset", "HandleProfileReset")
    KT.db.RegisterCallback(self, "OnProfileDeleted", "HandleProfileDeleted")
    self._profileCallbacksRegistered = true
    return true
end

function Mod:InitializeProfileBridge()
    if not (KT and KT.db) then
        return
    end

    self:RegisterProfileCallbacks()
    if self._profileBridgeInitialized then
        return
    end
    self._profileBridgeInitialized = true

    local currentProfile = KT.db:GetCurrentProfile()
    local meta = GetMetaDB()
    if not (currentProfile and meta) then
        return
    end
    local point = meta.restorePoint
    if type(point) == "table" and time
        and time() - (tonumber(point.time) or 0) > RESTORE_POINT_DAYS * 86400 then
        meta.restorePoint = nil
    end
    if not meta.externalProfiles[currentProfile] then
        -- Existing installations predate the external-profile bridge. Capture
        -- the live state once; do not overwrite any snapshot already present.
        SaveExternalProfileSnapshot(currentProfile)
    elseif meta.lastExternalProfile and meta.lastExternalProfile ~= currentProfile then
        -- The nameplate and aura reminder settings are account-wide: they still
        -- hold the profile of the last character that logged out. Load this
        -- profile's copy before this session saves them under its name.
        RestoreExternalProfileSnapshot(currentProfile)
    end
end

function Mod:HandleProfileShutdown(_, db)
    if self._profileTransition or not db then
        return
    end

    local profileName = db.GetCurrentProfile and db:GetCurrentProfile()
    if profileName then
        CaptureCurrentCDMSpec()
        SaveExternalProfileSnapshot(profileName)
    end
end

function Mod:HandleProfileChanged(_, db, profileName)
    if self._profileTransition or not (db and profileName) then
        return
    end

    self._profileTransition = true
    local meta = GetMetaDB()
    if meta and meta.externalProfiles and meta.externalProfiles[profileName] then
        RestoreExternalProfileSnapshot(profileName)
    elseif meta then
        -- A legacy KUI profile has no historical external state. Preserve the
        -- currently loaded external settings and associate them with it so a
        -- later switch cannot accidentally inherit another profile's state.
        SaveExternalProfileSnapshot(profileName)
    end
    self._profileTransition = nil
    self:RefreshProfileRuntime()
end

function Mod:HandleProfileReset(_, db)
    if self._profileTransition then
        return
    end

    self._profileTransition = true
    ResetExternalProfileSources()
    local profileName = db and db.GetCurrentProfile and db:GetCurrentProfile()
    if profileName then
        local meta = GetMetaDB()
        if meta and meta.externalProfiles then
            meta.externalProfiles[profileName] = nil
        end
        SaveExternalProfileSnapshot(profileName)
    end
    self._profileTransition = nil
end

function Mod:HandleProfileDeleted(_, _, profileName)
    if not profileName then
        return
    end
    RemoveAssignedProfile(profileName)
    local meta = GetMetaDB()
    if meta and meta.externalProfiles then
        meta.externalProfiles[profileName] = nil
    end
    if meta and type(meta.restorePoint) == "table" and meta.restorePoint.profile == profileName then
        meta.restorePoint = nil
    end
end

function Mod:ShowExportPopup(title, value)
    self:ShowProfileTransferWindow("export", title, value)
end

function Mod:ShowImportPopup(title, warning, handler)
    self:ShowProfileTransferWindow("import", title, nil, warning, handler)
end

function Mod:RefreshProfileRuntime()
    SyncCDMProfileBridge()

    if KT and KT.ApplyUIScale then
        pcall(KT.ApplyUIScale, KT)
    end

    if KT and KT.RefreshAllModules then
        pcall(KT.RefreshAllModules, KT)
    end

    SafeCallModuleMethod("Minimap", "Refresh", "UpdateAll")
    SafeCallModuleMethod("MinimapButton", "Refresh")
    SafeCallModuleMethod("Skins", "RefreshBlizzardTheme")
    SafeCallModuleMethod("Chat", "OnProfileUpdate")
    SafeCallModuleMethod("Bags", "OnProfileUpdate")
    SafeCallModuleMethod("CastBar", "Refresh", "ApplySettings")
    SafeCallModuleMethod("Tooltip", "Refresh")
    SafeCallModuleMethod("Enhancements", "RefreshSettings")
    SafeCallModuleMethod("Armory", "Refresh")
    SafeCallModuleMethod("InspectArmory", "Refresh")
    SafeCallModuleMethod("ExperienceBar", "Refresh", "UpdateBar", "ApplyLayout")
    SafeCallModuleMethod("ResourceBars", "UpdateBars")
    SafeCallModuleMethod("UnitFrames", "Refresh")
    SafeCallModuleMethod("BlizzardFrames", "Refresh", "RefreshFadeState", "UpdateMouseoverState")
    -- These keep a reference to their profile table: an import or Save As
    -- replaces it without an AceDB callback, so they bind it again here.
    SafeCallModuleMethod("BuffsAndDebuffs", "Refresh")
    SafeCallModuleMethod("Cursor", "OnProfileUpdate")
    SafeCallModuleMethod("TeleportMenu", "OnProfileSwitched")
    SafeCallModuleMethod("FlightMaster", "Refresh")
    SafeCallModuleMethod("PartyFrames", "EnsureDB")
    SafeCallModuleMethod("PartyFrames", "RefreshAll")

    if _G._KUI_CDM_Apply then
        pcall(_G._KUI_CDM_Apply)
    end

    if KT and KT.RefreshPage then
        pcall(KT.RefreshPage, KT)
    end
end

function Mod:CaptureCurrentCDMSpec()
    CaptureCurrentCDMSpec()
end

function Mod:GetModuleDefinitions()
    local definitions = {}
    local root = GetRootProfile()
    for _, definition in ipairs(MODULE_DEFS) do
        local hasData = false
        for _, key in ipairs(definition.keys) do
            if root and root[key] ~= nil then
                hasData = true
                break
            end
        end
        if not hasData and root then
            for rootKey, childKeys in pairs(definition.nested or {}) do
                local rootValue = root[rootKey]
                for _, childKey in ipairs(childKeys) do
                    if type(rootValue) == "table" and rootValue[childKey] ~= nil then
                        hasData = true
                        break
                    end
                end
                if hasData then
                    break
                end
            end
        end
        if not hasData then
            for _, sourceID in ipairs(definition.external or {}) do
                if HasExternalProfileSource(sourceID) then
                    hasData = true
                    break
                end
            end
        end
        if hasData then
            definitions[#definitions + 1] = definition
        end
    end
    return definitions
end

function Mod:GetPageProfileInfo(pageID)
    local scope = PAGE_PROFILE_SCOPES[pageID]
    if type(scope) ~= "table" or #scope == 0 then
        return nil
    end

    local moduleIDs = {}
    for _, moduleID in ipairs(scope) do
        if MODULE_BY_ID[moduleID] and not LEGACY_MODULE_DEFS[moduleID] then
            moduleIDs[#moduleIDs + 1] = moduleID
        end
    end
    if #moduleIDs == 0 then
        return nil
    end

    local primary = MODULE_BY_ID[moduleIDs[1]]
    return {
        pageID = pageID,
        label = primary and primary.label or tostring(pageID),
        moduleIDs = moduleIDs,
    }
end

function Mod:SnapshotModule(moduleID)
    if LEGACY_MODULE_DEFS[moduleID] then
        return nil
    end
    local definition = MODULE_BY_ID[moduleID]
    local root = GetRootProfile()
    if not definition or not root then
        return nil
    end

    local snapshot = {}
    local hasData = false
    for _, key in ipairs(definition.keys) do
        if root[key] ~= nil then
            snapshot[key] = CopyDefinitionRootValue(definition, key, root[key])
            hasData = true
        end
    end
    for rootKey, childKeys in pairs(definition.nested or {}) do
        local rootValue = root[rootKey]
        if type(rootValue) == "table" then
            for _, childKey in ipairs(childKeys) do
                if rootValue[childKey] ~= nil then
                    snapshot[rootKey] = snapshot[rootKey] or {}
                    snapshot[rootKey][childKey] = DeepCopy(rootValue[childKey])
                    hasData = true
                end
            end
        end
    end
    if type(definition.external) == "table" then
        local external = CaptureExternalProfileSources(definition.external)
        if next(external) then
            snapshot._external = external
            hasData = true
        end
    end

    if not hasData then return nil end
    PutPersonalData(snapshot)
    snapshot._unlock = CaptureModuleUnlock(definition, root)
    snapshot._style = CaptureModuleStyle(definition)
    return snapshot
end

function Mod:ApplyModulesFromProfile(profileName, moduleIDs)
    if not (KT and KT.db and KT.db.sv and KT.db.sv.profiles) then
        return false, LText("Database not available.")
    end
    local sourceRoot = KT.db.sv.profiles[profileName]
    if type(sourceRoot) ~= "table" then
        return false, LText("Invalid source profile.")
    end
    if type(moduleIDs) ~= "table" or #moduleIDs == 0 then
        return false, LText("Select at least one module.")
    end
    if IsProfileChangeBlocked() then return false, CombatMessage() end

    local modules = {}
    local meta = GetMetaDB()
    local isActive = KT.db:GetCurrentProfile() == profileName
    -- AceDB strips default values and empty tables from a stored profile, so a
    -- key the source lacks means "at its defaults" there, not "no data".
    local profileDefaults = not isActive and type(KT.db.defaults) == "table"
        and type(KT.db.defaults.profile) == "table" and KT.db.defaults.profile or nil
    local function DefaultValue(defaults, key)
        local value = type(defaults) == "table" and rawget(defaults, key)
        if type(value) == "table" then return {} end
        return value
    end
    for _, moduleID in ipairs(moduleIDs) do
        local definition = MODULE_BY_ID[moduleID]
        if definition and not LEGACY_MODULE_DEFS[moduleID] then
            local snapshot = {}
            local hasData = false
            for _, key in ipairs(definition.keys or {}) do
                local value = sourceRoot[key]
                if value == nil then value = DefaultValue(profileDefaults, key) end
                if value ~= nil then
                    snapshot[key] = CopyDefinitionRootValue(definition, key, value)
                    hasData = true
                end
            end
            for rootKey, childKeys in pairs(definition.nested or {}) do
                local sourceValue = sourceRoot[rootKey]
                local rootDefaults = profileDefaults and rawget(profileDefaults, rootKey)
                if type(sourceValue) == "table" or type(rootDefaults) == "table" then
                    for _, childKey in ipairs(childKeys) do
                        local value = type(sourceValue) == "table" and sourceValue[childKey] or nil
                        if value == nil then value = DefaultValue(rootDefaults, childKey) end
                        if value ~= nil then
                            snapshot[rootKey] = snapshot[rootKey] or {}
                            snapshot[rootKey][childKey] = DeepCopy(value)
                            hasData = true
                        end
                    end
                end
            end
            local external = meta and meta.externalProfiles and meta.externalProfiles[profileName]
            if isActive then
                -- The stored snapshot of the active profile dates from the last
                -- login or switch: its live external state is the current one.
                external = CaptureAllExternalProfileSources()
            end
            if type(external) == "table" and type(definition.external) == "table" then
                snapshot._external = {}
                for _, sourceID in ipairs(definition.external) do
                    if external[sourceID] then
                        snapshot._external[sourceID] = DeepCopy(external[sourceID])
                        hasData = true
                    end
                end
            end
            if hasData then
                snapshot._unlock = CaptureModuleUnlock(definition, sourceRoot)
                snapshot._style = CaptureModuleStyle(definition, sourceRoot)
                modules[moduleID] = snapshot
            end
        end
    end

    if not next(modules) then return false, LText("The profile contains no data for those modules.") end
    local point = TakeRestorePoint("Load Modules")
    local ok, err = self:ApplyModules(modules)
    if not ok then
        ApplyRestorePoint(point)
        return false, err
    end
    KeepRestorePoint(point)
    -- Like every import: keep the new external settings with this profile and
    -- ask for the reload modules that cache their settings need.
    SaveExternalProfileSnapshot(KT.db:GetCurrentProfile())
    self:RefreshProfileRuntime()
    PromptReloadPopup()
    return true
end

local function SanitizeInterruptGlowProfile(value)
    if type(value) ~= "table" then
        return nil
    end
    return {
        enable = value.enable,
        cdText = value.cdText,
        cdm = value.cdm,
    }
end

-- Only the three options travel; slots and localCD describe this character's
-- action bars and interrupt cooldown and stay as they are.
local function MergeInterruptGlowProfile(current, incoming)
    local merged = SanitizeInterruptGlowProfile(incoming)
    if type(current) ~= "table" then
        return merged
    end
    merged = merged or SanitizeInterruptGlowProfile(current)
    for key, value in pairs(current) do
        if key ~= "enable" and key ~= "cdText" and key ~= "cdm" then
            merged[key] = DeepCopy(value)
        end
    end
    return merged
end

-- Returns ok, errorMessage, crossFlavorWarning. Same rules as KullThranUI Forever:
-- strings from the other variant import with a warning and the profile is tagged
-- with where it came from. Pre-envelope (version 1) strings are still accepted.
local function ValidatePayloadFlavor(payload)
    if type(payload) ~= "table" then
        return false, LText("Invalid profile.")
    end

    if payload.version == 1 and payload.client == nil then
        return true, nil, LText("Notice: this string uses the old format and does not say which variant (Retail or Forever) it came from. Check the result after reloading.")
    end

    local flavor = payload.flavor
    if payload.client ~= "KullThranUI" or (flavor ~= "forever" and flavor ~= "retail") then
        return false, LText("Profile string not recognized as a KullThranUI string.")
    end

    if payload.version ~= (KT.PROFILE_FORMAT_VERSION or 2) then
        return false, LText("Unsupported profile version. Export the profile again from this variant.")
    end

    local warning
    if flavor ~= KT:GetProfileFlavor() then
        warning = string.format(
            LText("Notice: this profile comes from the %s variant and is being imported into %s. It is usually compatible, but may cause incompatibilities."),
            tostring(flavor), tostring(KT:GetProfileFlavorLabel()))
    end
    return true, nil, warning
end

local function FinishImportFlavor(payload, warning)
    if KT.StampProfileMeta then
        KT:StampProfileMeta(GetRootProfile(), warning and payload.flavor or nil)
    end
    if warning and KT.Print then
        KT:Print(warning)
    end
end

local NOT_TRANSFERRED_KEYS = {
    kuiMove = true, blizzMove = true, BlizzMove = true, KUIMove = true,
    _flavorMeta = true,
}
for _, key in ipairs(LOCAL_PROFILE_KEYS) do
    NOT_TRANSFERRED_KEYS[key] = true
end

local function BuildTransferProfile(profileData)
    local snapshot = {}
    for key, value in pairs(profileData or {}) do
        if key == "interruptsGlow" then
            snapshot[key] = SanitizeInterruptGlowProfile(value)
        elseif not NOT_TRANSFERRED_KEYS[key] then
            snapshot[key] = DeepCopy(value)
        end
    end
    if snapshot.kuiMove == nil and type(profileData) == "table" then
        snapshot.kuiMove = DeepCopy(profileData.kuiMove or profileData.blizzMove or profileData.BlizzMove or profileData.KUIMove)
    end
    PutPersonalData(snapshot)
    return snapshot
end

function Mod:ExportCurrentProfileString()
    local root = GetRootProfile()
    if not root then
        return nil, LText("Profile unavailable.")
    end

    local profileSnapshot = BuildTransferProfile(root)

    local payload = KT:GetProfileEnvelope()
    payload.type = "full"
    payload.data = profileSnapshot
    payload.savedVariables = CaptureAllExternalProfileSources()
    return EncodePayload(EXPORT_PREFIX, payload)
end

function Mod:ExportModulesString(moduleIDs)
    if type(moduleIDs) ~= "table" or #moduleIDs == 0 then
        return nil, LText("Select at least one module.")
    end

    local exported = {}
    for _, moduleID in ipairs(moduleIDs) do
        local snapshot = self:SnapshotModule(moduleID)
        if snapshot then
            exported[moduleID] = snapshot
        end
    end

    if not next(exported) then
        return nil, LText("Could not capture any module.")
    end

    local payload = KT:GetProfileEnvelope()
    payload.type = "modules"
    payload.data = {
        modules = exported,
    }
    return EncodePayload(EXPORT_PREFIX, payload)
end

function Mod:ExportPageProfileString(pageID)
    local info = self:GetPageProfileInfo(pageID)
    if not info then
        return nil, LText("This page has no registered module profile.")
    end
    return self:ExportModulesString(info.moduleIDs)
end

function Mod:ResetSubmoduleProfile(pageID)
    -- Every Enhancements child profile (Damage Meter, Dungeon Timer, Debuff Tracker...)
    -- declares its keys in MODULE_DEFS, so a new child needs no change here.
    local definition = MODULE_BY_ID[pageID]
    local keys = definition and definition.nested and definition.nested.enhancements
    if type(keys) ~= "table" or #keys == 0 then return false, LText("Unknown submodule profile.") end
    if IsProfileChangeBlocked() then return false, CombatMessage() end
    local root = GetRootProfile()
    if not root then return false, LText("Profile unavailable.") end
    KeepRestorePoint(TakeRestorePoint("Reset"))
    root.enhancements = root.enhancements or {}
    for _, key in ipairs(keys) do
        root.enhancements[key] = nil
    end
    -- Its Unlock Mode copies go too, or the old position comes back; and the
    -- defaults (KUI Style) take this profile's style, with no per-style look kept.
    ApplyModuleUnlock(definition, root, { frames = {}, sizes = {}, snapTargets = {} })
    local themes = GetVisualThemes()
    if definition.style and themes and themes.AdoptModuleStyle then
        pcall(themes.AdoptModuleStyle, themes, definition.style, { theme = "kui", slots = {} })
    end
    self:RefreshProfileRuntime()
    PromptReloadPopup(LText("Submodule profile reset."))
    return true
end

function Mod:ApplyFullProfile(profileData)
    local root = GetRootProfile()
    if type(root) ~= "table" or type(profileData) ~= "table" then
        return false, LText("Invalid profile.")
    end

    local transferProfile = BuildTransferProfile(profileData)
    -- Keep this display's scale choice; an imported profile never brings one.
    local localScale = {}
    for _, key in ipairs(LOCAL_SCALE_KEYS) do
        localScale[key] = root[key]
    end
    -- Nor this installation's own state (see LOCAL_PROFILE_KEYS).
    local localState = {}
    for _, key in ipairs(LOCAL_PROFILE_KEYS) do
        localState[key] = root[key]
    end
    local personalData = TakePersonalData(root)
    local currentInterruptsGlow = root.interruptsGlow
    -- The profile's own identity is never transferred: keep its typed name
    -- (Forever long names) and its flavor stamp.
    local identity = { _fullName = root._fullName, _flavorMeta = root._flavorMeta }
    WipeTable(root)
    for key, value in pairs(identity) do
        root[key] = value
    end
    for key, value in pairs(transferProfile) do
        root[key] = DeepCopy(value)
    end
    for _, key in ipairs(LOCAL_SCALE_KEYS) do
        root[key] = localScale[key]
    end
    for _, key in ipairs(LOCAL_PROFILE_KEYS) do
        root[key] = localState[key]
    end
    PutPersonalData(root, personalData)
    root.interruptsGlow = MergeInterruptGlowProfile(currentInterruptsGlow, transferProfile.interruptsGlow)
    FillProfileDefaults(root)
    return true
end

function Mod:ApplyModules(moduleData)
    local root = GetRootProfile()
    if type(root) ~= "table" or type(moduleData) ~= "table" then
        return false, LText("Invalid module.")
    end

    local personalData = TakePersonalData(root)
    local appliedKeys = {}
    local applied = false
    local adoptStyles = {}
    for moduleID, snapshot in pairs(moduleData) do
        local definition = MODULE_BY_ID[moduleID]
        if definition and type(snapshot) == "table" then
            for _, key in ipairs(definition.keys) do
                if snapshot[key] ~= nil then
                    if key == "interruptsGlow" then
                        root[key] = MergeInterruptGlowProfile(root[key], snapshot[key])
                    else
                        local preserved = {}
                        for childKey in pairs((definition.omit and definition.omit[key]) or {}) do
                            if type(root[key]) == "table" and root[key][childKey] ~= nil then
                                preserved[childKey] = DeepCopy(root[key][childKey])
                            end
                        end
                        local previous = root[key]
                        root[key] = DeepCopy(snapshot[key])
                        if key == "cooldownManager" then
                            KeepCDMSpellData(previous, root[key])
                        end
                        if next(preserved) then
                            root[key] = root[key] or {}
                            for childKey, childValue in pairs(preserved) do
                                root[key][childKey] = childValue
                            end
                        end
                    end
                    appliedKeys[key] = true
                    applied = true
                end
            end
            for rootKey, childKeys in pairs(definition.nested or {}) do
                local snapshotRoot = snapshot[rootKey]
                if type(snapshotRoot) == "table" then
                    root[rootKey] = root[rootKey] or {}
                    for _, childKey in ipairs(childKeys) do
                        if snapshotRoot[childKey] ~= nil then
                            root[rootKey][childKey] = DeepCopy(snapshotRoot[childKey])
                            appliedKeys[rootKey] = true
                            applied = true
                        end
                    end
                end
            end
            for _, key in ipairs(definition.importKeys or {}) do
                if snapshot[key] ~= nil then
                    local targetKey = (key == "blizzMove" or key == "BlizzMove" or key == "KUIMove") and "kuiMove" or key
                    root[targetKey] = DeepCopy(snapshot[key])
                    appliedKeys[targetKey] = true
                    applied = true
                end
            end
            if type(snapshot._external) == "table" and next(snapshot._external) then
                applied = true
            end
            local ok, err = ApplyExternalProfileSources(snapshot._external)
            if not ok then
                PutPersonalData(root, personalData)
                return false, err
            end
            if ApplyModuleUnlock(definition, root, snapshot._unlock) then
                appliedKeys.editMode = true
            end
            if definition.style and type(snapshot._style) == "table" then
                adoptStyles[#adoptStyles + 1] = { key = definition.style, style = snapshot._style }
            end
        end
    end

    PutPersonalData(root, personalData)
    if not applied then
        return false, LText("The string contains no module data.")
    end

    FillProfileDefaults(root, appliedKeys)
    -- The copied settings wear the style of the profile they came from: they
    -- move to this profile's style, as a style switch would move them.
    local themes = GetVisualThemes()
    if themes and themes.AdoptModuleStyle then
        for _, entry in ipairs(adoptStyles) do
            pcall(themes.AdoptModuleStyle, themes, entry.key, entry.style)
        end
    end
    return true
end

-- Retail and Forever share no spell IDs worth keeping (ranks, other spells): a
-- profile from the other client brings the Cooldown Manager's look, and the spell
-- lists of each bar and specialization stay the ones this player has.
local function KeepOwnSpellLists(payload)
    local flavor = payload.flavor
    if not flavor or not KT.GetProfileFlavor or flavor == KT:GetProfileFlavor() then return end
    local root = GetRootProfile()
    local incoming = type(payload.data) == "table" and payload.data.cooldownManager
    if type(incoming) ~= "table" or type(root) ~= "table" then return end
    payload.data.cooldownManager = KeepCDMSpellData(
        DeepCopy(root.cooldownManager) or {}, DeepCopyCDMLayoutOnly(incoming))
end

-- What a string holds, without changing anything: type ("full" or "modules"),
-- the client it comes from and its modules' names.
function Mod:InspectProfileString(importString)
    importString = NormalizeImportString(importString)
    if importString and importString:sub(1, #CDM_EXPORT_PREFIX) == CDM_EXPORT_PREFIX then
        return nil, LText("That string is a per-specialization CDM profile. Use the CDM importer.")
    end
    local payload, err = DecodePayload(EXPORT_PREFIX, importString)
    if not payload then return nil, err end
    local ok, flavorError, warning = ValidatePayloadFlavor(payload)
    if not ok then return nil, flavorError end
    local labels = {}
    if payload.type == "modules" and type(payload.data) == "table" then
        for moduleID in pairs(type(payload.data.modules) == "table" and payload.data.modules or {}) do
            local definition = MODULE_BY_ID[moduleID]
            if definition then labels[#labels + 1] = LText(definition.label) end
        end
        table.sort(labels)
    end
    return { type = payload.type, flavor = payload.flavor, warning = warning, modules = labels }
end

-- Imports a full profile under a new name; the active one stays as it is.
function Mod:ImportProfileAsNew(importString, name)
    local info, err = self:InspectProfileString(importString)
    if not info then return false, err end
    if info.type ~= "full" then
        return false, LText("That string only holds some modules. Import it into the active profile.")
    end
    name = name and strtrim(name) or ""
    if name == "" then return false, LText("Enter a profile name.") end

    local previous = KT.db:GetCurrentProfile()
    local ok, saveErr = self:SaveCurrentAsProfile(name)
    if not ok then return false, saveErr end
    local created = KT.db:GetCurrentProfile()
    if created == previous then
        return false, string.format(LText("A profile named '%s' already exists."), name)
    end
    local imported, importErr = self:ImportProfileString(importString)
    if not imported then
        self:ActivateProfile(previous)
        self:DeleteProfile(created)
        return false, importErr
    end
    -- The previous profile is the way back: no copy of the new one is needed.
    local meta = GetMetaDB()
    if meta then meta.restorePoint = nil end
    return true
end

-- The change that can be undone on the active profile: label, time. nil if none.
function Mod:GetRestorePoint()
    local meta = GetMetaDB()
    local point = meta and meta.restorePoint
    if type(point) ~= "table" or type(point.data) ~= "table"
        or point.profile ~= KT.db:GetCurrentProfile() then
        return nil
    end
    return { label = LText(tostring(point.label or "Import Profile")), time = point.time }
end

-- Undoes the last import, module load or reset. A second call redoes it.
function Mod:RestoreLastChange()
    if not self:GetRestorePoint() then return false, LText("There is nothing to undo.") end
    if IsProfileChangeBlocked() then return false, CombatMessage() end
    local meta = GetMetaDB()
    local point = meta.restorePoint
    local redo = TakeRestorePoint(point.label)
    if not ApplyRestorePoint(point) then return false, LText("Invalid profile.") end
    KeepRestorePoint(redo)
    self:RefreshProfileRuntime()
    PromptReloadPopup(LText("Your previous settings are back."))
    return true
end

-- For resets that live outside this module, called right before they start.
function Mod:SaveRestorePoint(label)
    KeepRestorePoint(TakeRestorePoint(label))
end

function Mod:ImportProfileString(importString, requiredType)
    importString = NormalizeImportString(importString)
    if importString and importString:sub(1, #CDM_EXPORT_PREFIX) == CDM_EXPORT_PREFIX then
        return false, LText("That string is a per-specialization CDM profile. Use the CDM importer.")
    end

    local payload, err = DecodePayload(EXPORT_PREFIX, importString)
    if not payload then
        return false, err
    end

    local flavorOK, flavorError, crossWarning = ValidatePayloadFlavor(payload)
    if not flavorOK then
        return false, flavorError
    end
    if requiredType == "modules" and payload.type ~= "modules" then
        return false, LText("This importer only accepts module profiles, not full profiles.")
    end
    if IsProfileChangeBlocked() then return false, CombatMessage() end

    -- A failed import leaves the profile as it was, not half replaced.
    local point = TakeRestorePoint("Import Profile")
    if payload.type == "full" then
        KeepOwnSpellLists(payload)
        local ok, applyErr = self:ApplyFullProfile(payload.data)
        if ok then
            ok, applyErr = ApplyExternalProfileSources(payload.savedVariables)
        end
        if not ok then
            ApplyRestorePoint(point)
            return false, applyErr
        end
        SaveExternalProfileSnapshot(KT.db and KT.db:GetCurrentProfile())
    elseif payload.type == "modules" then
        local modules = payload.data and payload.data.modules
        local ok, applyErr = self:ApplyModules(modules)
        if not ok then
            ApplyRestorePoint(point)
            return false, applyErr
        end
        SaveExternalProfileSnapshot(KT.db and KT.db:GetCurrentProfile())
    else
        return false, LText("Unknown import type.")
    end
    KeepRestorePoint(point)

    FinishImportFlavor(payload, crossWarning)
    self:RefreshProfileRuntime()
    PromptReloadPopup(LText("The profile was imported successfully.") .. (crossWarning and (" " .. crossWarning) or ""))
    return true
end

function Mod:ImportPageProfileString(pageID, importString)
    local info = self:GetPageProfileInfo(pageID)
    if not info then
        return false, LText("This page has no registered module profile.")
    end

    importString = NormalizeImportString(importString)
    if importString and importString:sub(1, #CDM_EXPORT_PREFIX) == CDM_EXPORT_PREFIX then
        return false, LText("That string is a per-specialization CDM profile.")
    end

    local payload, err = DecodePayload(EXPORT_PREFIX, importString)
    if not payload then
        return false, err
    end
    local flavorOK, flavorError, crossWarning = ValidatePayloadFlavor(payload)
    if not flavorOK then
        return false, flavorError
    end
    if payload.type ~= "modules" then
        return false, LText("This importer only accepts module profiles, not full profiles.")
    end

    local sourceModules = payload.data and payload.data.modules
    if type(sourceModules) ~= "table" then
        return false, LText("The string contains no module data.")
    end

    -- Apply only the scope owned by the open page. A string containing several
    -- modules is safe to paste here: unrelated modules are deliberately ignored.
    local filtered = {}
    local importedLabels = {}
    for _, moduleID in ipairs(info.moduleIDs) do
        if type(sourceModules[moduleID]) == "table" then
            filtered[moduleID] = DeepCopy(sourceModules[moduleID])
            local definition = MODULE_BY_ID[moduleID]
            importedLabels[#importedLabels + 1] = LText(definition and definition.label or moduleID)
        end
    end
    if not next(filtered) then
        return false, string.format(LText("The string contains no data for %s."), LText(tostring(info.label)))
    end

    if IsProfileChangeBlocked() then return false, CombatMessage() end
    local point = TakeRestorePoint("Import Profile")
    local ok, applyErr = self:ApplyModules(filtered)
    if not ok then
        ApplyRestorePoint(point)
        return false, applyErr
    end
    KeepRestorePoint(point)

    SaveExternalProfileSnapshot(KT.db and KT.db:GetCurrentProfile())
    FinishImportFlavor(payload, crossWarning)
    self:RefreshProfileRuntime()
    PromptReloadPopup(string.format(LText("Imported: %s."), table.concat(importedLabels, ", ")) .. (crossWarning and (" " .. crossWarning) or ""))
    return true
end

function Mod:GetProfileValues()
    if not KT or not KT.db then
        return {}, {}
    end

    local list = KT.db:GetProfiles({})
    table.sort(list, function(left, right)
        return tostring(left) < tostring(right)
    end)

    local values = {}
    for _, name in ipairs(list) do
        values[name] = name
    end
    return values, list
end

function Mod:SaveCurrentAsProfile(name)
    if not KT or not KT.db then
        return false, LText("Database not available.")
    end

    name = name and strtrim(name) or ""
    if name == "" then
        return false, LText("Enter a profile name.")
    end

    local currentName = KT.db:GetCurrentProfile()
    if name == currentName then
        return true
    end
    -- Saving over another profile would replace it without asking.
    if ProfileExists(name) then
        return false, string.format(LText("A profile named '%s' already exists."), name)
    end

    if IsProfileChangeBlocked() then return false, CombatMessage() end
    CaptureCurrentCDMSpec()
    SaveExternalProfileSnapshot(currentName)

    local currentSnapshot = DeepCopy(GetRootProfile())
    local currentExternalSnapshot = CaptureAllExternalProfileSources()
    KT.db:SetProfile(name)

    local root = GetRootProfile()
    if type(root) ~= "table" then
        return false, LText("Could not create the new profile.")
    end

    WipeTable(root)
    if type(currentSnapshot) == "table" then
        for key, value in pairs(currentSnapshot) do
            root[key] = DeepCopy(value)
        end
    end
    FillProfileDefaults(root)
    local metaDB = GetMetaDB()
    if metaDB then
        metaDB.externalProfiles = metaDB.externalProfiles or {}
        metaDB.externalProfiles[name] = DeepCopy(currentExternalSnapshot)
    end

    local specAssignments = GetCharacterSpecAssignments(true)
    local specID = GetCurrentSpecID()
    local meta = GetMetaDB()
    local specKey = specID and tostring(specID) or nil
    if specAssignments and specKey then
        if specAssignments[specKey] == currentName then
            specAssignments[specKey] = name
        elseif specAssignments[specKey] == nil and meta and meta.specAssignments and meta.specAssignments[specKey] == currentName then
            specAssignments[specKey] = name
        end
    end

    self:RefreshProfileRuntime()
    return true
end

-- Moves the character to another profile the way a manual switch does: the
-- external settings and the CDM spec layouts follow, and so does the current
-- spec's assignment, otherwise the next reload switches back. AceDB creates
-- a name that does not exist yet (the installer layouts rely on it).
function Mod:ActivateProfile(name)
    if not (KT and KT.db) or type(name) ~= "string" or name == "" then
        return false
    end
    local currentName = KT.db:GetCurrentProfile()
    if currentName == name then
        return true
    end

    CaptureCurrentCDMSpec()
    SaveExternalProfileSnapshot(currentName)
    KT.db:SetProfile(name)
    RestoreExternalProfileSnapshot(name)

    -- Any assignment of this spec, not only one to the old profile: the
    -- player chose this profile now, the reload must not switch away.
    local specAssignments = GetCharacterSpecAssignments(false)
    local specID = GetCurrentSpecID()
    if specAssignments and specID and type(specAssignments[tostring(specID)]) == "string" then
        specAssignments[tostring(specID)] = name
    end

    self:RefreshProfileRuntime()
    return true
end

function Mod:SwitchProfile(name)
    if not KT or not KT.db then
        return false, LText("Database not available.")
    end

    if not name or name == "" then
        return false, LText("Invalid profile.")
    end

    local currentName = KT.db:GetCurrentProfile()
    if currentName == name then
        return true
    end
    -- AceDB would create an empty profile under a name that does not exist.
    if not ProfileExists(name) then
        return false, LText("Invalid profile.")
    end

    if IsProfileChangeBlocked() then return false, CombatMessage() end
    self:ActivateProfile(name)
    PromptReloadPopup(string.format(LText("Switched to profile '%s'."), name))
    return true
end

-- New profile with the KUI defaults: nothing is copied from the current one.
-- skipReloadPrompt: the caller asks for the /reload itself (after the icon picker).
function Mod:CreateDefaultProfile(name, skipReloadPrompt)
    if not KT or not KT.db then
        return false, LText("Database not available.")
    end

    name = name and strtrim(name) or ""
    if name == "" then
        return false, LText("Enter a profile name.")
    end
    for _, existing in ipairs(KT.db:GetProfiles({})) do
        if existing == name then
            return false, string.format(LText("A profile named '%s' already exists."), name)
        end
    end

    if IsProfileChangeBlocked() then return false, CombatMessage() end
    local currentName = KT.db:GetCurrentProfile()
    CaptureCurrentCDMSpec()
    SaveExternalProfileSnapshot(currentName)

    -- A character that already went through the installer does not get it again:
    -- the new profile would otherwise open it (showOnLogin default, no lastVersion).
    local seen = KT.db.global and KT.db.global.installerSeenByCharacter
    local characterKey = KT.GetInstallerCharacterKey and KT:GetInstallerCharacterKey()
    local guid = UnitGUID and UnitGUID("player")
    local installerSeen = seen and ((characterKey and seen[characterKey]) or (guid and seen[guid]))
    local oldInstaller = KT.db.profile and KT.db.profile.installer
    local oldConflicts = KT.db.profile and KT.db.profile.conflictDetector

    -- The callbacks would restore or copy the external settings: skip them.
    self._profileTransition = true
    KT.db:SetProfile(name)
    if installerSeen then
        local root = GetRootProfile()
        root.installer = {
            showOnLogin = false,
            lastVersion = (type(oldInstaller) == "table" and oldInstaller.lastVersion) or KT.VERSION,
            dontShowAgain = type(oldInstaller) == "table" and oldInstaller.dontShowAgain or nil,
        }
        if type(oldConflicts) == "table" and oldConflicts.dontShowAgain then
            root.conflictDetector = root.conflictDetector or {}
            root.conflictDetector.dontShowAgain = true
        end
    end
    ResetExternalProfileSources()
    local meta = GetMetaDB()
    if meta and meta.externalProfiles then
        meta.externalProfiles[name] = nil
    end
    SaveExternalProfileSnapshot(name)
    self._profileTransition = nil

    -- Otherwise the spec watcher loads the old profile back after the reload.
    local specAssignments = GetCharacterSpecAssignments(false)
    local specID = GetCurrentSpecID()
    -- Any assignment of this spec, not only one to the old profile: the
    -- player chose this profile now, the reload must not switch away.
    if specAssignments and specID and type(specAssignments[tostring(specID)]) == "string" then
        specAssignments[tostring(specID)] = name
    end

    self:RefreshProfileRuntime()
    if not skipReloadPrompt then
        PromptReloadPopup(string.format(LText("Created profile '%s' with the KUI defaults."), name))
    end
    return true
end

-- A small window that asks for a profile name. onName(name) returns ok, err; the
-- error goes to the chat.
local function PromptForName(which, text, onName)
    local function Accept(popup)
        local editBox = popup.EditBox or popup.editBox
        local ok, err = onName(editBox and editBox:GetText())
        if not ok and err and KT and KT.Print then KT:Print(err) end
    end
    StaticPopupDialogs[which] = {
        text = text,
        button1 = ACCEPT or "Accept",
        button2 = CANCEL or "Cancel",
        hasEditBox = true,
        editBoxWidth = 240,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
        OnShow = function(popup)
            local editBox = popup.EditBox or popup.editBox
            if editBox then
                editBox:SetText("")
                editBox:SetFocus()
            end
        end,
        OnAccept = Accept,
        EditBoxOnEnterPressed = function(editBox)
            local popup = editBox:GetParent()
            Accept(popup)
            popup:Hide()
        end,
        EditBoxOnEscapePressed = function(editBox)
            editBox:GetParent():Hide()
        end,
    }
    StaticPopup_Show(which)
end

-- Asks for a name and saves the active profile under it. onSaved runs after a success.
function Mod:PromptSaveCurrentAs(onSaved)
    PromptForName("KT_PROFILE_SAVE_AS", LText("Save Current As"), function(name)
        local ok, err = Mod:SaveCurrentAsProfile(name)
        if ok and onSaved then onSaved() end
        return ok, err
    end)
end

-- Asks for a name and imports the string into a new profile of that name.
-- Returns false and a message at once when the string cannot make a profile.
function Mod:PromptImportAsNew(importString, onImported)
    local info, err = self:InspectProfileString(importString)
    if not info then return false, err end
    if info.type ~= "full" then
        return false, LText("That string only holds some modules. Import it into the active profile.")
    end
    PromptForName("KT_PROFILE_IMPORT_NEW", LText("Name of the imported profile:"), function(name)
        local ok, importErr = Mod:ImportProfileAsNew(importString, name)
        if ok and onImported then onImported() end
        return ok, importErr
    end)
    return true
end

-- Asks for a name and creates the profile. onCreated runs after a success.
function Mod:PromptNewProfile(onCreated)
    PromptForName("KT_PROFILE_NEW", LText("Name of the new profile (KUI defaults):"), function(input)
        local ok, err = Mod:CreateDefaultProfile(input, true)
        if not ok then return ok, err end
        if onCreated then onCreated() end

        -- Icon first, then the /reload: a reload would close the picker.
        local name = KT.db:GetCurrentProfile()
        local shown = (KT.GetProfileDisplayName and KT:GetProfileDisplayName(name)) or name
        local function AskReload()
            PromptReloadPopup(string.format(LText("Created profile '%s' with the KUI defaults."), shown))
        end
        if not (KT.IconPicker and KT.IconPicker.Open) then
            AskReload()
            return true
        end
        KT.IconPicker.Open(Mod:GetProfileIcon(name), function(icon)
            Mod:SetProfileIcon(name, icon)
            if onCreated then onCreated() end
        end, AskReload)
        return true
    end)
end

function Mod:DeleteProfile(name)
    if not KT or not KT.db then
        return false, LText("Database not available.")
    end

    if not name or name == "" then
        return false, LText("Invalid profile.")
    end

    if KT.db:GetCurrentProfile() == name then
        return false, LText("You cannot delete the active profile.")
    end

    KT.db:DeleteProfile(name, true)
    RemoveAssignedProfile(name)
    local meta = GetMetaDB()
    if meta and meta.externalProfiles then
        meta.externalProfiles[name] = nil
    end
    if meta and meta.profileIcons then
        meta.profileIcons[name] = nil
    end

    self:RefreshProfileRuntime()
    return true
end

-- Icon picked for a profile card on the Profiles page (fileID or texture path).
function Mod:GetProfileIcon(name)
    local meta = GetMetaDB()
    return meta and name and meta.profileIcons[name] or nil
end

function Mod:SetProfileIcon(name, icon)
    local meta = GetMetaDB()
    if not meta or not name or name == "" then return end
    meta.profileIcons[name] = icon
end

function Mod:GetCurrentSpecAssignment()
    local meta = GetMetaDB()
    local specID = GetCurrentSpecID()
    if not meta or not specID then
        return nil
    end

    local specKey = tostring(specID)
    local characterAssignments = GetCharacterSpecAssignments(false)
    if characterAssignments and characterAssignments[specKey] ~= nil then
        local assignedProfile = characterAssignments[specKey]
        if type(assignedProfile) == "string" and assignedProfile ~= "" then
            return assignedProfile
        end
        return nil
    end

    return nil
end

function Mod:AssignCurrentSpec(profileName)
    local characterAssignments = GetCharacterSpecAssignments(true)
    local specID = GetCurrentSpecID()
    if not characterAssignments or not specID then
        return false, LText("Could not detect the current specialization.")
    end

    characterAssignments[tostring(specID)] = profileName
    return true
end

function Mod:ClearCurrentSpecAssignment()
    local characterAssignments = GetCharacterSpecAssignments(true)
    local specID = GetCurrentSpecID()
    if not characterAssignments or not specID then
        return false, LText("Could not detect the current specialization.")
    end

    characterAssignments[tostring(specID)] = false
    return true
end

function Mod:HandleSpecChange()
    local specID = GetCurrentSpecID()
    if not specID or not KT or not KT.db then
        return
    end

    local pendingChoices = KT.db.global and KT.db.global.installerProfileChoicePendingByCharacter
    local characterKey = KT.GetInstallerCharacterKey and KT:GetInstallerCharacterKey()
    if characterKey and pendingChoices and pendingChoices[characterKey] then
        return
    end

    local targetProfile = self:GetCurrentSpecAssignment()
    if not targetProfile or targetProfile == "" then
        return
    end

    if KT.db:GetCurrentProfile() == targetProfile then
        return
    end
    -- A deleted profile would be recreated empty.
    if not ProfileExists(targetProfile) then
        return
    end

    if IsProfileChangeBlocked() then
        -- A /reload in combat: the assigned profile waits for its end.
        if self.specWatcher then self.specWatcher:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return
    end

    CaptureCurrentCDMSpec()
    SaveExternalProfileSnapshot(KT.db:GetCurrentProfile())
    KT.db:SetProfile(targetProfile)
    RestoreExternalProfileSnapshot(targetProfile)
    self:RefreshProfileRuntime()
    PromptReloadPopup(string.format(LText("Profile '%s' was automatically assigned to your current specialization."), targetProfile))
end

function Mod:GetCDMSpecEntries()
    local entries = {}
    local _, _, classID = UnitClass("player")
    local cdmProfile = GetCDMProfile()
    if cdmProfile and cdmProfile.activeSpecKey and cdmProfile.activeSpecKey ~= "0" then
        CaptureCurrentCDMSpec()
    end
    local stored = cdmProfile and cdmProfile.specProfiles or nil

    local count = GetNumSpecializationsForClassID and classID and GetNumSpecializationsForClassID(classID) or GetNumSpecializations()
    for index = 1, (count or 0) do
        local specID
        local specName
        local icon

        if GetSpecializationInfoForClassID and classID then
            specID, specName, _, icon = GetSpecializationInfoForClassID(classID, index)
        else
            specID, specName, _, icon = GetSpecializationInfo(index)
        end

        if specID then
            local key = tostring(specID)
            entries[#entries + 1] = {
                key = key,
                name = specName or ("Spec " .. key),
                icon = icon,
                hasData = stored and stored[key] ~= nil or false,
            }
        end
    end

    return entries
end

function Mod:ExportCDMSpellsString(specKeys)
    if type(specKeys) ~= "table" or #specKeys == 0 then
        return nil, LText("Select at least one specialization.")
    end

    CaptureCurrentCDMSpec()

    local cdmProfile = GetCDMProfile()
    if not cdmProfile or not cdmProfile.specProfiles then
        return nil, LText("No saved CDM profiles.")
    end

    local exported = {}
    for _, specKey in ipairs(specKeys) do
        if cdmProfile.specProfiles[specKey] then
            exported[specKey] = DeepCopy(cdmProfile.specProfiles[specKey])
        end
    end

    if not next(exported) then
        return nil, LText("No CDM data for the selected specializations.")
    end

    local payload = KT:GetProfileEnvelope()
    payload.type = "cdm_spells"
    payload.data = exported
    return EncodePayload(CDM_EXPORT_PREFIX, payload)
end

function Mod:ImportCDMSpellsString(importString)
    importString = NormalizeImportString(importString)
    if importString and importString:sub(1, #EXPORT_PREFIX) == EXPORT_PREFIX then
        return false, LText("That string is a general or module profile. Use the profile importer.")
    end

    local payload, err = DecodePayload(CDM_EXPORT_PREFIX, importString)
    if not payload then
        return false, err
    end

    local flavorOK, flavorError = ValidatePayloadFlavor(payload)
    if not flavorOK or payload.type ~= "cdm_spells" then
        return false, flavorError or LText("Invalid CDM string.")
    end

    local cdmProfile = GetCDMProfile()
    if not cdmProfile then
        return false, LText("CDM profile not available.")
    end

    cdmProfile.specProfiles = cdmProfile.specProfiles or {}
    for specKey, specData in pairs(payload.data or {}) do
        cdmProfile.specProfiles[specKey] = DeepCopy(specData)
    end

    local currentSpecKey = tostring(cdmProfile.activeSpecKey or "0")
    if currentSpecKey ~= "0" and cdmProfile.specProfiles[currentSpecKey] then
        ApplyCDMSpecToLive(currentSpecKey)
    end

    self:RefreshProfileRuntime()
    PromptReloadPopup(LText("The CDM profile was imported successfully."))
    return true
end
