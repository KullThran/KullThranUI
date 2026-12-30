-- Core.lua
-- Inicialización del addon (OnInitialize), eventos y comandos /kt.
local addonName, ns = ...
local KT = ns.KT
-- KUI localization helper (resolved at call time; falls back to the raw text)
local function LText(text)
    if type(text) ~= "string" then return text end
    local L = KT and KT.GetLocale and KT:GetLocale()
    if L and L[text] ~= nil then return L[text] end
    return text
end

local C_AddOns = _G.C_AddOns
local C_BattleNet = _G.C_BattleNet
local C_Timer = _G.C_Timer
local InCombatLockdown = _G.InCombatLockdown
local IsAddOnLoaded = _G.IsAddOnLoaded
local LoadAddOn = _G.LoadAddOn
local GetAddOnMetadata = _G.GetAddOnMetadata
local strfind = _G.strfind
local strtrim = _G.strtrim
local strupper = _G.strupper

function KT.IsSecret(val)
    if C_UI and C_UI.IsSecret then return C_UI.IsSecret(val) end
    return issecretvalue and issecretvalue(val)
end

-- Rage and Runic Power are kept in tenths. Retail's API returns the number the
-- player sees (max 100); Forever returns the stored one (max 1000), so 34 rage
-- read as 341. Text goes through this; bars keep the raw pair, only the ratio
-- matters there. Secret values cannot be divided and pass through unchanged.
local TENTHS_POWER = {
    [(Enum and Enum.PowerType and Enum.PowerType.Rage) or 1] = true,
    [(Enum and Enum.PowerType and Enum.PowerType.RunicPower) or 6] = true,
}

function KT.PowerDisplayValue(value, unit, powerType)
    if KT.IsSecret(value) or type(value) ~= "number" then return value end
    unit = unit or "player"
    if powerType == nil then powerType = UnitPowerType(unit) end
    if KT.IsSecret(powerType) or not TENTHS_POWER[powerType] then return value end
    local max = UnitPowerMax(unit, powerType)
    if KT.IsSecret(max) or type(max) ~= "number" or max < 1000 then return value end
    return math.floor(value / 10)
end

-- Forever stores combo points on the target, like its native
-- TargetBoundComboPointBar: the count follows the current target and is 0
-- without one. Elsewhere they are plain player power.
function KT.ComboPointsOnTarget()
    return TargetBoundComboPointBarMixin ~= nil and type(GetComboPoints) == "function"
end

