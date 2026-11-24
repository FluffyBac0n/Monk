import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {FieldValue, GeoPoint, Timestamp, getFirestore} from 'firebase-admin/firestore';
import {getStorage} from 'firebase-admin/storage';
import {onCall, onRequest, HttpsError} from 'firebase-functions/v2/https';
import {defineSecret, defineString} from 'firebase-functions/params';
import {createCommerceService} from './commerce-service.js';
import {onSchedule} from 'firebase-functions/v2/scheduler';
import {createHash} from 'node:crypto';
import sharp from 'sharp';
import {requireId, validateReport, validateReview, validatePhotoChecksums, officialTrailIssue} from './report-model.js';
import {createIncidentReferences} from './incident-references.js';
import {createEraService} from './era-service.js';

initializeApp();
const db = getFirestore();
const bucket = getStorage().bucket();
// Production always requires verified app attestation. Local emulators cannot
// obtain real device attestations and never connect to production resources.
// Firebase clients carry Firebase Auth and App Check tokens, not Cloud IAM
// invoker tokens. Allow transport access; every callable still verifies both
// tokens and applies its report ownership/trail membership checks below.
const options = {region: 'europe-west1', invoker: 'public', memory: '512MiB', maxInstances: 5, concurrency: 2, timeoutSeconds: 120,
  enforceAppCheck: process.env.FUNCTIONS_EMULATOR !== 'true'};
const callable = (handler) => onCall(options, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in before continuing.');
  try { return await handler(request); }
  catch (error) {
    if (error instanceof HttpsError) throw error;
    // Never return storage URLs, credentials, or internal errors to a client.
    console.error('Trail report operation failed', {code: error.code || 'internal', name: error.name});
    throw new HttpsError('internal', 'The request could not be completed. Please retry.');
  }
});
const era = createEraService({db,bucket,authService:getAuth()});
const revenueCatKey = defineSecret('REVENUECAT_SECRET_API_KEY');
const revenueCatWebhookSecret = defineSecret('REVENUECAT_WEBHOOK_SECRET');
const revenueCatAppIds = defineString('REVENUECAT_APP_IDS', {default: ''});
const commerce = createCommerceService({db, authService: getAuth(),
  apiKey: () => revenueCatKey.value(), webhookSecret: () => revenueCatWebhookSecret.value(),
  appIds: () => revenueCatAppIds.value().split(',').map(id => id.trim()).filter(Boolean)});
export const registerCommerceCustomer = onCall({...options, secrets: [revenueCatKey]}, commerce.register);
export const deleteCommerceAccount = onCall({...options, secrets: [revenueCatKey]}, commerce.deleteAccount);
export const revenueCatWebhook = onRequest({region: 'europe-west1', invoker: 'public',
  maxInstances: 5, timeoutSeconds: 120, secrets: [revenueCatKey, revenueCatWebhookSecret]}, commerce.webhook);
export const retryCommerceJobs = onSchedule({region: 'europe-west1', schedule: 'every 15 minutes',
  timeoutSeconds: 540, maxInstances: 1, secrets: [revenueCatKey]}, commerce.retry);
export const ensureIncidentReferences = callable(createIncidentReferences({db, permission:era.permission}));
export const searchEraAudit = callable(era.searchEraAudit);
export const exportEraVerifiedRoute = callable(era.exportEraVerifiedRoute);
export const getEraAccess = callable(era.getEraAccess);
export const configureEraOrganisation = callable(era.configureEraOrganisation);
export const setEraTrailAuthority = callable(era.setEraTrailAuthority);
export const setEraMember = callable(era.setEraMember);
export const saveEraRevision = callable(era.saveEraRevision);
export const getEraRevisionAuthors = callable(era.getEraRevisionAuthors);
export const getEraRevision = callable(era.getEraRevision);
export const transitionEraRevision = callable(era.transitionEraRevision);
export const rollbackEraRelease = callable(era.rollbackEraRelease);
export const createEraIncident = callable(era.createEraIncident);
function validate(fn) { try { return fn(); } catch (e) { throw new HttpsError('invalid-argument', e.message); } }
async function access(auth) {
  const verified = auth.token.email_verified === true;
  if (!verified) return {verified: false, admin: false, trailIds: []};
  const [admin, member] = await Promise.all([db.doc(`admins/${auth.uid}`).get(), db.doc(`trailReportAccess/${auth.uid}`).get()]);
  return {verified, admin: auth.token.admin === true || admin.exists, trailIds: member.data()?.trailIds || []};
}
async function assertAdmin(auth) {
  if (!(await access(auth)).admin) throw new HttpsError('permission-denied', 'Administrator access is required.');
}
async function readableReport(request) {
  const reportId = validate(() => requireId(request.data.reportId));
  const snapshot = await db.doc(`trailReports/${reportId}`).get();
  if (!snapshot.exists) throw new HttpsError('permission-denied', 'You cannot access this report.');
  await db.runTransaction(tx=>era.permission(tx,request.auth,snapshot.data().trailId,['incident_manager']));
  return snapshot;
}

