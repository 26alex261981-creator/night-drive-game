/* Единственный источник геометрии трассы для карты, проекта домов и 3D-игры. */
(()=> {
 async function build(points){
  const res=await fetch('./data/route-centerline.geojson',{cache:'no-store'});
  if(!res.ok)throw Error('Не удалось загрузить единую геометрию трассы: HTTP '+res.status);
  const fc=await res.json();
  if(!fc||fc.type!=='FeatureCollection'||!Array.isArray(fc.features))throw Error('Файл геометрии трассы повреждён');
  const line=fc.features.find(f=>f&&f.properties&&f.properties.kind==='route_centerline'&&f.geometry&&f.geometry.type==='LineString');
  const controls=fc.features.filter(f=>f&&f.properties&&f.properties.kind==='yandex_control_point').sort((a,b)=>a.properties.order-b.properties.order);
  if(!line||!Array.isArray(line.geometry.coordinates)||line.geometry.coordinates.length<2)throw Error('В файле нет линии трассы');
  if(controls.length!==points.length)throw Error('Число контрольных точек не совпадает с проектом карты');
  const same=(a,b)=>Math.abs(a[0]-b[0])<1e-8&&Math.abs(a[1]-b[1])<1e-8;
  for(let i=0;i<points.length;i++)if(!same(points[i],controls[i].geometry.coordinates))throw Error('Контрольная точка №'+(i+1)+' отличается от утверждённой карты');
  const coordinates=line.geometry.coordinates.map(p=>[Number(p[0]),Number(p[1])]);
  if(coordinates.some(p=>!Number.isFinite(p[0])||!Number.isFinite(p[1])))throw Error('В геометрии трассы есть некорректные координаты');
  const meta=line.properties||{};
  return {coordinates,snapped:controls.length,maxSnap:Number(meta.max_snap_m)||0,roadWays:0,source:'canonical-route'};
 }
 window.buildRoadRouteFromOSM=build;
})();