function KT.ReadComboPoints(powerType)
    if KT.ComboPointsOnTarget() then
        return GetComboPoints("player", "target") or 0
    end
    return UnitPower("player", powerType or (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4)
end

-- Moving points to another target keeps the count, so no power event fires.
function KT.RegisterComboTargetEvents(frame)
    if not (frame and KT.ComboPointsOnTarget()) then return end
    pcall(frame.RegisterEvent, frame, "PLAYER_TARGET_CHANGED")
    pcall(frame.RegisterEvent, frame, "COMBO_TARGET_CHANGED")
end

KT._unitClassByGUID = KT._unitClassByGUID or {}
KT._unitClassByName = KT._unitClassByName or {}

local function CacheUnitClass(unit, className, classFile, classID)
    if KT.IsSecret(classFile) or not classFile then return end
    local record = { className, classFile, classID }
    local guid = UnitGUID(unit)
    if not KT.IsSecret(guid) and guid then KT._unitClassByGUID[guid] = record end
    -- Identity APIs can throw inside Blizzard code before returning a secret
    -- value. Class resolution therefore never depends on a unit name in 12.1.
end

local function ArenaOpponentClass(index)
    index = tonumber(index)
    if not index or not GetArenaOpponentSpec then return end
    local specID = GetArenaOpponentSpec(index)
    if KT.IsSecret(specID) or not specID or specID <= 0 then return end
    local _, _, _, _, _, classFile, className = GetSpecializationInfoByID(specID)
    if not KT.IsSecret(classFile) and classFile then return className, classFile, nil end
end

function KT.SafeUnitClass(unit)
    local className, classFile, classID = UnitClass(unit)
    if not KT.IsSecret(classFile) and classFile then
        CacheUnitClass(unit, className, classFile, classID)
        return className, classFile, classID
    end

    local arenaIndex = type(unit) == "string" and unit:match("^arena(%d+)$")
    if arenaIndex then
        local aName, aFile, aID = ArenaOpponentClass(arenaIndex)
        if aFile then
            -- The arena specialization API is public during preparation even
            -- when UnitClass is secret. Cache its result so recycled
            -- nameplateN tokens can resolve the same opponent by GUID/name.
            CacheUnitClass(unit, aName, aFile, aID)
            return aName, aFile, aID
        end
    end

    -- If secret (e.g. enemy in PvP), try to map via GUID to arena specs
    local guid = UnitGUID(unit)
    if not KT.IsSecret(guid) and guid then
        local cached = KT._unitClassByGUID[guid]
        if cached then return cached[1], cached[2], cached[3] end

        -- GUID lookup avoids comparing the unit's secret name and remains
        -- useful for battleground nameplates when UnitClass is hidden.
        if GetPlayerInfoByGUID then
            local ok, localizedClass, englishClass = pcall(GetPlayerInfoByGUID, guid)
            if ok and not KT.IsSecret(englishClass) and englishClass then
                CacheUnitClass(unit, localizedClass, englishClass, nil)
                return localizedClass, englishClass, nil
            end
        end
        if GetArenaOpponentSpec then
            for i = 1, 5 do
                local arenaGUID = UnitGUID("arena" .. i)
                if not KT.IsSecret(arenaGUID) and arenaGUID and arenaGUID == guid then
                    local aName, aFile, aID = ArenaOpponentClass(i)
                    if aFile then return aName, aFile, aID end
                end
            end
        end
    end

    return nil, nil, nil
end



KT.UnlockElements = KT.UnlockElements or {}
KT.MovableElements = KT.UnlockElements

function KT.RegisterUnlockElement(key, elementDef)
    if type(key) ~= "string" or type(elementDef) ~= "table" then
        return
    end

    elementDef.key = key
    KT.UnlockElements[key] = elementDef
    KT.MovableElements = KT.UnlockElements

    if KT.GetModule then
        local unlockMode = KT:GetModule("UnlockMode", true)
        if unlockMode and unlockMode.UpdateRegistry then
            unlockMode:UpdateRegistry()
        end
    end
end

function KT:RegisterMovableElements(elements)
    if type(elements) ~= "table" then
        return
    end

    for _, element in ipairs(elements) do
        if element and element.key then
            if not element.group then
                local keyText = tostring(element.key)
                if keyText:find("^CDM_") then
                    element.group = "Cooldown Manager"
                elseif keyText:find("^PROGBAR_TBB_") then
                    element.group = "Aura Reminders"
                elseif keyText:find("^PROGBAR_") then
                    element.group = "Progress Bars"
                else
                    element.group = "Other"
                end
            end

            KT.RegisterUnlockElement(element.key, element)
        end
    end
end

local function CurrentFontPath()
    if KT and KT.ResolveFontPath then
        return KT:ResolveFontPath()
    end

    return KT.FONT_PATH or "Fonts\\FRIZQT__.TTF"
end

local function EnsureRegionWidth(region, fallback)
    if not region or not region.GetWidth or not region.SetWidth then
        return
    end

    local ok, width = pcall(region.GetWidth, region)
    if not ok or type(width) ~= "number" or width <= 0 then
        pcall(region.SetWidth, region, fallback)
    end
end

local function KT_GetEditBoxAttribute(editBox, key, fallback)
    if not editBox or type(key) ~= "string" or key == "" then
        return fallback
    end

    if editBox.GetAttribute then
        local ok, value = pcall(editBox.GetAttribute, editBox, key)
        if ok and value ~= nil then
            return value
        end
    end

    local directValue = editBox[key]
    if directValue ~= nil then
        return directValue
    end

    return fallback
end

local function KT_GetLastTellTarget()
    local getter = _G.ChatEdit_GetLastTellTarget
        or (_G.ChatFrameUtil and _G.ChatFrameUtil.GetLastTellTarget)
    if not getter then
        return nil
    end

    local ok, target = pcall(getter)
    if not ok or type(target) ~= "string" or strtrim(target) == "" then
        return nil
    end

    return target
end

local function KT_GetNonEmptyString(value)
    if type(value) ~= "string" then
        return nil
    end

    value = strtrim(value)
    return value ~= "" and value or nil
end

local function KT_IsSecureChatSafeMode()
    if type(_G.issecretvalue) == "function"
        or type(_G.hasanysecretvalues) == "function"
        or type(_G.canaccessvalue) == "function"
        or type(_G.canaccessallvalues) == "function" then
        return true
    end

    local interfaceVersion = _G.GetBuildInfo and select(4, _G.GetBuildInfo())
    interfaceVersion = tonumber(interfaceVersion) or 0
    return interfaceVersion >= 110200
end

local function KT_UpdateChatEditHeader(editBox)
    if KT_IsSecureChatSafeMode() then
        return false
    end

    if _G.ChatEdit_UpdateHeader then
        return pcall(_G.ChatEdit_UpdateHeader, editBox)
    end

    return false
end

local function KT_GetBattleTagBase(target)
    target = KT_GetNonEmptyString(target)
    if not target then
        return nil
    end

    local base = target:match("^([^#]+)") or target
    base = strtrim(base)
    return base ~= "" and base or nil
end

local function KT_NormalizeWhisperRealmName(realmName)
    realmName = KT_GetNonEmptyString(realmName)
    if not realmName then
        return nil
    end

    realmName = realmName:gsub("[%s%-']+", "")
    return realmName ~= "" and realmName or nil
end

local function KT_ResolveBNetTellTarget(editBox)
    local bnetAccountID = tonumber(KT_GetEditBoxAttribute(editBox, "bnetAccountID"))
    if not (bnetAccountID and C_BattleNet and C_BattleNet.GetAccountInfoByID) then
        return nil
    end

    local accountInfo = C_BattleNet.GetAccountInfoByID(bnetAccountID)
    if not accountInfo then
        return nil
    end

    local accountName = KT_GetNonEmptyString(accountInfo.accountName)
    if accountName then
        return accountName
    end

    local battleTagBase = KT_GetBattleTagBase(accountInfo.battleTag)
    if battleTagBase then
        return battleTagBase
    end

    local gameInfo = accountInfo.gameAccountInfo
    local characterName = KT_GetNonEmptyString(gameInfo and gameInfo.characterName)
    if not characterName then
        return nil
    end

    local realmName = KT_NormalizeWhisperRealmName(gameInfo and (gameInfo.realmName or gameInfo.realmDisplayName))
    if realmName and not strfind(characterName, "-", 1, true) then
        characterName = characterName .. "-" .. realmName
    end

    return characterName
end

local function KT_IsExternalChatManagingEditBox(editBox)
    if editBox ~= (_G.ChatFrame1EditBox or (_G.ChatFrame1 and _G.ChatFrame1.editBox)) then
        return false
    end

    if not (KT and KT.GetModule) then
        return false
    end

    local chatMod = KT:GetModule("Chat", true)
    if not chatMod then
        return false
    end

    if chatMod.IsEnabled then
        local ok, enabled = pcall(chatMod.IsEnabled, chatMod)
        if ok and enabled then
            return true
        end
    end

    return chatMod.db ~= nil
end

local function KT_NormalizeInvalidWhisperEditBox(editBox)
    if not editBox or editBox._ktSanitizingWhisper then
        return
    end

    -- Modern clients protect the chat send path. Any insecure rewrite of the
    -- edit box state can taint the later SendChatMessage call in combat.
    if KT_IsSecureChatSafeMode() or (_G.InCombatLockdown and _G.InCombatLockdown()) then
        return
    end

    if KT_IsExternalChatManagingEditBox(editBox) then
        return
    end

    local chatType = KT_GetEditBoxAttribute(editBox, "chatType")
    if chatType == "BN_WHISPER" then
        local tellTarget = KT_GetEditBoxAttribute(editBox, "tellTarget")
        local bnetAccountID = tonumber(KT_GetEditBoxAttribute(editBox, "bnetAccountID"))
        if bnetAccountID and type(tellTarget) == "string" and strtrim(tellTarget) ~= "" then
            return
        end

        local resolvedTarget = KT_ResolveBNetTellTarget(editBox)

        editBox._ktSanitizingWhisper = true

        if editBox.SetAttribute then
            if resolvedTarget and bnetAccountID then
                pcall(editBox.SetAttribute, editBox, "chatType", "BN_WHISPER")
                pcall(editBox.SetAttribute, editBox, "bnetAccountID", bnetAccountID)
                pcall(editBox.SetAttribute, editBox, "tellTarget", resolvedTarget)
            else
                pcall(editBox.SetAttribute, editBox, "chatType", "SAY")
                pcall(editBox.SetAttribute, editBox, "tellTarget", nil)
                pcall(editBox.SetAttribute, editBox, "bnetAccountID", nil)
            end
        end

        if resolvedTarget and bnetAccountID then
            editBox.chatType = "BN_WHISPER"
            editBox.bnetAccountID = bnetAccountID
            editBox.tellTarget = resolvedTarget
        else
            editBox.chatType = "SAY"
            editBox.bnetAccountID = nil
            editBox.tellTarget = nil
        end

        KT_UpdateChatEditHeader(editBox)

        editBox._ktSanitizingWhisper = nil
        return
    end

    if chatType ~= "WHISPER" and chatType ~= "REPLY" then
        return
    end

    local tellTarget = KT_GetEditBoxAttribute(editBox, "tellTarget")
    if chatType == "REPLY" then
        local bnetAccountID = tonumber(KT_GetEditBoxAttribute(editBox, "bnetAccountID"))
        local replyTarget = nil
        local resolvedBNetTarget = nil

        if bnetAccountID then
            resolvedBNetTarget = KT_ResolveBNetTellTarget(editBox)
        end

        if type(tellTarget) == "string" and strtrim(tellTarget) ~= "" then
            replyTarget = tellTarget
        elseif not resolvedBNetTarget then
            replyTarget = KT_GetLastTellTarget()
        end

        editBox._ktSanitizingWhisper = true

        if editBox.SetAttribute then
            if resolvedBNetTarget and bnetAccountID then
                pcall(editBox.SetAttribute, editBox, "chatType", "BN_WHISPER")
                pcall(editBox.SetAttribute, editBox, "bnetAccountID", bnetAccountID)
                pcall(editBox.SetAttribute, editBox, "tellTarget", resolvedBNetTarget)
            elseif replyTarget then
                pcall(editBox.SetAttribute, editBox, "chatType", "WHISPER")
                pcall(editBox.SetAttribute, editBox, "tellTarget", replyTarget)
                pcall(editBox.SetAttribute, editBox, "bnetAccountID", nil)
            else
                pcall(editBox.SetAttribute, editBox, "chatType", "SAY")
                pcall(editBox.SetAttribute, editBox, "tellTarget", nil)
                pcall(editBox.SetAttribute, editBox, "bnetAccountID", nil)
            end
        end

        if resolvedBNetTarget and bnetAccountID then
            editBox.chatType = "BN_WHISPER"
            editBox.tellTarget = resolvedBNetTarget
            editBox.bnetAccountID = bnetAccountID
        elseif replyTarget then
            editBox.chatType = "WHISPER"
            editBox.tellTarget = replyTarget
            editBox.bnetAccountID = nil
        else
            editBox.chatType = "SAY"
            editBox.tellTarget = nil
            editBox.bnetAccountID = nil
        end

        KT_UpdateChatEditHeader(editBox)

        editBox._ktSanitizingWhisper = nil
        return
    end

    if type(tellTarget) == "string" and strtrim(tellTarget) ~= "" then
        return
    end

    editBox._ktSanitizingWhisper = true

    if editBox.SetAttribute then
        pcall(editBox.SetAttribute, editBox, "chatType", "SAY")
        pcall(editBox.SetAttribute, editBox, "tellTarget", nil)
        pcall(editBox.SetAttribute, editBox, "bnetAccountID", nil)
    end

    editBox.chatType = "SAY"
    editBox.tellTarget = nil
    editBox.bnetAccountID = nil

    KT_UpdateChatEditHeader(editBox)

    editBox._ktSanitizingWhisper = nil
end

local function KT_HookWhisperGuardForEditBox(editBox)
    if KT_IsSecureChatSafeMode()
        or not (editBox and editBox.HookScript)
        or editBox._ktWhisperGuardInstalled then
        return
    end

    editBox._ktWhisperGuardInstalled = true
    editBox:HookScript("OnShow", KT_NormalizeInvalidWhisperEditBox)
    editBox:HookScript("OnTextChanged", KT_NormalizeInvalidWhisperEditBox)
    editBox:HookScript("OnEditFocusGained", KT_NormalizeInvalidWhisperEditBox)

    KT_NormalizeInvalidWhisperEditBox(editBox)
end

local function KT_ShouldShowWhisperHeader(editBox)
    if not editBox then
        return false
    end

    local chatType = KT_GetEditBoxAttribute(editBox, "chatType")
    if chatType ~= "WHISPER" and chatType ~= "BN_WHISPER" and chatType ~= "REPLY" then
        return false
    end

    local tellTarget = KT_GetEditBoxAttribute(editBox, "tellTarget")
    if type(tellTarget) == "string" and strtrim(tellTarget) ~= "" then
        return true
    end

    local bnetAccountID = tonumber(KT_GetEditBoxAttribute(editBox, "bnetAccountID"))
    if bnetAccountID and KT_ResolveBNetTellTarget(editBox) then
        return true
    end

    return chatType == "REPLY" and KT_GetLastTellTarget() ~= nil
end

local function KT_SetChatHeaderVisibility(editBox, visible)
    if not editBox then
        return
    end

    for _, key in ipairs({ "header", "headerSuffix", "languageHeader", "prompt" }) do
        local region = editBox[key]
        if region then
            if visible then
                if region.Show then
                    pcall(region.Show, region)
                elseif region.SetAlpha then
                    pcall(region.SetAlpha, region, 1)
                end
            else
                if region.SetText then
                    pcall(region.SetText, region, "")
                end
                if region.Hide then
                    pcall(region.Hide, region)
                elseif region.SetAlpha then
                    pcall(region.SetAlpha, region, 0)
                end
            end
        end
    end
end

local function KT_TruncatePromptText(text, maxChars)
    if type(text) ~= "string" then
        return nil
    end

    maxChars = tonumber(maxChars) or 28
    if #text <= maxChars then
        return text
    end

    return text:sub(1, math.max(1, maxChars - 3)) .. "..."
end

local function KT_GetExternalChatPromptText(editBox, chatMod)
    chatMod = chatMod or (KT and KT.GetModule and KT:GetModule("Chat", true)) or nil
    if not chatMod then
        return nil
    end

    local activeTab = chatMod.GetActiveTab and chatMod:GetActiveTab() or nil
    local prompt = activeTab and (activeTab.prompt or activeTab.label) or nil
    local chatType = KT_GetEditBoxAttribute(editBox, "chatType")
    local tellTarget = KT_GetEditBoxAttribute(editBox, "tellTarget")
    local bnetAccountID = tonumber(KT_GetEditBoxAttribute(editBox, "bnetAccountID"))
    local target = nil

    if type(tellTarget) == "string" and strtrim(tellTarget) ~= "" then
        target = strtrim(tellTarget)
    elseif bnetAccountID then
        target = KT_ResolveBNetTellTarget(editBox)
    elseif chatType == "REPLY" then
        target = KT_GetLastTellTarget()
    end

    if not target and chatMod.GetActiveWhisperTargetForInput then
        target = chatMod:GetActiveWhisperTargetForInput()
    end
    if not target and type(chatMod.activeWhisperTarget) == "string" and strtrim(chatMod.activeWhisperTarget) ~= "" then
        target = strtrim(chatMod.activeWhisperTarget)
    end

    if (chatType == "WHISPER" or chatType == "BN_WHISPER" or chatType == "REPLY")
        or (activeTab and tostring(activeTab.filterMode or "") == "WHISPER") then
        prompt = prompt or ((chatType == "BN_WHISPER") and "Battle.net" or "Whisper")
        if target then
            prompt = string.format("%s %s:", tostring(prompt), KT_TruncatePromptText(target, 22))
        else
            prompt = string.format("%s:", tostring(prompt))
        end
    elseif prompt then
        prompt = string.format("%s:", tostring(prompt))
    end

    return KT_GetNonEmptyString(prompt)
end

local function KT_UpdateExternalChatPrompt(editBox, chatMod)
    chatMod = chatMod or (KT and KT.GetModule and KT:GetModule("Chat", true)) or nil
    local window = _G.KT_ChatWindow
    local inputHost = window and window.KT_InputHost or nil
    editBox = editBox or _G.ChatFrame1EditBox or (_G.ChatFrame1 and _G.ChatFrame1.editBox) or nil
    if not (chatMod and window and inputHost and editBox) then
        return
    end

    local promptFrame = window.KT_InputPromptFrame
    if not promptFrame then
        promptFrame = CreateFrame("Frame", nil, inputHost)
        promptFrame:SetAllPoints(inputHost)
        promptFrame:EnableMouse(false)
        window.KT_InputPromptFrame = promptFrame
    end

    if promptFrame.SetFrameStrata and editBox.GetFrameStrata then
        promptFrame:SetFrameStrata(editBox:GetFrameStrata())
    end
    if promptFrame.SetFrameLevel and editBox.GetFrameLevel then
        promptFrame:SetFrameLevel((editBox:GetFrameLevel() or 0) + 8)
    end

    local label = window.KT_InputPromptLabel
    if not label then
        label = promptFrame:CreateFontString(nil, "OVERLAY")
        label:SetPoint("LEFT", promptFrame, "LEFT", 10, 0)
        label:SetJustifyH("LEFT")
        label:SetJustifyV("MIDDLE")
        label:SetWordWrap(false)
        label:SetAlpha(0.92)
        window.KT_InputPromptLabel = label
    elseif label:GetParent() ~= promptFrame then
        label:SetParent(promptFrame)
        label:ClearAllPoints()
        label:SetPoint("LEFT", promptFrame, "LEFT", 10, 0)
    end

    local fontPath, fontSize, fontOutline
    if chatMod.GetResolvedFont then
        fontPath, fontSize, fontOutline = chatMod:GetResolvedFont()
    end
    if label.SetFont then
        label:SetFont(fontPath or (KT and KT.FONT_PATH) or "Fonts\\FRIZQT__.TTF", fontSize or 12, fontOutline or "OUTLINE")
    end
    label:SetTextColor(0.94, 0.94, 0.98, 0.92)

    local promptText = KT_GetExternalChatPromptText(editBox, chatMod)
    if promptText then
        label:SetText(promptText)
        label:Show()
        local insetLeft = math.floor((label:GetStringWidth() or 0) + 18)
        if editBox.SetTextInsets then
            editBox:SetTextInsets(insetLeft, 8, 5, 5)
        end
    else
        label:SetText("")
        label:Hide()
        if editBox.SetTextInsets then
            editBox:SetTextInsets(8, 8, 5, 5)
        end
    end
end

local function KT_PatchExternalTemporaryWhisperWindows()
    return
end

local KT_PatchExternalChatHeaderBehavior

local function KT_AttemptExternalChatPatches()
    KT_PatchExternalChatHeaderBehavior()
    KT_PatchExternalTemporaryWhisperWindows()
end

KT_PatchExternalChatHeaderBehavior = function()
    return
end

local function KT_QueueExternalChatPatchRetries()
    return
end

local function KT_InstallWhisperTargetGuard()
    KT_AttemptExternalChatPatches()

    -- Do not replace EditBox:SendText or attach state-normalizing scripts on
    -- clients where Blizzard routes chat through protected/secret values.
    if KT_IsSecureChatSafeMode() then
        return
    end

    if KT and KT._whisperTargetGuardInstalled then
        return
    end

    if KT then
        KT._whisperTargetGuardInstalled = true
    end

    local total = tonumber(_G.NUM_CHAT_WINDOWS) or 10
    for i = 1, total do
        local frame = _G["ChatFrame" .. i]
        local editBox = _G["ChatFrame" .. i .. "EditBox"] or (frame and frame.editBox) or nil
        KT_HookWhisperGuardForEditBox(editBox)
    end

    if not KT_IsSecureChatSafeMode() and not (KT and KT._whisperTargetHeaderHooked) and _G.ChatEdit_UpdateHeader then
        if KT then
            KT._whisperTargetHeaderHooked = true
        end

        hooksecurefunc("ChatEdit_UpdateHeader", function(editBox)
            KT_NormalizeInvalidWhisperEditBox(editBox)
        end)
    end

    if not KT_IsSecureChatSafeMode() and not (KT and KT._whisperTargetTempWindowHooked) and _G.FCF_OpenTemporaryWindow then
        if KT then
            KT._whisperTargetTempWindowHooked = true
        end

        hooksecurefunc("FCF_OpenTemporaryWindow", function()
            if C_Timer and C_Timer.After then
                C_Timer.After(0, KT_InstallWhisperTargetGuard)
            else
                KT_InstallWhisperTargetGuard()
            end
        end)
    end

    KT_QueueExternalChatPatchRetries()
end

local function KT_PerfGetChatFrame()
    local total = tonumber(_G.NUM_CHAT_WINDOWS) or 10
    for i = 1, total do
        local frame = _G["ChatFrame" .. i]
        if frame and frame.AddMessage and frame.IsShown and frame:IsShown() then
            return frame
        end
    end

    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        return _G.DEFAULT_CHAT_FRAME
    end
end

local function KT_PerfEnsureOutputFrame()
    if KT._perfOutputFrame then
        return KT._perfOutputFrame
    end

    if not (_G.CreateFrame and _G.UIParent) then
        return nil
    end

    local frame = CreateFrame("Frame", "KullThranUI_PerfOutputFrame", _G.UIParent, "BackdropTemplate")
    frame:SetSize(860, 420)
    frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
        if KT and KT.Pixel then KT.Pixel:Backdrop(frame) end
    end
    frame:Hide()

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
    title:SetText(LText("KullThranUI Perf Output"))
    frame.title = title

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
    frame.closeButton = close

    local clear = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    clear:SetSize(80, 22)
    clear:SetPoint("TOPRIGHT", close, "TOPLEFT", -8, -2)
    clear:SetText(LText("Clear"))
    frame.clearButton = clear

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -46)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 16)
    frame.scrollFrame = scroll

    local editBox = CreateFrame("EditBox", nil, scroll)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:EnableMouse(true)
    editBox:SetFontObject("ChatFontNormal")
    editBox:SetWidth(780)
    editBox:SetScript("OnEscapePressed", function() frame:Hide() end)
    editBox:SetScript("OnTextChanged", function(box)
        box:SetCursorPosition(0)
        scroll:UpdateScrollChildRect()
        scroll:SetVerticalScroll(math.max(0, scroll:GetVerticalScrollRange() or 0))
    end)
    scroll:SetScrollChild(editBox)
    frame.editBox = editBox

    clear:SetScript("OnClick", function()
        frame.lines = {}
        editBox:SetText("")
    end)

    frame.lines = {}
    KT._perfOutputFrame = frame
    return frame
end

local function KT_PerfAppendToFrame(message)
    local frame = KT_PerfEnsureOutputFrame()
    if not frame or not frame.editBox then
        return
    end

    local lines = frame.lines or {}
    lines[#lines + 1] = message
    if #lines > 400 then
        table.remove(lines, 1)
    end
    frame.lines = lines

    frame.editBox:SetText(table.concat(lines, "\n"))
    frame:Show()
end

local function KT_PerfPrintLine(message)
    message = tostring(message or "")
    KT_PerfAppendToFrame(message)

    local chatFrame = KT_PerfGetChatFrame()
    if chatFrame then
        pcall(chatFrame.AddMessage, chatFrame, message)
    end

    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME ~= chatFrame and _G.DEFAULT_CHAT_FRAME.AddMessage then
        pcall(_G.DEFAULT_CHAT_FRAME.AddMessage, _G.DEFAULT_CHAT_FRAME, message)
    end

    if _G.ChatFrame_DisplaySystemMessageInPrimary then
        pcall(_G.ChatFrame_DisplaySystemMessageInPrimary, message)
    end

    if _G.UIErrorsFrame and _G.UIErrorsFrame.AddMessage then
        pcall(_G.UIErrorsFrame.AddMessage, _G.UIErrorsFrame, message, 1, 0.82, 0, 1, 3)
    end

    if _G.RaidNotice_AddMessage and _G.RaidWarningFrame then
        local info = (_G.ChatTypeInfo and (_G.ChatTypeInfo.SYSTEM or _G.ChatTypeInfo.RAID_WARNING)) or {}
        pcall(_G.RaidNotice_AddMessage, _G.RaidWarningFrame, message, info)
    end
end

local function KT_PerfPrint(...)
    local count = select("#", ...)
    if count <= 1 then
        KT_PerfPrintLine(select(1, ...))
        return
    end

    local parts = {}
    for i = 1, count do
        parts[i] = tostring(select(i, ...))
    end

    KT_PerfPrintLine(table.concat(parts, " "))
end

local function KT_GetCDMNamespace()
    if type(_G.KUI_CDM_NS) == "table" then
        return _G.KUI_CDM_NS
    end
    return ns
end

local function KT_GetMinimapModule()
    if type(_G.KT_MINIMAP_MODULE) == "table" then
        return _G.KT_MINIMAP_MODULE
    end
    if KT and KT.GetModule then
        return KT:GetModule("Minimap", true)
    end
end

local function KT_TryLoadStartupAddon(addonName)
    if type(addonName) ~= "string" or addonName == "" then
        return false, "INVALID"
    end

    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn) then
        return false, "API"
    end

    if C_AddOns.IsAddOnLoaded(addonName) then
        return true, "ALREADY"
    end

    local playerName = UnitName and UnitName("player")
    if playerName and C_AddOns.GetAddOnEnableState then
        local state = C_AddOns.GetAddOnEnableState(addonName, playerName) or 0
        if state <= 0 then
            return false, "DISABLED"
        end
    end

    local ok, loaded, reason = pcall(C_AddOns.LoadAddOn, addonName)
    if not ok then
        return false, "ERROR"
    end
    if loaded then
        return true, "LOADED"
    end

    return false, reason or "FAILED"
