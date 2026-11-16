import type {Segment} from './era';
import {validateRouteSegments} from './era-route-file';
export function routeSourceLink(value:string) {
  let url:URL;try {url=new URL(value.trim());}catch{throw new Error('Paste an OpenStreetMap or Waymarked Trails route link.');}
  if(url.protocol!=='https:' || url.username || url.password || url.port)throw new Error('Use a public HTTPS route link.');
  if(['openstreetmap.org','www.openstreetmap.org'].includes(url.hostname)) {
    const match=url.pathname.match(/^\/(relation|way)\/([1-9]\d{0,14})\/?$/);
    if(match)return {provider:'osm' as const,type:match[1] as 'relation'|'way',id:match[2],url:`https://www.openstreetmap.org/${match[1]}/${match[2]}`};
  }
  if(url.hostname==='hiking.waymarkedtrails.org') {
    const params=new URLSearchParams(url.hash.split('?')[1] || url.search),id=params.get('id');
    if(id && /^[1-9]\d{0,14}$/.test(id) && (!params.get('type') || params.get('type')==='relation'))return {provider:'waymarked' as const,type:'relation' as const,id,url:`https://hiking.waymarkedtrails.org/#route?id=${id}&type=relation`};
  }
  throw new Error('Use an OSM way/relation link or a Waymarked Trails hiking route link.');
}
export function joinRouteLines(lines:number[][][]):Segment[] {
  const same=(a:number[],b:number[])=>Math.abs(a[0]-b[0])<1e-7 && Math.abs(a[1]-b[1])<1e-7;
  const segments:Segment[]=[];
  for(const raw of lines) {
    const line=raw.filter((point,i)=>!i || !same(point,raw[i-1]));
    if(line.length<2)continue;
    const last=segments.at(-1)?.coordinates;
    if(last && same(last.at(-1)!,line[0]))line.slice(1).forEach(point=>last.push(point));
    else if(last && same(last.at(-1)!,line.at(-1)!))line.slice().reverse().slice(1).forEach(point=>last.push(point));
    else segments.push({kind:'main',coordinates:line});
  }
  return validateRouteSegments(segments);
}
type WmtNode={geometry?:{type:string;coordinates:number[][]};ways?:WmtNode[];main?:WmtNode[]};
export function waymarkedSegments(route:unknown) {
  const lines:number[][][]=[];let visited=0,points=0;
  function visit(node:WmtNode,depth:number) {
    if(!node || typeof node!=='object' || depth>30 || ++visited>20000)throw new Error('The route structure is too large or invalid.');
    if(node.geometry) {
      if(node.geometry.type!=='LineString' || !Array.isArray(node.geometry.coordinates))throw new Error('Unsupported route geometry.');
      points+=node.geometry.coordinates.length;if(points>100000)throw new Error('Use a route with no more than 100,000 points.');
      // Waymarked Trails' route tree uses Web Mercator metres.
      lines.push(node.geometry.coordinates.map(([x,y])=>[x/6378137*180/Math.PI,(2*Math.atan(Math.exp(y/6378137))-Math.PI/2)*180/Math.PI]));
    } else for(const part of node.ways || node.main || [])visit(part,depth+1);
  }
  visit(route as WmtNode,0);
  return joinRouteLines(lines);
}
export type OsmElement={type:string;id:number;lat?:number;lon?:number;nodes?:number[];members?:{type:string;ref:number;role?:string}[];tags?:Record<string,string>};
export function osmSegments(elements:OsmElement[],type:string,id:string) {
  const records=new Map(elements.map(row=>[`${row.type}/${row.id}`,row])),lines:number[][][]=[],visiting=new Set<string>();let count=0;
  function visit(kind:string,ref:number,depth:number,backward=false) {
    const key=`${kind}/${ref}`,row=records.get(key);
    if(depth>20 || visiting.has(key))throw new Error('The OSM route contains circular or deeply nested relations.');
    if(!row)throw new Error('The OSM route is incomplete. Try its Waymarked Trails link.');
    if(kind==='way') {
      count+=(row.nodes || []).length;if(count>100000)throw new Error('Use a route with no more than 100,000 points.');
      const points=(row.nodes || []).map(node=>{const point=records.get(`node/${node}`);if(point?.lon==null || point.lat==null)throw new Error('The OSM route has missing points.');return [point.lon,point.lat];});
      lines.push(backward?points.reverse():points);return;
    }
    if(kind==='relation') {
      visiting.add(key);
      const members=backward?[...(row.members || [])].reverse():row.members || [];
      for(const member of members)if(['way','relation'].includes(member.type))visit(member.type,member.ref,depth+1,backward!==(member.role==='backward'));
      visiting.delete(key);
    }
  }
  visit(type,Number(id),0);return joinRouteLines(lines);
}
