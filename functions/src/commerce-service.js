import {createHash, randomUUID, timingSafeEqual} from 'node:crypto';
import {Timestamp} from 'firebase-admin/firestore';
import {HttpsError} from 'firebase-functions/v2/https';

export const commerceCatalog = Object.freeze({
  trail_cyprus_e4: {trailId: 'cyprus-e4', productId: 'cyprus_e4_offline'},
});

export function authorizedWebhook(header, secret) {
  if (!secret || typeof header !== 'string') return false;
  const actual = Buffer.from(header), expected = Buffer.from(`Bearer ${secret}`);
  return actual.length === expected.length && timingSafeEqual(actual, expected);
}

export function verifiedCustomer(request, {recent = false, now = Date.now()} = {}) {
  const auth = request.auth;
  if (!auth?.uid || auth.token.email_verified !== true || !auth.token.email) {
    throw new HttpsError('unauthenticated', 'Verify your email before continuing.');
  }
  if (recent && (!Number.isFinite(auth.token.auth_time) ||
      now / 1000 - auth.token.auth_time > 300 || auth.token.auth_time > now / 1000 + 30)) {
    throw new HttpsError('failed-precondition', 'Open a fresh email link before deleting your account.');
  }
  return auth.uid;
}

/** Refetch current subscriber state; webhook arrival order is not ownership. */
export function subscriberTrails(subscriber, environment, now = Date.now()) {
  const trails = [];
  for (const [id, product] of Object.entries(commerceCatalog)) {
    const entitlement = subscriber?.entitlements?.[id];
    if (!entitlement || entitlement.product_identifier !== product.productId) continue;
    if (entitlement.expires_date != null && !(Date.parse(entitlement.expires_date) > now)) continue;
    const purchases = subscriber.non_subscriptions?.[product.productId] ?? [];
    if (purchases.some(p => typeof p.is_sandbox === 'boolean' &&
        p.is_sandbox === (environment === 'SANDBOX') && !p.refunded_at)) {
      trails.push(product.trailId);
    }
  }
  return trails;
}

export function eventCustomers(event) {
  const array = value => Array.isArray(value) ? value : [];
  return [...new Set([event.app_user_id, event.original_app_user_id,
    ...array(event.aliases), ...array(event.transferred_from), ...array(event.transferred_to)])]
    .filter(id => typeof id === 'string' && id.length > 0 && id.length <= 128 &&
      !id.includes('/') && !id.startsWith('$RCAnonymousID:')).slice(0, 100);
}

