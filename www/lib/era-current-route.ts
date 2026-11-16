'use client';
import {collection,doc,getDoc,getDocs,type Timestamp} from 'firebase/firestore';
import {auth,db} from './firebase';
import {type RevisionPayload,type StageEdit,type TrailVerification} from './era';
import {loadPublicTrailGeometry} from './trail-route';
import {loadEraRevisionPayload,clearEraRevisionPayloads} from './era-revision-cache';

type CurrentRoute={payload:RevisionPayload;releaseId:string|null;revisionId?:string;updatedAt?:Timestamp;verification?:TrailVerification};
const pending=new Map<string,Promise<CurrentRoute>>();
const snapshots=new Map<string,CurrentRoute>();
let generation=0;
export function clearCurrentEraRoutes(){generation++;pending.clear();snapshots.clear();clearEraRevisionPayloads();}

/** Session-only cache, keyed by account and the current immutable release/geometry version. */
export function loadCurrentEraRoute(trailId:string):Promise<CurrentRoute> {
  const epoch=generation,account=auth.currentUser?.uid || '',key=`${account}:${trailId}`;
  const existing=pending.get(key);if(existing)return existing;
  const load=(async()=>{
    const root=await getDoc(doc(db,'trails',trailId));
    if(!root.exists())throw new Error('Trail unavailable.');
    const releaseId=(root.data().publishedReleaseId as string) || null;
    const prefix=releaseId?`trails/${trailId}/releases/${releaseId}`:`trails/${trailId}`;
    if(releaseId){
      const cached=snapshots.get(`${key}:${releaseId}`);if(cached)return cached;
      const release=await getDoc(doc(db,prefix));
      if(release.data()?.revisionId){
        const payload=await loadEraRevisionPayload(trailId,release.data()!.revisionId);
        const value={payload,releaseId,revisionId:release.data()!.revisionId as string,updatedAt:release.data()!.publishedAt as Timestamp|undefined,verification:release.data()!.verification as TrailVerification|undefined};if(generation===epoch && auth.currentUser?.uid===account)snapshots.set(`${key}:${releaseId}`,value);return value;
      }
    }
    const geometry=await loadPublicTrailGeometry(trailId),data=geometry.metadata;
    // A release may change between reads; retry against the new immutable release.
    if(geometry.releaseId!==releaseId)throw new Error('The published trail changed while loading. Try again.');
    const revision=JSON.stringify([releaseId,data.version,data.updatedAt?.toMillis?.(),data.pointCount,data.chunkCount]);
    const cached=snapshots.get(`${key}:${revision}`);if(cached)return cached;
    const coordinates=geometry.coordinates;
    const payload:RevisionPayload={segments:[{kind:'main',coordinates}],sourceType:root.data().sourceType || data.sourceType || 'unknown',sourceUrl:root.data().sourceUrl || data.sourceUrl || '',source:root.data().source || data.source || `Current trail: ${root.data().name || trailId}`,attribution:root.data().attribution || data.attribution || '',elevationSource:root.data().elevationSource || data.elevationSource || (coordinates.every(point=>point.length===3)?'Current trail data':''),stageDecisions:{},relatedRoutesReviewed:false,changesReviewed:false};
    const value={payload,releaseId,updatedAt:data.updatedAt || root.data().updatedAt};if(generation===epoch && auth.currentUser?.uid===account)snapshots.set(`${key}:${revision}`,value);return value;
  })();
  pending.set(key,load);
  void load.finally(()=>{if(pending.get(key)===load)pending.delete(key);}).catch(()=>{});
  return load;
}

export async function loadEraStages(trailId:string,releaseId:string|null):Promise<StageEdit[]> {
  const prefix=releaseId?`trails/${trailId}/releases/${releaseId}`:`trails/${trailId}`;
  const [stages,markers]=await Promise.all([getDocs(collection(db,`${prefix}/stages`)),getDocs(collection(db,`${prefix}/routeMarkers`))]);
  return stages.docs.sort((a,b)=>(a.data().sequence || 0)-(b.data().sequence || 0)).map(row=>{
    const data=row.data(),marker=markers.docs.find(m=>m.data().stageId===row.id)?.data();
    return {id:row.id,name:data.name || row.id,description:data.description || '',location:data.location || marker?.location || {latitude:0,longitude:0}};
  });
}
