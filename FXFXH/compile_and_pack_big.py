"""Double-click FX compiler & BIG4 packager for C:\\Desktop01\\MYGITHUB\\custom-shaders-RedAlert3\\FXFXH.

1. Edit TARGET_FX_LIST below (case-insensitive exact filenames).
2. Scans FXFXH\\ at startup, reports which shaders exist vs. are missing, and asks for confirmation.
3. Compiles matched .fx files via fxc.exe into FXO\\<name>.fxo.
4. Packs all .fxo and .scrapeo files in FXO\\ into FXO\\shadermod_<YYMMDD>.big (no .skudef).
5. Optionally copies the generated .big file to Documents\\Red Alert 3\\Mods\\shadermod.
"""

from __future__ import annotations

import argparse
import ctypes
from datetime import datetime
from pathlib import Path
import shutil
import struct
import subprocess

# ============================================================================
# Target FX file list (case-insensitive exact filename match; edit as needed)
# ============================================================================
TARGET_FX_LIST: list[str] = [
    "TERRAIN.FX",
    "objectsterrain.fx",

    "buildingsfactionfrozen.fx",
    "buildingsgenericfrozen.fx",
    "objectsfactionfrozen.fx",
    "objectsfrozen.fx",

    "buildingsjapanbuildup.fx",
    "buildingsjapan.fx",
    "buildingssoviet.fx",
    "buildingsallied.fx",

    "buildingsgeneric.fx",

    "objectsgeneric.fx",
    "objectsgenericlightmap.fx",
    "objectsroads.fx",

    "objectsalliedtread.fx",
    "objectsallied.fx",
    "objectsjapan.fx",
    "objectssoviet.fx",

]

BIG4_MAGIC = b"BIG4"
BIG4_HEADER_SIZE = 16
BIG4_TABLE_FOOTER = b"L219\x00\x00\x00\x00"
BIG_INTERNAL_PREFIX = "shaders\\compiled\\"
PACK_EXTENSIONS = {".fxo", ".scrapeo"}


def get_default_install_dir() -> Path:
    """Resolves Windows 'My Documents\\Red Alert 3\\Mods\\shadermod' (supports relocated Documents)."""
    try:
        buf = ctypes.create_unicode_buffer(260)
        # CSIDL_PERSONAL (0x0005) = My Documents
        if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, buf) == 0 and buf.value:
            return Path(buf.value) / "Red Alert 3" / "Mods" / "shadermod"
    except Exception:
        pass
    return Path(r"C:\Documents\Red Alert 3\Mods\shadermod")


def scan_target_shaders(base_dir: Path) -> tuple[list[Path], list[str]]:
    """Scans base_dir for TARGET_FX_LIST (case-insensitive) and returns (found_paths, missing_names)."""
    fx_map = {
        entry.name.lower(): entry
        for entry in base_dir.iterdir()
        if entry.is_file() and entry.suffix.lower() == ".fx"
    }

    found: list[Path] = []
    missing: list[str] = []
    for target_name in TARGET_FX_LIST:
        src = fx_map.get(target_name.strip().lower())
        if src is None:
            missing.append(target_name)
        else:
            found.append(src)
    return found, missing