export const beginTrailReport = callable(async ({auth, data}) => {
  const reportId = validate(() => requireId(data.reportId));
  const body = validate(() => validateReport(data));
  const trail = await db.doc(`trails/${body.trailId}`).get();
  if (!trail.exists) throw new HttpsError('invalid-argument', 'This trail is unavailable.');
  if (body.routeReleaseId && !(await db.doc(`trails/${body.trailId}/releases/${body.routeReleaseId}`).get()).data()?.published) throw new HttpsError('invalid-argument','Unknown published trail release.');
  const stagePrefix=body.routeReleaseId ? `trails/${body.trailId}/releases/${body.routeReleaseId}` : `trails/${body.trailId}`;
  if (body.stageId && !(await db.doc(`${stagePrefix}/stages/${body.stageId}`).get()).exists) body.stageId = null;
  const fingerprint = createHash('sha256').update(JSON.stringify(body)).digest('hex');
  const report = db.doc(`trailReports/${reportId}`);
  const day = new Date().toISOString().slice(0, 10);
  const userQuota = db.doc(`trailReportQuotas/${auth.uid}_${day}`);
  const globalQuota = db.doc(`trailReportQuotas/global_${day}`);
  return db.runTransaction(async (tx) => {
    const [existing, own, global] = await tx.getAll(report, userQuota, globalQuota);
    if (existing.exists) {
      if (existing.data().reporterUid !== auth.uid || existing.data().fingerprint !== fingerprint) throw new HttpsError('already-exists', 'This submission identifier is already in use.');
      return {reportId, received: existing.data().uploadState === 'complete'};
    }
    if ((own.data()?.count || 0) >= 10 || (global.data()?.count || 0) >= 1000) throw new HttpsError('resource-exhausted', 'The daily report limit has been reached. Please try tomorrow.');
    const expiresAt = Timestamp.fromMillis(Date.now() + 3 * 86400000);
    for (const [ref, snap] of [[userQuota, own], [globalQuota, global]]) tx.set(ref, {count: (snap.data()?.count || 0) + 1, expiresAt});
    tx.create(report, {...body, location: new GeoPoint(body.latitude, body.longitude), reporterUid: auth.uid,origin:'hiker',routeReleaseId:body.routeReleaseId || trail.data().publishedReleaseId || null,
      fingerprint, uploadState: 'uploading', status: 'new', priority: 'normal', photos: [],
      createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), receivedAt: null,
      authority: '', forwardingReference: '', duplicateOf: null});
    return {reportId, received: false};
  });
});

