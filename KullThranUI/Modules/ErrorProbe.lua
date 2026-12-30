-- ErrorProbe: everything that goes wrong in KullThranUI and its module addons,
-- in a small window. /kterr or /ktsonda (see HandleCommand).
--
-- What it collects (each kind is labelled in the list):
--   lua      Lua errors whose message or call stack goes through a KullThranUI
--            folder, including Blizzard errors that KUI code set off.
--   blocked  ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN, every time, with the
--            function and the combat state (BugGrabber keeps only the first one
--            per addon and session).
--   warning  LUA_WARNING lines that name KUI (12.2: SCRIPT_ERROR for XML and TOC).
--   silent   Failures KUI catches on its own (KT:RecordDebugError, Probe:Report),
--            which never reach an error handler.
--   load     KUI addons that are enabled but did not load (with the client's
--            reason), and module addons whose version differs from the core.
--   module   Modules whose saved "enable" flag disagrees with their real state.
--   spike    Frames in which a KUI addon alone used more than N ms, read from
--            the client's addon profiler counters.
--   hitch    Long frames when the addon profiler is unavailable. They cannot be
--            attributed to an addon, so they only show in the "All" scope.
--   memory   KUI memory that grew between two /kterr memory measurements.
--
-- Cost rules, so that the probe does not cost frame rate:
--   * Nothing runs per frame while the addon profiler exists: spikes come from
--     a C_Timer ticker that reads the client's own counters every few seconds.
--   * A repeated problem only bumps a counter (one table lookup). The call stack
--     and the locals are read the first time only, under a rate limit.
--   * Memory is never measured on a timer (UpdateAddOnMemoryUsage can freeze a
--     frame for a quarter of a second): only on /kterr memory, out of combat.
--   * Spikes are not recorded while KUI does heavy work on purpose (the memory
--     measurement, the Perf Monitor window), which the profiler bills to Core.
--   * The window is built on first open, repainted only while visible (at most
--     5 times per second) and uses a row pool that only grows on resize.
-- Data persists in KUIErrorProbeDB: after /reload or logout it can be read from
-- the SavedVariables file. The last export is stored there too.
--
-- This file is listed first in the TOC so that it also sees errors raised
-- while the rest of the addon loads. It does not depend on Ace or on KT.

local addonName, ns = ...
local _G = _G
local type, tostring, tonumber, pairs, ipairs, pcall, select, next = type, tostring, tonumber, pairs, ipairs, pcall, select, next
local format, find, match, gsub, sub, byte, lower = string.format, string.find, string.match, string.gsub, string.sub, string.byte, string.lower
local concat, sort, remove = table.concat, table.sort, table.remove
local floor, max, min = math.floor, math.max, math.min
local time, date = _G.time, _G.date
local GetTime = _G.GetTime

local Probe = { entries = {}, byKey = {}, session = 0, nextId = 0 }
ns.ErrorProbe = Probe

local DB_VERSION = 2               -- 2: drops the false module entries and self-made spikes of 1
local MAX_KUI, MAX_OTHER = 200, 50
local MESSAGE_MAX, STACK_MAX, LOCALS_MAX = 2000, 3000, 2000
local IGNORED_MAX = 500           -- other addons' errors remembered as "not ours"
local NEW_PER_SEC = 10            -- new entries with stack/locals per second
local SPIKE_INTERVAL = 3          -- seconds between profiler counter reads
local MEM_STEP_KB = 20 * 1024     -- growth between /kterr memory reads worth an entry
local HITCH_SEC = 0.25            -- frame length that counts as a hitch
local SETTLE_SEC = 8              -- quiet time after login and loading screens
local NOTIFY_GAP = 10             -- seconds between chat notices

local DEFAULTS = {
    scope = "kui",      -- "session" | "kui" | "all"
    kind = "all",
    notify = true,
    spikes = true,
    spikeMs = 50,       -- 10 | 50 | 100: profiler counter used for spikes
    paused = false,
}

local KINDS = { "lua", "blocked", "warning", "silent", "load", "module", "spike", "hitch", "memory" }
local KIND_LABEL = {
    all = "All", lua = "Lua error", blocked = "Blocked action", warning = "Lua warning",
    silent = "Silent error", load = "Load problem", module = "Module state",
    spike = "CPU spike", hitch = "Hitch", memory = "Memory",
}
local KIND_COLOR = {
    lua = { 1, 0.35, 0.35 }, blocked = { 1, 0.55, 0.15 }, warning = { 1, 0.85, 0.3 },
    silent = { 0.85, 0.5, 1 }, load = { 0.4, 0.75, 1 }, module = { 0.45, 0.9, 0.85 },
    spike = { 1, 0.45, 0.7 }, hitch = { 0.7, 0.7, 0.75 }, memory = { 0.55, 0.95, 0.45 },
}
local SCOPES = { "session", "kui", "all" }
local SCOPE_LABEL = { session = "KUI, this session", kui = "KUI, saved", all = "All addons" }

local issecret = _G.issecretvalue or function() return false end

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local function LText(text)
    local kt = _G.KullThranUI
    local L = kt and kt.GetLocale and kt:GetLocale()
    if type(L) == "table" and L[text] ~= nil then return L[text] end
    return text
end

local function Say(msg)
    local text = "|cffff5566KUI|r |cff66ccff" .. LText("Error Probe") .. "|r " .. tostring(msg)
    local chat = _G.DEFAULT_CHAT_FRAME
    if chat and chat.AddMessage then chat:AddMessage(text) else print(text) end
end

local function Clip(text, limit)
    if type(text) ~= "string" then return text end
    if #text > limit then return sub(text, 1, limit) .. "\n[...]" end
    return text
end

local function SafeString(value)
    if value == nil then return nil end
    if issecret(value) then return "<secret value>" end
    local ok, text = pcall(tostring, value)
    return ok and text or "<unprintable>"
end

local function IsKUI(text)
    return type(text) == "string" and find(text, "ThranUI", 1, true) ~= nil
end

-- First KUI file reference in a message or stack: addon folder, path, line.
-- Handles truncated paths ("...ullThranUI/Core.lua") and "[path]:line" stacks.
local function Locate(text)
    if type(text) ~= "string" then return nil end
    for folder, path, line in text:gmatch("([%w_]*ThranUI[%w_]*)[/\\]([^:\n%[%]\"']-%.%a%a%a?)[%]\"]*:(%d+)") do
        local suffix = folder:match("ThranUI(.*)$") or ""
        return "KullThranUI" .. suffix, (gsub(path, "\\", "/")), tonumber(line)
    end
    return nil
end

local function ModuleOf(addon)
    if type(addon) ~= "string" then return "?" end
    local rest = addon:match("^KullThranUI_?(.*)$")
    if rest == nil then return addon end
    return rest == "" and "Core" or rest
end

local function Hex(color)
    return format("%02x%02x%02x", floor(color[1] * 255), floor(color[2] * 255), floor(color[3] * 255))
end

local function FirstLine(text)
    if type(text) ~= "string" then return "" end
    return (text:match("^[^\n]*") or text)
