import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
const jsx=(type,props)=>({type,props}),nodes=n=>!n || typeof n!=='object'?[]:Array.isArray(n)?n.flatMap(nodes):[n,...nodes(n.props?.children)];
let map,marker,cursor=0,states=[],effects=[],cleanups=[],changed=false,selection,found=true,destination;
class FakeMap {
  constructor(){map=this;this.events={};this.sources={};this.layers={};}
  addControl(){} on(name,fn){this.events[name]=fn;} addSource(id){this.sources[id]={setData:data=>{this.sources[id].data=data;}};} addLayer(layer){this.layers[layer.id]=layer;} getSource(id){return this.sources[id];}
  setPaintProperty(){} setLayoutProperty(){} fitBounds(){} easeTo(){} remove(){} project(p){return {x:p[0],y:p[1]};} getContainer(){return {getBoundingClientRect:()=>({width:1000,height:600})};}
  queryRenderedFeatures(){return found?[{properties:{segment:0,point:9999}}]:[];}
}
class FakeMarker {
  constructor(options){marker=this;this.options=options;this.element=options.element || {classList:{add(){},toggle(){}},setAttribute(){}};}
  getElement(){return this.element;} on(){} setLngLat(point){this.point=point;return this;} setDraggable(){return this;} addTo(){return this;} remove(){}
}
const density={};vm.runInNewContext(ts.transpileModule(readFileSync(new URL('../lib/era-point-density.ts',import.meta.url),'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText,{exports:density});
const exports={};
const react={useState:initial=>{const i=cursor++;if(!(i in states))states[i]=initial;return [states[i],value=>{const next=typeof value==='function'?value(states[i]):value;if(!Object.is(next,states[i]))changed=true;states[i]=next;}];},useRef:initial=>{const i=cursor++;return states[i] ||= {current:initial};},useMemo:fn=>fn(),useEffect:(fn,deps)=>{const i=cursor++,old=states[i];if(!old || deps.some((v,j)=>!Object.is(v,old[j]))){states[i]=deps;effects.push(fn);}}};
vm.runInNewContext(ts.transpileModule(readFileSync(new URL('../components/EraRouteMap.tsx',import.meta.url),'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText,{exports,setTimeout,clearTimeout,document:{createElement:()=>({classList:{add(){},toggle(){}},setAttribute(){}})},require:id=>({'react':react,'react/jsx-runtime':{jsx,jsxs:jsx},'@/components/FitTrailButton':{FitTrailButton:'fit'},'@/lib/report-map-runtime':{preloadReportMap:async()=>({gl:{Map:FakeMap,Marker:FakeMarker,NavigationControl:class{}},accessToken:'pk.test-only'})},'@/lib/era-point-density':density,'@/lib/trail-route':{loadTrailRoute:()=>{throw new Error('Reference was already provided');}},'mapbox-gl/dist/mapbox-gl.css':{}}[id])});
let props={trailId:'cyprus',segments:[{kind:'main',coordinates:Array.from({length:12001},(_,i)=>[33+i*0.00001,35])}],referenceSegments:[],links:[],segmentIndex:0,pointIndex:-1,onPoint:p=>destination=p,onSelect:(...value)=>selection=value,editable:false,editing:true,draggable:true,current:true};
function render(){let count=0;do{changed=false;cursor=0;effects=[];const tree=exports.EraRouteMap(props);for(const node of nodes(tree))if(node.props?.ref)node.props.ref.current={};for(const effect of effects){const cleanup=effect();if(cleanup)cleanups.push(cleanup);}if(++count>10)throw new Error('Unstable render');}while(changed);}
render();await new Promise(resolve=>setImmediate(resolve));map.events.load();render();
assert.equal(map.layers['route-points'].minzoom,undefined,'GPX points are available at the initial trail zoom');
assert.equal(map.sources.points.data.features.length,12001,'Display every GPX point, including those previously dropped by sampling');
assert.equal(marker.options.element.className,'era-selected-point','Restore the blue circular handle');
const features=map.sources.points.data.features;const counts=[6,10,14,19].map(zoom=>features.filter(f=>f.properties.minZoom<=zoom).length);assert.ok(counts[0]<counts[1] && counts[1]<counts[2] && counts[2]<counts[3]);assert.equal(counts[3],12001);assert.ok(counts[0]<100,'Keep the zoomed-out map quiet');assert.ok(map.layers['route-points'].filter,'Display density is filtered by map zoom');
map.events.click({point:{x:33,y:35}});assert.equal(selection[1],9999,'Any displayed point remains selectable');
props={...props,pointIndex:9999};render();assert.equal(marker.point[0],props.segments[0].coordinates[9999][0]);
props={...props,editable:true};render();found=false;map.events.click({point:{x:900,y:500},lngLat:{lng:33.2,lat:35.1}});assert.equal(destination[0],33.2,'An empty-map click uses the same reroute handler');found=true;
props={...props,comparison:{added:[[[33,35],[33.1,35.1]]],removed:[[[33,35],[33.1,35]]],distanceDeltaKm:1}};render();assert.equal(map.sources.changed.data.features.length,1);assert.equal(map.sources.removed.data.features.length,1);
props={...props,comparison:undefined};render();assert.equal(map.sources.changed.data.features.length,0);
const proposal=[[33,35],[33.001,35.001],[33.002,35]];props={...props,proposalCoordinates:proposal,selectionPin:proposal[1]};render();
assert.equal(map.sources.proposal.data.features[0].geometry.coordinates,proposal);assert.equal(map.sources.rejoin.data.features.length,2);assert.equal(marker.point[1],35.001);
assert.equal(map.sources.draft.data.features[0].geometry.coordinates.length,12001,'Preview does not replace the working geometry');
props={...props,editing:false,proposalCoordinates:undefined,selectionPin:undefined};render();assert.equal(map.sources.points.data.features.length,0);assert.equal(map.sources.proposal.data.features.length,0);
for(const cleanup of cleanups)cleanup();
console.log('PASS: progressive GPX point density, complete underlying geometry, selection, blue circular handle, separate walking preview/rejoin markers and view-mode cleanup.');
