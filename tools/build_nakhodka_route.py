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

def fetch_json(url, data=None, timeout=35):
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
        payload=fetch_json("https://valhalla1.openstreetmap.de/route",body,35)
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
    # Prefer Overpass's raw way/node graph. The core OSM map API is diagnostic-only
    # fallback: it can expose source sparsity but is not accepted as final route source.
    import heapq
    query='[out:json][timeout:30];way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|service)$"](42.776,132.808,42.793,132.854);(._;>;);out body qt;'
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
            with urllib.request.urlopen(req,timeout=20) as response:
                payload=json.loads(response.read().decode("utf-8"))
            break
        except Exception as exc:
            errors.append(endpoint+": "+str(exc)[:250])
    nodes={}
    way_records=[]
    source_label="Overpass OSM road graph"
    if payload is not None:
        for element in payload.get("elements",[]):
            if element.get("type")=="node":
                nodes[str(element["id"])]=(float(element["lon"]),float(element["lat"]))
        for element in payload.get("elements",[]):
            if element.get("type")=="way":
                tags=element.get("tags",{})
                refs=[str(ref) for ref in element.get("nodes",[])]
                way_records.append((tags,refs))
    if not way_records:
        # Public OSM map API is only used to report diagnostic source density.
        map_url="https://api.openstreetmap.org/api/0.6/map?bbox=132.808,42.776,132.854,42.793"
        req=urllib.request.Request(map_url,headers={"User-Agent":"NakhodkaRoadRace-build/1.0","Accept":"application/xml"})
        try:
            with urllib.request.urlopen(req,timeout=40) as response:
                root=ET.fromstring(response.read())
            nodes={node.attrib["id"]:(float(node.attrib["lon"]),float(node.attrib["lat"])) for node in root.findall("node")}
            for way in root.findall("way"):
                tags={tag.attrib.get("k"):tag.attrib.get("v") for tag in way.findall("tag")}
                refs=[nd.attrib["ref"] for nd in way.findall("nd")]
                way_records.append((tags,refs))
            source_label="OpenStreetMap core API road graph (diagnostic only)"
        except Exception as exc:
            errors.append("OSM core API: "+str(exc)[:300])
    graph={}
    way_count=0
    penalties={"motorway":1.0,"trunk":1.0,"primary":1.0,"secondary":1.02,
        "tertiary":1.08,"unclassified":1.12,"residential":1.18,"service":1.35}
    for tags,refs in way_records:
        highway=tags.get("highway","")
        if highway not in penalties:
            continue
        refs=[ref for ref in refs if ref in nodes]
        if len(refs)<2:
            continue
        way_count+=1
        for u,v in zip(refs,refs[1:]):
            distance=haversine(nodes[u],nodes[v])
            if distance<0.05:
                continue
            cost=distance*penalties[highway]
            graph.setdefault(u,[]).append((v,cost))
            graph.setdefault(v,[]).append((u,cost))
    if not graph:
        raise RuntimeError("No connected drivable-road graph from Overpass or OSM core API: "+" | ".join(errors))
    node_ids=list(graph.keys())
    snapped=[]
    snap_offsets=[]
    for anchor in anchors:
        nearest=min(node_ids,key=lambda node_id:haversine(anchor,nodes[node_id]))
        snapped.append(nearest)
        snap_offsets.append(haversine(anchor,nodes[nearest]))
    def shortest_path(source,target):
        distances={source:0.0}
        previous={}
        queue=[(0.0,source)]
        while queue:
            cost,node=heapq.heappop(queue)
            if cost!=distances.get(node):
                continue
            if node==target:
                break
            for neighbor,weight in graph.get(node,[]):
                candidate=cost+weight
                if candidate<distances.get(neighbor,float("inf")):
                    distances[neighbor]=candidate
                    previous[neighbor]=node
                    heapq.heappush(queue,(candidate,neighbor))
        if target not in distances:
            raise RuntimeError("OSM road graph is disconnected between consecutive anchors")
        path=[target]
        while path[-1]!=source:
            path.append(previous[path[-1]])
        path.reverse()
        return path
    coords=[]
    for i,(source,target) in enumerate(zip(snapped,snapped[1:])):
        path=shortest_path(source,target)
        part=[nodes[node_id] for node_id in path]
        if coords and part:
            if coords[-1]==part[0]:
                coords.extend(part[1:])
            else:
                gap=haversine(coords[-1],part[0])
                if gap>35:
                    raise RuntimeError("OSM route legs do not join at anchor %d (%.1f m)" % (i+1,gap))
                coords.extend(part)
        else:
            coords.extend(part)
    if len(coords)<2:
        raise RuntimeError("OSM road graph produced fewer than two route nodes")
    return coords,{"distance_m":sum(haversine(a,b) for a,b in zip(coords,coords[1:])),"way_count":way_count,
        "snapped_anchor_offsets_m":[round(value,2) for value in snap_offsets]},source_label


