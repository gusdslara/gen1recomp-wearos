#!/usr/bin/env bash
# Fails if any release payload carries ROM, save or ROM-derived data.
#
# Bring-your-own-ROM: no binary we hand out may contain the game.  A listing
# of the top level of an APK is not enough -- the game ships as a game.love
# *inside* the APK, Windows ships a fused exe (love.exe + game zip) *inside*
# a zip, AppImages are squashfs images glued to an ELF runtime and Flatpak
# bundles are OSTree deltas.  This opens all of them, recursively, and looks
# at every file name and at the first bytes of every file:
#
#   * names ending in .gb .gbc .gba .sgb .sav .srm (ROMs and battery saves)
#   * any data/generated/ or assets/generated/ path (the private cache the
#     importer builds from the player's ROM)
#   * any file whose header is a valid Game Boy / GBA cartridge header,
#     whatever its name (header checksum + fixed bytes; no Nintendo data is
#     embedded here, the checksums are computed)
#
#   * the marker of a personal build (build-with-rom.sh), which has the owner's
#     ROM data inside
#
# Containers opened: zip/apk/aab/ipa/love/jar/xapk, fused exe (zip appended
# to a PE), tar(.gz/.xz/.bz2), AppImage (squashfs found by magic, listed and
# extracted with unsquashfs; `--appimage-extract` is not used because an
# arm64 AppImage cannot run on an x86_64 runner), .flatpak bundles (imported
# into a throwaway OSTree repo with `flatpak build-import-bundle`, then
# checked out), and plain directories.  PS4 .pkg has no open-source reader
# we can rely on: it gets a raw byte scan for ROM/save file names and the
# generated-cache paths inside its file table, reported as such.
#
# Usage:
#   scripts/ci/check_no_game_data.sh PATH...      # files or directories
#   scripts/ci/check_no_game_data.sh --self-test
#
# Needs python3; unsquashfs (squashfs-tools) for AppImages; flatpak + ostree
# for .flatpak.  A container that cannot be opened is an ERROR, not a skip:
# an unchecked artifact is exactly the hole this script exists to close.
#
# Locally signed APKs (mobile/android/wear, companion) never pass through
# CI -- run this on them before uploading anywhere:
#   scripts/ci/check_no_game_data.sh mobile/android/wear/build/outputs/apk/release/*.apk
set -euo pipefail

exec python3 -I - "$@" <<'PY'
import io, os, re, shutil, struct, subprocess, sys, tarfile, tempfile, zipfile

BAD_NAME = re.compile(r"\.(gb|gbc|gba|sgb|sav|srm)$", re.I)
BAD_PATH = re.compile(r"(^|/)(data|assets)/generated(/|$)", re.I)
PERSONAL = re.compile(r"(^|/)(PERSONAL_BUILD_DO_NOT_SHARE\.txt|personal_cache\.(zip|id))$", re.I)
NESTED = re.compile(r"\.(zip|apk|aab|ipa|love|jar|xapk|exe|appimage|flatpak|tar|tgz|gz|xz|bz2)$", re.I)
MAX_DEPTH = 8

problems = []
unopened = []
checked = {"containers": 0, "files": 0}


def report(where, why):
    problems.append(f"{where}: {why}")


def looks_like_gb(head, size):
    # cartridge header at 0x100..0x14F; checksum byte at 0x14D covers 0x134..0x14C
    if size < 0x8000 or len(head) < 0x150 or size % 0x4000:
        return False
    x = 0
    for b in head[0x134:0x14D]:
        x = (x - b - 1) & 0xFF
    if x != head[0x14D]:
        return False
    if head[0x143] not in (0x00, 0x80, 0xC0) and not (0x20 <= head[0x143] < 0x7F):
        return False
    if head[0x146] not in (0x00, 0x03) or head[0x148] > 0x08:
        return False
    return head[0x100] in (0x00, 0xC3, 0x18) or head[0x101] in (0xC3, 0x18)


def looks_like_gba(head, size):
    # fixed 0x96 at 0xB2, complement checksum at 0xBD over 0xA0..0xBC
    if size < 0x40000 or len(head) < 0xC0:
        return False
    if head[0xB2] != 0x96:
        return False
    chk = (-(sum(head[0xA0:0xBD]) + 0x19)) & 0xFF
    if chk != head[0xBD]:
        return False
    # ARM branch at entry point
    return head[3] == 0xEA


def check_name(where, name):
    n = name.replace("\\", "/")
    if BAD_NAME.search(n):
        report(where, "ROM/save file name")
    if BAD_PATH.search(n):
        report(where, "generated cache path (ROM-derived data)")
    if PERSONAL.search(n):
        report(where, "personal build (build-with-rom.sh), never publish")


