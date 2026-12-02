import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const jsx=(type,props)=>({type,props}),text=n=>n==null || typeof n==='boolean'?'':typeof n!=='object'?String(n):Array.isArray(n)?n.map(text).join(' '):text(n.props?.children);
const nodes=n=>!n || typeof n!=='object'?[]:Array.isArray(n)?n.flatMap(nodes):[n,...nodes(n.props?.leading),...nodes(n.props?.children)];
function module(path,dependencies,globals={}) {const exports={};vm.runInNewContext(ts.transpileModule(readFileSync(new URL(`../${path}`,import.meta.url),'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText,{exports,URL,Blob,AbortSignal,...globals,require:id=>dependencies[id]});return exports;}
const file=module('lib/era-route-file.ts',{}),points=module('lib/era-points.ts',{'./era-route-file':file});
const authority={organisationId:'org',organisationName:'Trail team',country:'Cyprus',scope:'E4'};
const original=points.pointsPayload({segments:[{kind:'main',coordinates:[[33,35],[33.001,35],[33.002,35],[33.003,35],[33.004,35]]}],sourceType:'community',source:'OSM',sourceUrl:'',attribution:'© OSM',elevationSource:'',stageDecisions:{},changesReviewed:false,relatedRoutesReviewed:false},'Cyprus E4');
const approved={id:'approved',state:'approved',verification:{status:'verified',...authority},errors:[],createdAt:{toDate:()=>new Date('2026-11-15T10:00:00Z')}};
function harness({roles=['editor','verifier'],rows=[approved],payload=original,payloadFor,deleteError}={}) {
  let cursor=0,states=[],effects=[],receive,root,tree,changed=false;const calls=[];
  const react={useState:initial=>{const i=cursor++;if(!(i in states))states[i]=typeof initial==='function'?initial():initial;return [states[i],value=>{const next=typeof value==='function'?value(states[i]):value;if(!Object.is(next,states[i]))changed=true;states[i]=next;}];},useRef:initial=>{const i=cursor++;return states[i] ||= {current:initial};},useMemo:fn=>fn(),useEffect:(fn,deps)=>{const i=cursor++,old=states[i];if(!old || deps.some((v,j)=>!Object.is(v,old[j]))){states[i]=deps;effects.push(fn);}}};
  const dependencies={'react':react,'react/jsx-runtime':{jsx,jsxs:jsx},'firebase/firestore':{doc:()=>({}),onSnapshot:(_,next)=>{root=next;return()=>{};}},'@/lib/firebase':{db:{}},'./EraRouteMap':{EraRouteMap:'map'},'./EraPointSelect':{EraPointSelect:'pointSelect'},'./EraTrailVersions':{EraTrailVersions:'versions'},'./EraRouteNextSteps':{EraRouteNextSteps:'nextSteps'},'@/lib/era-revision-cache':{loadEraRevisionPayload:async(trailId,revisionId)=>{calls.push({name:'getEraRevision',args:{trailId,revisionId,payloadOnly:true}});return payloadFor?payloadFor(revisionId):payload;}},'./ReportSelect':{ReportSelect:'select'},'./EraPointsDialog':{EraPointsApproval:'approval',EraPointsDialog:'dialog'},'@/lib/era-current-route':{loadCurrentEraRoute:async()=>({payload,releaseId:null})},'@/lib/era-route-file':file,'@/lib/era-points':points,'@/lib/report-map-runtime':{preloadReportMap:async()=>({accessToken:'pk.test-only'})},'@/lib/era-walking-route':{walkingAnchors:()=>({start:1,end:3,waypoints:[[33.001,35],[33.002,35.0001],[33.003,35]]}),routeWalkingDetour:async()=>({start:1,end:3,coordinates:[[33.001,35],[33.0015,35.0001],[33.002,35.0001],[33.003,35]],via:[33.002,35.0001],distance:200}),applyWalkingSection:(segments,index,section)=>segments.map((s,i)=>i===index?{...s,coordinates:[s.coordinates[0],...section.coordinates,s.coordinates.at(-1)]}:s)},'@/lib/era':{sourceLabels:{community:'Community / open data'},watchRevisions:(_,next)=>{receive=next;return()=>{};},eraCall:async(name,args)=>{calls.push({name,args});if(name==='getEraRevision')return {payload};if(name==='transitionEraRevision' && args.action==='delete'){if(deleteError)throw deleteError;rows=rows.filter(row=>row.id!==args.revisionId);receive(rows);return {deleted:true,latestRevisionId:rows[0]?.id || null};}if(name==='saveEraRevision'){const row={...approved,id:'draft-new',state:'draft',verification:null};receive([row,...rows]);return {revisionId:row.id};}return {};}}};
  const component=module('components/EraRouteEditor.tsx',dependencies,{AbortController,setTimeout,clearTimeout,window:{addEventListener(){},removeEventListener(){},confirm:()=>true}}).EraRouteEditor;
  const render=()=>{let count=0;do{changed=false;effects=[];cursor=0;tree=component({trail:{id:'cyprus',name:'Cyprus E4',roles,verificationAuthority:authority,publishedReleaseId:null},user:{uid:'tester'}});for(const effect of effects)effect();if(++count>10)throw new Error('Unstable render');}while(changed);return tree;};
  const start=async()=>{render();receive(rows);root({data:()=>({publishedReleaseId:null})});await tick();render();};
  const button=label=>nodes(tree).find(n=>n.type==='button' && (text(n).trim()===label || n.props['aria-label']===label)) || (()=>{const next=nodes(tree).find(n=>n.type==='nextSteps'),action=next?.props.actions.find(a=>a.button===label);return action?{props:{onClick:action.run,disabled:next.props.busy}}:undefined;})();
  const node=type=>nodes(tree).find(n=>n.type===type);
  return {render,start,button,node,calls,get tree(){return tree;},receive:value=>{rows=value;receive(value);}};
}
const editor=harness();await editor.start();
assert.equal(editor.node('versions').props.selected,'current','Initial view uses the published geometry even when a newer approved version exists');assert.equal(editor.node('versions').props.current.state,'published');assert.ok(!editor.node('versions').props.leading,'Untouched published route has no redundant workflow');editor.node('versions').props.onChoose('approved');await tick();editor.render();
assert.equal(editor.calls.filter(c=>c.name==='getEraRevision').length,1,'Geometry request is deduplicated');
assert.equal(editor.calls.find(c=>c.name==='getEraRevision').args.payloadOnly,true,'Viewing skips stage/elevation review');
for(const absent of ['Elevation','Stages','Publish to app'])assert.ok(!text(editor.tree).includes(absent));
assert.equal(editor.button('Export to OSM').props.disabled,false);assert.ok(!editor.node('versions').props.leading,'Next Steps has been removed');assert.ok(!nodes(editor.tree).some(n=>n.type==='details'),'Route Source has been removed');
editor.button('Edit points').props.onClick();editor.render();assert.equal(editor.node('map').props.pointIndex,-1);editor.node('map').props.onSelect(0,2);editor.render();assert.equal(editor.node('map').props.editable,true,'Selecting a point enables click-to-reroute without a second tool');assert.equal(editor.node('map').props.draggable,true);assert.ok(!editor.button('Route via point'));assert.ok(editor.button('Save Draft').props.disabled);assert.ok(!nodes(editor.tree).some(n=>n.props?.label==='Compare with'));editor.node('map').props.onMove([33.002,35.0001]);await tick();editor.render();assert.equal(editor.node('map').props.segments[0].coordinates.length,5,'Drag only previews; original remains unchanged');assert.ok(editor.node('map').props.proposalCoordinates);assert.ok(editor.button('Apply section'));assert.equal(editor.button('Save Draft').props.disabled,true);editor.button('Apply section').props.onClick();editor.render();
assert.equal(editor.tree.props['data-era-dirty'],'true');assert.equal(editor.button('Export to OSM').props.disabled,true,'Edited geometry cannot be exported as approved');
assert.equal(editor.node('map').props.segments[0].coordinates[2][1],35.0001);assert.equal(editor.button('Save Draft').props.disabled,false);
editor.button('Undo').props.onClick();editor.render();assert.equal(editor.node('map').props.pointIndex,2,'Undo restores the selected GPX point');assert.equal(editor.node('map').props.segments[0].coordinates.length,5);editor.button('Redo').props.onClick();editor.render();assert.equal(editor.node('map').props.pointIndex,1,'Redo restores the detour selection');
await editor.button('Save Draft').props.onClick();await tick();editor.render();
nodes(editor.tree).find(n=>n.type==='input' && n.props.placeholder==='e.g. Northern section update').props.onChange({target:{value:'North reroute'}});editor.render();await nodes(editor.node('dialog')).find(n=>n.type==='button' && text(n)==='Save Draft').props.onClick();await tick();editor.render();
const saved=editor.calls.find(c=>c.name==='saveEraRevision').args;assert.equal(saved.versionName,'North reroute');assert.equal(saved.sectionSchema,1);assert.equal(saved.expectedRevisionId,'approved');assert.equal(saved.expectedReleaseId,null);assert.equal(saved.segments[0].coordinates[2][1],35.0001);assert.ok(!editor.node('approval'),'Saving leaves review as a separate action');assert.ok(!editor.button('Review').props.disabled);editor.button('Review').props.onClick();editor.render();assert.ok(editor.node('approval'));assert.equal(editor.node('approval').props.canVerify,true);assert.ok(editor.node('approval').props.children);
assert.ok(editor.button('Review'));assert.equal(editor.tree.props['data-era-dirty'],'false');
editor.receive([{...approved,id:'other-draft',state:'draft'},...[]]);editor.render();assert.ok(editor.button('Review').props.disabled,'Concurrent new revision prevents approval of older selected version');assert.ok(editor.button('Load latest'));
const submitter=harness({roles:['editor'],rows:[{...approved,id:'draft',state:'draft',verification:null}]});await submitter.start();
submitter.node('versions').props.onChoose('draft');await tick();submitter.render();assert.ok(submitter.button('Review'));submitter.button('Review').props.onClick();submitter.render();assert.equal(submitter.node('approval').props.canVerify,false);assert.ok(!submitter.button('Export to OSM'));
const viewer=harness({roles:['viewer']});await viewer.start();assert.ok(!viewer.button('Edit points'));assert.ok(!viewer.button('Import version'));assert.ok(!viewer.button('Review'));
assert.ok(!viewer.button('Delete draft'));assert.ok(!harness().button('Delete draft'));
const deleting=harness({rows:[{...approved,id:'draft-delete',state:'draft',verification:null},approved]});await deleting.start();
assert.ok(!deleting.button('Delete draft'),'Approved trail cannot be deleted');
deleting.node('versions').props.onChoose('draft-delete');await tick();deleting.render();
deleting.node('versions').props.onDelete('draft-delete');deleting.render();assert.equal(deleting.node('dialog').props.title,'Delete draft?');assert.equal(deleting.calls.filter(c=>c.args?.action==='delete').length,0,'Opening confirmation does not delete');
deleting.button('Cancel').props.onClick();deleting.render();assert.equal(deleting.node('dialog'),undefined);
deleting.node('versions').props.onDelete('draft-delete');deleting.render();await deleting.button('Delete draft').props.onClick();await tick();deleting.render();
const deletion=deleting.calls.find(c=>c.args?.action==='delete');assert.equal(deletion.args.revisionId,'draft-delete');assert.equal(deletion.args.expectedRevisionId,'draft-delete');assert.equal(deleting.node('versions').props.selected,'current');assert.ok(!text(deleting.tree).includes('Draft deleted.'));
// Deleting another draft preserves the selected map version.
const otherDeletion=harness({rows:[{...approved,id:'head',state:'draft',verification:null},{...approved,id:'old',state:'draft',verification:null},approved]});await otherDeletion.start();
otherDeletion.node('versions').props.onDelete('old');otherDeletion.render();await otherDeletion.button('Delete draft').props.onClick();await tick();otherDeletion.render();assert.equal(otherDeletion.node('versions').props.selected,'current');assert.equal(otherDeletion.calls.find(c=>c.args?.action==='delete').args.revisionId,'old');
assert.equal(otherDeletion.node('versions').props.canDelete(approved),false);
// Import classification is provided before loading the new version.
otherDeletion.node('versions').props.onImport();otherDeletion.render();assert.ok(nodes(otherDeletion.tree).some(n=>n.type==='select' && n.props.label==='Source type'));assert.ok(!text(otherDeletion.tree).includes('New version loaded.'));
// Undo/redo retains a selected point on another segment too.
const multi=harness({payload:{...original,segments:[original.segments[0],original.segments[0]]}});await multi.start();multi.button('Edit points').props.onClick();multi.render();multi.node('pointSelect').props.onChange(8);multi.render();assert.equal(multi.node('map').props.segmentIndex,1);assert.equal(multi.node('map').props.pointIndex,3);assert.equal(multi.node('pointSelect').props.value,8);multi.button('Delete point').props.onClick();multi.render();multi.button('Undo').props.onClick();multi.render();assert.equal(multi.node('map').props.segmentIndex,1);assert.equal(multi.node('map').props.pointIndex,3);assert.equal(multi.node('map').props.segments[1].coordinates.length,5,'Undo restores the deleted point');multi.button('Redo').props.onClick();multi.render();assert.equal(multi.node('map').props.segmentIndex,1);assert.equal(multi.node('map').props.pointIndex,2);
// Legacy routes can supply missing source classification before review.
const legacy=harness({payload:{...original,sourceType:'unknown',sections:undefined,sectionSchema:undefined}});await legacy.start();legacy.button('Edit points').props.onClick();legacy.render();legacy.node('map').props.onSelect(0,2);legacy.render();legacy.button('Delete point').props.onClick();legacy.render();await legacy.button('Save Draft').props.onClick();legacy.render();assert.equal(legacy.node('dialog').props.title,'Save Draft');assert.ok(!legacy.calls.some(c=>c.name==='saveEraRevision'));
// Approval enables OSM export; a further edit disables it again.
const exportFlow=harness({rows:[{...approved,id:'draft',state:'draft',verification:null}]});await exportFlow.start();exportFlow.node('versions').props.onChoose('draft');await tick();exportFlow.render();assert.equal(exportFlow.button('Export to OSM').props.disabled,true);exportFlow.receive([{...approved,id:'draft'}]);exportFlow.render();assert.equal(exportFlow.button('Export to OSM').props.disabled,false);assert.equal(exportFlow.button('Review').props.disabled,true);exportFlow.button('Edit points').props.onClick();exportFlow.render();exportFlow.node('map').props.onSelect(0,2);exportFlow.render();exportFlow.button('Delete point').props.onClick();exportFlow.render();assert.equal(exportFlow.button('Export to OSM').props.disabled,true);assert.equal(exportFlow.button('Save Draft').props.disabled,false);assert.ok(!exportFlow.button('Review'));
// Discard restores the published geometry and clears the working selection.
const draft={...approved,id:'saved-draft',state:'draft',verification:null};
const sibling={...draft,id:'sibling'};
async function editAndDiscard(candidate,selection) {
  await candidate.start();
  candidate.node('versions').props.onChoose(selection);
  await tick();candidate.render();
  candidate.button('Edit points').props.onClick();candidate.render();
  candidate.node('map').props.onSelect(0,2);candidate.render();
  candidate.button('Delete point').props.onClick();candidate.render();
  candidate.button('Discard').props.onClick();candidate.render();
}
for(const selection of ['approved',draft.id]) {
  const candidate=harness({rows:[draft,sibling,approved]});
  await editAndDiscard(candidate,selection);
  assert.equal(candidate.node('dialog').props.title,'Discard draft?');
  candidate.button('Cancel').props.onClick();candidate.render();
  assert.equal(candidate.node('map').props.segments[0].coordinates.length,4);
  assert.equal(candidate.calls.filter(call=>call.args?.action==='delete').length,0);
  candidate.button('Discard').props.onClick();candidate.render();
  candidate.button('Discard draft').props.onClick();await tick();candidate.render();
  assert.equal(candidate.node('versions').props.selected,'current');
  assert.equal(candidate.node('map').props.segments,original.segments);
  assert.equal(candidate.node('map').props.editing,false);
  assert.equal(candidate.button('Discard'),undefined);
  assert.deepEqual(candidate.calls.filter(call=>call.args?.action==='delete').map(call=>call.args.revisionId),selection===draft.id?[draft.id]:[]);
  assert.ok(candidate.node('versions').props.rows.some(row=>row.id===sibling.id));
}
const failed=harness({rows:[draft,approved],deleteError:new Error('Deletion failed')});
await editAndDiscard(failed,draft.id);
failed.button('Discard draft').props.onClick();await tick();failed.render();
assert.equal(failed.node('versions').props.selected,'working');
assert.equal(failed.node('map').props.segments[0].coordinates.length,4);
assert.ok(failed.node('dialog'));
assert.equal(failed.button('Discard draft').props.disabled,false);
assert.ok(!viewer.button('Discard'));
// Approval must collect every ERA criterion; no implicit attestation.
let state=[],index=0;
const dialog=module('components/EraPointsDialog.tsx',{'react':{useState:v=>{const i=index++;if(!(i in state))state[i]=v;return [state[i],v=>state[i]=typeof v==='function'?v(state[i]):v];}},'react/jsx-runtime':{jsx,jsxs:jsx}});
let action;
const review=()=>{index=0;return dialog.EraPointsApproval({revision:{...approved,state:'draft'},authority,canVerify:true,busy:false,error:'',onClose(){},onAction:(...args)=>{action=args;}});};
let tree=review();assert.ok(text(tree).includes('Review Notes (optional)'));assert.ok(!text(tree).includes('Organisation verification'));assert.equal(nodes(tree).find(n=>n.type==='button' && text(n)==='Approve trail').props.disabled,true);
for(const checkbox of nodes(tree).filter(n=>n.type==='input' && n.props.type==='checkbox'))checkbox.props.onChange({target:{checked:true}});
tree=review();const approve=nodes(tree).find(n=>n.type==='button' && text(n)==='Approve trail');assert.equal(approve.props.disabled,false);approve.props.onClick();assert.equal(action[0],'approve');assert.equal(Object.keys(action[2].criteria).length,8);
console.log('PASS: approved default, payload-only load, walking preview/application, separate Save Draft/Review actions and approval-gated export, stale guards, role-specific actions, no stages/elevation, and explicit eight-criterion approval.');
