import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {createEraService} from '../src/era-service.js';
test('version names persist with audit metadata and enforce length and permissions',{skip:!process.env.FIRESTORE_EMULATOR_HOST},async()=>{
 const app=initializeApp({projectId:'demo-eurotrex'},'version-name'),db=getFirestore(app),id=`name-${Date.now()}`,org=`${id}-org`,auth={uid:id,token:{email_verified:true,email:'test@example.test'}},objects=new Map();
 const service=createEraService({db,authService:{},bucket:{file:path=>({save:async value=>objects.set(path,value),download:async()=>[Buffer.from(objects.get(path))],delete:async()=>objects.delete(path)})}});
 const source={sourceType:'other',source:'Synthetic test',sourceUrl:'',attribution:'Test data'};
 const data={trailId:id,expectedRevisionId:null,expectedReleaseId:null,sectionSchema:1,sections:[{id:'route',name:'Route',...source}],segments:[{sectionId:'route',kind:'main',coordinates:[[33,35],[33.001,35],[33.002,35]]}],...source,stageDecisions:{},versionName:'  North reroute  '};
 try{
  await db.doc(`trails/${id}`).set({name:'QA'});await db.doc(`eraOrganisations/${org}`).set({active:true,trailIds:[id]});await db.doc(`eraMembers/${id}`).set({organisationId:org,trailRoles:{[id]:['editor']}});
  await assert.rejects(service.saveEraRevision({auth:{...auth,uid:'outsider'},data}),{code:'permission-denied'});
  await assert.rejects(service.saveEraRevision({auth,data:{...data,versionName:'x'.repeat(81)}}),{code:'invalid-argument'});assert.equal(objects.size,0);
  const result=await service.saveEraRevision({auth,data}),saved=(await db.doc(`eraWorkspaces/${id}/revisions/${result.revisionId}`).get()).data();assert.equal(saved.versionName,'North reroute');
  const audit=await db.collection('eraAudit').where('trailId','==',id).get();assert.equal(audit.docs[0].data().versionName,'North reroute');
  const unnamed=await service.saveEraRevision({auth,data:{...data,expectedRevisionId:result.revisionId,versionName:''}});assert.equal((await db.doc(`eraWorkspaces/${id}/revisions/${unnamed.revisionId}`).get()).data().versionName,'');
 }finally{for(const row of (await db.collection('eraAudit').where('trailId','==',id).get()).docs)await row.ref.delete();await db.recursiveDelete(db.doc(`eraWorkspaces/${id}`));await db.recursiveDelete(db.doc(`trails/${id}`));await db.doc(`eraOrganisations/${org}`).delete();await db.doc(`eraMembers/${id}`).delete();await deleteApp(app);}
});
