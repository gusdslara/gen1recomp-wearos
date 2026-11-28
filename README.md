# FireRed for Wear OS

[![Release](https://img.shields.io/github/v/release/gusdslara/gen1recomp-wearos?display_name=tag&sort=semver)](https://github.com/gusdslara/gen1recomp-wearos/releases/latest)
[![CI](https://github.com/gusdslara/gen1recomp-wearos/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/gusdslara/gen1recomp-wearos/actions/workflows/ci.yml)
[![License: GPL-3.0 + terms](https://img.shields.io/badge/license-GPLv3%20%2B%20additional%20terms-blue)](LICENSE.MD)
![Platforms](https://img.shields.io/badge/platforms-Wear%20OS%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20iOS%20%7C%20handhelds-informational)

A smartwatch port of **gen1recomp**, the native Lua / [LÖVE](https://love2d.org) re-creation of the
Generation 1–3 Pokémon games. It plays **FireRed** on round Wear OS screens (Galaxy Watch 4 and newer,
Pixel Watch, other Wear OS 3+ watches) with full-screen gesture controls, bezel/crown input, a
round-screen renderer and an optional 3D voxel view. The same engine also builds for desktop, iOS and
Linux handhelds.

> **No ROM is included, and none is downloaded.** You need a dump of a cartridge you own. The watch
> accepts **Pokémon FireRed (USA) v1.0**, SHA-1 `41cb23d8dccc8ebd7c649cd8fbb58eeace6e2fdc`.

<p align="center">
  <img src="docs/images/watch_firered_controls_demo.png" alt="FireRed running on a round Wear OS watch, with the on-rim button indicators and the 3D voxel view" width="800">
</p>

## Download

Grab the latest build from **[Releases](https://github.com/gusdslara/gen1recomp-wearos/releases/latest)**.

| Device | Asset |
| --- | --- |
| Wear OS watch (Wear OS 3+, API 30+) | `firered-wearos-<version>-watch.apk` |
| Android phone, optional ROM sender | `firered-wearos-<version>-phone-companion.apk` |
| Windows 10/11 x64 | `gen1recomp-<version>-windows-x64.zip` |
| macOS 11+ | `gen1recomp-<version>-macos.zip` (not notarized) |
| Linux x86_64 | `…-linux-x86_64.AppImage` or `…-linux.flatpak` |
| Linux arm64 | `…-linux-arm64.AppImage` |
| iPhone / iPad (iOS 15+) | `…-ios-unsigned.ipa` (sideload, see below) |
| Anbernic RG34XXSP / PortMaster handhelds | `…-rg34xxsp-stockos64-mod.zip`, `…-sbc-portmaster.zip` |
| Anything with LÖVE 11.5 | `gen1recomp-<version>.love` |

Every release ships a `SHA256SUMS.txt` (`sha256sum -c SHA256SUMS.txt`).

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

### Send the ROM to the watch

On first launch the watch shows a round *Send the ROM* screen and listens on every channel at once:

- **Wi-Fi + QR**: a phone or PC on the same network (no internet needed, a phone hotspot works)
  opens the page from the QR code and uploads the `.gba`.
- **Watch network**: long-press the screen and the watch opens its own Wi-Fi network
  (LocalOnlyHotspot); scan the two QR codes it shows.
- **Phone companion app**: pick the file (or *Share* it to the app). It uses Wi-Fi when it can reach
  the watch and falls back to Wear OS Bluetooth.
- **Watch storage**: a `.gba` copied anywhere on the watch is found once *All files access* is granted.
- **adb**: `adb push FireRed.gba /sdcard/Android/data/com.wearports.firered/files/save/pokemon-love2d/`

The ROM is verified by SHA-1, decoded once into a private cache and never leaves the watch.

### iOS (unsigned .ipa)

The `.ipa` is built on GitHub Actions with code signing disabled. Install it with a tool that signs
it for you: [AltStore](https://altstore.io), [Sideloadly](https://sideloadly.io) (free Apple ID,
re-sign every 7 days) or TrollStore on supported iOS versions. See [docs/ios-install.md](docs/ios-install.md).

### Desktop and handhelds

Unzip and run (`gen1recomp.exe`, `gen1recomp.app`, or `chmod +x` the AppImage). The desktop builds
open the gen1recomp ROM picker; handheld instructions are in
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
- **Opens like a native app**: straight into CONTINUE (or the title screen), no launcher, EXIT closes it.
- **Wireless ROM transfer** (`RomInbox.java`, `src/core/WatchBoot.lua`, `mobile/android/companion/`).
- **3D voxel diorama** bundled as a mod (`mobile/android/wear/bundled-mods/`), loaded only when toggled.
- **Watch language** (pt-BR, es, en, fr, de, ru) for the port's own screens.

Every change to shared engine files is marked `WEAROS-PATCH`; nothing changes off the watch. Details:
[mobile/android/wear/README.md](mobile/android/wear/README.md) (Portuguese).

## Build from source

Requirements: JDK 17, Android SDK Platform 36, Build-Tools 36, NDK 25.2.9519653.

```sh
cd mobile/android
./gradlew :wear:assembleDebug :companion:assembleDebug
adb install -r wear/build/outputs/apk/debug/wear-debug.apk
```

Release builds are signed by [`mobile/android/release-signing.gradle`](mobile/android/release-signing.gradle)
with a key kept outside the repository (`-PwearSigningProperties=/path/release.properties`, or the
`WEAR_KEYSTORE*` environment variables). Without a key they fall back to the debug key.

Desktop, iOS and handheld builds use the upstream scripts (`scripts/build.sh`, `scripts/build_ios.sh
--unsigned`, `build-rg34xxsp.sh`, …). Pushing a `vX.Y.Z` tag runs
[`.github/workflows/release.yml`](.github/workflows/release.yml), which builds every platform on GitHub
Actions and publishes the release with `SHA256SUMS.txt`.

## Known limitations

- FireRed support in gen1recomp is still **beta** upstream.
- A 3:2 screen never fits a circle entirely: UI-only screens are inscribed with a blurred border.
- The battle transition effect was designed for a full rectangle and may look slightly off.
- The 3D view drains the battery faster than 2D.

## Credits

- **Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC
  (https://github.com/bryanthaboi/gen1recomp).** The engine, ROM importer, desktop/iOS/handheld build
  tooling and everything outside the Wear OS additions come from that project.
- [pret](https://github.com/pret): the [pokered](https://github.com/pret/pokered),
  [pokecrystal](https://github.com/pret/pokecrystal), [pokeruby](https://github.com/pret/pokeruby),
  [pokeemerald](https://github.com/pret/pokeemerald) and [pokefirered](https://github.com/pret/pokefirered)
  disassemblies the engine is ported from.
- [LÖVE](https://love2d.org) (zlib), [SDL2](https://libsdl.org) (zlib), [LuaJIT](https://luajit.org) (MIT),
  [ZXing](https://github.com/zxing/zxing) (Apache-2.0), [librashader](https://github.com/SnowflakePowered/librashader).
- Wear OS port: [gusdslara](https://github.com/gusdslara).

## License and legal

GPLv3 with additional terms; read [LICENSE.MD](LICENSE.MD) in full. In particular, the upstream
project's launcher files are **not** GPL-licensed (term 2).

This is an unofficial, non-commercial fan project. It is **not affiliated with, endorsed or sponsored
by Nintendo, Creatures Inc. or GAME FREAK inc.** Pokémon and all related names, characters and
trademarks belong to their respective owners. The repository and the builds contain no ROM data and
no graphics, music or other assets extracted from a ROM; the game code is a hand-written
re-implementation ported from the community disassemblies, and the game data is read at runtime from
your own legally obtained cartridge dump. Please do not open issues asking for ROMs.
