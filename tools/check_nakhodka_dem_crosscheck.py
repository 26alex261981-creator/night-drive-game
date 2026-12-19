#!/usr/bin/env python3
"""Independent DEM cross-check for the steep Nakhodka route segment.

OpenZenith documents its global elevation endpoint as Copernicus GLO-30.
This is diagnostic only: API/network failures must never block the offline game.
"""
import json
import time
import urllib.parse
import urllib.request

# Endpoints reported by the bundled Mapzen Terrarium DEM diagnostic.
START = (42.7795206, 132.8113510)  # latitude, longitude; exact inverse-Mercator route coordinates
END = (42.7794434, 132.8111306)
SAMPLES = 5
BASE = "https://openzenith.cyopsys.com/api/elevation"

def main():
    values = []
    for i in range(SAMPLES):
        t = i / (SAMPLES - 1)
        lat = START[0] + (END[0] - START[0]) * t
        lon = START[1] + (END[1] - START[1]) * t
        query = urllib.parse.urlencode({"lat": f"{lat:.7f}", "lon": f"{lon:.7f}"})
        request = urllib.request.Request(
            f"{BASE}?{query}",
            headers={"User-Agent": "NakhodkaRoadRace-DEM-crosscheck/1.0"}
        )
        try:
            with urllib.request.urlopen(request, timeout=15) as response:
                payload = json.loads(response.read().decode("utf-8"))
            elevation = float(payload["elevation"])
            values.append(elevation)
            print(f"COPERNICUS_GLO30 sample={i + 1}/{SAMPLES} lat={lat:.7f} lon={lon:.7f} elevation={elevation:.2f}m")
        except Exception as exc:
            print(f"COPERNICUS_GLO30 unavailable at sample {i + 1}: {exc}")
            return 0
        time.sleep(0.25)

    print(
        "COPERNICUS_GLO30 CROSSCHECK: "
        f"min={min(values):.2f}m max={max(values):.2f}m "
        f"range={max(values) - min(values):.2f}m over ~20m segment. "
        "This ~30m DSM is too coarse to validate a 20m road grade by itself."
    )

    # A second global source (NASA SRTM 30m) provides an independent
    # comparison. It is also coarser than this short segment and is diagnostic only.
    locations = "|".join(f"{lat:.7f},{lon:.7f}" for lat, lon in [
        (START[0] + (END[0] - START[0]) * i / (SAMPLES - 1),
         START[1] + (END[1] - START[1]) * i / (SAMPLES - 1))
        for i in range(SAMPLES)
    ])
    url = "https://api.opentopodata.org/v1/srtm30m?" + urllib.parse.urlencode({"locations": locations})
    try:
        request = urllib.request.Request(url, headers={"User-Agent": "NakhodkaRoadRace-DEM-crosscheck/1.0"})
        with urllib.request.urlopen(request, timeout=20) as response:
            payload = json.loads(response.read().decode("utf-8"))
        srtm = [item.get("elevation") for item in payload.get("results", [])]
        if len(srtm) == SAMPLES and all(value is not None for value in srtm):
            print("NASA_SRTM30M samples=" + ",".join(f"{float(value):.2f}m" for value in srtm))
            print(f"NASA_SRTM30M range={max(srtm) - min(srtm):.2f}m over ~20m segment; coarse-resolution cross-check only.")
        else:
            print("NASA_SRTM30M unavailable: incomplete result set.")
    except Exception as exc:
        print(f"NASA_SRTM30M unavailable: {exc}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
