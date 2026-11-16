import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
import {revisionPayload,validateEraRoute} from '../../functions/src/era-model.js';
function load(path,dependencies={},globals={}) {
  const exports={};
  vm.runInNewContext(ts.transpileModule(readFileSync(new URL(`../${path}`,import.meta.url),'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText,{exports,URL,URLSearchParams,Response,Request,AbortSignal,TextDecoder,...globals,require:id=>{if(id in dependencies)return dependencies[id];throw new Error(id);}});
  return exports;
}
const file=load('lib/era-route-file.ts'),points=load('lib/era-points.ts',{'./era-route-file':file}),source=load('lib/era-route-source.ts',{'./era-route-file':file});
const authority={organisationId:'org',organisationName:'Trail team',country:'Cyprus',scope:'E4'};
const approved={id:'approved',state:'approved',verification:{status:'verified',...authority}};
assert.equal(points.approvedRevision([{id:'draft',state:'draft'},approved],authority).id,'approved');
assert.equal(points.approvedRevision([approved],{...authority,organisationId:'new-authority'}),undefined);
assert.equal(points.approvedRevision([{...approved,verification:null}],authority),undefined);
const segments=[{kind:'main',coordinates:[[33,35],[33.001,35]]},{kind:'main',coordinates:[[34,35],[34.001,35]]}];
const payload=points.pointsPayload({segments,sourceType:'community',source:'OSM',sourceUrl:'https://www.openstreetmap.org/relation/123',attribution:'© OSM contributors',stageDecisions:{},elevationSource:'',changesReviewed:false,relatedRoutesReviewed:false},'E4');
assert.equal(payload.sectionSchema,1);assert.ok(payload.segments.every(s=>s.sectionId==='route'));
const validation=validateEraRoute(revisionPayload(payload));assert.equal(validation.errors.length,0,'Points-only approval does not require stages/elevation or connect disconnected lines');
const changed=points.setRouteSource(payload,{attribution:'Updated licence'});assert.equal(changed.sections[0].attribution,'Updated licence');
const gpx=points.routeGpx(segments,'E4 < & "Cyprus"','© OSM',true);
assert.equal((gpx.match(/<trkseg>/g)||[]).length,2);assert.equal((gpx.match(/<time>/g)||[]).length,4);
assert.match(gpx,/synthetic compatibility placeholders/);assert.match(gpx,/E4 &lt; &amp; &quot;Cyprus&quot;/);assert.ok(!gpx.includes('<ele>'));
assert.ok(!points.routeGpx(segments,'E4','© OSM').includes('<time>'));
assert.equal(source.routeSourceLink('https://www.openstreetmap.org/relation/123').id,'123');
assert.equal(source.routeSourceLink('https://hiking.waymarkedtrails.org/#route?id=123&type=relation').provider,'waymarked');
for(const url of ['http://www.openstreetmap.org/relation/1','https://evil.example/relation/1','https://www.openstreetmap.org.evil.test/relation/1','https://secret@www.openstreetmap.org/relation/1','https://www.openstreetmap.org:444/relation/1','https://www.openstreetmap.org/node/1','file:///etc/passwd'])assert.throws(()=>source.routeSourceLink(url));
const data=[{type:'relation',id:1,members:[{type:'way',ref:10},{type:'way',ref:11,role:'backward'},{type:'way',ref:12}]},{type:'way',id:10,nodes:[1,2]},{type:'way',id:11,nodes:[3,2]},{type:'way',id:12,nodes:[4,5]},...[[1,33],[2,33.001],[3,33.002],[4,34],[5,34.001]].map(([id,lon])=>({type:'node',id,lon,lat:35}))];
const imported=source.osmSegments(data,'relation','1');assert.equal(imported.length,2);assert.equal(imported[0].coordinates.length,3);assert.equal(imported[0].coordinates.at(-1)[0],33.002);
assert.throws(()=>source.osmSegments(data.filter(r=>r.type!=='node'),'relation','1'),/missing points/);
assert.throws(()=>source.osmSegments([{type:'relation',id:1,members:[{type:'relation',ref:1}]}],'relation','1'),/circular/);
const projected=source.waymarkedSegments({main:[{ways:[{geometry:{type:'LineString',coordinates:[[0,0],[111319.49079327357,111325.1428663851]]}}]}]});
assert.ok(Math.abs(projected[0].coordinates[1][0]-1)<1e-9);assert.ok(Math.abs(projected[0].coordinates[1][1]-1)<1e-9);
const stripped=file.parseRouteFile(JSON.stringify({type:'LineString',coordinates:[[33,35,99999],[33.001,35,null]]}),'route.geojson',true);assert.equal(stripped.segments[0].coordinates[0].length,2);
let requests=[];
const api=load('app/api/era-route-import/route.ts',{'@/lib/era-route-source':source},{fetch:async(url,options)=>{requests.push(url);assert.equal(options.redirect,'error');return Response.json({elements:data});}});
const blocked=await api.GET(new Request('https://site.example/api/era-route-import?url=https://evil.test/private'));assert.equal(blocked.status,400);assert.equal(requests.length,0);
const response=await api.GET(new Request('https://site.example/api/era-route-import?url='+encodeURIComponent('https://www.openstreetmap.org/relation/1')));
// A non-hiking relation must be rejected, even if its points are valid.
assert.equal(response.status,400);data[0].tags={route:'hiking',name:'Public route'};
const result=await api.GET(new Request('https://site.example/api/era-route-import?url='+encodeURIComponent('https://www.openstreetmap.org/relation/1')));assert.equal(result.status,200);assert.equal((await result.json()).sourceType,'community');
if(process.argv[2]){const route=JSON.parse(readFileSync(process.argv[2],'utf8'));const imported=source.waymarkedSegments(route.route);const stats=file.routeSummary(imported);console.log(`Live Waymarked fixture: ${imported.length} lines, ${stats.pointCount} points, ${stats.distanceKm.toFixed(1)} km`);const validation=validateEraRoute(revisionPayload(points.pointsPayload({...payload,sectionSchema:undefined,sections:undefined,segments:imported},'Cyprus E4')));assert.equal(validation.errors.length,0,validation.errors.join('\n'));}
console.log('PASS: authority-aware approved versions, stage-free backend validation, GPX escaping/timestamps, disjoint lines, source URL allowlist, OSM ordering, missing nodes, projection and import endpoint.');
