# ROMs de referência para as traduções (só no seu PC)

Esta pasta **não entra em nenhum build** (nem debug, nem release): nenhum APK leva ROM.
`*.gba` já está no `.gitignore`. A ferramenta de receitas lê daqui e gera só tabelas de
endereços; nenhum texto das ROMs vai para o app.

Para ver o jogo no idioma do relógio de desenvolvimento, mande a ROM do idioma como um
jogador faria (tela "Envie a ROM" ou app do celular; o nome do arquivo indica o idioma) ou
com `adb push` para a pasta `idioma/` do save:

```bat
adb push firered_ptbr.gba /sdcard/Android/data/com.wearports.firered/files/save/pokemon-love2d/idioma/
```

| Arquivo | ROM | Código no cabeçalho |
| --- | --- | --- |
| `firered_es.gba` | a ROM USA 1.0 com um patch de tradução espanhol aplicado (a cópia atual é essa, não a oficial BPRS) | BPRE |
| `firered_fr.gba` | Pokemon - Version Rouge Feu (France) | BPRF |
| `firered_de.gba` | Pokemon - Feuerrote Edition (Germany) | BPRD |
| `firered_it.gba` *(opcional)* | Pokemon - Versione Rosso Fuoco (Italy) | BPRI |
| `firered_ptbr.gba` + o patch (`.ips`/`.ups`) | a ROM USA 1.0 com um patch de tradução PT-BR aplicado | BPRE |
| `firered_ru.gba` + o patch *(opcional)* | a ROM USA 1.0 com um patch de tradução russo aplicado | BPRE |

A ferramenta também usa a ROM americana (Pokemon - FireRed Version (USA), 1.0); deixe-a onde
o `spike.py` procura (topo do arquivo).
Para os patches de fãs, deixe junto um `.txt` com o nome do grupo e a versão do patch.