export function createCommerceService({db, authService, apiKey, webhookSecret,
    appIds, fetchImpl = fetch, now = Date.now}) {
  const profile = uid => db.doc(`commerceCustomers/${uid}`);
  const remote = async (uid, method = 'GET') => {
    const key = apiKey();
    if (!key) throw new Error('commerce-not-configured');
    const response = await fetchImpl(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(uid)}`, {
      method, headers: {Authorization: `Bearer ${key}`, 'Content-Type': 'application/json'},
      signal: AbortSignal.timeout(15000),
    });
    if (response.status === 404) return method === 'DELETE' ? {deleted: true} : {subscriber: {}};
    if (!response.ok) throw new Error('revenuecat-unavailable');
    return method === 'DELETE' ? {deleted: false} : response.json();
  };

  // A lease plus fencing token prevents a slow, older refresh overwriting a
  // newer one. Busy refreshes retry through the durable webhook job.
  async function refresh(uid, environment) {
    const ref = db.doc(`${environment === 'SANDBOX' ? 'commerceAccessSandbox' : 'commerceAccess'}/${uid}`);
    const token = randomUUID();
    const accepted = await db.runTransaction(async tx => {
      const [customer, cached] = await tx.getAll(profile(uid), ref);
      if (!customer.exists || customer.data().deleting) return false;
      if ((cached.data()?.leaseUntil ?? 0) > now()) throw new Error('refresh-busy');
      tx.set(ref, {leaseToken: token, leaseUntil: now() + 30000}, {merge: true});
      return true;
    });
    if (!accepted) return;
    const result = await remote(uid);
    await db.runTransaction(async tx => {
      const [customer, cached] = await tx.getAll(profile(uid), ref);
      if (!customer.exists || customer.data().deleting) return;
      if (cached.data()?.leaseToken !== token) throw new Error('refresh-superseded');
      tx.set(ref, {trailIds: subscriberTrails(result.subscriber, environment, now()),
        environment, updatedAt: Timestamp.fromMillis(now()), leaseUntil: 0});
    });
  }

  async function processJob(ref) {
    const snapshot = await ref.get(), job = snapshot.data();
    if (!job || job.complete) return;
    for (const uid of job.customers) {
      for (const environment of job.environments ?? [job.environment]) await refresh(uid, environment);
    }
    await ref.update({complete: true, completedAt: Timestamp.fromMillis(now())});
  }

  async function finishDeletion(uid) {
    const customer = await profile(uid).get();
    if (!customer.exists) return true;
    if (!customer.data().deleting) return false;
    // RevenueCat v1 DELETE 200 only queues deletion. Retain the durable job
    // until a subsequent DELETE returns 404; GET would recreate the customer.
    const result = await remote(uid, 'DELETE');
    if (!result.deleted) return false;
    // Customer identities are separate from anonymous incident-report owners.
    const batch = db.batch();
    batch.delete(db.doc(`commerceAccess/${uid}`));
    batch.delete(db.doc(`commerceAccessSandbox/${uid}`));
    await batch.commit();
    try { await authService.deleteUser(uid); }
    catch (error) { if (error.code !== 'auth/user-not-found') throw error; }
    await profile(uid).delete();
    return true;
  }

  return {
    async register(request) {
      const uid = verifiedCustomer(request);
      await db.runTransaction(async tx => {
        const customer = await tx.get(profile(uid));
        if (customer.data()?.deleting) throw new HttpsError('failed-precondition', 'Account deletion is in progress.');
        if (!customer.exists) tx.create(profile(uid), {createdAt: Timestamp.fromMillis(now()), deleting: false});
      });
      // Guest-to-account aliasing does not guarantee a new purchase webhook.
      await refresh(uid, 'PRODUCTION');
      await refresh(uid, 'SANDBOX');
      return {registered: true};
    },
    async deleteAccount(request) {
      const uid = verifiedCustomer(request, {recent: true, now: now()});
      // Do not delete a shared staff/host login through the hiker-only flow.
      const roles = await Promise.all(['admins', 'eraMembers', 'trailReportAccess', 'ownerProfiles']
        .map(collection => db.doc(`${collection}/${uid}`).get()));
      if (request.auth.token.admin === true || roles.some(role => role.exists)) {
        throw new HttpsError('permission-denied', 'Contact info@eurotrex.eu to delete an account with organisation or host access.');
      }
      const customer = await profile(uid).get();
      if (!customer.exists) throw new HttpsError('not-found', 'No purchase account found.');
      await profile(uid).set({deleting: true, deletionRequestedAt: Timestamp.fromMillis(now())}, {merge: true});
      const deleted = await finishDeletion(uid);
      return {deleted, pending: !deleted};
    },
    async webhook(req, res) {
      if (req.method !== 'POST') return res.status(405).end();
      if (!authorizedWebhook(req.get('Authorization'), webhookSecret())) return res.status(401).end();
      const event = req.body?.event;
      if (!event || typeof event.id !== 'string' || event.id.length > 256) return res.status(400).end();
      if (event.type === 'TEST') return res.status(200).json({received: true});
      const environments = ['PRODUCTION', 'SANDBOX'].includes(event.environment)
        ? [event.environment] : event.type === 'TRANSFER' && event.environment == null
        ? ['PRODUCTION', 'SANDBOX'] : [];
      if (!appIds().includes(event.app_id) || !environments.length) {
        return res.status(400).end();
      }
      const hash = createHash('sha256').update(event.id).digest('hex');
      const ref = db.doc(`commerceEvents/${hash}`);
      await db.runTransaction(async tx => {
        if (!(await tx.get(ref)).exists) tx.create(ref, {
          customers: eventCustomers(event), environments,
          complete: false, createdAt: Timestamp.fromMillis(now()),
          expiresAt: Timestamp.fromMillis(now() + 30 * 86400000),
        });
      });
      try { await processJob(ref); }
      catch (_) { return res.status(503).json({retry: true}); }
      return res.status(200).json({received: true});
    },
    async retry() {
      const jobs = await db.collection('commerceEvents').where('complete', '==', false).limit(50).get();
      const deletions = await db.collection('commerceCustomers').where('deleting', '==', true).limit(50).get();
      const results = await Promise.allSettled([
        ...jobs.docs.map(job => processJob(job.ref)),
        ...deletions.docs.map(customer => finishDeletion(customer.id)),
      ]);
      if (results.some(result => result.status === 'rejected')) throw new Error('commerce-retry-incomplete');
    },
  };
}
