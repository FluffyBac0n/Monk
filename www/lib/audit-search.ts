import {normaliseSearch} from './fuzzy-search';
export {matchesFuzzySearch as matchesAuditSearch} from './fuzzy-search';
import type {EraEvent} from './era';

export const auditGroups = {incidents: 'Incidents', uploads: 'Trail uploads', trails: 'Trail changes', verification: 'Verification', access: 'Access', other: 'Other activity'};
type Group = keyof typeof auditGroups;
const actions: Record<string, {label: string; group: Group}> = {
  incident_received: {label: 'Incident received', group: 'incidents'},
  incident_created: {label: 'Incident created', group: 'incidents'},
  incident_reviewed: {label: 'Incident updated', group: 'incidents'},
  incident_photo_accessed: {label: 'Incident photo viewed', group: 'incidents'},
  geojson_uploaded: {label: 'Trail data uploaded', group: 'uploads'},
  revision_deleted: {label: 'Trail draft deleted', group: 'trails'},
  revision_saved: {label: 'Trail draft saved', group: 'trails'},
  revision_submitted: {label: 'Trail submitted for verification', group: 'verification'},
  route_submit: {label: 'Trail submitted for verification', group: 'verification'},
  revision_changes_requested: {label: 'Trail changes requested', group: 'verification'},
  route_request_changes: {label: 'Trail changes requested', group: 'verification'},
  revision_verified: {label: 'Trail verified', group: 'verification'},
  revision_approved: {label: 'Trail approved', group: 'verification'},
  country_route_verified: {label: 'Country route verified', group: 'verification'},
  section_verified: {label: 'Trail section verified', group: 'verification'},
  revision_published: {label: 'Trail published', group: 'trails'},
  release_restored: {label: 'Published trail restored', group: 'trails'},
  osm_export_prepared: {label: 'Trail export prepared', group: 'trails'},
  organisation_configured: {label: 'Organisation updated', group: 'access'},
  verification_authority_assigned: {label: 'Verification authority assigned', group: 'access'},
  member_roles_changed: {label: 'Member permissions changed', group: 'access'},
  incident_access_granted: {label: 'Incident access granted', group: 'access'},
  incident_access_revoked: {label: 'Incident access removed', group: 'access'},
};
export function auditGroup(event: EraEvent): Group {
  return actions[event.action]?.group || (event.action.startsWith('incident_') ? 'incidents' : /^(route_|revision_|release_|stage_)/.test(event.action) ? 'trails' : 'other');
}
export function auditActionLabel(event: EraEvent) {
  const statusLabels: Record<string, string> = {new: 'received', reviewed: 'reviewed', forwarded: 'sent', resolved: 'resolved', duplicate: 'marked duplicate', dismissed: 'dismissed'};
  if (event.action === 'incident_reviewed' && event.status && event.previousStatus !== event.status && statusLabels[event.status]) return `Incident ${statusLabels[event.status]}`;
  return actions[event.action]?.label || event.action.replaceAll('_', ' ');
}

/** Search the stored event fields plus readable local and ISO timestamp variants. */
export function auditSearchText(event:EraEvent) {
  const values:string[]=[];
  function collect(value:unknown) {
    if(typeof value==='string' || typeof value==='number')values.push(String(value));
    else if(Array.isArray(value))value.forEach(collect);
    else if(value && typeof value==='object' && !('toDate' in value))Object.values(value).forEach(collect);
  }
  collect(event);
  const group = auditGroup(event);
  values.push(auditActionLabel(event), auditGroups[group]);
  if (group === 'uploads') values.push('trail route map upload uploaded import imported GPX GeoJSON');
  if (group === 'trails' || group === 'verification') values.push('trail route data');
  if (group === 'verification') values.push('approval verification');
  const date=event.createdAt?.toDate();
  if(date && Number.isFinite(date.getTime())) {
    const y=date.getFullYear(),m=date.getMonth()+1,d=date.getDate();
    const pad=(n:number)=>String(n).padStart(2,'0');
    values.push(date.toLocaleString(),date.toISOString(),String(date.getTime()),String(Math.floor(date.getTime()/1000)),
      `${y}-${pad(m)}-${pad(d)}`,`${d}/${m}/${y}`,`${pad(d)}/${pad(m)}/${y}`,`${m}/${d}/${y}`,
      date.toLocaleDateString('en-GB',{day:'numeric',month:'long',year:'numeric'}),date.toLocaleDateString('en-GB',{month:'short'}),
      `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`);
  }
  return normaliseSearch(values.join(' '));
}