def check_bytes(where, data):
    checked["files"] += 1
    head = data[:0x200]
    if looks_like_gb(head, len(data)) or looks_like_gba(head, len(data)):
        report(where, "content has a Game Boy/GBA cartridge header")


def is_zip_bytes(data):
    return zipfile.is_zipfile(io.BytesIO(data))


def walk_zip(where, data, depth):
    checked["containers"] += 1
    try:
        zf = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile as e:
        unopened.append(f"{where}: bad zip ({e})")
        return
    for info in zf.infolist():
        if info.is_dir():
            check_name(f"{where}!{info.filename}", info.filename)
            continue
        inner = f"{where}!{info.filename}"
        check_name(inner, info.filename)
        try:
            blob = zf.read(info)
        except Exception as e:  # encrypted or unsupported method
            unopened.append(f"{inner}: cannot read ({e})")
            continue
        walk_blob(inner, info.filename, blob, depth + 1)


def walk_tar(where, data, depth):
    checked["containers"] += 1
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as tf:
        for m in tf.getmembers():
            inner = f"{where}!{m.name}"
            check_name(inner, m.name)
            if m.isfile():
                walk_blob(inner, m.name, tf.extractfile(m).read(), depth + 1)


def squashfs_offset(data):
    if not data.startswith(b"\x7fELF"):
        return None
    pos = data.find(b"hsqs", 0x1000)
    while pos != -1:
        # superblock: version major at +28 must be 4
        if len(data) >= pos + 32 and struct.unpack_from("<H", data, pos + 28)[0] == 4:
            return pos
        pos = data.find(b"hsqs", pos + 1)
    return None


