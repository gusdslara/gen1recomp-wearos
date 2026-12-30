#!/usr/bin/env bash
# Builds a personal APK with the game data of your own ROM already prepared inside.
# See "Build with your own ROM on a computer" in README.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$ROOT/personal"
WORK="$OUT/.work"
TOOLS="$OUT/.tools"
ANDROID="$ROOT/mobile/android"
NDK_VERSION="$(sed -n "s/^ *ndkVersion *'\(.*\)'.*/\1/p" "$ANDROID/phone/build.gradle")"
MARKER=PERSONAL_BUILD_DO_NOT_SHARE.txt
LOVE_URL=https://github.com/love2d/love/releases/download/11.5/love-11.5-x86_64.AppImage
LOVE_SHA256=65a673406431eff7167a15a032bf7a2e4ba50108e091eb7b176465831f9b5e00

usage() {
    cat <<'EOF'
usage: ./build-with-rom.sh [--target phone|watch|all] [--abi arm64-v8a|armeabi-v7a|all]
                           [--rom FILE] [--install SERIAL]

Put your own ROM (.gba, .gbc or .gb, USA version, e.g. FireRed) in this folder first.

  --target   which app to build (default: all)
  --abi      which processor to build for (default: all)
  --rom      use this ROM instead of looking for one here
  --install  install on this device (serial from: adb devices)

Result: personal/*-personal.apk, for your own use only. Do not publish it.
Signed with the debug key; set WEAR_SIGNING_PROPERTIES to use your release key.
EOF
}

die() { echo "ERROR: $*" >&2; exit 1; }
say() { echo "== $*"; }

TARGET=all; ABI=all; ROM=""; SERIAL=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --target|--abi|--rom|--install)
            [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value"
            case "$1" in
                --target) TARGET="$2" ;;
                --abi) ABI="$2" ;;
                --rom) ROM="$2" ;;
                --install) SERIAL="$2" ;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "unknown option: $1" ;;
    esac
done
case "$TARGET" in phone|watch|all) ;; *) die "--target must be phone, watch or all" ;; esac
case "$ABI" in arm64-v8a|armeabi-v7a|all) ;; *) die "--abi must be arm64-v8a, armeabi-v7a or all" ;; esac
command -v python3 >/dev/null || die "python3 is needed."

# --- 1. The ROM -----------------------------------------------------------------------------------

if [[ -z "$ROM" ]]; then
    roms=()
    while IFS= read -r -d '' f; do roms+=("$f"); done < <(find "$ROOT" -maxdepth 1 \( -type f -o -type l \) \
        \( -iname '*.gba' -o -iname '*.gbc' -o -iname '*.gb' \) -print0 | sort -z)
    if [[ ${#roms[@]} -eq 0 ]]; then
        die "no ROM found. Put your own .gba, .gbc or .gb (USA version, e.g. FireRed) in
  $ROOT
and run ./build-with-rom.sh again (or pass --rom FILE)."
    fi
    if [[ ${#roms[@]} -gt 1 ]]; then
        printf '  %s\n' "${roms[@]##*/}" >&2
        die "more than one ROM here (listed above). Keep only one, or choose with --rom FILE."
    fi
    ROM="${roms[0]}"
fi
[[ -f "$ROM" ]] || die "ROM not found: $ROM"
ROM="$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM")"

# Same SHA-1 list the importer uses; the import itself checks again.
# (GEN1_TEST_*: made-up files of scripts/test_personal_build.sh.)
python3 -I - "$ROM" "${GEN1_TEST_VERSIONS:-$ROOT/src/core/GameVersion.lua}" <<'PY' || die "$(basename "$ROM") was refused (reason above)."
import hashlib, os, re, sys
rom, versions = sys.argv[1:]
known = set(re.findall(r'sha1 = "([0-9a-f]{40})"', open(versions, encoding="utf-8").read()))
if os.path.getsize(rom) > 32 << 20:
    sys.exit("This file is too big for a Game Boy or Game Boy Advance ROM.")
sha1 = hashlib.sha1(open(rom, "rb").read()).hexdigest()
if sha1 not in known:
    sys.exit(f"Not a supported ROM (SHA-1 {sha1}).\n"
             "A clean dump of a USA cartridge is needed: Red, Blue, Yellow, Gold, Silver, Crystal, FireRed,\n"
             "LeafGreen, Ruby, Sapphire or Emerald. Extract it first if it is in a .zip.")
PY

# --- 2. What this computer needs ------------------------------------------------------------------

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$SDK" && -f "$ANDROID/local.properties" ]]; then SDK="$(sed -n 's/^sdk\.dir=//p' "$ANDROID/local.properties")"; fi
if [[ -z "$SDK" ]]; then
    for d in "$HOME/Android/Sdk" "$HOME/Library/Android/sdk"; do [[ -d "$d" ]] && SDK="$d" && break; done