def main():
    TRACK.mkdir(parents=True,exist_ok=True)
    anchors=read_anchors()
    attempts=[]
    coords=meta=None
    source=None
    for name,fn in [("OSRM match",route_from_osrm_match),("Valhalla",route_from_valhalla),("Overpass",route_from_overpass)]:
        try:
            candidate,candidate_meta,candidate_source=fn(anchors)
            if len(candidate)<2: raise RuntimeError("source returned fewer than two coordinates")
            # Density is measured on the actual returned source geometry, never interpolated.
            steps=[haversine(a,b) for a,b in zip(candidate,candidate[1:])]
            mean_step=sum(steps)/len(steps)
            max_step=max(steps)
            worst_index=max(range(len(steps)),key=lambda i:steps[i])
            anchor_offsets=[]
            anchor_xy=[local_xy(p,anchors[0][0],anchors[0][1]) for p in candidate]
            for anchor in anchors:
                point=local_xy(anchor,anchors[0][0],anchors[0][1])
                anchor_offsets.append(min(point_segment_distance(point,anchor_xy[j],anchor_xy[j+1]) for j in range(len(anchor_xy)-1)))
            approved_source=candidate_source.startswith(("Valhalla","OSRM match","Overpass"))
            accepted=mean_step<=50 and max_step<=150 and max(anchor_offsets)<=MAX_ANCHOR_OFFSET_M and approved_source
            attempts.append({"source":candidate_source,"vertices":len(candidate),
                             "distance_m":round(sum(steps),2),
                             "mean_step_m":round(mean_step,3),"min_step_m":round(min(steps),3),
                             "max_step_m":round(max_step,3),"max_step_index":worst_index,
                             "max_step_endpoints_lon_lat":[candidate[worst_index],candidate[worst_index+1]],
                             "max_anchor_offset_m":round(max(anchor_offsets),3),
                             "anchor_offsets_m":[round(value,2) for value in anchor_offsets],
                             "approved_source":approved_source,"accepted_density":accepted})
            if accepted:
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
    def map_rdp_to_source(epsilon):
        reduced=rdp(local,epsilon)
        mapped=[]
        cursor=0
        for q in reduced:
            while cursor<len(local)-1 and math.hypot(local[cursor][0]-q[0],local[cursor][1]-q[1])>1e-6:
                cursor+=1
            mapped.append(coords[cursor])
        return mapped

    def route_metrics(points):
        point_xy=[local_xy(p,lon0,lat0) for p in points]
        segment_steps=[haversine(a,b) for a,b in zip(points,points[1:])]
        anchor_distances=[min(point_segment_distance(local_xy(anchor,lon0,lat0),point_xy[j],point_xy[j+1])
                              for j in range(len(point_xy)-1)) for anchor in anchors]
        return segment_steps,anchor_distances

    # RDP is accepted only if the simplified, real-source vertices themselves
    # still satisfy the agreed density and anchor-offset limits.
    simplified_coords=None
    tolerance=None
    for epsilon in (SIMPLIFY_TOLERANCE_M,1.0,0.5):
        candidate=map_rdp_to_source(epsilon)
        candidate_steps,candidate_offsets=route_metrics(candidate)
        if (candidate_steps and sum(candidate_steps)/len(candidate_steps)<=50.0
                and max(candidate_steps)<=150.0 and max(candidate_offsets)<=MAX_ANCHOR_OFFSET_M):
            simplified_coords=candidate
            tolerance=epsilon
            break
    if simplified_coords is None:
        # No RDP: preserve every original OSRM/Valhalla/Overpass source vertex.
        simplified_coords=list(coords)
        tolerance=0.0
    final_steps,final_offsets=route_metrics(simplified_coords)
    final_mean=sum(final_steps)/len(final_steps)
    final_max=max(final_steps)
    final_distance=sum(final_steps)
    final_max_anchor=max(final_offsets)
    if final_mean>50.0 or final_max>150.0 or final_max_anchor>MAX_ANCHOR_OFFSET_M:
        raise RuntimeError("Final route geometry failed post-simplification limits: mean %.3f m, max %.3f m, anchor offset %.3f m" %
                           (final_mean,final_max,final_max_anchor))
    properties={"kind":"route_centerline","source":source,"distance_m":final_distance,"anchor_count":len(anchors),
        "vertex_count":len(simplified_coords),"mean_step_m":final_mean,"min_step_m":min(final_steps),
        "max_step_m":final_max,"max_anchor_offset_m":final_max_anchor,"geometry":"source road geometry; no interpolation"}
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
        fragments[name]=[simplified_coords[i] for i in indexes]
    report={"status":"validated","source":source,"attempts":attempts,
        "distance_m":final_distance,"full_vertex_count":len(coords),
        "simplified_vertex_count":len(simplified_coords),"mean_step_m":final_mean,
        "min_step_m":min(final_steps),"max_step_m":final_max,"rdp_tolerance_m":tolerance,
        "anchor_offsets_m":[round(x,3) for x in final_offsets],"max_anchor_offset_m":round(final_max_anchor,3),
        "fragments_lon_lat":fragments}
    (TRACK/"route_validation.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2))

if __name__=="__main__":
    try: main()
    except Exception as exc:
        print(f"ROUTE_BUILD_ERROR: {exc}",file=sys.stderr)
        raise

# Trigger a route-build run after the workflow definition is registered.
