local _, ns = ...
local KT = ns.KT or _G.KT
local Mod = ns.Enhancements or KT:GetModule("Enhancements", true)
if not Mod then return end

-- The Dungeon Tracker for Retail five-player dungeons without a keystone:
-- Normal, Heroic, Mythic 0, Timewalking and Follower dungeons. A keystone run
-- belongs to the Mythic+ tracker (Enhancements_MythicPlusCombatTimer.lua),
-- whose clock is the keystone's own. The two never show at once and share one
-- spot on screen and one look (db.mplusTracker).
--
-- Retail differs from Forever: the boss list and portraits come from the
-- Adventure Guide, and inside a dungeon the names, GUIDs and health of mobs
-- are secret to addons, so nothing here reads them to decide anything.
local run, testing, frame, activeConfig, simulation
-- inside: the player is in the run's dungeon. ghostOutside: released and
-- running back, when the tracker stays up. pendingTargets: the click areas
-- wait for the end of combat.
local inside, ghostOutside, pendingTargets = false, false, false
local dead = {}
local GROUP_UNITS = { player = true, party1 = true, party2 = true, party3 = true, party4 = true }
-- The client gives no ID for one dungeon run. A run lasts until the dungeon
-- is reset or left: walking out alive (a hearthstone, a portal, leaving the
-- group) ends it, and the next time in is a new run. Only the corpse run of a
-- death inside continues it, unless it took longer than this.
local STALE_RUN_SECONDS = 60 * 60
-- Out alive for less than this is a loading screen, not a departure.
local LEFT_GRACE_SECONDS = 5
-- Mythic Keystone difficulty.
local KEYSTONE_DIFFICULTY = 8
-- Portraits of the test and simulated bosses (Modules/BossPortrait.lua).
local SAMPLE_DISPLAYS = KT.BossPortrait and KT.BossPortrait.SAMPLE_DISPLAYS or {}

-- Instance payloads can be secret. Never compare, index or format them; treat
-- them as missing instead.
local function IsSecret(value)
    if value == nil or not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, value)
    return ok and secret == true
end
local function Plain(value)
    if IsSecret(value) then return nil end
    return value
end

-- Every visible string goes through the locale tables (Locales/Modules/DungeonTimer.lua).
local function L(text)
    local locale = KT.GetLocale and KT:GetLocale()
    local value = locale and locale[text]
    return type(value) == "string" and value ~= "" and value or text
end

local function Config()
    local db = Mod:GetDB()
    db.mplusTracker = db.mplusTracker or {}
    return db.mplusTracker
end
-- These dungeons have no timer to beat. The tracker shows how long the run has
-- taken (clockStart/clockEnd, see Clock below), not a limit. The time spent
-- inside (started/elapsed) only says whether the run is active, paused or
-- finished.
local function Now() return GetServerTime and GetServerTime() or time() end
local function Elapsed()
    return run and ((run.elapsed or 0) + (run.started and math.max(0, Now() - run.started) or 0)) or 0
end
local function Save()
    if not testing then Config().dungeonRun = run end
end
local function KeystoneActive()
    local challenge = C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive
    if type(challenge) ~= "function" then return false end
    local ok, active = pcall(challenge)
    return ok and Plain(active) == true
