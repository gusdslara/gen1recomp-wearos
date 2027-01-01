# FireRed for Wear OS

[![Release](https://img.shields.io/github/v/release/gusdslara/gen1recomp-wearos?display_name=tag&sort=semver)](https://github.com/gusdslara/gen1recomp-wearos/releases/latest)
[![CI](https://github.com/gusdslara/gen1recomp-wearos/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/gusdslara/gen1recomp-wearos/actions/workflows/ci.yml)
[![License: GPL-3.0 + terms](https://img.shields.io/badge/license-GPLv3%20%2B%20additional%20terms-blue)](LICENSE.MD)
![Platforms](https://img.shields.io/badge/releases-Wear%20OS%20%7C%20Android-informational)

**This is an unofficial fork. Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC
(https://github.com/bryanthaboi/gen1recomp).** The engine and the game work are theirs: for those, and for desktop,
iOS and handheld builds, go to the original. Our version adds:

- a **Wear OS front end**: a renderer for round screens, full-screen gestures, bezel and crown input;
- **ROM transfer to the watch** by QR code, by the watch's own network, or from a phone companion app;
- **our own launcher**, for the watch and for a separate Android phone app;
- a script to [prepare your ROM on a computer](#build-with-your-own-rom-on-a-computer) for slow devices.

> **Bring your own ROM.** We do not host, include, send or link to ROMs. You need a dump of a cartridge you own (USA
> versions): Red, Blue, Yellow, Gold, Silver, Crystal, FireRed, LeafGreen, Ruby, Sapphire or Emerald.
> FireRed (USA) v1.0 is SHA-1 `41cb23d8dccc8ebd7c649cd8fbb58eeace6e2fdc`; FireRed also has watch
> translations (PT-BR, ES, FR, IT) from a translated ROM.

> **Not a recompilation, and not an emulator.** Despite the upstream name, the engine is a rewrite in Lua that
> reads maps, scripts, graphics and sound from your ROM; no code of the cartridge is translated or run.

A smartwatch port of the native Lua / [LÖVE](https://love2d.org) re-creation of the
Generation 1–3 Pokémon games. It plays **FireRed** (and the other games gen1recomp supports) on round Wear OS screens (Galaxy Watch 4 and newer,
Pixel Watch, other Wear OS 3+ watches) with full-screen gesture controls, bezel/crown input, a
round-screen renderer and an optional 3D voxel view. It also runs on Android phones and tablets, and the
source still builds for desktop, iOS and Linux handhelds.

<p align="center">
  <img src="docs/images/watch_firered_controls_demo.png" alt="FireRed running on a round Wear OS watch, with the on-rim button indicators and the 3D voxel view" width="800">
</p>

## Download

Grab the latest build from **[Releases](https://github.com/gusdslara/gen1recomp-wearos/releases/latest)**.

| Device | Asset |
| --- | --- |
| Wear OS watch (Wear OS 3+, API 30+) | `firered-wearos-<version>-watch.apk` |
| Android phone or tablet (Android 5+, API 21+) | `firered-<version>-phone.apk` |
| Android phone, optional ROM sender for the watch | `firered-wearos-<version>-phone-companion.apk` |

Releases carry the Android and Wear OS apps only. For Windows, macOS, Linux, iOS and Linux handhelds, use the
builds of the upstream project, [gen1recomp](https://github.com/bryanthaboi/gen1recomp), or build from this
repository.

The Android APKs run on 32-bit (`armeabi-v7a`) and 64-bit (`arm64-v8a`) devices.

Every release ships a `SHA256SUMS.txt` (`sha256sum -c SHA256SUMS.txt`).

### Play on a phone or tablet

Install `firered-<version>-phone.apk`, open it, tap **Choose a ROM** and pick your own `.gba`, `.gbc` or
`.gb` file (a `.zip` with one inside also works). The app checks it by SHA-1, decodes it once into a private
cache and opens the game. Neither the ROM you picked nor its data leaves the phone; the working copy is deleted
when the import ends. Next time it opens straight into your most recent save.

On-screen buttons appear on touch and hide with a gamepad. Hold **two fingers still** for the drawer (saves, new
game, games, add a game). The phone game (`com.gusdslara.firered`) and the watch companion are separate apps
and can be installed side by side.

### Install on the watch

1. On the watch: *Settings → About watch → Software* → tap *Software version* 5 times, then
   *Developer options → ADB debugging* and *Debug over Wi-Fi*.
2. On the computer (Android platform-tools):
   ```sh
   adb pair <watch-ip>:<pair-port>      # code shown on the watch
   adb connect <watch-ip>:<port>
   adb install firered-wearos-<version>-watch.apk
   ```
   Phone-only alternatives: *Bugjaeger*, *Wear Installer*.
3. Optionally install `firered-wearos-<version>-phone-companion.apk` on the paired phone.

**Coming from an older test build?** The APKs are now signed with the project's release key, so
Android will not update a debug-signed install. Back up the save
(`adb pull /sdcard/Android/data/com.wearports.firered/files/save/`), uninstall the old app once,
install the new one and push the save back.

### The launcher

This fork ships its own launcher (`src/shell/`); the upstream launcher is proprietary and not part of
this repository (see [License and legal](#license-and-legal)).

- **First launch**: the *Send a game* screen. Whatever supported ROM arrives is imported and opens.
- **One game imported**: the app opens straight into it, on its most recent save.
- **Several games**: a game list (most recently played first). Tap a game to continue its newest
  save; hold it (or right-click on desktop) for its saves, *New game*, *Add a game* and *About*.
- **In game**: hold **two fingers still** on the screen (watch, phone), press **F1** or the gamepad
  **Guide** button, or hold gamepad **Back**, to open the drawer: back to the game, load another save,
  new game, the game list, send another game, About. Anything that would drop unsaved progress asks first.
- Crown / bezel and mouse wheel scroll, swipe right goes back, keyboard and gamepad move a focus ring.

### Send a game to the watch

The *Send a game* screen listens on every channel at once:

- **Wi-Fi + QR**: a phone or PC on the same network (no internet needed, a phone hotspot works)
  opens the page from the QR code and uploads the ROM (`.gb`, `.gbc` or `.gba`).
- **Watch network**: long-press the screen and the watch opens its own Wi-Fi network
  (LocalOnlyHotspot); scan the two QR codes it shows.
- **Phone companion app**: pick the file (or *Share* it to the app). It uses Wi-Fi when it can reach
  the watch and falls back to Wear OS Bluetooth.
- **Watch storage**: a ROM copied anywhere on the watch is found once *All files access* is granted.
- **adb**: `adb push FireRed.gba /sdcard/Android/data/com.wearports.firered/files/save/pokemon-love2d/`

The ROM is verified by SHA-1, decoded once into a private cache and never leaves the watch. To add
another game later, open the drawer (two fingers held still) and choose *Add a game*.

### iOS (unsigned .ipa)

Current releases do not carry an `.ipa`; the release workflow can build one, with code signing disabled. Install it with a tool that signs
it for you: [AltStore](https://altstore.io), [Sideloadly](https://sideloadly.io) (free Apple ID,
re-sign every 7 days) or TrollStore on supported iOS versions. See [docs/ios-install.md](docs/ios-install.md).

### Desktop and handhelds

Current releases do not carry these either; get them from the upstream project or build them. Unzip and run (`gen1recomp.exe`, `gen1recomp.app`, or `chmod +x` the AppImage). The launcher asks
for a ROM (*Choose a ROM*, or drop the file on the window); handheld instructions are in
[docs/anbernic-rg34xxsp.md](docs/anbernic-rg34xxsp.md) and [docs/linux-arm-sbc.md](docs/linux-arm-sbc.md).

## Watch controls

| Gesture | Action |
| --- | --- |
| Swipe up / down / left / right | D-pad (a quick swipe = one step or one menu item) |
| Swipe and hold | Keep walking; drag to steer like an analog stick |
| Keep dragging far from where the swipe started (overworld only) | Run (holds **B** for you) |
| Tap middle right / middle left | **A** / **B** |
| Tap bottom | **START** |
| Tap top left / centre / right | **L** / **SELECT** / **R** |
| Second finger while walking | Holds the button under it while the first finger keeps walking |
| Two fingers swiping left / right | **L** / **R** |
| Double tap with three fingers | Toggle the 3D voxel view |
| Hold two fingers still | Launcher drawer: saves, new game, games, send a game |
| Tap with four fingers | Diagnostics overlay |
| Rotate bezel / crown | Scroll menus, battle and lists; zoom the camera on the map |
| Back button | **START** |

Each press lights a short arc on the rim where that button lives. A summary of the controls is shown
for 7 seconds on launch.

## What the watch port adds

- **Round-screen renderer**: the map fills the whole circle; text, menus and battles are inscribed in
  it, with a blurred extension of the image around UI-only screens.
- **Gesture input engine** (`src/core/WatchGestures.lua`) with run, multi-touch and bezel support.
- **Battery profile** `watch`: 30 FPS, no shaders, screen can sleep after 60 s idle.
- **Own launcher** (`src/shell/`): round Wear OS lists, crown scrolling, swipe to go back, opens
  straight into the most recent save, and an in-game drawer.
- **Wireless ROM transfer** (`RomInbox.java`, `src/shell/WatchInbox.lua`, `mobile/android/companion/`).
- **3D voxel diorama** bundled as a mod (`mobile/android/wear/bundled-mods/`), loaded only when toggled.
- **Watch language** (pt-BR, es, en, fr, de, ru) for the port's own screens.

Every change to shared engine files is marked `WEAROS-PATCH`; nothing changes off the watch. Details:
[mobile/android/wear/README.md](mobile/android/wear/README.md) (Portuguese).

## Build with your own ROM on a computer

Use this when importing on the device is too slow (a watch takes much longer than a computer) or you would rather
not send the ROM to it. The computer imports the ROM and puts the result inside an APK of your own, which opens the
game without asking for a file.

1. Clone this repository and put your own ROM (`.gba`, `.gbc` or `.gb`, USA version) in its root folder.
2. Run `./build-with-rom.sh` (`--target phone|watch`, `--abi arm64-v8a|armeabi-v7a` and `--rom FILE` narrow it down).
3. Install the APK from `personal/`, or let the script do it: `./build-with-rom.sh --target watch --install SERIAL`
   (serials: `adb devices`).

Requirements: Linux or macOS, Python 3, JDK 17 or 21, Android SDK Platform 36, NDK 25.2.9519653 and LÖVE 11.5 (on
Linux x86_64 the script downloads the official one into `personal/`). The script says what is missing.

The personal APK contains data from your ROM: it is **for your own use, never publish it**
(`scripts/ci/check_no_game_data.sh` refuses it). It has the same package name as the public one, does not update
itself, and is signed with your debug key unless `WEAR_SIGNING_PROPERTIES` names another. Android will not install it
over a public APK signed with a different key. On its first start it copies the game data to its folder, which shows
the import screen for a moment.

## Build from source

Requirements: JDK 17, Android SDK Platform 36, Build-Tools 36, NDK 25.2.9519653.

```sh
cd mobile/android
./gradlew :wear:assembleDebug :companion:assembleDebug :phone:assembleDebug
adb install -r wear/build/outputs/apk/debug/wear-debug.apk
```

Release builds are signed by [`mobile/android/release-signing.gradle`](mobile/android/release-signing.gradle)
with a key kept outside the repository (`-PwearSigningProperties=/path/release.properties`, or the
`WEAR_KEYSTORE*` environment variables). Without a key they fall back to the debug key.
The version of the Android apps is in `mobile/android/VERSION`. `:phone` is this fork's phone app; `:app` is the
upstream one, kept as it is.

APKs signed locally never pass through the release workflow's checks, so open them before they go
anywhere (the script opens the `game.love` inside the APK and fails on any ROM, save or generated
cache file; the `:wear` build also runs `verifyGameLove` on its own `game.love`):

```sh
scripts/ci/check_no_game_data.sh mobile/android/wear/build/outputs/apk/release/*.apk \
  mobile/android/companion/build/outputs/apk/release/*.apk \
  mobile/android/phone/build/outputs/apk/release/*.apk
```

Auto-update: the watch, companion and phone APKs carry `mobile/android/gl-updater` (a copy of
`apps-hub/android/gl-updater`), which, when the app opens and a newer release build is on `apps.gustavolara.pro`, asks before
downloading it and installs it over the current one (same key, data kept). Desktop builds do not auto-update. Publish with
`../apps-hub/publish.py android gen1recomp-wearos-wear <watch.apk> --channel wearos`,
`../apps-hub/publish.py android gen1recomp-wearos-companion <companion.apk> --channel android` and
`../apps-hub/publish.py android firered-phone <phone.apk> --channel android`.

Desktop, iOS and handheld builds use the upstream scripts (`scripts/build.sh`, `scripts/build_ios.sh
--unsigned`, `build-rg34xxsp.sh`, …). Pushing a `vX.Y.Z` tag runs
[`.github/workflows/release.yml`](.github/workflows/release.yml), which tries to build every platform on GitHub
Actions. It has not completed for the recent versions, so the Android and Wear OS APKs are attached by hand with
`SHA256SUMS.txt`.

## Known limitations

- FireRed support in gen1recomp is still **beta** upstream.
- ROM transfer was tested on a Wear OS emulator. A full play session of the current release on a physical watch or
  phone is not on record yet; please report problems with the device model.
- A 3:2 screen never fits a circle entirely: UI-only screens are inscribed with a blurred border.
- The battle transition effect was designed for a full rectangle and may look slightly off.
- The 3D view drains the battery faster than 2D.

## Credits

- **Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC
  (https://github.com/bryanthaboi/gen1recomp).** The engine, ROM import logic, desktop/iOS/handheld
  build tooling and everything outside the Wear OS additions and the launcher come from that project.
- [pret](https://github.com/pret): the [pokered](https://github.com/pret/pokered),
  [pokecrystal](https://github.com/pret/pokecrystal), [pokeruby](https://github.com/pret/pokeruby),
  [pokeemerald](https://github.com/pret/pokeemerald) and [pokefirered](https://github.com/pret/pokefirered)
  disassemblies the engine is ported from.
- [LÖVE](https://love2d.org) (zlib), [SDL2](https://libsdl.org) (zlib), [LuaJIT](https://luajit.org) (MIT),
  [ZXing](https://github.com/zxing/zxing) (Apache-2.0), [librashader](https://github.com/SnowflakePowered/librashader),
  [Lucide](https://lucide.dev) icons (ISC), [Manrope](https://github.com/googlefonts/manrope) font (OFL 1.1).
- Wear OS port: [gusdslara](https://github.com/gusdslara).

## License and legal

GPLv3 with additional terms; read [LICENSE.MD](LICENSE.MD) in full. The upstream project's launcher
is proprietary (term 2) and is **not** included in this repository or in any build: the files it
lists (`LauncherView`, `LauncherSettings`, `OnlinePanel`, `CartLabelArt`, `CartShape`, `LauncherMods`,
the launcher UI of `RomImporter`, `assets/launcher/`, `assets/labels/`) were removed and replaced by
this fork's own launcher, written from scratch, which shows the credit required by term 1. Features
that only lived in the upstream launcher (online play lobby, mod browser and manager, skins, box/time
capsule, cloud sync UI, self-updater button) are not available in this fork's builds.

This is an unofficial, non-commercial fan project. It is **not affiliated with, endorsed or sponsored
by Nintendo, Creatures Inc. or GAME FREAK inc.** Pokémon and all related names, characters and
trademarks belong to their respective owners. The repository and the builds contain no ROM data and
no graphics, music or other assets extracted from a ROM; the game code is a hand-written
re-implementation ported from the community disassemblies, and the game data is read at runtime from
your own legally obtained cartridge dump. Please do not open issues asking for ROMs.
