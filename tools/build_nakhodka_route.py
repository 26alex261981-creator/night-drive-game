#!/usr/bin/env python3
"""Deterministic offline build of the Nakhodka route from bundled OSM geometry."""
from __future__ import annotations
import json, math, pathlib, sys
ROOT=pathlib.Path(__file__).resolve().parents[1]
TRACK=ROOT/"godot"/"tracks"/"nakhodka"
ANCHORS_FILE=TRACK/"anchors.txt"
SOURCE_FILE=ROOT/"data"/"route-centerline.geojson"
R=6371000.0
MAX_MEAN=50.0
MAX_STEP=150.0
MAX_ANCHOR=15.0
TOLERANCES=(1.5,1.0,0.5)

def anchors_read():
    result=[]
    for line in ANCHORS_FILE.read_text(encoding="utf-8").splitlines():
        line=line.strip()
        if line and not line.startswith("#"):
            lat,lon=map(float,line.split(","))
            result.append((lon,lat))
    if len(result)!=41:
        raise RuntimeError(f"Expected 41 original anchors, got {len(result)}")
    return result

def hav(a,b):
    lon1,lat1=a; lon2,lat2=b
    p1,p2=math.radians(lat1),math.radians(lat2)
    dp,dl=math.radians(lat2-lat1),math.radians(lon2-lon1)
    h=math.sin(dp/2)**2+math.cos(p1)*math.cos(p2)*math.sin(dl/2)**2
    return 2*R*math.asin(math.sqrt(h))

def xy(p,o):
    return ((p[0]-o[0])*math.pi/180*R*math.cos(math.radians(o[1])),
            (p[1]-o[1])*math.pi/180*R)

def segdist(p,a,b):
    vx,vy=b[0]-a[0],b[1]-a[1]
    wx,wy=p[0]-a[0],p[1]-a[1]
    den=vx*vx+vy*vy
    t=0 if den==0 else max(0,min(1,(wx*vx+wy*vy)/den))
    return math.hypot(p[0]-a[0]-t*vx,p[1]-a[1]-t*vy)

def rdp_indices(points,origin,epsilon):
    local=[xy(p,origin) for p in points]
    def walk(first,last):
        best,index=-1,-1
        for i in range(first+1,last):
            d=segdist(local[i],local[first],local[last])
            if d>best: best,index=d,i
        if best>epsilon and first<index<last:
            return walk(first,index)[:-1]+walk(index,last)
        return [first,last]
    return walk(0,len(points)-1)

def metrics(points,anchors,origin):
    if len(points)<2: raise RuntimeError("Route has fewer than two vertices")
    steps=[hav(a,b) for a,b in zip(points,points[1:])]
    local=[xy(p,origin) for p in points]
    offsets=[min(segdist(xy(anchor,origin),local[i],local[i+1]) for i in range(len(local)-1)) for anchor in anchors]
    worst=max(range(len(steps)),key=steps.__getitem__)
    return {"vertices":len(points),"distance_m":sum(steps),"mean_step_m":sum(steps)/len(steps),
            "min_step_m":min(steps),"max_step_m":max(steps),"max_step_index":worst,
            "max_step_endpoints_lon_lat":[points[worst],points[worst+1]],
            "max_anchor_offset_m":max(offsets),"anchor_offsets_m":offsets}

def source_read(anchors):
    data=json.loads(SOURCE_FILE.read_text(encoding="utf-8"))
    features=data.get("features",[])
    route=next((f for f in features if f.get("properties",{}).get("kind")=="route_centerline"),None)
    controls=[f.get("geometry",{}).get("coordinates") for f in features if f.get("properties",{}).get("kind")=="yandex_control_point"]
    if route is None or route.get("geometry",{}).get("type")!="LineString" or len(controls)!=41:
        raise RuntimeError("Bundled OSM centerline and 41 control points are required")
    for i,(a,b) in enumerate(zip(anchors,controls),1):
        if hav(a,b)>0.25: raise RuntimeError(f"Control point {i} differs from anchors.txt")
    points=route["geometry"].get("coordinates",[])
    if len(points)<2 or any(len(p)<2 or not all(math.isfinite(float(v)) for v in p[:2]) for p in points):
        raise RuntimeError("Bundled centerline contains invalid geometry")
    return points

