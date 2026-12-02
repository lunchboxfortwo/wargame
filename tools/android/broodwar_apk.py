import json
import re
import sys
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile


ASSETS = "assets/broodwar/"
LOCAL_EXTENSIONS = {".mpq", ".scm", ".scx", ".wasm"}


def stage(apk, bundle):
    with ZipFile(apk, "a", compression=ZIP_STORED) as archive:
        for path in sorted(bundle.rglob("*")):
            if path.is_file():
                archive.write(path, ASSETS + path.relative_to(bundle).as_posix())


def verify_manifest(dump):
    activities = {}
    for block in re.findall(r"^ *E: activity \(.*?(?=^ *E: |\Z)", dump, re.M | re.S):
        name = re.search(r'android:name[^=]*="([^"]+)"', block)
        orientation = re.search(r"android:screenOrientation[^=]*=(?:\(type 0x10\))?(0x[\da-f]+|\d+)\s*$", block, re.M)
        if name and orientation:
            activities[name[1].rsplit(".", 1)[-1]] = int(orientation[1], 0)
    if activities.get("GodotApp") != 1 or activities.get("BroodWarActivity") not in (0, 6):
        raise SystemExit(f"Expected portrait GodotApp and landscape BroodWarActivity. Found {activities}.")
    if "org.godotengine.plugin.v2.WargameBroodWar" not in dump:
        raise SystemExit("The WargameBroodWar plugin is missing from the Android manifest.")
    print("Verified portrait Wargame launcher and landscape Brood War activity.")


def verify_assets(apk, bundle):
    with ZipFile(apk) as archive:
        names = set(archive.namelist())
        if bundle is None:
            forbidden = {
                name for name in names if name.startswith(ASSETS)
                or Path(name).suffix.lower() in {".mpq", ".scm", ".scx"}
                or Path(name).name in {"openbw.js", "openbw.wasm"}
            }
            if forbidden:
                raise SystemExit(f"Public APK contains local Brood War files: {sorted(forbidden)}")
            print("Verified public APK has no bundled Brood War files.")
            return
        expected = {ASSETS + path.relative_to(bundle).as_posix() for path in bundle.rglob("*") if path.is_file()}
        actual = {name for name in names if name.startswith(ASSETS)}
        if actual != expected or len(actual) != sum(name.startswith(ASSETS) for name in archive.namelist()):
            raise SystemExit("APK files differ from the staged Brood War bundle.")
        for required in ("index.html", "manifest.json", "wasm/openbw.js", "wasm/openbw.wasm"):
            if ASSETS + required not in actual:
                raise SystemExit(f"APK is missing bundled {required}.")
        manifest_bytes = archive.read(ASSETS + "manifest.json")
        manifest = json.loads(manifest_bytes)
        if manifest_bytes != (bundle / "manifest.json").read_bytes() or manifest.get("bundled") is not True:
            raise SystemExit("APK is missing the staged bundled manifest.")
        for entry in manifest["mpqs"] + manifest["maps"]:
            name = ASSETS + "files/" + entry.get("path", entry["name"])
            if name not in actual or archive.getinfo(name).file_size != entry["size"]:
                raise SystemExit(f"APK is missing the full bundled game file {name}.")
        for name in actual:
            if Path(name).suffix.lower() in LOCAL_EXTENSIONS or name == ASSETS + "manifest.json":
                if archive.getinfo(name).compress_type != ZIP_STORED:
                    raise SystemExit(f"Bundled {name} must be stored uncompressed.")
        print(f"Verified uncompressed Brood War bundle with {len(manifest['mpqs'])} archives and {len(manifest['maps'])} maps.")


if __name__ == "__main__":
    command, apk, bundle, *args = sys.argv[1:]
    if command == "stage":
        stage(apk, Path(bundle))
    else:
        verify_manifest(Path(args[0]).read_text())
        verify_assets(apk, Path(bundle) if bundle else None)
