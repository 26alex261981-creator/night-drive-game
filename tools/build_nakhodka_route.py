#!/usr/bin/env python3
"""Build the authoritative Nakhodka sprint route from the 41 Yandex anchors.

Network access is used only by this build-time script in GitHub Actions.
The game loads the generated GeoJSON resources and never calls this script.
"""
from __future__ import annotations
import json, math, pathlib, sys, urllib.parse, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
TRACK = ROOT / "godot" / "tracks" / "nakhodka"
ANCHORS_FILE = TRACK / "anchors.txt"
OSRM = "https://router.project-osrm.org/route/v1/driving/"
MAX_ANCHOR_OFFSET_M = 15.0
MIN_ROUTE_VERTICES = 200
SIMPLIFY_TOLERANCE_M = 1.5

def read_anchors():
    pts=[]
    for line in ANCHORS_FILE.read_text(encoding="utf-8").splitlines():
        line=line.strip()
        if line and not line.startswith("#"):
            lat,lon=map(float,line.split(","))
            pts.append((lon,lat))
    if len(pts)!=41:
        raise RuntimeError(f"Expected exactly 41 anchors, got {len(pts)}")
    return pts

def haversine(a,b):
    lon1,lat1=a; lon2,lat2=b
    p1,p2=math.radians(lat1),math.radians(lat2)
    dp=math.radians(lat2-lat1); dl=math.radians(lon2-lon1)
    h=math.sin(dp/2)**2+math.cos(p1)*math.cos(p2)*math.sin(dl/2)**2
    return 6371000*2*math.asin(math.sqrt(h))

def local_xy(p, lon0, lat0):
    lon,lat=p
    return ((lon-lon0)*math.cos(math.radians(lat0))*111320.0,
            (lat-lat0)*110540.0)

def point_segment_distance(p,a,b):
    vx,vy=b[0]-a[0],b[1]-a[1]
    wx,wy=p[0]-a[0],p[1]-a[1]
    d=vx*vx+vy*vy
    t=0.0 if d==0 else max(0.0,min(1.0,(wx*vx+wy*vy)/d))
    return math.hypot(p[0]-(a[0]+t*vx),p[1]-(a[1]+t*vy))

def rdp(points, eps):
    if len(points)<=2: return points
    a,b=points[0],points[-1]
    best=-1.0; idx=0
    for i in range(1,len(points)-1):
        d=point_segment_distance(points[i],a,b)
        if d>best: best,idx=d,i
    if best>eps:
        left=rdp(points[:idx+1],eps)
        right=rdp(points[idx:],eps)
        return left[:-1]+right
    return [a,b]

