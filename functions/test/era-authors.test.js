import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {createEraService} from '../src/era-service.js';
test('version author lookup is trail-scoped and permission checked',{skip:!process.env.FIRESTORE_EMULATOR_HOST},async()=>{
 const app=initializeApp({projectId:'demo-eurotrex'},'era-authors'),db=getFirestore(app),trailId=`authors-${Date.now()}`,uid=`${trailId}-viewer`,org=`${trailId}-org`,requested=[];
 const service=createEraService({db,bucket:{},authService:{getUsers:async ids=>{requested.push(...ids.map(row=>row.uid));return {users:ids.map(row=>({uid:row.uid,displayName:`Name ${row.uid}`}))};}}});
 const auth={uid,token:{email_verified:true}},root=db.doc(`eraWorkspaces/${trailId}`);
 try {
  await db.doc(`eraOrganisations/${org}`).set({active:true,trailIds:[trailId]});await db.doc(`eraMembers/${uid}`).set({organisationId:org,trailRoles:{[trailId]:['viewer']}});
  await root.collection('revisions').doc('a').set({state:'approved',createdBy:'author-a'});await root.collection('revisions').doc('b').set({state:'draft',createdBy:'author-b'});await root.collection('revisions').doc('c').set({state:'draft',createdBy:'author-a'});await root.collection('revisions').doc('removed').set({state:'deleted',createdBy:'removed-author'});
  const result=await service.getEraRevisionAuthors({auth,data:{trailId,userIds:['unrelated-user']}});assert.deepEqual(Object.keys(result.authors).sort(),['author-a','author-b']);assert.equal(requested.length,2);assert.equal(result.authors['author-a'],'Name author-a');
  await assert.rejects(service.getEraRevisionAuthors({auth:{uid:'outsider',token:{email_verified:true}},data:{trailId}}),{code:'permission-denied'});
  await assert.rejects(service.getEraRevisionAuthors({auth,data:{trailId:'unassigned-trail'}}),{code:'permission-denied'});assert.equal(requested.length,2);
 }finally{await db.recursiveDelete(root);await db.doc(`eraOrganisations/${org}`).delete();await db.doc(`eraMembers/${uid}`).delete();await deleteApp(app);}
});