end

local function KT_HandlePerfCommand(args)
    local cdmNs = KT_GetCDMNamespace()
    local perf = cdmNs and cdmNs._perf
    if not perf then
        KT_PerfPrint("|cffFF4444[ktperf]|r " .. LText("ns._perf not found. Is KUICooldownManager loaded?"))
        return
    end
    if perf.capturing then
        KT_PerfPrint("|cffFFAA00[ktperf]|r " .. LText("Capture in progress, wait for it to finish."))
        return
    end

    local duration = math.max(1, math.min(tonumber(args) or 5, 60))
    perf.tickCount    = 0
    perf.totalMs      = 0
    perf.peakMs       = 0
    perf.bars         = {}
    perf.phases       = {}
    perf.phasePeaks   = {}
    perf.events       = {}
    perf.dirtyReasons = {}
    perf.skippedTicks = 0
    perf.lastTick     = {}
    perf.captureStart = GetTime()
    perf.captureDur   = duration
    perf.onDone       = function() KT:_PrintPerfReport(perf, duration) end
    perf.capturing    = true

    KT_PerfPrint("|cff00FF88[ktperf]|r " .. string.format(LText("Measuring for %ss... (wait for the result)"), tostring(duration)))
end

local function KT_HandleCDMStatsCommand()
    if KT and KT._PrintCDMStats then
        KT:_PrintCDMStats()
        return
    end

    KT_PerfPrint("|cffFF4444[ktcdmstats]|r " .. LText("Handler not available."))
end

local function KT_HandleMinimapPerfCommand(args)
    local duration = math.max(1, math.min(tonumber(args) or 5, 60))
    local minimapModule = KT_GetMinimapModule()
    if not minimapModule or type(minimapModule.StartPerfCapture) ~= "function" then
            KT_PerfPrint("|cffFF4444[ktminimapperf]|r " .. LText("Minimap module not available."))
        return
    end

    local ok = minimapModule:StartPerfCapture(duration, function(snapshot)
        KT:_PrintMinimapPerfReport(snapshot)
    end)
    if not ok then
        KT_PerfPrint("|cffFFAA00[ktminimapperf]|r " .. LText("A capture is already in progress."))
        return
    end

    KT_PerfPrint("|cff00FF88[ktminimapperf]|r " .. string.format(LText("Measuring for %ss... (wait for the result)"), tostring(duration)))
end

SLASH_KTPERF1 = "/ktperf"
SlashCmdList["KTPERF"] = function(msg)
    local ok, err = pcall(KT_HandlePerfCommand, msg)
    if not ok then
        KT_PerfPrint("|cffFF4444[ktperf]|r " .. string.format(LText("Error: %s"), tostring(err)))
    end
end

SLASH_KTCDMSTATS1 = "/ktcdmstats"
SlashCmdList["KTCDMSTATS"] = function(msg)
    local ok, err = pcall(KT_HandleCDMStatsCommand, msg)
    if not ok then
        KT_PerfPrint("|cffFF4444[ktcdmstats]|r " .. string.format(LText("Error: %s"), tostring(err)))
    end
end

SLASH_KTMINIMAPPERF1 = "/ktminimapperf"
SlashCmdList["KTMINIMAPPERF"] = function(msg)
    local ok, err = pcall(KT_HandleMinimapPerfCommand, msg)
    if not ok then
        KT_PerfPrint("|cffFF4444[ktminimapperf]|r " .. string.format(LText("Error: %s"), tostring(err)))
    end
end

local function InstallSafePvPObjectiveBanner()
    local frame = _G.PvPObjectiveBannerFrame
    if not frame or frame._ktSafePlayBannerInstalled then
        return
    end

    local original = frame.PlayBanner
    if type(original) ~= "function" then
        return
    end

    frame.PlayBanner = function(self, data, ...)
        EnsureRegionWidth(self.BG1, 340)
        EnsureRegionWidth(self.BG2, 340)
        EnsureRegionWidth(self.Icon, 64)
        EnsureRegionWidth(self.Icon2, 64)
        EnsureRegionWidth(self.Icon3, 64)

        local ok = pcall(original, self, data, ...)
        if ok then
            return
        end

        local titleText = type(data) == "table" and data.name or ""
        local bonusText = type(data) == "table" and (data.description or "") or ""

        if self.Anim and self.Anim.Stop then
            pcall(self.Anim.Stop, self.Anim)
        end
        if self.Title and self.Title.SetText then
            pcall(self.Title.SetText, self.Title, titleText)
        end
        if self.TitleFlash and self.TitleFlash.SetText then
            pcall(self.TitleFlash.SetText, self.TitleFlash, titleText)
        end
        if self.BonusLabel and self.BonusLabel.SetText then
            pcall(self.BonusLabel.SetText, self.BonusLabel, bonusText)
        end
        if self.BG1 and self.BG1.Show then
            pcall(self.BG1.Show, self.BG1)
        end
        if self.BG2 and self.BG2.Show then
            pcall(self.BG2.Show, self.BG2)
        end
        if self.Show then
            pcall(self.Show, self)
        end
        if self.Title and self.Title.Show then
            pcall(self.Title.Show, self.Title)
        end
        if self.BonusLabel and self.BonusLabel.Show then
            pcall(self.BonusLabel.Show, self.BonusLabel)
        end

        if C_Timer and C_Timer.After and self.Hide then
            C_Timer.After(4, function()
                if self and self.Hide then
                    pcall(self.Hide, self)
                end
            end)
        end
    end

    frame._ktSafePlayBannerInstalled = true
end

local function EnsureSafePvPBannerHook()
    if IsAddOnLoaded and IsAddOnLoaded("Blizzard_PVPUI") then
        InstallSafePvPObjectiveBanner()
        if not (_G.PvPObjectiveBannerFrame and _G.PvPObjectiveBannerFrame._ktSafePlayBannerInstalled) and C_Timer and not KT._pvpBannerInstallTicker then
            KT._pvpBannerInstallTicker = C_Timer.NewTicker(0.5, function()
                InstallSafePvPObjectiveBanner()
                if _G.PvPObjectiveBannerFrame and _G.PvPObjectiveBannerFrame._ktSafePlayBannerInstalled then
                    if KT._pvpBannerInstallTicker and KT._pvpBannerInstallTicker.Cancel then
                        KT._pvpBannerInstallTicker:Cancel()
                    end
                    KT._pvpBannerInstallTicker = nil
                end
            end, 20)
        end
        return
    end

    if KT._pvpBannerLoadWatcher then
        return
    end

    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:SetScript("OnEvent", function(_, _, addon)
        if addon == "Blizzard_PVPUI" then
            InstallSafePvPObjectiveBanner()
            if not (_G.PvPObjectiveBannerFrame and _G.PvPObjectiveBannerFrame._ktSafePlayBannerInstalled) and C_Timer and not KT._pvpBannerInstallTicker then
                KT._pvpBannerInstallTicker = C_Timer.NewTicker(0.5, function()
                    InstallSafePvPObjectiveBanner()
                    if _G.PvPObjectiveBannerFrame and _G.PvPObjectiveBannerFrame._ktSafePlayBannerInstalled then
                        if KT._pvpBannerInstallTicker and KT._pvpBannerInstallTicker.Cancel then
                            KT._pvpBannerInstallTicker:Cancel()
                        end
                        KT._pvpBannerInstallTicker = nil
                    end
                end, 20)
            end
            watcher:UnregisterEvent("ADDON_LOADED")
            KT._pvpBannerLoadWatcher = nil
        end
    end)
    KT._pvpBannerLoadWatcher = watcher
end

local function PerformFullKullThranUIReset()
    -- The Profiles page can undo a reset.
    local profiles = KT:GetModule("Profiles", true)
    if profiles and profiles.SaveRestorePoint then profiles:SaveRestorePoint("Reset") end
    -- The profile's identity survives the reset: its typed name (Forever long
    -- names) and its flavor stamp, neither of them a setting.
    local fullName, flavorMeta = KT.db.profile._fullName, KT.db.profile._flavorMeta
    KT.db:ResetProfile()
    KT.db.profile._fullName = fullName
    KT.db.profile._flavorMeta = flavorMeta
    if ns.ResetNameplatesDB then
        ns.ResetNameplatesDB()
    end
    if ns.ProfileData and ns.ProfileData.Layouts and ns.Handlers and ns.Handlers.Layout then
        local _, height = GetPhysicalScreenSize()
        local layout = height >= 2160 and "4K" or height >= 1440 and "2K" or "1080p"
        if ns.ProfileData.Layouts[layout] then
            ns.Handlers.Layout(KT.db:GetCurrentProfile(), ns.ProfileData.Layouts[layout])
        end
    end
    -- A reset hands the scale back to the game, like a fresh install.
    KT.db.profile.uiScale = nil
    KT.db.profile.autoResolutionScale = true
    KT.db.profile.useBlizzardUIScale = false
    KT.db.profile.uiScaleInitialized = false
    KT.db.profile.uiScaleUserSet = false
    KT.db.profile.uiScaleOwnershipMigrated = true
    if KT.db and KT.db.profile then
        KT.db.profile.installer = KT.db.profile.installer or {}
        KT.db.profile.installer.showOnLogin = true
        KT.db.profile.installer.step = 1
        KT.db.profile.installer.dontShowAgain = nil
        KT.db.profile.installer.lastVersion = nil
    end
    ReloadUI()
end

function KT:SanitizeEditModeFramesDB(framesDB)
    if type(framesDB) ~= "table" then
        return framesDB
    end

    local blockedKeys = {
        "minimap",
        "Minimap",
        "MinimapCluster",
        "KT_MinimapHolder_Main",
        "DamageMeter",
        "Blizzard_DamageMeter",
        "DamageMeterFrame",
        "DamageMeterViewer",
        "DamageMeterSessionWindow",
        "DamageMeterSessionWindow1",
        "DamageMeterSessionWindow2",
    }

    for i = 1, #blockedKeys do
        framesDB[blockedKeys[i]] = nil
    end

    for key in pairs(framesDB) do
        if type(key) == "number" then
            framesDB[key] = nil
        end
    end

    return framesDB
end

function KT:IsManagedMinimapKey(key)
    return key == "minimap"
        or key == "Minimap"
        or key == "MinimapCluster"
        or key == "KT_MinimapHolder_Main"
end

local SENSITIVE_BLIZZARD_PROFILE_KEYS = {
    "DamageMeter",
    "Blizzard_DamageMeter",
    "DamageMeterFrame",
    "DamageMeterViewer",
    "DamageMeterSessionWindow",
    "DamageMeterSessionWindow1",
    "DamageMeterSessionWindow2",
}

local function ClearSensitiveBlizzardKeys(container)
    if type(container) ~= "table" then
        return false
    end

    local changed = false
    for i = 1, #SENSITIVE_BLIZZARD_PROFILE_KEYS do
        local key = SENSITIVE_BLIZZARD_PROFILE_KEYS[i]
        if container[key] ~= nil then
            container[key] = nil
            changed = true
        end
    end
    return changed
end

function KT:SanitizeLegacyMinimapData(profileDB)
    if type(profileDB) ~= "table" then
        return false
    end

    local changed = false

    if type(profileDB.editMode) == "table" then
        local framesDB = profileDB.editMode.frames
        if type(framesDB) == "table" then
            for _, key in ipairs({
                "minimap",
                "Minimap",
                "MinimapCluster",
                "KT_MinimapHolder_Main",
                "DamageMeter",
                "Blizzard_DamageMeter",
                "DamageMeterFrame",
                "DamageMeterViewer",
                "DamageMeterSessionWindow",
                "DamageMeterSessionWindow1",
                "DamageMeterSessionWindow2",
            }) do
                if framesDB[key] ~= nil then
                    framesDB[key] = nil
                    changed = true
                end
            end

            for key in pairs(framesDB) do
                if type(key) == "number" then
                    framesDB[key] = nil
                    changed = true
                end
            end
        end
    end

    local movers = profileDB.movers
    if type(movers) == "table" then
        for _, key in ipairs({
            "minimap",
            "Minimap",
            "MinimapCluster",
            "KT_MinimapHolder_Main",
            "DamageMeter",
            "Blizzard_DamageMeter",
            "DamageMeterFrame",
            "DamageMeterViewer",
            "DamageMeterSessionWindow",
            "DamageMeterSessionWindow1",
            "DamageMeterSessionWindow2",
        }) do
            if movers[key] ~= nil then
                movers[key] = nil
                changed = true
            end
        end
    end

    if type(profileDB.skin) == "table" and type(profileDB.skin.blizzard) == "table" then
        if profileDB.skin.blizzard.damagemeter ~= false then
            profileDB.skin.blizzard.damagemeter = false
            changed = true
        end
    end

    for _, moveKey in ipairs({ "kuiMove", "blizzMove", "BlizzMove", "KUIMove" }) do
        local moveDB = profileDB[moveKey]
        if type(moveDB) == "table" then
            if type(moveDB.points) == "table" and ClearSensitiveBlizzardKeys(moveDB.points) then
                changed = true
            end
            if type(moveDB.scales) == "table" and ClearSensitiveBlizzardKeys(moveDB.scales) then
                changed = true
            end
            if type(moveDB.disabledFrames) == "table" then
                for _, addOnName in ipairs({ "KullThranUI", "Blizzard_DamageMeter" }) do
                    if type(moveDB.disabledFrames[addOnName]) ~= "table" then
                        moveDB.disabledFrames[addOnName] = {}
                    end
                    for i = 1, #SENSITIVE_BLIZZARD_PROFILE_KEYS do
                        local key = SENSITIVE_BLIZZARD_PROFILE_KEYS[i]
                        if moveDB.disabledFrames[addOnName][key] ~= true then
                            moveDB.disabledFrames[addOnName][key] = true
                            changed = true
                        end
                    end
                end
            end
            if type(moveDB.enabledFrames) == "table" then
                for _, addOnName in ipairs({ "KullThranUI", "Blizzard_DamageMeter" }) do
                    if type(moveDB.enabledFrames[addOnName]) == "table" and ClearSensitiveBlizzardKeys(moveDB.enabledFrames[addOnName]) then
                        changed = true
                    end
                end
            end
        end
    end

    return changed
