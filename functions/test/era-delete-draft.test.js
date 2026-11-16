import test from 'node:test';
import assert from 'node:assert/strict';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {getFirestore,Timestamp} from 'firebase-admin/firestore';
import {createEraService} from '../src/era-service.js';
const enabled=!!process.env.FIRESTORE_EMULATOR_HOST;
test('delete drafts atomically with permissions, protected releases, head recovery and audit history',{skip:!enabled,timeout:60000},async()=>{
 const app=initializeApp({projectId:'demo-eurotrex'},'delete-draft-test'),db=getFirestore(app);
 const service=createEraService({db,bucket:{file(){throw Error('Deleted payload must not be read or removed');}},authService:{}});
 const trailId=`delete-draft-${Date.now()}`,org=`${trailId}-org`,auth=role=>({uid:`${trailId}-${role}`,token:{email_verified:true,email:`${role}@example.test`}});
 const editor=auth('editor'),viewer=auth('viewer'),verifier=auth('verifier'),outsider=auth('outsider');
 const workspace=db.doc(`eraWorkspaces/${trailId}`),ref=id=>workspace.collection('revisions').doc(id);
 const remove=(who,id,head)=>service.transitionEraRevision({auth:who,data:{trailId,revisionId:id,action:'delete',expectedRevisionId:head}});
 try {
  await db.doc(`trails/${trailId}`).set({publishedReleaseId:'live',name:'Test trail'});
  await db.doc(`eraOrganisations/${org}`).set({active:true,trailIds:[trailId]});
  for(const [who,role] of [[editor,'editor'],[viewer,'viewer'],[verifier,'verifier']])await db.doc(`eraMembers/${who.uid}`).set({organisationId:org,trailRoles:{[trailId]:[role]}});
  for(const [id,state,order] of [['approved','approved',1],['older','draft',2],['draft','draft',3]])await ref(id).set({state,sectionSchema:1,createdAt:Timestamp.fromMillis(order*1000),payloadHash:id,source:'Fixture',verification:state==='approved'?{status:'verified'}:null});
  await workspace.set({latestRevisionId:'draft'});
  for(const who of [viewer,verifier,outsider,{...editor,token:{...editor.token,email_verified:false}}])await assert.rejects(remove(who,'draft','draft'),{code:'permission-denied'});
  await assert.rejects(remove(editor,'draft','older'),{code:'aborted'});
  await assert.rejects(remove(editor,'draft',undefined),{code:'aborted'});
  await assert.rejects(remove(editor,'approved','draft'),{code:'failed-precondition'});
  for(const state of ['submitted','published']){await ref('protected').set({state});await assert.rejects(remove(editor,'protected','draft'),{code:'failed-precondition'});}
  await ref('protected').set({state:'changes_requested',verification:{status:'verified'}});await assert.rejects(remove(editor,'protected','draft'),{code:'failed-precondition'});
  await ref('protected').set({state:'draft'});await db.doc(`trails/${trailId}/releases/live`).set({revisionId:'protected',published:true});await assert.rejects(remove(editor,'protected','draft'),{code:'failed-precondition'});
  assert.equal((await remove(editor,'older','draft')).latestRevisionId,'draft','Deleting an older draft preserves the current head');
  assert.equal((await remove(editor,'draft','draft')).latestRevisionId,'approved','Deleting the head skips previously deleted drafts');
  assert.equal((await workspace.get()).data().latestRevisionId,'approved');
  assert.equal((await ref('draft').get()).data().deletedBy,editor.uid);
  assert.equal((await db.doc(`trails/${trailId}`).get()).data().publishedReleaseId,'live');
  await assert.rejects(service.getEraRevision({auth:editor,data:{trailId,revisionId:'draft',payloadOnly:true}}),{code:'not-found'});
  await assert.rejects(remove(editor,'draft','approved'),{code:'not-found'});
  const audit=await db.collection('eraAudit').where('trailId','==',trailId).get();assert.equal(audit.size,2);assert.ok(audit.docs.every(row=>row.data().action==='revision_deleted' && row.data().actorId===editor.uid));
  // Empty workspaces can accept a new draft after their only revision is removed.
  await ref('approved').delete();await ref('protected').delete();await ref('last').set({state:'changes_requested',createdAt:Timestamp.now()});await workspace.set({latestRevisionId:'last'});
  assert.equal((await remove(editor,'last','last')).latestRevisionId,null);
  // An approval completed before the delete transaction must win.
  await ref('race').set({state:'approved',createdAt:Timestamp.now()});await workspace.set({latestRevisionId:'race'});await assert.rejects(remove(editor,'race','race'),{code:'failed-precondition'});
 }finally{await db.recursiveDelete(workspace);await db.recursiveDelete(db.doc(`trails/${trailId}`));await db.doc(`eraOrganisations/${org}`).delete();for(const who of [editor,viewer,verifier])await db.doc(`eraMembers/${who.uid}`).delete();const events=await db.collection('eraAudit').where('trailId','==',trailId).get();await Promise.all(events.docs.map(row=>row.ref.delete()));await deleteApp(app);}
});
