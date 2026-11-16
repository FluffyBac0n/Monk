'use client';
import {httpsCallable} from 'firebase/functions';
import {collection, onSnapshot, orderBy, query, limit, where, type Timestamp} from 'firebase/firestore';
import {db,reportFunctions} from './firebase';
export const roleLabels: Record<string,string> = {organisation_admin:'Organisation administrator',editor:'Trail editor',verifier:'Trail verifier',incident_manager:'Incident manager',viewer:'Viewer / auditor'};
export type VerificationAuthority = {organisationId:string;organisationName:string;country:string;scope:string};
export type TrailVerification = VerificationAuthority & {status:'verified';verifiedBy:string;verifierName:string;verifiedAt?:Timestamp;revisionId:string;payloadHash:string};
export const sourceLabels:Record<string,string>={member_organisation:'Member organisation',community:'Community / open data',other:'Other source',unknown:'Source not classified'};
export const revisionStateLabels:Record<string,string>={draft:'Draft',submitted:'Awaiting verification',changes_requested:'Changes requested',approved:'Verified · not published',published:'Published'};
export type EraTrail = {id:string;name:string;roles:string[];verificationAuthority:VerificationAuthority|null;publishedReleaseId:string|null};
export type EraAccess = {legacyMembers:{id:string;email:string;trailIds:string[]}[];admin:boolean;organisation:{id:string;name:string;trailIds:string[];active:boolean}|null;trails:EraTrail[];organisations:{id:string;name:string;trailIds:string[];active:boolean}[];members:{id:string;email:string;organisationId:string;trailRoles:Record<string,string[]>}[]};
export type Segment = {kind:'main'|'alternative';coordinates:number[][];sectionId?:string};
export type RouteSection = {id:string;name:string;sourceType:string;sourceUrl:string;source:string;attribution:string;originalFilename?:string;originalHash?:string};
export type StageDecision = {confirmed?:boolean;offRoute?:boolean;pointIndex?:number;location?:{latitude:number;longitude:number}};
export type StageEdit = {id:string;name:string;description:string;location:{latitude:number;longitude:number}};
export type RevisionPayload = {sectionSchema?:1;sections?:RouteSection[];sourceType?:string;sourceUrl?:string;stageEdits?:StageEdit[];segments:Segment[];source:string;attribution:string;elevationSource:string;stageDecisions:Record<string,StageDecision>;relatedDecisions?:Record<string,{excluded?:boolean;startPointIndex?:number;endPointIndex?:number}>;relatedRoutesReviewed:boolean;changesReviewed:boolean};
export type Revision = {versionName?:string;publishedRevisionId?:string;createdBy?:string;createdByName?:string;verification?:TrailVerification|null;sourceType?:string;id:string;state:string;contributors:string[];createdAt?:Timestamp;updatedAt?:Timestamp;pointCount:number;totalDistanceKm:number;source:string;attribution:string;errors:string[];warnings:string[];note?:string;baseReleaseId:string|null};
export type StageLink = {stageId:string;name:string;pointIndex?:number;coordinates?:number[];location:{latitude:number;longitude:number}|null;accumulatedDistanceKm?:number;distanceFromPathKm?:number;problems:string[]};
export type RevisionDetail = {payload:RevisionPayload;validation:{errors:string[];warnings:string[];stageLinks:StageLink[];pointCount:number;totalDistanceKm:number};relatedRoutes:{excursions:{id:string;name:string}[];detours:{id:string;name:string}[]}};
export type EraEvent = {id:string;action:string;actorId:string;actorEmail:string;actorName?:string;createdAt?:Timestamp;recordId:string;note?:string;status?:string;previousStatus?:string;sectionName?:string;ticketReference?:string};
export type Release = {verification?:TrailVerification|null;sourceType?:string;id:string;source:string;attribution:string;publishedAt?:Timestamp;publishedBy:string;approvedBy:string;totalDistanceKm:number;pointCount:number};
export async function eraCall<T=Record<string,unknown>>(name:string,data:unknown={}) {return (await httpsCallable<unknown,T>(reportFunctions,name,{timeout:120000})(data)).data;}
export function watchRevisions(trailId:string,receive:(v:Revision[])=>void,fail:(e:Error)=>void) {
  return onSnapshot(query(collection(db,'eraWorkspaces',trailId,'revisions'),orderBy('createdAt','desc')),s=>receive(s.docs.filter(d=>d.data().state!=='deleted').map(d=>({id:d.id,...d.data()}) as Revision)),fail);
}
export function watchEraAudit(trailId:string,receive:(v:EraEvent[])=>void,fail:(e:Error)=>void) {
  return onSnapshot(query(collection(db,'eraAudit'),where('trailId','==',trailId),orderBy('createdAt','desc')),s=>receive(s.docs.map(d=>({id:d.id,...d.data()}) as EraEvent)),fail);
}
export function watchReleases(trailId:string,receive:(v:Release[])=>void,fail:(e:Error)=>void) {
  return onSnapshot(query(collection(db,'trails',trailId,'releases'),where('published','==',true),orderBy('publishedAt','desc')),s=>receive(s.docs.map(d=>({id:d.id,...d.data()}) as Release)),fail);
}