end

function KT:SanitizeAllProfilesMinimapData()
    if not self.db then
        return false
    end

    local changed = false
    local sv = self.db.sv
    local profiles = sv and sv.profiles

    if type(profiles) == "table" then
        for _, profileDB in pairs(profiles) do
            if self:SanitizeLegacyMinimapData(profileDB) then
                changed = true
            end
        end
    end

    if self.db.profile and self:SanitizeLegacyMinimapData(self.db.profile) then
        changed = true
    end

    return changed
end

local function CaptureFrameAnchorSnapshot(frame)
    if not (frame and frame.GetPoint) then
        return nil
    end

    local point, relativeTo, relativePoint, x, y = frame:GetPoint()
    if not point then
        return nil
    end

    return {
        point = point,
        relativeTo = relativeTo,
        relativePoint = relativePoint or point,
        x = x or 0,
        y = y or 0,
        scale = frame.GetScale and frame:GetScale() or nil,
    }
end

function KT:CaptureManagedPositions()
    self._uiHiddenManagedPositions = self._uiHiddenManagedPositions or {
        bars = {},
        elements = {},
    }

    local snapshot = self._uiHiddenManagedPositions
    wipe(snapshot.bars)
    wipe(snapshot.elements)

    if self.bars then
        for index, bar in ipairs(self.bars) do
            if bar and bar.header then
                snapshot.bars[index] = CaptureFrameAnchorSnapshot(bar.header)
            end
        end
    end

    if not self.UnlockElements then
        return
    end

    for key, def in pairs(self.UnlockElements) do
        if not self:IsManagedMinimapKey(key) and type(def) == "table" and type(def.getFrame) == "function" then
            local okFrame, frame = pcall(def.getFrame, key)
            if okFrame and frame then
                snapshot.elements[key] = CaptureFrameAnchorSnapshot(frame)
            end
        end
    end
end

function KT:RestoreManagedPositions()
    if InCombatLockdown and InCombatLockdown() then
        self._pendingManagedPositionRestore = true
        if not self._managedPositionRestoreFrame then
            local frame = CreateFrame("Frame")
            frame:SetScript("OnEvent", function(f, event)
                if event ~= "PLAYER_REGEN_ENABLED" then
                    return
                end

                if KT and KT._pendingManagedPositionRestore and KT.RestoreManagedPositions then
                    KT._pendingManagedPositionRestore = nil
                    KT:RestoreManagedPositions()
                end

                if not (KT and KT._pendingManagedPositionRestore) then
                    f:UnregisterEvent("PLAYER_REGEN_ENABLED")
                end
            end)
            self._managedPositionRestoreFrame = frame
        end
        self._managedPositionRestoreFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end

    if self.bars then
        for index, bar in ipairs(self.bars) do
            if bar and bar.header then
                local snapshot = self._uiHiddenManagedPositions and self._uiHiddenManagedPositions.bars and self._uiHiddenManagedPositions.bars[index]
                if snapshot then
                    if snapshot.scale and bar.header.SetScale then
                        pcall(bar.header.SetScale, bar.header, snapshot.scale)
                    end
                    pcall(bar.header.ClearAllPoints, bar.header)
                    pcall(
                        bar.header.SetPoint,
                        bar.header,
                        snapshot.point or "TOPLEFT",
                        snapshot.relativeTo or _G.UIParent,
                        snapshot.relativePoint or snapshot.point or "TOPLEFT",
                        snapshot.x or 0,
                        snapshot.y or 0
                    )
                elseif type(bar.LoadPosition) == "function" then
                    pcall(bar.LoadPosition, bar)
                end
            end
        end
    end

    local kuiMove = self.GetModule and self:GetModule("KUIMove", true)
    if kuiMove and kuiMove.FrameData and kuiMove.AddToSetFramePointsQueue then
        for frame, frameData in pairs(kuiMove.FrameData) do
            local storage = frameData and frameData.storage
            local points = storage and storage.points
            local dragPoints = points and points.dragPoints
            if
                frame
                and storage
                and not storage.disabled
                and points
                and points.dragged
                and dragPoints
                and not (frameData.IgnoreSavedPositionWhenMaximized and frame.isMaximized)
            then
                if kuiMove.SetupPointStorage then
                    pcall(kuiMove.SetupPointStorage, kuiMove, frame)
                end
                pcall(kuiMove.AddToSetFramePointsQueue, kuiMove, frame, dragPoints)
            end
        end
    end

    if not self.UnlockElements then
        return
    end

    for key, def in pairs(self.UnlockElements) do
        if not self:IsManagedMinimapKey(key) and type(def) == "table" then
            local snapshot = self._uiHiddenManagedPositions and self._uiHiddenManagedPositions.elements and self._uiHiddenManagedPositions.elements[key]
            if snapshot and type(def.getFrame) == "function" then
                local okFrame, frame = pcall(def.getFrame, key)
                if okFrame and frame then
                    if snapshot.scale and frame.SetScale then
                        pcall(frame.SetScale, frame, snapshot.scale)
                    end
                    if frame.ClearAllPoints and frame.SetPoint then
                        pcall(frame.ClearAllPoints, frame)
                        pcall(
                            frame.SetPoint,
                            frame,
                            snapshot.point or "TOPLEFT",
                            snapshot.relativeTo or _G.UIParent,
                            snapshot.relativePoint or snapshot.point or "TOPLEFT",
                            snapshot.x or 0,
                            snapshot.y or 0
                        )
                    end
                end
            elseif type(def.applyPosition) == "function" then
                pcall(def.applyPosition, key)
            elseif type(def.loadPosition) == "function" and type(def.getFrame) == "function" then
                local okPos, pos = pcall(def.loadPosition, key)
                local okFrame, frame = pcall(def.getFrame, key)
                if okPos and okFrame and frame and pos and pos.point then
                    if pos.scale and frame.SetScale then
                        pcall(frame.SetScale, frame, pos.scale)
                    end
                    if frame.ClearAllPoints and frame.SetPoint then
                        pcall(frame.ClearAllPoints, frame)
                        pcall(
                            frame.SetPoint,
                            frame,
                            pos.point or "TOPLEFT",
                            pos.relativeTo or _G.UIParent,
                            pos.relativePoint or pos.point or "TOPLEFT",
                            pos.x or 0,
                            pos.y or 0
                        )
                    end
                end
            end
        end
    end
end

function KT:ScheduleManagedPositionRestore(delay)
    local waitTime = tonumber(delay) or 0
    if waitTime <= 0 then
        self:RestoreManagedPositions()
        return
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(waitTime, function()
            if KT and KT.RestoreManagedPositions then
                KT:RestoreManagedPositions()
            end
        end)
        return
    end

    self:RestoreManagedPositions()
end

function KT:RunOptionalModuleLayoutRecovery()
    if not (self and self.GetModule) then
        return
    end

    local chatMod = self:GetModule("Chat", true)
    if chatMod then
        if chatMod.QueueWorldLayoutRecovery then
            pcall(chatMod.QueueWorldLayoutRecovery, chatMod)
        elseif chatMod.RecoverChatLayoutAfterWorldChange then
            pcall(chatMod.RecoverChatLayoutAfterWorldChange, chatMod)
        elseif chatMod.AttachBlizzardEditBox then
            pcall(chatMod.AttachBlizzardEditBox, chatMod)
        end
    end

    local auraMod = self:GetModule("BuffsAndDebuffs", true)
    if auraMod then
        if auraMod.ScheduleScan then
            pcall(auraMod.ScheduleScan, auraMod, 0)
        elseif auraMod.HandleImmediateRefresh then
            pcall(auraMod.HandleImmediateRefresh, auraMod)
        elseif auraMod.UpdateAll then
            pcall(auraMod.UpdateAll, auraMod)
        end
    end
end

function KT:QueueOptionalModuleRecoveryBurst(delays)
    local recoveryDelays = delays or { 0, 0.1, 0.3, 0.8 }
    for i = 1, #recoveryDelays do
        local waitTime = tonumber(recoveryDelays[i]) or 0
        if waitTime <= 0 then
            self:RunOptionalModuleLayoutRecovery()
        elseif C_Timer and C_Timer.After then
            C_Timer.After(waitTime, function()
                if KT and KT.RunOptionalModuleLayoutRecovery then
                    KT:RunOptionalModuleLayoutRecovery()
                end
            end)
        end
    end
end

function KT:HookOptionalModuleLayoutRecovery()
    if self._optionalModuleRecoveryHooked then
        return
    end

    self._optionalModuleRecoveryHooked = true

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("ADDON_LOADED")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    frame:SetScript("OnEvent", function(_, event, arg1)
        if not (KT and KT.QueueOptionalModuleRecoveryBurst) then
            return
        end

        if event == "ADDON_LOADED" then
            if arg1 == "KullThranUI_Chat" or arg1 == "KullThranUI_BuffsAndDebuffs" then
                KT:QueueOptionalModuleRecoveryBurst()
            end
            return
        end

        if event == "EDIT_MODE_LAYOUTS_UPDATED" then
            KT:QueueOptionalModuleRecoveryBurst({ 0, 0.1, 0.3, 0.8, 1.2 })
            return
        end

        KT:QueueOptionalModuleRecoveryBurst({ 0, 0.1, 0.3, 0.8 })
    end)
    self._optionalModuleRecoveryFrame = frame

    local function hookEditModeManager()
        if KT and KT._optionalModuleEditModeHooked then
            return
        end

        local manager = _G.EditModeManagerFrame
        if not (manager and manager.HookScript) then
            if C_Timer and C_Timer.After then
                C_Timer.After(1, hookEditModeManager)
            end
            return
        end

        KT._optionalModuleEditModeHooked = true
        manager:HookScript("OnHide", function()
            if KT and KT.QueueOptionalModuleRecoveryBurst then
                KT:QueueOptionalModuleRecoveryBurst({ 0, 0.05, 0.15, 0.35, 0.8, 1.2 })
            end
        end)
    end

    hookEditModeManager()
end

function KT:HookUIParentRestore()
    local parent = _G.UIParent
    if self._uiParentRestoreHooked or not (parent and parent.HookScript) then
        return
    end

    self._uiParentRestoreHooked = true
    parent:HookScript("OnHide", function()
        if KT and KT.CaptureManagedPositions then
            KT:CaptureManagedPositions()
        end
    end)
    parent:HookScript("OnShow", function()
        if KT and KT.ScheduleManagedPositionRestore then
            KT:ScheduleManagedPositionRestore(0)
            KT:ScheduleManagedPositionRestore(0.1)
            KT:ScheduleManagedPositionRestore(0.3)
        end
        if KT and KT.QueueOptionalModuleRecoveryBurst then
            KT:QueueOptionalModuleRecoveryBurst({ 0, 0.1, 0.3, 0.8 })
        end
    end)
end

-- ============================================================================
-- 1. ON INITIALIZE
-- ============================================================================
function KT:PrintStartupMessages()
    local version = KT.VERSION or "6.0.8"
    local updateAvailable = false
    local latestVersion = KT.GetLatestArchivedChangelogVersion and KT:GetLatestArchivedChangelogVersion()
    if latestVersion and KT.CompareVersions then
        updateAvailable = KT.CompareVersions(version, latestVersion) < 0
    end

    local L = self:GetLocale() or {}
    local welcomeKey = updateAvailable
        and [[Welcome to KullThranUI version %s, an update is available.]]
        or [[Welcome to KullThranUI version %s, you have the latest version installed!]]
    local discordKey = [[To keep up with the latest KUI news, join our Discord: %s.]]
    local discordUrl = 'https://discord.gg/cqAVWpeVvd'
    local white = '|cffffffff'
    local crimson = '|cffdc143c'
    local discordBlue = '|cff5865f2'

    local function ColorBrandNames(text)
        text = tostring(text or '')
        text = text:gsub('KullThranUI', crimson .. 'KullThranUI' .. white)
        text = text:gsub('KUI', crimson .. 'KUI' .. white)
        return white .. text .. '|r'
    end

    local welcomeText = string.format(L[welcomeKey] or welcomeKey, version)
    local discordLink = discordBlue .. discordUrl .. white
    local discordText = string.format(L[discordKey] or discordKey, discordLink)

    self:Print(ColorBrandNames(welcomeText))
    self:Print(ColorBrandNames(discordText))
end

local classCacheWatcher = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "NAME_PLATE_UNIT_ADDED", "ARENA_OPPONENT_UPDATE" }) do
    classCacheWatcher:RegisterEvent(event)
end
classCacheWatcher:RegisterEvent('ARENA_PREP_OPPONENT_SPECIALIZATIONS')
classCacheWatcher:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" or event == "ARENA_OPPONENT_UPDATE" then
        if unit then pcall(KT.SafeUnitClass, unit) end
        return
    end
    pcall(KT.SafeUnitClass, "player")
    for i = 1, 5 do
        pcall(KT.SafeUnitClass, "party" .. i)
        pcall(KT.SafeUnitClass, "arena" .. i)
    end
end)

