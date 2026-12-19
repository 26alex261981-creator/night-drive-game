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
START = (42.778527, 132.811351)  # latitude, longitude
END = (42.778422, 132.811131)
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
        "Compare with bundled Mapzen Terrarium values; this is a DSM cross-check, not survey-grade road elevation."
    )
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
