'use client';
import {useCallback,useEffect,useMemo,useRef,useState} from 'react';
import type {User} from 'firebase/auth';
import {doc,onSnapshot} from 'firebase/firestore';
import {db} from '@/lib/firebase';
import {useAuthState} from '@/lib/use-auth';
import {AuthPanel} from '@/components/AuthPanel';
import {AccountVerificationGate} from '@/components/AccountVerificationGate';
import {PortalHeader} from '@/components/PortalHeader';
import {ReportSelect} from '@/components/ReportSelect';
import {IncidentDrafts} from '@/components/IncidentDrafts';
import {ReportWorkspace} from '@/components/IncidentWorkspace';
import {EraRouteEditor} from '@/components/EraRouteEditor';
import {EraAccessManager} from '@/components/EraAccessManager';
import {EraAuditLog} from '@/components/EraAuditLog';
import {loadCurrentEraRoute} from '@/lib/era-current-route';
import {watchEraAccess} from '@/lib/era-access-watch';
import {loadEraRevisionPayload} from '@/lib/era-revision-cache';
import {approvedRevision} from '@/lib/era-points';
import {eraCall,watchRevisions,type EraAccess} from '@/lib/era';
import {preloadReportMap} from '@/lib/report-map-runtime';
import {loadTrailRoute} from '@/lib/trail-route';
import {OpeningTrailManagement} from '@/components/OpeningTrailManagement';

function preloadIncidentTrail(access:EraAccess,preferredId:string) {
  const trail=access.trails.find(t=>t.id===preferredId) || access.trails[0];
  if(trail)void loadTrailRoute(trail.id).catch(()=>{});
}

export default function EraPage() {
  const {user,loading}=useAuthState();
  useEffect(()=>{void preloadReportMap().catch(()=>{});},[]);
  if(loading) return <OpeningTrailManagement fullScreen/>;
  if(!user) return <main className="portal-page"><PortalHeader/><AuthPanel trailReports/></main>;
  if(!user.emailVerified) return <AccountVerificationGate user={user}/>;
  return <IncidentDrafts key={user.uid}><EraWorkspace user={user}/></IncidentDrafts>;
}
function EraWorkspace({user}:{user:User}) {
  const [access,setAccess]=useState<EraAccess|null>(null),[error,setError]=useState(''),[trailId,setTrailId]=useState(''),[tab,setTab]=useState('Incidents');
  const [accessAttempt,setAccessAttempt]=useState(0);
  const preferredTrail=useRef(trailId);preferredTrail.current=trailId;
  useEffect(()=>{const requested=new URLSearchParams(window.location.search).get('trail');if(requested)setTrailId(requested);},[]);
  const refresh=useCallback(async()=>{try {const next=await eraCall<EraAccess>('getEraAccess');preloadIncidentTrail(next,preferredTrail.current);setAccess(next);setTrailId(id=>next.trails.some(t=>t.id===id)?id:next.trails[0]?.id || '');setError('');}catch(e){setAccess(null);setError(e instanceof Error?e.message:'Could not load trail access.');}},[]);
  useEffect(()=>watchEraAccess(user.uid,{
    pending:()=>{setAccess(null);setError('');},
    receive:next=>{preloadIncidentTrail(next,preferredTrail.current);setAccess(next);setTrailId(id=>next.trails.some(t=>t.id===id)?id:next.trails[0]?.id || '');setError('');},
    fail:e=>{setAccess(null);setError(e.message || 'Could not verify trail access.');},
  }),[user.uid,accessAttempt]);
  useEffect(()=>{
    if(!access?.organisation?.id)return;
    return onSnapshot(doc(db,'eraOrganisations',access.organisation.id),s=>{if(s.exists() && (s.data().active!==access.organisation?.active || JSON.stringify(s.data().trailIds)!==JSON.stringify(access.organisation?.trailIds)))void refresh();},()=>{setAccess(null);setError('Organisation access is unavailable.');});
  },[access?.organisation?.id,access?.organisation?.active,access?.organisation?.trailIds,refresh]);
  const trail=access?.trails.find(t=>t.id===trailId);
  useEffect(()=>{if(trail && trail.roles.some(role=>['editor','verifier','viewer'].includes(role)))void loadCurrentEraRoute(trail.id).catch(()=>{});},[trail?.id,trail?.publishedReleaseId]);
  useEffect(()=>{if(!trail)return;void loadTrailRoute(trail.id).catch(()=>{});return watchRevisions(trail.id,rows=>{const approved=approvedRevision(rows,trail.verificationAuthority);if(approved)void loadEraRevisionPayload(trail.id,approved.id).catch(()=>{});},()=>{});},[trail?.id,trail?.verificationAuthority]);
  const roles=trail?.roles || [];
  const incidentAccess=useMemo(()=>({admin:access?.admin || false,trails:trail?[{id:trail.id,name:trail.name}]:[]}),[access?.admin,trail]);
  const tabs=['Incidents','Trail Data',...((access?.admin || roles.includes('organisation_admin'))?['Access']:[]),'Audit Log'];
  return <main className="portal-page era-page"><PortalHeader user={user} canAccessAdmin={access?.admin}/><div className="dashboard-shell wide">
    <h1 className="sr-only">Trail Management</h1>
    {error && <div className="notice error" role="alert"><p>{error}</p><button className="button button-secondary" onClick={()=>setAccessAttempt(n=>n+1)}>Try again</button></div>}
    {!access && !error && <OpeningTrailManagement/>}
    {access && !access.trails.length && <section className="access-card"><h2>No trails assigned yet.</h2><p>Ask your administrator to assign trail access to {user.email}.</p></section>}
    {access && <><div className="era-navigation">{access.trails.length>0 && <div className="era-trail-choice"><ReportSelect appearance="tab" label="Trail" value={trailId} onChange={id=>{if(document.querySelector('[data-era-dirty=true]') && !window.confirm('Discard unsaved changes?'))return;setTrailId(id);setTab('Incidents');}} options={access.trails.map(t=>({value:t.id,label:t.name}))}/></div>}
      <nav className="trail-switcher era-tabs" aria-label="Trail management"><ul className="trail-switcher-list" role="list">{tabs.map(t=><li key={t}><button type="button" className={`trail-switcher-item${tab===t?' active':''}`} aria-current={tab===t?'true':undefined} onClick={event=>{if(t!==tab && document.querySelector('[data-era-dirty=true]') && !window.confirm('Discard unsaved changes?'))return;setTab(t);event.currentTarget.scrollIntoView({block:'nearest',inline:'nearest'});}}><strong>{t}</strong></button></li>)}</ul></nav></div>
      {trail && <div key={trail.id}>
        {tab==='Incidents' && (roles.includes('incident_manager')?<div className="era-incidents"><ReportWorkspace key={trail.id} user={user} embeddedAccess={incidentAccess} initialTrailId={trail.id}/></div>:<p className="notice">Incident manager access is required to open private incidents.</p>)}
        {tab==='Trail Data' && <EraRouteEditor key={trail.id} trail={trail} user={user} onPublished={refresh}/>}
        {tab==='Audit Log' && <EraAuditLog key={trail.id} trailId={trail.id}/>}
      </div>}
      {tab==='Access' && <EraAccessManager key={`access:${trailId}`} access={access} trailId={trailId} onChanged={refresh}/>}</>}
  </div></main>;
}