export const finalizeTrailReport = callable(async ({auth, data}) => {
  const reportId = validate(() => requireId(data.reportId));
  const ref = db.doc(`trailReports/${reportId}`);
  const snap = await ref.get();
  if (!snap.exists || snap.data().reporterUid !== auth.uid) throw new HttpsError('permission-denied', 'You cannot submit this report.');
  const report = snap.data();
  if (report.uploadState === 'complete') return {reportId, received: true};
  if (report.uploadState !== 'uploading') throw new HttpsError('failed-precondition', 'This draft expired. Create a new report.');
  const checksums = validate(() => validatePhotoChecksums(data.photoChecksums, report.photoIds));
  const photos = [];
  for (const id of report.photoIds) {
    const source = bucket.file(`trail-report-uploads/${auth.uid}/${reportId}/${id}/photo.jpg`);
    const [exists] = await source.exists();
    if (!exists) throw new HttpsError('failed-precondition', 'Some photos have not finished uploading.');
    const [meta] = await source.getMetadata();
    if (Number(meta.size) > 2 * 1024 * 1024) throw new HttpsError('invalid-argument', 'Photo is too large.');
    const [bytes] = await bucket.file(source.name, {generation: meta.generation}).download();
    const expected = checksums?.get(id);
    if (expected && (bytes.length !== expected.byteLength
      || (expected.md5Hash && createHash('md5').update(bytes).digest('base64') !== expected.md5Hash)
      || (expected.sha256Hash && createHash('sha256').update(bytes).digest('hex') !== expected.sha256Hash))) {
      // Keep originals on the device and the report pending. Only the owning
      // reporter's mismatched staging generation is removed for a clean retry.
      // Storage rules still deny client overwrite/delete, including on retries.
      await source.delete({ifGenerationMatch: meta.generation, ignoreNotFound: true});
      throw new HttpsError('failed-precondition', 'A photo failed its integrity check. Your report and photos are saved; retry the upload.');
    }
    let full, thumb;
    try {
      const image = sharp(bytes, {limitInputPixels: 24_000_000, animated: false}).rotate();
      const metadata = await image.metadata();
      if (!['jpeg', 'png', 'webp'].includes(metadata.format)) throw new Error('Invalid image');
      full = await image.clone().resize({width: 1800, height: 1800, fit: 'inside', withoutEnlargement: true}).jpeg({quality: 80}).toBuffer();
      thumb = await image.clone().resize({width: 360, height: 360, fit: 'inside', withoutEnlargement: true}).jpeg({quality: 70}).toBuffer();
    } catch { throw new HttpsError('invalid-argument', 'A photo cannot be read. Please replace it.'); }
    const path = `trail-report-media/${reportId}/${id}.jpg`;
    const thumbnailPath = `trail-report-media/${reportId}/${id}-thumb.jpg`;
    await Promise.all([[path, full], [thumbnailPath, thumb]].map(([name, buffer]) => bucket.file(name).save(buffer, {
      resumable: false, metadata: {contentType: 'image/jpeg', cacheControl: 'private, no-store'},
    })));
    photos.push({id, path, thumbnailPath, bytes: full.length});
  }
  await db.runTransaction(async (tx) => {
    const latest = await tx.get(ref);
    if (latest.data()?.uploadState === 'complete') return;
    if (latest.data()?.uploadState !== 'uploading') throw new HttpsError('failed-precondition', 'This draft expired.');
    tx.update(ref, {photos, uploadState: 'complete', receivedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp()});
    tx.create(ref.collection('events').doc('submitted'), {action: 'submitted', actorId: auth.uid, createdAt: FieldValue.serverTimestamp()});
    era.audit(tx,auth,report.trailId,'incident_received',reportId);
  });
  await bucket.deleteFiles({prefix: `trail-report-uploads/${auth.uid}/${reportId}/`}).catch(() => {});
  return {reportId, received: true};
});

export const trailReportReceipt = callable(async ({auth, data}) => {
  const id = validate(() => requireId(data.reportId));
  const report = await db.doc(`trailReports/${id}`).get();
  if (!report.exists || report.data().reporterUid !== auth.uid) throw new HttpsError('permission-denied', 'Receipt unavailable.');
  // Only a receipt, never report content or internal notes, is returned to hikers.
  return {reportId: id, received: report.data().uploadState === 'complete', status: report.data().uploadState === 'complete' ? report.data().status : 'uploading'};
});

export const trailReportPhoto = callable(async (request) => {
  const snap = await readableReport(request);
  const photoId = validate(() => requireId(request.data.photoId));
  const photo = snap.data().photos.find((item) => item.id === photoId);
  if (!photo || snap.data().uploadState !== 'complete') throw new HttpsError('not-found', 'Photo unavailable.');
  const [bytes] = await bucket.file(request.data.thumbnail === true ? photo.thumbnailPath : photo.path).download();
  await db.runTransaction(async tx=>{await era.permission(tx,request.auth,snap.data().trailId,['incident_manager']);era.audit(tx,request.auth,snap.data().trailId,'incident_photo_accessed',snap.id,{photoId});});
  return {data: bytes.toString('base64'), contentType: 'image/jpeg'};
});