function KT:InitializeCore()
    local L = self:GetLocale() or {}
    local function LText(text)
        return L[text] or text
    end

    -- 1. Generar defaults (definidos en Config.lua)
    local defaults = self.GenerateDefaults and self:GenerateDefaults()
                     or { profile = {} }

    -- 2. Crear base de datos
    -- Existing characters keep the profile recorded in profileKeys. New
    -- characters must start on their own profile so first-run defaults (most
    -- importantly installer.showOnLogin) are not inherited from "Default".
    local hadSavedData = type(_G.KullThranDB) == "table"
    self.db = LibStub("AceDB-3.0"):New("KullThranDB", defaults)
    -- 6.1.6 data reset: data saved by an earlier version gets a one-time,
    -- optional offer to start clean. The installer waits for the answer.
    if self.CheckVersionDataReset then
        pcall(self.CheckVersionDataReset, self, hadSavedData)
    end
    if self.db and self.db.profile then
        self.db.profile.editMode = self.db.profile.editMode or {}
        self.db.profile.editMode.frames = self:SanitizeEditModeFramesDB(self.db.profile.editMode.frames or {})
    end
    self:SanitizeAllProfilesMinimapData()
    if self.SanitizeLegacyCooldownManagerBorders then
        self:SanitizeLegacyCooldownManagerBorders()
    end
    if self.NormalizeStyleState then
        self:NormalizeStyleState()
    end
    if self.RefreshStylePalette then
        self:RefreshStylePalette()
    end

    C_Timer.After(0, function()
        KT_TryLoadStartupAddon("KullThranUI_Chat")
        KT_InstallWhisperTargetGuard()
    end)

    EnsureSafePvPBannerHook()
    self:HookUIParentRestore()
    self:HookOptionalModuleLayoutRecovery()

    -- 3. Escala de UI
    self:ApplyUIScale()
    C_Timer.After(0, function() if KT and KT.ApplyUIScale then KT:ApplyUIScale() end end)
    C_Timer.After(0.5, function() if KT and KT.ApplyUIScale then KT:ApplyUIScale() end end)
    C_Timer.After(2.0, function() if KT and KT.ApplyUIScale then KT:ApplyUIScale() end end)

    -- 4. Diálogos estáticos
    StaticPopupDialogs["KULLTHRANUI_RELOAD"] = {
        text    = LText("KullThranUI: Reload the UI to apply the changes."),
        button1 = LText("Reload UI"),
        button2 = LText("Later"),
        OnAccept = function() ReloadUI() end,
        timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
    }

    StaticPopupDialogs["KULLTHRANUI_RESET_CONFIRM"] = {
        text    = LText("|cffFF4444Warning:|r This will restore all KullThranUI settings to their defaults and reload the UI."),
        button1 = LText("Continue"),
        button2 = LText("Cancel"),
        OnAccept = function()
            StaticPopup_Show("KULLTHRANUI_RESET_CONFIRM_FINAL")
        end,
        timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
    }

    StaticPopupDialogs["KULLTHRANUI_RESET_CONFIRM_FINAL"] = {
        text    = LText("|cffFF2222Final confirmation:|r Your KullThranUI profile will be fully reset, the installer will reopen, and the UI will reload. This action cannot be undone."),
        button1 = LText("Reset Now"),
        button2 = LText("Cancel"),
        OnAccept = PerformFullKullThranUIReset,
        timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
    }
    -- 5. Comandos de chat
    self:RegisterChatCommand("kt",        "ToggleConfig")
    self:RegisterChatCommand("kui",       "ToggleConfig")
    self:RegisterChatCommand("installer", "OpenInstaller")
    self:RegisterChatCommand("ins", "OpenInstaller")
    self:RegisterChatCommand("installers", "OpenInstaller")

    -- Direct slash aliases: keep these available even if another addon
    -- changes AceConsole's command table after the core initializes.
    SLASH_KULLTHRANUIINSTALLER1 = "/installer"
    SLASH_KULLTHRANUIINSTALLER2 = "/ins"
    SLASH_KULLTHRANUIINSTALLER3 = "/installers"
    SlashCmdList["KULLTHRANUIINSTALLER"] = function()
        KT:OpenInstaller()
    end
    self:RegisterChatCommand("ktcpu", function(args)
        KT:_HandleCPUCommand(args)
    end)

    -- 6. Comandos estándar de debug
    self:RegisterChatCommand("ktdebug", function()
        self:Print("DB: " .. (self.db and "|cff00FF00OK|r" or "|cffFF0000FAIL|r") ..
                   "  " .. string.format(LText("Profile: %s"), (self.db and self.db:GetCurrentProfile() or "n/a")))
    end)

    self:RegisterChatCommand("ktdmdebug", function()
        local damageMeter = KT:GetModule("Enhancements", true)
        if damageMeter and damageMeter.DebugDamageMeter then
            damageMeter:DebugDamageMeter()
        else
            self:Print("|cff66ccff[ktdmdebug]|r " .. LText("Damage Meter module not available."))
        end
    end)
    self:RegisterChatCommand("ktframe", function()
        local frame
        if _G.GetMouseFoci then
            local ok, foci = pcall(_G.GetMouseFoci)
            if ok and (not _G.canaccessvalue or _G.canaccessvalue(foci)) and type(foci) == "table" then
                frame = foci[1]
                if _G.canaccessvalue and not _G.canaccessvalue(frame) then frame = nil end
            end
        else
            local ok, focus = pcall(_G.GetMouseFocus)
            if ok and (not _G.canaccessvalue or _G.canaccessvalue(focus)) then frame = focus end
        end
        if frame then
            local name = frame:GetName() or tostring(frame)
            self:Print("|cff00FFFF" .. LText("Frame:") .. "|r " .. name)
            self:Print(string.format(LText("Size: %dx%d"), math.floor(frame:GetWidth()), math.floor(frame:GetHeight())))
        else
            self:Print(LText("No frame under mouse."))
        end
    end)

    self:RegisterChatCommand("ktbaddebug", function()
        local function frameName(frame)
            if not frame then
                return "nil"
            end
            return (frame.GetDebugName and frame:GetDebugName())
                or (frame.GetName and frame:GetName())
                or tostring(frame)
        end

        local badLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("KullThranUI_BuffsAndDebuffs")) or false
        local mod = KT.GetModule and KT:GetModule("BuffsAndDebuffs", true)
        local buffContainer = _G.BuffFrame and _G.BuffFrame.AuraContainer
        local debuffContainer = _G.DebuffFrame and _G.DebuffFrame.AuraContainer

        KT:Print("|cff66ccff[ktbaddebug]|r addonLoaded=" .. tostring(badLoaded)
            .. " module=" .. tostring(mod ~= nil)
            .. " buffContainer=" .. frameName(buffContainer)
            .. " debuffContainer=" .. frameName(debuffContainer))

        if debuffContainer and debuffContainer.GetNumChildren then
            KT:Print("|cff66ccff[ktbaddebug]|r debuffChildren=" .. tostring(debuffContainer:GetNumChildren())
                .. " shown=" .. tostring(debuffContainer.IsShown and debuffContainer:IsShown()))
        elseif _G.DebuffFrame then
            KT:Print("|cff66ccff[ktbaddebug]|r DebuffFrame=" .. frameName(_G.DebuffFrame)
                .. " shown=" .. tostring(_G.DebuffFrame.IsShown and _G.DebuffFrame:IsShown()))
        else
            KT:Print("|cff66ccff[ktbaddebug]|r DebuffFrame=nil")
        end

        if mod and mod.RunAuraDebugSnapshots then
            mod:RunAuraDebugSnapshots()
        else
            KT:Print("|cff66ccff[ktbaddebug]|r " .. LText("BuffsAndDebuffs module debug not available."))
        end
    end)

    -- -----------------------------------------------------------------------
    -- Rendimiento [segundos]
    -- Lee ns._perf que el módulo CDM popula con debugprofilestart/stop.
    -- -----------------------------------------------------------------------
    self:RegisterChatCommand("ktperf", function(args)
        local perf = ns._perf
        if not perf then
            KT_PerfPrint("|cffFF4444[ktperf]|r " .. LText("ns._perf not found. Is KUICooldownManager loaded?"))
            return
        end
        if perf.capturing then
            KT_PerfPrint("|cffFFAA00[ktperf]|r " .. LText("Capture in progress, wait for it to finish."))
            return
        end
        local duration = math.max(1, math.min(tonumber(args) or 5, 60))
        perf.tickCount    = 0
        perf.totalMs      = 0
        perf.peakMs       = 0
        perf.bars         = {}
        perf.phases       = {}
        perf.phasePeaks   = {}
        perf.events       = {}
        perf.dirtyReasons = {}
        perf.skippedTicks = 0
        perf.lastTick     = {}
        perf.captureStart = GetTime()
        perf.captureDur   = duration
        perf.onDone       = function() KT:_PrintPerfReport(perf, duration) end
        perf.capturing    = true
        KT_PerfPrint("|cff00FF88[ktperf]|r " .. string.format(LText("Measuring for %ss... (wait for the result)"), tostring(duration)))
    end)

    -- -----------------------------------------------------------------------
    -- Estado de cada barra CDM
    -- -----------------------------------------------------------------------
    self:RegisterChatCommand("ktcdmstats", function()
        KT:_PrintCDMStats()
    end)

    self:RegisterChatCommand("ktminimapperf", function(args)
        local duration = math.max(1, math.min(tonumber(args) or 5, 60))
        local minimapModule = KT_GetMinimapModule()
        if not minimapModule or type(minimapModule.StartPerfCapture) ~= "function" then
            KT_PerfPrint("|cffFF4444[ktminimapperf]|r " .. LText("Minimap module not available."))
            return
        end

        local ok = minimapModule:StartPerfCapture(duration, function(snapshot)
            KT:_PrintMinimapPerfReport(snapshot)
        end)
        if not ok then
            KT_PerfPrint("|cffFFAA00[ktminimapperf]|r " .. LText("A capture is already in progress."))
            return
        end

        KT_PerfPrint("|cff00FF88[ktminimapperf]|r " .. string.format(LText("Measuring for %ss... (wait for the result)"), tostring(duration)))
    end)

    -- 7. Mostrar instalador (primer login / update)
    self:MaybeAutoOpenInstaller()

    if not self._installerReopenWatcher then
        local watcher = CreateFrame('Frame')
        watcher:RegisterEvent('PLAYER_ENTERING_WORLD')
        watcher:SetScript('OnEvent', function(frame)
            frame:UnregisterEvent('PLAYER_ENTERING_WORLD')
            C_Timer.After(1, function()
                local pendingInstaller = self.db and self.db.profile and self.db.profile.installer
                local shouldAutoOpen = pendingInstaller and pendingInstaller.dontShowAgain ~= true
                    and (pendingInstaller.forceOpenForCharacter or pendingInstaller.showOnLogin ~= false)
                if pendingInstaller and (pendingInstaller.reopenOnReload or pendingInstaller.reopenStep
                    or pendingInstaller.resumeStep or shouldAutoOpen) then
                    self:OpenInstaller()
                end
            end)
        end)
        self._installerReopenWatcher = watcher
    end

    local version = KT.VERSION or "6.0.8"
    local accentR, accentG, accentB = self:GetStyleAccentRGB()
    local accentHex = string.format("%02x%02x%02x", accentR * 255, accentG * 255, accentB * 255)
    self:Print(string.format(LText("Welcome to |cff%sKullThranUI|r %s"), accentHex, tostring(version)))
end

-- KT:ApplyUIScale lives in Modules/Defaults/Defaults.lua.

-- ============================================================================
-- 3. WELCOME FRAME (Instalador)
-- ============================================================================
function KT:GetInstallerCharacterKey()
    local dbCharacterKey = self.db and self.db.keys and self.db.keys.char
    if type(dbCharacterKey) == "string" and dbCharacterKey ~= "" then
        return dbCharacterKey
    end

    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    if name and name ~= "" and realm and realm ~= "" then
        return name .. " - " .. realm
    end

    return UnitGUID and UnitGUID("player") or nil
end
function KT:MaybeAutoOpenInstaller()
    if self._installerProfileChoiceInProgress then return end
    if self._ktVersionResetPending then return end
    if not (self.db and self.db.profile) then return end

    local installerDb = self.db.profile.installer
    if type(installerDb) ~= "table" then
        installerDb = {}
        self.db.profile.installer = installerDb
    end

    -- isOpen describes the current UI session; it is not a persisted request
    -- to reopen after a reload. Also repair stale resume flags left by older
    -- versions when the user has explicitly disabled the Installer.
    if installerDb.dontShowAgain == true then
        installerDb.showOnLogin = false
        installerDb.reopenOnReload = nil
        installerDb.reopenStep = nil
        installerDb.resumeStep = nil
        installerDb.forceOpenForCharacter = nil
        installerDb.isOpen = false
    elseif not (installerDb.reopenOnReload or installerDb.reopenStep or installerDb.resumeStep) then
        installerDb.isOpen = false
    end

    local currentVersion = KT.VERSION or "6.0.8"
    local characterKey = self:GetInstallerCharacterKey()
    local legacyCharacterGUID = UnitGUID and UnitGUID("player")

    self.db.global = self.db.global or {}
    self.db.global.installerSeenByCharacter = self.db.global.installerSeenByCharacter or {}
    self.db.global.installerProfileChoicePendingByCharacter = self.db.global.installerProfileChoicePendingByCharacter or {}
    local installerSeen = self.db.global.installerSeenByCharacter
    local installerAlreadySeen
    if legacyCharacterGUID then
        installerAlreadySeen = installerSeen[legacyCharacterGUID]
    elseif characterKey then
        installerAlreadySeen = installerSeen[characterKey]
    end
    if characterKey and not installerAlreadySeen and installerDb.dontShowAgain ~= true then
        installerDb.showOnLogin = true
        installerDb.step = 1
        installerDb.forceOpenForCharacter = true
        self.db.global.installerProfileChoicePendingByCharacter[characterKey] = true
    elseif characterKey and installerDb.dontShowAgain ~= true
        and self.db.global.installerProfileChoicePendingByCharacter[characterKey] then
        -- The starting-profile choice was left open (logout on that step):
        -- ask again, or spec profiles stay blocked for this character.
        installerDb.showOnLogin = true
        installerDb.step = 1
        installerDb.forceOpenForCharacter = true
    elseif characterKey and installerDb.dontShowAgain == true then
        -- The installer will not open again: nothing can complete the choice.
        self.db.global.installerProfileChoicePendingByCharacter[characterKey] = nil
    end

    local function MaybeNotifyArchivedUpdate(version)
        local latestArchivedVersion = (KT.GetLatestArchivedChangelogVersion and KT:GetLatestArchivedChangelogVersion())
            or KT.CHANGELOG_LATEST_ARCHIVED_VERSION
        if type(latestArchivedVersion) ~= "string" or latestArchivedVersion == "" then
            installerDb.lastUpdateNoticeVersion = nil
            return
        end

        local compare = KT.CompareVersions and KT.CompareVersions(version, latestArchivedVersion)
        if type(compare) ~= "number" then
            installerDb.lastUpdateNoticeVersion = nil
            return
        end

        if false and compare < 0 then
            if installerDb.lastUpdateNoticeVersion ~= latestArchivedVersion then
                local L = KT:GetLocale() or {}
                local msg = L["A new KullThranUI version is available on Wago/CurseForge: %s. You are using %s."]
                    or "A new KullThranUI version is available on Wago/CurseForge: %s. You are using %s."
                local followup = L["Please update to get the latest fixes and features."]
                    or "Please update to get the latest fixes and features."
            end
        end
    end

    if installerDb.lastVersion ~= currentVersion then
        if installerDb.dontShowAgain ~= true then
            installerDb.showOnLogin = true
        end
        if not installerDb.reopenOnReload and not installerDb.reopenStep and not installerDb.resumeStep then
            installerDb.step = 1
        end
        installerDb.lastVersion = currentVersion
        self._loginPopupStep = 1
    end

    if installerDb.reopenOnReload or installerDb.reopenStep or installerDb.resumeStep then
        local pendingStep = tonumber(installerDb.reopenStep) or tonumber(installerDb.resumeStep)
        if pendingStep then
            installerDb.step = pendingStep
        end
    end
    if not self.ProcessLoginPopups then
        function self:ProcessLoginPopups(step)
            self._loginPopupStep = step or self._loginPopupStep or 1
            local instDb = self.db and self.db.profile and self.db.profile.installer
            if instDb and instDb.dontShowAgain ~= true
                and (instDb.reopenOnReload or instDb.reopenStep or instDb.resumeStep or instDb.forceOpenForCharacter) then
                self._loginPopupStep = 4
                if self.OpenInstaller then
                    self:OpenInstaller()
                end
                return
            end

            if self._loginPopupStep == 1 then
                -- Step 1: Conflict Detector
                self._loginPopupStep = 2
                local installer = self:GetModule("Installer", true)
                if installer and installer.CheckConflicts then
                    local conflicts = installer:CheckConflicts()
                    local cdb = self.db.profile.conflictDetector
                    local installerSuppressed = self.db.profile.installer
                        and self.db.profile.installer.dontShowAgain == true
                    if not installerSuppressed and conflicts and not (cdb and cdb.dontShowAgain) then
                        -- Show Conflict UI and wait
                        if installer.CreateInstallerWindow then
                            installer:CreateInstallerWindow(true)
                        end
                        return
                    end
                end
            end

            if self._loginPopupStep == 2 then
                -- Step 2: Changelog
                self._loginPopupStep = 3
                self.db.global = self.db.global or {}
                self.db.global.changelog = self.db.global.changelog or {}
                local changelogDb = self.db.global.changelog
                local currentVer = KT.VERSION or "0"
                local suppressed = self.IsChangelogPatchSuppressed
                    and self:IsChangelogPatchSuppressed(currentVer)
                if not suppressed then
                    -- Compatibility with databases written before version keys
                    -- were normalized and before the per-version dismissal map.
                    suppressed = changelogDb.lastAutoShownVersion == currentVer
                        or changelogDb.lastDismissedVersion == currentVer
                        or (type(changelogDb.dismissedVersions) == "table"
                            and changelogDb.dismissedVersions[currentVer] == true)
                end
                if not suppressed then
                    if self.ShowChangelogPopup then
                        local ok = pcall(self.ShowChangelogPopup, self, currentVer)
                        if ok then
                            return
                        end
                    end
                end
            end

            if self._loginPopupStep == 3 then
                -- Step 3: Installer
                self._loginPopupStep = 4
                local instDb = self.db and self.db.profile and self.db.profile.installer
                if instDb and instDb.dontShowAgain ~= true
                    and (instDb.showOnLogin or instDb.reopenOnReload or instDb.reopenStep or instDb.resumeStep or instDb.forceOpenForCharacter) then
                    if self.OpenInstaller then
                        self:OpenInstaller()
                    end
                end
            end
        end
    end

    installerDb.pendingChangelogVersion = nil
    installerDb.suppressChangelogAutoPopup = nil

    C_Timer.After(2, function()
        local pendingInstaller = self.db and self.db.profile and self.db.profile.installer
        if pendingInstaller and pendingInstaller.dontShowAgain ~= true
            and (pendingInstaller.reopenOnReload or pendingInstaller.reopenStep or pendingInstaller.resumeStep) then
            self:OpenInstaller()
            return
        end
        if KT and KT.ProcessLoginPopups then
            KT:ProcessLoginPopups()
        end
    end)

    -- Loading the optional Installer can finish after the first login pass.
    -- Retry while an explicit resume or a permitted automatic open is pending.
    C_Timer.After(5, function()
        local pendingInstaller = self.db and self.db.profile and self.db.profile.installer
        if not pendingInstaller then
            return
        end
        local shouldAutoOpen = pendingInstaller.dontShowAgain ~= true
            and (pendingInstaller.forceOpenForCharacter or pendingInstaller.showOnLogin ~= false)
        if not (pendingInstaller.reopenOnReload or pendingInstaller.reopenStep or pendingInstaller.resumeStep or shouldAutoOpen) then return end
        local installer = self:GetModule('Installer', true)
        if not installer or not installer.frame or not installer.frame.IsShown or not installer.frame:IsShown() then
            self:OpenInstaller()
        end
    end)
