'use client';
import {useEffect,useId,useRef,useState,type ReactNode} from 'react';
import type {Revision,VerificationAuthority} from '@/lib/era';

export function EraPointsDialog({title,onClose,busy=false,children}:{title:string;onClose:()=>void;busy?:boolean;children:ReactNode}) {
  const dialog=useRef<HTMLDialogElement>(null),id=useId();
  useEffect(()=>{const element=dialog.current!,previous=document.activeElement as HTMLElement|null,overflow=document.body.style.overflow;element.showModal();document.body.style.overflow='hidden';return()=>{element.close();document.body.style.overflow=overflow;previous?.focus();};},[]);
  return <dialog ref={dialog} className="notify-dialog report-workflow-dialog era-points-dialog" aria-labelledby={id} onCancel={event=>{event.preventDefault();if(!busy)onClose();}} onClick={event=>{if(event.target===event.currentTarget && !busy)onClose();}}><div className="notify-dialog-panel"><button type="button" className="notify-dialog-close" aria-label="Close" disabled={busy} onClick={onClose}>×</button><h2 id={id} className="section-title">{title}</h2>{children}</div></dialog>;
}
const criteria=[['marking','Well marked and easy to follow'],['maintenance','Properly maintained'],['authority_acceptance','Accepted by the relevant authorities'],['mapped_description','Mapped and properly described'],['public_transport','Accessible by public transport'],['identity','Clear name, identity and purpose'],['sustainability','Meets sustainable hiking standards'],['recreational_value','Meets landscape or recreational-value criteria']] as const;
export function EraPointsApproval({revision,authority,canVerify,busy,error,onClose,onAction,comparison,currentDistanceKm,versionName,children}:{comparison?:{added:number[][][];removed:number[][][];distanceDeltaKm:number};currentDistanceKm?:number;versionName?:string;children?:ReactNode;revision:Revision;authority:VerificationAuthority|null;canVerify:boolean;busy:boolean;error:string;onClose:()=>void;onAction:(action:string,note:string,attestation?:unknown)=>Promise<void>}) {
  const [checks,setChecks]=useState<Record<string,boolean>>({}),[note,setNote]=useState('');
  const delta=comparison?.distanceDeltaKm || 0;
  const distanceChange=Math.abs(delta)<0.00005?'No distance change':`${delta>0?'+':'−'}${Math.abs(delta)<0.01?(Math.abs(delta)*1000).toFixed(1)+' m':Math.abs(delta).toFixed(2)+' km'}`;
  const ready=criteria.every(([key])=>checks[key]),errors=revision.errors || [];
  return <EraPointsDialog title={canVerify?'Approve trail':'Submit for approval'} onClose={onClose} busy={busy}>
    {authority?<p className="report-helper">{authority.organisationName} · {authority.country}<br/>{authority.scope}</p>:<p className="notice">Assign the responsible organisation in Access before approval.</p>}
    {versionName && <p className="era-review-name">{versionName}</p>}
    {comparison && <section aria-label="Changes from current published trail" className="era-review-changes"><div className="era-review-summary"><span>{comparison.added.length} added · {comparison.removed.length} replaced sections</span><strong>{distanceChange}</strong></div><p className="report-helper">Current published: {((currentDistanceKm || 0)-comparison.distanceDeltaKm).toFixed(2)} km · This version: {currentDistanceKm?.toFixed(2)} km</p>{children}</section>}
    {errors.map((value,index)=><p className="notice error" key={index}>{value}</p>)}
    <fieldset disabled={busy}>{canVerify && <div className="era-criteria">{criteria.map(([key,label])=><label className="checkbox-row" key={key}><input type="checkbox" checked={!!checks[key]} onChange={e=>setChecks(value=>({...value,[key]:e.target.checked}))}/>{label}</label>)}</div>}
    <label>Review Notes (optional)<textarea maxLength={1500} value={note} onChange={e=>setNote(e.target.value)}/></label></fieldset>
    {error && <p className="notice error" role="alert">{error}</p>}
    <div className="era-actions">{canVerify && revision.state==='submitted' && <button type="button" className="button button-secondary" disabled={busy || !note.trim()} onClick={()=>void onAction('request_changes',note)}>Request changes</button>}<button type="button" className="button button-primary" disabled={busy || !!errors.length || !authority || (canVerify && !ready)} onClick={()=>void onAction(canVerify?'approve':'submit',note,canVerify?{criteriaVersion:'era-e-path-article7-2024-09',criteria:checks}:undefined)}>{busy?'Saving…':canVerify?'Approve trail':'Submit for approval'}</button></div>
  </EraPointsDialog>;
}