export const reviewTrailReport = callable(async (request) => {
  const snap = await readableReport(request);
  let reviewData = request.data;
  if (reviewData.status === 'duplicate' && /^E\d+-[A-Z]{2}-\d+$/.test(String(reviewData.duplicateOf || '').trim())) {
    const matches = await db.collection('trailReports').where('ticketReference', '==', reviewData.duplicateOf.trim()).limit(2).get();
    if (matches.size !== 1 || matches.docs[0].data().trailId !== snap.data().trailId) throw new HttpsError('invalid-argument', 'Choose a report reference for the same trail.');
    reviewData = {...reviewData, duplicateOf: matches.docs[0].id};
  }
  const change = validate(() => validateReview(reviewData, snap.id));
  const event = snap.ref.collection('events').doc();
  // Recheck membership in the transaction so revocation cannot race a review.
  await db.runTransaction(async (tx) => {
    const current = await tx.get(snap.ref);
    await era.permission(tx,request.auth,current.data()?.trailId,['incident_manager']);
    if (current.data().uploadState !== 'complete') throw new HttpsError('failed-precondition', 'Report is not ready for review.');
    if (change.duplicateOf) {
      const other = await tx.get(db.doc(`trailReports/${change.duplicateOf}`));
      if (!other.exists || other.data().trailId !== current.data().trailId || other.data().uploadState !== 'complete') throw new HttpsError('invalid-argument', 'Choose a received report for the same trail.');
    }
    if (request.data.updatedAtMs !== current.data().updatedAt.toMillis()) throw new HttpsError('aborted', 'Another user updated this report. Refresh before saving.');
    const {note, ...fields} = change;
    tx.update(snap.ref, {...fields, updatedAt: FieldValue.serverTimestamp(), reviewedBy: request.auth.uid});
    const issueRef = db.doc(`trailIssues/${snap.id}`);
    const issue = officialTrailIssue({...current.data(), ...fields});
    if (issue) tx.set(issueRef, {...issue, updatedAt: FieldValue.serverTimestamp()});
    else tx.delete(issueRef);
    tx.create(event, {action: 'review', ...change, previousStatus: current.data().status,
      actorId: request.auth.uid, actorEmail: request.auth.token.email, createdAt: FieldValue.serverTimestamp()});
    era.audit(tx,request.auth,current.data().trailId,'incident_reviewed',snap.id,{previousStatus:current.data().status,...change});
  });
  return {saved: true};
});

export const setTrailReportAccess = callable(async ({auth, data}) => {
  await assertAdmin(auth);
  const trailId = validate(() => requireId(data.trailId));
  if (typeof data.email !== 'string' || !data.email.trim() || typeof data.grant !== 'boolean') throw new HttpsError('invalid-argument', 'Enter an account email and access action.');
  if (!(await db.doc(`trails/${trailId}`).get()).exists) throw new HttpsError('invalid-argument', 'Unknown trail.');
  let user;
  try { user = await getAuth().getUserByEmail(data.email.trim()); }
  catch { throw new HttpsError('not-found', 'Ask this user to create an account at /era and verify their email first.'); }
  if (data.grant && (!user.emailVerified || user.disabled)) throw new HttpsError('failed-precondition', 'The user must verify their email first.');
  const batch = db.batch();
  batch.set(db.doc(`trailReportAccess/${user.uid}`), {email: user.email,
    trailIds: data.grant ? FieldValue.arrayUnion(trailId) : FieldValue.arrayRemove(trailId), updatedAt: FieldValue.serverTimestamp()}, {merge: true});
  batch.create(db.collection('trailReportAccessAudit').doc(), {trailId, userId: user.uid, action: data.grant ? 'granted' : 'revoked', actorId: auth.uid, createdAt: FieldValue.serverTimestamp()});
  era.audit(batch,auth,trailId,data.grant?'incident_access_granted':'incident_access_revoked',user.uid);
  await batch.commit();
  return {saved: true};
});

export const cleanTrailReportUploads = onSchedule({schedule: 'every 24 hours', region: 'europe-west1', memory: '256MiB', maxInstances: 1}, async () => {
  const cutoff = Timestamp.fromMillis(Date.now() - 14 * 86400000);
  const old = await db.collection('trailReports').where('uploadState', 'in', ['uploading', 'expired']).where('createdAt', '<', cutoff).limit(100).get();
  for (const doc of old.docs) {
    const claimed = await db.runTransaction(async (tx) => {
      const fresh = await tx.get(doc.ref);
      if (!['uploading', 'expired'].includes(fresh.data()?.uploadState)) return false;
      tx.update(doc.ref, {uploadState: 'expired', updatedAt: FieldValue.serverTimestamp()}); return true;
    });
    if (!claimed) continue;
    try {
      await bucket.deleteFiles({prefix: `trail-report-uploads/${doc.data().reporterUid}/${doc.id}/`});
      await bucket.deleteFiles({prefix: `trail-report-media/${doc.id}/`});
      await doc.ref.update({uploadState: 'purged', updatedAt: FieldValue.serverTimestamp()});
    } catch {
      // Leave expired uploads eligible for the next cleanup run after a storage outage.
      console.error('Trail report upload cleanup needs retry', {reportId: doc.id});
    }
  }
  const quotas = await db.collection('trailReportQuotas').where('expiresAt', '<', Timestamp.now()).limit(400).get();
  const batch = db.batch(); quotas.docs.forEach((doc) => batch.delete(doc.ref)); await batch.commit();
});
