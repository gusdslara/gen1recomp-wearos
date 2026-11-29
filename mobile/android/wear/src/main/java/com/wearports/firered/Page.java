package com.wearports.firered;

import java.util.HashMap;
import java.util.Map;

/**
 * The upload page RomInbox serves to a phone or PC on the watch's Wi-Fi (or
 * the watch's own network), and the short messages the page, the companion
 * phone app and the watch show, in the watch's language.
 */
final class Page {

    private Page() {}

    private static final Map<String, Map<String, String>> T = new HashMap<>();

    private static void lang(String code, String... kv) {
        Map<String, String> m = new HashMap<>();
        for (int i = 0; i + 1 < kv.length; i += 2) m.put(kv[i], kv[i + 1]);
        T.put(code, m);
    }

    static {
        lang("pt",
                "title", "Enviar um jogo para o relógio",
                "hint", "Escolha a ROM de um jogo que você tem: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) ou FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), versão USA. A FireRed traduzida (PT-BR, ES, FR, IT) também vale, para o jogo abrir no idioma do relógio.",
                "pick", "Escolher arquivo ROM",
                "langLabel", "Se for ROM traduzida, idioma:",
                "auto", "Detectar",
                "sending", "Enviando",
                "notNeeded", "O relógio já tem a ROM.",
                "notRom", "Isso não é uma ROM de Pokémon de Game Boy ou GBA.",
                "notFireRed", "Não é Pokémon FireRed.",
                "okGame", "ROM recebida! Olhe o relógio.",
                "okLang", "ROM de idioma recebida",
                "whichLang", "ROM traduzida: escolha o idioma e envie de novo.",
                "esOfficial", "A FireRed espanhola oficial ainda não é suportada.",
                "cut", "O envio foi interrompido. Tente de novo.",
                "resume", "Conexão oscilou. Retomando de onde parou...",
                "noSpace", "Não deu para salvar no relógio (espaço?).",
                "busy", "O relógio está recebendo outro arquivo. Espere e tente de novo.",
                "whichLangName", "ROM traduzida: deixe o idioma no nome do arquivo (ex.: firered_ptbr.gba) e envie de novo.");
        lang("es",
                "title", "Enviar un juego al reloj",
                "hint", "Elige la ROM de un juego que tengas: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) o FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), versión USA. También vale la FireRed traducida (PT-BR, ES, FR, IT), para jugar en el idioma del reloj.",
                "pick", "Elegir archivo ROM",
                "langLabel", "Si es una ROM traducida, idioma:",
                "auto", "Detectar",
                "sending", "Enviando",
                "notNeeded", "El reloj ya tiene la ROM.",
                "notRom", "No es una ROM de Pokémon de Game Boy o GBA.",
                "notFireRed", "No es Pokémon FireRed.",
                "okGame", "¡ROM recibida! Mira el reloj.",
                "okLang", "ROM de idioma recibida",
                "whichLang", "ROM traducida: elige el idioma y envíala otra vez.",
                "esOfficial", "La FireRed española oficial aún no es compatible.",
                "cut", "El envío se interrumpió. Inténtalo de nuevo.",
                "resume", "La conexión falló. Retomando donde se detuvo...",
                "noSpace", "No se pudo guardar en el reloj (¿espacio?).",
                "busy", "El reloj está recibiendo otro archivo. Espera y vuelve a intentarlo.",
                "whichLangName", "ROM traducida: pon el idioma en el nombre del archivo (ej.: firered_es.gba) y envíala otra vez.");
        lang("en",
                "title", "Send a game to the watch",
                "hint", "Pick the ROM of a game you own: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) or FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), USA version. A translated FireRed (PT-BR, ES, FR, IT) works too, so the game opens in the watch's language.",
                "pick", "Choose ROM file",
                "langLabel", "If it is a translated ROM, language:",
                "auto", "Detect",
                "sending", "Sending",
                "notNeeded", "The watch already has the ROM.",
                "notRom", "That is not a Game Boy or GBA Pokémon ROM.",
                "notFireRed", "That is not Pokémon FireRed.",
                "okGame", "ROM received! Look at the watch.",
                "okLang", "Language ROM received",
                "whichLang", "Translated ROM: pick its language and send it again.",
                "esOfficial", "The official Spanish FireRed is not supported yet.",
                "cut", "The transfer was cut off. Try again.",
                "resume", "Connection dropped. Resuming where it stopped...",
                "noSpace", "Could not save it on the watch (space?).",
                "busy", "The watch is receiving another file. Wait and try again.",
                "whichLangName", "Translated ROM: put its language in the file name (e.g. firered_ptbr.gba) and send it again.");
        lang("fr",
                "title", "Envoyer un jeu à la montre",
                "hint", "Choisissez la ROM d'un jeu que vous possédez : Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) ou FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), version USA. Une FireRed traduite (PT-BR, ES, FR, IT) est aussi acceptée, pour jouer dans la langue de la montre.",
                "pick", "Choisir le fichier ROM",
                "langLabel", "Si c'est une ROM traduite, langue :",
                "auto", "Détecter",
                "sending", "Envoi",
                "notNeeded", "La montre a déjà la ROM.",
                "notRom", "Ce n'est pas une ROM Pokémon Game Boy ou GBA.",
                "notFireRed", "Ce n'est pas Pokémon FireRed.",
                "okGame", "ROM reçue ! Regardez la montre.",
                "okLang", "ROM de langue reçue",
                "whichLang", "ROM traduite : choisissez la langue et renvoyez-la.",
                "esOfficial", "La FireRed espagnole officielle n'est pas encore prise en charge.",
                "cut", "L'envoi a été interrompu. Réessayez.",
                "resume", "Connexion perdue. Reprise là où l'envoi s'est arrêté...",
                "noSpace", "Impossible d'enregistrer sur la montre (espace ?).",
                "busy", "La montre reçoit déjà un autre fichier. Patientez et réessayez.",
                "whichLangName", "ROM traduite : mettez la langue dans le nom du fichier (ex. : firered_fr.gba) et renvoyez-la.");
        lang("it",
                "title", "Invia un gioco all'orologio",
                "hint", "Scegli la ROM di un gioco che possiedi: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) o FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), versione USA. È accettata anche la FireRed tradotta (PT-BR, ES, FR, IT), per giocare nella lingua dell'orologio.",
                "pick", "Scegli il file ROM",
                "langLabel", "Se è una ROM tradotta, lingua:",
                "auto", "Rileva",
                "sending", "Invio",
                "notNeeded", "L'orologio ha già la ROM.",
                "notRom", "Non è una ROM Pokémon per Game Boy o GBA.",
                "notFireRed", "Non è Pokémon FireRed.",
                "okGame", "ROM ricevuta! Guarda l'orologio.",
                "okLang", "ROM della lingua ricevuta",
                "whichLang", "ROM tradotta: scegli la lingua e inviala di nuovo.",
                "esOfficial", "La FireRed spagnola ufficiale non è ancora supportata.",
                "cut", "L'invio si è interrotto. Riprova.",
                "resume", "Connessione persa. Riprendo da dove si era fermato...",
                "noSpace", "Impossibile salvare sull'orologio (spazio?).",
                "busy", "L'orologio sta ricevendo un altro file. Attendi e riprova.",
                "whichLangName", "ROM tradotta: metti la lingua nel nome del file (es.: firered_it.gba) e inviala di nuovo.");
        lang("de",
                "title", "Ein Spiel an die Uhr senden",
                "hint", "Wähle die ROM eines Spiels, das du besitzt: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) oder FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), US-Version. Eine übersetzte FireRed (PT-BR, ES, FR, IT) geht auch, damit das Spiel in der Sprache der Uhr startet.",
                "pick", "ROM-Datei wählen",
                "langLabel", "Bei einer übersetzten ROM, Sprache:",
                "auto", "Erkennen",
                "sending", "Senden",
                "notNeeded", "Die Uhr hat die ROM schon.",
                "notRom", "Das ist keine Pokémon-ROM für Game Boy oder GBA.",
                "notFireRed", "Das ist nicht Pokémon FireRed.",
                "okGame", "ROM empfangen! Schau auf die Uhr.",
                "okLang", "Sprach-ROM empfangen",
                "whichLang", "Übersetzte ROM: Sprache wählen und nochmal senden.",
                "esOfficial", "Die offizielle spanische FireRed wird noch nicht unterstützt.",
                "cut", "Die Übertragung brach ab. Nochmal versuchen.",
                "resume", "Verbindung unterbrochen. Es geht dort weiter, wo es aufhörte...",
                "noSpace", "Konnte nicht auf der Uhr speichern (Speicher?).",
                "busy", "Die Uhr empfängt gerade eine andere Datei. Kurz warten und nochmal versuchen.",
                "whichLangName", "Übersetzte ROM: Sprache in den Dateinamen schreiben (z. B. firered_ptbr.gba) und nochmal senden.");
        lang("ru",
                "title", "Отправить игру на часы",
                "hint", "Выберите ROM своей игры: Pokémon Red, Blue, Yellow, Gold, Silver, Crystal (.gb/.gbc) или FireRed, LeafGreen, Ruby, Sapphire, Emerald (.gba), версия USA. Подойдёт и переведённая FireRed (PT-BR, ES, FR, IT), чтобы игра шла на языке часов.",
                "pick", "Выбрать файл ROM",
                "langLabel", "Если ROM переведён, язык:",
                "auto", "Определить",
                "sending", "Отправка",
                "notNeeded", "На часах уже есть ROM.",
                "notRom", "Это не ROM Pokémon для Game Boy или GBA.",
                "notFireRed", "Это не Pokémon FireRed.",
                "okGame", "ROM получен! Посмотрите на часы.",
                "okLang", "ROM языка получен",
                "whichLang", "Переведённый ROM: выберите язык и отправьте снова.",
                "esOfficial", "Официальная испанская FireRed пока не поддерживается.",
                "cut", "Передача прервалась. Попробуйте снова.",
                "resume", "Связь прервалась. Продолжаю с места остановки...",
                "noSpace", "Не удалось сохранить на часах (место?).",
                "busy", "Часы уже принимают другой файл. Подождите и попробуйте снова.",
                "whichLangName", "Переведённый ROM: укажите язык в имени файла (напр. firered_ptbr.gba) и отправьте снова.");
    }

