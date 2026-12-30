-- Spanish of Latin America (esMX). It is the esES text with the few words that
-- the esMX client writes in another way; everything else falls back to esES.
--
-- Listed in the .toc after every other locale file, NormalizeNewlines included.
--
-- Checked and equal in both clients, so NOT here: ratón, estancia, hermandad,
-- banda, refriega, foco/enfoque, abalorio, placas de nombre, tiempo de
-- reutilización, sanador, tanque. Add a word only when the client differs.
-- "official" = Blizzard's esMX GlobalStrings (public extract in
-- github.com/tekkub/wow-globalstrings, an old client: check again on a new one).
-- "usage" = KUI's own sentence using an official word.
local _, ns = ...
local locales = ns and ns.Locales
if type(locales) ~= "table" or type(locales.esES) ~= "table" then return end

local overrides = {
    -- official: STAT_LIFESTEAL "Parásito", STAT_AVOIDANCE "Eludir", CHESTSLOT "Pecho".
    ["Leech"] = "Parásito",
    ["Leech Label"] = "Etiqueta de parásito",
    ["Avoidance"] = "Eludir",
    ["Avoidance Label"] = "Etiqueta de eludir",
    ["Chest"] = "Pecho",

    -- usage: Aura Reminders, where and when to remind.
    ["Mythic Dungeons and Keystones"] = "Calabozos míticos y piedras angulares",
    ["Other Dungeons"] = "Otros calabozos",
    ["The same in a Mythic dungeon until the first fight. The higher of the two values counts."] = "Lo mismo en un calabozo mítico hasta el primer combate. Vale el mayor de los dos valores.",

    -- official: LFG_TYPE_DUNGEON "Calabozo" (esES "Mazmorra"), masculine. The
    -- single words are the client's term; the sentences are usage.
    ["Add mob names or NPC IDs, one per line or separated by commas.\nExample:\nDungeon Training Dummy\n229249"] = "Añade nombres de enemigos o ID de PNJ, uno por línea o separados por comas.\nEjemplo:\nMuñeco de entrenamiento de calabozo\n229249",
    ["Blizzard: start > finish. RIO: addon snapshot. Map: best score before this dungeon. -- = unavailable."] = "Blizzard: inicio > final. RIO: captura del addon. Mapa: mejor puntuación antes de este calabozo. -- = no disponible.",
    ["Choose how friendly NPC nameplates behave in dungeons, raids and scenarios."] = "Elige cómo se comportan las placas de nombre de PNJ aliados en calabozos, bandas y escenarios.",
    ["Choose how friendly player nameplates behave in dungeons, raids and scenarios."] = "Elige cómo se comportan las placas de nombre de jugadores aliados en calabozos, bandas y escenarios.",
    ["Click a boss or rare on the tracker to target it. Right-click the dungeon name for these options."] = "Haz clic en un jefe o un raro del rastreador para seleccionarlo. Clic derecho en el nombre del calabozo abre estas opciones.",
    ["Click to save this run"] = "Clic para guardar este calabozo",
    ["Combat res, gear checks, loot helpers, and repair safeguards for dungeons and raids."] = "Resurrección en combate, comprobación de equipo, ayudas de botín y protección de reparación para calabozos y bandas.",
    ["Combat timers, gear checks, loot helpers, and repair safeguards for dungeons and raids."] = "Temporizadores de combate, revisión de equipo, ayudas de botín y protecciones de reparación para calabozos y bandas.",
    ["Complete a dungeon to start"] = "Completa un calabozo para empezar",
    ["DUNGEON"] = "CALABOZO",
    ["Disable KullThranUI Dungeon Tracker"] = "Desactivar el rastreador de calabozos de KullThranUI",
    ["Do you want to enable or disable the KullThranUI Dungeon Tracker?"] = "¿Quieres activar o desactivar el rastreador de calabozos de KullThranUI?",
    ["Dungeon"] = "Calabozo",
    ["Dungeon & Raid"] = "Calabozos y bandas",
    ["Dungeon & Raid Tools"] = "Herramientas de calabozo y banda",
    ["Dungeon Bosses"] = "Jefes de calabozo",
    ["Dungeon Colors"] = "Colores del calabozo",
    ["Dungeon Completed"] = "Calabozo completado",
    ["Dungeon Details Color"] = "Color de los detalles del calabozo",
    ["Dungeon Details Font Size"] = "Tamaño de fuente de los detalles del calabozo",
    ["Dungeon History"] = "Historial de calabozos",
    ["Dungeon History will initialize after /reload."] = "El historial de calabozos se iniciará tras /reload.",
    ["Dungeon Layout"] = "Disposición de calabozo",
    ["Dungeon Name Color"] = "Color del nombre del calabozo",
    ["Dungeon Name Font Size"] = "Tamaño de fuente del nombre del calabozo",
    ["Dungeon Timer"] = "Temporizador de calabozo",
    ["Dungeon Tracker"] = "Rastreador de calabozos",
    ["Dungeon Tracker commands: /ktdungeon test | sim | stop | status | show | hide | reset | finish | save"] = "Comandos del rastreador de calabozos: /ktdungeon test | sim | stop | status | show | hide | reset | finish | save",
    ["Dungeon Tracker status: enabled %s, module %s, ready %s, instance %s (%s, %s), active %s, completed %s, bosses %s, shown %s"] = "Estado del rastreador de calabozos: activado %s, módulo %s, listo %s, estancia %s (%s, %s), en curso %s, completado %s, jefes %s, visible %s",
    ["Dungeon Training Dummy"] = "Muñeco de entrenamiento de calabozo",
    ["Dungeon bosses, party deaths, live preview, and appearance."] = "Jefes del calabozo, muertes del grupo, vista previa en vivo y apariencia.",
    ["Dungeons"] = "Calabozos",
    ["Dungeons & Raids"] = "Calabozos y bandas",
    ["Elapsed dungeon time, bosses, party deaths, live preview, and appearance."] = "Tiempo transcurrido en el calabozo, jefes, muertes del grupo, vista previa en vivo y apariencia.",
    ["Enable Dungeon Tracker"] = "Activar rastreador de calabozos",
    ["Enable KullThranUI Dungeon Tracker"] = "Activar el rastreador de calabozos de KullThranUI",
    ["Enable this to display a reminder to untalent\nout of this when it is not needed\n(all other dungeons/raids not selected)."] = "Actívalo para mostrar un recordatorio de quitar\neste talento cuando no se necesite\n(resto de calabozos/bandas no seleccionados).",
    ["Finish Dungeon Run"] = "Terminar calabozo",
    ["Follows the dungeon's bosses from entry. If the client cannot report completion, use Finish Dungeon Run."] = "Sigue los jefes del calabozo desde la entrada. Si el cliente no informa del final, usa Terminar calabozo.",
    ["Forever Dungeon"] = "Calabozo de Forever",
    ["Forever Dungeon Tracker"] = "Rastreador de calabozos de Forever",
    ["Hide in Dungeon"] = "Ocultar en calabozo",
    ["Hide the tracker for this run"] = "Ocultar el rastreador en este calabozo",
    ["In Dungeons and Raids"] = "En calabozos y bandas",
    ["KullThranUI Dungeon Tracker"] = "Rastreador de calabozos de KullThranUI",
    ["LATEST DUNGEON"] = "ÚLTIMO CALABOZO",
    ["LFG / Dungeon Finder"] = "Buscador de grupos / calabozos",
    ["Last 50 dungeons per character. Imports available Blizzard history; party capture starts when enabled."] = "Últimos 50 calabozos por personaje. Importa el historial disponible de Blizzard; el registro del grupo empieza al activarlo.",
    ["Latest dungeon"] = "Último calabozo",
    ["NO DUNGEONS YET"] = "AÚN NO HAY CALABOZOS",
    ["No dungeons completed yet"] = "Aún no has completado calabozos",
    ["Normal, Heroic, Mythic 0, Timewalking and Follower dungeons. The clock starts when the group attacks the first mob; keystone runs keep the Mythic+ tracker."] = "Calabozos en Normal, Heroico, Mítico 0, Paseo en el tiempo y con seguidores. El reloj empieza cuando el grupo ataca al primer enemigo; las piedras angulares siguen en el rastreador de M+.",
    ["Offer to Save the Run"] = "Ofrecer guardar el calabozo",
    ["Open dungeon history"] = "Abrir historial de calabozos",
    ["Open history after completing a dungeon"] = "Abrir historial al completar un calabozo",
    ["PREVIOUS DUNGEONS  -  click to view the party"] = "CALABOZOS ANTERIORES  -  haz clic para ver el grupo",
    ["Party / Dungeon"] = "Grupo / calabozo",
    ["Party/Dungeon"] = "Grupo/calabozo",
    ["Record dungeon history"] = "Registrar historial de calabozos",
    ["Restart Dungeon Run"] = "Reiniciar calabozo",
    ["Restart this dungeon run"] = "Reiniciar este calabozo",
    ["Restart this dungeon run? The time, XP, gold and bosses start again from zero."] = "¿Reiniciar este calabozo? El tiempo, la experiencia, el oro y los jefes vuelven a cero.",
    ["SELECTED DUNGEON"] = "CALABOZO SELECCIONADO",
    ["Save this run: reloads the UI, so a crash or a closed game no longer restarts the timer"] = "Guardar este calabozo: recarga la interfaz para que un cierre inesperado del juego no reinicie el tiempo",
    ["Select Dungeon/Raid"] = "Seleccionar calabozo/banda",
    ["Simulated Dungeon"] = "Calabozo simulado",
    ["Start Party / Dungeon Test"] = "Iniciar prueba de grupo / calabozo",
    ["Starts on dungeon entry. Pauses outside. If the client cannot report completion, use Finish Dungeon Run."] = "Empieza al entrar en el calabozo y se pausa fuera. Si el cliente no informa del final, usa Terminar calabozo.",
    ["Stop Party / Dungeon Test"] = "Detener prueba de grupo / calabozo",
    ["Stores 50 dungeons per character. New runs include the party data KUI can capture. Open with /ktdungeons."] = "Guarda 50 calabozos por personaje. Los nuevos recorridos incluyen los datos del grupo que KUI pueda capturar. Ábrelo con /ktdungeons.",
    ["Teleport menus add a second set of dungeon and hearthstone buttons next to the KUI Teleport Menu."] = "Los menús de teletransporte añaden un segundo juego de botones de calabozos y piedra de hogar junto al Menú de teletransporte de KUI.",
    ["Test Dungeon"] = "Calabozo de prueba",
    ["The run cannot be saved in combat."] = "No se puede guardar el calabozo en combate.",
    ["The tracker is hidden for this run. Type /ktdungeon show to bring it back."] = "El rastreador queda oculto en este calabozo. Escribe /ktdungeon show para volver a mostrarlo.",
    ["You can configure it later in Enhancements > Dungeon Tracker."] = "Puedes configurarlo después en Mejoras > Rastreador de calabozos.",
    ["Your group's interrupts on the enemy nameplates: who kicked what and who is ready next. Runs in Mythic and Mythic+ dungeons and in arenas. Only you need KUI."] = "Las interrupciones de tu grupo sobre las placas enemigas: quién interrumpió qué y quién está listo para el siguiente. Funciona en calabozos míticos y de Mítica+ y en arenas. Solo tú necesitas KUI.",
    ["Your group's interrupts on the enemy nameplates: who kicked what and who is ready next. Runs in dungeons and in arenas. Only you need KUI."] = "Las interrupciones de tu grupo sobre las placas enemigas: quién interrumpió qué y quién está listo para el siguiente. Funciona en calabozos y en arenas. Solo tú necesitas KUI.",
}

-- An esMX client starts in "esMX" (Config.lua) and can still choose "Spanish":
-- there the table is whole, because TextFit walks it.
if GetLocale and GetLocale() == "esMX" then
    for key, value in pairs(locales.esES) do
        if overrides[key] == nil then overrides[key] = value end
    end
end
locales.esMX = setmetatable(overrides, { __index = locales.esES })
