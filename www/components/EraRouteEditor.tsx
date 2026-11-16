'use client';
import {useEffect,useMemo,useRef,useState} from 'react';
import type {User} from 'firebase/auth';
import {doc,onSnapshot} from 'firebase/firestore';
import {db} from '@/lib/firebase';
import {compareRoutes} from '@/lib/era-route-comparison';
import {EraPointSelect} from './EraPointSelect';
import {EraRouteMap} from './EraRouteMap';
import {ReportSelect} from './ReportSelect';
import {EraPointsApproval,EraPointsDialog} from './EraPointsDialog';
import {loadEraRevisionPayload} from '@/lib/era-revision-cache';
import {EraTrailVersions} from './EraTrailVersions';
import {loadCurrentEraRoute} from '@/lib/era-current-route';
import {parseRouteFile,routeSummary,validateRouteSegments} from '@/lib/era-route-file';
import {preloadReportMap} from '@/lib/report-map-runtime';
import {walkingAnchors,routeWalkingDetour,applyWalkingSection,type WalkingSection} from '@/lib/era-walking-route';
import {approvedRevision,pointsPayload,routeGpx,setRouteSource} from '@/lib/era-points';
import {eraCall,watchRevisions,type EraTrail,type Revision,type RevisionPayload,type RouteSection,type Segment,sourceLabels} from '@/lib/era';