    static String t(String lang, String key) {
        Map<String, String> m = T.get(lang);
        String v = m != null ? m.get(key) : null;
        if (v == null) v = T.get("en").get(key);
        return v != null ? v : key;
    }

    private static String esc(String s) {
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;");
    }

    static String html(String lang) {
        return "<!doctype html><html lang=\"" + esc(lang) + "\"><head><meta charset=\"utf-8\">"
                + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
                + "<title>" + esc(t(lang, "title")) + "</title><style>"
                + "body{margin:0;font-family:system-ui,sans-serif;background:#111;color:#eee;display:flex;justify-content:center}"
                + "main{max-width:420px;width:100%;padding:24px 16px;box-sizing:border-box}"
                + "h1{font-size:22px;margin:0 0 12px}p{line-height:1.45;color:#bbb;font-size:15px}"
                + "label.btn{display:block;text-align:center;background:#e2532f;color:#fff;font-weight:600;"
                + "padding:16px;border-radius:12px;margin:20px 0;font-size:17px;cursor:pointer}"
                + "input[type=file]{display:none}select{font-size:15px;padding:6px;border-radius:8px;margin-left:6px}"
                + ".bar{height:10px;background:#333;border-radius:5px;overflow:hidden;margin-top:18px;display:none}"
                + ".bar div{height:100%;width:0;background:#e2532f}#msg{margin-top:14px;font-size:16px;min-height:1.4em}"
                + ".ok{color:#7ddc7d}.err{color:#ff7b6b}</style></head><body><main>"
                + "<h1>" + esc(t(lang, "title")) + "</h1>"
                + "<p>" + esc(t(lang, "hint")) + "</p>"
                + "<label class=\"btn\">" + esc(t(lang, "pick")) + "<input id=\"f\" type=\"file\" accept=\".gb,.gbc,.gba,application/octet-stream\"></label>"
                + "<p>" + esc(t(lang, "langLabel")) + "<select id=\"l\"><option value=\"\">" + esc(t(lang, "auto")) + "</option>"
                + "<option value=\"pt\">Português (BR)</option><option value=\"es\">Español</option>"
                + "<option value=\"fr\">Français</option><option value=\"it\">Italiano</option></select></p>"
                + "<div class=\"bar\" id=\"b\"><div id=\"p\"></div></div><div id=\"msg\"></div>"
                + "<script>"
                + "var S=" + jsString(t(lang, "sending")) + ",RT=" + jsString(t(lang, "resume"))
                + ",C=" + jsString(t(lang, "cut")) + ",E=encodeURIComponent;"
                // Resumable: a cut upload asks the watch how much it has (/have) and
                // continues from there, retrying for a while (Wi-Fi blip, a screen off).
                + "document.getElementById('f').onchange=function(){var f=this.files[0];if(!f)return;this.value='';"
                + "var m=document.getElementById('msg'),b=document.getElementById('b'),p=document.getElementById('p'),"
                + "lg=document.getElementById('l').value,tries=0;"
                + "function fin(ok,t){m.className=ok?'ok':'err';m.textContent=t;p.style.width=ok?'100%':'0';}"
                + "m.className='';m.textContent=S+'...';b.style.display='block';p.style.width='0';"
                + "(function next(pos){var x=new XMLHttpRequest(),lastP=Date.now(),gone=false;"
                + "x.open('POST','/upload?name='+E(f.name)+'&lang='+lg+'&size='+f.size+'&pos='+pos);"
                + "var wd=setInterval(function(){if(Date.now()-lastP>20000)x.abort();},2000);"
                + "function again(){if(gone)return;gone=true;clearInterval(wd);if(++tries>30){fin(false,C);return;}"
                + "m.className='';m.textContent=RT;"
                + "setTimeout(function ask(){var h=new XMLHttpRequest();"
                + "h.open('GET','/have?name='+E(f.name)+'&size='+f.size+'&t='+Date.now());h.timeout=8000;"
                + "h.onload=function(){var r={};try{r=JSON.parse(h.responseText)}catch(e){}next(r.have||0);};"
                + "h.onerror=h.ontimeout=function(){if(++tries>30){fin(false,C);return;}setTimeout(ask,Math.min(5000,500*tries));};"
                + "h.send();},Math.min(5000,500*tries));}"
                + "x.upload.onprogress=function(e){lastP=Date.now();if(e.lengthComputable){"
                + "var k=Math.min(99,Math.floor((pos+e.loaded)*100/f.size));p.style.width=k+'%';m.textContent=S+' '+k+'%';}};"
                + "x.onload=function(){clearInterval(wd);if(gone)return;var r={};"
                + "try{r=JSON.parse(x.responseText)}catch(e){r={ok:false,msg:String(x.status)}}"
                + "if(!r.ok&&r.retry){again();return;}gone=true;fin(r.ok,r.msg);};"
                + "x.onerror=x.ontimeout=x.onabort=again;x.send(pos?f.slice(pos):f);})(0);};"
                + "</script></main></body></html>";
    }

    private static String jsString(String s) {
        return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("</", "<\\/") + "\"";
    }
}
