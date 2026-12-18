#!/usr/bin/env python3
"""Fetch offline OSM building footprints near the 41-point Nakhodka route."""
import json
import math
import pathlib
import urllib.request
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
ANCHORS = ROOT / "godot" / "tracks" / "nakhodka" / "anchors.txt"
OUTPUT = ROOT / "godot" / "data" / "nakhodka-buildings.geojson"
BBOX = "132.808,42.776,132.854,42.793"
MAX_DISTANCE_M = 260.0

def haversine(a, b):
    lon1, lat1 = a
    lon2, lat2 = b
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = math.radians(lat2-lat1), math.radians(lon2-lon1)
    h = math.sin(dp/2)**2 + math.cos(p1)*math.cos(p2)*math.sin(dl/2)**2
    return 6371000 * 2 * math.asin(math.sqrt(h))

def point_segment_distance(point, a, b):
    lat0 = point[1]
    scale_x = math.cos(math.radians(lat0)) * 111320.0
    px, py = point[0]*scale_x, point[1]*110540.0
    ax, ay = a[0]*scale_x, a[1]*110540.0
    bx, by = b[0]*scale_x, b[1]*110540.0
    vx, vy = bx-ax, by-ay
    den = vx*vx + vy*vy
    t = 0.0 if den == 0 else max(0.0, min(1.0, ((px-ax)*vx+(py-ay)*vy)/den))
    return math.hypot(px-ax-t*vx, py-ay-t*vy)

def distance_to_route(point, anchors):
    return min(point_segment_distance(point, a, b) for a, b in zip(anchors, anchors[1:]))

def parse_height(tags):
    raw = tags.get("height", "")
    if raw:
        try:
            value = float(raw.lower().replace("meters", "").replace("meter", "").replace("m", "").strip())
            if 2.5 <= value <= 80:
                return value
        except ValueError:
            pass
    try:
        levels = float(tags.get("building:levels", ""))
        if 1 <= levels <= 25:
            return levels * 3.0
    except ValueError:
        pass
    return 6.0

def main():
    anchors = []
    for line in ANCHORS.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.strip().startswith("#"):
            lat, lon = map(float, line.split(","))
            anchors.append((lon, lat))
    url = "https://api.openstreetmap.org/api/0.6/map?bbox=" + BBOX
    request = urllib.request.Request(url, headers={
        "User-Agent": "NakhodkaRoadRace-build/1.0",
        "Accept": "application/xml"
    })
    with urllib.request.urlopen(request, timeout=60) as response:
        root = ET.fromstring(response.read())
    nodes = {
        node.attrib["id"]: (float(node.attrib["lon"]), float(node.attrib["lat"]))
        for node in root.findall("node")
    }
    features = []
    seen = set()
    for way in root.findall("way"):
        tags = {tag.attrib.get("k"): tag.attrib.get("v") for tag in way.findall("tag")}
        building = tags.get("building", "")
        if not building or building == "no":
            continue
        refs = [nd.attrib["ref"] for nd in way.findall("nd")]
        if len(refs) < 4 or refs[0] != refs[-1] or any(ref not in nodes for ref in refs):
            continue
        coords = [nodes[ref] for ref in refs]
        centroid = (
            sum(point[0] for point in coords[:-1]) / (len(coords)-1),
            sum(point[1] for point in coords[:-1]) / (len(coords)-1)
        )
        if distance_to_route(centroid, anchors) > MAX_DISTANCE_M:
            continue
        key = tuple(refs)
        if key in seen:
            continue
        seen.add(key)
        features.append({
            "type": "Feature",
            "properties": {
                "osm_way_id": int(way.attrib["id"]),
                "building": building,
                "height_m": round(parse_height(tags), 2),
                "levels": tags.get("building:levels", "")
            },
            "geometry": {"type": "Polygon", "coordinates": [coords]}
        })
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps({
        "type": "FeatureCollection",
        "name": "Nakhodka offline OSM building footprints",
        "source": "OpenStreetMap API; build-time download only",
        "features": features
    }, separators=(",", ":")), encoding="utf-8")
    print(json.dumps({"building_count": len(features), "output": str(OUTPUT)}))

if __name__ == "__main__":
    main()