fi
if [[ -n "${JAVA_HOME:-}" ]]; then JAVAC="$JAVA_HOME/bin/javac"; else JAVAC="$(command -v javac || true)"; fi

missing=()
java_major=""
if [[ -n "$JAVAC" && -x "$JAVAC" ]]; then java_major="$("$JAVAC" -version 2>&1 | sed -n 's/^javac \([0-9]*\).*/\1/p')"; fi
[[ "$java_major" == 17 || "$java_major" == 21 ]] || missing+=("JDK 17 or 21 (found: ${java_major:-none}); set JAVA_HOME")
if [[ -z "$SDK" || ! -d "$SDK" ]]; then
    missing+=("the Android SDK; set ANDROID_HOME")
else
    [[ -d "$SDK/platforms/android-36" ]] || missing+=("Android platform 36 (sdkmanager \"platforms;android-36\")")
    [[ -d "$SDK/ndk/$NDK_VERSION" ]] || missing+=("NDK $NDK_VERSION (sdkmanager \"ndk;$NDK_VERSION\")")
fi
# LÖVE 11.5 runs the import on the computer. $LOVE, an installed one, or the official AppImage.
LOVE_BIN="${LOVE:-$(command -v love || true)}"
for app in /Applications/love.app "$HOME/Applications/love.app"; do
    if [[ -z "$LOVE_BIN" && -x "$app/Contents/MacOS/love" ]]; then LOVE_BIN="$app/Contents/MacOS/love"; fi
done
if [[ -n "$LOVE_BIN" ]] && ! "$LOVE_BIN" --version 2>/dev/null | grep -q ' 11\.'; then LOVE_BIN=""; fi
if [[ -z "$LOVE_BIN" ]]; then
    if [[ "$(uname -sm)" == "Linux x86_64" ]]; then
        LOVE_BIN="$TOOLS/squashfs-root/AppRun"
        [[ -x "$LOVE_BIN" ]] || command -v curl >/dev/null || missing+=("curl, to download LÖVE 11.5 (or install LÖVE)")
    else
        missing+=("LÖVE 11.5 (https://love2d.org); set LOVE to its program if it is not in the PATH")
    fi
fi
ADB=""
if [[ -n "$SERIAL" ]]; then
    ADB="$(command -v adb || true)"
    if [[ -z "$ADB" && -x "$SDK/platform-tools/adb" ]]; then ADB="$SDK/platform-tools/adb"; fi
    [[ -n "$ADB" ]] || missing+=("adb (sdkmanager \"platform-tools\")")
