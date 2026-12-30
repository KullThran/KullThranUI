-- Debuff Tracker (WoW Forever): covered debuffs and Sunder Armor's stacks.
local _, ns = ...
local locales = ns and ns.Locales
if type(locales) ~= "table" then return end

local values = {
    ["Covered by %s"] = {
        enUS = "Covered by %s",
        esES = "Lo cubre %s",
        deDE = "Abgedeckt durch %s",
        frFR = "Couvert par %s",
        itIT = "Coperto da %s",
        ptBR = "Coberto por %s",
        ruRU = "Перекрыто: %s",
        koKR = "%s 효과로 대체됨",
        zhCN = "已被%s覆盖",
        zhTW = "已被%s覆蓋",
    },
    ["%d of %d stacks"] = {
        enUS = "%d of %d stacks",
        esES = "%d de %d acumulaciones",
        deDE = "%d von %d Stapeln",
        frFR = "%d cumuls sur %d",
        itIT = "%d accumuli su %d",
        ptBR = "%d de %d acúmulos",
        ruRU = "Зарядов: %d из %d",
        koKR = "중첩 %d/%d",
        zhCN = "%d/%d层",
        zhTW = "%d/%d層",
    },
    ["Dimmed with a small icon: another debuff with the same effect already covers it."] = {
        enUS = "Dimmed with a small icon: another debuff with the same effect already covers it.",
        esES = "Atenuado con un icono pequeño: ya lo cubre otro perjuicio con el mismo efecto.",
        deDE = "Abgedunkelt mit kleinem Symbol: Ein anderer Schwächungszauber mit derselben Wirkung deckt ihn bereits ab.",
        frFR = "Estompé avec une petite icône : un autre affaiblissement au même effet le couvre déjà.",
        itIT = "Attenuato con una piccola icona: un altro malus con lo stesso effetto lo copre già.",
        ptBR = "Esmaecido com um ícone pequeno: outra penalidade com o mesmo efeito já o cobre.",
        ruRU = "Затемнён, с маленьким значком: его уже заменяет другой отрицательный эффект с тем же действием.",
        koKR = "작은 아이콘과 함께 흐리게 표시: 같은 효과의 다른 약화 효과가 이미 적용되어 있습니다.",
        zhCN = "变暗并带有小图标：已有相同效果的其他减益覆盖。",
        zhTW = "變暗並帶有小圖示：已有相同效果的其他減益覆蓋。",
    },
    ["Amber count: %s has fewer than %d stacks."] = {
        enUS = "Amber count: %s has fewer than %d stacks.",
        esES = "Número en ámbar: %s tiene menos de %d acumulaciones.",
        deDE = "Zahl in Bernstein: %s hat weniger als %d Stapel.",
        frFR = "Nombre ambré : %s a moins de %d cumuls.",
        itIT = "Numero ambra: %s ha meno di %d accumuli.",
        ptBR = "Número em âmbar: %s tem menos de %d acúmulos.",
        ruRU = "Янтарное число: %s, меньше %d зарядов.",
        koKR = "호박색 숫자: %s 중첩이 %d 미만입니다.",
        zhCN = "琥珀色数字：%s不足%d层。",
        zhTW = "琥珀色數字：%s不足%d層。",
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
