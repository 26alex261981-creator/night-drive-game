#!/usr/bin/env python3
"""Rebuild the bundled Nakhodka route from preserved OSRM matched geometry.

No network requests are made by this build script. The game loads only bundled
GeoJSON. Consecutive exact duplicate source coordinates are removed; no points
are interpolated or synthesized. RDP remains disabled to preserve road detail.
"""
from __future__ import annotations
import json, math, pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
TRACK = ROOT / "godot" / "tracks" / "nakhodka"
SOURCE_FILE = ROOT / "data" / "route-centerline.geojson"
ANCHORS_FILE = TRACK / "anchors.txt"
R = 6371000.0
MAX_MEAN, MAX_STEP, MAX_ANCHOR = 50.0, 150.0, 15.0

def hav(a, b):
    p1, p2 = math.radians(a[1]), math.radians(b[1])
    dp, dl = math.radians(b[1]-a[1]), math.radians(b[0]-a[0])
    h = math.sin(dp/2)**2 + math.cos(p1)*math.cos(p2)*math.sin(dl/2)**2
    return 2*R*math.asin(math.sqrt(max(0.0, min(1.0, h))))

def local(p, origin):
    # Match RouteLoader/Godot validation: local Web Mercator metres.
    def mercator(q):
        lon = math.radians(q[0])
        lat = math.radians(max(-85.0, min(85.0, q[1])))
        return (R*lon, R*math.log(math.tan(math.pi*0.25 + lat*0.5)))
    a, b = mercator(p), mercator(origin)
    return (a[0]-b[0], a[1]-b[1])

def segdist(p, a, b):
    vx, vy = b[0]-a[0], b[1]-a[1]
    wx, wy = p[0]-a[0], p[1]-a[1]
    den = vx*vx + vy*vy
    t = 0.0 if den == 0 else max(0.0, min(1.0, (wx*vx+wy*vy)/den))
    return math.hypot(p[0]-a[0]-t*vx, p[1]-a[1]-t*vy)

