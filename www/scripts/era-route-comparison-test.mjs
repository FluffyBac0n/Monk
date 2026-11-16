import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
function load(name,deps={}){const exports={};vm.runInNewContext(ts.transpileModule(readFileSync(new URL(`../lib/${name}.ts`,import.meta.url),'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText,{exports,require:id=>deps[id]});return exports;}
const {compareRoutes}=load('era-route-comparison',{'./era-route-file':load('era-route-file')});
const base=[{kind:'main',coordinates:[[33,35],[33.01,35],[33.02,35],[33.03,35]]},{kind:'main',coordinates:[[34,35],[34.1,35]]}];
let result=compareRoutes(base,base);assert.equal(result.added.length,0);assert.equal(result.removed.length,0);assert.equal(result.distanceDeltaKm,0);
const changed=[{...base[0],coordinates:[[33,35],[33.01,35],[33.015,35.01],[33.02,35],[33.03,35]]},base[1]];
result=compareRoutes(changed,base);assert.equal(result.added.length,1);assert.equal(result.removed.length,1);assert.equal(result.added[0].length,3);assert.equal(result.removed[0].length,2);assert.ok(result.distanceDeltaKm>0);assert.equal(result.added[0][0],base[0].coordinates[1]===changed[0].coordinates[1]?base[0].coordinates[1]:changed[0].coordinates[1]);
const removed=compareRoutes([base[0]],base);assert.equal(removed.added.length,0);assert.equal(removed.removed.length,1);assert.ok(removed.distanceDeltaKm<0);
const reverse=compareRoutes(base.map(s=>({...s,coordinates:[...s.coordinates].reverse().map(p=>[...p,100])})),base);assert.equal(reverse.added.length,0,'Direction and altitude do not create false GPX path differences');
assert.equal(base[0].coordinates.length,4,'Comparison never edits the approved route');
console.log('PASS: unchanged geometry, changed spans, disconnected lines, distance differences, direction/elevation independence and immutable comparison.');