def main():
    TRACK.mkdir(parents=True,exist_ok=True)
    anchors=anchors_read()
    origin=(sum(p[0] for p in anchors)/41,sum(p[1] for p in anchors)/41)
    source=source_read(anchors)
    source_stats=metrics(source,anchors,origin)
    if source_stats["mean_step_m"]>MAX_MEAN or source_stats["max_step_m"]>MAX_STEP or source_stats["max_anchor_offset_m"]>MAX_ANCHOR:
        raise RuntimeError("Bundled OSM source fails geometry limits")
    trials=[]
    final=None
    tolerance=0.0
    for epsilon in TOLERANCES:
        candidate=[source[i] for i in rdp_indices(source,origin,epsilon)]
        m=metrics(candidate,anchors,origin)
        accepted=m["mean_step_m"]<=MAX_MEAN and m["max_step_m"]<=MAX_STEP and m["max_anchor_offset_m"]<=MAX_ANCHOR
        trials.append({"tolerance_m":epsilon,"vertices":m["vertices"],"mean_step_m":m["mean_step_m"],"max_step_m":m["max_step_m"],"max_anchor_offset_m":m["max_anchor_offset_m"],"accepted":accepted})
        if accepted: final,tolerance=candidate,epsilon; break
    if final is None: final=list(source) # Keep original road vertices; never interpolate.
    m=metrics(final,anchors,origin)
    if m["mean_step_m"]>MAX_MEAN or m["max_step_m"]>MAX_STEP or m["max_anchor_offset_m"]>MAX_ANCHOR or m["min_step_m"]<0.01:
        raise RuntimeError("Final source geometry failed density, anchor, or duplicate-point checks")
    source_name="OpenStreetMap road graph (bundled snapshot)"
    props={"kind":"route_centerline","source":source_name,
           "source_detail":"Bundled OSM road-graph centerline constrained by all 41 original Yandex map anchors.",
           "source_geometry":"Mapped OSM road nodes plus supplied control coordinates; no interpolation.",
           "anchor_count":41,"vertex_count":len(final),"distance_m":m["distance_m"],
           "mean_step_m":m["mean_step_m"],"min_step_m":m["min_step_m"],"max_step_m":m["max_step_m"],
           "max_anchor_offset_m":m["max_anchor_offset_m"],"simplification":"none" if tolerance==0 else "Ramer-Douglas-Peucker",
           "rdp_tolerance_m":tolerance,"geometry":"source road geometry; no interpolation"}
    collection={"type":"FeatureCollection","features":[{"type":"Feature","properties":props,
                "geometry":{"type":"LineString","coordinates":final}}]}
    encoded=json.dumps(collection,separators=(",",":"),ensure_ascii=False)
    (TRACK/"route.geojson").write_text(encoded,encoding="utf-8")
    (TRACK/"route_simplified.geojson").write_text(encoded,encoding="utf-8")
    worst=m["max_step_index"]
    fragments={"start":final[:5],"middle":final[max(0,len(final)//2-2):len(final)//2+3],"finish":final[-5:]}
    report={"status":"validated","source":source_name,"source_detail":props["source_detail"],
            "source_geometry":"Bundled real-road source; no network calls or synthetic interpolation.",
            "attempts":[{"source":source_name,**source_stats,"approved_source":True,"accepted_density":True}],
            "rdp_trials":trials,"distance_m":m["distance_m"],"full_vertex_count":len(source),
            "simplified_vertex_count":len(final),"mean_step_m":m["mean_step_m"],"min_step_m":m["min_step_m"],
            "max_step_m":m["max_step_m"],"max_step_index":worst,
            "max_step_endpoints_lon_lat":[final[worst],final[worst+1]],"rdp_tolerance_m":tolerance,
            "anchor_count":41,"anchor_offsets_m":[round(v,3) for v in m["anchor_offsets_m"]],
            "max_anchor_offset_m":round(m["max_anchor_offset_m"],3),"fragments_lon_lat":fragments,
            "interpolation_used":False}
    (TRACK/"route_validation.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
    summary={"status":"accepted","route_generated":True,"source":source_name,
             "source_file":"data/route-centerline.geojson","source_vertices":len(source),
             "final_vertices":len(final),"distance_m":m["distance_m"],"mean_step_m":m["mean_step_m"],
             "max_step_m":m["max_step_m"],"max_anchor_offset_m":m["max_anchor_offset_m"],
             "acceptance_limits":{"mean_step_m_max":MAX_MEAN,"max_step_m_max":MAX_STEP,
                                  "max_anchor_offset_m":MAX_ANCHOR,"anchor_count":41},
             "rdp_trials":trials,"rdp_tolerance_m":tolerance,"interpolation_used":False,
             "note":"Deterministic local build from bundled OSM road geometry and 41 supplied anchors; no online routing and no invented points."}
    (TRACK/"route_sources_report.json").write_text(json.dumps(summary,indent=2,ensure_ascii=False),encoding="utf-8")
    print(json.dumps(report,indent=2,ensure_ascii=False))

if __name__=="__main__":
    try: main()
    except Exception as exc:
        print("ROUTE_BUILD_ERROR: "+str(exc),file=sys.stderr)
        raise
