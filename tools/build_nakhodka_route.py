#!/usr/bin/env python3
"""Build the authoritative Nakhodka sprint route from the 41 Yandex anchors.

Network access is used only by this build-time script in GitHub Actions.
The game loads the generated GeoJSON resources and never calls this script.
"""
from __future__ import annotations
import json, math, pathlib, sys, urllib.parse, urllib.request, urllib.error, xml.etree.ElementTree as ET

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

def fetch_json(url, data=None, timeout=90):
    headers={"User-Agent":"NakhodkaRoadRace-build/1.0","Accept":"application/json"}
    body=None if data is None else json.dumps(data).encode("utf-8")
    if body is not None: headers["Content-Type"]="application/json"
    req=urllib.request.Request(url,data=body,headers=headers)
    try:
        with urllib.request.urlopen(req,timeout=timeout) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail=exc.read().decode("utf-8","replace")[:1200]
        raise RuntimeError(f"HTTP {exc.code} from {url.split('?')[0]}: {detail}") from exc

def decode_polyline(encoded, precision=6):
    factor=10**precision
    index=0
    lat=0
    lon=0
    points=[]
    while index<len(encoded):
        values=[]
        for _ in range(2):
            result=0
            shift=0
            while True:
                if index>=len(encoded): raise RuntimeError("truncated Valhalla encoded polyline")
                byte=ord(encoded[index])-63
                index+=1
                result|=(byte & 0x1f)<<shift
                shift+=5
                if byte<0x20: break
            delta=~(result>>1) if result & 1 else result>>1
            values.append(delta)
        lat+=values[0]
        lon+=values[1]
        points.append((lon/factor,lat/factor))
    return points

def extract_valhalla(payload):
    # Valhalla shape_format=geojson can return a Feature geometry or trip legs.
    if payload.get("type")=="Feature":
        return payload["geometry"]["coordinates"], payload
    if payload.get("type")=="FeatureCollection":
        return payload["features"][0]["geometry"]["coordinates"], payload
    trip=payload.get("trip",payload)
    if trip.get("geometry") and isinstance(trip["geometry"],dict):
        return trip["geometry"]["coordinates"], trip
    legs=trip.get("legs",[])
    coords=[]
    for leg in legs:
        shape=leg.get("shape")
        if isinstance(shape,dict) and shape.get("type")=="LineString":
            part=shape["coordinates"]
        elif isinstance(shape,list):
            part=shape
        elif isinstance(shape,str):
            part=decode_polyline(shape,6)
        else:
            raise RuntimeError("Valhalla leg did not contain GeoJSON or polyline6 coordinates")
        coords.extend(part if not coords else part[1:])
    if len(coords)<2: raise RuntimeError("Valhalla response has no usable route geometry")
    return coords,trip

def stitch_chunks(chunks):
    result=[]
    for part in chunks:
        if len(part)<2: raise RuntimeError("routing chunk returned fewer than two points")
        if result:
            gap=haversine(result[-1],part[0])
            if gap>35:
                raise RuntimeError("routing chunks do not join (gap %.1f m)" % gap)
            result.extend(part[1:])
        else:
            result.extend(part)
    return result

def route_from_valhalla(anchors):
    chunks=[]
    start=0
    while start<len(anchors)-1:
        end=min(start+10,len(anchors))
        body={"locations":[{"lat":lat,"lon":lon} for lon,lat in anchors[start:end]],
              "costing":"auto","shape_format":"geojson",
              "units":"kilometers","directions_options":{"units":"kilometers"}}
        payload=fetch_json("https://valhalla1.openstreetmap.de/route",body,120)
        coords,meta=extract_valhalla(payload)
        chunks.append(coords)
        if end==len(anchors): break
        start=end-1
    return stitch_chunks(chunks),{"chunks":len(chunks)},"Valhalla (chunked)"

def route_from_osrm_match(anchors):
    chunks=[]
    start=0
    while start<len(anchors)-1:
        end=min(start+10,len(anchors))
        coord_text=";".join(f"{lon:.6f},{lat:.6f}" for lon,lat in anchors[start:end])
        url="https://router.project-osrm.org/match/v1/driving/"+coord_text+"?overview=full&geometries=geojson&tidy=true&gaps=split"
        payload=fetch_json(url)
        if payload.get("code")!="Ok" or not payload.get("matchings"):
            raise RuntimeError("OSRM match returned no matching: "+json.dumps(payload)[:500])
        best=max(payload["matchings"],key=lambda m:m.get("confidence",0))
        chunks.append(best["geometry"]["coordinates"])
        if end==len(anchors): break
        start=end-1
    return stitch_chunks(chunks),{"chunks":len(chunks)},"OSRM match (chunked)"