end
function KT:_KT_OnInstallerRegenEnabled()
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    self._ktInstallerRegenHooked = nil

    if self._ktPendingInstallerOpen then
        self._ktPendingInstallerOpen = nil
        self:OpenInstaller()
    end
end

function KT:OpenInstaller()
    if self._ktVersionResetPending then
        if self.ShowVersionDataResetPopup then self:ShowVersionDataResetPopup() end
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        self._ktPendingInstallerOpen = true
        if not self._ktInstallerRegenHooked then
            self._ktInstallerRegenHooked = true
            self:RegisterEvent("PLAYER_REGEN_ENABLED", "_KT_OnInstallerRegenEnabled")
        end
        return
    end

    local installerAddon = "KullThranUI_Installer"
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(installerAddon))
        or (IsAddOnLoaded and IsAddOnLoaded(installerAddon))

    if not loaded then
        local ok, reason
        if C_AddOns and C_AddOns.LoadAddOn then
            ok, reason = C_AddOns.LoadAddOn(installerAddon)
        elseif LoadAddOn then
            ok, reason = LoadAddOn(installerAddon)
        else
            ok, reason = false, "LoadAddOn unavailable"
        end

        if not ok then
            if self.Print then
                self:Print(string.format(LText("|cffFF4444Installer|r: could not be loaded (%s)."), tostring(reason)))
            end
            return
        end
    end

    local installerDb = self.db and self.db.profile and self.db.profile.installer
    local pendingStep = installerDb and (tonumber(installerDb.reopenStep) or tonumber(installerDb.resumeStep))
    if installerDb and pendingStep then
        installerDb.step = pendingStep
    end
    local installer = self:GetModule("Installer", true)
    if installer and installer.CreateInstallerWindow then
        installer:CreateInstallerWindow()

        local installerShown = installer.frame
            and installer.frame.IsShown
            and installer.frame:IsShown()
        if not installerShown then
            return
        end

        if self.db.profile and self.db.profile.installer then
            if pendingStep then
                self.db.profile.installer.step = pendingStep
            end
        end

        self.db.global = self.db.global or {}
        self.db.global.installerSeenByCharacter = self.db.global.installerSeenByCharacter or {}
        local characterKey = self:GetInstallerCharacterKey()
        local legacyCharacterGUID = UnitGUID and UnitGUID("player")
        if characterKey then
            self.db.global.installerSeenByCharacter[characterKey] = true
        end
        if legacyCharacterGUID then
            self.db.global.installerSeenByCharacter[legacyCharacterGUID] = true
        end
        if self.db.profile and self.db.profile.installer then
            self.db.profile.installer.forceOpenForCharacter = nil
        end
        return
    end

    if self.Print then
        self:Print(LText("|cffFF4444Installer|r: module not available after loading."))
    end
end

function KT:ShowWelcomeFrame()
    if KT.WelcomeFrame then
        local accentR, accentG, accentB = KT:GetStyleAccentRGB()
        if KT.WelcomeFrame._logoTex then
            KT.WelcomeFrame._logoTex:SetVertexColor(accentR, accentG, accentB, 1)
        end
        KT.WelcomeFrame:Show()
        return
    end

    local L = KT:GetLocale()
    local accentR, accentG, accentB = KT:GetStyleAccentRGB()

    local f = CreateFrame("Frame", "KullThranWelcome", UIParent)
    f:SetSize(800, 500)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop",  f.StopMovingOrSizing)
    f:SetClampedToScreen(true)

    KT:AddBackdrop(f, KT.BG_COLOR)
    KT:AddBorder(f, accentR, accentG, accentB, 0.7)

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(84, 84)
    logo:SetPoint("TOP", f, "TOP", 0, -60)
    logo:SetTexture("Interface\\AddOns\\KullThranUI\\Libraries\\KUITextures\\KUIBlanco.png")
    if logo.SetDesaturated then
        logo:SetDesaturated(true)
    end
    logo:SetVertexColor(accentR, accentG, accentB, 1)
    f._logoTex = logo

    local titleStr = (L["Welcome to"] or "Welcome to")
    local title    = f:CreateFontString(nil, "OVERLAY")
    title:SetFont(CurrentFontPath(), 28, "OUTLINE")
    title:SetPoint("TOP", logo, "BOTTOM", 0, -18)
    local brandText = string.format("|cff%02x%02x%02xKullThranUI|r", accentR * 255, accentG * 255, accentB * 255)
    title:SetText(titleStr .. " " .. brandText)
    title:SetTextColor(1, 1, 1, 1)

    local descText = L["Below a list of highly recommended addons will open to embed them\ninto the interface and avoid errors."]
                     or "A list of highly recommended addons will open below.\nAdd them to the interface to avoid errors."
    local desc = f:CreateFontString(nil, "OVERLAY")
    desc:SetFont(CurrentFontPath(), 14)
    desc:SetPoint("TOP", title, "BOTTOM", 0, -18)
    desc:SetText(descText)
    desc:SetTextColor(0.70, 0.70, 0.70, 1)
    desc:SetJustifyH("CENTER")

    local btnSkip = CreateFrame("Button", nil, f)
    btnSkip:SetSize(140, 38)
    btnSkip:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 40, 40)
    KT:AddBackdrop(btnSkip, 0.08, 0.08, 0.11, 1)
    KT:AddBorder(btnSkip, 0.4, 0.4, 0.4, 0.7)
    local skipLbl = btnSkip:CreateFontString(nil, "OVERLAY")
    skipLbl:SetFont(CurrentFontPath(), 12, "OUTLINE")
    skipLbl:SetText(LText("Skip Install"))
    skipLbl:SetTextColor(0.75, 0.75, 0.75, 1)
    skipLbl:SetAllPoints(); skipLbl:SetJustifyH("CENTER"); skipLbl:SetJustifyV("MIDDLE")
    btnSkip:SetScript("OnClick", function()
        f:Hide()
        if KT.db then KT.db.profile.installer.showOnLogin = false end
    end)
    btnSkip:SetScript("OnEnter", function(s) KT:AddBorder(s, 0.7, 0.7, 0.7, 1) end)
    btnSkip:SetScript("OnLeave", function(s) KT:AddBorder(s, 0.4, 0.4, 0.4, 0.7) end)

    local btnNext = CreateFrame("Button", nil, f)
    btnNext:SetSize(160, 38)
    btnNext:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -40, 40)
    KT:AddBackdrop(btnNext, 0.08, 0.08, 0.11, 1)
    KT:AddBorder(btnNext, accentR, accentG, accentB, 0.8)
    local nextLbl = btnNext:CreateFontString(nil, "OVERLAY")
    nextLbl:SetFont(CurrentFontPath(), 12, "OUTLINE")
    nextLbl:SetText(L["Next Step"] or LText("Configure KullThranUI"))
    nextLbl:SetTextColor(1, 1, 1, 1)
    nextLbl:SetAllPoints(); nextLbl:SetJustifyH("CENTER"); nextLbl:SetJustifyV("MIDDLE")
    btnNext:SetScript("OnClick", function()
        f:Hide()
        if KT.db then KT.db.profile.installer.showOnLogin = false end
        KT:ToggleConfig()
    end)
    btnNext:SetScript("OnEnter", function(s) KT:AddBorder(s, accentR, accentG, accentB, 1) end)
    btnNext:SetScript("OnLeave", function(s) KT:AddBorder(s, accentR, accentG, accentB, 0.8) end)

    KT.WelcomeFrame = f
end