end

-- Same problem, different table address: one entry.
local function KeyOf(kind, message)
    return kind .. "|" .. gsub(message, "%x%x%x%x%x%x%x%x+", "#")
end

local function Context()
    local zone = _G.GetRealZoneText and _G.GetRealZoneText() or ""
    local instance = ""
    if _G.IsInInstance then
        local _, kind = _G.IsInInstance()
        instance = kind or ""
    end
    local combat = _G.InCombatLockdown and _G.InCombatLockdown() or false
    return zone, instance, combat and true or false
end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
local function CopyDefaults(dst)
    for key, value in pairs(DEFAULTS) do
        if dst[key] == nil then dst[key] = value end
    end
    return dst
end
Probe.settings = CopyDefaults({})

local budget, budgetTime = NEW_PER_SEC, 0
local function TakeBudget()
    local now = GetTime and GetTime() or 0
    budget = min(NEW_PER_SEC, budget + (now - budgetTime) * NEW_PER_SEC)
    budgetTime = now
    if budget < 1 then return false end
    budget = budget - 1
    return true
end

local function Trim()
    local entries = Probe.entries
    local kuiCount, otherCount = 0, 0
    for i = 1, #entries do
        if entries[i].kui then kuiCount = kuiCount + 1 else otherCount = otherCount + 1 end
    end
    if kuiCount <= MAX_KUI and otherCount <= MAX_OTHER then return end
    -- Oldest first by last occurrence; drop from the group that overflows.
    local order = {}
    for i = 1, #entries do order[i] = entries[i] end
    sort(order, function(a, b) return (a.last or 0) < (b.last or 0) end)
    local drop = {}
    for _, entry in ipairs(order) do
        if entry.kui and kuiCount > MAX_KUI then
            drop[entry] = true; kuiCount = kuiCount - 1
        elseif not entry.kui and otherCount > MAX_OTHER then
            drop[entry] = true; otherCount = otherCount - 1
        end
    end
    for i = #entries, 1, -1 do
        local entry = entries[i]
        if drop[entry] then
            remove(entries, i)
            Probe.byKey[entry.key] = nil
        end
    end
end

local lastNotice = -NOTIFY_GAP
local function Notify(entry)
    if not Probe.settings.notify or not entry.kui then return end
    local now = GetTime and GetTime() or 0
    if now - lastNotice < NOTIFY_GAP then return end
    lastNotice = now
    Say(format(LText("%s in %s: %s  (/kterr)"), LText(KIND_LABEL[entry.kind] or entry.kind),
        entry.module or "?", Clip(FirstLine(entry.message), 90)))
end

local function Touch(entry)
    local now = time and time() or 0
    entry.last = now
    if entry.session ~= Probe.session then
        entry.session = Probe.session
        entry.sessionCount = 0
        entry.sessions = (entry.sessions or 1) + 1
    end
    entry.count = (entry.count or 0) + 1
    entry.sessionCount = (entry.sessionCount or 0) + 1
    local zone, instance, combat = Context()
    entry.zone, entry.instance, entry.combat = zone, instance, combat
end