def main():
    TRACK.mkdir(parents=True,exist_ok=True)
    anchors=read_anchors()
    coord_text=";".join(f"{lon:.6f},{lat:.6f}" for lon,lat in anchors)
    url=OSRM+coord_text+"?overview=full&geometries=geojson&steps=true&continue_straight=false"
    req=urllib.request.Request(url,headers={"User-Agent":"NakhodkaRoadRace-build/1.0"})
    with urllib.request.urlopen(req,timeout=90) as response:
        payload=json.loads(response.read().decode("utf-8"))
    if payload.get("code")!="Ok" or not payload.get("routes"):
        raise RuntimeError("OSRM did not return a route: "+json.dumps(payload)[:1200])
    route=payload["routes"][0]
    coords=route["geometry"]["coordinates"]
    distance=float(route["distance"])
    if distance>3000 and len(coords)<MIN_ROUTE_VERTICES:
        raise RuntimeError(f"Suspicious OSRM geometry: {len(coords)} vertices for {distance:.1f} m")
    if len(coords)<MIN_ROUTE_VERTICES:
        raise RuntimeError(f"OSRM returned only {len(coords)} vertices; refusing to approximate the road")

    lon0=sum(p[0] for p in anchors)/len(anchors)
    lat0=sum(p[1] for p in anchors)/len(anchors)
    local=[local_xy(p,lon0,lat0) for p in coords]
    anchor_local=[local_xy(p,lon0,lat0) for p in anchors]
    offsets=[]
    for i,p in enumerate(anchor_local):
        d=min(point_segment_distance(p,local[j],local[j+1]) for j in range(len(local)-1))
        offsets.append(d)
        if d>MAX_ANCHOR_OFFSET_M:
            raise RuntimeError(f"Anchor {i+1} is {d:.2f} m from OSRM route (>15 m); route rejected")

    simplified=rdp(local,SIMPLIFY_TOLERANCE_M)
    tolerance=SIMPLIFY_TOLERANCE_M
    if len(simplified)<150:
        tolerance=0.75
        simplified=rdp(local,tolerance)
    if len(simplified)<150:
        raise RuntimeError(f"Only {len(simplified)} vertices after RDP; refusing to lose road detail")
    # Keep exact original lon/lat coordinates from OSRM for each selected vertex.
    simplified_coords=[]
    cursor=0
    for q in simplified:
        while cursor<len(local)-1 and math.hypot(local[cursor][0]-q[0],local[cursor][1]-q[1])>1e-6:
            cursor+=1
        simplified_coords.append(coords[cursor])

    full_feature={"type":"Feature","properties":{
        "source":"OSRM public driving router","distance_m":distance,
        "duration_s":route.get("duration"),"anchor_count":len(anchors),
        "vertex_count":len(coords),"geometry":"OSRM full GeoJSON; not an anchor spline"
    },"geometry":{"type":"LineString","coordinates":coords}}
    simple_feature={"type":"Feature","properties":{
        **full_feature["properties"],"simplification":"Ramer-Douglas-Peucker",
        "tolerance_m":tolerance,"vertex_count":len(simplified_coords)
    },"geometry":{"type":"LineString","coordinates":simplified_coords}}
    (TRACK/"route.geojson").write_text(json.dumps({"type":"FeatureCollection","features":[full_feature]},separators=(",",":")),encoding="utf-8")
    (TRACK/"route_simplified.geojson").write_text(json.dumps({"type":"FeatureCollection","features":[simple_feature]},separators=(",",":")),encoding="utf-8")
    (TRACK/"projection.json").write_text(json.dumps({
        "crs":"local equirectangular approximation","origin_latitude":lat0,
        "origin_longitude":lon0,"meters_per_degree_latitude":110540.0,
        "meters_per_degree_longitude":math.cos(math.radians(lat0))*111320.0,
        "godot_units_per_meter":1.0
    },indent=2),encoding="utf-8")

    forks=[]
    for leg_index,leg in enumerate(route.get("legs",[])):
        for step_index,step in enumerate(leg.get("steps",[])):
            for intersection in step.get("intersections",[]):
                bearings=intersection.get("bearings",[])
                if len(bearings)>=3:
                    forks.append({"location":intersection.get("location"),
                                  "bearings":bearings,"entry":intersection.get("entry"),
                                  "in":intersection.get("in"),"out":intersection.get("out"),
                                  "leg_index":leg_index,"step_index":step_index})
    (TRACK/"forks.json").write_text(json.dumps({"source":"OSRM route steps intersections",
        "junctions_with_3_or_more_bearings":forks},indent=2),encoding="utf-8")
    fragments={}
    for name,indexes in {"start":range(0,min(5,len(coords))),
                         "middle":range(max(0,len(coords)//2-2),min(len(coords),len(coords)//2+3)),
                         "finish":range(max(0,len(coords)-5),len(coords))}.items():
        fragments[name]=[coords[i] for i in indexes]
    report={"status":"validated","distance_m":distance,"duration_s":route.get("duration"),
        "full_vertex_count":len(coords),"simplified_vertex_count":len(simplified_coords),
        "rdp_tolerance_m":tolerance,"anchor_offsets_m":[round(x,3) for x in offsets],
        "max_anchor_offset_m":round(max(offsets),3),"fork_count":len(forks),
        "fragments_lon_lat":fragments,"waypoint_count":len(payload.get("waypoints",[]))}
    (TRACK/"route_validation.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2))
if __name__=="__main__":
    try: main()
    except Exception as exc:
        print(f"ROUTE_BUILD_ERROR: {exc}",file=sys.stderr)
        raise

# Trigger a route-build run after the workflow definition is registered.
