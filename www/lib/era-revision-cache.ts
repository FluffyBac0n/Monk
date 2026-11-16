'use client';
import {auth} from './firebase';
import {eraCall,type RevisionPayload} from './era';
const payloads=new Map<string,Promise<RevisionPayload>>();
export function clearEraRevisionPayloads(){payloads.clear();}
/** Immutable private revisions are shared only within the authorised account session. */
export function loadEraRevisionPayload(trailId:string,revisionId:string):Promise<RevisionPayload> {
  const key=`${auth.currentUser?.uid || ''}:${trailId}:${revisionId}`;
  let value=payloads.get(key);
  if(!value){value=eraCall<{payload:RevisionPayload}>('getEraRevision',{trailId,revisionId,payloadOnly:true}).then(result=>result.payload);payloads.set(key,value);const requested=value;void value.catch(()=>{if(payloads.get(key)===requested)payloads.delete(key);});}
  return value;
}