def route_from_overpass(anchors):
    # Restrict to drivable road classes and try independent public mirrors.
    query='[out:json][timeout:35];way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|service)$"](42.776,132.808,42.793,132.854);out geom qt;'
    encoded=urllib.parse.urlencode({"data":query}).encode("utf-8")
    endpoints=[
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.nchc.org.tw/api/interpreter"
    ]
    errors=[]
    payload=None
    for endpoint in endpoints:
        req=urllib.request.Request(endpoint,data=encoded,
            headers={"User-Agent":"NakhodkaRoadRace-build/1.0","Content-Type":"application/x-www-form-urlencoded","Accept":"application/json"})
        try:
            with urllib.request.urlopen(req,timeout=45) as response:
                payload=json.loads(response.read().decode("utf-8"))
            break
        except Exception as exc:
            errors.append(endpoint+": "+str(exc)[:300])
    ways=[]
    if payload is not None:
        for element in payload.get("elements",[]):
            geom=element.get("geometry",[])
            if len(geom)>=2:
                ways.append([(p["lon"],p["lat"]) for p in geom])
    if not ways:
        # The core OSM map API returns raw way-node geometry without Overpass.
        map_url="https://api.openstreetmap.org/api/0.6/map?bbox=132.808,42.776,132.854,42.793"
        req=urllib.request.Request(map_url,headers={"User-Agent":"NakhodkaRoadRace-build/1.0","Accept":"application/xml"})
        try:
            with urllib.request.urlopen(req,timeout=60) as response:
                root=ET.fromstring(response.read())
            nodes={node.attrib["id"]:(float(node.attrib["lon"]),float(node.attrib["lat"])) for node in root.findall("node")}
            for way in root.findall("way"):
                tags={tag.attrib.get("k"):tag.attrib.get("v") for tag in way.findall("tag")}
                if tags.get("highway") not in {"motorway","trunk","primary","secondary","tertiary","unclassified","residential","service"}:
                    continue
                coords=[nodes[nd.attrib["ref"]] for nd in way.findall("nd") if nd.attrib["ref"] in nodes]
                if len(coords)>=2: ways.append(coords)
        except Exception as exc:
            errors.append("OSM map API: "+str(exc)[:400])
    if not ways:
        raise RuntimeError("No drivable OSM way geometry from Overpass or core API: "+" | ".join(errors))
    def nearest_vertex_index(point,way):
        return min(range(len(way)),key=lambda i:haversine(point,way[i]))
    def line_distance(point,way):
        p=local_xy(point,anchors[0][0],anchors[0][1])
        line=[local_xy(q,anchors[0][0],anchors[0][1]) for q in way]
        return min(point_segment_distance(p,line[i],line[i+1]) for i in range(len(line)-1))
    selected=[]
    for i,(start_anchor,end_anchor) in enumerate(zip(anchors,anchors[1:])):
        midpoint=((start_anchor[0]+end_anchor[0])/2,(start_anchor[1]+end_anchor[1])/2)
        ranked=[]
        for way in ways:
            da=line_distance(start_anchor,way)
            db=line_distance(end_anchor,way)
            dm=line_distance(midpoint,way)
            ranked.append((da+db+0.5*dm,da,db,way))
        score,da,db,candidate=min(ranked,key=lambda item:item[0])
        if da>35 or db>35:
            raise RuntimeError("No single OSM way spans anchor leg %d (endpoint offsets %.1f/%.1f m)" % (i+1,da,db))
        ia=nearest_vertex_index(start_anchor,candidate)
        ib=nearest_vertex_index(end_anchor,candidate)
        lo=max(0,min(ia,ib)-1)
        hi=min(len(candidate),max(ia,ib)+2)
        part=candidate[lo:hi] if ia<=ib else list(reversed(candidate[lo:hi]))
        if len(part)<2:
            raise RuntimeError("OSM way has no distinct nodes between anchors %d and %d" % (i+1,i+2))
        selected.append(part)
    coords=[]
    for part in selected:
        if coords:
            gap=haversine(coords[-1],part[0])
            if gap>35:
                raise RuntimeError("OSM way fragments are disconnected at join (%.1f m)" % gap)
            coords.extend(part[1:])
        else:
            coords.extend(part)
    return coords,{"distance_m":sum(haversine(a,b) for a,b in zip(coords,coords[1:])),"way_count":len(ways)},"Overpass OSM ways"

