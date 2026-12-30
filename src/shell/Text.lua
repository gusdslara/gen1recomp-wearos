-- The launcher shell's own text, in the device language (the same pick as
-- the watch screens: src/core/WatchText.lang).  The upstream credit
-- (LICENSE.MD, term 1) is fixed English text and never translated.

local Text = {}

-- The phone app goes by its public name: LICENSE.MD term 3 does not license the
-- project's own name.  The credit below stays on every build.
Text.BRAND = "gen1recomp"
if require("src.core.Orientation").isAndroid() and not require("src.core.Watch").active() then
  Text.BRAND = "Pokémon FireRed"
end
Text.CREDIT = "Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC"
Text.CREDIT_URL = "https://github.com/bryanthaboi/gen1recomp"
Text.CREDIT_FULL = Text.CREDIT .. " (" .. Text.CREDIT_URL .. ")"
Text.PORT = "Wear OS and phone port, launcher: gusdslara"

local T = {
  games = { pt = "Jogos", es = "Juegos", en = "Games", fr = "Jeux", de = "Spiele", it = "Giochi", ru = "Игры" },
  addGame = { pt = "Adicionar jogo", es = "Añadir juego", en = "Add a game", fr = "Ajouter un jeu",
    de = "Spiel hinzufügen", it = "Aggiungi gioco", ru = "Добавить игру" },
  sendGame = { pt = "Envie um jogo", es = "Envía un juego", en = "Send a game", fr = "Envoyez un jeu",
    de = "Spiel senden", it = "Invia un gioco", ru = "Отправьте игру" },
  chooseFile = { pt = "Escolher ROM", es = "Elegir ROM", en = "Choose a ROM", fr = "Choisir une ROM",
    de = "ROM wählen", it = "Scegli una ROM", ru = "Выбрать ROM" },
  dropHint = { pt = "ou arraste um .gb, .gbc ou .gba para esta janela",
    es = "o arrastra un .gb, .gbc o .gba a esta ventana",
    en = "or drop a .gb, .gbc or .gba file on this window",
    fr = "ou déposez un .gb, .gbc ou .gba sur cette fenêtre",
    de = "oder eine .gb-, .gbc- oder .gba-Datei auf dieses Fenster ziehen",
    it = "o trascina un .gb, .gbc o .gba su questa finestra",
    ru = "или перетащите .gb, .gbc или .gba в это окно" },
  copyHint = { pt = "Ou copie a ROM para:", es = "O copia la ROM en:", en = "Or copy the ROM to:",
    fr = "Ou copiez la ROM dans :", de = "Oder die ROM kopieren nach:", it = "Oppure copia la ROM in:",
    ru = "Или скопируйте ROM в:" },
  ownCopy = { pt = "Use a ROM do seu próprio cartucho (versão USA).",
    es = "Usa la ROM de tu propio cartucho (versión USA).",
    en = "Use a ROM dumped from a cartridge you own (USA version).",
    fr = "Utilisez la ROM de votre propre cartouche (version USA).",
    de = "Nutze die ROM deines eigenen Moduls (US-Version).",
    it = "Usa la ROM della tua cartuccia (versione USA).",
    ru = "Используйте ROM своего картриджа (версия USA)." },
  supported = { pt = "Jogos suportados", es = "Juegos compatibles", en = "Supported games",
    fr = "Jeux pris en charge", de = "Unterstützte Spiele", it = "Giochi supportati", ru = "Поддерживаемые игры" },
  saves = { pt = "Saves", es = "Partidas", en = "Saves", fr = "Sauvegardes", de = "Spielstände",
    it = "Salvataggi", ru = "Сохранения" },
  continue = { pt = "Continuar", es = "Continuar", en = "Continue", fr = "Continuer", de = "Fortsetzen",
    it = "Continua", ru = "Продолжить" },
  newGame = { pt = "Novo jogo", es = "Nueva partida", en = "New game", fr = "Nouvelle partie",
    de = "Neues Spiel", it = "Nuova partita", ru = "Новая игра" },
  resume = { pt = "Voltar ao jogo", es = "Volver al juego", en = "Back to the game", fr = "Retour au jeu",
    de = "Zurück zum Spiel", it = "Torna al gioco", ru = "Вернуться в игру" },
  about = { pt = "Sobre", es = "Acerca de", en = "About", fr = "À propos", de = "Über", it = "Info", ru = "О программе" },
  exit = { pt = "Sair", es = "Salir", en = "Exit", fr = "Quitter", de = "Beenden", it = "Esci", ru = "Выход" },
  back = { pt = "Voltar", es = "Atrás", en = "Back", fr = "Retour", de = "Zurück", it = "Indietro", ru = "Назад" },
  menu = { pt = "Menu", es = "Menú", en = "Menu", fr = "Menu", de = "Menü", it = "Menu", ru = "Меню" },
  noSaveYet = { pt = "Ainda sem save", es = "Sin partida guardada", en = "No save yet",
    fr = "Aucune sauvegarde", de = "Noch kein Spielstand", it = "Nessun salvataggio", ru = "Сохранений нет" },
  badges = { pt = "%d insígnias", es = "%d medallas", en = "%d badges", fr = "%d badges", de = "%d Orden",
    it = "%d medaglie", ru = "Значков: %d" },
  justNow = { pt = "agora", es = "ahora", en = "just now", fr = "à l'instant", de = "gerade eben",
    it = "adesso", ru = "только что" },
  minutesAgo = { pt = "há %d min", es = "hace %d min", en = "%d min ago", fr = "il y a %d min",
    de = "vor %d Min.", it = "%d min fa", ru = "%d мин назад" },
  hoursAgo = { pt = "há %d h", es = "hace %d h", en = "%d h ago", fr = "il y a %d h", de = "vor %d Std.",
    it = "%d h fa", ru = "%d ч назад" },
  yesterday = { pt = "ontem", es = "ayer", en = "yesterday", fr = "hier", de = "gestern", it = "ieri", ru = "вчера" },
  daysAgo = { pt = "há %d dias", es = "hace %d días", en = "%d days ago", fr = "il y a %d jours",
    de = "vor %d Tagen", it = "%d giorni fa", ru = "%d дн. назад" },
  needsRom = { pt = "Envie a ROM de novo", es = "Envía la ROM otra vez", en = "Send its ROM again",
    fr = "Renvoyez la ROM", de = "ROM erneut senden", it = "Invia di nuovo la ROM", ru = "Отправьте ROM снова" },
  preparing = { pt = "Preparando %s", es = "Preparando %s", en = "Preparing %s", fr = "Préparation de %s",
    de = "%s wird vorbereitet", it = "Preparazione di %s", ru = "Подготовка %s" },
  firstTime = { pt = "Só na primeira vez", es = "Solo la primera vez", en = "Only the first time",
    fr = "Seulement la première fois", de = "Nur beim ersten Mal", it = "Solo la prima volta",
    ru = "Только в первый раз" },
  romRefused = { pt = "ROM recusada", es = "ROM rechazada", en = "ROM rejected", fr = "ROM refusée",
    de = "ROM abgelehnt", it = "ROM rifiutata", ru = "ROM отклонён" },
  tryAgain = { pt = "Tentar de novo", es = "Intentar de nuevo", en = "Try again", fr = "Réessayer",
    de = "Erneut versuchen", it = "Riprova", ru = "Повторить" },
  loadAsk = { pt = "Carregar este save?", es = "¿Cargar esta partida?", en = "Load this save?",
    fr = "Charger cette sauvegarde ?", de = "Diesen Spielstand laden?", it = "Caricare questo salvataggio?",
    ru = "Загрузить это сохранение?" },
  newAsk = { pt = "Começar um jogo novo?", es = "¿Empezar una partida nueva?", en = "Start a new game?",
    fr = "Commencer une nouvelle partie ?", de = "Ein neues Spiel beginnen?", it = "Iniziare una nuova partita?",
    ru = "Начать новую игру?" },
  leaveAsk = { pt = "Sair do jogo?", es = "¿Salir del juego?", en = "Leave the game?", fr = "Quitter la partie ?",
    de = "Spiel verlassen?", it = "Uscire dal gioco?", ru = "Выйти из игры?" },
  unsavedWarn = { pt = "O que não foi salvo no jogo se perde.",
    es = "Se pierde lo que no se haya guardado en el juego.",
    en = "Anything not saved in the game is lost.",
    fr = "Ce qui n'a pas été sauvegardé dans le jeu est perdu.",
    de = "Was im Spiel nicht gespeichert wurde, geht verloren.",
    it = "Ciò che non è stato salvato nel gioco va perso.",
    ru = "Всё несохранённое в игре будет потеряно." },
  keptWarn = { pt = "Seus saves continuam guardados.", es = "Tus partidas se conservan.",
    en = "Your saves are kept.", fr = "Vos sauvegardes sont conservées.", de = "Deine Spielstände bleiben erhalten.",
    it = "I tuoi salvataggi restano.", ru = "Сохранения останутся." },
  load = { pt = "Carregar", es = "Cargar", en = "Load", fr = "Charger", de = "Laden", it = "Carica", ru = "Загрузить" },
  start = { pt = "Começar", es = "Empezar", en = "Start", fr = "Commencer", de = "Beginnen", it = "Inizia", ru = "Начать" },
  leave = { pt = "Sair", es = "Salir", en = "Leave", fr = "Quitter", de = "Verlassen", it = "Esci", ru = "Выйти" },
  cancel = { pt = "Cancelar", es = "Cancelar", en = "Cancel", fr = "Annuler", de = "Abbrechen", it = "Annulla", ru = "Отмена" },
  playing = { pt = "Em jogo", es = "En juego", en = "Playing", fr = "En cours", de = "Läuft", it = "In corso", ru = "Сейчас" },
  moreSaves = { pt = "Outros saves", es = "Otras partidas", en = "Other saves", fr = "Autres sauvegardes",
    de = "Weitere Spielstände", it = "Altri salvataggi", ru = "Другие сохранения" },
  holdHint = { pt = "Segure para ver os saves", es = "Mantén para ver las partidas", en = "Hold (or right-click) for saves",
    fr = "Maintenez pour les sauvegardes", de = "Halten für Spielstände", it = "Tieni premuto per i salvataggi",
    ru = "Удерживайте для сохранений" },
  disclaimer = { pt = "Projeto de fã sem fins lucrativos. Não é afiliado à Nintendo, Creatures ou GAME FREAK. Pokémon e os nomes relacionados pertencem aos seus donos.",
    es = "Proyecto de fans sin ánimo de lucro. No está afiliado a Nintendo, Creatures ni GAME FREAK. Pokémon y los nombres relacionados pertenecen a sus dueños.",
    en = "Non-commercial fan project. Not affiliated with Nintendo, Creatures or GAME FREAK. Pokémon and related names belong to their owners.",
    fr = "Projet de fan non commercial. Non affilié à Nintendo, Creatures ou GAME FREAK. Pokémon et les noms associés appartiennent à leurs propriétaires.",
    de = "Nicht-kommerzielles Fanprojekt. Nicht mit Nintendo, Creatures oder GAME FREAK verbunden. Pokémon und zugehörige Namen gehören ihren Inhabern.",
    it = "Progetto amatoriale senza scopo di lucro. Non affiliato a Nintendo, Creatures o GAME FREAK. Pokémon e i nomi correlati appartengono ai loro proprietari.",
    ru = "Некоммерческий фанатский проект. Не связан с Nintendo, Creatures и GAME FREAK. Pokémon и связанные названия принадлежат их владельцам." },
  noRomInside = { pt = "Nenhuma ROM vem junto: o jogo lê a sua.", es = "No incluye ninguna ROM: el juego lee la tuya.",
    en = "No ROM is included: the game reads yours.", fr = "Aucune ROM incluse : le jeu lit la vôtre.",
    de = "Keine ROM enthalten: das Spiel liest deine.", it = "Nessuna ROM inclusa: il gioco legge la tua.",
    ru = "ROM не входит в комплект: игра читает вашу." },
  license = { pt = "Licença GPLv3 com termos adicionais (LICENSE.MD)",
    es = "Licencia GPLv3 con términos adicionales (LICENSE.MD)",
    en = "GPLv3 with additional terms (LICENSE.MD)",
    fr = "GPLv3 avec conditions supplémentaires (LICENSE.MD)",
    de = "GPLv3 mit zusätzlichen Bedingungen (LICENSE.MD)",
    it = "GPLv3 con termini aggiuntivi (LICENSE.MD)",
    ru = "GPLv3 с дополнительными условиями (LICENSE.MD)" },
  version = { pt = "Versão %s", es = "Versión %s", en = "Version %s", fr = "Version %s", de = "Version %s",
    it = "Versione %s", ru = "Версия %s" },
  pickerMissing = { pt = "Não há seletor de arquivos aqui.", es = "No hay selector de archivos aquí.",
    en = "There is no file picker here.", fr = "Pas de sélecteur de fichiers ici.",
    de = "Hier gibt es keine Dateiauswahl.", it = "Nessun selettore di file qui.", ru = "Здесь нет выбора файлов." },
  pickFailed = { pt = "Não deu para ler esse arquivo. Tente de novo.", es = "No se pudo leer ese archivo. Inténtalo de nuevo.",
    en = "Could not read that file. Try again.", fr = "Impossible de lire ce fichier. Réessayez.",
    de = "Die Datei konnte nicht gelesen werden. Versuch es erneut.", it = "Impossibile leggere il file. Riprova.",
    ru = "Не удалось прочитать файл. Попробуйте ещё раз." },
  noRomInFolder = { pt = "Nenhuma ROM nova na pasta do jogo.", es = "No hay ninguna ROM nueva en la carpeta del juego.",
    en = "No new ROM in the game folder.", fr = "Aucune nouvelle ROM dans le dossier du jeu.",
    de = "Keine neue ROM im Spielordner.", it = "Nessuna nuova ROM nella cartella del gioco.",
    ru = "В папке игры нет новой ROM." },
  imported = { pt = "%s pronto", es = "%s listo", en = "%s ready", fr = "%s prêt", de = "%s bereit",
    it = "%s pronto", ru = "%s готов" },
}

local function lang()
  local ok, WatchText = pcall(require, "src.core.WatchText")
  if ok and WatchText.lang then return WatchText.lang() end
  return "en"
end

function Text.t(key)
  local row = T[key]
  if not row then return key end
  return row[lang()] or row.en or key
end

Text.KEYS = T

return Text
