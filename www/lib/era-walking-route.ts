import type {Segment} from './era';
import {validateRouteSegments} from './era-route-file';
export type WalkingSection={start:number;end:number;coordinates:number[][];via:number[];distance:number};
const valid=(p:number[])=>Array.isArray(p) && p.length>=2 && p.slice(0,2).every(Number.isFinite) && Math.abs(p[0])<=180 && Math.abs(p[1])<=85;
export function metres(a:number[],b:number[]) {
  const rad=Math.PI/180,h=Math.sin((b[1]-a[1])*rad/2)**2+Math.cos(a[1]*rad)*Math.cos(b[1]*rad)*Math.sin((b[0]-a[0])*rad/2)**2;
  return 6371000*2*Math.atan2(Math.sqrt(h),Math.sqrt(Math.max(0,1-h)));
}
/** Rejoin on either side of the selected point, within the same GPX line. */
export function walkingAnchors(coordinates:number[][],point:number,via:number[],expansion=1) {
  if(!valid(via) || !Number.isInteger(point) || !coordinates[point])throw new Error('Select a trail point first.');
  if(point===0 || point===coordinates.length-1)throw new Error('Select a point inside the trail so the new section can reconnect on both sides.');
  const displacement=metres(coordinates[point],via);
  if(displacement>5000)throw new Error('Move the pin within 5 km of the selected point.');
  const reach=Math.min(5000,Math.min(2500,Math.max(200,displacement*2))*expansion);
  let start=point,end=point,distance=0;
  while(start>0 && distance<reach){distance+=metres(coordinates[start],coordinates[start-1]);start--;}
  distance=0;while(end<coordinates.length-1 && distance<reach){distance+=metres(coordinates[end],coordinates[end+1]);end++;}
  return {start,end,waypoints:[coordinates[start].slice(0,2),via.slice(0,2),coordinates[end].slice(0,2)]};
}
class WalkingConnectionError extends Error {}
/** Reject a spur that walks back over the same path instead of making a through connection. */
function retracesPath(coordinates:number[][],via:number[]) {
  const edges=new Set<string>();let repeated=0;
  const key=(p:number[])=>p.map(v=>v.toFixed(5)).join(',');
  for(let i=1;i<coordinates.length;i++) {
    const a=key(coordinates[i-1]),b=key(coordinates[i]);
    if(a===b)continue;
    if(edges.has(`${b}:${a}`))repeated+=metres(coordinates[i-1],coordinates[i]);
    if(repeated>15)return true;
    edges.add(`${a}:${b}`);
  }
  // The same path can have different vertex spacing in the two legs.
  const split=coordinates.findIndex(p=>metres(p,via)<5);
  const atDistance=(line:number[][],distance:number)=>{
    for(let i=1;i<line.length;i++) {const length=metres(line[i-1],line[i]);if(length>=distance)return line[i-1].map((v,j)=>v+(line[i][j]-v)*distance/length);distance-=length;}
    return null;
  };
  if(split>0 && split<coordinates.length-1) {
    const inbound=coordinates.slice(0,split+1).reverse(),outbound=coordinates.slice(split);
    const a=atDistance(inbound,20),b=atDistance(outbound,20);
    if(a && b && metres(a,b)<5)return true;
  }
  return false;
}
export async function requestWalkingSection(waypoints:number[][],accessToken:string,signal:AbortSignal,fetcher:typeof fetch=fetch) {
  if(waypoints.length!==3 || !waypoints.every(valid))throw new Error('Choose valid start, via and rejoin points.');
  const url=new URL(`https://api.mapbox.com/directions/v5/mapbox/walking/${waypoints.map(p=>p.slice(0,2).join(',')).join(';')}`);
  url.search=new URLSearchParams({access_token:accessToken,geometries:'geojson',overview:'full',steps:'true',alternatives:'true',continue_straight:'true',radiuses:'25;50;25',walkway_bias:'1',exclude:'ferry'}).toString();
  const response=await fetcher(url,{signal});
  if(!response.ok)throw new Error(response.status===429?'Routing is busy. Try again shortly.':'Mapbox walking routing is unavailable. Your trail has not changed.');
  const data=await response.json() as {code?:string;routes?:{distance:number;geometry:{type:string;coordinates:number[][]};legs?:{steps?:{mode:string}[]}[]}[];waypoints?:{location:number[]}[]};
  if(data.code==='NoRoute' || data.code==='NoSegment')throw new WalkingConnectionError('No walkable connection was found through that point.');
  if(data.code!=='Ok' || !data.routes?.length)throw new Error('Mapbox could not calculate this walking route.');
  const locations=data.waypoints?.map(w=>w.location);
  if(!locations || locations.length!==3 || !locations.every(valid))throw new Error('Mapbox returned incomplete connection points.');
  if(locations.some((p,index)=>metres(p,waypoints[index])>(index===1?51:26)) || metres(locations[0],locations[2])<10)throw new WalkingConnectionError('The walking route needs two distinct connections to the trail.');
  for(const route of [...data.routes].sort((a,b)=>a.distance-b.distance)) {
    if(route.geometry?.type!=='LineString' || !Array.isArray(route.geometry.coordinates) || !route.geometry.coordinates.every(valid) || !Number.isFinite(route.distance))continue;
    if(route.legs?.length!==2 || route.legs.some(leg=>!leg.steps?.length || leg.steps.some(step=>step.mode!=='walking')))continue;
    const coordinates=route.geometry.coordinates.filter((p,i,list)=>!i || metres(list[i-1],p)>0.01).map(p=>p.slice(0,2));
    if(coordinates.length<3 || metres(coordinates[0],locations[0])>2 || metres(coordinates.at(-1)!,locations[2])>2 || !coordinates.some(p=>metres(p,locations[1])<5) || retracesPath(coordinates,locations[1]))continue;
    validateRouteSegments([{kind:'main',coordinates}]);
    return {coordinates,via:locations[1],distance:route.distance};
  }
  throw new WalkingConnectionError('No through-route was found that leaves and rejoins the trail without doubling back.');
}
/** Try a local detour first, then widen both anchors to find a different return path. */
export async function routeWalkingDetour(coordinates:number[][],point:number,via:number[],accessToken:string,signal:AbortSignal,fetcher:typeof fetch=fetch):Promise<WalkingSection> {
  const tried=new Set<string>();
  for(const expansion of [1,2,4]) {
    signal.throwIfAborted();
    const anchors=walkingAnchors(coordinates,point,via,expansion),key=`${anchors.start}:${anchors.end}`;
    if(tried.has(key))continue;tried.add(key);
    try {const route=await requestWalkingSection(anchors.waypoints,accessToken,signal,fetcher);signal.throwIfAborted();return {...route,start:anchors.start,end:anchors.end};}
    catch(error) {signal.throwIfAborted();if(!(error instanceof WalkingConnectionError))throw error;}
  }
  throw new Error('No walkable through-route was found that leaves and rejoins the trail. Try another location. The trail has not changed.');
}

/** Replace only the proposed span; preserve surrounding lines and undo history. */
export function applyWalkingSection(segments:Segment[],index:number,section:WalkingSection) {
  const original=segments[index];
  if(!original || section.start<0 || section.end>=original.coordinates.length || section.start>=section.end)throw new Error('The selected section changed. Preview it again.');
  if(metres(original.coordinates[section.start],section.coordinates[0])>26 || metres(original.coordinates[section.end],section.coordinates.at(-1)!)>26)throw new Error('The walking section does not reconnect to this trail.');
  const coordinates=[...original.coordinates.slice(0,section.start),...section.coordinates,...original.coordinates.slice(section.end+1)].filter((p,i,list)=>!i || metres(p,list[i-1])>0.01);
  const result=segments.map((segment,i)=>i===index?{...segment,coordinates}:segment);
  validateRouteSegments(result);return result;
}