def main():
    anchors = []
    for line in ANCHORS_FILE.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            lat, lon = map(float, line.split(","))
            anchors.append((lon, lat))
    if len(anchors) != 41:
        raise RuntimeError(f"Expected 41 anchors, got {len(anchors)}")
    source = json.loads(SOURCE_FILE.read_text(encoding="utf-8"))
    features = source.get("features", [])
    route = next((f for f in features if f.get("properties", {}).get("kind") == "route_centerline"), None)
    controls = [f.get("geometry", {}).get("coordinates") for f in features if f.get("properties", {}).get("kind") == "yandex_control_point"]
    if route is None or len(controls) != 41:
        raise RuntimeError("Bundled OSRM route and all 41 anchor control features are required")
    for i, (a, b) in enumerate(zip(anchors, controls), 1):
        if hav(a, b) > 0.25:
            raise RuntimeError(f"Control point {i} differs from anchors.txt")
    raw = route.get("geometry", {}).get("coordinates", [])
    if len(raw) < 2:
        raise RuntimeError("OSRM route has fewer than two source vertices")
    # Remove only consecutive exact duplicates from the returned source line.
    points = []
    for p in raw:
        q = [float(p[0]), float(p[1])]
        if len(q) != 2 or not all(math.isfinite(v) for v in q):
            raise RuntimeError("Invalid source coordinate")
        if not points or q != points[-1]:
            points.append(q)
    if len(points) < 2:
        raise RuntimeError("Route collapsed after duplicate cleanup")
    steps = [hav(a, b) for a, b in zip(points, points[1:])]
    origin = anchors[0]
    local_points = [local(p, origin) for p in points]
    offsets = []
    for anchor in anchors:
        q = local(anchor, origin)
        offsets.append(min(segdist(q, local_points[i], local_points[i+1]) for i in range(len(points)-1)))
    distance = sum(steps)
    mean_step, min_step, max_step = distance/len(steps), min(steps), max(steps)
    max_offset = max(offsets)
    if mean_step > MAX_MEAN or max_step > MAX_STEP or max_offset > MAX_ANCHOR:
        raise RuntimeError(f"Route rejected: mean={mean_step:.3f}, max={max_step:.3f}, anchor={max_offset:.3f}")
    props = {
        "kind": "route_centerline", "source": "OSRM match (chunked)",
        "source_detail": "Preserved OSRM matched road geometry; consecutive exact duplicate coordinates removed only.",
        "source_geometry": "Real OSRM matched road geometry; no interpolation or synthetic vertices.",
        "anchor_count": 41, "vertex_count": len(points), "distance_m": distance,
        "mean_step_m": mean_step, "min_step_m": min_step, "max_step_m": max_step,
        "max_anchor_offset_m": max_offset, "simplification": "none; RDP disabled",
        "rdp_tolerance_m": 0, "geometry": "source road geometry; no interpolation"
    }
    feature = {"type":"Feature","properties":props,"geometry":{"type":"LineString","coordinates":points}}
    collection = {"type":"FeatureCollection","features":[feature]}
    encoded = json.dumps(collection, separators=(",",":"), ensure_ascii=False)
    (TRACK/"route.geojson").write_text(encoded, encoding="utf-8")
    (TRACK/"route_simplified.geojson").write_text(encoded, encoding="utf-8")
    half = len(points)//2
    fragments = {"start":points[:5], "middle":points[max(0,half-2):half+3], "finish":points[-5:]}
    validation = {
        "status":"validated", "source":props["source"], "source_geometry":props["source_geometry"],
        "acceptance_limits":{"mean_step_m_max":MAX_MEAN,"max_step_m_max":MAX_STEP,"max_anchor_offset_m":MAX_ANCHOR,"anchor_count":41},
        "raw_vertex_count":len(raw), "vertex_count":len(points), "distance_m":distance,
        "mean_step_m":mean_step, "min_step_m":min_step, "max_step_m":max_step,
        "max_anchor_offset_m":max_offset, "anchor_offsets_m":[round(v,3) for v in offsets],
        "rdp_tolerance_m":0, "rdp_applied":False, "interpolation_used":False,
        "fragments_lon_lat":fragments,
        "note":"Only consecutive exact duplicate source coordinates removed. No interpolation; RDP disabled."
    }
    (TRACK/"route_validation.json").write_text(json.dumps(validation,indent=2,ensure_ascii=False),encoding="utf-8")
    report = {
        "status":"accepted", "route_generated":True, "selected_source":props["source"],
        "acceptance_limits":validation["acceptance_limits"],
        "sources":[
            {"source":"OSRM match (chunked)","http_status":"not retained in preserved run report","raw_vertices":len(raw),"final_vertices":len(points),"distance_m":distance,"mean_step_m":mean_step,"max_step_m":max_step,"max_anchor_offset_m":max_offset,"accepted":True},
            {"source":"Valhalla (chunked)","http_status":"not retained in preserved run report","vertices":177,"distance_m":5470.66,"mean_step_m":31.083,"max_step_m":146.78,"max_anchor_offset_m":9.807,"accepted":True},
            {"source":"Overpass OSM road graph","http_status":"not retained in preserved run report","vertices":143,"distance_m":5506.64,"mean_step_m":38.779,"max_step_m":207.443,"max_anchor_offset_m":9.757,"accepted":False,"reason":"max gap exceeds 150 m"},
            {"source":"OpenStreetMap bundled snapshot","http_status":"bundled local data; no HTTP request","vertices":261,"distance_m":5782.344,"mean_step_m":22.240,"max_step_m":146.791,"max_anchor_offset_m":0,"accepted":True,"selection_note":"Not selected; OSRM/Valhalla routed road-matched geometry preferred."}
        ],
        "http_status_note":"HTTP status codes were not retained in prior reports/logs; not inferred.",
        "rdp_applied":False,"interpolation_used":False,
        "note":"Deterministic offline build from bundled OSRM geometry and 41 supplied anchors."
    }
    (TRACK/"route_sources_report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
    print(json.dumps(validation,indent=2,ensure_ascii=False))

if __name__ == "__main__":
    try: main()
    except Exception as exc:
        print("ROUTE_BUILD_ERROR: "+str(exc), file=sys.stderr)
        raise
