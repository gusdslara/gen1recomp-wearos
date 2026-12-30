#!/usr/bin/env bash
# Tests build-with-rom.sh with made-up files (no ROM is needed or used).
# Usage: scripts/test_personal_build.sh          # ROM search and refusals
#        scripts/test_personal_build.sh --apk    # also builds personal APKs from a made-up cache
#                                                # and checks them (Android SDK, $LUA)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LUA="${LUA:-luajit}"
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
# expect NAME TEXT COMMAND...: the command must fail and say TEXT
expect() {
    local name="$1" text="$2" out; shift 2
    if out="$("$@" 2>&1)"; then bad "$name (accepted)"; elif grep -qF -- "$text" <<<"$out"; then ok "$name"; else bad "$name: $out"; fi
}

# A copy of what the script needs before the import, so the real repository root is never touched.
# Its version list knows one made-up ROM.
repo="$TMP/repo"
mkdir -p "$repo/src/core" "$repo/mobile/android/phone"
cp "$ROOT/build-with-rom.sh" "$repo/"
cp "$ROOT/mobile/android/phone/build.gradle" "$repo/mobile/android/phone/"
cp "$ROOT/src/core/GameVersion.lua" "$repo/src/core/"
printf 'made up' >"$TMP/good.gb"
printf 'sha1 = "%s"\n' "$(python3 -c 'import hashlib; print(hashlib.sha1(b"made up").hexdigest())')" >>"$repo/src/core/GameVersion.lua"

expect "no ROM" "no ROM found" "$repo/build-with-rom.sh"
head -c 65536 /dev/zero >"$repo/other game.GBA"
expect "unsupported ROM" "Not a supported ROM" "$repo/build-with-rom.sh"
cp "$TMP/good.gb" "$repo/good.gb"
expect "two ROMs" "more than one ROM" "$repo/build-with-rom.sh"
expect "missing file" "ROM not found" "$repo/build-with-rom.sh" --rom "$TMP/none.gba"
expect "bad ABI" "--abi must be" "$repo/build-with-rom.sh" --abi mips
expect "bad target" "--target must be" "$repo/build-with-rom.sh" --target tv
rm "$repo/other game.GBA"
expect "no JDK" "JDK 17" env JAVA_HOME=/nonexistent "$repo/build-with-rom.sh"
expect "no NDK" "NDK " env ANDROID_HOME="$TMP" "$repo/build-with-rom.sh"

if [[ "${1:-}" == --apk ]]; then
    # Every file a finished import has, each with made-up contents.
    (cd "$ROOT" && "$LUA" - >"$TMP/files" <<'LUA'
package.path = "./?.lua;./?/init.lua;" .. package.path
love = require("tests.love_stub")
for _, f in ipairs(require("src.import.CacheContract").requiredFiles("red", true)) do print(f) end
LUA
    ) || bad "file list"
    sha1="$(sed -n 's/^ *sha1 = "\(ea9b[0-9a-f]*\)".*/\1/p' "$ROOT/src/core/GameVersion.lua" | head -1)"
    while IFS= read -r f; do mkdir -p "$TMP/cache/$(dirname "$f")"; echo "return {}" >"$TMP/cache/$f"; done <"$TMP/files"
    printf 'red\n%s\n%s\n' "$sha1" "$TMP/cache" >"$TMP/import"
    # The ROM check comes first: point it at the copy that knows the made-up ROM.
    GEN1_TEST_IMPORT="$TMP/import" GEN1_TEST_VERSIONS="$repo/src/core/GameVersion.lua" \
        "$ROOT/build-with-rom.sh" --rom "$TMP/good.gb" --abi arm64-v8a || bad "personal build"
    for k in phone watch; do
        apk="$(ls "$ROOT"/personal/gen1recomp-*-"$k"-arm64-v8a-personal.apk)"
        expect "check refuses the personal $k APK" "personal build (build-with-rom.sh)" bash "$ROOT/scripts/ci/check_no_game_data.sh" "$apk"
        listing="$(unzip -l "$apk")"
        grep -q 'assets/personal_cache.zip' <<<"$listing" && ok "$k: cache inside" || bad "$k: cache missing"
        ! grep -q 'armeabi-v7a' <<<"$listing" && ok "$k: only the ABI asked for" || bad "$k: extra ABI"
        if [[ -z "${KEEP:-}" ]]; then rm -f "$apk"; fi
    done
fi
[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
