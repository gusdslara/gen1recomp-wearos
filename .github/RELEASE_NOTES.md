**FireRed for Wear OS {{VERSION}}**: the gen1recomp engine (a native Lua/LÖVE re-creation of the Gen 1–3 Pokémon games) on round smartwatch screens, plus the same game for Android phones, desktop, iOS and Linux handhelds.

> [!IMPORTANT]
> **No ROM is included.** Every build asks for a ROM you dumped yourself from a cartridge you own: `.gba` for FireRed / LeafGreen / Emerald / Ruby / Sapphire, `.gb` / `.gbc` for Red / Blue / Yellow / Gold / Silver / Crystal.

## Downloads

| Device | File | Notes |
| --- | --- | --- |
| **Wear OS watch** (Wear OS 3+, Galaxy Watch 4+, Pixel Watch) | `firered-wearos-{{VERSION}}-watch.apk` | Install with `adb install` or a sideload app such as Bugjaeger / Wear Installer. |
| **Android phone or tablet** (Android 5+) | `gen1recomp-{{VERSION}}-phone.apk` | The game on the phone: pick your ROM in the app. Separate from the companion below. |
| **Android phone** (optional) | `firered-wearos-{{VERSION}}-phone-companion.apk` | Sends your ROM to the watch over Wi-Fi or Bluetooth. Install only alongside the watch APK from the same release. |
| Windows 10/11 x64 | `gen1recomp-{{VERSION}}-windows-x64.zip` | Unzip and run `gen1recomp.exe`. The binary is unsigned, so SmartScreen may warn: *More info → Run anyway*. |
| macOS 11+ (Apple Silicon / Intel) | `gen1recomp-{{VERSION}}-macos.zip` | Not notarized: right-click the app → *Open* the first time, or run `xattr -dr com.apple.quarantine gen1recomp.app`. |
| Linux x86_64 | `gen1recomp-{{VERSION}}-linux-x86_64.AppImage` / `gen1recomp-{{VERSION}}-linux.flatpak` | `chmod +x` the AppImage, or `flatpak install --user gen1recomp-{{VERSION}}-linux.flatpak`. |
| Linux arm64 (Raspberry Pi 4/5, ARM laptops) | `gen1recomp-{{VERSION}}-linux-arm64.AppImage` | |
| iPhone / iPad (iOS 15+) | `gen1recomp-{{VERSION}}-ios-unsigned.ipa` | **Unsigned.** Sideload with AltStore, Sideloadly or TrollStore, which sign it with your own Apple ID. |
| Anbernic RG34XXSP (Stock OS 64-bit mod) | `gen1recomp-{{VERSION}}-rg34xxsp-stockos64-mod.zip` | See `docs/anbernic-rg34xxsp.md`. |
| Linux ARM handhelds / SBCs with PortMaster | `gen1recomp-{{VERSION}}-sbc-portmaster.zip` | See `docs/linux-arm-sbc.md`. |
| Any system with LÖVE 11.5 | `gen1recomp-{{VERSION}}.love` | `love gen1recomp-{{VERSION}}.love` |

Switch / PS4 homebrew packages are attached only when their experimental build succeeded.

Verify downloads with `sha256sum -c SHA256SUMS.txt`.

## New in 1.0.5

- **Phone and tablet app.** Choose your ROM with the system file picker; the app checks it, imports it once and opens the game, with on-screen buttons or a gamepad. Runs on 32-bit and 64-bit devices.
- **A picked file always gets an answer.** Choosing a file that is not a supported ROM now says why; before, a phone showed nothing.
- **`./build-with-rom.sh`.** Put your ROM in the root of the repository and it does the import on the computer and builds an APK for your own use, for the phone or the watch. Never publish that APK: it has data from your ROM inside.

## Upgrading the watch app

The watch and phone APKs are now signed with this project's **release key**. Earlier test builds were signed with a debug key, and Android will not update across keys: **uninstall the old FireRed app from the watch (and the phone companion, if you had it) once**, then install these. Uninstalling removes the app's data, so back up your save first and push it back afterwards:

```sh
adb pull /sdcard/Android/data/com.wearports.firered/files/save/ firered-save-backup/
# after installing the new APK:
adb push firered-save-backup/save/. /sdcard/Android/data/com.wearports.firered/files/save/
```

## New launcher

This fork has its own launcher (the upstream one is proprietary and is not shipped). First launch shows *Send a game*; whatever supported ROM you send opens. With one game the app opens straight into its most recent save; with several, a game list. In game, hold **two fingers still** (or press F1 / gamepad Guide) for the drawer: saves, new game, games, send another game, About.

## Watch controls (summary)

Swipe to walk (hold to keep walking, drag far to run), tap right half = **A**, left half = **B**, bottom = **START**, top = **SELECT** / **L** / **R**, rotate the bezel or crown to scroll menus or zoom the map, double tap with three fingers to toggle the 3D voxel view, hold two fingers still for the menu. Full table in the README.

## Legal

This is an unofficial, non-commercial fan project. It is **not affiliated with, endorsed or sponsored by Nintendo, Creatures Inc. or GAME FREAK inc.** Pokémon and all related names, characters and trademarks are the property of their respective owners. The builds contain no ROM data and no graphics, music or other assets extracted from a ROM; the game code is a hand-written re-implementation (ported from the community disassemblies) and the game data is read at runtime from your own legally obtained cartridge dump. Do not ask for ROMs.

Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC (https://github.com/bryanthaboi/gen1recomp). Licensed under GPLv3 with the additional terms in `LICENSE.MD`.
