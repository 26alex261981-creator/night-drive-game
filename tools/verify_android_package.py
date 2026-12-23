#!/usr/bin/env python3
"""Verify offline world files are physically packaged in the exported Android APK."""
import json
import sys
import zipfile
from pathlib import PurePosixPath

apk_path = sys.argv[1] if len(sys.argv) > 1 else "godot/build/NakhodkaRoadRace.apk"
required = {
    "assets/tracks/nakhodka/route.geojson": "route centerline",
    "assets/tracks/nakhodka/anchors.txt": "original route anchors",
    "assets/data/nakhodka-roads.geojson": "offline road network",
    "assets/data/nakhodka-buildings.geojson": "offline building footprints",
    "assets/data/dem/manifest.json": "offline DEM manifest",
}

def fail(message):
    print(f"APK WORLD DATA CHECK FAILED: {message}", file=sys.stderr)
    raise SystemExit(1)

try:
    with zipfile.ZipFile(apk_path) as apk:
        names = set(apk.namelist())
        missing = [path for path in required if path not in names]
        if missing:
            fail("missing from APK assets: " + ", ".join(missing))

        for path, label in required.items():
            data = apk.read(path)
            if not data:
                fail(f"{label} is empty: {path}")
            print(f"PACKAGED {label}: {len(data)} bytes")

        for path, label in [
            ("assets/tracks/nakhodka/route.geojson", "route"),
            ("assets/data/nakhodka-roads.geojson", "roads"),
            ("assets/data/nakhodka-buildings.geojson", "buildings"),
        ]:
            try:
                obj = json.loads(apk.read(path))
            except Exception as exc:
                fail(f"{label} GeoJSON is not valid JSON: {exc}")
            if not isinstance(obj, dict) or not isinstance(obj.get("features"), list) or not obj["features"]:
                fail(f"{label} GeoJSON has no features")

        manifest = json.loads(apk.read("assets/data/dem/manifest.json"))
        tiles = manifest.get("tiles", [])
        if len(tiles) != 15:
            fail(f"expected 15 DEM tiles in manifest, found {len(tiles)}")
        imported = [n for n in names if n.startswith("assets/.godot/imported/") and n.endswith(".ctex")]
        dem_ctex = [n for n in imported if PurePosixPath(n).name.split(".png-")[0].startswith("15_")]
        if len(dem_ctex) < 15:
            fail(f"expected at least 15 imported DEM textures in APK, found {len(dem_ctex)}")
        print(f"PACKAGED DEM: manifest tiles={len(tiles)}, imported height textures={len(dem_ctex)}")

        imported_audio = [
            n for n in names
            if n.startswith("assets/.godot/imported/") and n.endswith(".oggvorbisstr")
        ]
        for stem, label in [
            ("idle.ogg-", "Shared idle engine OGG layer"),
            ("cruise.ogg-", "Shared cruise engine OGG layer"),
            ("high_revs.ogg-", "Shared high-revs engine OGG layer"),
            ("turbo.ogg-", "Subaru turbo engine OGG layer"),
        ]:
            matches = [n for n in imported_audio if PurePosixPath(n).name.startswith(stem)]
            if len(matches) != 1:
                fail(f"{label} must be present exactly once in imported APK audio resources; found {len(matches)}")
            if apk.getinfo(matches[0]).file_size <= 1024:
                fail(f"{label} imported stream is unexpectedly small: {matches[0]}")
            print(f"PACKAGED {label}: {apk.getinfo(matches[0]).file_size} bytes")
except zipfile.BadZipFile:
    fail(f"not a valid APK/ZIP archive: {apk_path}")

print("APK OFFLINE WORLD DATA CHECK PASSED")