-- ============================================================================
-- 4. PERF REPORT  (llamado por ns._perf.onDone desde el módulo CDM)
-- ============================================================================
function KT:_PrintPerfReport(perf, duration)
    self = { Print = function(_, ...) KT_PerfPrint(...) end }
    local cdmNs = KT_GetCDMNamespace()
    local function c(hex, txt) return "|cff" .. hex .. txt .. "|r" end
    local sep = c("555555", "--------------------------------------")

    self:Print(sep)
    self:Print(c("00FF88", "[ktperf] " .. string.format(LText("Result %ss"), tostring(duration))))
    self:Print(sep)

    if perf.tickCount == 0 then
        self:Print(c("FF4444", LText("No ticks captured. Is the CDM module enabled?")))
        return
    end

    local avgMs  = perf.totalMs / perf.tickCount
    local tickHz = perf.tickCount / duration
    local cpuPct = (perf.totalMs / (duration * 1000)) * 100
    local cpuCol = cpuPct > 2 and "FF4444" or cpuPct > 0.5 and "FFAA00" or "00FF88"
    local skipped = tonumber(perf.skippedTicks) or 0

    self:Print(string.format(LText("%s  ticks: %d  (%.1f/s)"),
        c("FFCC00", LText("CDM tick")), perf.tickCount, tickHz))
    self:Print("  " .. string.format(LText("avg %.4f ms  |  peak %s  |  total %.1f ms"),
        avgMs,
        c("FF8800", string.format("%.4f ms", perf.peakMs)),
        perf.totalMs))
    self:Print(string.format("  %s %d",
        c("888888", LText("Skipped ticks:")), skipped))
    self:Print("  " .. string.format(LText("%s %s  (of the addon total)"),
        c("FFCC00", LText("Estimated CDM CPU:")),
        c(cpuCol, string.format("%.3f%%", cpuPct))))
    if perf.lastTick and next(perf.lastTick) then
        self:Print("  " .. string.format(LText("%s bars=%d  icons=%d/%d  mouse-track=%d  skipped=%s"),
            c("888888", LText("Last tick:")),
            tonumber(perf.lastTick.enabledBars) or 0,
            tonumber(perf.lastTick.visibleIcons) or 0,
            tonumber(perf.lastTick.totalIcons) or 0,
            tonumber(perf.lastTick.mouseTrackedBars) or 0,
            tostring(perf.lastTick.skipped and "yes" or "no")
        ))
    end

    if perf.phases and next(perf.phases) then
        self:Print(sep)
        self:Print(c("88FFFF", LText("Tick phases:")))
        local phases = {}
        for key, totalMs in pairs(perf.phases) do
            phases[#phases + 1] = {
                key = key,
                totalMs = totalMs,
                peakMs = (perf.phasePeaks and perf.phasePeaks[key]) or 0,
            }
        end
        table.sort(phases, function(a, b) return a.totalMs > b.totalMs end)
        for i = 1, math.min(6, #phases) do
            local row = phases[i]
            self:Print("  " .. string.format(LText("%s  total %.3f ms  peak %.3f ms"),
                c("FFCC00", row.key), row.totalMs, row.peakMs))
        end
    end

    if perf.dirtyReasons and next(perf.dirtyReasons) then
        self:Print(sep)
        self:Print(c("88FFFF", LText("Dirty reasons:")))
        local reasons = {}
        for key, count in pairs(perf.dirtyReasons) do
            reasons[#reasons + 1] = { key = key, count = count }
        end
        table.sort(reasons, function(a, b) return a.count > b.count end)
        for i = 1, math.min(6, #reasons) do
            local row = reasons[i]
            self:Print(string.format("  %s  x%d", c("FFCC00", row.key), row.count))
        end
    end

    -- Desglose por barra, ordenado por coste
    if next(perf.bars) then
        self:Print(sep)
        self:Print(c("88FFFF", LText("Breakdown by bar:")))
        local sorted = {}
        for k, v in pairs(perf.bars) do sorted[#sorted + 1] = { key = k, b = v } end
        table.sort(sorted, function(a, b) return a.b.totalMs > b.b.totalMs end)

        for _, entry in ipairs(sorted) do
            local k, b = entry.key, entry.b
            local bavg = b.ticks > 0 and (b.totalMs / b.ticks) or 0
            local bpct = (b.totalMs / (duration * 1000)) * 100
            local bcol = bpct > 1 and "FF4444" or bpct > 0.3 and "FFAA00" or "AAAAAA"
            local nIcons = tonumber(b.visibleIcons) or 0
            local totalIcons = tonumber(b.totalIcons) or 0
            local topSource, topSourceMs = nil, 0
            if b.sources then
                for sourceKey, sourceMs in pairs(b.sources) do
                    if sourceMs > topSourceMs then
                        topSource = sourceKey
                        topSourceMs = sourceMs
                    end
                end
            end
            self:Print("  " .. string.format(LText("%s  avg %.4f ms  peak %.4f ms  %s  (%d/%d icons)%s"),
                c(bcol, string.format("%-14s", k)),
                bavg, b.peakMs,
                c(bcol, string.format("%.3f%%", bpct)),
                nIcons,
                totalIcons,
                topSource and ("  src=" .. topSource) or ""))
        end
    end

    -- Advertencia mouse-track (corre OnUpdate cada frame, muy costoso)
    local mouseTrack = {}
    if cdmNs and cdmNs.cdmBarFrames then
        for k, frame in pairs(cdmNs.cdmBarFrames) do
            if frame._mouseTrack then mouseTrack[#mouseTrack + 1] = k end
        end
    end
    if #mouseTrack > 0 then
        self:Print(sep)
        self:Print(c("FF4444", LText("WARNING: bars with mouse tracking (OnUpdate EVERY FRAME):")))
        for _, k in ipairs(mouseTrack) do
            self:Print("  " .. string.format(LText("%s - runs ~60 times/s, not 10 times/s"), c("FF8800", k)))
        end
    end

    self:Print(sep)
    self:Print(c("888888", LText("Use /ktcdmstats to see anchorTo/sizes/icons")))
end

-- ============================================================================
-- 5. CDM STATS
-- ============================================================================
-- ============================================================================
-- CPU DEBUG
-- ============================================================================
local function KT_CPUProfileEnabled()
    if not _G.GetCVar then
        return false
    end
    return tonumber(_G.GetCVar("scriptProfile") or 0) == 1
end

local function KT_CPUGetNumAddOns()
    if _G.C_AddOns and _G.C_AddOns.GetNumAddOns then
        return _G.C_AddOns.GetNumAddOns()
    end
    return _G.GetNumAddOns and _G.GetNumAddOns() or 0
end

local function KT_CPUGetAddOnName(index)
    if _G.GetAddOnInfo then
        return _G.GetAddOnInfo(index)
    end
    if _G.C_AddOns and _G.C_AddOns.GetAddOnInfo then
        return _G.C_AddOns.GetAddOnInfo(index)
    end
    return nil
end

local function KT_CPUIsAddOnLoaded(indexOrName)
    if _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded then
        return _G.C_AddOns.IsAddOnLoaded(indexOrName)
    end
    if _G.IsAddOnLoaded then
        return _G.IsAddOnLoaded(indexOrName)
    end
    return false
end

local function KT_CPUTrim(value)
    value = tostring(value or "")
    if _G.strtrim then
        return _G.strtrim(value)
    end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

function KT:_CPUGetSnapshot()
    if _G.UpdateAddOnCPUUsage then
        _G.UpdateAddOnCPUUsage()
    end

    local num = KT_CPUGetNumAddOns()
    local rows = {}
    local total = 0

    for i = 1, num do
        local name = KT_CPUGetAddOnName(i)
        if name and KT_CPUIsAddOnLoaded(i) then
            local ms = (_G.GetAddOnCPUUsage and _G.GetAddOnCPUUsage(i)) or 0
            ms = tonumber(ms) or 0
            total = total + ms
            rows[#rows + 1] = { index = i, name = name, ms = ms }
        end
    end

    table.sort(rows, function(a, b) return a.ms > b.ms end)

    local byName = {}
    for _, row in ipairs(rows) do
        byName[row.name] = row.ms
    end

    return {
        time = _G.GetTime and _G.GetTime() or 0,
        rows = rows,
        total = total,
        byName = byName,
    }
end

function KT:_CPUPrintTop(limit, prefix)
    local function c(hex, txt) return "|cff" .. hex .. txt .. "|r" end
    local sep = c("555555", "--------------------------------------")

    if not KT_CPUProfileEnabled() then
        self:Print(sep)
        self:Print(c("FF4444", "[ktcpu] " .. LText("scriptProfile is disabled.")))
        self:Print("  " .. string.format(LText("Enable it with: %s"), c("FFCC00", "/console scriptProfile 1")))
        self:Print("  " .. LText("Then restart the game (or return to character select) and use /ktcpu reset."))
        self:Print(sep)
        return
    end

    local snap = self:_CPUGetSnapshot()
    local rows, total = snap.rows, snap.total
    limit = math.max(1, math.min(tonumber(limit) or 15, #rows))
    prefix = prefix or "[ktcpu]"

    self:Print(sep)
    self:Print(c("00FF88", prefix .. " " .. string.format(LText("Top %d addons by CPU (since last reset)"), limit)))

    local elapsedText = nil
    if self._cpuLastResetAt and snap.time and snap.time >= self._cpuLastResetAt then
        local elapsed = snap.time - self._cpuLastResetAt
        elapsedText = string.format(" (%.0fs)", elapsed)
    end
    self:Print(c("888888", string.format(LText("Total addon CPU: %s"), string.format("%.1f ms", total)) .. (elapsedText or "")))
    self:Print(sep)

    for n = 1, limit do
        local row = rows[n]
        local pct = total > 0 and (row.ms / total) * 100 or 0
        local col = pct > 20 and "FF4444" or pct > 8 and "FFAA00" or "AAAAAA"
        self:Print(string.format("  %s  %s  %s",
            c("888888", string.format("%2d.", n)),
            c("88FFFF", string.format("%-28s", row.name)),
            c(col, string.format("%8.1f ms  (%5.1f%%)", row.ms, pct))
        ))
    end
end

function KT:_CPUStopWatch(silent)
    if self._cpuWatch and self._cpuWatch.timer and self.CancelTimer then
        self:CancelTimer(self._cpuWatch.timer)
    end
    self._cpuWatch = nil
    if not silent then
        self:Print("|cff00FF88[ktcpu]|r " .. LText("Watch stopped."))
    end
end

function KT:_CPUStartWatch(interval, topN)
    if not KT_CPUProfileEnabled() then
        self:_CPUPrintTop(topN or 15)
        return
    end

    interval = tonumber(interval) or 5
    interval = math.max(1, math.min(interval, 60))
    topN = tonumber(topN) or 8
    topN = math.max(1, math.min(topN, 25))

    self:_CPUStopWatch(true)
    self._cpuWatch = {
        interval = interval,
        topN = topN,
        last = self:_CPUGetSnapshot(),
    }

    local function tick()
        local state = self._cpuWatch
        if not state then
            return
        end

        local now = self:_CPUGetSnapshot()
        local prev = state.last
        state.last = now

        local deltas = {}
        local totalDelta = 0
        for name, ms in pairs(now.byName) do
            local before = prev.byName[name] or 0
            local d = ms - before
            if d > 0 then
                totalDelta = totalDelta + d
                deltas[#deltas + 1] = { name = name, ms = d }
            end
        end

        table.sort(deltas, function(a, b) return a.ms > b.ms end)

        local function c(hex, txt) return "|cff" .. hex .. txt .. "|r" end
        local perSec = (state.interval > 0) and (totalDelta / state.interval) or 0
        self:Print(c("00FF88", "[ktcpu] " .. string.format(LText("CPU delta over the last %.0fs: %.1f ms (%.2f ms/s)"), state.interval, totalDelta, perSec)))

        local shown = 0
        for _, row in ipairs(deltas) do
            if shown >= state.topN then
                break
            end
            local col = row.ms >= 30 and "FF4444" or row.ms >= 10 and "FFAA00" or "AAAAAA"
            self:Print(string.format("  %s  %s",
                c("88FFFF", string.format("%-28s", row.name)),
                c(col, string.format("%8.1f ms", row.ms))
            ))
            shown = shown + 1
        end

        if shown == 0 then
            self:Print(c("888888", "  " .. LText("(no noticeable CPU changes in this interval)")))
        end
    end

    if self.ScheduleRepeatingTimer then
        self._cpuWatch.timer = self:ScheduleRepeatingTimer(tick, interval)
        self:Print("|cff00FF88[ktcpu]|r " .. string.format(LText("Watch started (%ss, top %d). Use /ktcpu stop to stop it."), tostring(interval), topN))
    else
        self:Print("|cffFF4444[ktcpu]|r " .. LText("AceTimer not available; cannot start watch."))
    end
end

function KT:_HandleCPUCommand(args)
    args = KT_CPUTrim(args)

    local cmd, rest = args:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""

    if cmd == "" then
        self:_CPUPrintTop(15)
        return
    end

    if cmd == "top" then
        self:_CPUPrintTop(tonumber(rest) or 15)
        return
    end

    if cmd == "reset" then
        if not KT_CPUProfileEnabled() then
            self:_CPUPrintTop(15)
            return
        end
        if _G.ResetCPUUsage then
            _G.ResetCPUUsage()
            if _G.UpdateAddOnCPUUsage then
                _G.UpdateAddOnCPUUsage()
            end
            self._cpuLastResetAt = _G.GetTime and _G.GetTime() or nil
            self:Print("|cff00FF88[ktcpu]|r " .. LText("CPU counters reset."))
        else
            self:Print("|cffFF4444[ktcpu]|r " .. LText("ResetCPUUsage not available."))
        end
        return
    end

    if cmd == "watch" then
        local interval, topN = rest:match("^(%S+)%s*(%S*)$")
        self:_CPUStartWatch(interval, topN)
        return
    end

    if cmd == "stop" then
        self:_CPUStopWatch()
        return
    end

    self:Print("|cff00FF88[ktcpu]|r " .. LText("Usage:"))
    self:Print("  /ktcpu            " .. LText("(top 15)"))
    self:Print("  /ktcpu top 25     " .. LText("(top N)"))
    self:Print("  /ktcpu reset      " .. LText("(reset counters)"))
    self:Print("  /ktcpu watch 5 8  " .. LText("(every 5s, top 8 deltas)"))
    self:Print("  /ktcpu stop       " .. LText("(stop watch)"))
end

function KT:_PrintCDMStats()
    self = { Print = function(_, ...) KT_PerfPrint(...) end }
    local cdmNs = KT_GetCDMNamespace()
    local function c(hex, txt) return "|cff" .. hex .. txt .. "|r" end
    local sep = c("555555", "--------------------------------------")

    self:Print(sep)
    self:Print(c("00FF88", "[ktcdmstats] " .. LText("CDM status")))
    self:Print(sep)

    local p = KT.db and KT.db.profile.cooldownManager
    if not p or not p.cdmBars or not p.cdmBars.bars then
        self:Print(c("FF4444", LText("cooldownManager not initialized")))
        return
    end

    local perf = cdmNs and cdmNs._perf
    if perf and perf.lastTick and next(perf.lastTick) then
        self:Print(string.format(LText("Last tick: bars=%d  icons=%d/%d  mouse-track=%d  skipped=%s"),
            tonumber(perf.lastTick.enabledBars) or 0,
            tonumber(perf.lastTick.visibleIcons) or 0,
            tonumber(perf.lastTick.totalIcons) or 0,
            tonumber(perf.lastTick.mouseTrackedBars) or 0,
            tostring(perf.lastTick.skipped and "yes" or "no")
        ))
    end

    for _, barData in ipairs(p.cdmBars.bars) do
        local k     = barData.key
        local frame = cdmNs and cdmNs.cdmBarFrames and cdmNs.cdmBarFrames[k]
        local icons = cdmNs and cdmNs.cdmBarIcons and cdmNs.cdmBarIcons[k]
        local nShown, nTotal = 0, icons and #icons or 0
        if icons then
            for _, ic in ipairs(icons) do if ic:IsShown() then nShown = nShown + 1 end end
        end

        -- Frame info
        local fInfo = c("FF4444", LText("no frame"))
        if frame then
            local fw = math.floor(frame:GetWidth()  + 0.5)
            local fh = math.floor(frame:GetHeight() + 0.5)
            local fa = frame:GetAlpha()
            local pt, fx, fy = "?", 0, 0
            if frame:GetNumPoints() > 0 then
                local _, relFrame, _, ox, oy = frame:GetPoint(1)
                pt = _
                fx = math.floor((ox or 0) + 0.5)
                fy = math.floor((oy or 0) + 0.5)
                local relName = relFrame and (relFrame.GetName and relFrame:GetName() or tostring(relFrame)) or "UIParent"
                fInfo = string.format("%dx%d  α=%.2f  %s→%s(%d,%d)",
                    fw, fh, fa, pt, relName, fx, fy)
            else
                fInfo = string.format(LText("%dx%d  α=%.2f  no anchor"), fw, fh, fa)
            end
        end

        -- Anchor config
        local anchorDesc
        if not barData.anchorTo or barData.anchorTo == "none" then
            anchorDesc = c("888888", LText("free (saved position)"))
        else
            anchorDesc = string.format("anchorTo=%s  pos=%s  gap=%s",
                c("FFCC00", barData.anchorTo),
                barData.anchorPosition or "?",
                tostring(barData.anchorGap or "?"))
        end

        local stateCol = barData.enabled and "00FF88" or "FF4444"
        local mtFlag   = (frame and frame._mouseTrack) and c("FF4444", " [MOUSE-TRACK!]") or ""

        self:Print(string.format(LText("%s [%s]  icons %d/%d  %s%s"),
            c("FFCC00", string.format("%-14s", k)),
            c(stateCol, barData.enabled and "ON" or "OFF"),
            nShown, nTotal, anchorDesc, mtFlag))
        self:Print("    " .. fInfo)

        if barData.trackedSpells then
            self:Print("    " .. string.format(LText("mode: %s %d IDs"), c("88FFFF", "tracked"), #barData.trackedSpells))
        elseif barData.customSpells then
            self:Print("    " .. string.format(LText("mode: %s %d spells"), c("88FFFF", "custom"), #barData.customSpells))
        else
            self:Print("    " .. string.format(LText("mode: %s"), c("FFAA00", "blizzard-mirror")))
        end
    end

    -- Tick frame
    local cdm = cdmNs and cdmNs.CDM
    local tf   = (cdm and cdm._cdmTickFrame)
        or (cdmNs and cdmNs.initFrame and cdmNs.initFrame._cdmTickFrame)
        or (_G.KUI_CDM and _G.KUI_CDM._cdmTickFrame)
    self:Print(sep)
    if tf then
        self:Print(string.format(LText("_cdmTickFrame: %s  interval=0.1s"),
            (tf:IsShown() and c("00FF88", LText("active")) or c("FF4444", LText("inactive")))))
    else
        self:Print(c("FF4444", LText("_cdmTickFrame not found")))
    end
    self:Print(sep)
end

function KT:_PrintMinimapPerfReport(snapshot)
    self = { Print = function(_, ...) KT_PerfPrint(...) end }
    local function c(hex, txt) return "|cff" .. hex .. txt .. "|r" end
    local sep = c("555555", "--------------------------------------")

    if type(snapshot) ~= "table" then
        self:Print("|cffFF4444[ktminimapperf]|r " .. LText("Snapshot not available."))
        return
    end

    self:Print(sep)
    self:Print(c("00FF88", "[ktminimapperf] " .. string.format(LText("Result %.0fs"), tonumber(snapshot.duration) or 0)))
    self:Print(sep)
    self:Print("  " .. string.format(LText("ticker ticks: %d  |  ticker active: %s"),
        tonumber(snapshot.tickerTicks) or 0,
        tostring(snapshot.tickerActive and LText("yes") or LText("no"))))
    self:Print("  " .. string.format(LText("memory: %.1f KB -> %.1f KB  (delta %.1f KB)"),
        tonumber(snapshot.memoryStartKB) or 0,
        tonumber(snapshot.memoryEndKB) or 0,
        tonumber(snapshot.memoryDeltaKB) or 0))
    self:Print("  " .. string.format(LText("mapCoordCache: %d  (delta %d)  |  overlay buttons: %d"),
        tonumber(snapshot.mapCoordCacheEntries) or 0,
        tonumber(snapshot.mapCoordCacheDelta) or 0,
        tonumber(snapshot.overlayButtonsCreated) or 0))


    local keys = { "UpdateDynamicStats", "UpdateCoords", "UpdatePerformance", "UpdateOverlayVisibility" }
    local hadRows = false
    for _, key in ipairs(keys) do
        local count = snapshot.counts and snapshot.counts[key]
        local totalMs = snapshot.totals and snapshot.totals[key]
        if count and totalMs then
            if not hadRows then
                hadRows = true
                self:Print(sep)
                self:Print(c("88FFFF", LText("Samples:")))
            end
            self:Print("  " .. string.format(LText("%s  calls=%d  total=%.3f ms  avg=%.3f ms  peak=%.3f ms"),
                c("FFCC00", key),
                count,
                totalMs,
                count > 0 and (totalMs / count) or 0,
                (snapshot.peaks and snapshot.peaks[key]) or 0
            ))
            local callers = snapshot.callers and snapshot.callers[key]
            if callers and next(callers) then
                local sortedCallers = {}
                for callerKey, callerCount in pairs(callers) do
                    sortedCallers[#sortedCallers + 1] = { key = callerKey, count = callerCount }
                end
                table.sort(sortedCallers, function(a, b) return a.count > b.count end)
                for i = 1, math.min(3, #sortedCallers) do
                    local row = sortedCallers[i]
                    self:Print("    " .. string.format(LText("caller %s x%d"),
                        c("888888", tostring(row.key)),
                        tonumber(row.count) or 0
                    ))
                end
            end
        end
    end
end

-- /ktem (with Blizzard Edit Mode open; lives here because Modules/EditMode.lua
-- is not in any .toc): snap state, magnetic frames, and
-- every Edit Mode field written by addon code, with the addon that wrote it
-- (issecurevariable). A tainted field there is what stops protected frames
-- from dragging and snapping.
function KT:DebugEditModeTaint()
    local manager = EditModeManagerFrame
    local out = {}
    local function Line(text) out[#out + 1] = text end
    if not manager then print("KTEM: no EditModeManagerFrame") return end
    local magnet = _G.EditModeMagnetismManager
    local magnetic = 0
    for _ in pairs(magnet and magnet.magneticFrames or {}) do magnetic = magnetic + 1 end
    local systems, visible = 0, 0
    local tainted = {}
    local function Check(owner, ownerName, key)
        if type(owner) ~= "table" or not issecurevariable then return end
        local ok, secure, by = pcall(issecurevariable, owner, key)
        if ok and secure == false then tainted[#tainted + 1] = ownerName .. "." .. key .. "<" .. tostring(by) end
    end
    for _, key in ipairs({ "registeredSystemFrames", "snapPreviewFrame", "selectedSystemFrame", "editModeActive" }) do
        Check(manager, "Manager", key)
    end
    -- Snap and grid reads: KT:RefreshEditModeSnapCache rewrites the cached
    -- UIParent rect from addon code, so these show whether a snap reads it
    -- tainted until Blizzard refreshes it itself.
    for _, key in ipairs({ "magneticFrames", "magneticGridLines", "topLevelParentCenterX", "topLevelParentTop" }) do
        Check(magnet, "Magnet", key)
    end
    for _, system in pairs(manager.registeredSystemFrames or {}) do
        systems = systems + 1
        if system.IsVisible and system:IsVisible() then visible = visible + 1 end
        local name = (system.GetName and system:GetName()) or tostring(system.systemNameString or system)
        for _, key in ipairs({ "isSelected", "isHighlighted", "isLocked", "isDragging", "systemInfo", "Selection", "SetPoint", "ClearAllPoints", "StartMoving" }) do
            Check(system, name, key)
        end
    end
    local snap = manager.IsSnapEnabled and manager:IsSnapEnabled()
    Line(string.format("KTEM active=%s snap=%s magnetic=%d systems=%d visible=%d tainted=%d",
        tostring(manager:IsEditModeActive()), tostring(snap), magnetic, systems, visible, #tainted))
    for i = 1, math.min(#tainted, 12), 4 do
        Line("KTEM " .. table.concat({ tainted[i], tainted[i + 1], tainted[i + 2], tainted[i + 3] }, " "))
    end
    -- Magnetic frames the player cannot see (KUI replaced them: alpha 0,
    -- hidden selection, or parked off screen) still pull dragged systems.
    local ghosts = {}
    local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
    for frameRef in pairs(magnet and magnet.magneticFrames or {}) do
        local name = (frameRef.GetName and frameRef:GetName()) or tostring(frameRef.systemNameString or "?")
        local alpha = frameRef.GetEffectiveAlpha and frameRef:GetEffectiveAlpha() or 1
        local selection = frameRef.Selection
        local selAlpha = selection and selection.GetEffectiveAlpha and selection:GetEffectiveAlpha() or 1
        local cx, cy
        if frameRef.GetCenter then cx, cy = frameRef:GetCenter() end
        local off = cx and cy and (cx < 0 or cy < 0 or cx > screenW or cy > screenH)
        -- Blizzard measures snaps with the frame's own scale; a parent with
        -- another scale puts its rect in a different coordinate space.
        local parentScale = 1
        if frameRef.GetEffectiveScale and frameRef.GetScale and UIParent:GetEffectiveScale() > 0 then
            parentScale = frameRef:GetEffectiveScale() / (frameRef:GetScale() * UIParent:GetEffectiveScale())
        end
        local skew = math.abs(parentScale - 1) > 0.01
        if alpha < 0.05 or selAlpha < 0.05 or (selection and not selection:IsShown()) or off or skew then
            ghosts[#ghosts + 1] = string.format("%s(a%.1f s%.1f p%.2f%s)", name, alpha, selAlpha, parentScale, off and " off" or "")
        end
    end
    table.sort(ghosts)
    if magnet and magnet.topLevelParentCenterX then
        local ux, uy = UIParent:GetCenter()
        Line(string.format("KTEM snapCenter=%.0f,%.0f uiCenter=%.0f,%.0f scale=%.3f",
            magnet.topLevelParentCenterX, magnet.topLevelParentCenterY or 0, ux or 0, uy or 0, UIParent:GetScale()))
    end
    Line("KTEM ghosts=" .. #ghosts)
    for i = 1, #ghosts, 3 do
        Line("KTEM " .. table.concat({ ghosts[i], ghosts[i + 1] or "", ghosts[i + 2] or "" }, " "))
    end
    for _, text in ipairs(out) do print(text) end
end

-- /ktem watch: report who repositions any Edit Mode system (outside
-- Blizzard's own code) while dragging, up to 20 lines.
function KT:WatchEditModeSystems()
    local manager = EditModeManagerFrame
    if not (manager and manager.registeredSystemFrames) then return end
    self._ktemWatchLeft = 20
    if self._ktemWatchHooked then print("KTEM watch: on") return end
    self._ktemWatchHooked = true
    local function Report(system, method, ...)
        if (KT._ktemWatchLeft or 0) <= 0 or not manager:IsEditModeActive() then return end
        local stack = debugstack(3, 6, 0) or ""
        local caller
        for line in stack:gmatch("[^\n]+") do
            if not line:find("Blizzard_", 1, true) and not line:find("[C]", 1, true) and line:find("Interface", 1, true) then
                caller = line:match("Interface[/\\]AddOns[/\\]([^:]+:%d+)") or line
                break
            end
        end
        local name = (system.GetName and system:GetName()) or tostring(system.systemNameString or "?")
        if caller then
            KT._ktemWatchLeft = KT._ktemWatchLeft - 1
            print(string.format("KTEM %s:%s by %s", name, method, caller))
        end
    end
    for _, system in pairs(manager.registeredSystemFrames) do
        for _, method in ipairs({ "SetPoint", "ClearAllPoints", "SetScale", "SetParent" }) do
            if system[method] then hooksecurefunc(system, method, function(s, ...) Report(s, method, ...) end) end
        end
    end
    hooksecurefunc(UIParent, "SetScale", function() Report(UIParent, "SetScale") end)
    print("KTEM watch: on, drag a system now")
end

-- Blizzard Edit Mode keeps every visible system as a snap target and every
-- system's Selection clickable. Systems KUI replaces stay "visible" at alpha
-- 0 (action bars, bags, micro menu, arena frames), are parked off screen
-- (cooldown viewers) or live inside a KUI panel (the embedded chat frame).
-- Dragged frames snapped to bars the player cannot see and jumped away, and
-- clicks landed on invisible selections. While Edit Mode is open those
-- systems leave the snap list and their selection is hidden.
-- Only systems KUI really replaces count, and only while they are out of
-- sight: hidden (alpha 0 or selection hidden) or parked off screen. The KUI
-- cooldown viewers live off screen once KUI claims their icons, so snapping
-- to one sent the dragged frame off the screen. Action bars, bags and the
-- micro menu are Blizzard's own (KUI only skins/fades them) and stay as they
-- are; so do empty systems like Boss Abilities.
local KUI_REPLACED_EDIT_MODE_SYSTEMS = {
    EssentialCooldownViewer = true, UtilityCooldownViewer = true,
    BuffIconCooldownViewer = true, BuffBarCooldownViewer = true,
    CompactArenaFrame = true,
}

function KT:IsEditModeGhost(system)
    if not (system and system.IsVisible and system:IsVisible()) then return false end
    if system.KT_ManagedLayoutActive then return true end
    local name = system.GetName and system:GetName()
    if not (name and KUI_REPLACED_EDIT_MODE_SYSTEMS[name]) then return false end
    if (system.GetEffectiveAlpha and system:GetEffectiveAlpha() or 1) < 0.05 then return true end
    local selection = system.Selection
    if selection and (selection.GetEffectiveAlpha and selection:GetEffectiveAlpha() or 1) < 0.05 then return true end
    local cx, cy
    if system.GetCenter then cx, cy = system:GetCenter() end
    if cx and cy then
        local w, h = UIParent:GetWidth(), UIParent:GetHeight()
        if cx < 0 or cy < 0 or cx > w or cy > h then return true end
    end
    return false
end

function KT:SuppressEditModeGhost(system)
    if not self:IsEditModeGhost(system) then return end
    local magnet = _G.EditModeMagnetismManager
    if magnet and magnet.UnregisterFrame then magnet:UnregisterFrame(system) end
    local selection = system.Selection
    if selection and selection:IsShown() then selection:Hide() end
end

function KT:SuppressEditModeGhosts()
    local manager = EditModeManagerFrame
    if not (manager and manager.registeredSystemFrames and manager:IsEditModeActive()) then return end
    for _, system in pairs(manager.registeredSystemFrames) do
        if not system._ktGhostHooked then
            system._ktGhostHooked = true
            if system.UpdateMagnetismRegistration then
                hooksecurefunc(system, "UpdateMagnetismRegistration", function(s) KT:SuppressEditModeGhost(s) end)
            end
            if system.Selection then
                hooksecurefunc(system.Selection, "Show", function()
                    if manager:IsEditModeActive() then KT:SuppressEditModeGhost(system) end
                end)
            end
        end
        self:SuppressEditModeGhost(system)
    end
end

-- Blizzard caches UIParent's centre and edges for snapping and refreshes the
-- cache only on UI_SCALE_CHANGED / UpdateUIParentPosition. KUI sets
-- UIParent's scale itself (0.35-0.71), so the cache kept the old scale and
-- every snap to the screen centre or edges threw the frame hundreds of
-- pixels away. Refresh it when Edit Mode opens and after each scale change
-- (never in combat; Edit Mode cannot be used there anyway).
function KT:RefreshEditModeSnapCache()
    if InCombatLockdown and InCombatLockdown() then return end
    local magnet = _G.EditModeMagnetismManager
    if not (magnet and magnet.UpdateTopLevelParentPoints) then return end
    local ux, uy = UIParent:GetCenter()
    if not (ux and uy) then return end
    if magnet.topLevelParentCenterX and math.abs(magnet.topLevelParentCenterX - ux) < 0.5
        and math.abs((magnet.topLevelParentCenterY or 0) - uy) < 0.5 then
        return
    end
    magnet:UpdateTopLevelParentPoints()
end

do
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_LOGIN")
    watcher:SetScript("OnEvent", function(frame)
        frame:UnregisterAllEvents()
        hooksecurefunc(UIParent, "SetScale", function()
            C_Timer.After(0, function() KT:RefreshEditModeSnapCache() end)
        end)
        local manager = EditModeManagerFrame
        if not (manager and manager.HookScript) then return end
        manager:HookScript("OnShow", function()
            KT:RefreshEditModeSnapCache()
            C_Timer.After(0, function() KT:SuppressEditModeGhosts() end)
        end)
    end)
end

SLASH_KTEM1 = "/ktem"
SlashCmdList.KTEM = function(msg)
    if msg and msg:lower():find("watch") then KT:WatchEditModeSystems() else KT:DebugEditModeTaint() end
end
