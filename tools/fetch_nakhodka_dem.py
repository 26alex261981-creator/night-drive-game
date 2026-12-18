#!/usr/bin/env python3
"""Download the fixed Nakhodka Terrarium DEM tile set for offline Godot builds.

Run from the repository root:
    python3 tools/fetch_nakhodka_dem.py

This is a development-time tool only. The game itself never makes network requests.
"""
from pathlib import Path
from urllib.request import Request, urlopen
import hashlib
import json
import struct
import zlib

ZOOM = 15
X_RANGE = range(28472, 28477)
Y_RANGE = range(12066, 12069)
OUT = Path("godot/data/dem")
BASE = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium"

def png_dimensions(data: bytes):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("response is not a PNG")
    return struct.unpack(">II", data[16:24])

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = {
        "dataset": "Mapzen Terrarium elevation tiles",
        "encoding": "height_m = R*256 + G + B/256 - 32768",
        "zoom": ZOOM,
        "tile_size": 256,
        "tiles": []
    }
    expected = len(X_RANGE) * len(Y_RANGE)
    for y in Y_RANGE:
        for x in X_RANGE:
            name = f"{ZOOM}_{x}_{y}.png"
            url = f"{BASE}/{ZOOM}/{x}/{y}.png"
            target = OUT / name
            print(f"Downloading {url}")
            request = Request(url, headers={"User-Agent": "NakhodkaRoadRace-DEM-prep/1.0"})
            with urlopen(request, timeout=45) as response:
                data = response.read()
            if png_dimensions(data) != (256, 256):
                raise RuntimeError(f"Unexpected PNG dimensions for {name}")
            target.write_bytes(data)
            manifest["tiles"].append({
                "file": name,
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest()
            })
            print(f"  saved {target} ({len(data)} bytes)")
    if len(manifest["tiles"]) != expected:
        raise RuntimeError(f"Expected {expected} tiles, got {len(manifest['tiles'])}")
    (OUT / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"OK: {expected} DEM tiles stored in {OUT}. Commit this directory with the project.")

if __name__ == "__main__":
    main()