fi
if [[ ${#missing[@]} -gt 0 ]]; then
    printf '  - %s\n' "${missing[@]}" >&2
    die "this computer is missing what is listed above."
fi

kind=""
if [[ -n "$SERIAL" ]]; then
    [[ "$("$ADB" -s "$SERIAL" get-state 2>/dev/null || true)" == device ]] || die "device $SERIAL is not connected (see: adb devices)"
    kind=phone
    if "$ADB" -s "$SERIAL" shell getprop ro.build.characteristics | grep -qw watch; then kind=watch; fi
    [[ "$TARGET" == all || "$TARGET" == "$kind" ]] || die "$SERIAL is a $kind, but --target is $TARGET"
fi

if [[ "$LOVE_BIN" == "$TOOLS"/* && ! -x "$LOVE_BIN" ]]; then
    say "Downloading LÖVE 11.5 (used only on this computer)"
    mkdir -p "$TOOLS"
    curl -fsSL -o "$TOOLS/love.AppImage" "$LOVE_URL" || die "could not download LÖVE from $LOVE_URL"
    echo "$LOVE_SHA256  $TOOLS/love.AppImage" | sha256sum -c --quiet - || die "the LÖVE download is damaged; run again."
    chmod +x "$TOOLS/love.AppImage"
    (cd "$TOOLS" && ./love.AppImage --appimage-extract >/dev/null) || die "could not unpack LÖVE"
    rm "$TOOLS/love.AppImage"
fi

# --- 3. Import the ROM on this computer -----------------------------------------------------------

rm -rf "$WORK"
mkdir -p "$WORK/app/tools" "$WORK/assets"
trap 'rm -rf "$WORK/app" "$WORK/assets" "$WORK/data"' EXIT
say "ROM: $(basename "$ROM")"
if [[ -n "${GEN1_TEST_IMPORT:-}" ]]; then
    cp "$GEN1_TEST_IMPORT" "$WORK/import"
else
    for d in src data assets; do ln -s "$ROOT/$d" "$WORK/app/$d"; done
    ln -s "$ROOT"/tools/rom_manifest*.json "$WORK/app/tools/"
    cp "$ROOT"/tools/personal-cache/*.lua "$WORK/app/"
    # XDG_DATA_HOME: the cache is made under personal/, not in your home (macOS ignores it).
    XDG_DATA_HOME="$WORK/data" PERSONAL_ROM="$ROM" PERSONAL_OUT="$WORK/import" \
        "$LOVE_BIN" "$WORK/app" || die "the ROM import failed (reason above)."
fi
[[ -s "$WORK/import" ]] || die "the ROM import wrote nothing."
python3 -I - "$WORK/import" "$WORK/assets" <<'PY'
import hashlib, os, sys, zipfile
version, sha1, cache = open(sys.argv[1], encoding="utf-8").read().split("\n")[:3]
out = sys.argv[2]
files = sorted(os.path.relpath(os.path.join(b, f), cache) for b, _, fs in os.walk(cache) for f in fs)
digest = hashlib.sha1(f"{version}\n{sha1}\n".encode())
path = os.path.join(out, "personal_cache.zip")
with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
    for rel in files:
        data = open(os.path.join(cache, rel), "rb").read()
        digest.update(rel.encode() + b"\0" + data)
        z.writestr("cache/" + rel.replace(os.sep, "/"), data)
    z.writestr("info", f"{version}\n{sha1}\n")
    z.writestr("id", digest.hexdigest())
open(os.path.join(out, "personal_cache.id"), "w").write(digest.hexdigest())
print(f"== Prepared: {version}, {len(files)} files, {os.path.getsize(path) / 1048576:.1f} MiB")
PY
echo "Personal build with data from the owner's own ROM. Do not share or publish this APK." >"$WORK/assets/$MARKER"

# --- 4. The APKs ----------------------------------------------------------------------------------

VERSION="$(tr -d '[:space:]' <"$ANDROID/VERSION")"
suffix=""; abis=arm64-v8a,armeabi-v7a
if [[ "$ABI" != all ]]; then suffix="-$ABI"; abis="$ABI"; fi
apk_path() { echo "$OUT/gen1recomp-$VERSION-$1$suffix-personal.apk"; }

tasks=(); modules=()
if [[ "$TARGET" != watch ]]; then tasks+=(:phone:assembleRelease); modules+=(phone); fi
if [[ "$TARGET" != phone ]]; then tasks+=(:wear:assembleRelease); modules+=(wear); fi
say "Building: ${modules[*]} ($abis). The first build takes several minutes."
clean_outputs() { rm -rf "$ANDROID"/{phone,wear}/build/outputs/apk/release "$ANDROID"/{phone,wear}/build/intermediates/{assets,compressed_assets}; }
clean_outputs
(cd "$ANDROID" && ANDROID_HOME="$SDK" ./gradlew --no-daemon --console=plain --max-workers="${GEN1_JOBS:-4}" "-PnativeJobs=${GEN1_JOBS:-4}" \
    "${tasks[@]}" "-PpersonalAssets=$WORK/assets" "-Pabis=$abis") >"$WORK/gradle.log" 2>&1 ||
    { grep -E 'error:|FAILURE|What went wrong|^> ' "$WORK/gradle.log" | tail -20 >&2; die "the build failed (log: $WORK/gradle.log)"; }
for m in "${modules[@]}"; do
    k=phone; if [[ "$m" == wear ]]; then k=watch; fi
    built="$ANDROID/$m/build/outputs/apk/release/$m-release.apk"
    [[ -f "$built" ]] || die "Gradle did not write $built"
    mv "$built" "$(apk_path "$k")"
    say "Built: personal/$(basename "$(apk_path "$k")")"
done
# Nothing with game data stays where a public build could pick it up.
clean_outputs

# --- 5. Install -----------------------------------------------------------------------------------

if [[ -z "$SERIAL" ]]; then
    say "Done. For your own use only: do not publish these files."
    exit 0
fi
say "Installing on $SERIAL ($kind)"
if ! result="$("$ADB" -s "$SERIAL" install -r "$(apk_path "$kind")" 2>&1)"; then
    echo "$result" >&2
    case "$result" in
        *UPDATE_INCOMPATIBLE*|*signatures*)
            die "the installed game was signed with another key. Either set WEAR_SIGNING_PROPERTIES to that key, or
uninstall it yourself first (this deletes its saves)." ;;
        *NO_MATCHING_ABIS*) die "this device cannot run --abi $ABI" ;;
        *) die "adb install failed" ;;
    esac
fi
say "Installed. Open it: the game starts without asking for a ROM."
