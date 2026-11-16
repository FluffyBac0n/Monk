import {sourceLabels,type Revision,type VerificationAuthority} from './era';
import {approvedRevision} from './era-points';
import {normaliseSearch,matchesFuzzySearch} from './fuzzy-search';
export function trailVersionStatus(row:Revision,authority:VerificationAuthority|null) {
  if(row.id==='current' && row.state==='published')return 'published';
  if(['approved','published'].includes(row.state))return approvedRevision([row],authority)?'approved':'unverified';
  return row.state;
}
export const trailVersionLabels:Record<string,string>={published:'Published',approved:'Approved',draft:'Draft',submitted:'Awaiting approval',changes_requested:'Changes requested',unverified:'Not approved'};
export function matchesTrailVersion(row:Revision,trailName:string,authority:VerificationAuthority|null,search:string,status:string,since:string) {
  const state=trailVersionStatus(row,authority),date=row.updatedAt?.toDate() || row.createdAt?.toDate();
  if(status && state!==status)return false;
  if(since && (!date || date.getTime()<new Date(`${since}T00:00:00`).getTime()))return false;
  const dates=[row.createdAt?.toDate(),row.updatedAt?.toDate(),row.verification?.verifiedAt?.toDate()].filter((d):d is Date=>!!d);
  const dateText=dates.flatMap(d=>[d.toISOString(),d.toLocaleString(),d.toLocaleDateString('en-GB'),d.toLocaleDateString('en-US',{month:'long',day:'numeric',year:'numeric'}),String(d.getTime())]);
  return matchesFuzzySearch(normaliseSearch([trailName,row.id,row.id==='current'?'Current Published Trail':'',row.versionName,row.createdByName,sourceLabels[row.sourceType || 'unknown'],row.source,row.attribution,row.note,trailVersionLabels[state],state,row.verification?.organisationName,row.verification?.verifierName,...row.contributors || [],...dateText].join(' ')),search);
}
