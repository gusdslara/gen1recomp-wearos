# dev-rom (não é mais usada pelos builds)

**Nenhum build leva ROM**, nem o debug. Esta pasta não entra no `game.love` nem no APK,
mesmo que tenha um `.gba` dentro (`*.gba` continua no `.gitignore`).

Para testar num relógio de desenvolvimento, mande a sua **Pokémon FireRed (USA) v1.0**
(`.gba`, SHA-1 `41cb23d8dccc8ebd7c649cd8fbb58eeace6e2fdc`) como um jogador faria: pela tela
"Envie a ROM" (Wi-Fi, rede do relógio ou app do celular) ou com `adb push` na pasta de
arquivos do app:

```bat
adb push "FireRed.gba" /sdcard/Android/data/com.wearports.firered/files/save/pokemon-love2d/
```

No próximo start (ou na hora, se a tela de espera estiver aberta) o relógio importa a ROM
e entra no jogo.
