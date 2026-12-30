-- Texts of the bag window's screen notes and of General > KUIMove, which took over
-- the filters of the old panel.
local _, ns = ...
local locales = ns and ns.Locales
if type(locales) ~= "table" then return end

local values = {
    ["Fits the screen: %s"] = {
        enUS = "Fits the screen: %s",
        esES = "Cabe en pantalla: %s",
        deDE = "Passt auf den Bildschirm: %s",
        frFR = "Tient à l’écran : %s",
        itIT = "Entra nello schermo: %s",
        ptBR = "Cabe na tela: %s",
        ruRU = "Помещается на экран: %s",
        koKR = "화면에 맞춤: %s",
        zhCN = "适合屏幕：%s",
        zhTW = "符合螢幕：%s",
    },
    ["CTRL + right-click resets the scale."] = {
        enUS = "CTRL + right-click resets the scale.",
        esES = "CTRL + clic derecho restablece la escala.",
        deDE = "STRG + Rechtsklick setzt die Skalierung zurück.",
        frFR = "CTRL + clic droit réinitialise l’échelle.",
        itIT = "CTRL + clic destro reimposta la scala.",
        ptBR = "CTRL + clique direito redefine a escala.",
        ruRU = "CTRL + правый щелчок сбрасывает масштаб.",
        koKR = "CTRL + 우클릭으로 크기 비율을 초기화합니다.",
        zhCN = "CTRL + 右键点击重置缩放。",
        zhTW = "CTRL + 右鍵點擊重置縮放。",
    },
    ["ALT + drag separates a child window so it moves on its own. ALT + right-click attaches it again."] = {
        enUS = "ALT + drag separates a child window so it moves on its own. ALT + right-click attaches it again.",
        esES = "ALT + arrastrar separa una ventana secundaria para moverla por su cuenta. ALT + clic derecho vuelve a unirla.",
        deDE = "ALT + Ziehen löst ein untergeordnetes Fenster, damit es sich einzeln bewegen lässt. ALT + Rechtsklick fügt es wieder an.",
        frFR = "ALT + glisser détache une fenêtre secondaire pour la déplacer seule. ALT + clic droit la rattache.",
        itIT = "ALT + trascinamento separa una finestra secondaria per spostarla da sola. ALT + clic destro la riunisce.",
        ptBR = "ALT + arrastar separa uma janela secundária para movê-la sozinha. ALT + clique direito a une de novo.",
        ruRU = "ALT + перетаскивание отделяет дочернее окно, чтобы двигать его отдельно. ALT + правый щелчок присоединяет его обратно.",
        koKR = "ALT + 끌기로 하위 창을 분리해 따로 움직입니다. ALT + 우클릭으로 다시 붙입니다.",
        zhCN = "ALT + 拖动可分离子窗口，使其单独移动。ALT + 右键点击可重新附着。",
        zhTW = "ALT + 拖曳可分離子視窗，使其單獨移動。ALT + 右鍵點擊可重新附著。",
    },
    ["Windows Shown"] = {
        enUS = "Windows Shown",
        esES = "Ventanas mostradas",
        deDE = "Angezeigte Fenster",
        frFR = "Fenêtres affichées",
        itIT = "Finestre mostrate",
        ptBR = "Janelas exibidas",
        ruRU = "Показанные окна",
        koKR = "표시할 창",
        zhCN = "显示的窗口",
        zhTW = "顯示的視窗",
    },
    ["All windows"] = {
        enUS = "All windows",
        esES = "Todas las ventanas",
        deDE = "Alle Fenster",
        frFR = "Toutes les fenêtres",
        itIT = "Tutte le finestre",
        ptBR = "Todas as janelas",
        ruRU = "Все окна",
        koKR = "모든 창",
        zhCN = "所有窗口",
        zhTW = "所有視窗",
    },
    ["Enabled windows"] = {
        enUS = "Enabled windows",
        esES = "Ventanas activadas",
        deDE = "Aktivierte Fenster",
        frFR = "Fenêtres activées",
        itIT = "Finestre attivate",
        ptBR = "Janelas ativadas",
        ruRU = "Включённые окна",
        koKR = "사용 중인 창",
        zhCN = "已启用的窗口",
        zhTW = "已啟用的視窗",
    },
    ["Disabled windows"] = {
        enUS = "Disabled windows",
        esES = "Ventanas desactivadas",
        deDE = "Deaktivierte Fenster",
        frFR = "Fenêtres désactivées",
        itIT = "Finestre disattivate",
        ptBR = "Janelas desativadas",
        ruRU = "Отключённые окна",
        koKR = "사용하지 않는 창",
        zhCN = "已禁用的窗口",
        zhTW = "已停用的視窗",
    },
    ["Off by default"] = {
        enUS = "Off by default",
        esES = "Desactivadas por defecto",
        deDE = "Standardmäßig aus",
        frFR = "Désactivées par défaut",
        itIT = "Disattivate in origine",
        ptBR = "Desativadas por padrão",
        ruRU = "Отключены по умолчанию",
        koKR = "기본으로 꺼짐",
        zhCN = "默认关闭",
        zhTW = "預設關閉",
    },
    ["Clear Filters"] = {
        enUS = "Clear Filters",
        esES = "Borrar filtros",
        deDE = "Filter löschen",
        frFR = "Effacer les filtres",
        itIT = "Cancella filtri",
        ptBR = "Limpar filtros",
        ruRU = "Сбросить фильтры",
        koKR = "필터 지우기",
        zhCN = "清除筛选",
        zhTW = "清除篩選",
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
