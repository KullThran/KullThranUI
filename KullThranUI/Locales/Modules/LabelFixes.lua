-- Texts found untranslated or shared by two meanings in the 2026-12 review:
-- the Latin American Spanish entry of the language list, the season header of the
-- Teleport Menu, and Block as a stat ("Block" alone is the friend list's action).
local _, ns = ...
local locales = ns and ns.Locales
if type(locales) ~= "table" then return end

local values = {
    ["Spanish (Latin America)"] = {
        enUS = "Spanish (Latin America)",
        esES = "Español (Latinoamérica)",
        deDE = "Spanisch (Lateinamerika)",
        frFR = "Espagnol (Amérique latine)",
        itIT = "Spagnolo (America Latina)",
        ptBR = "Espanhol (América Latina)",
        ruRU = "Испанский (Латинская Америка)",
        koKR = "스페인어 (라틴 아메리카)",
        zhCN = "西班牙语（拉丁美洲）",
        zhTW = "西班牙文（拉丁美洲）",
    },
    ["Current Season"] = {
        enUS = "Current Season",
        esES = "Temporada actual",
        deDE = "Aktuelle Saison",
        frFR = "Saison actuelle",
        itIT = "Stagione attuale",
        ptBR = "Temporada atual",
        ruRU = "Текущий сезон",
        koKR = "현재 시즌",
        zhCN = "当前赛季",
        zhTW = "本賽季",
    },
    ["Block (stat)"] = {
        enUS = "Block",
        esES = "Bloqueo",
        deDE = "Blocken",
        frFR = "Blocage",
        itIT = "Blocco",
        ptBR = "Bloqueio",
        ruRU = "Блок",
        koKR = "방어",
        zhCN = "格挡",
        zhTW = "格擋",
    },
}

local SHARED = { esMX = "esES", ptPT = "ptBR" }
for locale, target in pairs(locales) do
    if type(target) == "table" then
        for key, texts in pairs(values) do
            local text = texts[SHARED[locale] or locale]
            if text and (rawget(target, key) == nil or target[key] == key) then target[key] = text end
        end
    end
end
