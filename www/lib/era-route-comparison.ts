import type {Segment} from './era';
import {routeSummary} from './era-route-file';
const pointKey=(p:number[])=>p.slice(0,2).map(v=>v.toFixed(6)).join(',');
const edgeKey=(a:number[],b:number[])=>[pointKey(a),pointKey(b)].sort().join('|');
function edges(segments:Segment[]) {const result=new Set<string>();for(const s of segments)for(let i=1;i<s.coordinates.length;i++)result.add(edgeKey(s.coordinates[i-1],s.coordinates[i]));return result;}
function changedLines(segments:Segment[],other:Set<string>) {
  const result:number[][][]=[];
  for(const s of segments){let line:number[][]=[];for(let i=1;i<s.coordinates.length;i++){
    if(!other.has(edgeKey(s.coordinates[i-1],s.coordinates[i]))){if(!line.length)line.push(s.coordinates[i-1]);line.push(s.coordinates[i]);}
    else if(line.length){result.push(line);line=[];}
  }if(line.length)result.push(line);}
  return result;
}
/** Compare GPX geometry without joining disconnected lines or comparing elevation. */
export function compareRoutes(current:Segment[],approved:Segment[]) {
  return {added:changedLines(current,edges(approved)),removed:changedLines(approved,edges(current)),distanceDeltaKm:routeSummary(current).distanceKm-routeSummary(approved).distanceKm};
}