def walk_appimage(where, data, depth):
    off = squashfs_offset(data)
    if off is None:
        unopened.append(f"{where}: no squashfs image found in AppImage")
        return
    if not shutil.which("unsquashfs"):
        unopened.append(f"{where}: unsquashfs (squashfs-tools) not installed")
        return
    checked["containers"] += 1
    with tempfile.TemporaryDirectory() as tmp:
        img = os.path.join(tmp, "img.squashfs")
        with open(img, "wb") as f:
            f.write(data[off:])
        out = os.path.join(tmp, "root")
        r = subprocess.run(["unsquashfs", "-no-progress", "-no-xattrs", "-d", out, img],
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if r.returncode != 0:
            unopened.append(f"{where}: unsquashfs failed ({r.stderr.strip()[:200]})")
            return
        walk_dir(where, out, depth + 1)


def walk_flatpak(where, path, depth):
    if not (shutil.which("flatpak") and shutil.which("ostree")):
        unopened.append(f"{where}: flatpak + ostree needed to open the bundle")
        return
    checked["containers"] += 1
    with tempfile.TemporaryDirectory() as tmp:
        repo = os.path.join(tmp, "repo")
        run = lambda *a: subprocess.run(a, capture_output=True, text=True)
        r = run("ostree", "init", "--mode=archive-z2", f"--repo={repo}")
        if r.returncode == 0:
            r = run("flatpak", "build-import-bundle", "--no-update-summary", repo, path)
        if r.returncode != 0:
            unopened.append(f"{where}: import failed ({r.stderr.strip()[:200]})")
            return
        refs = run("ostree", f"--repo={repo}", "refs").stdout.split()
        if not refs:
            unopened.append(f"{where}: bundle has no refs")
            return
        for ref in refs:
            out = os.path.join(tmp, "co", re.sub(r"[^\w.-]", "_", ref))
            r = run("ostree", f"--repo={repo}", "checkout", "-U", ref, out)
            if r.returncode != 0:
                unopened.append(f"{where}: checkout {ref} failed ({r.stderr.strip()[:200]})")
                continue
            walk_dir(f"{where}!{ref}", out, depth + 1)


def walk_pkg_raw(where, data):
    # Sony fPKG: no reader we can depend on; scan the raw image for the
    # names a ROM/save/cache would leave in its file table.
    checked["containers"] += 1
    for m in re.finditer(rb"[\w./-]{1,200}\.(gba|gbc|gb|sgb|sav|srm)(?=[\x00\"'\s])", data, re.I):
        report(where, f"raw scan found file name {m.group(0)[-60:].decode('latin-1')!r}")
        break
    for m in re.finditer(rb"(data|assets)/generated/", data):
        report(where, "raw scan found a generated cache path")
        break
    print(f"note: {where}: PS4 .pkg checked by raw byte scan only (no PFS reader)", file=sys.stderr)


def walk_blob(where, name, data, depth):
    check_bytes(where, data)
    if depth > MAX_DEPTH:
        return
    low = name.lower()
    if low.endswith(".appimage"):
        walk_appimage(where, data, depth)
    elif is_zip_bytes(data) and (NESTED.search(low) or data[:2] in (b"PK", b"MZ")):
        walk_zip(where, data, depth)
    elif re.search(r"\.(tar|tgz|tar\.gz|tar\.xz|tar\.bz2)$", low):
        try:
            walk_tar(where, data, depth)
        except tarfile.TarError as e:
            unopened.append(f"{where}: bad tar ({e})")


def walk_dir(where, root, depth):
    for base, dirs, files in os.walk(root):
        for d in dirs:
            rel = os.path.relpath(os.path.join(base, d), root)
            check_name(f"{where}/{rel}", rel + "/")
        for fn in files:
            full = os.path.join(base, fn)
            rel = os.path.relpath(full, root)
            if os.path.islink(full):
                check_name(f"{where}/{rel}", rel)
                continue
            walk_path(f"{where}/{rel}", full, depth)


def walk_path(where, path, depth=0):
    if os.path.isdir(path):
        walk_dir(where, path, depth)
        return
    check_name(where, os.path.basename(path))
    low = path.lower()
    if low.endswith(".flatpak"):
        walk_flatpak(where, path, depth)
        return
    with open(path, "rb") as f:
        data = f.read()
    if low.endswith(".pkg"):
        check_bytes(where, data)
        walk_pkg_raw(where, data)
        return
    walk_blob(where, os.path.basename(path), data, depth)


def self_test():
    global problems, unopened
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        def make_zip(path, members):
            with zipfile.ZipFile(path, "w") as z:
                for n, b in members.items():
                    z.writestr(n, b)
        clean_love = io.BytesIO()
        with zipfile.ZipFile(clean_love, "w") as z:
            z.writestr("main.lua", b"print('hi')")
        dirty_love = io.BytesIO()
        with zipfile.ZipFile(dirty_love, "w") as z:
            z.writestr("main.lua", b"print('hi')")
            z.writestr("lovegame/firered.gba", b"x")
        cache_love = io.BytesIO()
        with zipfile.ZipFile(cache_love, "w") as z:
            z.writestr("data/generated/text.lua", b"return {}")
        # a fake GBA image with a computed-valid header, renamed to .bin
        rom = bytearray(0x40000)
        rom[3] = 0xEA
        rom[0xB2] = 0x96
        rom[0xBD] = (-(sum(rom[0xA0:0xBD]) + 0x19)) & 0xFF
        disguised = io.BytesIO()
        with zipfile.ZipFile(disguised, "w") as z:
            z.writestr("assets/blob.bin", bytes(rom))
        cases = {
            "clean.apk": ({"assets/game.love": clean_love.getvalue()}, False),
            "nested.apk": ({"assets/game.love": dirty_love.getvalue()}, True),
            "cache.zip": ({"game/game.love": cache_love.getvalue()}, True),
            "fused.zip": ({"gen1recomp.exe": b"MZ" + b"\0" * 64 + dirty_love.getvalue()}, True),
            "renamed.ipa": ({"Payload/a.app/game.love": disguised.getvalue()}, True),
            "personal.apk": ({"assets/PERSONAL_BUILD_DO_NOT_SHARE.txt": b"x"}, True),
            "save.zip": ({"saves/red.sav": b"x"}, True),
        }
        for name, (members, expect_bad) in cases.items():
            p = os.path.join(tmp, name)
            make_zip(p, members)
            problems, unopened = [], []
            walk_path(name, p)
            bad = bool(problems or unopened)
            status = "ok" if bad == expect_bad else "FAIL"
            if bad != expect_bad:
                ok = False
            print(f"{status} - {name}: {'flagged' if bad else 'clean'}"
                  f"{' (' + problems[0] + ')' if problems else ''}")
    problems, unopened = [], []
    return ok


args = sys.argv[1:]
if args == ["--self-test"]:
    sys.exit(0 if self_test() else 1)
if not args:
    print("usage: check_no_game_data.sh PATH... | --self-test", file=sys.stderr)
    sys.exit(2)
for a in args:
    if not os.path.exists(a):
        print(f"error: {a}: no such file", file=sys.stderr)
        sys.exit(2)
    walk_path(a, a)

for p in problems:
    print(f"::error::{p}")
for u in unopened:
    print(f"::error::could not open (unchecked): {u}")
print(f"checked {checked['containers']} containers, {checked['files']} files", file=sys.stderr)
sys.exit(1 if problems or unopened else 0)
PY