def main():
    TRACK.mkdir(parents=True,exist_ok=True)
    anchors=read_anchors()
    attempts=[]
    coords=meta=None
    source=None
    for name,fn in [("Valhalla",route_from_valhalla),("OSRM match",route_from_osrm_match),("Overpass",route_from_overpass)]:
        try:
            candidate,candidate_meta,candidate_source=fn(anchors)
            if len(candidate)<2: raise RuntimeError("source returned fewer than two coordinates")
            # Density is measured on the actual returned source geometry, never interpolated.
            steps=[haversine(a,b) for a,b in zip(candidate,candidate[1:])]
            mean_step=sum(steps)/len(steps)
            max_step=max(steps)
            attempts.append({"source":candidate_source,"vertices":len(candidate),
                             "mean_step_m":round(mean_step,3),"min_step_m":round(min(steps),3),
                             "max_step_m":round(max_step,3),"accepted_density":mean_step<=25 and max_step<=50})
            if mean_step<=25 and max_step<=50:
                coords,meta,source=candidate,candidate_meta,candidate_source
                break
        except Exception as exc:
            attempts.append({"source":name,"error":str(exc)[:1000]})
    if coords is None:
        (TRACK/"route_sources_report.json").write_text(json.dumps(attempts,indent=2),encoding="utf-8")
        raise RuntimeError("All real-road sources failed density validation: "+json.dumps(attempts))

    lon0=sum(p[0] for p in anchors)/len(anchors)
    lat0=sum(p[1] for p in anchors)/len(anchors)
    local=[local_xy(p,lon0,lat0) for p in coords]
    anchor_local=[local_xy(p,lon0,lat0) for p in anchors]
    offsets=[]
    for i,p in enumerate(anchor_local):
        d=min(point_segment_distance(p,local[j],local[j+1]) for j in range(len(local)-1))
        offsets.append(d)
        if d>MAX_ANCHOR_OFFSET_M:
            raise RuntimeError(f"Anchor {i+1} is {d:.2f} m from {source} route (>15 m); route rejected")
    steps=[haversine(a,b) for a,b in zip(coords,coords[1:])]
    simplified=rdp(local,SIMPLIFY_TOLERANCE_M)
    tolerance=SIMPLIFY_TOLERANCE_M
    if len(simplified)<150:
        tolerance=0.75
        simplified=rdp(local,tolerance)
    # Map RDP points back to source coordinates without creating synthetic vertices.
    simplified_coords=[]
    cursor=0
    for q in simplified:
        while cursor<len(local)-1 and math.hypot(local[cursor][0]-q[0],local[cursor][1]-q[1])>1e-6:
            cursor+=1
        simplified_coords.append(coords[cursor])
    properties={"kind":"route_centerline","source":source,"distance_m":sum(steps),"anchor_count":len(anchors),
        "vertex_count":len(coords),"mean_step_m":sum(steps)/len(steps),"min_step_m":min(steps),
        "max_step_m":max(steps),"geometry":"source road geometry; no interpolation"}
    full_feature={"type":"Feature","properties":properties,"geometry":{"type":"LineString","coordinates":coords}}
    simple_feature={"type":"Feature","properties":{**properties,"simplification":"Ramer-Douglas-Peucker",
        "tolerance_m":tolerance,"vertex_count":len(simplified_coords)},
        "geometry":{"type":"LineString","coordinates":simplified_coords}}
    (TRACK/"route.geojson").write_text(json.dumps({"type":"FeatureCollection","features":[full_feature]},separators=(",",":")),encoding="utf-8")
    (TRACK/"route_simplified.geojson").write_text(json.dumps({"type":"FeatureCollection","features":[simple_feature]},separators=(",",":")),encoding="utf-8")
    (TRACK/"projection.json").write_text(json.dumps({"crs":"local equirectangular approximation",
        "origin_latitude":lat0,"origin_longitude":lon0,"meters_per_degree_latitude":110540.0,
        "meters_per_degree_longitude":math.cos(math.radians(lat0))*111320.0,
        "godot_units_per_meter":1.0},indent=2),encoding="utf-8")
    (TRACK/"forks.json").write_text(json.dumps({"source":source,
        "note":"OSM/route response fork inventory is not inferred where the source omits alternatives.",
        "junctions":[]},indent=2),encoding="utf-8")
    fragments={}
    for name,indexes in {"start":range(0,min(5,len(coords))),
        "middle":range(max(0,len(coords)//2-2),min(len(coords),len(coords)//2+3)),
        "finish":range(max(0,len(coords)-5),len(coords))}.items():
        fragments[name]=[coords[i] for i in indexes]
    report={"status":"validated","source":source,"attempts":attempts,
        "distance_m":sum(steps),"full_vertex_count":len(coords),
        "simplified_vertex_count":len(simplified_coords),"mean_step_m":sum(steps)/len(steps),
        "min_step_m":min(steps),"max_step_m":max(steps),"rdp_tolerance_m":tolerance,
        "anchor_offsets_m":[round(x,3) for x in offsets],"max_anchor_offset_m":round(max(offsets),3),
        "fragments_lon_lat":fragments}
    (TRACK/"route_validation.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2))

if __name__=="__main__":
    try: main()
    except Exception as exc:
        print(f"ROUTE_BUILD_ERROR: {exc}",file=sys.stderr)
        raise

# Trigger a route-build run after the workflow definition is registered.