end
local function JournalInstance(mapID)
    -- EJ_GetInstanceForMap expects a UI map, not the instance ID returned by
    -- GetInstanceInfo, so try the player's UI map first.
    local candidates = {}
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, uiMap = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and Plain(uiMap) then candidates[#candidates + 1] = uiMap end
    end
    candidates[#candidates + 1] = mapID
    if EJ_GetInstanceForMap then
        for _, id in ipairs(candidates) do
            local ok, journal = pcall(EJ_GetInstanceForMap, id)
            journal = ok and Plain(journal)
            if journal and journal ~= 0 then return journal end
        end
    end
    if EJ_GetCurrentInstance then
        local ok, journal = pcall(EJ_GetCurrentInstance)
        journal = ok and Plain(journal)
        if journal and journal ~= 0 then return journal end
    end
end
local function UpdateTotal()
    local total = 0
    for _, boss in ipairs(run.bosses or {}) do
        if boss.known then total = total + 1 end
    end
    run.total = total
end
-- With a total, only the bosses it counts: an encounter that is not in the
-- Adventure Guide does not read as 6 / 5.
local function BossCount()
    local killed = 0
    local counted = run and (run.total or 0) > 0
    for _, boss in ipairs(run and run.bosses or {}) do
        if boss.killed and (not counted or boss.known) then killed = killed + 1 end
    end
    return killed
end
-- A boss keeps the time of its first kill: the kill and boss events of one
-- fight arrive one after the other.
local function Killed(boss)
    boss.killed = true
    boss.at = boss.at or Now()
end
-- The bosses in the Adventure Guide's order, with the encounter IDs that
-- ENCOUNTER_END reports and the creature display of each portrait.
local function ReadBossList(mapID)
    local bosses = {}
    if not EJ_GetEncounterInfoByIndex then return bosses end
    local journal = JournalInstance(mapID)
    if not journal then return bosses end
    -- Passing a journal instance only works after EJ_SelectInstance has run
    -- once this session. Leave an open Adventure Guide on its own page.
    local guide = _G.EncounterJournal
    if EJ_SelectInstance and not (guide and guide.IsShown and guide:IsShown()) then
        pcall(EJ_SelectInstance, journal)
    end
    for i = 1, 20 do
        local found, name, _, journalID, _, _, _, encounterID = pcall(EJ_GetEncounterInfoByIndex, i, journal)
        name = found and Plain(name)
        if type(name) ~= "string" or name == "" then break end
        local display
        journalID = Plain(journalID)
        if EJ_GetCreatureInfo and journalID then
            local ok, _, _, _, displayInfo = pcall(EJ_GetCreatureInfo, 1, journalID)
            displayInfo = ok and Plain(displayInfo)
            if type(displayInfo) == "number" and displayInfo > 0 then display = displayInfo end
        end
        bosses[#bosses + 1] = { name = name, id = Plain(encounterID), known = true, display = display }
    end
    return bosses
end
local function UnitValue(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return Plain(value) end
end
local function Shows(key) return Config()[key] ~= false end
local function InCombat() return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false end
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
-- The run clock starts when the group attacks the first mob inside (see
-- FindPull), so buffing at the door is not counted, and stops when the last
-- boss dies. It keeps running during a corpse run: that time is part of the run.
local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local hours, minutes = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
    if hours > 0 then return string.format("%d:%02d:%02d", hours, minutes, seconds % 60) end
    return string.format("%d:%02d", minutes, seconds % 60)
end
local function RunTime()
    if not (run and run.clockStart) then return 0 end
    return math.max(0, (run.clockEnd or Now()) - run.clockStart)
end
local function StartClock(at)
    if run and not run.clockStart and not run.completed then run.clockStart = at or Now() end
end
local function Thousands(value)
    value = math.floor(value or 0)
    if type(BreakUpLargeNumbers) == "function" then
        local ok, text = pcall(BreakUpLargeNumbers, value)
        if ok and type(text) == "string" then return text end
    end
    local text = tostring(value):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (text:gsub("^,", ""))
end
local GOLD_COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_COIN = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_COIN = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
-- Gold and silver from one gold up; below that, silver and copper.
local function Coins(copper)
    copper = math.max(0, math.floor(copper or 0))
    local gold, silver = math.floor(copper / 10000), math.floor(copper % 10000 / 100)
    if gold > 0 then return Thousands(gold) .. GOLD_COIN .. " " .. silver .. SILVER_COIN end
    if silver > 0 then return silver .. SILVER_COIN .. " " .. copper % 100 .. COPPER_COIN end
    return copper .. COPPER_COIN
end
-- XP and money are read as changes of the player's totals while inside the
-- run. The XP of quests handed in there is taken off (the row says mobs); the
-- gold is all the money earned, quests included. Money that changes hands at a
-- vendor or in a trade is left out.
local xpLast, moneyLast, merchantOpen
local function MobsXP() return run and math.max(0, (run.xp or 0) - (run.questXP or 0)) or 0 end
local function Money() return run and math.max(0, run.money or 0) or 0 end
local function AtLevelCap()
    local level = UnitValue(UnitLevel, "player")
    local cap = type(GetMaxPlayerLevel) == "function" and GetMaxPlayerLevel() or MAX_PLAYER_LEVEL
    return type(level) == "number" and type(cap) == "number" and level >= cap
end
local function ReadXP()
    local level, xp, max = UnitValue(UnitLevel, "player"), UnitValue(UnitXP, "player"), UnitValue(UnitXPMax, "player")
    if type(level) ~= "number" or type(xp) ~= "number" or type(max) ~= "number" then return nil end
    return { level = level, xp = xp, max = max }
end
local function ReadMoney()
    if type(GetMoney) ~= "function" then return nil end
    local ok, money = pcall(GetMoney)
    money = ok and Plain(money)
    return type(money) == "number" and money or nil
end
local function TrackXP()
    local current, last = ReadXP(), xpLast
    xpLast = current
    if not (current and last and run and inside) then return false end
    local gained = current.xp - last.xp
    -- A level gained: the rest of the old level plus the new XP.
    if current.level > last.level or gained < 0 then gained = (last.max - last.xp) + current.xp end
    if gained <= 0 then return false end
    run.xp = (run.xp or 0) + gained
    return true
end
local function TrackMoney()
    local current, last = ReadMoney(), moneyLast
    moneyLast = current
    if not (current and last and run and inside) or merchantOpen or current <= last then return false end
    run.money = (run.money or 0) + (current - last)
    return true
end
-- WoW writes addon data to disk only on a reload or a logout, so a crash takes
-- the tracker back to the last of those: to no run at all when the dungeon was
-- entered after it. The tracker therefore offers one reload at the door. The
-- saved run keeps when it was saved and the XP and money of that moment, and
-- after a crash the rest follows from them (see RestoreAfterLoad).
local pendingRestore
local function MarkSaved()
    local saved = Config().dungeonRun
    if not saved then return end
    if inside then
        saved.savedAt = saved.savedAt or Now()
        saved.savedXP, saved.savedMoney = xpLast, moneyLast
    else
        saved.savedXP, saved.savedMoney = nil, nil
    end
end
local function NeedsSave()
    return inside and not testing and Shows("showSave") and not run.completed and not run.clockStart and not run.savedAt
end
-- The first time the player stands in the saved run after loading. After a
-- login (a crash, a disconnect) a run saved before its first fight counts from
-- the save, the closest moment known; a plain reload keeps waiting for a fight.
local function RestoreAfterLoad()
    local how = pendingRestore
    if not how then return end
    pendingRestore = nil
    if how == "login" and run.savedAt and not run.clockStart and not run.completed then run.clockStart = run.savedAt end
    local xp, money, last = ReadXP(), ReadMoney(), run.savedXP
    if xp and last and xp.max > 0 then
        local gained = xp.xp - last.xp
        if xp.level > last.level then gained = (last.max - last.xp) + xp.xp end
        if gained > 0 then run.xp = (run.xp or 0) + gained end
        xpLast = xp
    end
    if money and run.savedMoney then
        if money > run.savedMoney then run.money = (run.money or 0) + (money - run.savedMoney) end
        moneyLast = money
    end
    run.savedXP, run.savedMoney = nil, nil
end
local function NpcID(guid)
    if type(guid) ~= "string" then return nil end
    return tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)") or guid:match("^Vehicle%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
-- A listed boss seen alive or dead, while its identity is readable: remember
-- its creature ID, so its death ticks it off even when no encounter event
-- reports it.
local function SeeBossNpc(unit)
    if not (run and run.bosses and unit) then return false end
    local npc = NpcID(UnitValue(UnitGUID, unit))
    local name = npc and UnitValue(UnitName, unit)
    if type(name) ~= "string" or name == "" then return false end
    for _, boss in ipairs(run.bosses) do
        if boss.name == name and not boss.npc then boss.npc = npc; return true end
    end
    return false
end
-- The pull. The clock starts when the group attacks the first mob: a hostile
-- mob in combat with someone of the group on its threat list. Being in combat
-- is not enough on its own (a buff on a fighting party member, a scripted fight
-- of the dungeon's own NPCs at the entrance), and a pull by anyone in the
-- group counts even while the player stands back. Only unit states are read: a
-- mob's name, GUID and health are secret inside.
local GROUP_FIGHTERS = { "player", "pet", "party1", "party2", "party3", "party4",
    "partypet1", "partypet2", "partypet3", "partypet4" }
local GROUP_FIGHTER = {}
for _, unit in ipairs(GROUP_FIGHTERS) do GROUP_FIGHTER[unit] = true end
local ENEMY_UNITS = { "target", "focus", "mouseover", "boss1", "boss2", "boss3", "boss4", "boss5",
    "pettarget", "party1target", "party2target", "party3target", "party4target" }
-- In combat with no mob to look at (enemy nameplates off, nothing targeted),
-- a fight that lasts this long counts from its first second.
local COMBAT_FALLBACK_SECONDS = 3
local function WaitingForPull()
    return run ~= nil and inside and not testing and not run.completed and not run.clockStart
end
local function Fighting(unit)
    return UnitValue(UnitExists, unit) == true and UnitValue(UnitAffectingCombat, unit) == true
end
local function GroupFighting()
    for _, unit in ipairs(GROUP_FIGHTERS) do
        if Fighting(unit) then return true end
    end
    return false
end
local function EngagedWithGroup(unit)
    if type(unit) ~= "string" or GROUP_FIGHTER[unit] or not Fighting(unit) then return false end
    if UnitValue(UnitPlayerControlled, unit) or UnitValue(UnitIsDead, unit) then return false end
    if UnitValue(UnitCanAttack, "player", unit) ~= true then return false end
    local known = false
    if type(UnitThreatSituation) == "function" then
        for _, member in ipairs(GROUP_FIGHTERS) do
            if UnitValue(UnitExists, member) == true then
                local ok, status = pcall(UnitThreatSituation, member, unit)
                if ok and not IsSecret(status) then
                    known = true
                    if status ~= nil then return true end
                end
            end
        end
    end
    -- The threat list is hidden for every member: a group member in combat
    -- with this mob around has to do.
    return not known and GroupFighting()
end
local function FindPull()
    for _, unit in ipairs(ENEMY_UNITS) do
        if EngagedWithGroup(unit) then return true end
    end
    for i = 1, 40 do
        if EngagedWithGroup("nameplate" .. i) then return true end
    end
    return false
end
local combatSeenAt
-- The group is in combat but no mob was found yet: look again in a moment,
-- and after COMBAT_FALLBACK_SECONDS take the fight's first second.
local function WatchGroupCombat(onStart)
    if combatSeenAt or not WaitingForPull() or not (C_Timer and C_Timer.After) then return end
    combatSeenAt = Now()
    C_Timer.After(1, function()
        if combatSeenAt and WaitingForPull() and FindPull() then StartClock(combatSeenAt); onStart() end
    end)
    C_Timer.After(COMBAT_FALLBACK_SECONDS, function()
        local since = combatSeenAt
        combatSeenAt = nil
        if since and WaitingForPull() and (FindPull() or GroupFighting()) then StartClock(since); onStart() end
    end)
end
local SAVE_TIP = "Save this run: reloads the UI, so a crash or a closed game no longer restarts the timer"
local function Build()
    if frame then return frame end
    frame = CreateFrame("Frame", "KullThranUIDungeonTracker", UIParent, "BackdropTemplate")
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(271, 150)
    KT:AddBackdrop(frame, 0, 0, 0, 0)
    local function Text(size)
        local text = frame:CreateFontString(nil, "OVERLAY")
        text:SetFont(KT.FONT_PATH or "Fonts\\FRIZQT__.TTF", size, "OUTLINE")
        text:SetJustifyH("RIGHT")
        return text
    end
    frame.title, frame.timer, frame.details = Text(16), Text(26), Text(13)
    frame.stats, frame.money, frame.kills = Text(13), Text(13), Text(13)
    frame.progressText, frame.saveText = Text(13), Text(13)
    frame.progress = CreateFrame("StatusBar", nil, frame)
    frame.progress:SetStatusBarTexture("Interface\\AddOns\\KullThranUI\\Libraries\\texture\\Melli.tga")
    frame.progress:SetMinMaxValues(0, 1)
    frame.objectives = {}
    for i = 1, 16 do frame.objectives[i] = Text(12) end
    -- A small round portrait to the right of each boss name.
    frame.portraits = {}
    if KT.BossPortrait then
        for i = 1, #frame.objectives do frame.portraits[i] = KT.BossPortrait.Create(frame) end
    end
    frame.targets = {}
    -- The title row takes the mouse: right-click opens the options, and the
    -- hide and restart buttons show while the mouse is on it.
    local header = CreateFrame("Button", nil, frame)
    header:RegisterForClicks("RightButtonUp")
    local function UpdateControls()
        local over = header:IsMouseOver() or frame.close:IsMouseOver() or frame.restart:IsMouseOver()
            or frame.save:IsMouseOver()
        frame.close:SetShown(over and true or false)
        frame.restart:SetShown(over and not testing and true or false)
        frame.save:SetShown(over and not testing and true or false)
    end
    local function LeaveSoon()
        if GameTooltip then GameTooltip:Hide() end
        if C_Timer and C_Timer.After then C_Timer.After(0.2, UpdateControls) else UpdateControls() end
    end
    local function Tip(owner, text)
        if not GameTooltip then return end
        GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
    header:SetScript("OnEnter", function(self) UpdateControls(); Tip(self, L("Right-click: tracker options")) end)
    header:SetScript("OnLeave", LeaveSoon)
    header:SetScript("OnClick", function(_, button) if button == "RightButton" then Mod:OpenDungeonTrackerOptions() end end)
    frame.header = header
    local function Control(texture, tooltip, onClick)
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(14, 14)
        button:SetFrameLevel(header:GetFrameLevel() + 2)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetAllPoints()
        button.icon:SetTexture(texture)
        button:SetScript("OnEnter", function(self)
            self.icon:SetVertexColor(KT.C_R or 1, KT.C_G or 0.5, KT.C_B or 0)
            UpdateControls(); Tip(self, L(tooltip))
        end)
        button:SetScript("OnLeave", function(self) self.icon:SetVertexColor(1, 1, 1); LeaveSoon() end)
        button:SetScript("OnClick", onClick)
        button:Hide()
        return button
    end
    frame.close = Control("Interface\\Buttons\\UI-StopButton", "Hide the tracker for this run",
        function() Mod:SetDungeonTrackerHidden(true) end)
    frame.restart = Control("Interface\\Buttons\\UI-RefreshButton", "Restart this dungeon run",
        function() Mod:ConfirmRestartDungeonRun() end)
    frame.save = Control("Interface\\Buttons\\UI-GuildButton-PublicNote-Up", SAVE_TIP,
        function() Mod:SaveDungeonRun() end)
    -- The row offered before the first fight of a run not saved yet.
    local saveRow = CreateFrame("Button", nil, frame)
    saveRow:SetScript("OnEnter", function(self) Tip(self, L(SAVE_TIP)) end)
    saveRow:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    saveRow:SetScript("OnClick", function() Mod:SaveDungeonRun() end)
    saveRow:Hide()
    frame.saveRow = saveRow
    frame:Hide()
    Mod.dungeonTrackerFrame = frame
    return frame
end
-- Secure click areas over the bosses still alive. They live on UIParent,
-- never on the tracker, and move only out of combat: after a fight they catch
-- up with the tracker.
local targetButtons = {}
local function TargetTooltip(self)
    local entry = self.entry
    if not (entry and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(entry.name, 1, 1, 1)
    GameTooltip:AddLine(L("Click: target"), 0.75, 0.75, 0.75)
    GameTooltip:Show()
end
local function TargetButton(index)
    local button = targetButtons[index]
    if button then return button end
    button = CreateFrame("Button", "KullThranUIDungeonTrackerTarget" .. index, UIParent, "SecureActionButtonTemplate")
    button:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    button:SetAttribute("type", "macro")
    button:SetScript("OnEnter", TargetTooltip)
    button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    button:Hide()
    targetButtons[index] = button
    return button
end
local function LayoutTargets(force)
    if InCombat() then pendingTargets = true; return end
    local list = frame and frame:IsShown() and frame.targets or {}
    local ui = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local signature = #list .. ":" .. (frame and frame:IsShown() and table.concat({ frame:GetRight() or 0, frame:GetTop() or 0,
        frame:GetEffectiveScale() or 1 }, ":") or "-")
    for _, entry in ipairs(list) do signature = signature .. ":" .. entry.name end
    if not force and not pendingTargets and frame and frame.targetSignature == signature then return end
    pendingTargets = false
    if frame then frame.targetSignature = signature end
    for index, entry in ipairs(list) do
        local button, text = TargetButton(index), entry.text
        local right, top = text:GetRight(), text:GetTop()
        if right and top then
            local scale = (text:GetEffectiveScale() or 1) / ui
            button:ClearAllPoints()
            button:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right * scale, top * scale)
            button:SetSize(math.max(24, (text:GetStringWidth() or 0) * scale), math.max(10, (text:GetStringHeight() or 12) * scale))
            button:SetFrameStrata(frame:GetFrameStrata())
            button:SetFrameLevel(frame:GetFrameLevel() + 5)
            local macro = "/targetexact " .. entry.name
            if button.macro ~= macro then button:SetAttribute("macrotext", macro); button.macro = macro end
            button.entry = entry
            button:Show()
        else
            button:Hide()
        end
    end
    for index = #list + 1, #targetButtons do targetButtons[index]:Hide() end
end
local function Font(text, config, key, size)
    local path = config[key] or config.globalFont or KT.FONT_PATH
    if path == KT.DEFAULT_FONT_PATH then path = KT.FONT_PATH end
    if KT.ResolveTextFontPath then path = KT:ResolveTextFontPath(path) end
    if not path or (not path:find("\\", 1, true) and not path:find("/", 1, true)) then path = KT.FONT_PATH end
    if not text:SetFont(path or "Fonts\\FRIZQT__.TTF", size, "OUTLINE") then
        text:SetFont("Fonts\\FRIZQT__.TTF", size, "OUTLINE")
    end
end
local function Color(text, value, fallback)
    local c = value or fallback
    text:SetTextColor(c.r, c.g, c.b, c.a or 1)
end
-- The Mythic+ tracker's spot: Unlock Mode moves both trackers.
function Mod:ApplyDungeonTrackerPosition()
    local f = Build()
    local p = Config().position or { point = "RIGHT", x = -16, y = 224 }
    f:ClearAllPoints()
    f:SetPoint(p.point or "RIGHT", UIParent, p.relativePoint or p.point or "RIGHT", p.x or -16, p.y or 224)
end
local function InGroup()
    if type(IsInGroup) == "function" then return IsInGroup() and true or false end
    return type(GetNumGroupMembers) == "function" and (GetNumGroupMembers() or 0) > 0
end
-- Shown inside the dungeon, and outside only during the corpse run of a death
-- in it: the player left the run as a ghost (released inside) less than
-- STALE_RUN_SECONDS ago. Dying anywhere else must not bring back an old run.
local function CorpseRunOutside()
    return ghostOutside and not run.completed and run.leftAsGhost == true
        and run.leftAt and Now() - run.leftAt <= STALE_RUN_SECONDS
end
local function Enabled()
    return Config().dungeonEnabled ~= false and Mod:GetDB().enable ~= false
end
local function Visible()
    if testing then return run ~= nil end
    local c = Config()
    if not run or not Enabled() or run.hidden or KeystoneActive() then return false end
    if not inside and not CorpseRunOutside() then return false end
    if c.showSolo == false and not InGroup() then return false end
    return true
end
local Render
local function Tick(self, elapsed)
    self.tick = (self.tick or 0) + elapsed
    if self.tick < 0.25 then return end
    self.tick = 0
    if run and run.clockStart and not run.clockEnd and self.timer:IsShown() then self.timer:SetText(Clock(RunTime())) end
    if not InCombat() then LayoutTargets() end
end
Render = function()
    local f, c = Build(), Config()
    if not Visible() then
        f:Hide(); f.targets = {}; LayoutTargets()
        return
    end
    f:SetScale(c.scale or 1)
    f:SetWidth(c.barWidth or 271)
    local bg = c.backgroundColor or { r = 0, g = 0, b = 0, a = .7 }
    f:SetBackdropColor(bg.r, bg.g, bg.b, c.showBackground and bg.a or 0)
    local accent = { r = KT.C_R or 1, g = KT.C_G or .5, b = KT.C_B or 0 }
    local white = { r = 1, g = 1, b = 1 }
    local y, width = 8, (c.barWidth or 271) - 16
    local function Row(text, value, fontKey, size, color)
        Font(text, c, fontKey, size)
        Color(text, color, white)
        text:SetText(value)
        text:ClearAllPoints()
        text:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -y)
        text:SetWidth(width)
        text:Show()
        y = y + size + 5
    end
    local titleSize = c.keyFontSize or 16
    f.header:ClearAllPoints()
    f.header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y + 4)
    f.header:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -y + 4)
    f.header:SetHeight(titleSize + 8)
    f.close:ClearAllPoints()
    f.close:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -y)
    f.restart:ClearAllPoints()
    f.restart:SetPoint("LEFT", f.close, "RIGHT", 4, 0)
    f.save:ClearAllPoints()
    f.save:SetPoint("LEFT", f.restart, "RIGHT", 4, 0)
    Row(f.title, run.name or L("Dungeon"), "keyFont", titleSize, c.keyColor or accent)
    if Shows("showTime") then
        Row(f.timer, Clock(RunTime()), "timerFont", c.timerFontSize or 26, run.completed
            and (c.timerSuccessColor or { r = 0.118, g = 1, b = 0.714 }) or (c.timerRunningColor or white))
    else
        f.timer:Hide()
    end
    if NeedsSave() then
        local size, top = c.keyDetailsFontSize or 13, y
        Row(f.saveText, L("Click to save this run"), "keyDetailsFont", size, accent)
        f.saveRow:ClearAllPoints()
        f.saveRow:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -top)
        f.saveRow:SetSize(width, size + 3)
        f.saveRow:Show()
    else
        f.saveText:Hide()
        f.saveRow:Hide()
    end
    Row(f.details, (run.completed and L("Dungeon Completed") or (run.difficultyName or L("Normal"))) .. "  |  "
        .. string.format(L("%d Deaths"), run.deaths or 0),
        "keyDetailsFont", c.keyDetailsFontSize or 13, c.keyDetailsColor)
    if Shows("showXP") and not AtLevelCap() then
        Row(f.stats, string.format(L("Mobs XP: %s"), Thousands(MobsXP())),
            "keyDetailsFont", c.keyDetailsFontSize or 13, c.keyDetailsColor)
    else
        f.stats:Hide()
    end
    if Shows("showGold") then
        Row(f.money, string.format(L("Gold: %s"), Coins(Money())),
            "keyDetailsFont", c.keyDetailsFontSize or 13, c.keyDetailsColor)
    else
        f.money:Hide()
    end
    if Shows("showKills") then
        Row(f.kills, string.format(L("Enemies killed: %d"), run.kills or 0),
            "keyDetailsFont", c.keyDetailsFontSize or 13, c.keyDetailsColor)
    else
        f.kills:Hide()
    end
    local killed, total = BossCount(), run.total or 0
    Row(f.progressText, total > 0 and string.format(L("Bosses: %d / %d"), killed, total)
        or string.format(L("Bosses defeated: %d"), killed), "forcesFont", c.forcesFontSize or 13, c.forcesColor)
    f.progress:ClearAllPoints()
    f.progress:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -y)
    f.progress:SetSize(width, c.barHeight or 10)
    local pc = c.forcesBarColor or accent
    f.progress:SetStatusBarColor(pc.r, pc.g, pc.b, pc.a or 1)
    f.progress:SetValue(total > 0 and math.min(1, killed / total) or 0)
    f.progress:SetShown(total > 0)
    if total > 0 then y = y + (c.barHeight or 10) + 8 end
    local lines = Shows("showBosses") and run.bosses or {}
    local targets = {}
    local size = c.objectivesFontSize or 12
    for i, text in ipairs(f.objectives) do
        local line = lines[i]
        local portrait = f.portraits[i]
        if portrait then portrait:Hide() end
        if line then
            -- A killed boss shows its time into the run, as on the Mythic+ tracker.
            local split = line.killed and line.at and run.clockStart and math.max(0, line.at - run.clockStart)
            Row(text, (line.killed and CHECK .. " " or "") .. (line.label and L(line.label) or line.name)
                .. (split and " (" .. Clock(split) .. ")" or ""),
                "objectivesFont", size, line.killed and c.completedObjectivesColor or c.objectivesColor)
            if portrait then
                -- The portrait takes the right edge; the name moves left of it.
                local top, psize = y - size - 5, size + 3
                KT.BossPortrait.Set(portrait, line.display, line.killed, psize)
                portrait:ClearAllPoints()
                portrait:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -top + 2)
                text:ClearAllPoints()
                text:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12 - psize, -top)
                text:SetWidth(width - psize - 4)
            end
            if not line.killed and line.name and not line.label then targets[#targets + 1] = { text = text, name = line.name } end
        else
            text:Hide()
        end
    end
    f:SetHeight(math.max(100, y + 4))
    Mod:ApplyDungeonTrackerPosition()
    f:SetScript("OnUpdate", Tick)
    f:Show()
    f.targets = testing and {} or targets
    LayoutTargets(true)
end
-- The last boss, the dungeon's reward or Finish Dungeon Run: the clock stops.
local function Finish()
    if not run or run.completed then return end
    run.elapsed = Elapsed(); run.started = nil; run.completed = true
    if run.clockStart and not run.clockEnd then run.clockEnd = Now() end
    Save()
end
local function Pause()
    if run and run.started then run.elapsed = Elapsed(); run.started = nil; Save() end
end
local function NewRun(name, mapID, difficulty, difficultyName, owner)
    run = { mapID = mapID, difficulty = difficulty, difficultyName = difficultyName,
        name = name, owner = owner, started = Now(), enteredAt = Now(), elapsed = 0, deaths = 0,
        bosses = ReadBossList(mapID), completed = false, xp = 0, money = 0, kills = 0 }
    UpdateTotal()
    dead = {}
    for unit in pairs(GROUP_UNITS) do
        local guid = Plain(UnitGUID(unit))
        if guid and Plain(UnitIsDeadOrGhost(unit)) then dead[guid] = true end
    end
    run.dead = dead
    return run
end
local function Positive(value) return type(value) == "number" and value > 0 end
-- Why the last run was replaced by a new one, kept in the saved variables so
-- an unexpected restart (after a wipe, say) can be traced afterwards.
local function NoteNewRun(reason, old, mapID, difficulty)
    if testing or not old then return end
    Config().lastNewRun = {
        reason = reason, at = Now(), name = old.name, inside = inside == true,
        oldMap = old.mapID, newMap = mapID, oldDifficulty = old.difficulty, newDifficulty = difficulty,
        leftAt = old.leftAt, enteredAt = old.enteredAt, completed = old.completed == true,
    }
end
local function Sync()
    if testing then Render(); return end
    local config = Config()
    if activeConfig ~= config then run = config.dungeonRun; activeConfig = config; dead = run and run.dead or {} end
    if not Enabled() then inside = false; Pause(); Render(); return end
    local name, kind, difficulty, difficultyName, _, _, _, mapID = GetInstanceInfo()
    name, kind, difficulty, difficultyName, mapID = Plain(name), Plain(kind), Plain(difficulty), Plain(difficultyName), Plain(mapID)
    local owner = Plain(UnitGUID("player"))
    -- A keystone resets the dungeon and its clock is the keystone's: the run
    -- before it is over, and the Mythic+ tracker takes the spot.
    if kind == "party" and (difficulty == KEYSTONE_DIFFICULTY or KeystoneActive()) then
        if run then NoteNewRun("keystone", run, mapID, difficulty); run = nil; config.dungeonRun = nil end
        inside = false; Render(); return
    end
    if kind ~= "party" then
        -- Remember when and how the dungeon was left: walking back in after
        -- leaving alive, after finishing it, or after a corpse run longer
        -- than STALE_RUN_SECONDS is a new run.
        inside = false
        ghostOutside = UnitValue(UnitIsGhost, "player") == true
        if run and not run.leftAt then
            run.leftAt = Now()
            -- Releasing inside puts the ghost at a graveyard outside.
            run.leftAsGhost = (ghostOutside or UnitValue(UnitIsDeadOrGhost, "player") == true) or nil
        end
        Pause(); Render(); return
    end
    -- Right after a loading screen (a ghost walking back in after a wipe) the
    -- instance info can come without a map ID: wait for the delayed Sync
    -- instead of taking it for another dungeon.
    if not mapID or mapID == 0 then Render(); return end
    inside, ghostOutside = true, false
    if not run then run = Config().dungeonRun end
    local away = run and run.leftAt and Now() - run.leftAt
    local leftAlive = away and not run.leftAsGhost and away >= LEFT_GRACE_SECONDS
    local stale = away and (run.completed or away > STALE_RUN_SECONDS)
    local returning = run and run.leftAt
    -- A difficulty (or a character) missing on either side is not a different one.
    local otherDifficulty = run and Positive(run.difficulty) and Positive(difficulty) and run.difficulty ~= difficulty
    local reason = not run and "none" or leftAlive and "left" or stale and "stale" or run.mapID ~= mapID and "map"
        or otherDifficulty and "difficulty" or run.owner and owner and run.owner ~= owner and "owner" or nil
    if reason then
        NoteNewRun(reason, run, mapID, difficulty)
        NewRun(name, mapID, difficulty, difficultyName, owner)
    else
        run.leftAt, run.leftAsGhost = nil, nil
        if not Positive(run.difficulty) and Positive(difficulty) then
            run.difficulty, run.difficultyName = difficulty, difficultyName or run.difficultyName
        end
        if returning then run.enteredAt = Now() end
        if not run.started and not run.completed then run.started = Now() end
        local listed = false
        for _, boss in ipairs(run.bosses or {}) do
            if boss.known then listed = true; break end
        end
        if not listed and not run.completed then
            -- The journal may not be ready on the first loading screen.
            local bosses = ReadBossList(mapID)
            if #bosses > 0 then
                for _, seen in ipairs(run.bosses or {}) do
                    for _, boss in ipairs(bosses) do
                        if (seen.id and seen.id == boss.id) or seen.name == boss.name then
                            boss.killed, boss.at = seen.killed, seen.at
                        end
                    end
                end
                run.bosses = bosses
                UpdateTotal()
            end
        end
    end
    xpLast = xpLast or ReadXP()
    moneyLast = moneyLast or ReadMoney()
    RestoreAfterLoad()
    Save(); Render()
end
local function CheckComplete()
    if (run.total or 0) > 0 and BossCount() == run.total then Finish() end
end
local function FindBoss(id, name)
    for _, boss in ipairs(run.bosses) do
        if (id and boss.id == id) or (name and boss.name == name) then return boss end
    end
end
local function RecordKill(id, name)
    id, name = Plain(id), Plain(name)
    local found = FindBoss(id, name)
    -- A boss that dies again after the player left and came back means the
    -- dungeon was reset (by a leader whose reset message nobody else gets):
    -- that kill opens a new run.
    if found and found.killed and found.at and run.enteredAt and found.at < run.enteredAt and run.mapID then
        local old = run
        NoteNewRun("boss killed again", old, old.mapID, old.difficulty)
        NewRun(old.name, old.mapID, old.difficulty, old.difficultyName, old.owner)
        found = FindBoss(id, name)
    end
    if not found then
        found = { id = id, name = name, label = not name and "Boss" or nil }
        run.bosses[#run.bosses + 1] = found
    end
    -- The kill event names the boss in the client's language.
    if name and found.id and found.id == id then found.name = name end
    StartClock(combatSeenAt)
    Killed(found)
    CheckComplete()
end
-- The kill events only reach players inside the instance. A boss killed while
-- the player was out (released after dying, a disconnect) is read back from
-- the instance's encounter state when the player returns.
local function ReconcileKills()
    if not (run and run.started and not run.completed and run.mapID) then return false end
    local isComplete = C_RaidLocks and C_RaidLocks.IsEncounterComplete
    if type(isComplete) ~= "function" then return false end
    local changed = false
    for _, boss in ipairs(run.bosses or {}) do
        if boss.id and not boss.killed then
            local ok, done = pcall(isComplete, run.mapID, boss.id, run.difficulty)
            if ok and Plain(done) == true then Killed(boss); changed = true end
        end
    end
    -- Bosses already dead before the first fight: the group was under way, and
    -- the clock does not tell how long the dungeon took.
    if changed and not run.clockStart then run.joinedLate = true end
    if changed then CheckComplete() end
    return changed
end
-- The kill register: every enemy killed inside counts once, in the run, so it
-- lasts through deaths, reloads and corpse runs until the dungeon is reset or
-- left. Inside a dungeon UNIT_DIED hides the GUID of every unit outside the
-- group: a hidden GUID is a mob. A death while nobody in the group is
-- fighting, before the first pull, is not the group's kill.
local GROUP_GUID_UNITS = { "player", "pet", "party1", "party2", "party3", "party4",
    "partypet1", "partypet2", "partypet3", "partypet4" }
local function RecordDeathOf(guid)
    if not (run and inside and not testing) then return false end
    local npc
    if not IsSecret(guid) then
        npc = NpcID(guid)
        -- Players and pets carry other GUID kinds; follower dungeon
        -- companions are creatures in the party.
        if not npc then return false end
        for _, unit in ipairs(GROUP_GUID_UNITS) do
            if Plain(UnitGUID(unit)) == guid then return false end
        end
    end
    if not run.clockStart then
        if not GroupFighting() then return false end
        StartClock(combatSeenAt)
    end
    run.kills = (run.kills or 0) + 1
    if npc then
        for _, boss in ipairs(run.bosses or {}) do
            if boss.npc == npc and not boss.killed and not run.completed then Killed(boss); CheckComplete() end
        end
    end
    return true
end
local function RecordHealth(unit)
    local guid = Plain(UnitGUID(unit))
    local killed = Plain(UnitIsDeadOrGhost(unit))
    if not guid or killed == nil then return end
    if killed and not dead[guid] then run.deaths = (run.deaths or 0) + 1 end
    dead[guid] = killed and true or nil
end
-- "<Dungeon> has been reset." reaches only the player who reset it: their
-- unfinished run of that dungeon ends. The others get a new run from the next
-- boss kill (see RecordKill) or from Restart Dungeon Run.
local resetPattern
local function ResetName(message)
    message = Plain(message)
    if type(message) ~= "string" then return nil end
    if resetPattern == nil then
        local text = type(INSTANCE_RESET_SUCCESS) == "string" and INSTANCE_RESET_SUCCESS or nil
        if text then
            text = text:gsub("%%%d?%$?s", "\001"):gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
            resetPattern = "^" .. text:gsub("\001", "(.+)") .. "$"
        else
            resetPattern = false
        end
    end
    return resetPattern and message:match(resetPattern) or nil
end
function Mod:FinishDungeonRun()
    if testing then return end
    Finish(); Render()
end
function Mod:RestartDungeonRun()
    testing = false; simulation = nil; run = nil; Config().dungeonRun = nil; Sync()
end
-- Needs a click or a typed command: the client refuses any other addon reload.
function Mod:SaveDungeonRun()
    if InCombat() then KT:Print(L("The run cannot be saved in combat.")); return end
    if type(ReloadUI) == "function" then ReloadUI() elseif C_UI and C_UI.Reload then C_UI.Reload() end
end
function Mod:ConfirmRestartDungeonRun()
    local dialogs = _G.StaticPopupDialogs
    if not (dialogs and _G.StaticPopup_Show) then self:RestartDungeonRun(); return end
    dialogs.KT_DUNGEON_TRACKER_RESTART = dialogs.KT_DUNGEON_TRACKER_RESTART or {
        button1 = _G.YES or "Yes", button2 = _G.NO or "No",
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnAccept = function() Mod:RestartDungeonRun() end,
    }
    dialogs.KT_DUNGEON_TRACKER_RESTART.text = L("Restart this dungeon run? The time, XP, gold and bosses start again from zero.")
    _G.StaticPopup_Show("KT_DUNGEON_TRACKER_RESTART")
end
-- Hidden for the current run only: the next run shows the tracker again.
function Mod:SetDungeonTrackerHidden(hidden)
    if not run or testing then return end
    run.hidden = hidden and true or nil
    Save(); Render()
    if hidden then KT:Print(L("The tracker is hidden for this run. Type /ktdungeon show to bring it back.")) end
end
function Mod:OpenDungeonTrackerOptions()
    local db = self.GetDB and self:GetDB()
    if db then
        db.ui = db.ui or {}
        db.ui.activeEnhancementCategory = "timer"
    end
    if KT.OpenMenu then KT:OpenMenu("enhancements") end
end
function Mod:RefreshDungeonTracker()
    if Enabled() then self:InitializeDungeonTracker() end
    Sync()
end
function Mod:GetDungeonTrackerFrame() return Build() end
function Mod:RunDungeonTrackerTest()
    testing = true; simulation = nil
    local start = Now() - 754
    run = { name = L("Simulated Dungeon"), started = Now() - 600, clockStart = start,
        elapsed = 0, deaths = 2, total = 3, xp = 18450, money = 23560, kills = 37, bosses = {
            { label = "First Boss", known = true, killed = true, at = start + 212, display = SAMPLE_DISPLAYS[1] },
            { label = "Second Boss", known = true, killed = true, at = start + 538, display = SAMPLE_DISPLAYS[2] },
            { label = "Final Boss", known = true, display = SAMPLE_DISPLAYS[3] } } }
    Render()
end
-- Plays a short run through the same kill, death and completion paths as a
-- real dungeon. Nothing is written to the saved run.
function Mod:RunDungeonSimulation(step)
    testing = true
    local token = {}
    simulation = token
    run = { name = L("Simulated Dungeon"), started = Now(), clockStart = Now(), elapsed = 0, deaths = 0,
        total = 3, completed = false, xp = 0, money = 0, kills = 0, bosses = {
            { label = "First Boss", id = 1, known = true, display = SAMPLE_DISPLAYS[1] },
            { label = "Second Boss", id = 2, known = true, display = SAMPLE_DISPLAYS[2] },
            { label = "Final Boss", id = 3, known = true, display = SAMPLE_DISPLAYS[3] } } }
    dead = {}
    Render()
    step = tonumber(step) or 4
    local script = {
        function() run.kills = run.kills + 6; RecordKill(1); run.xp = run.xp + 1240; run.money = run.money + 3150 end,
        function() run.deaths = run.deaths + 1 end,
        function() run.kills = run.kills + 9; RecordKill(2); run.xp = run.xp + 1580; run.money = run.money + 4720 end,
        function() run.kills = run.kills + 8; RecordKill(3); run.xp = run.xp + 2310; run.money = run.money + 9800 end,
    }
    for i, action in ipairs(script) do
        C_Timer.After(step * i, function()
            if simulation ~= token or not run then return end
            action(); Render()
        end)
    end
end
function Mod:StopDungeonTrackerTest()
    testing = false; simulation = nil; run = nil; activeConfig = nil; Sync()
end
function Mod:GetDungeonTrackerStatus()
    local config = Config()
    local name, kind, difficulty = GetInstanceInfo()
    local f = Build()
    return {
        enabled = config.dungeonEnabled ~= false, moduleEnabled = Mod:GetDB().enable ~= false,
        initialized = self.dungeonTrackerInitialized == true, testing = testing == true,
        instance = Plain(name), kind = Plain(kind), difficulty = Plain(difficulty),
        running = run and run.started ~= nil or false, completed = run and run.completed or false,
        killed = BossCount(), total = run and run.total or 0, shown = f:IsShown() == true,
        hidden = run and run.hidden == true or false, time = RunTime(), kills = run and run.kills or 0,
    }
end
function Mod:InitializeDungeonTracker()
    if self.dungeonTrackerInitialized then return end
    self.dungeonTrackerInitialized = true
    xpLast, moneyLast = ReadXP(), ReadMoney()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END", "BOSS_KILL",
        "LFG_COMPLETION_REWARD", "UNIT_HEALTH", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE",
        "UPDATE_INSTANCE_INFO", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
        "NAME_PLATE_UNIT_ADDED", "ENCOUNTER_START", "INSTANCE_ENCOUNTER_ENGAGE_UNIT",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "QUEST_TURNED_IN",
        "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "CHAT_MSG_SYSTEM", "PLAYER_LOGOUT",
        "UNIT_FLAGS", "UNIT_THREAT_LIST_UPDATE", "UNIT_COMBAT", "UNIT_DIED",
        "CHALLENGE_MODE_START", "PLAYER_DIFFICULTY_CHANGED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    local function PullFound() Save(); Render() end
    local function SyncAndReconcile()
        Sync()
        if ReconcileKills() then Save(); Render() end
    end
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_REGEN_ENABLED" then
            if pendingTargets then LayoutTargets(true) end
            return
        end
        if event == "PLAYER_LOGOUT" then MarkSaved(); return end
        if event == "PLAYER_ENTERING_WORLD" then
            local login, reload = ...
            if login or reload then
                pendingRestore = login and "login" or "reload"
                -- Past the loading screen, walking in is not a return.
                if C_Timer and C_Timer.After then C_Timer.After(5, function() pendingRestore = nil end) end
            end
        end
        -- Totals are followed even while testing, so a test never turns a
        -- whole level of XP into one gain afterwards.
        if event == "PLAYER_XP_UPDATE" then
            if TrackXP() and not testing then Save(); Render() end
            return
        elseif event == "PLAYER_MONEY" then
            if TrackMoney() and not testing then Save(); Render() end
            return
        elseif event == "MERCHANT_SHOW" or event == "TRADE_SHOW" then
            merchantOpen = true; return
        elseif event == "MERCHANT_CLOSED" or event == "TRADE_CLOSED" then
            merchantOpen = false; moneyLast = ReadMoney(); return
        end
        if testing then return end
        if event == "QUEST_TURNED_IN" then
            local _, xp = ...
            xp = Plain(xp)
            if run and inside and type(xp) == "number" then
                run.questXP = (run.questXP or 0) + xp
                Save(); Render()
            end
            return
        elseif event == "CHAT_MSG_SYSTEM" then
            local reset = run and not inside and ResetName((...))
            if reset and reset == run.name and not run.completed then
                NoteNewRun("instance reset", run, run.mapID, run.difficulty)
                run = nil; Config().dungeonRun = nil; Render()
            end
            return
        elseif event == "PLAYER_REGEN_DISABLED" then
            if not WaitingForPull() then return end
            if FindPull() then StartClock(); Save(); Render() else WatchGroupCombat(PullFound) end
            return
        elseif event == "UNIT_FLAGS" or event == "UNIT_THREAT_LIST_UPDATE" or event == "UNIT_COMBAT" then
            -- Nameplate and group unit spam: nothing to do once the clock runs.
            if not WaitingForPull() then return end
            local unit = Plain((...))
            if type(unit) ~= "string" then return end
            if GROUP_FIGHTER[unit] then
                if not Fighting(unit) then return end
                if FindPull() then StartClock(); Save(); Render() else WatchGroupCombat(PullFound) end
            elseif EngagedWithGroup(unit) then
                StartClock(combatSeenAt); Save(); Render()
            end
            return
        elseif event == "UNIT_DIED" then
            if RecordDeathOf((...)) then Save(); Render() end
            return
        elseif event == "ENCOUNTER_START" then
            -- A boss pull starts the clock if no mob did before.
            if WaitingForPull() then StartClock(combatSeenAt); Save(); Render() end
            return
        end
        local seen
        if event == "NAME_PLATE_UNIT_ADDED" then seen = Plain((...))
        elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then seen = "boss1"
        elseif event == "PLAYER_TARGET_CHANGED" then seen = "target"
        elseif event == "UPDATE_MOUSEOVER_UNIT" then seen = "mouseover"
        end
        if seen then
            local changed = SeeBossNpc(seen)
            if WaitingForPull() and EngagedWithGroup(seen) then StartClock(combatSeenAt); changed = true end
            if changed then Save(); Render() end
            return
        end
        local unit
        if event == "UNIT_HEALTH" then
            -- UNIT_HEALTH fires for every nameplate; only the group matters.
            -- Group health ticks all fight long: only a change of the dead
            -- state is worth a Sync, Save and Render.
            unit = Plain((...))
            if not GROUP_UNITS[unit] then return end
            local guid = Plain(UnitGUID(unit))
            local killed = Plain(UnitIsDeadOrGhost(unit))
            if not guid or killed == nil or (killed and true or nil) == dead[guid] then return end
        end
        Sync()
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            -- Instance info can lag behind the loading screen.
            if C_Timer and C_Timer.After then
                C_Timer.After(1, SyncAndReconcile); C_Timer.After(4, SyncAndReconcile)
            end
            -- Ask the server for the instance's encounter state; it answers
            -- with UPDATE_INSTANCE_INFO.
            if run and run.started and type(RequestRaidInfo) == "function" then pcall(RequestRaidInfo) end
        end
        if not run or not run.started or run.completed then return end
        if event == "ENCOUNTER_END" or event == "BOSS_KILL" then
            local id, name, _, _, success = ...
            success = Plain(success)
            if event == "BOSS_KILL" or success == 1 or success == true then RecordKill(id, name) end
        elseif event == "LFG_COMPLETION_REWARD" then Finish()
        elseif event == "UNIT_HEALTH" then RecordHealth(unit)
        elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then RecordHealth("player")
        end
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "UPDATE_INSTANCE_INFO" then
            ReconcileKills()
        end
        Save(); Render()
    end)
    Mod.dungeonTrackerEvents = events
end
KT:RegisterChatCommand("ktdungeon", function(message)
    local command, value = (message or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if command == "test" then Mod:RunDungeonTrackerTest()
    elseif command == "sim" then Mod:RunDungeonSimulation(value)
    elseif command == "stop" then Mod:StopDungeonTrackerTest()
    elseif command == "reset" then Mod:RestartDungeonRun()
    elseif command == "finish" then Mod:FinishDungeonRun()
    elseif command == "show" then Mod:SetDungeonTrackerHidden(false)
    elseif command == "save" then Mod:SaveDungeonRun()
    elseif command == "hide" then Mod:SetDungeonTrackerHidden(true)
    elseif command == "status" then
        local s = Mod:GetDungeonTrackerStatus()
        local function YesNo(value) return value and L("Yes") or L("No") end
        KT:Print(string.format(L("Dungeon Tracker status: enabled %s, module %s, ready %s, instance %s (%s, %s), active %s, completed %s, bosses %s, shown %s"),
            YesNo(s.enabled), YesNo(s.moduleEnabled), YesNo(s.initialized), tostring(s.instance or "-"),
            tostring(s.kind or "-"), tostring(s.difficulty or "-"), YesNo(s.running), YesNo(s.completed),
            s.total > 0 and (s.killed .. " / " .. s.total) or tostring(s.killed), YesNo(s.shown)))
    else KT:Print(L("Dungeon Tracker commands: /ktdungeon test | sim | stop | status | show | hide | reset | finish | save")) end
end)