def compile_fx_list(found_sources: list[Path], base_dir: Path, fxo_dir: Path, fxc_path: Path) -> tuple[int, int]:
    """Compiles found_sources using fxc.exe into fxo_dir. Returns (ok_count, fail_count)."""
    if not fxc_path.is_file():
        raise FileNotFoundError(f"fxc.exe not found: {fxc_path}")

    ok_count = 0
    fail_count = 0

    for src in found_sources:
        out_fxo = fxo_dir / f"{src.stem}.fxo"

        # fxc.exe CLI flags:
        #   /nologo      : Suppress Microsoft copyright/version banner
        #   /O2          : Optimization level 2 (O0=none, O1=default, O2=aggressive, O3=max; O2 is standard for SM 3.0)
        #   /T fx_2_0    : Compile as D3D9 Effect framework binary (.fxo); VS/PS profiles (vs_3_0/ps_3_0) are set per technique
        #   /I <dir>     : Add header include search path (for .fxh / .hlsl includes)
        #   /Fo <path>   : Output compiled .fxo object file path
        cmd = [
            str(fxc_path),
            "/nologo",
            "/O3",
            "/T",
            "fx_2_0",
            "/I",
            str(base_dir),
            "/Fo",
            str(out_fxo),
            str(src),
        ]
        proc = subprocess.run(cmd, cwd=str(base_dir), capture_output=True, text=True)
        if proc.returncode == 0:
            print(f"[OK]   {src.name} -> {out_fxo.name}")
            ok_count += 1
        else:
            print(f"[FAIL] {src.name} (exit {proc.returncode})")
            if proc.stdout.strip():
                print(proc.stdout.strip())
            if proc.stderr.strip():
                print(proc.stderr.strip())
            fail_count += 1

    return ok_count, fail_count


def collect_pack_files(fxo_dir: Path) -> list[tuple[str, Path]]:
    """Collects all .fxo and .scrapeo files in fxo_dir, sorted by lowercase name."""
    items: list[tuple[str, Path]] = []
    for entry in fxo_dir.iterdir():
        if entry.is_file() and entry.suffix.lower() in PACK_EXTENSIONS:
            items.append((f"{BIG_INTERNAL_PREFIX}{entry.name.lower()}", entry))
    items.sort(key=lambda pair: pair[0])
    return items


def build_big4(items: list[tuple[str, Path]], big_path: Path) -> int:
    """Writes a standard EA BIG4 archive and returns total byte size."""
    table_size = sum(8 + len(internal.encode("ascii")) + 1 for internal, _ in items)
    first_offset = BIG4_HEADER_SIZE + table_size + len(BIG4_TABLE_FOOTER)

    offsets: list[tuple[int, int, str, Path]] = []
    cursor = first_offset
    for internal, src in items:
        size = src.stat().st_size
        offsets.append((cursor, size, internal, src))
        cursor += size
    total_size = cursor

    with big_path.open("wb") as fp:
        fp.write(BIG4_MAGIC)
        fp.write(struct.pack("<I", total_size))
        fp.write(struct.pack(">II", len(offsets), first_offset))

        for offset, size, internal, _ in offsets:
            fp.write(struct.pack(">II", offset, size))
            fp.write(internal.encode("ascii") + b"\x00")

        fp.write(BIG4_TABLE_FOOTER)

        for _, _, _, src in offsets:
            fp.write(src.read_bytes())

    return total_size


def verify_big4(big_path: Path, expected_count: int) -> None:
    """Verifies BIG4 header and entry bounds after writing."""
    data = big_path.read_bytes()
    if len(data) < BIG4_HEADER_SIZE:
        raise RuntimeError("BIG4 file smaller than 16-byte header")

    magic = data[0:4]
    le_total_size = struct.unpack("<I", data[4:8])[0]
    be_count, be_first_offset = struct.unpack(">II", data[8:16])

    if magic != BIG4_MAGIC or le_total_size != len(data) or be_count != expected_count:
        raise RuntimeError(
            f"BIG4 header mismatch: magic={magic!r}, le_size={le_total_size}/{len(data)}, count={be_count}/{expected_count}"
        )

    pos = BIG4_HEADER_SIZE
    prev_end = be_first_offset
    for idx in range(be_count):
        off, sz = struct.unpack(">II", data[pos : pos + 8])
        pos += 8
        nul = data.index(b"\x00", pos)
        pos = nul + 1
        if off != prev_end or off + sz > len(data):
            raise RuntimeError(f"Entry {idx} layout mismatch")
        prev_end = off + sz

    if data[pos:be_first_offset] != BIG4_TABLE_FOOTER or prev_end != len(data):
        raise RuntimeError("BIG4 table footer or payload end mismatch")


