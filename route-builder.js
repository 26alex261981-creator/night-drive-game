/* Road-centerline reconstruction from OSM ways while preserving every supplied control point. */
(()=> {
 const rad=Math.PI/180, R=6371000;
 const project=(p,lat0,lon0)=>[(p[0]-lon0)*rad*R*Math.cos(lat0*rad),(p[1]-lat0)*rad*R];
 const dist=(a,b)=>Math.hypot(a[0]-b[0],a[1]-b[1]);
 const key=p=>Math.round(p[0]*1000)+','+Math.round(p[1]*1000);
 const nearestOnSegment=(p,a,b)=>{
  const dx=b[0]-a[0],dy=b[1]-a[1],l2=dx*dx+dy*dy;
  const t=l2?Math.max(0,Math.min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/l2)):0;
  const q=[a[0]+t*dx,a[1]+t*dy];
  return {q,t,d:dist(p,q)};
 };
 class Heap{
  constructor(){this.a=[]}
  push(v){let i=this.a.length;this.a.push(v);while(i){let p=(i-1)>>1;if(this.a[p][0]<=v[0])break;this.a[i]=this.a[p];i=p}this.a[i]=v}
  pop(){if(!this.a.length)return null;const top=this.a[0],last=this.a.pop();if(this.a.length){let i=0;while(true){let l=i*2+1,r=l+1;if(l>=this.a.length)break;let c=r<this.a.length&&this.a[r][0]<this.a[l][0]?r:l;if(this.a[c][0]>=last[0])break;this.a[i]=this.a[c];i=c}this.a[i]=last}return top}
 }
 async function build(points){
  const minLon=Math.min(...points.map(p=>p[0]))-.002,maxLon=Math.max(...points.map(p=>p[0]))+.002,minLat=Math.min(...points.map(p=>p[1]))-.002,maxLat=Math.max(...points.map(p=>p[1]))+.002;
  const bbox=[minLat,minLon,maxLat,maxLon].join(',');
  const q='[out:json][timeout:35];way[highway~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road)$"]('+bbox+');out geom;';
  let data=null,lastError='';
  // Prefer a committed, same-origin GeoJSON snapshot. This avoids browser CORS,
  // Overpass rate limits and makes the road layer deterministic on every launch.
  try{
   const localRes=await fetch('./data/nakhodka-roads.geojson',{cache:'no-store'});
   if(localRes.ok){
    const geo=await localRes.json();
    if(geo&&geo.type==='FeatureCollection'&&Array.isArray(geo.features)){
     const elements=geo.features.filter(f=>f&&f.geometry&&['LineString','MultiLineString'].includes(f.geometry.type))
      .flatMap((f,i)=>{
       const lines=f.geometry.type==='LineString'?[f.geometry.coordinates]:f.geometry.coordinates;
       const highway=(f.properties&& (f.properties.highway||f.properties.fclass||f.properties.type))||'unclassified';
       return lines.filter(line=>Array.isArray(line)&&line.length>1).map((line,j)=>({
        id:(f.properties&&f.properties.osm_id)||('local-'+i+'-'+j),
        tags:{...(f.properties||{}),highway},
        geometry:line.map(p=>({lon:Number(p[0]),lat:Number(p[1])})).filter(p=>Number.isFinite(p.lon)&&Number.isFinite(p.lat))
       }));
      }).filter(w=>w.geometry.length>1);
     if(elements.length)data={elements,source:'local-geojson'};
    }
   }
  }catch(e){lastError='Локальный GeoJSON не прочитан: '+((e&&e.message)||String(e))}

  const direct=['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter','https://overpass.nchc.org.tw/api/interpreter'];
  const urls=[...direct.map(u=>u+'?data='+encodeURIComponent(q)),
   'https://corsproxy.io/?url='+encodeURIComponent(direct[0]+'?data='+encodeURIComponent(q)),
   'https://api.allorigins.win/raw?url='+encodeURIComponent(direct[0]+'?data='+encodeURIComponent(q))];
  if(!data)for(const url of urls){
   try{
    const res=await fetch(url);
    if(!res.ok){lastError='HTTP '+res.status+' при запросе дорожных данных';continue}
    const candidate=await res.json();
    if(!candidate.elements||!candidate.elements.length){lastError='Пустой ответ дорожного сервера';continue}
    data=candidate;break;
   }catch(e){lastError=(e&&e.message)||String(e)}
  }
  if(!data){window.__nakhodkaOsmRoads=null;throw Error('Не удалось загрузить локальную дорожную карту: '+lastError)}
  window.__nakhodkaOsmRoads=data;
  const lat0=(minLat+maxLat)/2,lon0=(minLon+maxLon)/2;
  const segments=[];
  const drivable=new Set(['motorway','trunk','primary','secondary','tertiary','unclassified','residential','living_street','service','road']);
  let wayIndex=0;
  for(const way of data.elements||[]){
   const wayId=way.id??('way-'+wayIndex);wayIndex++;
   if(!drivable.has(way.tags&&way.tags.highway))continue;
   const g=way.geometry;if(!g||g.length<2)continue;
   for(let i=1;i<g.length;i++){
    const a=project([g[i-1].lon,g[i-1].lat],lat0,lon0),b=project([g[i].lon,g[i].lat],lat0,lon0);
    if(dist(a,b)>0.25)segments.push({a,b,splits:[],wayId});
   }
  }
  if(!segments.length)throw Error('В OSM не найдены линии автомобильных дорог');
  const controls=points.map(p=>project(p,lat0,lon0));
  const snaps=controls.map((p,pointIndex)=>{
   let best=null;
   for(const s of segments){const hit=nearestOnSegment(p,s.a,s.b);if(!best||hit.d<best.d)best={...hit,segment:s}}
   const limit=65;
   const isFinish=pointIndex===points.length-1;
   const allowed=isFinish?180:limit;
   if(!best||best.d>allowed){
    const idx=pointIndex+1,src=points[pointIndex];
    throw Error('Контрольная точка №'+idx+' ('+src[1].toFixed(6)+', '+src[0].toFixed(6)+') в '+(best?best.d.toFixed(1):'∞')+' м от автомобильной дороги OSM; предел '+allowed+' м');
   }
   const node={xy:best.q,control:p,d:best.d,segment:best.segment};best.segment.splits.push({t:best.t,xy:best.q});return node;
  });
  const adj=new Map(),coords=new Map(),nodeWays=new Map();
  const ensure=(p,wayId)=>{const k=key(p);if(!adj.has(k)){adj.set(k,[]);coords.set(k,p);nodeWays.set(k,new Set())}if(wayId!==undefined)nodeWays.get(k).add(String(wayId));return k};
  const link=(a,b,wayId)=>{const ka=ensure(a,wayId),kb=ensure(b,wayId),w=dist(a,b);if(w<.001)return;adj.get(ka).push([kb,w]);adj.get(kb).push([ka,w])};
  for(const s of segments){
   const all=[{t:0,xy:s.a},...s.splits,{t:1,xy:s.b}].sort((a,b)=>a.t-b.t);
   const unique=[];for(const x of all)if(!unique.length||dist(unique[unique.length-1].xy,x.xy)>.02)unique.push(x);
   for(let i=1;i<unique.length;i++)link(unique[i-1].xy,unique[i].xy,s.wayId);
  }
  const controlKeys=snaps.map((s,i)=>{const exact=controls[i],k=ensure(exact,s.segment.wayId);link(exact,s.xy,s.segment.wayId);return k});
  // Join near-coincident OSM junction vertices (different ways only).
  const joinTolerance=1.0,buckets=new Map();
  for(const [k,p] of coords){const cell=Math.floor(p[0]/joinTolerance)+','+Math.floor(p[1]/joinTolerance);if(!buckets.has(cell))buckets.set(cell,[]);buckets.get(cell).push(k)}
  for(const [k,p] of coords){
   const ax=Math.floor(p[0]/joinTolerance),ay=Math.floor(p[1]/joinTolerance),wa=nodeWays.get(k);if(!wa||!wa.size)continue;
   for(let dx=-1;dx<=1;dx++)for(let dy=-1;dy<=1;dy++)for(const otherKey of buckets.get((ax+dx)+','+(ay+dy))||[]){
    if(otherKey<=k)continue;const wb=nodeWays.get(otherKey);if(!wb||!wb.size)continue;
    let sharedWay=false;for(const id of wa)if(wb.has(id)){sharedWay=true;break}if(sharedWay)continue;
    const q=coords.get(otherKey);if(dist(p,q)<=joinTolerance)link(p,q);
   }
  }
  const route=[];
  for(let i=0;i<controlKeys.length-1;i++){
   const start=controlKeys[i],goal=controlKeys[i+1],heap=new Heap(),d=new Map([[start,0]]),prev=new Map();heap.push([0,start]);
   while(true){const cur=heap.pop();if(!cur)break;const [cost,k]=cur;if(cost!==d.get(k))continue;if(k===goal)break;
    for(const [nk,w] of adj.get(k)||[]){const nd=cost+w;if(nd<(d.get(nk)??Infinity)){d.set(nk,nd);prev.set(nk,k);heap.push([nd,nk])}}
   }
   if(!d.has(goal))throw Error('Не удалось соединить дорожным графом контрольные точки '+(i+1)+' и '+(i+2));
   const part=[];let k=goal;while(k!==start){part.push(coords.get(k));k=prev.get(k);if(!k)throw Error('Ошибка восстановления дорожного пути')}part.push(coords.get(start));part.reverse();
   if(i)part.shift();route.push(...part);
  }
  const unproject=p=>[lon0+p[0]/(R*Math.cos(lat0*rad))*180/Math.PI,lat0+p[1]/R*180/Math.PI];
  const coordinates=route.map(unproject);
  // Replace each virtual graph endpoint with the exact source coordinate, without dropping any intermediate road vertices.
  points.forEach((p,i)=>{const target=controls[i];let best=0,bd=Infinity;for(let j=0;j<route.length;j++){const d=dist(route[j],target);if(d<bd){bd=d;best=j}}coordinates[best]=p.slice()});
  return {coordinates,snapped:snaps.length,maxSnap:Math.max(...snaps.map(s=>s.d||0)),roadWays:(data.elements||[]).length,source:data.source||'overpass'};
 }
 window.buildRoadRouteFromOSM=build;
})();