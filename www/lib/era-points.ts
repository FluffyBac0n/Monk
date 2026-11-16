import type {Revision, RevisionPayload, Segment, VerificationAuthority} from './era';
import {validateRouteSegments} from './era-route-file';

export function approvedRevision(revisions: Revision[], authority?: VerificationAuthority|null) {
  return revisions.find(row => ['approved', 'published'].includes(row.state) && row.verification?.status === 'verified' && (authority===undefined || (!!authority && ['organisationId','organisationName','country','scope'].every(key=>row.verification?.[key as keyof VerificationAuthority]===authority[key as keyof VerificationAuthority]))));
}
export function pointsPayload(payload: RevisionPayload, name: string): RevisionPayload {
  if(payload.sectionSchema===1 && payload.sections?.length) return payload;
  return {...payload,sectionSchema:1,sections:[{id:'route',name,sourceType:payload.sourceType || 'unknown',sourceUrl:payload.sourceUrl || '',source:payload.source,attribution:payload.attribution}],segments:payload.segments.map(segment=>({...segment,sectionId:'route'}))};
}
export function setRouteSource(payload: RevisionPayload, change: Partial<Pick<RevisionPayload,'source'|'sourceType'|'sourceUrl'|'attribution'>>) {
  const next={...payload,...change};
  return {...next,sections:next.sections?.map(section=>({...section,...change}))};
}
const xml=(value:string)=>value.replace(/[&<>"']/g,char=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[char]!));
export function routeGpx(segments:Segment[],name:string,attribution:string,osm=false) {
  validateRouteSegments(segments);
  const description=`${attribution}${osm?' · Approved route geometry; timestamps are synthetic compatibility placeholders, not GPS observation times.':''}`;
  return `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="EuroTrex" xmlns="http://www.topografix.com/GPX/1/1"><metadata><name>${xml(name)}</name><desc>${xml(description)}</desc></metadata><trk><name>${xml(name)}</name>${segments.map(segment=>`<trkseg>${segment.coordinates.map(point=>`<trkpt lat="${point[1]}" lon="${point[0]}">${osm?'<time>1970-01-01T00:00:00Z</time>':''}</trkpt>`).join('')}</trkseg>`).join('')}</trk></gpx>`;
}