def main() -> int:
    parser = argparse.ArgumentParser(description="Compile listed FX shaders and pack FXO/*.fxo + *.scrapeo into BIG4")
    parser.add_argument("-y", "--yes", action="store_true", help="Skip confirmation prompt before compiling")
    parser.add_argument("--no-pause", action="store_true", help="Do not pause for Enter before exiting")
    args = parser.parse_args()

    exit_code = 0
    try:
        base_dir = Path(__file__).resolve().parent
        fxo_dir = base_dir / "FXO"
        fxo_dir.mkdir(parents=True, exist_ok=True)
        fxc_path = base_dir / "fxc.exe"

        print(f"=== [0/2] Pre-flight Shader Scan ({len(TARGET_FX_LIST)} targets in TARGET_FX_LIST) ===")
        found_sources, missing_names = scan_target_shaders(base_dir)
        for src in found_sources:
            print(f"  [FOUND]   {src.name}")
        for name in missing_names:
            print(f"  [MISSING] {name} (will be skipped)")
        print(f"Scan summary: {len(found_sources)} found, {len(missing_names)} missing.")

        if not found_sources:
            print("[SKIPPED] No target shaders found to compile.")
        else:
            do_compile = True
            if not args.yes:
                try:
                    ans = input(f"\nCompile {len(found_sources)} shader(s) now? [Y/n]: ").strip().lower()
                except EOFError:
                    ans = "n"
                do_compile = ans in ("", "y", "yes")

            if do_compile:
                print(f"\n=== [1/2] Compiling {len(found_sources)} FX Shader(s) ===")
                ok_count, fail_count = compile_fx_list(found_sources, base_dir, fxo_dir, fxc_path)
                print(f"Compile summary: {ok_count} succeeded, {len(missing_names)} skipped, {fail_count} failed.")
                if fail_count > 0:
                    exit_code = 1
            else:
                print("[SKIPPED] Shader compilation skipped by user.")

        print("\n=== [2/2] Pre-flight BIG4 Pack Check (FXO/) ===")
        items = collect_pack_files(fxo_dir)
        if not items:
            print(f"[SKIPPED] No .fxo or .scrapeo files found in {fxo_dir} to pack.")
            return exit_code

        date_tag = datetime.now().strftime("%y%m%d")
        big_path = fxo_dir / f"shadermod_{date_tag}.big"
        print(f"Found {len(items)} file(s) in FXO/ -> target archive: {big_path.name}")

        do_pack = True
        if not args.yes:
            try:
                ans = input(f"Pack {len(items)} file(s) into {big_path.name}? [Y/n]: ").strip().lower()
            except EOFError:
                ans = "n"
            do_pack = ans in ("", "y", "yes")

        if do_pack:
            total_size = build_big4(items, big_path)
            verify_big4(big_path, len(items))
            print(f"[OK] Generated: {big_path} ({total_size} bytes, {len(items)} files)")
            for internal, src in items:
                print(f"     - {src.name} -> {internal} ({src.stat().st_size} bytes)")

            install_dir = get_default_install_dir()
            do_copy = True
            if not args.yes:
                try:
                    ans = input(f"\nCopy {big_path.name} to {install_dir}? [Y/n]: ").strip().lower()
                except EOFError:
                    ans = "n"
                do_copy = ans in ("", "y", "yes")

            if do_copy:
                install_dir.mkdir(parents=True, exist_ok=True)
                dst_path = install_dir / big_path.name
                shutil.copy2(big_path, dst_path)
                print(f"[OK] Copied to: {dst_path}")
            else:
                print("[SKIPPED] Copy to install directory skipped by user.")
        else:
            print("[SKIPPED] BIG4 packing skipped by user.")
    except Exception as exc:
        print(f"[ERROR] {exc}")
        exit_code = 1
    finally:
        if not args.no_pause:
            try:
                input("\nPress Enter to exit...")
            except EOFError:
                pass

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
