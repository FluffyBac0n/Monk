import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
function load(name, dependencies = {}) {
  const exports = {};
  const source = ts.transpileModule(readFileSync(new URL(`../lib/${name}.ts`, import.meta.url), 'utf8'), {compilerOptions: {module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022}}).outputText;
  vm.runInNewContext(source, {exports, require: name => {if (name in dependencies) return dependencies[name]; throw new Error(name);}});
  return exports;
}
const {auditSearchText, matchesAuditSearch, auditGroup, auditActionLabel, auditSection} = load('audit-search', {'./fuzzy-search': load('fuzzy-search')});
const stamp = new Date(2026, 10, 14, 9, 20, 31);
const event = (action, extra = {}) => ({id: action, action, recordId: 'route-123', actorEmail: 'andreas@example.test', actorName: 'Andréas Michaelides', createdAt: {toDate: () => stamp}, ...extra});
const upload = event('geojson_uploaded'), incident = event('incident_reviewed', {previousStatus: 'new', status: 'resolved', note: 'Fallen sign repaired', ticketReference: 'CY-2026-0001'});
for (const query of ['trail uploads', 'GPX upload', 'GeoJSON', 'import', 'Andreas upload', 'Michaeldies GPX', '14/11/2026 upload', '09:20:31']) assert.equal(matchesAuditSearch(auditSearchText(upload), query), true, query);
for (const query of ['incidents resolved', 'incident repaired', 'CY-2026-0001', 'andreas sign']) assert.equal(matchesAuditSearch(auditSearchText(incident), query), true, query);
for (const query of ['incident', '2027', '09:21:31']) assert.equal(matchesAuditSearch(auditSearchText(upload), query), false, query);
assert.equal(auditActionLabel(incident), 'Resolved');
assert.equal(auditActionLabel(event('incident_reviewed', {previousStatus: 'reviewed', status: 'reviewed'})), 'Updated');
assert.equal(auditGroup(upload), 'uploads');
assert.equal(auditGroup(incident), 'incidents');
assert.equal(auditGroup(event('revision_saved')), 'trails');
assert.equal(matchesAuditSearch(auditSearchText(event('revision_saved')), 'upload'), false, 'A manual draft save is not labelled an upload');
for (const action of ['route_submit', 'revision_verified', 'country_route_verified', 'section_verified']) {
  assert.equal(auditGroup(event(action)), 'verification');
  assert.equal(matchesAuditSearch(auditSearchText(event(action)), 'trail verification'), true);
}
for (const action of ['member_roles_changed', 'incident_access_granted', 'verification_authority_assigned']) assert.equal(auditGroup(event(action)), 'access');
assert.equal(auditActionLabel(event('future_action')), 'future action');
assert.equal(auditGroup(event('future_action')), 'other');

for (const [action, section, label, query] of [
  ['incident_photo_accessed', 'Incidents', 'Photo viewed', 'incident photo viewed'],
  ['revision_saved', 'Trail Data', 'Draft saved', 'trail draft saved'],
  ['geojson_uploaded', 'Trail Data', 'Uploaded', 'trail data uploaded'],
  ['route_submit', 'Trail Data', 'Submitted for verification', 'trail data verification'],
  ['incident_access_granted', 'Access', 'Incident access granted', 'incident access granted'],
  ['future_action', 'Other', 'future action', 'other'],
]) {
  const entry = event(action);
  assert.equal(auditSection(entry), section);
  assert.equal(auditActionLabel(entry), label);
  assert.ok(matchesAuditSearch(auditSearchText(entry), query), query);
}

// Verify that the real listener retains trail isolation and searches beyond the old 100-event cap.
let queryArgs, delivered, failure, stopped = false;
const records = Array.from({length: 151}, (_, i) => event(i === 150 ? 'geojson_uploaded' : 'incident_created', {id: `event-${i}`}));
const firestore = {collection: (_, name) => ({collection: name}), where: (...args) => ({where: args}), orderBy: (...args) => ({orderBy: args}),
  query: (...args) => {queryArgs = args; return args;}, limit: count => {throw new Error(`Unexpected history cap: ${count}`);},
  onSnapshot: (_, receive, fail) => {failure = fail; receive({docs: records.map(row => ({id: row.id, data: () => row}))}); return () => {stopped = true;};}};
const {watchEraAudit} = load('era', {'firebase/functions': {}, 'firebase/firestore': firestore, './firebase': {db: {}}});
const stop = watchEraAudit('cyprus-e4', rows => {delivered = rows;}, () => {});
assert.equal(JSON.stringify(queryArgs), JSON.stringify([{collection: 'eraAudit'}, {where: ['trailId', '==', 'cyprus-e4']}, {orderBy: ['createdAt', 'desc']}]));
assert.equal(delivered.length, 151);
assert.equal(delivered.filter(row => matchesAuditSearch(auditSearchText(row), 'GPX upload'))[0].id, 'event-150');
assert.equal(typeof failure, 'function'); stop(); assert.equal(stopped, true);
console.log('PASS: incident and upload terms, names, timestamps, verification/access groups, unknown actions, full-history search and trail-scoped listener.');