function ToolIcon({name}:{name:'upload'|'edit'|'undo'|'redo'|'plus'|'check'|'download'|'import'|'external'|'save'|'review'|'delete'}){const paths={delete:'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7',save:'M5 3h12l4 4v14H3V3h2m2 0v6h10V3M7 21v-8h10v8',review:'M9 3h6l1 3h4v15H4V6h4l1-3m-1 10 3 3 5-6',import:'M12 3v12m-5-5 5 5 5-5M4 16v5h16v-5',external:'M14 3h7v7m0-7L10 14M10 3H4v18h17v-6',upload:'M12 16V3m-5 5 5-5 5 5M4 16v5h16v-5',edit:'m4 16-1 5 5-1L20 8l-4-4L4 16m10-10 4 4',undo:'M8 4 3 9l5 5M3 9h10a7 7 0 0 1 0 14',redo:'m16 4 5 5-5 5m5-5h-10a7 7 0 0 0 0 14',plus:'M12 5v14M5 12h14',check:'m5 12 4 4L19 6',download:'M12 3v13m-5-5 5 5 5-5M4 17v4h16v-4'};return <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={paths[name]}/></svg>;}
const empty:RevisionPayload={segments:[],sourceType:'unknown',sourceUrl:'',source:'',attribution:'',elevationSource:'',stageDecisions:{},relatedRoutesReviewed:false,changesReviewed:false};
const stateLabel=(state:string)=>({draft:'Draft',submitted:'Awaiting approval',changes_requested:'Changes requested',approved:'Approved',published:'Approved'}[state] || state);
type Snapshot={payload:RevisionPayload;raw:string|null;segment:number;point:number};
export function EraRouteEditor({trail,user}:{trail:EraTrail;user:User;onPublished:()=>Promise<void>}) {
  const [revisions,setRevisions]=useState<Revision[]>([]),[selected,setSelected]=useState('current'),[payload,setPayload]=useState<RevisionPayload>(empty);
  const [dirty,setDirty]=useState(false),[busy,setBusy]=useState(true),[loaded,setLoaded]=useState(false),[error,setError]=useState(''),[message,setMessage]=useState(''),[raw,setRaw]=useState<string|null>(null);
  const [editing,setEditing]=useState(false),[segment,setSegment]=useState(0),[point,setPoint]=useState(0),[fitVersion,setFitVersion]=useState(0);
  const [reference,setReference]=useState<Segment[]>([]),[undo,setUndo]=useState<Snapshot[]>([]),[redo,setRedo]=useState<Snapshot[]>([]);
  const [baseHead,setBaseHead]=useState<string|null>(null),[baseRelease,setBaseRelease]=useState<string|null>(null),[activeRelease,setActiveRelease]=useState<string|null>(trail.publishedReleaseId);
  const [panel,setPanel]=useState<'import'|'save'|'approval'|'osm'|'delete'|null>(null),[sourceUrl,setSourceUrl]=useState(''),[exportUrl,setExportUrl]=useState('');
  const [versionName,setVersionName]=useState('');
  const [deleteTarget,setDeleteTarget]=useState<string|null>(null);
  const [importType,setImportType]=useState('unknown'),[importAttribution,setImportAttribution]=useState(''),[pendingImport,setPendingImport]=useState<{payload:RevisionPayload;raw:string;name:string}|null>(null);
  const fileInput=useRef<HTMLInputElement>(null),request=useRef(0),revisionRows=useRef<Revision[]>([]),release=useRef<string|null>(trail.publishedReleaseId);
  const [proposal,setProposal]=useState<(WalkingSection & {segmentIndex:number})|null>(null),[routing,setRouting]=useState(false),[routePin,setRoutePin]=useState<number[]|undefined>(undefined);
  const routingRequest=useRef<{id:number;controller:AbortController|null}>({id:0,controller:null});
  const [comparisonTarget,setComparisonTarget]=useState(''),[comparisonData,setComparisonData]=useState<{id:string;segments:Segment[]}|null>(null),[comparisonBusy,setComparisonBusy]=useState(false),[comparisonError,setComparisonError]=useState(''),[authors,setAuthors]=useState<Record<string,string>>({});
  const comparisonRequest=useRef(0);
  const [currentInfo,setCurrentInfo]=useState<Revision|null>(null);
  const canEdit=trail.roles.includes('editor'),canVerify=trail.roles.includes('verifier'),revision=revisions.find(row=>row.id===selected),latest=revisions[0]?.id || null;
  const approved=approvedRevision(revisions,trail.verificationAuthority),isApproved=!dirty && approved?.id===selected;
  const stale=loaded && (baseHead!==latest || baseRelease!==activeRelease);
  const coordinates=payload.segments[segment]?.coordinates || [],selectedPoint=coordinates[point];
  const pointOffsets=useMemo(()=>{let offset=0;return payload.segments.map(section=>{const start=offset;offset+=section.coordinates.length;return start;});},[payload.segments]);
  const globalPoint=selectedPoint?(pointOffsets[segment] || 0)+point:-1;
  function selectGlobalPoint(index:number){const section=pointOffsets.findLastIndex(offset=>offset<=index);if(section<0)return;cancelRoute();setSegment(section);setPoint(index-pointOffsets[section]);}
  const stats=useMemo(()=>routeSummary(payload.segments),[payload.segments]);
  const reviewComparison=useMemo(()=>compareRoutes(payload.segments,reference),[payload.segments,reference]);
  const comparison=useMemo(()=>comparisonData && comparisonData.id===comparisonTarget?compareRoutes(payload.segments,comparisonData.segments):undefined,[comparisonTarget,comparisonData,payload.segments]);
  const needsDraft=dirty || (selected!=='current' && (payload.sectionSchema!==1 || revision?.state==='changes_requested'));
  const canReview=!proposal && !routing && !needsDraft && !stale && selected===latest && !!revision && (canVerify?['draft','submitted'].includes(revision.state):canEdit && revision.state==='draft');
  const deletable=(row:Revision|undefined)=>canEdit && !!row && ['draft','changes_requested'].includes(row.state) && !row.verification && row.id!=='working' && row.id!==currentInfo?.publishedRevisionId;
  const canDelete=deletable(revisions.find(row=>row.id===deleteTarget)) && !dirty && !stale && !proposal && !routing;
  const canExport=canVerify && !proposal && !routing && isApproved && selected===latest && payload.sectionSchema===1;
  const revisionLabel=(row:Revision)=>['approved','published'].includes(row.state)?approvedRevision([row],trail.verificationAuthority)?'Earlier approval':'Verification required':stateLabel(row.state);

  function getPayload(id:string){return loadEraRevisionPayload(trail.id,id);}
  async function load(selection:string) {
    const version=++request.current,head=revisionRows.current[0]?.id || null;
    cancelRoute();setBusy(true);setError('');setMessage('');
    try {
      const current=await loadCurrentEraRoute(trail.id);
      const next=selection==='current'?current.payload:await getPayload(selection);
      const baseline=current.payload;
      if(version!==request.current)return;
      const summary=routeSummary(current.payload.segments);setCurrentInfo({id:'current',state:'published',publishedRevisionId:current.revisionId,updatedAt:current.updatedAt,verification:current.verification,contributors:[],pointCount:summary.pointCount,totalDistanceKm:summary.distanceKm,sourceType:current.payload.sourceType || 'other',source:current.payload.source,attribution:current.payload.attribution,baseReleaseId:current.releaseId,errors:[],warnings:[]});
      setPayload(next);setReference(baseline.segments);setSelected(selection);setBaseHead(head);setBaseRelease(release.current);
      setDirty(false);setRaw(null);setUndo([]);setRedo([]);setSegment(0);setPoint(0);setEditing(false);setLoaded(true);setFitVersion(value=>value+1);
    } catch(e) {if(version===request.current)setError(e instanceof Error?e.message:'Could not load this trail.');}
    finally {if(version===request.current)setBusy(false);}
  }
  useEffect(()=>{
    let initialised=false,rowsReady=false,rootReady=false;
    clearComparison();setAuthors({});setCurrentInfo(null);setLoaded(false);setDirty(false);setPayload(empty);setReference([]);setPanel(null);setRevisions([]);revisionRows.current=[];
    const start=()=>{if(!initialised && rowsReady && rootReady){initialised=true;void load('current');}};
    const stop=watchRevisions(trail.id,rows=>{revisionRows.current=rows;setRevisions(rows);rowsReady=true;start();},e=>{setError(e.message);setBusy(false);});
    const current=onSnapshot(doc(db,'trails',trail.id),snapshot=>{release.current=snapshot.data()?.publishedReleaseId || null;setActiveRelease(release.current);rootReady=true;start();},e=>{setError(e.message);setBusy(false);});
    return()=>{comparisonRequest.current++;request.current++;routingRequest.current.id++;routingRequest.current.controller?.abort();stop();current();};
  },[trail.id,user.uid]);
  useEffect(()=>{let active=true;void eraCall<{authors:Record<string,string>}>('getEraRevisionAuthors',{trailId:trail.id}).then(result=>{if(active)setAuthors(result.authors || {});},()=>{});return()=>{active=false;};},[trail.id,user.uid]);
  useEffect(()=>{if(comparisonTarget && comparisonTarget!=='current' && !revisions.some(row=>row.id===comparisonTarget))clearComparison();},[revisions,comparisonTarget]);
  useEffect(()=>{const warn=(event:BeforeUnloadEvent)=>{if(dirty || proposal || routing){event.preventDefault();event.returnValue='';}};window.addEventListener('beforeunload',warn);return()=>window.removeEventListener('beforeunload',warn);},[dirty,proposal,routing]);
  useEffect(()=>()=>{if(exportUrl)URL.revokeObjectURL(exportUrl);},[exportUrl]);
  function clearComparison(){comparisonRequest.current++;setComparisonTarget('');setComparisonData(null);setComparisonBusy(false);setComparisonError('');}
  async function chooseComparison(id:string) {
    if(!id){clearComparison();return;}
    const pending=++comparisonRequest.current;
    setComparisonTarget(id);setComparisonData(null);setComparisonError('');setComparisonBusy(true);
    try {const next=id==='current'?(await loadCurrentEraRoute(trail.id)).payload:await getPayload(id);if(pending===comparisonRequest.current)setComparisonData({id,segments:next.segments});}
    catch(e){if(pending===comparisonRequest.current)setComparisonError(e instanceof Error?e.message:'Could not load the comparison version.');}
    finally{if(pending===comparisonRequest.current)setComparisonBusy(false);}
  }
  function choose(selection:string){if((dirty || proposal || routing) && !window.confirm('Discard unsaved trail changes?'))return;void load(selection);}
  function edit(next:RevisionPayload,nextRaw=raw) {setUndo(rows=>[...rows.slice(-19),{payload,raw,segment,point}]);setRedo([]);setPayload(next);setRaw(nextRaw);setDirty(true);setMessage('');setError('');}
  function cancelRoute() {routingRequest.current.id++;routingRequest.current.controller?.abort();setRouting(false);setProposal(null);setRoutePin(undefined);}
  async function routeVia(position:number[]) {
    if(busy || !canEdit || !selectedPoint)return;
    cancelRoute();const id=routingRequest.current.id,controller=new AbortController();routingRequest.current.controller=controller;
    setError('');setMessage('');setRoutePin(position);setRouting(true);
    const timeout=setTimeout(()=>controller.abort(),25000);
    try {
      walkingAnchors(coordinates,point,position);const {accessToken}=await preloadReportMap();
      if(id!==routingRequest.current.id)return;
      const section=await routeWalkingDetour(coordinates,point,position,accessToken,controller.signal);
      if(id!==routingRequest.current.id)return;
      setProposal({...section,segmentIndex:segment});setRoutePin(section.via);
    } catch(e) {if(id===routingRequest.current.id){setRoutePin(undefined);setError(controller.signal.aborted?'Walking routing timed out. Try again.':e instanceof Error?e.message:'Could not find a walking route.');}}
    finally {clearTimeout(timeout);if(id===routingRequest.current.id)setRouting(false);}
  }
  function applyRoute() {
    if(!proposal || busy || routing || stale)return;
    try {
      const segments=applyWalkingSection(payload.segments,proposal.segmentIndex,proposal);
      const source=payload.source.includes('Mapbox walking')?payload.source:`${payload.source} · Mapbox walking`.slice(0,1000);
      const attribution=payload.attribution.includes('Mapbox')?payload.attribution:`${payload.attribution} · Mapbox / © OpenStreetMap contributors`.slice(0,1000);
      edit(setRouteSource({...payload,segments},{source,attribution}));setPoint(proposal.start);cancelRoute();
    } catch(e){setError(e instanceof Error?e.message:'Could not apply this walking section.');}
  }
  function restore(snapshot:Snapshot) {cancelRoute();setPayload(snapshot.payload);setRaw(snapshot.raw);setDirty(true);setError('');setMessage('');const section=Math.max(0,Math.min(snapshot.segment,snapshot.payload.segments.length-1));setSegment(section);setPoint(Math.max(-1,Math.min(snapshot.point,(snapshot.payload.segments[section]?.coordinates.length || 0)-1)));}
  function imported(next:RevisionPayload,geojson:string|null) {
    if(!loaded){setBaseHead(latest);setBaseRelease(activeRelease);}
    edit(pointsPayload(next,trail.name),geojson);setSegment(0);setPoint(0);setEditing(false);setLoaded(true);setFitVersion(value=>value+1);setPanel(null);setMessage('');setPendingImport(null);
  }
  async function upload(file:File) {
    if(dirty && !window.confirm('Replace your unsaved route with this file?'))return;
    setBusy(true);setError('');
    try {if(file.size>8*1024*1024)throw new Error('Choose a GPX file smaller than 8 MB.');const result=parseRouteFile(await file.text(),file.name,true);setPendingImport({payload:{...empty,segments:result.segments,source:result.source,attribution:result.attribution},raw:result.geojson,name:file.name});setImportAttribution(result.attribution);}
    catch(e){setError(e instanceof Error?e.message:'Could not read this route file.');}finally{setBusy(false);}
  }
  async function importLink() {
    if(dirty && !window.confirm('Replace your unsaved route with this import?'))return;
    setBusy(true);setError('');
    try {const response=await fetch(`/api/era-route-import?url=${encodeURIComponent(sourceUrl)}`,{signal:AbortSignal.timeout(35000)});const result=await response.json() as {segments:Segment[];source:string;sourceType:string;sourceUrl:string;attribution:string;error?:string};if(!response.ok)throw new Error(result.error || 'Import failed.');validateRouteSegments(result.segments);imported({...empty,...result,sourceType:importType},JSON.stringify({type:'MultiLineString',coordinates:result.segments.map((s:Segment)=>s.coordinates)}));}
    catch(e){setError(e instanceof Error?e.message:'Could not import this route.');}finally{setBusy(false);}
  }
  function startSave(){setVersionName(revision?.versionName || '');setImportType(payload.sourceType || 'unknown');setImportAttribution(payload.attribution);setError('');setPanel('save');}
  async function save(candidate=payload) {
    if(proposal || routing)return;
    setBusy(true);setError('');setMessage('');
    try {
      validateRouteSegments(payload.segments);if(stale)throw new Error('Newer changes exist. Open the latest version before saving.');
      const next=pointsPayload(candidate,trail.name);
      const result=await eraCall<{revisionId:string}>('saveEraRevision',{...next,versionName:versionName.trim(),trailId:trail.id,expectedRevisionId:baseHead,expectedReleaseId:baseRelease,...(raw?{originalGeoJSON:raw}:{})});
      setPayload(next);setSelected(result.revisionId);setBaseHead(result.revisionId);setDirty(false);setRaw(null);setUndo([]);setRedo([]);setEditing(false);setMessage('');setPanel(null);
    }catch(e){setError(e instanceof Error?e.message:'Could not save changes.');}finally{setBusy(false);}
  }
  async function transition(action:string,note:string,attestation?:unknown) {
    setBusy(true);setError('');
    try {
      if(stale || dirty || proposal || routing || selected!==latest)throw new Error('The version changed. Open the latest saved draft to review.');
      await eraCall('transitionEraRevision',{trailId:trail.id,revisionId:selected,action,note,...(attestation?{attestation}:{})});
      setPanel(null);setMessage(action==='approve'?'Trail approved.':action==='submit'?'Submitted to the responsible organisation.':'Changes requested.');
    }catch(e){setError(e instanceof Error?e.message:'Could not complete this action.');}finally{setBusy(false);}
  }
  async function deleteDraft() {
    if(!canDelete || busy)return;
    setBusy(true);setError('');
    try {
      await eraCall('transitionEraRevision',{trailId:trail.id,revisionId:deleteTarget,action:'delete',expectedRevisionId:baseHead});
      const remaining=revisionRows.current.filter(row=>row.id!==deleteTarget);
      revisionRows.current=remaining;setRevisions(remaining);setPanel(null);setDeleteTarget(null);setBaseHead(remaining[0]?.id || null);
      if(deleteTarget===selected)await load('current');setMessage('Draft deleted.');
    }catch(e){setError(e instanceof Error?e.message:'Could not delete this draft.');}
    finally{setBusy(false);}
  }
  async function prepareExport() {
    setPanel('osm');setBusy(true);setError('');setExportUrl('');
    try {const result=await eraCall<{segments:Segment[];sections:RouteSection[]}>('exportEraVerifiedRoute',{trailId:trail.id,revisionId:selected});const attribution=[...new Set(result.sections.map(row=>row.attribution))].join(' · ');setExportUrl(URL.createObjectURL(new Blob([routeGpx(result.segments,trail.name,attribution,true)],{type:'application/gpx+xml'})));}
    catch(e){setError(e instanceof Error?e.message:'Could not export the approved trail.');}finally{setBusy(false);}
  }
  const namedRevisions=useMemo(()=>revisions.map(row=>({...row,createdByName:row.createdByName || (row.createdBy===user.uid?user.displayName || user.email:authors[row.createdBy || '']) || undefined})),[revisions,authors,user]);
  const versionRows=useMemo(()=>dirty?[{id:'working',state:'draft',createdByName:user.displayName || user.email || 'You',contributors:[],pointCount:stats.pointCount,totalDistanceKm:stats.distanceKm,sourceType:payload.sourceType,source:payload.source,attribution:payload.attribution,baseReleaseId:baseRelease,errors:[],warnings:[]} as Revision,...namedRevisions]:namedRevisions,[dirty,stats,payload.sourceType,payload.source,payload.attribution,baseRelease,namedRevisions,user]);
  const reviewStage=!needsDraft && !editing && selected!=='current';
  const primaryDisabled=busy || !loaded || routing || !!proposal || stale || (reviewStage?!canReview:!canEdit || !needsDraft || !payload.segments.length);
  return <section className="era-route-editor era-simple-editor era-points-editor" data-era-dirty={dirty || proposal || routing?'true':'false'}>
    <div className="era-editor-toolbar"><div className="era-editor-view"><strong>{dirty?'Unsaved draft':isApproved?'Approved trail':selected==='current'?'Current Published Trail':revision?revision.versionName || revisionLabel(revision):'Trail version'}</strong><span className="era-editor-stats">{loaded?`${stats.distanceKm.toFixed(1)} km · ${stats.pointCount.toLocaleString()} points${dirty?' · Unsaved changes':''}`:'Loading trail…'}</span></div>
    {loaded && <div className={`era-comparison-controls ${comparisonTarget?'has-comparison':''}`}><ReportSelect inlineLabel label="Compare with" value={comparisonTarget} disabled={busy} onChange={id=>void chooseComparison(id)} options={[{value:'',label:'Choose version'},{value:'current',label:'Current published trail'},...namedRevisions.map(row=>({value:row.id,label:`${row.versionName?`${row.versionName} · `:''}${stateLabel(row.state)} · ${row.createdAt?.toDate().toLocaleString(undefined,{dateStyle:'medium',timeStyle:'short'}) || 'Saved version'} · ${row.createdByName || 'Editor unavailable'}`}))]}/>{comparisonTarget && <button type="button" className="text-button era-clear-comparison" aria-label="Clear comparison" title="Clear comparison" onClick={clearComparison}><span aria-hidden="true">×</span></button>}</div>}
    <div className="era-editor-tools">
      {canEdit && <button type="button" className={`era-tool-text ${editing?'is-active':''}`} disabled={busy || routing || !!proposal || !loaded || !payload.segments.length} aria-pressed={editing} onClick={()=>{setEditing(value=>!value);if(!editing)setPoint(-1);}}><ToolIcon name={editing?'check':'edit'}/>{editing?'Done':'Edit points'}</button>}
      {(canEdit || canVerify) && <button type="button" className="era-tool-text" disabled={primaryDisabled} title={reviewStage?(isApproved?'This version is already approved':revision?.state==='submitted' && !canVerify?'Awaiting organisation approval':'Review this saved draft'):'Save your changes as a draft'} onClick={()=>{if(reviewStage){setError('');setPanel('approval');}else startSave();}}><ToolIcon name={reviewStage?'review':'save'}/>{reviewStage?'Review':'Save Draft'}</button>}
      {canVerify && <button type="button" className="era-tool-text" disabled={busy || !canExport} title={canExport?'Export approved GPX to OpenStreetMap':'Approve the latest version before exporting to OSM'} onClick={()=>void prepareExport()}><ToolIcon name="external"/>Export to OSM</button>}
    </div></div>


    {(proposal || routing) && <div className="era-point-toolbar era-route-preview" role="status"><p>{routing?'Finding a walking route…':`Walking section · ${(proposal!.distance/1000).toFixed(2)} km`}</p><div className="era-editor-tools"><button type="button" className="text-button" onClick={cancelRoute}>{routing?'Cancel':'Discard'}</button>{proposal && <button type="button" className="button button-primary" disabled={busy || stale} onClick={applyRoute}>Apply section</button>}</div></div>}
    {editing && <div className="era-point-toolbar era-point-controls" aria-label="GPX point tools">
      <EraPointSelect value={globalPoint} total={stats.pointCount} disabled={busy || routing || !!proposal || !canEdit} onChange={selectGlobalPoint}/>
      {['Long','Lat'].map((label,index)=><label className="era-point-coordinate" key={label}>{label}<input aria-label={index?'Latitude':'Longitude'} readOnly value={selectedPoint?(routePin || selectedPoint)[index].toFixed(6):''} placeholder="—"/></label>)}
      <div className="era-point-history"><button type="button" className="era-map-tool" title="Undo" aria-label="Undo" disabled={busy || routing || !!proposal || !undo.length} onClick={()=>{setRedo(rows=>[{payload,raw,segment,point},...rows]);restore(undo.at(-1)!);setUndo(rows=>rows.slice(0,-1));}}><ToolIcon name="undo"/></button><button type="button" className="era-map-tool" title="Redo" aria-label="Redo" disabled={busy || routing || !!proposal || !redo.length} onClick={()=>{setUndo(rows=>[...rows,{payload,raw,segment,point}]);restore(redo[0]);setRedo(rows=>rows.slice(1));}}><ToolIcon name="redo"/></button></div>
      <button type="button" className="era-map-tool era-point-delete" title="Delete point" aria-label="Delete point" disabled={!selectedPoint || coordinates.length<=2 || busy || routing || !!proposal || !canEdit} onClick={()=>{edit({...payload,segments:payload.segments.map((section,index)=>index===segment?{...section,coordinates:coordinates.filter((_,number)=>number!==point)}:section)});setPoint(Math.max(0,point-1));}}><ToolIcon name="delete"/></button>
    </div>}
    <EraRouteMap comparison={comparison} fitKey={fitVersion} trailId={trail.id} segments={payload.segments} referenceSegments={comparison?comparisonData!.segments:reference} referenceLabel={selected==='current'?'Current Published Trail':isApproved?'Approved trail':'Selected version'} links={[]} segmentIndex={segment} pointIndex={point} editable={editing && !!selectedPoint && !busy && !routing && !proposal && canEdit} editing={editing} draggable={editing && !busy && !routing && !proposal && canEdit} interactionDisabled={busy || routing || !!proposal} current={!dirty && (isApproved || selected==='current')} proposalCoordinates={proposal?.coordinates} selectionPin={routePin} onMove={position=>void routeVia(position)} onSelect={(section,index)=>{cancelRoute();setSegment(section);setPoint(index);}} onPoint={position=>{if(editing && selectedPoint && !busy && !routing && !proposal && canEdit)void routeVia(position);}}/>

    {stale && <p className="notice" role="status">A newer version is available. <button type="button" className="text-button" disabled={busy} onClick={()=>choose(latest || 'current')}>Load latest</button></p>}
    {comparisonBusy && <p className="report-helper" role="status">Loading comparison…</p>}{comparisonError && <p className="notice error" role="alert">{comparisonError}</p>}
    {error && !panel && <p className="notice error" role="alert">{error}{!loaded && <button type="button" className="text-button" onClick={()=>void load('current')}>Retry</button>}</p>}
    {comparison && <div className="era-point-toolbar era-comparison-summary" role="status"><p>{comparison.added.length || comparison.removed.length?'Changed sections highlighted':'No geometry changes'} · {Math.abs(comparison.distanceDeltaKm)<0.005?'No distance change':`${comparison.distanceDeltaKm>0?'+':''}${comparison.distanceDeltaKm.toFixed(2)} km difference`}</p></div>}
    <EraTrailVersions rows={versionRows} current={currentInfo} selected={dirty?'working':selected} trailName={trail.name} authority={trail.verificationAuthority} busy={busy || routing || !!proposal} canImport={canEdit} onImport={()=>{setError('');setPendingImport(null);setImportType('unknown');setImportAttribution('');setSourceUrl('');setPanel('import');}} onChoose={choose} canDelete={row=>deletable(row) && !dirty && !stale} onDelete={id=>{setError('');setDeleteTarget(id);setPanel('delete');}}>
    {!dirty && !!revision?.errors?.length && <div className="era-route-checks">{revision.errors.map((value,index)=><p className="notice error" key={index}>{value}</p>)}</div>}
    </EraTrailVersions>
    {panel==='import' && <EraPointsDialog title="New trail version" busy={busy} onClose={()=>setPanel(null)}><fieldset disabled={busy}>
      <ReportSelect inlineLabel className="era-import-source" label="Source type" value={importType} onChange={setImportType} options={[{value:'unknown',label:'Choose source type'},...Object.entries(sourceLabels).filter(([value])=>value!=='unknown').map(([value,label])=>({value,label}))]}/>
      <input ref={fileInput} type="file" hidden style={{display:'none'}} accept=".gpx,.geojson,.json" aria-label="GPX route file" onChange={event=>{const file=event.target.files?.[0];if(file)void upload(file);event.target.value='';}}/>
      <button type="button" className="button button-secondary" onClick={()=>fileInput.current?.click()}><ToolIcon name="upload"/>{pendingImport?'Choose another file':'Choose GPX file'}</button>
      {pendingImport?<><p className="report-helper">{pendingImport.name}</p><label>Attribution / licence<input maxLength={1000} value={importAttribution} onChange={e=>setImportAttribution(e.target.value)}/></label><div className="era-actions"><button type="button" className="button button-primary" disabled={importType==='unknown' || !importAttribution.trim()} onClick={()=>imported({...pendingImport.payload,sourceType:importType,attribution:importAttribution.trim()},pendingImport.raw)}>Load version</button><button type="button" className="text-button" onClick={()=>setPendingImport(null)}>Use route link</button></div></>:<><div className="era-import-divider">or import from a route link</div><label>OpenStreetMap / Waymarked Trails<input type="url" value={sourceUrl} placeholder="https://hiking.waymarkedtrails.org/…" onChange={e=>{setSourceUrl(e.target.value);if(importType==='unknown')setImportType('community');}}/></label><div className="era-actions"><button type="button" className="button button-primary" disabled={!sourceUrl.trim() || importType==='unknown'} onClick={()=>void importLink()}>{busy?'Importing…':'Import route'}</button></div></>}
      </fieldset>{error && <p className="notice error" role="alert">{error}</p>}</EraPointsDialog>}
    {panel==='save' && <EraPointsDialog title="Save Draft" busy={busy} onClose={()=>setPanel(null)}><fieldset disabled={busy}><label>Version name (optional)<input maxLength={80} value={versionName} placeholder="e.g. Northern section update" onChange={e=>setVersionName(e.target.value)}/></label>
      {(!payload.sourceType || payload.sourceType==='unknown' || !payload.attribution.trim()) && <><ReportSelect inlineLabel label="Source type" value={importType} onChange={setImportType} options={[{value:'unknown',label:'Choose source type'},...Object.entries(sourceLabels).filter(([value])=>value!=='unknown').map(([value,label])=>({value,label}))]}/><label>Attribution / licence<input maxLength={1000} value={importAttribution} onChange={e=>setImportAttribution(e.target.value)}/></label></>}
      <div className="era-actions"><button type="button" className="button button-primary" disabled={busy || importType==='unknown' || !importAttribution.trim()} onClick={()=>void save(setRouteSource(payload,{sourceType:importType,attribution:importAttribution.trim()}))}>Save Draft</button></div></fieldset>{error && <p className="notice error" role="alert">{error}</p>}</EraPointsDialog>}
    {panel==='approval' && revision && <EraPointsApproval key={selected} revision={revision} authority={trail.verificationAuthority} canVerify={canVerify} busy={busy || stale} error={error || (stale?'A newer version is available. Close this review and load the latest version.':'')} onClose={()=>setPanel(null)} onAction={transition} comparison={reviewComparison} currentDistanceKm={stats.distanceKm} versionName={revision.versionName}>
      <div className="era-review-map"><EraRouteMap comparisonLabels={{selected:"This version",reference:"Current published"}} comparison={reviewComparison} fitKey={fitVersion} trailId={trail.id} segments={payload.segments} referenceSegments={reference} referenceLabel="Current Published Trail" links={[]} segmentIndex={0} pointIndex={-1} editable={false} editing={false} draggable={false} current={false} onMove={()=>{}} onSelect={()=>{}} onPoint={()=>{}}/></div>
    </EraPointsApproval>}
    {panel==='delete' && <EraPointsDialog title="Delete draft?" busy={busy} onClose={()=>setPanel(null)}><p>Remove this draft from {trail.name}? The approved trail stays unchanged.</p><p className="report-helper">The deletion remains in the audit log.</p>{error && <p className="notice error" role="alert">{error}</p>}<div className="era-actions"><button type="button" className="button button-secondary" disabled={busy} onClick={()=>setPanel(null)}>Cancel</button><button type="button" className="button button-primary" disabled={busy || !canDelete} onClick={()=>void deleteDraft()}>{busy?'Deleting…':'Delete draft'}</button></div></EraPointsDialog>}
    {panel==='osm'  && <EraPointsDialog title="Export to OSM" busy={busy} onClose={()=>setPanel(null)}>{busy?<p role="status">Preparing approved GPX…</p>:exportUrl?<><p className="report-helper">Download the approved GPX, then select it on OpenStreetMap’s GPS trace upload page.</p><p className="report-helper">OSM requires timestamps. This file uses clearly labelled placeholders, not recorded GPS times.</p><div className="era-actions"><a className="button button-secondary" href={exportUrl} download={`${trail.id}-approved.gpx`}>Download GPX</a><a className="button button-primary" href="https://www.openstreetmap.org/traces/new" target="_blank" rel="noreferrer">Open OSM upload ↗</a></div></>:null}{error && <p className="notice error" role="alert">{error}</p>}</EraPointsDialog>}
  </section>;
}