-- Adds or bumps an entry. `data` holds the fields of a new entry; on a repeat
-- only the counters, time and context change (plus `refresh` fields if given).
function Probe:Add(kind, message, data, refresh)
    if self.settings.paused then return nil end
    message = Clip(SafeString(message) or "", MESSAGE_MAX)
    local key = (data and data.key) or KeyOf(kind, message)
    local entry = self.byKey[key]
    if entry then
        local firstThisSession = entry.session ~= self.session
        Touch(entry)
        if refresh then for field, value in pairs(refresh) do entry[field] = value end end
        if firstThisSession then Notify(entry) end
        self:MarkDirty()
        return entry
    end

    local kui = data and data.kui
    if kui == nil then kui = IsKUI(message) end
    if not kui and self.settings.scope ~= "all" and not (data and data.keepOther) then
        -- Outside KUI and not being watched: count nothing, store nothing.
        return nil
    end

    self.nextId = self.nextId + 1
    if self.db then self.db.nextId = self.nextId end
    entry = {
        id = self.nextId, key = key, kind = kind, kui = kui and true or false,
        message = message, first = time and time() or 0, session = self.session,
        count = 0, sessionCount = 0, sessions = 1,
    }
    if data then
        for field, value in pairs(data) do
            if field ~= "key" and field ~= "keepOther" and entry[field] == nil then entry[field] = value end
        end
    end
    if refresh then
        for field, value in pairs(refresh) do entry[field] = value end
    end
    if not entry.addon then
        local addon, file, line = Locate(message)
        if not addon then
            addon, file, line = Locate(entry.stack)
            entry.via = addon and "stack" or nil
        end
        entry.addon, entry.file, entry.line = addon, file, line
    end
    entry.module = entry.module or (entry.addon and ModuleOf(entry.addon)) or "?"
    Touch(entry)
    self.entries[#self.entries + 1] = entry
    self.byKey[key] = entry
    Trim()
    Notify(entry)
    self:MarkDirty()
    return entry
end

-- Public: modules report a failure they handled themselves.
--   KT.ErrorProbe:Report("Nameplates", "could not resolve the plate", err)
function Probe:Report(source, message, detail)
    local text = tostring(message or "")
    if detail ~= nil then text = text .. ": " .. (SafeString(detail) or "") end
    local addon = type(source) == "string" and (source:match("^KullThranUI") and source or ("KullThranUI_" .. source)) or nil
    return self:Add("silent", text, {
        key = KeyOf("silent", tostring(source) .. "|" .. text),
        kui = true, source = SafeString(source), addon = addon,
        module = type(source) == "string" and ModuleOf(addon) or nil,
    })
end

function Probe:Clear()
    for i = #self.entries, 1, -1 do self.entries[i] = nil end
    for key in pairs(self.byKey) do self.byKey[key] = nil end
    self.selected = nil
    self:MarkDirty()
end

---------------------------------------------------------------------------
-- Capture: Lua errors
---------------------------------------------------------------------------
-- Reads the stack and locals at the level where the error happened. The level
-- comes from the client's call stack heights; `base` is the fallback.
local function GrabStack(base)
    local level = base or 3
    local height = _G.GetCallstackHeight and _G.GetCallstackHeight()
    local errorHeight = _G.GetErrorCallstackHeight and _G.GetErrorCallstackHeight()
    if height and errorHeight then level = height - (errorHeight - 1) end
    local stack = _G.debugstack and _G.debugstack(level)
    if issecret(stack) then stack = "debugstack() returned secrets." end
    local locals = _G.debuglocals and _G.debuglocals(level)
    if issecret(locals) then locals = "debuglocals() returned secrets." end
    return stack, locals
end

-- Other addons' errors already seen to have nothing of KUI in them: skipped
-- without reading their stack again, so a spamming addon costs one lookup.
local ignored, ignoredCount = {}, 0
function Probe:ForgetIgnored()
    ignored, ignoredCount = {}, 0
end

-- Decides cheaply what to do with an error: "skip" (paused or known foreign),
-- "count" (known entry, or over the rate limit) or "detail" (read the stack).
local function Triage(message)
    if Probe.settings.paused then return "skip" end
    local key = KeyOf("lua", Clip(SafeString(message) or "", MESSAGE_MAX))
    if ignored[key] then return "skip" end
    if Probe.byKey[key] then return "count" end
    return TakeBudget() and "detail" or "count"
end

local function RecordLua(message, stack, locals)
    local text = SafeString(message) or ""
    local kui = IsKUI(text) or IsKUI(stack)
    if not kui and Probe.settings.scope ~= "all" then
        if stack then
            if ignoredCount >= IGNORED_MAX then Probe:ForgetIgnored() end
            ignored[KeyOf("lua", Clip(text, MESSAGE_MAX))] = true
            ignoredCount = ignoredCount + 1
        end
        return
    end
    Probe:Add("lua", text, {
        kui = kui,
        stack = Clip(SafeString(stack), STACK_MAX),
        locals = Clip(SafeString(locals), LOCALS_MAX),
    })
end

local previousHandler
local function ErrorHandler(message, ...)
    local okTriage, action = pcall(Triage, message)
    if okTriage and action ~= "skip" then
        local stack, locals
        if action == "detail" then
            -- Fallback levels inside GrabStack: 1 itself, 2 pcall, 3 this handler, 4 the error.
            local okStack, s, l = pcall(GrabStack, 4)
            if okStack then stack, locals = s, l end
        end
        pcall(RecordLua, message, stack, locals)
    end
    if previousHandler then return previousHandler(message, ...) end
end

-- BugGrabber replaces seterrorhandler with a no-op, so when it is present we
-- read each error it grabbed (it already holds the stack and the locals).
local bugGrabberHooked = false
local function OnBugGrabbed(_, tableID)
    local grabber = _G.BugGrabber
    local err = grabber and grabber.GetErrorByID and grabber:GetErrorByID(tableID)
    if type(err) ~= "table" then return end
    local message = SafeString(err.message) or ""
    if Probe.settings.paused then return end
    local kui = IsKUI(message) or IsKUI(err.stack)
    if message:find("^LUA_WARNING") then
        Probe:Add("warning", message, { kui = kui })
    elseif message:find("^%[ADDON_ACTION_") then
        return -- recorded by our own event handler, every time
    else
        Probe:Add("lua", message, {
            kui = kui,
            stack = Clip(SafeString(err.stack), STACK_MAX),
            locals = Clip(SafeString(err.locals), LOCALS_MAX),
        })
    end
end

local function HookErrors()
    local grabber = _G.BugGrabber
    if grabber and grabber.GetErrorByID and _G.EventRegistry and not bugGrabberHooked then
        bugGrabberHooked = true
        Probe.source = "BugGrabber"
        _G.EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", OnBugGrabbed, Probe)
        return
    end
    if bugGrabberHooked or Probe.handlerSet then return end
    if type(_G.seterrorhandler) == "function" and type(_G.geterrorhandler) == "function" then
        previousHandler = _G.geterrorhandler()
        _G.seterrorhandler(ErrorHandler)
        Probe.handlerSet = true
        Probe.source = "handler"
    end
end

---------------------------------------------------------------------------
-- Capture: events (blocked actions, warnings)
---------------------------------------------------------------------------
local eventFrame = _G.CreateFrame("Frame")
local events = {}

function events.ADDON_ACTION_BLOCKED(event, addon, func)
    addon, func = SafeString(addon) or "?", SafeString(func) or "?"
    local kui = IsKUI(addon)
    local msg = format("%s: %s -> %s", event, addon, func)
    local taintLog = _G.GetCVar and _G.GetCVar("taintLog")
    Probe:Add("blocked", msg, {
        kui = kui, addon = kui and addon or nil, func = func,
        note = (taintLog and taintLog ~= "0") and "Logs/taint.log" or nil,
    })
end
events.ADDON_ACTION_FORBIDDEN = events.ADDON_ACTION_BLOCKED

function events.LUA_WARNING(_, a, b)
    if Probe.source == "BugGrabber" then return end -- BugGrabber forwards it
    local text = type(a) == "string" and a or (type(b) == "string" and b) or SafeString(b) or ""
    Probe:Add("warning", "LUA_WARNING: " .. text, { kui = IsKUI(text) })
end

-- 12.2 replaced LUA_WARNING with SCRIPT_ERROR, which also repeats the Lua errors
-- that the error handler already gives us: only XML and TOC problems are new.
function events.SCRIPT_ERROR(_, errorType, errorText)
    local types = _G.Enum and _G.Enum.ScriptErrorType
    if not types or (errorType ~= types.Xml and errorType ~= types.Toc) then return end
    local text = SafeString(errorText) or ""
    Probe:Add("warning", (errorType == types.Xml and "XML: " or "TOC: ") .. text, { kui = IsKUI(text) })
end

---------------------------------------------------------------------------
-- Checks: load state, module state
---------------------------------------------------------------------------
local AddOns = _G.C_AddOns
local function NumAddOns()
    if AddOns and AddOns.GetNumAddOns then return AddOns.GetNumAddOns() end
    return _G.GetNumAddOns and _G.GetNumAddOns() or 0
end
local function AddOnInfo(index)
    local f = (AddOns and AddOns.GetAddOnInfo) or _G.GetAddOnInfo
    if not f then return nil end
    return f(index)
end
local function IsLoaded(name)
    if AddOns and AddOns.IsAddOnLoaded then return AddOns.IsAddOnLoaded(name) end
    return _G.IsAddOnLoaded and _G.IsAddOnLoaded(name)
end
local function IsLoadOnDemand(name)
    local f = (AddOns and AddOns.IsAddOnLoadOnDemand) or _G.IsAddOnLoadOnDemand
    return f and f(name)
end
local function Metadata(name, field)
    local f = (AddOns and AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
    return f and f(name, field)
end

function Probe:KUIAddOns(loadedOnly)
    local list = {}
    for i = 1, NumAddOns() do
        local name = AddOnInfo(i)
        if type(name) == "string" and name:find("^KullThranUI") and (not loadedOnly or IsLoaded(name)) then
            list[#list + 1] = name
        end
    end
    return list
end

function Probe:CheckLoad()
    local coreVersion = Metadata("KullThranUI", "Version")
    for i = 1, NumAddOns() do
        local name, _, _, loadable, reason = AddOnInfo(i)
        if type(name) == "string" and name:find("^KullThranUI") then
            local loaded = IsLoaded(name)
            if not loaded and reason ~= "DISABLED" and not IsLoadOnDemand(name) then
                local why = reason and (_G["ADDON_" .. reason] or reason) or "?"
                self:Add("load", format(LText("%s is enabled but did not load: %s"), name, tostring(why)), {
                    key = "load|" .. name, kui = true, addon = name, reason = reason,
                })
            elseif loaded and coreVersion and name ~= "KullThranUI" then
                local version = Metadata(name, "Version")
                -- Local development tools (SkinAudit and the like) carry "dev", not a release number.
                if version and version ~= coreVersion and version ~= "dev" then
                    self:Add("load", format(LText("%s is version %s, the core is %s: mixed install"), name, version, coreVersion), {
                        key = "version|" .. name, kui = true, addon = name,
                    })
                end
            end
        end
    end
end

function Probe:CheckModules()
    local AceAddon = _G.LibStub and _G.LibStub("AceAddon-3.0", true)
    if not AceAddon then return end
    local seen = {}
    local function check(name, module)
        if not module or seen[module] then return end
        seen[module] = true
        local enabled = module.IsEnabled and module:IsEnabled()
        local db = rawget(module, "db")
        local flag
        if type(db) == "table" then flag = rawget(db, "enable") end
        if type(flag) == "boolean" and enabled ~= nil and flag ~= enabled then
            self:Add("module", format(LText("%s: saved enable=%s but the module is %s"), tostring(name), tostring(flag),
                enabled and LText("running") or LText("stopped")), {
                key = "module|" .. tostring(name), kui = true, module = tostring(name),
            })
        end
    end
    local kt = AceAddon:GetAddon("KullThranUI", true)
    if kt and kt.IterateModules then
        for name, module in kt:IterateModules() do check(name, module) end
    end
    if AceAddon.IterateAddons then
        for name, addon in AceAddon:IterateAddons() do
            if type(name) == "string" and name:find("^KullThranUI_") then check(name, addon) end
        end
    end
end

---------------------------------------------------------------------------
-- Checks: performance (spikes, hitches, memory)
---------------------------------------------------------------------------
local Profiler = _G.C_AddOnProfiler
local Metric = _G.Enum and _G.Enum.AddOnProfilerMetric

local function ProfilerOK()
    if not (Profiler and Profiler.GetAddOnMetric and Metric) then return false end
    if Profiler.IsEnabled then
        local ok, enabled = pcall(Profiler.IsEnabled)
        if ok and not enabled then return false end
    end
    return true
end

local function SpikeMetric()
    local ms = Probe.settings.spikeMs
    if not Metric then return nil end
    if ms == 10 then return Metric.CountTimeOver10Ms end
    if ms == 100 then return Metric.CountTimeOver100Ms end
    return Metric.CountTimeOver50Ms
end

local function ReadMetric(name, which)
    if not which then return nil end
    local ok, value = pcall(Profiler.GetAddOnMetric, name, which)
    if ok and type(value) == "number" then return value end
    return nil
end

local settleUntil = 0
local spikeBase = {}
local spikeAddOns

-- Work that KUI itself starts on purpose and that the profiler bills to the
-- core: the probe's own memory measurement and the Perf Monitor window (it
-- refreshes addon memory while open). Spikes are not recorded meanwhile.
local function OwnHeavyWork()
    if GetTime() < (Probe.quietUntil or 0) then return true end
    local kt = _G.KullThranUI
    local perf = kt and kt.PerfMonitor
    return perf and perf.frame and perf.frame.IsShown and perf.frame:IsShown() or false
end

local function SpikeTick()
    if not Probe.settings.spikes or Probe.settings.paused or not ProfilerOK() then return end
    local which = SpikeMetric()
    if not which then return end
    spikeAddOns = spikeAddOns or Probe:KUIAddOns(true)
    local settling = (GetTime() < settleUntil) or Probe.loading or OwnHeavyWork()
    for _, name in ipairs(spikeAddOns) do
        local count = ReadMetric(name, which)
        if count then
            local base = spikeBase[name]
            local now = {
                count = count,
                over100 = ReadMetric(name, Metric.CountTimeOver100Ms) or 0,
                over500 = ReadMetric(name, Metric.CountTimeOver500Ms) or 0,
                peak = ReadMetric(name, Metric.PeakTime) or 0,
            }
            spikeBase[name] = now
            if base and count > base.count and not settling then
                local delta = count - base.count
                -- PeakTime is the session peak: it only belongs to these frames
                -- when it rose since the previous read.
                local refresh = {}
                if now.peak > base.peak then refresh.peakMs = floor(now.peak * 10 + 0.5) / 10 end
                local entry = Probe:Add("spike", format(LText("%s used more than %d ms in a frame"), name, Probe.settings.spikeMs), {
                    key = "spike|" .. name .. "|" .. Probe.settings.spikeMs, kui = true, addon = name,
                }, refresh)
                if entry then
                    -- One bump per tick; the count is the number of slow frames.
                    if delta > 1 then
                        entry.count = entry.count + delta - 1
                        entry.sessionCount = entry.sessionCount + delta - 1
                    end
                    entry.over100 = (entry.over100 or 0) + max(0, now.over100 - base.over100)
                    entry.over500 = (entry.over500 or 0) + max(0, now.over500 - base.over500)
                    entry.detail = format(LText("%d over 100 ms, %d over 500 ms"), entry.over100, entry.over500)
                end
            end
        end
    end
end

-- Without the addon profiler: a single comparison per frame.
local hitchFrame
local function StartHitchWatch()
    if hitchFrame or ProfilerOK() then return end
    hitchFrame = _G.CreateFrame("Frame")
    hitchFrame:SetScript("OnUpdate", function(_, elapsed)
        if elapsed > HITCH_SEC and not Probe.loading and GetTime() > settleUntil then
            local ms = floor(elapsed * 1000)
            Probe:Add("hitch", LText("Long frame (no addon profiler to say whose)"), {
                key = "hitch", kui = false, keepOther = true,
            }, { peakMs = max(ms, (Probe.byKey.hitch and Probe.byKey.hitch.peakMs) or 0) })
        end
    end)
end

-- Memory is measured only when asked (/kterr memory): UpdateAddOnMemoryUsage
-- walks the memory of every addon and can freeze a frame for a quarter of a
-- second, so it never runs on a timer. Out of combat only.
local memBase
function Probe:MeasureMemory()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        Say(LText("Not in combat: measuring memory freezes the game for a moment."))
        return
    end
    local update = (AddOns and AddOns.UpdateAddOnMemoryUsage) or _G.UpdateAddOnMemoryUsage
    local usage = (AddOns and AddOns.GetAddOnMemoryUsage) or _G.GetAddOnMemoryUsage
    if not (update and usage) then return end
    self.quietUntil = GetTime() + SPIKE_INTERVAL * 2
    update()
    local total, list = 0, {}
    for _, name in ipairs(self:KUIAddOns(true)) do
        local kb = usage(name) or 0
        total = total + kb
        list[#list + 1] = { name = ModuleOf(name), kb = kb }
    end
    sort(list, function(a, b) return a.kb > b.kb end)
    local top = {}
    for i = 1, min(5, #list) do top[i] = format("%s %.1f MB", list[i].name, list[i].kb / 1024) end
    self.memoryKB = total
    Say(format(LText("KUI memory: %.1f MB (%s)"), total / 1024, concat(top, ", ")))
    if not memBase then
        memBase = total
    elseif total - memBase >= MEM_STEP_KB then
        self:Add("memory", LText("KUI memory keeps growing"), { key = "memory|growth", kui = true, module = "KUI" },
            { detail = format("%.1f MB -> %.1f MB", memBase / 1024, total / 1024) })
    end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
local function HookKT()
    local kt = _G.KullThranUI
    if type(kt) ~= "table" or Probe.ktHooked then return end
    Probe.ktHooked = true
    kt.ErrorProbe = Probe
    if type(kt.RecordDebugError) == "function" and _G.hooksecurefunc then
        _G.hooksecurefunc(kt, "RecordDebugError", function(_, source, message)
            -- "Lua" is the core's own copy of handler errors: already recorded.
            if source == "Lua" then return end
            Probe:Add("silent", SafeString(message), {
                key = KeyOf("silent", tostring(source) .. "|" .. tostring(message)),
                kui = true, source = SafeString(source), module = SafeString(source),
            })
        end)
    end
end

local function LoadSaved()
    local db = _G.KUIErrorProbeDB
    if type(db) ~= "table" or db.version ~= DB_VERSION then
        db = { version = DB_VERSION }
        _G.KUIErrorProbeDB = db
    end
    db.settings = CopyDefaults(type(db.settings) == "table" and db.settings or {})
    db.session = (tonumber(db.session) or 0) + 1
    if type(db.entries) ~= "table" then db.entries = {} end

    -- Entries caught while the addon was loading belong to this session.
    local early = Probe.entries
    local merged, byKey = {}, {}
    local nextId = tonumber(db.nextId) or 0
    for _, entry in ipairs(db.entries) do
        if type(entry) == "table" and entry.key then
            merged[#merged + 1] = entry
            byKey[entry.key] = entry
            nextId = max(nextId, tonumber(entry.id) or 0)
        end
    end
    for _, entry in ipairs(early) do
        local old = byKey[entry.key]
        if old then
            old.count = (old.count or 0) + entry.count
            old.sessionCount = entry.sessionCount
            old.session, old.last = db.session, entry.last
            old.sessions = (old.sessions or 1) + 1
            old.zone, old.instance, old.combat = entry.zone, entry.instance, entry.combat
        else
            nextId = nextId + 1
            entry.id = nextId
            entry.session = db.session
            merged[#merged + 1] = entry
            byKey[entry.key] = entry
        end
    end
    db.entries = merged
    Probe.db = db
    Probe.entries = merged
    Probe.byKey = byKey
    Probe.nextId = nextId
    Probe.session = db.session
    Probe.settings = db.settings
    Trim()
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if events[event] then
        pcall(events[event], event, ...)
        return
    end
    if event == "ADDON_LOADED" then
        local name = ...
        if name == addonName then
            LoadSaved()
            HookKT()
        end
        if type(name) == "string" and name:find("^KullThranUI") then spikeAddOns = nil end
        HookErrors() -- picks up a BugGrabber embedded in an addon loaded later
    elseif event == "PLAYER_LOGIN" then
        HookKT()
        settleUntil = GetTime() + SETTLE_SEC
        _G.C_Timer.After(SETTLE_SEC, function()
            pcall(Probe.CheckLoad, Probe)
            pcall(Probe.CheckModules, Probe)
        end)
        _G.C_Timer.NewTicker(SPIKE_INTERVAL, SpikeTick)
        StartHitchWatch()
    elseif event == "LOADING_SCREEN_ENABLED" then
        Probe.loading = true
    elseif event == "LOADING_SCREEN_DISABLED" then
        Probe.loading = false
        settleUntil = GetTime() + SETTLE_SEC
    end
end)

for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "LOADING_SCREEN_ENABLED",
    "LOADING_SCREEN_DISABLED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "LUA_WARNING", "SCRIPT_ERROR" }) do
    pcall(eventFrame.RegisterEvent, eventFrame, event)
end
HookErrors()

---------------------------------------------------------------------------
-- Views and export
---------------------------------------------------------------------------
local function DateText(stamp)
    if not (date and stamp) then return "" end
    return date("%Y-%m-%d %H:%M:%S", stamp)
end

function Probe:Visible()
    local scope, kind = self.settings.scope, self.settings.kind
    local list = {}
    for _, entry in ipairs(self.entries) do
        local inScope = (scope == "all") or (entry.kui and (scope == "kui" or entry.session == self.session))
        if inScope and (kind == "all" or entry.kind == kind) then list[#list + 1] = entry end
    end
    sort(list, function(a, b)
        if (a.last or 0) ~= (b.last or 0) then return (a.last or 0) > (b.last or 0) end
        return (a.id or 0) > (b.id or 0)
    end)
    return list
end

local FIELDS = { "id", "kind", "kui", "addon", "module", "file", "line", "via", "count", "sessionCount", "sessions",
    "first", "last", "session", "combat", "zone", "instance", "func", "reason", "source", "peakMs", "over100", "over500",
    "detail", "note", "message", "stack", "locals" }

local function FieldText(entry, field)
    local value = entry[field]
    if field == "first" or field == "last" then return DateText(value) end
    if value == nil then return "" end
    return tostring(value)
end

local function CSVCell(text)
    text = gsub(text, "\r\n", "\n")
    if find(text, "[,\"\n\r;]") then return "\"" .. gsub(text, "\"", "\"\"") .. "\"" end
    return text
end

function Probe:CSV(list)
    local lines = { concat(FIELDS, ",") }
    for _, entry in ipairs(list) do
        local cells = {}
        for i, field in ipairs(FIELDS) do cells[i] = CSVCell(FieldText(entry, field)) end
        lines[#lines + 1] = concat(cells, ",")
    end
    return concat(lines, "\n")
end

local JSON_ESCAPE = { ["\""] = "\\\"", ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function JSONString(text)
    text = gsub(text, "[%c\"\\]", function(char)
        return JSON_ESCAPE[char] or format("\\u%04x", byte(char))
    end)
    return "\"" .. text .. "\""
end

local function JSONValue(value)
    local kind = type(value)
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then return "null" end
        return (value == floor(value) and value < 1e15 and value > -1e15) and format("%d", value) or format("%.4f", value)
    elseif kind == "boolean" then
        return value and "true" or "false"
    elseif kind == "table" then
        if #value > 0 or next(value) == nil then
            local parts = {}
            for i, item in ipairs(value) do parts[i] = JSONValue(item) end
            return "[" .. concat(parts, ",") .. "]"
        end
        local keys, parts = {}, {}
        for key in pairs(value) do keys[#keys + 1] = tostring(key) end
        sort(keys)
        for _, key in ipairs(keys) do parts[#parts + 1] = JSONString(key) .. ":" .. JSONValue(value[key]) end
        return "{" .. concat(parts, ",") .. "}"
    elseif value == nil then
        return "null"
    end
    return JSONString(tostring(value))
end

function Probe:Meta()
    local version, build, _, interface = nil, nil, nil, nil
    if _G.GetBuildInfo then version, build, _, interface = _G.GetBuildInfo() end
    local kt = _G.KullThranUI
    local addons = {}
    for _, name in ipairs(self:KUIAddOns(true)) do addons[name] = Metadata(name, "Version") or "?" end
    return {
        generated = DateText(time and time()),
        client = format("%s (%s)", tostring(version), tostring(build)),
        interface = interface,
        forever = kt and kt.IS_FOREVER and true or false,
        locale = _G.GetLocale and _G.GetLocale() or "",
        kuiVersion = Metadata("KullThranUI", "Version"),
        session = self.session,
        source = self.source or "none",
        addonProfiler = ProfilerOK(),
        spikeMs = self.settings.spikeMs,
        taintLog = _G.GetCVar and _G.GetCVar("taintLog") or nil,
        memoryKB = self.memoryKB and floor(self.memoryKB) or nil,
        scope = self.settings.scope,
        kind = self.settings.kind,
        loadedAddons = addons,
    }
end

function Probe:JSON(list)
    local items = {}
    for i, entry in ipairs(list) do
        local copy = {}
        for _, field in ipairs(FIELDS) do
            local value = entry[field]
            if field == "first" or field == "last" then value = value and DateText(value) end
            if value ~= nil then copy[field] = value end
        end
        items[i] = JSONValue(copy)
    end
    return "{\"meta\":" .. JSONValue(self:Meta()) .. ",\n\"entries\":[\n" .. concat(items, ",\n") .. "\n]}"
end

function Probe:Export(kind)
    local list = self:Visible()
    local text = kind == "json" and self:JSON(list) or self:CSV(list)
    if self.db then self.db.lastExport = { format = kind, time = DateText(time and time()), count = #list, text = text } end
    return text, #list
end

function Probe:DetailText(entry)
    if not entry then return LText("Select an entry to see its details.") end
    local out = {}
    local function add(label, value)
        if value ~= nil and value ~= "" then out[#out + 1] = "|cff8899aa" .. LText(label) .. ":|r " .. tostring(value) end
    end
    local color = KIND_COLOR[entry.kind] or { 1, 1, 1 }
    out[#out + 1] = format("|cff%s%s|r  #%d", Hex(color), LText(KIND_LABEL[entry.kind] or entry.kind), entry.id or 0)
    add("Module", entry.module)
    if entry.file then add("File", format("%s/%s:%s", entry.addon or "?", entry.file, tostring(entry.line or "?"))) end
    if entry.via == "stack" then add("Found in", LText("call stack (the error is in another file)")) end
    add("Count", format(LText("%d total, %d this session, %d sessions"), entry.count or 0, entry.sessionCount or 0, entry.sessions or 1))
    add("First seen", DateText(entry.first))
    add("Last seen", DateText(entry.last))
    add("Zone", (entry.zone or "") .. ((entry.instance and entry.instance ~= "" and entry.instance ~= "none") and (" (" .. entry.instance .. ")") or ""))
    add("In combat", entry.combat and LText("yes") or LText("no"))
    add("Function", entry.func)
    add("Source", entry.source)
    add("Reason", entry.reason)
    if entry.peakMs then add("Peak", format("%.1f ms", entry.peakMs)) end
    add("Detail", entry.detail)
    add("See", entry.note)
    out[#out + 1] = ""
    out[#out + 1] = entry.message or ""
    if entry.stack and entry.stack ~= "" then
        out[#out + 1] = ""
        out[#out + 1] = "|cff8899aa" .. LText("Stack") .. ":|r"
        out[#out + 1] = entry.stack
    end
    if entry.locals and entry.locals ~= "" then
        out[#out + 1] = ""
        out[#out + 1] = "|cff8899aa" .. LText("Locals") .. ":|r"
        out[#out + 1] = entry.locals
    end
    return concat(out, "\n")
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local WHITE = "Interface\\Buttons\\WHITE8x8"
local ROW_H = 16
local FONT = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local ACCENT = { 0.96, 0.26, 0.36 }

local function MakeText(parent, size, justify, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size or 11, "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(r or 0.92, g or 0.92, b or 0.95)
    return fs
end

local function MakeButton(parent, text, width, onClick)
    local b = _G.CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, 20)
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropColor(0.12, 0.12, 0.15, 1)
    b:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
    b.text = MakeText(b, 10, "CENTER")
    b.text:SetPoint("LEFT", 3, 0)
    b.text:SetPoint("RIGHT", -3, 0)
    b.text:SetWordWrap(false)
    b.text:SetText(text)
    b:SetScript("OnEnter", function(s) s:SetBackdropColor(0.2, 0.2, 0.25, 1) end)
    b:SetScript("OnLeave", function(s) s:SetBackdropColor(0.12, 0.12, 0.15, 1) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- Read-only, selectable multi-line text in a scroll frame.
local function MakeTextArea(parent)
    local holder = _G.CreateFrame("Frame", nil, parent, "BackdropTemplate")
    holder:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    holder:SetBackdropColor(0, 0, 0, 0.35)
    holder:SetBackdropBorderColor(0.2, 0.2, 0.25, 1)
    local scroll = _G.CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local edit = _G.CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetMaxLetters(0)
    edit:SetAutoFocus(false)
    edit:SetFont(FONT, 10, "")
    edit:SetTextColor(0.9, 0.9, 0.93)
    edit:SetWidth(200)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(self.fixedText or "") end
    end)
    scroll:SetScrollChild(edit)
    holder:SetScript("OnSizeChanged", function(_, width) edit:SetWidth(max(50, width - 32)) end)
    function holder:SetContent(text)
        edit.fixedText = text
        edit:SetText(text)
        edit:SetCursorPosition(0)
        scroll:SetVerticalScroll(0)
    end
    holder.edit = edit
    return holder
end

local function CycleValue(list, current)
    for i, value in ipairs(list) do
        if value == current then return list[i % #list + 1] end
    end
    return list[1]
end

function Probe:MarkDirty()
    if not (self.frame and self.frame:IsShown()) or self.refreshQueued then return end
    self.refreshQueued = true
    _G.C_Timer.After(0.2, function()
        Probe.refreshQueued = false
        Probe:Refresh()
    end)
end

function Probe:SavePosition()
    local f = self.frame
    if not (f and self.db) then return end
    local point, _, relPoint, x, y = f:GetPoint(1)
    self.db.window = { point = point, relPoint = relPoint, x = x, y = y, w = f:GetWidth(), h = f:GetHeight() }
end

function Probe:EnsureRows()
    local listHeight = self.list:GetHeight() or 0
    local needed = max(1, floor(listHeight / ROW_H))
    self.visibleRows = needed
    for i = #self.rows + 1, needed do
        local row = _G.CreateFrame("Button", nil, self.list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.count = MakeText(row, 10, "RIGHT", 0.75, 0.75, 0.8)
        row.count:SetPoint("LEFT", 2, 0)
        row.count:SetWidth(34)
        row.kind = row:CreateTexture(nil, "ARTWORK")
        row.kind:SetSize(3, ROW_H - 4)
        row.kind:SetPoint("LEFT", 40, 0)
        row.text = MakeText(row, 10, "LEFT")
        row.text:SetPoint("LEFT", 47, 0)
        row.text:SetPoint("RIGHT", -2, 0)
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", function(self)
            Probe.selected = self.entry
            Probe:Refresh()
        end)
        row:SetScript("OnEnter", function(self) self.bg:SetColorTexture(1, 1, 1, 0.08) end)
        row:SetScript("OnLeave", function(self) Probe:PaintRowBackground(self) end)
        self.rows[i] = row
    end
end

function Probe:PaintRowBackground(row)
    if row.entry and row.entry == self.selected then
        row.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
    else
        row.bg:SetColorTexture(1, 1, 1, row.index % 2 == 0 and 0.03 or 0)
    end
end

function Probe:BuildUI()
    if self.frame then return end
    local f = _G.CreateFrame("Frame", "KullThranUI_ErrorProbeFrame", _G.UIParent, "BackdropTemplate")
    self.frame = f
    local saved = self.db and self.db.window
    f:SetSize(saved and saved.w or 430, saved and saved.h or 430)
    if saved and saved.point then
        f:SetPoint(saved.point, _G.UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        f:SetPoint("CENTER", _G.UIParent, "CENTER", 260, 40)
    end
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(340, 300, 1000, 900) elseif f.SetMinResize then f:SetMinResize(340, 300) end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); Probe:SavePosition() end)
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(0.04, 0.04, 0.05, 0.95)
    f:SetBackdropBorderColor(0.25, 0.25, 0.3, 1)
    f:Hide()
    _G.tinsert(_G.UISpecialFrames, "KullThranUI_ErrorProbeFrame")

    local title = MakeText(f, 13, "LEFT", 1, 1, 1)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("|cfff54259KUI|r " .. LText("Error Probe"))
    self.sub = MakeText(f, 10, "RIGHT", 0.6, 0.6, 0.65)
    self.sub:SetPoint("TOPRIGHT", -32, -10)
    self.sub:SetPoint("LEFT", title, "RIGHT", 8, 0)
    self.sub:SetWordWrap(false)
    local close = MakeButton(f, "x", 20, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)

    -- Filters
    self.scopeBtn = MakeButton(f, "", 120, function()
        Probe.settings.scope = CycleValue(SCOPES, Probe.settings.scope)
        Probe:ForgetIgnored()
        Probe.scroll = 0
        Probe:Refresh()
    end)
    self.scopeBtn:SetPoint("TOPLEFT", 10, -30)
    self.kindBtn = MakeButton(f, "", 120, function()
        local order = { "all" }
        for _, kind in ipairs(KINDS) do order[#order + 1] = kind end
        Probe.settings.kind = CycleValue(order, Probe.settings.kind)
        Probe.scroll = 0
        Probe:Refresh()
    end)
    self.kindBtn:SetPoint("LEFT", self.scopeBtn, "RIGHT", 4, 0)
    self.kindBtn:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then Probe.settings.kind = "all"; Probe:Refresh() end
    end)
    self.pauseBtn = MakeButton(f, "", 70, function()
        Probe.settings.paused = not Probe.settings.paused
        Probe:Refresh()
    end)
    self.pauseBtn:SetPoint("LEFT", self.kindBtn, "RIGHT", 4, 0)
    self.pauseBtn:SetPoint("RIGHT", -10, 0)

    -- List (top) and detail (bottom)
    self.list = _G.CreateFrame("Frame", nil, f)
    self.list:SetPoint("TOPLEFT", 10, -56)
    self.list:SetPoint("RIGHT", -10, 0)
    self.list:EnableMouseWheel(true)
    self.list:SetScript("OnMouseWheel", function(_, delta)
        Probe.scroll = max(0, (Probe.scroll or 0) - delta * 3)
        Probe:Refresh()
    end)
    self.rows = {}
    self.scroll = 0

    self.position = MakeText(f, 9, "RIGHT", 0.55, 0.55, 0.6)
    self.position:SetPoint("TOPRIGHT", self.list, "BOTTOMRIGHT", 0, -1)

    self.detail = MakeTextArea(f)
    self.detail:SetPoint("TOPLEFT", self.list, "BOTTOMLEFT", 0, -12)
    self.detail:SetPoint("BOTTOMRIGHT", -10, 34)

    -- Buttons
    local clear = MakeButton(f, LText("Clear"), 70, function()
        Probe:Clear()
        Say(LText("Cleared."))
    end)
    clear:SetPoint("BOTTOMLEFT", 10, 8)
    local csv = MakeButton(f, "CSV", 50, function() Probe:ShowExport("csv") end)
    csv:SetPoint("LEFT", clear, "RIGHT", 4, 0)
    local json = MakeButton(f, "JSON", 50, function() Probe:ShowExport("json") end)
    json:SetPoint("LEFT", csv, "RIGHT", 4, 0)
    local test = MakeButton(f, LText("Test"), 50, function() Probe:Test() end)
    test:SetPoint("LEFT", json, "RIGHT", 4, 0)
    self.footer = MakeText(f, 9, "RIGHT", 0.55, 0.55, 0.6)
    self.footer:SetPoint("BOTTOMRIGHT", -24, 13)
    self.footer:SetPoint("LEFT", test, "RIGHT", 6, 0)
    self.footer:SetWordWrap(false)

    local grip = _G.CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); Probe:SavePosition(); Probe:Layout() end)

    -- Export overlay, on top of the detail area.
    local export = _G.CreateFrame("Frame", nil, f, "BackdropTemplate")
    export:SetPoint("TOPLEFT", 6, -28)
    export:SetPoint("BOTTOMRIGHT", -6, 30)
    export:SetFrameLevel(f:GetFrameLevel() + 20)
    export:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    export:SetBackdropColor(0.03, 0.03, 0.04, 0.98)
    export:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    export:EnableMouse(true)
    export:Hide()
    export.label = MakeText(export, 10, "LEFT", 0.85, 0.85, 0.9)
    export.label:SetPoint("TOPLEFT", 6, -6)
    export.label:SetPoint("RIGHT", -60, 0)
    export.label:SetWordWrap(true)
    local back = MakeButton(export, LText("Close"), 50, function() export:Hide() end)
    back:SetPoint("TOPRIGHT", -4, -4)
    export.area = MakeTextArea(export)
    export.area:SetPoint("TOPLEFT", 4, -36)
    export.area:SetPoint("BOTTOMRIGHT", -4, 4)
    export.area.edit:SetScript("OnEscapePressed", function() export:Hide() end)
    self.export = export

    f:SetScript("OnSizeChanged", function() Probe:Layout() end)
    f:SetScript("OnShow", function() Probe:Layout() end)
    f:SetScript("OnHide", function() export:Hide() end)
    if _G.KullThranUI and _G.KullThranUI.TextFit and _G.KullThranUI.TextFit.Watch then
        pcall(_G.KullThranUI.TextFit.Watch, _G.KullThranUI.TextFit, "KullThranUI_ErrorProbeFrame")
    end
end

function Probe:Layout()
    local f = self.frame
    if not f then return end
    local inner = f:GetHeight() - 56 - 34 - 12
    local listHeight = max(ROW_H * 3, floor(inner * 0.45 / ROW_H) * ROW_H)
    self.list:SetHeight(listHeight)
    self:EnsureRows()
    self:Refresh()
end

function Probe:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local settings = self.settings
    self.scopeBtn.text:SetText(LText(SCOPE_LABEL[settings.scope] or settings.scope))
    self.kindBtn.text:SetText(LText("Type") .. ": " .. LText(KIND_LABEL[settings.kind] or settings.kind))
    self.pauseBtn.text:SetText(settings.paused and LText("Resume") or LText("Pause"))
    self.pauseBtn:SetBackdropBorderColor(settings.paused and 1 or 0.3, settings.paused and 0.7 or 0.3, settings.paused and 0.2 or 0.36, 1)

    local list = self:Visible()
    self.visibleList = list
    local rows = self.visibleRows or #self.rows
    self.scroll = min(self.scroll or 0, max(0, #list - rows))
    for i = 1, #self.rows do
        local row = self.rows[i]
        local entry = (i <= rows) and list[self.scroll + i] or nil
        row.index, row.entry = i, entry
        if entry then
            local color = KIND_COLOR[entry.kind] or { 1, 1, 1 }
            row.count:SetText("x" .. tostring(entry.count or 1))
            row.kind:SetColorTexture(color[1], color[2], color[3], 1)
            row.text:SetText(format("|cff%s%s|r  %s", Hex(color), entry.module or "?",
                (gsub(FirstLine(entry.message), "|", "||"))))
            -- Entries from earlier sessions are dimmed.
            local alpha = entry.session == self.session and 1 or 0.5
            row.text:SetAlpha(alpha)
            row.count:SetAlpha(alpha)
            self:PaintRowBackground(row)
            row:Show()
        else
            row:Hide()
        end
    end

    if self.selected and not self.byKey[self.selected.key] then self.selected = nil end
    if self.shownDetail ~= self.selected or self.shownDetailCount ~= (self.selected and self.selected.count) then
        self.shownDetail = self.selected
        self.shownDetailCount = self.selected and self.selected.count
        self.detail:SetContent(self:DetailText(self.selected))
    end

    local first = #list > 0 and (self.scroll + 1) or 0
    self.position:SetText(format("%d-%d / %d", first, min(#list, self.scroll + rows), #list))
    local kuiNow, total = 0, 0
    for _, entry in ipairs(self.entries) do
        total = total + 1
        if entry.kui and entry.session == self.session then kuiNow = kuiNow + 1 end
    end
    self.sub:SetText(format(LText("%d KUI now · %d saved"), kuiNow, total))
    self.footer:SetText(format("%s · %s", LText("via") .. " " .. (self.source or "-"),
        ProfilerOK() and format(LText("spikes > %d ms"), settings.spikeMs) or LText("no addon profiler")))
end

function Probe:ShowExport(kind)
    self:BuildUI()
    self.frame:Show()
    local text, count = self:Export(kind)
    self.export.label:SetText(format(LText("%s, %d entries (current filter). Ctrl+C to copy. Also saved in KUIErrorProbeDB.lastExport (WTF SavedVariables) after /reload."),
        kind == "json" and "JSON" or "CSV", count))
    self.export:Show()
    self.export.area:SetContent(text)
    self.export.area.edit:SetFocus()
    self.export.area.edit:HighlightText()
end

function Probe:Toggle(show)
    self:BuildUI()
    if show == nil then show = not self.frame:IsShown() end
    if show then self.frame:Show() else self.frame:Hide() end
end

-- A real error raised from a timer, so it goes through the same path as any other.
function Probe:Test()
    _G.C_Timer.After(0, function()
        error("KullThranUI error probe test (this one is intentional)")
    end)
    if self.Report then self:Report("ErrorProbe", "Silent error test (this one is intentional)") end
end

---------------------------------------------------------------------------
-- Command: /kterr  /ktsonda
---------------------------------------------------------------------------
local function Usage()
    Say(LText("Usage: /kterr [show|hide|clear|csv|json|all|kui|session|pause|notify|spikes 10|50|100|memory|taint|test|status]"))
end

function Probe:HandleCommand(input)
    local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = lower(cmd or "")
    local settings = self.settings
    if cmd == "" or cmd == "toggle" then
        self:Toggle()
    elseif cmd == "show" or cmd == "open" then
        self:Toggle(true)
    elseif cmd == "hide" or cmd == "close" then
        self:Toggle(false)
    elseif cmd == "clear" then
        self:Clear(); Say(LText("Cleared."))
    elseif cmd == "csv" or cmd == "json" then
        self:ShowExport(cmd)
    elseif cmd == "all" or cmd == "kui" or cmd == "session" then
        settings.scope = cmd; self:ForgetIgnored(); self.scroll = 0; self:Toggle(true); self:Refresh()
    elseif cmd == "pause" then
        settings.paused = not settings.paused
        Say(settings.paused and LText("Paused.") or LText("Capturing."))
        self:Refresh()
    elseif cmd == "notify" then
        settings.notify = not settings.notify
        Say(format(LText("Chat notices: %s"), settings.notify and LText("on") or LText("off")))
    elseif cmd == "spikes" then
        local ms = tonumber(rest)
        if ms == 10 or ms == 50 or ms == 100 then
            settings.spikeMs, settings.spikes = ms, true
            for key in pairs(spikeBase) do spikeBase[key] = nil end
        else
            settings.spikes = not settings.spikes
        end
        Say(format(LText("CPU spikes: %s"), settings.spikes and format(LText("over %d ms"), settings.spikeMs) or LText("off")))
        self:Refresh()
    elseif cmd == "memory" or cmd == "mem" then
        self:MeasureMemory()
    elseif cmd == "taint" then
        if _G.GetCVar and _G.SetCVar then
            local on = _G.GetCVar("taintLog") ~= "0" and _G.GetCVar("taintLog") ~= nil
            _G.SetCVar("taintLog", on and "0" or "1")
            Say(format(LText("Taint log: %s (Logs/taint.log, written on /reload or logout)"), on and LText("off") or LText("on")))
        end
    elseif cmd == "test" then
        self:Test(); Say(LText("Test errors sent."))
    elseif cmd == "status" then
        Say(format("source=%s profiler=%s spikes=%s notify=%s paused=%s entries=%d session=%d",
            tostring(self.source or "none"), tostring(ProfilerOK()), settings.spikes and tostring(settings.spikeMs) or "off",
            tostring(settings.notify), tostring(settings.paused), #self.entries, self.session))
    else
        Usage()
    end
end

_G.SLASH_KULLTHRANUIERRORPROBE1 = "/kterr"
_G.SLASH_KULLTHRANUIERRORPROBE2 = "/ktsonda"
_G.SlashCmdList.KULLTHRANUIERRORPROBE = function(input) Probe:HandleCommand(input) end
